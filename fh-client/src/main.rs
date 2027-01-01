mod blockrules;
mod bot_protection;
mod client_ip;
mod config;
mod dos_protection;
mod geo;
mod health;
mod license;
mod loadbalancer;
mod metrics;
mod proxy;
mod routes;
mod state;
mod tls;
mod waf;
mod websocket;
mod whitelist;

use bytes::Bytes;
use http_body_util::combinators::BoxBody;
use http_body_util::{BodyExt, Empty};
use hyper::body::Incoming;
use hyper::server::conn::http1;
use hyper::service::service_fn;
use hyper::{Request, Response, StatusCode};
use hyper_util::rt::TokioIo;
use tokio_tungstenite::tungstenite::handshake::derive_accept_key;
use std::net::SocketAddr;
use std::path::Path;
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::net::TcpListener;
use tracing::{debug, error, info, trace, warn, Level};
use tracing_subscriber::FmtSubscriber;

use config::{new_shared_config, watch_config, Config, SharedConfig};
use dos_protection::DosDecision;
use health::HealthChecker;
use routes::{new_shared_routes, RouteResult, SharedRoutes};
use state::{new_shared_state, ErrorLogEntry, RedisState, RequestMetrics, SharedState};
use client_ip::extract_client_ip;
use waf::{RuleMatch, TrustLevel, WafEngine, WafRequestContext, WafResult, WafResultCache};
use tls::{CertStore, AcmeChallenges, start_tls_server, start_renewal_task};

/// URL of the fh-admin server (from FH_ADMIN_URL env var)
static ADMIN_URL: std::sync::OnceLock<Option<String>> = std::sync::OnceLock::new();

/// Get the admin URL from environment
fn get_admin_url() -> Option<&'static str> {
    ADMIN_URL.get_or_init(|| {
        std::env::var("FH_ADMIN_URL").ok()
    }).as_deref()
}

const CONFIG_FILE: &str = "fh-client.config";

/// Version from Cargo.toml (updated by deploy/scripts/release.sh)
const VERSION: &str = env!("CARGO_PKG_VERSION");

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    // Handle --version flag before anything else
    let args: Vec<String> = std::env::args().collect();
    if args.iter().any(|arg| arg == "--version" || arg == "-V") {
        println!("fh-client {}", VERSION);
        return Ok(());
    }

    // Initialize logging
    let subscriber = FmtSubscriber::builder()
        .with_max_level(
            std::env::var("RUST_LOG")
                .ok()
                .and_then(|level| level.parse::<Level>().ok())
                .unwrap_or(Level::INFO),
        )
        .finish();
    tracing::subscriber::set_global_default(subscriber)?;

    info!("=== fh-client {} ===", VERSION);

    // Load configuration
    let config = Config::load(Path::new(CONFIG_FILE))?;
    info!("Configuration loaded from: {}", CONFIG_FILE);
    info!("  Health check address: {}", config.server.listen_address);
    info!("  HTTP address: {}", config.server.http_address);
    info!("  HTTPS address: {}", config.server.https_address);
    info!("  Tenant ID: {}", config.tenant.id);
    client_ip::init(&config.server.trusted_proxies);
    info!("  Trusted proxies: {:?}", config.server.trusted_proxies);
    info!("  Config file routes: {}", config.routes.len());

    // Log load balancer settings
    info!("Load balancer settings:");
    info!("  Dead upstream cooldown: {}s", config.loadbalancer.dead_upstream_cooldown);
    info!("  Failures until dead: {}", config.loadbalancer.failures_until_dead);
    info!("  Health check timeout: {}s", config.loadbalancer.health_check_timeout);
    info!("  Default health check interval: {}s", config.loadbalancer.default_health_check_interval);
    info!("  Max retries: {}", config.loadbalancer.max_retries);

    // Log admin URL configuration (for /_admin/ proxy)
    match get_admin_url() {
        Some(url) => info!("Admin console URL: {}", url),
        None => warn!("Admin console not configured (FH_ADMIN_URL not set)"),
    }

    // Create health checker
    let health_checker = Arc::new(HealthChecker::new()?);

    // Create shared config for hot-reload
    let shared_config = new_shared_config(config.clone());

    // Start config file watcher
    watch_config(CONFIG_FILE.to_string(), shared_config.clone()).await?;

    // Initialize TLS components early (before routes, so routes can use cert_store for pub/sub)
    let cert_store = Arc::new(CertStore::new().map_err(|e| format!("Failed to create cert store: {}", e))?);
    let acme_challenges = Arc::new(AcmeChallenges::new());

    // Create dynamic routes manager (with cert_store and acme_challenges for TLS pub/sub handling)
    let shared_routes = new_shared_routes(&config, Some(cert_store.clone()), Some(acme_challenges.clone()));

    // Log tenant mode
    if shared_routes.is_forced_tenant_mode() {
        info!("Forced tenant mode: {}", shared_routes.forced_tenant_id().unwrap_or("unknown"));
    } else {
        info!("Domain-first mode: tenant determined by Host header");
    }

    // Connect to Redis
    let redis_state = match RedisState::new(&config.redis.connection_string).await {
        Ok(state) => {
            info!("Redis connection established");
            let state = new_shared_state(state);

            // Try to load routes from Redis if enabled
            if config.redis.routes_enabled {
                // Load domain registry first (for domain-first routing)
                if !shared_routes.is_forced_tenant_mode() {
                    match shared_routes.load_domain_registry(&state).await {
                        Ok(_) => {
                            info!("Domain registry loaded from Redis");
                        }
                        Err(e) => {
                            warn!("Failed to load domain registry from Redis: {}. Using config file routes.", e);
                        }
                    }
                }

                // Load global DoS defaults (used before tenant lazy-load)
                if let Err(e) = shared_routes.load_global_dos_defaults(&state).await {
                    warn!("Failed to load global DoS defaults: {}", e);
                }

                // Load license status (for header injection on expired/unlicensed)
                if let Err(e) = shared_routes.load_license_status(&state).await {
                    warn!("Failed to load license status: {}", e);
                }

                // Start pub/sub subscription for route updates
                shared_routes
                    .clone()
                    .start_subscription(state.clone(), config.redis.routes_channel.clone())
                    .await;

                // Start health monitor for reconnection
                shared_routes.clone().start_health_monitor(state.clone()).await;

                // Start hourly cache cleanup task for expired tenants
                shared_routes.clone().start_cache_cleanup_task();

                // Start health sync task (writes upstream health to Redis every 10s)
                shared_routes.clone().start_health_sync_task(state.clone());

                // Start DoS protection maintenance task (runs every 1s)
                dos_protection::start_maintenance_task(shared_routes.dos_engine().clone());

                // Start WAF trust profile sync task (writes trust profiles to Redis every 30s)
                shared_routes.trust_cache().start_redis_sync(state.client().clone());
                info!("Started WAF trust profile sync task (30s interval)");
            }

            Some(state)
        }
        Err(e) => {
            error!(
                "Failed to connect to Redis: {}. Continuing with config file routes only.",
                e
            );
            None
        }
    };

    // Log route configuration
    info!("Route loading: lazy (per-tenant on first request)");
    info!("  Fallback routes (from config): {}", config.routes.len());

    // Start background health checker for config file routes only
    // (Tenant routes get health checks when lazy-loaded)
    let config_routes = shared_routes.get_routes();
    let load_balancers = config_routes.load_balancers();
    if load_balancers.iter().any(|lb| lb.health_checks_enabled()) {
        info!("Starting background health checker for config routes...");
        health_checker.clone().start_background_checks(load_balancers).await;
    }

    // Create shared proxy client with connection pooling (ONCE for all requests)
    let proxy_client = Arc::new(proxy::ProxyClient::new(health_checker.clone())?);

    // Parse addresses
    let health_addr: SocketAddr = config.server.listen_address.parse()?;
    let http_addr: SocketAddr = config.server.http_address.parse()?;
    let https_addr: SocketAddr = config.server.https_address.parse()?;

    // Load TLS certificates from Redis if available
    if let Some(ref state) = redis_state {
        match cert_store.load_from_redis(state.client()).await {
            Ok(count) => {
                if count > 0 {
                    info!("Loaded {} TLS certificates from Redis", count);
                }
            }
            Err(e) => {
                warn!("Failed to load certificates from Redis: {}", e);
            }
        }
    }

    // Start TLS server (HTTP port 80 + HTTPS port 443)
    // Clone state for TLS handler
    let tls_config = shared_config.clone();
    let tls_state = redis_state.clone();
    let tls_routes = shared_routes.clone();
    let tls_proxy_client = proxy_client.clone();

    // Create request handler closure for TLS server
    let tls_handler = move |req: Request<Incoming>, _is_https: bool, remote_addr: SocketAddr| {
        let config = tls_config.clone();
        let state = tls_state.clone();
        let routes = tls_routes.clone();
        let proxy_client = tls_proxy_client.clone();
        async move { handle_request(req, config, state, routes, proxy_client, remote_addr).await }
    };

    // Start TLS server in background
    if let Err(e) = start_tls_server(
        cert_store.clone(),
        acme_challenges.clone(),
        http_addr,
        https_addr,
        tls_handler,
    ).await {
        error!("Failed to start TLS server: {}", e);
        warn!("Continuing with internal health check server only");
    } else {
        info!("TLS server started on {} (HTTP) and {} (HTTPS)", http_addr, https_addr);

        // Start certificate renewal background task (only if TLS server and Redis are running)
        if let Some(ref state) = redis_state {
            start_renewal_task(
                state.client().clone(),
                cert_store.clone(),
                acme_challenges.clone(),
            ).await;
        }
    }

    // Start TCP listener for internal health checks (port 8080)
    let listener = TcpListener::bind(health_addr).await?;
    info!("Health check server listening on {}", health_addr);

    // Setup graceful shutdown handler
    let shutdown_state = redis_state.clone();
    tokio::spawn(async move {
        tokio::signal::ctrl_c().await.ok();
        info!("Received shutdown signal, flushing metrics...");
        if let Some(state) = shutdown_state {
            state.shutdown_metrics();
            // Give the flusher time to complete final flush
            tokio::time::sleep(std::time::Duration::from_millis(200)).await;
        }
        info!("Shutdown complete");
        std::process::exit(0);
    });

    // Accept connections on health port - restricted to health, status, and admin only
    loop {
        let (stream, remote_addr) = listener.accept().await?;
        let io = TokioIo::new(stream);
        let state = redis_state.clone();
        let routes = shared_routes.clone();

        tokio::spawn(async move {
            let service = service_fn(move |req: Request<Incoming>| {
                let state = state.clone();
                let routes = routes.clone();
                async move {
                    if req.headers().contains_key(WAF_TEST_HEADER) {
                        return handle_waf_test(req, state, routes, remote_addr).await;
                    }
                    handle_health_only_request(req, state).await
                }
            });

            if let Err(e) = http1::Builder::new()
                .serve_connection(io, service)
                .with_upgrades() // Keep WebSocket support for /_admin console
                .await
            {
                trace!("Health connection error from {}: {}", remote_addr, e);
            }
        });
    }
}

/// Handle health-only requests on the dedicated health port (8080)
/// Only responds to /health, /healthz, /api/status, and /_admin/* - returns 403 for all other paths.
/// WAF tests from fh-admin also arrive on this port, see `handle_waf_test`.
async fn handle_health_only_request(
    req: Request<Incoming>,
    state: Option<Arc<RedisState>>,
) -> Result<Response<BoxBody<Bytes, hyper::Error>>, hyper::Error> {
    let path = req.uri().path().to_string();
    let redis_ok = state.is_some();

    // Admin console - proxy to fh-admin
    if path.starts_with("/_admin") {
        return handle_admin_request(req, &path).await;
    }

    // Health check endpoints - simple format for Docker/K8s
    if path == "/health" || path == "/healthz" {
        let status_json = format!(r#"{{"status":"ok","redis":{}}}"#, redis_ok);
        return Ok(Response::builder()
            .status(StatusCode::OK)
            .header("content-type", "application/json")
            .body(
                http_body_util::Full::new(Bytes::from(status_json))
                    .map_err(|never| match never {})
                    .boxed()
            )
            .unwrap());
    }

    // Status endpoint - includes version info for monitoring tools
    if path == "/api/status" {
        let status_json = format!(
            r#"{{"status":"ok","version":"{}","redis":{}}}"#,
            VERSION, redis_ok
        );
        return Ok(Response::builder()
            .status(StatusCode::OK)
            .header("content-type", "application/json")
            .body(
                http_body_util::Full::new(Bytes::from(status_json))
                    .map_err(|never| match never {})
                    .boxed()
            )
            .unwrap());
    }

    // Return 403 Forbidden for all other paths
    let error_json = r#"{"error":"forbidden","message":"Health port only serves /health, /api/status, and /_admin endpoints"}"#;
    Ok(Response::builder()
        .status(StatusCode::FORBIDDEN)
        .header("content-type", "application/json")
        .body(
            http_body_util::Full::new(Bytes::from(error_json))
                .map_err(|never| match never {})
                .boxed()
        )
        .unwrap())
}

/// Create a JSON response for WAF test mode results
fn waf_test_response(
    would_block: bool,
    anomaly_score: i32,
    anomaly_threshold: i32,
    phase1_matches: Vec<RuleMatch>,
    phase2_matches: Vec<RuleMatch>,
) -> Response<BoxBody<Bytes, hyper::Error>> {
    // Combine matches from both phases
    let matches: Vec<_> = phase1_matches.iter().chain(phase2_matches.iter())
        .map(|m| {
            serde_json::json!({
                "rule_id": m.rule_id,
                "category": m.category,
                "severity": format!("{:?}", m.severity),
                "score": m.score_delta,
                "message": m.message,
                "matched_var": m.matched_var,
                "matched_data": m.matched_data,
                "would_block": m.would_block,
            })
        })
        .collect();

    let result = serde_json::json!({
        "test_mode": true,
        "would_block": would_block,
        "anomaly_score": anomaly_score,
        "anomaly_threshold": anomaly_threshold,
        "total_matches": matches.len(),
        "phase1_matches": phase1_matches.len(),
        "phase2_matches": phase2_matches.len(),
        "matches": matches,
    });

    let body = serde_json::to_string_pretty(&result).unwrap_or_default();
    Response::builder()
        .status(StatusCode::OK)
        .header("content-type", "application/json")
        .header("x-waf-test-result", "true")
        .body(
            http_body_util::Full::new(Bytes::from(body))
                .map_err(|never| match never {})
                .boxed()
        )
        .unwrap()
}

/// Create a 429 Too Many Requests response for DoS protection
fn dos_response(status: u16, reason: &str, retry_after_secs: u64) -> Response<BoxBody<Bytes, hyper::Error>> {
    let body = format!(
        r#"{{"error":"rate_limit","message":"{}","retry_after":{}}}"#,
        reason, retry_after_secs
    );
    Response::builder()
        .status(StatusCode::from_u16(status).unwrap_or(StatusCode::TOO_MANY_REQUESTS))
        .header("content-type", "application/json")
        .header("retry-after", retry_after_secs.to_string())
        .header("x-rate-limit-reason", reason)
        .body(
            http_body_util::Full::new(Bytes::from(body))
                .map_err(|never| match never {})
                .boxed()
        )
        .unwrap()
}

/// Handle requests to the admin console (/_admin/*)
///
/// This proxies requests to the fh-admin server, stripping the /_admin prefix.
/// Supports both HTTP and WebSocket connections.
async fn handle_admin_request(
    req: Request<Incoming>,
    path: &str,
) -> Result<Response<BoxBody<Bytes, hyper::Error>>, hyper::Error> {
    let admin_url = match get_admin_url() {
        Some(url) => url,
        None => {
            warn!("Admin request to {} but FH_ADMIN_URL not configured", path);
            return Ok(proxy::error_response(
                StatusCode::SERVICE_UNAVAILABLE,
                "Admin console not configured",
            ));
        }
    };

    // Strip /_admin prefix and proxy to admin server
    let admin_path = path.strip_prefix("/_admin").unwrap_or(path);
    let admin_path = if admin_path.is_empty() { "/" } else { admin_path };

    // Build the admin backend URL
    let upstream_url = format!("{}{}", admin_url.trim_end_matches('/'), admin_path);

    debug!("Proxying admin request: {} -> {}", path, upstream_url);

    // Check if this is a WebSocket upgrade request
    if websocket::is_websocket_upgrade(&req) {
        debug!("Admin WebSocket upgrade request: {}", path);

        // Extract Sec-WebSocket-Key for the handshake response
        let sec_key = match req.headers().get("sec-websocket-key") {
            Some(key) => match key.to_str() {
                Ok(s) => s.to_string(),
                Err(_) => {
                    return Ok(proxy::error_response(
                        StatusCode::BAD_REQUEST,
                        "Invalid Sec-WebSocket-Key header",
                    ));
                }
            },
            None => {
                return Ok(proxy::error_response(
                    StatusCode::BAD_REQUEST,
                    "Missing Sec-WebSocket-Key header",
                ));
            }
        };

        // Extract path/query for upstream URL
        let path_and_query = admin_path.to_string();
        let upstream_url_clone = admin_url.to_string();

        // Get the upgrade future BEFORE moving req
        let on_upgrade = hyper::upgrade::on(req);

        // Compute the Sec-WebSocket-Accept header value
        let accept_key = derive_accept_key(sec_key.as_bytes());

        // Build proper WebSocket upgrade response
        let ws_response = Response::builder()
            .status(StatusCode::SWITCHING_PROTOCOLS)
            .header("Upgrade", "websocket")
            .header("Connection", "Upgrade")
            .header("Sec-WebSocket-Accept", accept_key)
            .body(Empty::<Bytes>::new().map_err(|never| match never {}).boxed())
            .unwrap();

        // Spawn task to handle the WebSocket connection after upgrade completes
        tokio::spawn(async move {
            let result = match on_upgrade.await {
                Ok(upgraded) => {
                    websocket::handle_websocket_upgraded(upgraded, &upstream_url_clone, &path_and_query).await
                }
                Err(e) => {
                    Err(format!("Admin WebSocket upgrade failed: {}", e).into())
                }
            };

            if let Err(e) = result {
                debug!("Admin WebSocket connection ended: {}", e);
            }
        });

        return Ok(ws_response);
    }

    // Regular HTTP request - create HTTP client and forward request
    let https = hyper_rustls::HttpsConnectorBuilder::new()
        .with_native_roots()
        .expect("no native root CA certs found")
        .https_or_http()
        .enable_http1()
        .build();

    let client: hyper_util::client::legacy::Client<_, http_body_util::Full<Bytes>> =
        hyper_util::client::legacy::Client::builder(hyper_util::rt::TokioExecutor::new())
            .build(https);

    // Parse the upstream URL
    let uri: hyper::Uri = match upstream_url.parse() {
        Ok(u) => u,
        Err(e) => {
            error!("Invalid admin URL: {}", e);
            return Ok(proxy::error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Invalid admin configuration",
            ));
        }
    };

    // Buffer the incoming body
    let (parts, body) = req.into_parts();
    let body_bytes = match body.collect().await {
        Ok(collected) => collected.to_bytes(),
        Err(e) => {
            error!("Failed to read admin request body: {}", e);
            return Ok(proxy::error_response(
                StatusCode::BAD_REQUEST,
                "Failed to read request body",
            ));
        }
    };

    // Build forwarded request with original headers
    let mut builder = hyper::Request::builder()
        .method(parts.method)
        .uri(&uri);

    // Copy headers (except host which should be the admin server)
    for (name, value) in parts.headers.iter() {
        if name != "host" {
            builder = builder.header(name, value);
        }
    }

    // Set host header to admin server
    if let Some(host) = uri.host() {
        builder = builder.header("host", host);
    }

    let admin_req = match builder.body(http_body_util::Full::new(body_bytes)) {
        Ok(r) => r,
        Err(e) => {
            error!("Failed to build admin request: {}", e);
            return Ok(proxy::error_response(
                StatusCode::INTERNAL_SERVER_ERROR,
                "Failed to build request",
            ));
        }
    };

    // Send request to admin server
    match client.request(admin_req).await {
        Ok(response) => {
            // Convert response body to BoxBody
            let (parts, body) = response.into_parts();
            let body_bytes = match body.collect().await {
                Ok(collected) => collected.to_bytes(),
                Err(e) => {
                    error!("Failed to read admin response: {}", e);
                    return Ok(proxy::error_response(
                        StatusCode::BAD_GATEWAY,
                        "Failed to read admin response",
                    ));
                }
            };

            let response = Response::from_parts(
                parts,
                http_body_util::Full::new(body_bytes)
                    .map_err(|never| match never {})
                    .boxed(),
            );

            Ok(response)
        }
        Err(e) => {
            error!("Failed to connect to admin server: {}", e);
            Ok(proxy::error_response(
                StatusCode::BAD_GATEWAY,
                "Admin console unavailable",
            ))
        }
    }
}

/// Marks a WAF test request and carries its one-time token
const WAF_TEST_HEADER: &str = "x-fh-waf-test";

/// Evaluate a request against its tenant's WAF rules and return the result as
/// JSON instead of proxying it. Served on the internal port only.
async fn handle_waf_test(
    req: Request<Incoming>,
    state: Option<SharedState>,
    shared_routes: SharedRoutes,
    remote_addr: SocketAddr,
) -> Result<Response<BoxBody<Bytes, hyper::Error>>, hyper::Error> {
    let header = |name: &str| req.headers().get(name).and_then(|v| v.to_str().ok()).unwrap_or("").to_string();

    // fh-admin stores a one-time token in Redis before each test
    let authorized = match state.as_ref() {
        Some(rs) => consume_waf_test_token(rs.client(), &header(WAF_TEST_HEADER)).await,
        None => false,
    };
    if !authorized {
        return Ok(proxy::error_response(StatusCode::FORBIDDEN, "Invalid WAF test token"));
    }

    let method = req.method().to_string();
    let path = req
        .uri()
        .path_and_query()
        .map(|pq| pq.to_string())
        .unwrap_or_else(|| "/".to_string());
    let host = header("host");
    let headers_for_profile: Vec<(String, String)> = req
        .headers()
        .iter()
        .filter(|(name, _)| name.as_str() != WAF_TEST_HEADER)
        .map(|(name, value)| (name.to_string(), value.to_str().unwrap_or("").to_string()))
        .collect();
    let client_ip = extract_client_ip(&headers_for_profile, remote_addr.ip());

    debug!("WAF test mode enabled for {} {}", method, path);

    // Look up tenant
    if let Some(tenant_id) = shared_routes.lookup_tenant(&host) {
        // Load the tenant first, or the first test reports an empty rule set
        if let Some(ref rs) = state {
            let _ = shared_routes.get_tenant(&tenant_id, rs).await;
        }

        // Get WAF config
        if let Some(waf_config) = shared_routes.get_waf_config(&tenant_id) {
            // Check if path is whitelisted - skip WAF entirely
            if WafEngine::should_bypass(&waf_config, &path, &client_ip) {
                debug!("WAF test mode: path {} is whitelisted, skipping evaluation", path);
                return Ok(Response::builder()
                    .status(StatusCode::OK)
                    .header("content-type", "application/json")
                    .header("x-waf-test-result", "true")
                    .body(
                        http_body_util::Full::new(Bytes::from(r#"{"bypassed":true,"reason":"path_whitelisted"}"#))
                            .map_err(|never| match never {})
                            .boxed()
                    )
                    .unwrap());
            }

            // Buffer request body for Phase 2 evaluation
            let (parts, body) = req.into_parts();
            let body_bytes = match body.collect().await {
                Ok(collected) => collected.to_bytes().to_vec(),
                Err(_) => Vec::new(),
            };

            // Get content-type for body parsing
            let content_type = parts.headers
                .get("content-type")
                .and_then(|h| h.to_str().ok())
                .unwrap_or("");

            // Create WAF context with headers
            let mut waf_ctx = WafRequestContext::from_headers(
                &method,
                &path,
                &headers_for_profile,
                &client_ip,
            );

            // Evaluate Phase 1 (headers)
            let phase1_result = WafEngine::evaluate_phase1(&waf_config, &mut waf_ctx);

            // Collect Phase 1 matches
            let mut phase1_matches = Vec::new();
            let mut would_block = false;

            match &phase1_result {
                WafResult::Block { rule_id, category, severity, message, matched_data, matched_var } => {
                    would_block = true;
                    phase1_matches.push(RuleMatch {
                        rule_id: rule_id.clone(),
                        category: category.clone(),
                        severity: severity.clone(),
                        score_delta: 0, // Block result doesn't have delta
                        matched_var: matched_var.clone(),
                        matched_data: matched_data.clone(),
                        message: message.clone(),
                        would_block: true,
                    });
                }
                WafResult::Score { matches, .. } => {
                    phase1_matches = matches.clone();
                    if matches.iter().any(|m| m.would_block) {
                        would_block = true;
                    }
                }
                WafResult::Allow => {}
            }

            // Add body for Phase 2 evaluation
            if !body_bytes.is_empty() {
                waf_ctx.parse_post_args(&body_bytes, Some(content_type));
                waf_ctx.set_body(&body_bytes);
            }

            // Evaluate Phase 2 (with body)
            let phase2_result = WafEngine::evaluate_phase2(&waf_config, &mut waf_ctx);

            // Collect Phase 2 matches
            let mut phase2_matches = Vec::new();

            match &phase2_result {
                WafResult::Block { rule_id, category, severity, message, matched_data, matched_var } => {
                    would_block = true;
                    phase2_matches.push(RuleMatch {
                        rule_id: rule_id.clone(),
                        category: category.clone(),
                        severity: severity.clone(),
                        score_delta: 0,
                        matched_var: matched_var.clone(),
                        matched_data: matched_data.clone(),
                        message: message.clone(),
                        would_block: true,
                    });
                }
                WafResult::Score { matches, .. } => {
                    phase2_matches = matches.clone();
                    if matches.iter().any(|m| m.would_block) {
                        would_block = true;
                    }
                }
                WafResult::Allow => {}
            }

            // Get final anomaly score
            let anomaly_score = waf_ctx.get_anomaly_score();
            let anomaly_threshold = waf_config.anomaly_threshold;

            // Check if score exceeds threshold
            if anomaly_score >= anomaly_threshold {
                would_block = true;
            }

            info!(
                "WAF test completed: tenant={}, path={}, would_block={}, score={}/{}, matches={}",
                tenant_id, path, would_block, anomaly_score, anomaly_threshold,
                phase1_matches.len() + phase2_matches.len()
            );

            return Ok(waf_test_response(
                would_block,
                anomaly_score,
                anomaly_threshold,
                phase1_matches,
                phase2_matches,
            ));
        } else {
            // No WAF config - return empty result
            return Ok(waf_test_response(false, 0, 5, Vec::new(), Vec::new()));
        }
    } else {
        // Unknown domain
        return Ok(proxy::error_response(
            StatusCode::FORBIDDEN,
            "Unknown domain for WAF test",
        ));
    }
}

/// Spend a one-time WAF test token. Deleting the key makes each token single use.
async fn consume_waf_test_token(client: &fred::prelude::RedisClient, token: &str) -> bool {
    use fred::interfaces::KeysInterface;

    if token.len() != 64 || !token.bytes().all(|b| b.is_ascii_hexdigit()) {
        return false;
    }
    client
        .del::<i64, _>(format!("fh:waf_test:{}", token))
        .await
        .map(|deleted| deleted == 1)
        .unwrap_or(false)
}

/// Trust profile for a client, restored from Redis on first sight
async fn trust_for(
    routes: &SharedRoutes,
    state: Option<&SharedState>,
    tenant_id: &str,
    client_ip: &str,
) -> Arc<waf::IpTrustProfile> {
    let ip = client_ip.parse().unwrap_or(std::net::IpAddr::from([0, 0, 0, 0]));
    let client = state.filter(|s| s.is_connected()).map(|s| s.client());
    routes.trust_cache().get_or_restore(client, tenant_id, &ip).await
}

async fn handle_request(
    req: Request<Incoming>,
    _shared_config: SharedConfig,
    state: Option<SharedState>,
    shared_routes: SharedRoutes,
    proxy_client: Arc<proxy::ProxyClient>,
    remote_addr: SocketAddr,
) -> Result<Response<BoxBody<Bytes, hyper::Error>>, hyper::Error> {
    // TIER 0: Increment GLOBAL RPS immediately - BEFORE any async work
    // This ensures accurate global RPS even at extreme load (40K+ RPS)
    if let Some(ref state) = state {
        state.increment_global_rps();
    }

    // Capture timing for latency metrics
    let start_time = Instant::now();

    // Capture request metadata for metrics
    let method = req.method().to_string();
    // Use path_and_query() to preserve query string when proxying to admin backend
    let path = req.uri().path_and_query()
        .map(|pq| pq.as_str())
        .unwrap_or("/")
        .to_string();

    // Extract host from request
    let host = req
        .headers()
        .get("host")
        .and_then(|h| h.to_str().ok())
        .unwrap_or("localhost")
        .to_string();

    // Extract headers for connection profiling (before req is consumed)
    let headers_for_profile: Vec<(String, String)> = req
        .headers()
        .iter()
        .map(|(name, value)| {
            (name.to_string(), value.to_str().unwrap_or("").to_string())
        })
        .collect();

    // Extract user-agent for profiling
    let user_agent = req
        .headers()
        .get("user-agent")
        .and_then(|h| h.to_str().ok())
        .unwrap_or("")
        .to_string();

    // Extract client IP (considers proxy headers like CF-Connecting-IP)
    let client_ip = extract_client_ip(&headers_for_profile, remote_addr.ip());

    debug!("{} {} {} {}", remote_addr, method, host, path);

    // RESERVED PATH: /_admin/* -> Proxy to fh-admin
    // This intercepts admin console requests BEFORE any tenant routing
    if path.starts_with("/_admin") {
        return handle_admin_request(req, &path).await;
    }

    // HEALTH CHECK: Return simple OK response for Docker healthchecks
    // This bypasses domain routing to allow container health monitoring
    if path == "/health" || path == "/healthz" {
        let redis_ok = state.is_some();
        let status_json = format!(r#"{{"status":"ok","redis":{}}}"#, redis_ok);
        return Ok(Response::builder()
            .status(StatusCode::OK)
            .header("content-type", "application/json")
            .body(
                http_body_util::Full::new(Bytes::from(status_json))
                    .map_err(|never| match never {})
                    .boxed()
            )
            .unwrap());
    }

    // FIRST-RUN REDIRECT: If system not initialized, redirect all traffic to setup wizard
    // This allows users to access the admin console at / before setup is complete
    if let Some(ref state) = state {
        if !state.is_initialized().await {
            // System not initialized - redirect to admin console for setup
            debug!("System not initialized, redirecting {} to /_admin", path);
            return Ok(Response::builder()
                .status(StatusCode::TEMPORARY_REDIRECT)
                .header("Location", "/_admin")
                .body(
                    http_body_util::Full::new(Bytes::new())
                        .map_err(|never| match never {})
                        .boxed()
                )
                .unwrap());
        }
    }

    // Track effective threshold from trust system for Phase 2 evaluation
    // This needs to be declared outside the early blocking scope so it's available for proxy calls
    let mut waf_effective_threshold: Option<i32> = None;
    let mut waf_phase1_score = 0;

    // Check if request is blocked BEFORE route lookup
    // First check whitelist - whitelisted IPs bypass ALL blocking
    // Then check: IP (exact + CIDR), User-Agent patterns, Header rules, GeoIP, and bot protection
    if let Some(tenant_id) = shared_routes.lookup_tenant(&host) {
        // CRITICAL: Ensure tenant is loaded BEFORE blocking checks
        // This prevents first-request bypass where blocking checks fail because tenant isn't cached yet
        if let Some(ref rs) = state {
            let _ = shared_routes.get_tenant(&tenant_id, rs).await;
        }

        // Check global whitelist FIRST - whitelisted IPs skip ALL blocking
        let is_whitelisted = shared_routes.is_ip_whitelisted(&tenant_id, &client_ip);

        if is_whitelisted {
            debug!("IP {} is whitelisted for tenant {}, skipping all block checks", client_ip, tenant_id);
        }

        let trust_config = shared_routes.get_trust_config(&tenant_id).unwrap_or_default();

        // Only check blocks if NOT whitelisted
        if !is_whitelisted {
            // TIER 0.5: DoS Protection Check (before any other blocking logic)
            // Target latency: <500ns - uses only atomic operations
            let dos_decision = shared_routes.check_dos(
                &tenant_id,
                &client_ip,
                &user_agent,
                &headers_for_profile,
                &path,
            );

            match dos_decision {
                DosDecision::Block { reason, ttl_secs } => {
                    // Record metrics for DoS blocked requests
                    if let Some(ref rs) = state {
                        rs.increment_tenant_rps(&tenant_id);
                        let latency_us = start_time.elapsed().as_micros() as u64;

                        rs.record_request_metrics(RequestMetrics {
                            tenant_id: tenant_id.clone(),
                            route_id: "dos_blocked".to_string(),
                            method: method.clone(),
                            status_code: 429,
                            bytes_in: 0,
                            bytes_out: 0,
                            latency_us,
                            is_error: false,
                            error_info: None,
                        });

                        rs.record_connection_profile(
                            &tenant_id,
                            &client_ip,
                            429,
                            0,
                            0,
                            &user_agent,
                            &headers_for_profile,
                            "dos_blocked",
                            &path,
                        );

                        // Record DoS-specific metrics
                        rs.record_dos_block(&tenant_id, &client_ip, &reason, "block", ttl_secs, &path);
                    }
                    // Feed DoS violation into trust system
                    if trust_config.shares_signals() {
                        trust_for(&shared_routes, state.as_ref(), &tenant_id, &client_ip)
                            .await
                            .record_dos_violation(&reason);
                    }

                    warn!("DoS blocked: {} for tenant {} - {} (ttl={}s)", client_ip, tenant_id, reason, ttl_secs);
                    return Ok(dos_response(429, &reason, ttl_secs));
                }
                DosDecision::Throttle { delay_ms, reason } => {
                    // Record throttle metrics
                    if let Some(ref rs) = state {
                        rs.record_dos_block(&tenant_id, &client_ip, &reason, "throttle", delay_ms / 1000, &path);
                    }

                    // Record DoS throttle as warning (no demotion)
                    if trust_config.shares_signals() {
                        trust_for(&shared_routes, state.as_ref(), &tenant_id, &client_ip)
                            .await
                            .record_dos_warning();
                    }

                    debug!("DoS throttle: {} for tenant {} - {} (delay={}ms)", client_ip, tenant_id, reason, delay_ms);
                    tokio::time::sleep(Duration::from_millis(delay_ms)).await;
                }
                DosDecision::Challenge { challenge_type, reason } => {
                    // For now, treat challenge as a 429 with retry-after header
                    let dos_protection::ChallengeType::Backoff { retry_after_secs } = challenge_type;
                    if let Some(ref rs) = state {
                        rs.increment_tenant_rps(&tenant_id);
                        let latency_us = start_time.elapsed().as_micros() as u64;

                        rs.record_request_metrics(RequestMetrics {
                            tenant_id: tenant_id.clone(),
                            route_id: "dos_challenged".to_string(),
                            method: method.clone(),
                            status_code: 429,
                            bytes_in: 0,
                            bytes_out: 0,
                            latency_us,
                            is_error: false,
                            error_info: None,
                        });

                        // Record DoS-specific metrics for challenge
                        rs.record_dos_block(&tenant_id, &client_ip, &reason, "challenge", retry_after_secs, &path);
                    }
                    // Feed DoS challenge into trust system as warning
                    if trust_config.shares_signals() {
                        trust_for(&shared_routes, state.as_ref(), &tenant_id, &client_ip)
                            .await
                            .record_dos_warning();
                    }

                    debug!("DoS challenge: {} for tenant {} - {}", client_ip, tenant_id, reason);
                    return Ok(dos_response(429, &reason, retry_after_secs));
                }
                DosDecision::Allow => {
                    // Continue to other checks
                }
            }

            // Get geo info only if tenant has geo rules, GeoIP is ready, and we have Redis
        let (country_code, asn) = if shared_routes.has_geo_rules(&tenant_id) {
            if let Some(ref redis_state) = state {
                // Only lookup if GeoIP database is ready (cached after first check)
                if shared_routes.is_geoip_ready(redis_state).await {
                    let geo_info = geo::lookup_geo(redis_state.client(), &client_ip).await;
                    (geo_info.country_code, geo_info.asn)
                } else {
                    (None, None)
                }
            } else {
                (None, None)
            }
        } else {
            (None, None)
        };

        if let Some(block_reason) = shared_routes.check_all_blocks(
            &tenant_id,
            &client_ip,
            &user_agent,
            &headers_for_profile,
            country_code.as_deref(),
            asn.as_deref(),
        ) {
            // Record metrics for blocked requests - they should count toward request totals
            if let Some(ref rs) = state {
                rs.increment_tenant_rps(&tenant_id);

                let latency_us = start_time.elapsed().as_micros() as u64;

                rs.record_request_metrics(RequestMetrics {
                    tenant_id: tenant_id.clone(),
                    route_id: "ip_blocked".to_string(),
                    method: method.clone(),
                    status_code: 403,
                    bytes_in: 0,
                    bytes_out: 0,
                    latency_us,
                    is_error: false,
                    error_info: None,
                });

                rs.record_connection_profile(
                    &tenant_id,
                    &client_ip,
                    403,
                    0,
                    0,
                    &user_agent,
                    &headers_for_profile,
                    "ip_blocked",
                    &path,
                );
            }
            warn!("Blocked request from {} for tenant {}: {}", client_ip, tenant_id, block_reason);
            return Ok(proxy::error_response(
                StatusCode::FORBIDDEN,
                "Access denied",
            ));
        }

        // Check bot protection rules (signature-based blocking)
        if let Some((category, reason)) = shared_routes.check_bot_protection(
            &tenant_id,
            method.as_str(),
            &path,
            &user_agent,
            &headers_for_profile,
            &client_ip,
        ) {
            // Record bot block metrics AND regular request metrics
            // Bot-blocked requests should still count toward request totals and Rate/min
            if let Some(ref rs) = state {
                rs.record_bot_block(&tenant_id, &category, &client_ip, &path);

                // Increment tenant RPS for rate calculation
                rs.increment_tenant_rps(&tenant_id);

                // Calculate latency for this blocked request
                let latency_us = start_time.elapsed().as_micros() as u64;

                // Record as a regular request with 403 status
                rs.record_request_metrics(RequestMetrics {
                    tenant_id: tenant_id.clone(),
                    route_id: format!("bot_blocked:{}", category),
                    method: method.clone(),
                    status_code: 403,
                    bytes_in: 0, // No body read for blocked requests
                    bytes_out: 0,
                    latency_us,
                    is_error: false, // Not a proxy error, intentional block
                    error_info: None,
                });

                // Record connection profile for per-IP tracking
                rs.record_connection_profile(
                    &tenant_id,
                    &client_ip,
                    403,
                    0,
                    0,
                    &user_agent,
                    &headers_for_profile,
                    &format!("bot_blocked:{}", category),
                    &path,
                );
            }

            // Feed Bot violation into trust system
            if trust_config.shares_signals() {
                trust_for(&shared_routes, state.as_ref(), &tenant_id, &client_ip)
                    .await
                    .record_bot_violation(&category, &reason);
            }

            warn!(
                "Bot blocked: {} for tenant {} - category={}, reason={}",
                client_ip, tenant_id, category, reason
            );
            return Ok(proxy::error_response(
                StatusCode::FORBIDDEN,
                "Access denied",
            ));
        }

        // WAF Phase 1 evaluation (headers only - before body is read)
        if let Some(waf_config) = shared_routes.get_waf_config(&tenant_id) {
            // Check if path is whitelisted - skip WAF entirely
            if WafEngine::should_bypass(&waf_config, &path, &client_ip) {
                debug!("WAF bypassed for whitelisted path: {}", path);
                // Continue to routing without WAF evaluation
            } else {
            // Get cache and tenant generation for instant invalidation support
            let waf_cache = shared_routes.waf_cache();
            let generation = waf_cache.get_tenant_generation(&tenant_id);

            // Get trust profile for this IP (adaptive WAF threshold system)
            let trust_profile =
                trust_for(&shared_routes, state.as_ref(), &tenant_id, &client_ip).await;
            let trust_level = if trust_config.enabled {
                trust_profile.get_trust_level()
            } else {
                TrustLevel::Establishing // Neutral: the tenant's own threshold applies
            };

            // Calculate effective threshold based on trust level and configurable adjustments
            let base_threshold = waf_config.anomaly_threshold;
            let effective_threshold = if trust_config.enabled {
                trust_profile.effective_threshold(base_threshold, Some(&trust_config))
            } else {
                base_threshold
            };

            // Store effective threshold for Phase 2 evaluation
            waf_effective_threshold = Some(effective_threshold);

            // For Suspect/Malicious IPs, bypass cache and use stricter evaluation
            // This ensures attackers can't benefit from cached results
            let bypass_cache = matches!(trust_level, TrustLevel::Suspect | TrustLevel::Malicious);

            // Compute cache signature for this request (Phase 1 - no body)
            let query_string = req.uri().query();
            let waf_sig = WafResultCache::compute_signature(
                &tenant_id,
                &method,
                &path,
                query_string,
                &headers_for_profile,
                &client_ip,
                effective_threshold,
                None, // No body in Phase 1
                generation,
            );

            // Check cache first (unless bypassing for untrusted IPs)
            let (waf_result, cache_hit, anomaly_score) = if !bypass_cache {
                if let Some(cached) = waf_cache.get(waf_sig) {
                    (cached.result, true, cached.anomaly_score)
                } else {
                    // Cache miss - evaluate WAF rules with trust-adjusted threshold
                    let mut waf_ctx = WafRequestContext::from_headers(
                        &method,
                        &path,
                        &headers_for_profile,
                        &client_ip,
                    );

                    let result = WafEngine::evaluate_phase1_with_threshold(&waf_config, &mut waf_ctx, effective_threshold);
                    let score = waf_ctx.get_anomaly_score();

                    // Cache the result
                    waf_cache.put(waf_sig, result.clone(), score);
                    (result, false, score)
                }
            } else {
                // Bypass cache for untrusted IPs - evaluate with trust-adjusted threshold
                let mut waf_ctx = WafRequestContext::from_headers(
                    &method,
                    &path,
                    &headers_for_profile,
                    &client_ip,
                );

                let result = WafEngine::evaluate_phase1_with_threshold(&waf_config, &mut waf_ctx, effective_threshold);
                let score = waf_ctx.get_anomaly_score();

                debug!(
                    "WAF cache bypassed for untrusted IP {} (trust_level={:?}, effective_threshold={})",
                    client_ip, trust_level, effective_threshold
                );
                (result, false, score)
            };

            // Update trust profile based on WAF result
            // Key insight: warnings don't decrease trust, only blocks do
            let was_blocked = matches!(waf_result, WafResult::Block { .. });
            if trust_config.enabled {
                trust_profile.update_after_request(anomaly_score, was_blocked, &trust_config);
            }
            waf_phase1_score = anomaly_score;

            if cache_hit {
                debug!("WAF cache hit for tenant {} path {}", tenant_id, path);
            }

            match waf_result {
                WafResult::Block { rule_id, category, severity, message, matched_var, .. } => {
                    // Record metrics for WAF blocked requests
                    if let Some(ref rs) = state {
                        rs.increment_tenant_rps(&tenant_id);

                        let latency_us = start_time.elapsed().as_micros() as u64;

                        rs.record_request_metrics(RequestMetrics {
                            tenant_id: tenant_id.clone(),
                            route_id: format!("waf_blocked:{}", rule_id),
                            method: method.clone(),
                            status_code: 403,
                            bytes_in: 0,
                            bytes_out: 0,
                            latency_us,
                            is_error: false,
                            error_info: None,
                        });

                        rs.record_connection_profile(
                            &tenant_id,
                            &client_ip,
                            403,
                            0,
                            0,
                            &user_agent,
                            &headers_for_profile,
                            &format!("waf_blocked:{}", rule_id),
                            &path,
                        );

                        // Record WAF-specific metrics for dashboard
                        rs.record_waf_block(
                            &tenant_id,
                            &rule_id,
                            &category,
                            &format!("{:?}", severity),
                            &message,
                            &client_ip,
                            &path,
                        );
                    }

                    warn!(
                        "WAF blocked: {} for tenant {} - rule={}, category={}, severity={:?}, var={}, msg={}",
                        client_ip, tenant_id, rule_id, category, severity, matched_var, message
                    );
                    return Ok(proxy::error_response(
                        StatusCode::FORBIDDEN,
                        "Request blocked by security rules",
                    ));
                }
                WafResult::Score { anomaly_score, matches } => {
                    if !matches.is_empty() {
                        debug!(
                            "WAF Phase 1 scored {} for tenant {}: {} matches, score={}",
                            client_ip, tenant_id, matches.len(), anomaly_score
                        );
                    }

                    // Record anomaly score for distribution tracking
                    if anomaly_score > 0 {
                        if let Some(ref rs) = state {
                            rs.record_anomaly_score(&tenant_id, anomaly_score);
                        }
                    }

                    // Check for would_block matches (warn mode) and record metrics
                    if let Some(blocked) = matches.iter().find(|m| m.would_block) {
                        if let Some(ref rs) = state {
                            rs.record_waf_warn(
                                &tenant_id,
                                &blocked.rule_id,
                                &blocked.category,
                                &format!("{:?}", blocked.severity),
                                &blocked.message,
                                &client_ip,
                                &path,
                            );
                        }
                        info!(
                            "WAF would block (warn mode): {} for tenant {} - rule={}, category={}, severity={:?}",
                            client_ip, tenant_id, blocked.rule_id, blocked.category, blocked.severity
                        );
                    }
                    // Score continues - will be checked in Phase 2 after body read
                }
                WafResult::Allow => {
                    // No WAF matches, continue
                }
            }
            } // end match
            } // end else (not whitelisted)
        } // end if let Some(waf_config)
    }

    // Domain-first route lookup (with lazy loading)
    let route_result = shared_routes.find_route_for_request(
        &host,
        &path,
        state.as_ref(),
    ).await;

    // Handle route lookup result
    let (route, tenant_id) = match route_result {
        RouteResult::Found(route, tenant_id) => (route, tenant_id),
        RouteResult::UnknownDomain => {
            warn!("Rejected request: unknown domain {}", host);
            return Ok(proxy::error_response(
                StatusCode::FORBIDDEN,
                "Unknown domain",
            ));
        }
        RouteResult::TenantDisabled => {
            warn!("Rejected request: tenant disabled for {}", host);
            return Ok(proxy::error_response(
                StatusCode::SERVICE_UNAVAILABLE,
                "Tenant disabled",
            ));
        }
        RouteResult::NoMatchingRoute => {
            return Ok(proxy::error_response(
                StatusCode::NOT_FOUND,
                "No route found for this host/path",
            ));
        }
    };

    let route_id = route.id.clone();

    // TIER 0: Increment tenant-specific RPS gauge (global already incremented at start)
    if let Some(ref state) = state {
        state.increment_tenant_rps(&tenant_id);
    }

    // Track connection start (fire-and-forget gauge)
    if let Some(ref state) = state {
        state.try_increment_connections(&tenant_id);
    }

    // Check if this is a WebSocket upgrade request
    // Returns: (response, is_error, error_msg, upstream_url, bytes_in, bytes_out)
    let (mut response, is_error, error_msg, upstream_url, bytes_in, bytes_out) = if websocket::is_websocket_upgrade(&req) {
        // Get WebSocket sticky session config for this tenant
        let (ws_sticky_enabled, ws_sticky_ttl_secs) = shared_routes.get_ws_sticky_config(&tenant_id);

        // Select upstream - with sticky session support if enabled
        let (upstream, sticky_ip_hash) = if ws_sticky_enabled {
            // Use sticky session selection (checks Redis for existing mapping)
            match state.as_ref() {
                Some(s) => {
                    match websocket::select_websocket_with_sticky(
                        &route.load_balancer,
                        s.as_ref(),
                        &tenant_id,
                        &client_ip,
                        ws_sticky_ttl_secs,
                    ).await {
                        Some(result) => (result.upstream, Some(result.ip_hash)),
                        None => {
                            warn!("No healthy upstream available for WebSocket connection (sticky)");
                            if let Some(ref state) = state {
                                state.try_decrement_connections(&tenant_id);
                            }
                            return Ok(proxy::error_response(
                                StatusCode::SERVICE_UNAVAILABLE,
                                "No healthy upstream available for WebSocket",
                            ));
                        }
                    }
                }
                None => {
                    // No Redis state - fall back to normal selection
                    match route.load_balancer.select_for_websocket() {
                        Some(u) => (u, None),
                        None => {
                            warn!("No healthy upstream available for WebSocket connection");
                            if let Some(ref state) = state {
                                state.try_decrement_connections(&tenant_id);
                            }
                            return Ok(proxy::error_response(
                                StatusCode::SERVICE_UNAVAILABLE,
                                "No healthy upstream available for WebSocket",
                            ));
                        }
                    }
                }
            }
        } else {
            // Sticky sessions disabled - use normal selection
            match route.load_balancer.select_for_websocket() {
                Some(u) => (u, None),
                None => {
                    warn!("No healthy upstream available for WebSocket connection");
                    if let Some(ref state) = state {
                        state.try_decrement_connections(&tenant_id);
                    }
                    return Ok(proxy::error_response(
                        StatusCode::SERVICE_UNAVAILABLE,
                        "No healthy upstream available for WebSocket",
                    ));
                }
            }
        };

        // Extract Sec-WebSocket-Key for the handshake response (BEFORE moving req)
        let sec_key = match req.headers().get("sec-websocket-key") {
            Some(key) => match key.to_str() {
                Ok(s) => s.to_string(),
                Err(_) => {
                    if let Some(ref state) = state {
                        state.try_decrement_connections(&tenant_id);
                    }
                    return Ok(proxy::error_response(
                        StatusCode::BAD_REQUEST,
                        "Invalid Sec-WebSocket-Key header",
                    ));
                }
            },
            None => {
                if let Some(ref state) = state {
                    state.try_decrement_connections(&tenant_id);
                }
                return Ok(proxy::error_response(
                    StatusCode::BAD_REQUEST,
                    "Missing Sec-WebSocket-Key header",
                ));
            }
        };

        // Extract path/query for upstream URL (BEFORE moving req)
        let path_and_query = req
            .uri()
            .path_and_query()
            .map(|pq| pq.to_string())
            .unwrap_or_else(|| "/".to_string());

        let upstream_url = upstream.url.clone();
        let upstream_url_for_metrics = upstream_url.clone();
        let state_clone = state.clone();
        let tenant_id_clone = tenant_id.clone();

        // Get the upgrade future BEFORE moving req - this registers for upgrade
        let on_upgrade = hyper::upgrade::on(req);

        // Compute the Sec-WebSocket-Accept header value
        let accept_key = derive_accept_key(sec_key.as_bytes());

        // Build proper WebSocket upgrade response with required headers
        let ws_response = Response::builder()
            .status(StatusCode::SWITCHING_PROTOCOLS)
            .header("Upgrade", "websocket")
            .header("Connection", "Upgrade")
            .header("Sec-WebSocket-Accept", accept_key)
            .body(Empty::<Bytes>::new().map_err(|never| match never {}).boxed())
            .unwrap();

        // Spawn task to handle the WebSocket connection after upgrade completes
        tokio::spawn(async move {
            // Track WebSocket connection on upstream
            upstream.increment_websocket();

            if let Some(ref state) = state_clone {
                state.try_increment_websocket_connections(&tenant_id_clone);
            }

            // For sticky sessions: spawn TTL refresh task
            let connection_closed = std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
            let connection_closed_refresh = connection_closed.clone();

            if let (Some(ref state), Some(ref ip_hash)) = (&state_clone, &sticky_ip_hash) {
                let state_for_refresh = state.clone();
                let tenant_id_for_refresh = tenant_id_clone.clone();
                let ip_hash_for_refresh = ip_hash.clone();
                let ttl = ws_sticky_ttl_secs;

                tokio::spawn(async move {
                    let mut interval = tokio::time::interval(std::time::Duration::from_secs(60));
                    loop {
                        interval.tick().await;
                        if connection_closed_refresh.load(std::sync::atomic::Ordering::Relaxed) {
                            break;
                        }
                        // Refresh sticky session TTL
                        state_for_refresh
                            .refresh_ws_sticky_ttl(&tenant_id_for_refresh, &ip_hash_for_refresh, ttl)
                            .await;
                    }
                });
            }

            // Wait for the upgrade to complete (happens after response is sent)
            let result = match on_upgrade.await {
                Ok(upgraded) => {
                    websocket::handle_websocket_upgraded(upgraded, &upstream_url, &path_and_query).await
                }
                Err(e) => {
                    Err(format!("Upgrade failed: {}", e).into())
                }
            };

            // Signal TTL refresh task to stop
            connection_closed.store(true, std::sync::atomic::Ordering::Relaxed);

            // Decrement WebSocket counter
            upstream.decrement_websocket();

            if let Some(ref state) = state_clone {
                state.try_decrement_websocket_connections(&tenant_id_clone);
            }

            // Log errors (but don't mark upstream as failed - WebSocket disconnects are expected)
            if let Err(e) = result {
                warn!("WebSocket to {} closed with error: {}", upstream_url, e);
            }
        });

        // Return the proper 101 response - this triggers the upgrade
        (ws_response, false, None, upstream_url_for_metrics, 0u64, Some(0u64))
    } else {
        // Regular HTTP proxy with load balancing
        // Use per-tenant max_body_size from route's load balancer config
        let max_body_size = route.load_balancer.max_body_size;

        // Get WAF config for Phase 2 evaluation during body buffering
        let waf_params = shared_routes.get_waf_config(&tenant_id).map(|config| proxy::WafRequestParams {
            config,
            effective_threshold: waf_effective_threshold,
            phase1_score: waf_phase1_score,
            client_ip: client_ip.clone(),
        });

        // Get HTTP sticky session config for this tenant
        let (http_sticky_enabled, http_sticky_ttl_secs) = shared_routes.get_http_sticky_config(&tenant_id);

        // Select upstream with HTTP sticky session support if enabled
        let (sticky_upstream, sticky_ip_hash) = if http_sticky_enabled {
            match state.as_ref() {
                Some(s) => {
                    match proxy::select_http_with_sticky(
                        &route.load_balancer,
                        s.as_ref(),
                        &tenant_id,
                        &client_ip,
                        http_sticky_ttl_secs,
                    ).await {
                        Some(result) => (Some(result.upstream), Some(result.ip_hash)),
                        None => (None, None), // No upstreams - proxy will handle error
                    }
                }
                None => (None, None), // No Redis - fall back to normal selection
            }
        } else {
            (None, None) // Sticky disabled - use normal selection
        };

        let result = match (waf_params, sticky_upstream) {
            (Some(waf), Some(upstream)) => {
                // WAF + sticky session (pass trust-adjusted threshold for Phase 2)
                proxy::proxy_request_with_waf_and_sticky(req, &route, &proxy_client, max_body_size, remote_addr, waf, upstream).await
            }
            (Some(waf), None) => {
                // WAF only (pass trust-adjusted threshold for Phase 2)
                proxy::proxy_request_with_waf(req, &route, &proxy_client, max_body_size, remote_addr, waf).await
            }
            (None, Some(upstream)) => {
                // Sticky session only
                proxy::proxy_request_with_sticky(req, &route, &proxy_client, max_body_size, remote_addr, upstream).await
            }
            (None, None) => {
                // No WAF, no sticky - use regular proxy
                proxy::proxy_request(req, &route, &proxy_client, max_body_size, remote_addr).await
            }
        };

        match result {
            Ok(proxy::ProxyResult { response, bytes_in, bytes_out, waf_block, waf_warn, unhealthy_upstream, failover_upstream }) => {
                // Publish pub/sub if an upstream transitioned to Dead
                if let Some(ref upstream_url) = unhealthy_upstream {
                    if let Some(ref rs) = state {
                        let msg = serde_json::json!({
                            "action": "upstream_unhealthy",
                            "tenant_id": tenant_id,
                            "upstream_url": upstream_url
                        });
                        rs.publish("fh:routes:updates", &msg.to_string()).await;
                    }
                }

                // Update HTTP sticky session if failover occurred
                if http_sticky_enabled {
                    if let (Some(ref new_upstream_url), Some(ref ip_hash)) = (&failover_upstream, &sticky_ip_hash) {
                        if let Some(ref rs) = state {
                            rs.set_http_sticky(&tenant_id, ip_hash, new_upstream_url, http_sticky_ttl_secs).await;
                            info!(
                                "HTTP sticky session updated after failover: {} -> {} (tenant: {})",
                                client_ip, new_upstream_url, tenant_id
                            );
                        }
                    }
                }

                // If WAF Phase 2 blocked, record metrics
                if let Some(ref block_info) = waf_block {
                    if let Some(ref rs) = state {
                        let latency_us = start_time.elapsed().as_micros() as u64;

                        rs.record_request_metrics(RequestMetrics {
                            tenant_id: tenant_id.clone(),
                            route_id: format!("waf_blocked:{}", block_info.rule_id),
                            method: method.clone(),
                            status_code: 403,
                            bytes_in,
                            bytes_out: 0,
                            latency_us,
                            is_error: false,
                            error_info: None,
                        });

                        rs.record_connection_profile(
                            &tenant_id,
                            &client_ip,
                            403,
                            bytes_in,
                            0,
                            &user_agent,
                            &headers_for_profile,
                            &format!("waf_blocked:{}", block_info.rule_id),
                            &path,
                        );

                        // Record WAF-specific metrics for dashboard
                        rs.record_waf_block(
                            &tenant_id,
                            &block_info.rule_id,
                            &block_info.category,
                            &format!("{:?}", block_info.severity),
                            &block_info.message,
                            &client_ip,
                            &path,
                        );
                    }

                    warn!(
                        "WAF Phase 2 blocked: {} for tenant {} - rule={}, category={}, severity={:?}, var={}, msg={}",
                        client_ip, tenant_id, block_info.rule_id, block_info.category,
                        block_info.severity, block_info.matched_var, block_info.message
                    );

                    // Update trust profile - WAF Phase 2 block should demote trust
                    if shared_routes.get_trust_config(&tenant_id).unwrap_or_default().enabled {
                        trust_for(&shared_routes, state.as_ref(), &tenant_id, &client_ip)
                            .await
                            .record_waf_violation(&block_info.rule_id, &block_info.category);
                    }
                }

                // If WAF Phase 2 would have blocked (warn mode), record metrics
                if let Some(ref warn_info) = waf_warn {
                    if let Some(ref rs) = state {
                        // Record WAF warn metrics for dashboard visibility
                        rs.record_waf_warn(
                            &tenant_id,
                            &warn_info.rule_id,
                            &warn_info.category,
                            &format!("{:?}", warn_info.severity),
                            &warn_info.message,
                            &client_ip,
                            &path,
                        );
                    }
                }

                (response, false, None, String::new(), bytes_in, bytes_out)
            }
            Err(e) => {
                let error_msg = e.to_string();
                error!("Proxy error: {}", error_msg);
                (
                    proxy::error_response(StatusCode::BAD_GATEWAY, &format!("Proxy error: {}", e)),
                    true,
                    Some(error_msg),
                    String::new(), // Upstream URL not available without modifying proxy API
                    0u64,          // bytes_in unknown on error before buffering
                    Some(0u64),    // Error response is small
                )
            }
        }
    };

    // Extract response status code
    let status_code = response.status().as_u16();

    // Treat 5xx responses as errors for metrics (proxy may return Ok with 502/503)
    let is_error = is_error || status_code >= 500;

    // Record comprehensive metrics (fire-and-forget - spawns async task)
    if let Some(ref state) = state {
        let latency_us = start_time.elapsed().as_micros() as u64;

        // Build error info if this was an error
        let error_info = if is_error {
            let ts = std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap_or_default()
                .as_secs() as i64;

            // For 5xx responses without explicit error message, use status text
            let error_text = error_msg.unwrap_or_else(|| {
                response.status().canonical_reason().unwrap_or("Server Error").to_string()
            });

            Some(ErrorLogEntry {
                ts,
                method: method.clone(),
                path: path.clone(),
                host: host.clone(),
                status: status_code,
                error: error_text,
                upstream: upstream_url,
                route_id: route_id.clone(),
            })
        } else {
            None
        };

        state.record_request_metrics(RequestMetrics {
            tenant_id: tenant_id.clone(),
            route_id: route_id.clone(),
            method,
            status_code,
            bytes_in,
            bytes_out: bytes_out.unwrap_or(0), // 0 if Content-Length not present (chunked)
            latency_us,
            is_error,
            error_info,
        });

        // Record connection profile for per-IP behavioral tracking
        state.record_connection_profile(
            &tenant_id,
            &client_ip,
            status_code,
            bytes_in,
            bytes_out.unwrap_or(0),
            &user_agent,
            &headers_for_profile,
            &route_id,
            &path,
        );

        // Update trust behavioral signals every 10th request (minimize overhead)
        // This must happen AFTER record_connection_profile so signals are fresh
        let trust_cache = shared_routes.trust_cache();
        if let Ok(ip_addr) = client_ip.parse::<std::net::IpAddr>() {
            if let Some(trust_profile) = trust_cache.get(&tenant_id, &ip_addr) {
                let request_count = trust_profile
                    .clean_requests
                    .load(std::sync::atomic::Ordering::Relaxed)
                    + trust_profile
                        .warned_requests
                        .load(std::sync::atomic::Ordering::Relaxed)
                    + trust_profile
                        .blocked_requests
                        .load(std::sync::atomic::Ordering::Relaxed);

                // Sample every 10th request
                if request_count % 10 == 0 && request_count > 0 {
                    let profile_key = format!("{}:{}", tenant_id, client_ip);
                    if let Some(conn_profile) = state.connection_profiles().get(&profile_key) {
                        let signals = conn_profile.to_behavioral_signals();
                        trust_profile.update_behavioral(&signals);
                    }
                }
            }
        }
    }

    // Track connection end (fire-and-forget gauge)
    if let Some(ref state) = state {
        state.try_decrement_connections(&tenant_id);
    }

    // Inject license header if license is expired/unlicensed (beyond grace period)
    if let Some(header_value) = shared_routes.get_license_header() {
        response.headers_mut().insert(
            "X-Yaimbo-License",
            hyper::header::HeaderValue::from_static(header_value),
        );
    }

    Ok(response)
}
