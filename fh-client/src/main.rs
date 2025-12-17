mod config;
mod health;
mod loadbalancer;
mod proxy;
mod routes;
mod state;
mod websocket;

use bytes::Bytes;
use http_body_util::combinators::BoxBody;
use hyper::body::Incoming;
use hyper::server::conn::http1;
use hyper::service::service_fn;
use hyper::{Request, Response, StatusCode};
use hyper_util::rt::TokioIo;
use std::net::SocketAddr;
use std::path::Path;
use std::sync::Arc;
use std::time::Instant;
use tokio::net::TcpListener;
use tracing::{error, info, warn, Level};
use tracing_subscriber::FmtSubscriber;

use config::{new_shared_config, watch_config, Config, SharedConfig};
use health::HealthChecker;
use routes::{new_shared_routes, RouteResult, RouteSource, SharedRoutes};
use state::{new_shared_state, ErrorLogEntry, RedisState, RequestMetrics, SharedState};

const CONFIG_FILE: &str = "fh-client.config";

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    // Initialize logging
    let subscriber = FmtSubscriber::builder()
        .with_max_level(Level::INFO)
        .finish();
    tracing::subscriber::set_global_default(subscriber)?;

    info!("=== fh-client Reverse Proxy ===");

    // Load configuration
    let config = Config::load(Path::new(CONFIG_FILE))?;
    info!("Configuration loaded from: {}", CONFIG_FILE);
    info!("  Listen address: {}", config.server.listen_address);
    info!("  Tenant ID: {}", config.tenant.id);
    info!("  Redis: {}", config.redis.connection_string);
    info!("  Config file routes: {}", config.routes.len());

    // Log load balancer settings
    info!("Load balancer settings:");
    info!("  Dead upstream cooldown: {}s", config.loadbalancer.dead_upstream_cooldown);
    info!("  Failures until dead: {}", config.loadbalancer.failures_until_dead);
    info!("  Health check timeout: {}s", config.loadbalancer.health_check_timeout);
    info!("  Default health check interval: {}s", config.loadbalancer.default_health_check_interval);
    info!("  Max retries: {}", config.loadbalancer.max_retries);

    // Create health checker
    let health_checker = Arc::new(HealthChecker::new());

    // Create shared config for hot-reload
    let shared_config = new_shared_config(config.clone());

    // Start config file watcher
    watch_config(CONFIG_FILE.to_string(), shared_config.clone()).await?;

    // Create dynamic routes manager
    let shared_routes = new_shared_routes(&config);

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

                // Load legacy routes (for backward compatibility during migration)
                match shared_routes.load_from_redis(&state).await {
                    Ok(_) => {
                        // Routes loaded from Redis
                    }
                    Err(e) => {
                        warn!("Failed to load routes from Redis: {}. Using config file routes.", e);
                    }
                }

                // Start pub/sub subscription for route updates
                shared_routes
                    .clone()
                    .start_subscription(state.clone(), config.redis.routes_channel.clone())
                    .await;

                // Start health monitor for reconnection
                shared_routes.clone().start_health_monitor(state.clone()).await;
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
    let current_routes = shared_routes.get_routes();
    info!("Route configuration:");
    info!("  Source: {:?}", current_routes.source);
    info!("  Total routes: {}", current_routes.len());

    if current_routes.source == RouteSource::Redis {
        info!("  (Config file routes ignored - using Redis routes)");
    } else {
        info!("  (No Redis routes found - using config file routes)");
    }

    for route in current_routes.iter() {
        let lb = &route.load_balancer;
        if lb.is_load_balanced() {
            info!(
                "  Route {}: {} upstreams (load balanced)",
                route.path_prefix,
                lb.len()
            );
            for upstream in lb.upstreams() {
                info!(
                    "    - {} (weight: {}, status: {})",
                    upstream.url,
                    upstream.weight,
                    upstream.status()
                );
            }
            if lb.health_checks_enabled() {
                info!(
                    "    Health check: {} (interval: {:?})",
                    lb.health_check_path.as_deref().unwrap_or("none"),
                    lb.health_check_interval
                );
            }
        } else {
            let upstream_url = lb.upstreams().first().map(|u| u.url.as_str()).unwrap_or("none");
            info!("  Route {}: {}", route.path_prefix, upstream_url);
        }
    }

    // Start background health checker
    let load_balancers = current_routes.load_balancers();
    if load_balancers.iter().any(|lb| lb.health_checks_enabled()) {
        info!("Starting background health checker...");
        health_checker.clone().start_background_checks(load_balancers).await;
    } else {
        info!("No health checks configured - background health checker disabled");
    }

    // Parse listen address
    let addr: SocketAddr = config.server.listen_address.parse()?;

    // Start TCP listener
    let listener = TcpListener::bind(addr).await?;
    info!("Listening on {}", addr);

    // Accept connections
    loop {
        let (stream, remote_addr) = listener.accept().await?;
        let io = TokioIo::new(stream);

        let config = shared_config.clone();
        let state = redis_state.clone();
        let routes = shared_routes.clone();
        let health_checker = health_checker.clone();

        tokio::spawn(async move {
            let service = service_fn(move |req: Request<Incoming>| {
                let config = config.clone();
                let state = state.clone();
                let routes = routes.clone();
                let health_checker = health_checker.clone();
                async move { handle_request(req, config, state, routes, health_checker, remote_addr).await }
            });

            if let Err(e) = http1::Builder::new()
                .serve_connection(io, service)
                .with_upgrades()
                .await
            {
                error!("Error serving connection from {}: {}", remote_addr, e);
            }
        });
    }
}

async fn handle_request(
    req: Request<Incoming>,
    _shared_config: SharedConfig,
    state: Option<SharedState>,
    shared_routes: SharedRoutes,
    health_checker: Arc<HealthChecker>,
    remote_addr: SocketAddr,
) -> Result<Response<BoxBody<Bytes, hyper::Error>>, hyper::Error> {
    // Capture timing for latency metrics
    let start_time = Instant::now();

    // Capture request metadata for metrics
    let method = req.method().to_string();
    let path = req.uri().path().to_string();

    // Extract host from request
    let host = req
        .headers()
        .get("host")
        .and_then(|h| h.to_str().ok())
        .unwrap_or("localhost")
        .to_string();

    info!("{} {} {} {}", remote_addr, method, host, path);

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

    // Track connection start (fire-and-forget gauge)
    if let Some(ref state) = state {
        state.try_increment_connections(&tenant_id).await;
    }

    // Check if this is a WebSocket upgrade request
    let (response, is_error, error_msg, upstream_url) = if websocket::is_websocket_upgrade(&req) {
        // For WebSocket, select a healthy upstream (prefers Healthy over Suspected, never Dead)
        let upstream = match route.load_balancer.select_for_websocket() {
            Some(u) => u,
            None => {
                warn!("No healthy upstream available for WebSocket connection");
                // Decrement connection counter before early return
                if let Some(ref state) = state {
                    state.try_decrement_connections(&tenant_id).await;
                }
                return Ok(proxy::error_response(
                    StatusCode::SERVICE_UNAVAILABLE,
                    "No healthy upstream available for WebSocket",
                ));
            }
        };

        let upstream_url = upstream.url.clone();
        let upstream_url_for_metrics = upstream_url.clone();
        let state_clone = state.clone();
        let tenant_id_clone = tenant_id.clone();

        tokio::spawn(async move {
            // Track WebSocket connection on upstream
            upstream.increment_websocket();

            if let Some(ref state) = state_clone {
                state.try_increment_websocket_connections(&tenant_id_clone).await;
            }

            let result = websocket::handle_websocket_with_upstream(req, &upstream_url, state_clone.clone()).await;

            // Decrement WebSocket counter
            upstream.decrement_websocket();

            if let Some(ref state) = state_clone {
                state.try_decrement_websocket_connections(&tenant_id_clone).await;
            }

            // Log errors (but don't mark upstream as failed - WebSocket disconnects are expected)
            if let Err(e) = result {
                warn!("WebSocket to {} closed with error: {}", upstream_url, e);
            }
        });

        (proxy::empty_response(StatusCode::SWITCHING_PROTOCOLS), false, None, upstream_url_for_metrics)
    } else {
        // Regular HTTP proxy with load balancing
        // Use per-tenant max_body_size from route's load balancer config
        let max_body_size = route.load_balancer.max_body_size;

        match proxy::proxy_request(req, &route, health_checker, max_body_size, remote_addr).await {
            Ok(response) => (response, false, None, String::new()),
            Err(e) => {
                let error_msg = e.to_string();
                error!("Proxy error: {}", error_msg);
                (
                    proxy::error_response(StatusCode::BAD_GATEWAY, &format!("Proxy error: {}", e)),
                    true,
                    Some(error_msg),
                    String::new(), // Upstream URL not available without modifying proxy API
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
        let latency_ms = start_time.elapsed().as_millis() as u64;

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
            route_id,
            method,
            status_code,
            bytes_in: 0,  // Request body already consumed by proxy
            bytes_out: 0, // Response body streaming, size unknown here
            latency_ms,
            is_error,
            error_info,
        });
    }

    // Track connection end (fire-and-forget gauge)
    if let Some(ref state) = state {
        state.try_decrement_connections(&tenant_id).await;
    }

    Ok(response)
}
