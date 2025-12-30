use bytes::Bytes;
use http_body_util::{combinators::BoxBody, BodyExt, Full};
use hyper::body::Incoming;
use hyper::header::HOST;
use hyper::{Request, Response, StatusCode, Uri};
use hyper_rustls::HttpsConnectorBuilder;
use hyper_util::client::legacy::connect::HttpConnector;
use hyper_util::client::legacy::Client;
use hyper_util::rt::TokioExecutor;
use std::net::SocketAddr;
use std::str::FromStr;
use std::sync::Arc;
use std::time::Duration;
use tracing::{debug, error, info, warn};

use crate::health::{check_and_update_upstream, HealthChecker};
use crate::loadbalancer::Upstream;
use crate::routes::Route;
use crate::waf::{CompiledWafConfig, WafEngine, WafMode, WafRequestContext, WafResult};

/// WAF Phase 2 block result (returned when request is blocked after body inspection)
#[derive(Debug, Clone)]
pub struct WafBlockInfo {
    pub rule_id: String,
    pub category: String,
    pub severity: crate::waf::Severity,
    pub message: String,
    pub matched_var: String,
    pub matched_data: String,
}

/// Result of a proxy request including body size metrics
pub struct ProxyResult {
    pub response: Response<BoxBody<Bytes, hyper::Error>>,
    pub bytes_in: u64,
    pub bytes_out: Option<u64>, // None if Content-Length not present (chunked/streaming)
    pub waf_block: Option<WafBlockInfo>, // Set if WAF Phase 2 blocked the request
    pub waf_warn: Option<WafBlockInfo>, // Set if WAF Phase 2 would block in warn mode
}

/// Type alias for HTTPS connector
type HttpsConnector = hyper_rustls::HttpsConnector<HttpConnector>;

/// Headers that should not be forwarded (hop-by-hop headers)
const HOP_BY_HOP_HEADERS: &[&str] = &[
    "connection",
    "keep-alive",
    "proxy-authenticate",
    "proxy-authorization",
    "te",
    "trailers",
    "transfer-encoding",
    "upgrade",
];

/// Check if a header is a hop-by-hop header
fn is_hop_by_hop(header: &str) -> bool {
    HOP_BY_HOP_HEADERS
        .iter()
        .any(|h| h.eq_ignore_ascii_case(header))
}

/// Create a simple error response
pub fn error_response(status: StatusCode, message: &str) -> Response<BoxBody<Bytes, hyper::Error>> {
    Response::builder()
        .status(status)
        .body(
            Full::new(Bytes::from(message.to_string()))
                .map_err(|never| match never {})
                .boxed(),
        )
        .unwrap()
}

/// Buffer an incoming request body with size limit
/// Returns the buffered bytes and size, or an error response if the body is too large
pub async fn buffer_body(
    body: Incoming,
    max_size: usize,
) -> Result<(Bytes, u64), Response<BoxBody<Bytes, hyper::Error>>> {
    let collected = match body.collect().await {
        Ok(c) => c,
        Err(e) => {
            error!("Failed to read request body: {}", e);
            return Err(error_response(
                StatusCode::BAD_REQUEST,
                "Failed to read request body",
            ));
        }
    };

    let bytes = collected.to_bytes();

    if bytes.len() > max_size {
        warn!(
            "Request body too large: {} bytes (max: {} bytes)",
            bytes.len(),
            max_size
        );
        return Err(error_response(
            StatusCode::PAYLOAD_TOO_LARGE,
            &format!(
                "Request body {} bytes exceeds maximum {} bytes",
                bytes.len(),
                max_size
            ),
        ));
    }

    let size = bytes.len() as u64;
    Ok((bytes, size))
}

/// HTTPS-capable client type with Full<Bytes> body (for connection pooling with buffered bodies)
type HttpsClient = Client<HttpsConnector, Full<Bytes>>;

/// Shared proxy client with HTTPS support and connection pooling
pub struct ProxyClient {
    client: HttpsClient,
    health_checker: Arc<HealthChecker>,
}

impl ProxyClient {
    /// Create a new proxy client with HTTPS support and connection pooling
    pub fn new(health_checker: Arc<HealthChecker>) -> Self {
        // Build HTTPS connector with native root certificates
        let https = HttpsConnectorBuilder::new()
            .with_native_roots()
            .expect("Failed to load native root certificates")
            .https_or_http()
            .enable_http1()
            .build();

        // Build client with connection pooling
        // NOTE: pool_max_idle_per_host tuned for high RPS (20K+) load testing
        let client = Client::builder(TokioExecutor::new())
            .pool_idle_timeout(Duration::from_secs(90))
            .pool_max_idle_per_host(500)
            .build(https);

        Self {
            client,
            health_checker,
        }
    }

    /// Proxy a request using load balancing with retry
    /// Buffers the request body to enable retry on failover
    /// Returns ProxyResult with response and body size metrics
    /// If waf_params is provided, runs WAF Phase 2 evaluation after body buffering
    pub async fn proxy_request(
        &self,
        req: Request<Incoming>,
        route: &Route,
        max_body_size: usize,
        client_addr: SocketAddr,
        waf_params: Option<(Arc<CompiledWafConfig>, Option<&mut WafRequestContext>)>,
    ) -> Result<ProxyResult, Box<dyn std::error::Error + Send + Sync>>
    {
        let lb = &route.load_balancer;

        // Split request into parts and body
        let (parts, body) = req.into_parts();

        // Buffer the body (enables retry on failover) and capture size for metrics
        let (body_bytes, bytes_in) = match buffer_body(body, max_body_size).await {
            Ok(result) => result,
            Err(error_response) => return Ok(ProxyResult {
                response: error_response,
                bytes_in: 0,
                bytes_out: Some(0), // Error responses have small known size
                waf_block: None,
                waf_warn: None,
            }),
        };

        if bytes_in > 0 {
            info!(
                "Buffered request body: {} bytes for {} {}",
                bytes_in,
                parts.method,
                parts.uri
            );
        }

        // Track WAF warn info for metrics (warn mode only)
        let mut waf_warn_info: Option<WafBlockInfo> = None;

        // WAF Phase 2 evaluation (after body is available)
        if let Some((waf_config, waf_ctx_opt)) = waf_params {
            // Get content-type for body parsing
            let content_type = parts.headers
                .get(hyper::header::CONTENT_TYPE)
                .and_then(|v| v.to_str().ok());

            // Create a fresh context with body data if one wasn't provided
            let mut owned_ctx;
            let waf_ctx = if let Some(ctx) = waf_ctx_opt {
                // Parse POST args into existing context
                ctx.parse_post_args(&body_bytes, content_type);
                ctx.set_body(&body_bytes);
                ctx
            } else {
                // Create new context with body
                let headers_vec: Vec<(String, String)> = parts.headers.iter()
                    .filter_map(|(k, v)| v.to_str().ok().map(|v| (k.as_str().to_string(), v.to_string())))
                    .collect();
                // Include query string for ARGS parsing
                let uri_with_query = parts.uri.path_and_query()
                    .map(|pq| pq.as_str())
                    .unwrap_or(parts.uri.path());
                owned_ctx = WafRequestContext::from_headers(
                    &parts.method.to_string(),
                    uri_with_query,
                    &headers_vec,
                    &client_addr.ip().to_string(),
                );
                owned_ctx.parse_post_args(&body_bytes, content_type);
                owned_ctx.set_body(&body_bytes);
                &mut owned_ctx
            };

            // Run Phase 2 evaluation
            let waf_result = WafEngine::evaluate_phase2(&waf_config, waf_ctx);

            match waf_result {
                WafResult::Block { rule_id, category, severity, message, matched_data, matched_var } => {
                    // Check mode - only actually block if in block mode
                    if waf_config.mode == WafMode::Block {
                        warn!(
                            "WAF Phase 2 blocked request: rule={}, category={}, severity={:?}, var={}, msg={}",
                            rule_id, category, severity, matched_var, message
                        );
                        return Ok(ProxyResult {
                            response: error_response(StatusCode::FORBIDDEN, "Request blocked by security rules"),
                            bytes_in,
                            bytes_out: Some(0),
                            waf_block: Some(WafBlockInfo {
                                rule_id,
                                category,
                                severity,
                                message,
                                matched_var,
                                matched_data,
                            }),
                            waf_warn: None,
                        });
                    } else {
                        // Warn mode - log but continue, and capture warn info for metrics
                        warn!(
                            "WAF Phase 2 would block (warn mode): rule={}, category={}, severity={:?}, var={}, msg={}",
                            rule_id, category, severity, matched_var, message
                        );
                        waf_warn_info = Some(WafBlockInfo {
                            rule_id,
                            category,
                            severity,
                            message,
                            matched_var,
                            matched_data,
                        });
                    }
                }
                WafResult::Score { anomaly_score, matches } => {
                    if !matches.is_empty() {
                        debug!(
                            "WAF Phase 2 scored: {} matches, total score={}",
                            matches.len(), anomaly_score
                        );

                        // Check for would_block matches (warn mode blocks)
                        if let Some(blocked) = matches.iter().find(|m| m.would_block) {
                            waf_warn_info = Some(WafBlockInfo {
                                rule_id: blocked.rule_id.clone(),
                                category: blocked.category.clone(),
                                severity: blocked.severity,
                                message: blocked.message.clone(),
                                matched_var: blocked.matched_var.clone(),
                                matched_data: blocked.matched_data.clone(),
                            });
                        }
                    }
                }
                WafResult::Allow => {}
            }
        }

        // Select first upstream
        let upstream = match lb.select() {
            Some(u) => u,
            None => {
                error!("No upstreams available for route {}", route.path_prefix);
                return Ok(ProxyResult {
                    response: error_response(StatusCode::BAD_GATEWAY, "No upstream servers available"),
                    bytes_in,
                    bytes_out: Some(0),
                    waf_block: None,
                    waf_warn: waf_warn_info,
                });
            }
        };

        debug!(
            "Selected upstream {} for route {}",
            upstream.url, route.path_prefix
        );

        // Try the request with the buffered body
        let result = self.do_proxy_request(&parts, &body_bytes, &upstream, client_addr).await;

        match result {
            Ok((response, bytes_out)) => {
                // Success - mark upstream healthy and return
                upstream.mark_success();
                Ok(ProxyResult { response, bytes_in, bytes_out, waf_block: None, waf_warn: waf_warn_info })
            }
            Err(e) => {
                warn!(
                    "Request to {} failed: {}. Attempting failover...",
                    upstream.url, e
                );

                // Perform immediate health check on the failed upstream
                let health_ok = check_and_update_upstream(
                    &self.health_checker,
                    &upstream,
                    lb.health_check_path.as_deref(),
                    lb.health_check_timeout,
                )
                .await;

                if health_ok {
                    // Server is actually healthy - this was a transient failure
                    // Return the original error to the client
                    debug!(
                        "Upstream {} passed health check - transient failure",
                        upstream.url
                    );
                    return Err(e);
                }

                // Health check failed - try failover if retries are enabled
                if lb.max_retries == 0 {
                    return Err(e);
                }

                // Try to find another upstream
                let next_upstream = match lb.select_next_excluding(&upstream.url) {
                    Some(u) => u,
                    None => {
                        warn!("No other upstreams available for failover");
                        return Ok(ProxyResult {
                            response: error_response(StatusCode::BAD_GATEWAY, "All upstream servers are unavailable"),
                            bytes_in,
                            bytes_out: Some(0),
                            waf_block: None,
                            waf_warn: waf_warn_info,
                        });
                    }
                };

                debug!(
                    "Failing over to upstream {} for route {}",
                    next_upstream.url, route.path_prefix
                );

                // Retry on the next upstream - body_bytes can be reused since it's cloneable
                match self.do_proxy_request(&parts, &body_bytes, &next_upstream, client_addr).await {
                    Ok((response, bytes_out)) => {
                        next_upstream.mark_success();
                        Ok(ProxyResult { response, bytes_in, bytes_out, waf_block: None, waf_warn: waf_warn_info })
                    }
                    Err(retry_err) => {
                        warn!(
                            "Retry to {} also failed: {}",
                            next_upstream.url, retry_err
                        );
                        next_upstream.mark_failure();

                        Ok(ProxyResult {
                            response: error_response(StatusCode::BAD_GATEWAY, "All upstream servers failed"),
                            bytes_in,
                            bytes_out: Some(0),
                            waf_block: None,
                            waf_warn: waf_warn_info,
                        })
                    }
                }
            }
        }
    }

    /// Internal method to send a request to a specific upstream with buffered body
    /// Returns the response and bytes_out (from Content-Length if available)
    async fn do_proxy_request(
        &self,
        parts: &http::request::Parts,
        body_bytes: &Bytes,
        upstream: &Arc<Upstream>,
        client_addr: SocketAddr,
    ) -> Result<(Response<BoxBody<Bytes, hyper::Error>>, Option<u64>), Box<dyn std::error::Error + Send + Sync>>
    {
        // Parse upstream URL
        let upstream_uri: Uri = upstream.url.parse()?;
        let upstream_host = upstream_uri.host().ok_or("No host in upstream URL")?;
        // Fix port detection: use 443 for https, 80 for http
        let upstream_port = upstream_uri.port_u16().unwrap_or_else(|| {
            match upstream_uri.scheme_str() {
                Some("https") => 443,
                _ => 80,
            }
        });

        // Build the new URI
        let path_and_query = parts
            .uri
            .path_and_query()
            .map(|pq| pq.as_str())
            .unwrap_or("/");

        let new_uri = format!(
            "{}://{}:{}{}",
            upstream_uri.scheme_str().unwrap_or("http"),
            upstream_host,
            upstream_port,
            path_and_query
        );

        debug!("Proxying request to: {}", new_uri);

        // Build the request with the buffered body
        let mut builder = Request::builder()
            .method(parts.method.clone())
            .uri(Uri::from_str(&new_uri)?);

        // Copy headers (excluding hop-by-hop and X-Forwarded-* which we'll set ourselves)
        // IMPORTANT: Preserve original Host header for transparent proxying
        for (key, value) in parts.headers.iter() {
            let key_str = key.as_str();
            if !is_hop_by_hop(key_str)
                && !key_str.eq_ignore_ascii_case("x-forwarded-for")
                && !key_str.eq_ignore_ascii_case("x-forwarded-proto")
                && !key_str.eq_ignore_ascii_case("x-forwarded-host")
                && !key_str.eq_ignore_ascii_case("via")
            {
                builder = builder.header(key, value);
            }
        }

        // Add X-Forwarded-Host with original Host value (before we might modify anything)
        if let Some(host) = parts.headers.get(HOST) {
            builder = builder.header("X-Forwarded-Host", host);
        }

        // Chain X-Forwarded-For: append our client's IP to the existing chain
        let client_ip = client_addr.ip().to_string();
        let xff = match parts.headers.get("x-forwarded-for") {
            Some(existing) => format!("{}, {}", existing.to_str().unwrap_or(""), client_ip),
            None => client_ip,
        };
        builder = builder.header("X-Forwarded-For", xff);

        // Set X-Forwarded-Proto (preserve from upstream if present, otherwise set to http)
        let proto = parts
            .headers
            .get("x-forwarded-proto")
            .and_then(|v| v.to_str().ok())
            .unwrap_or("http");
        builder = builder.header("X-Forwarded-Proto", proto);

        // Add Via header per RFC 7230 (identifies proxy in the chain)
        let via = match parts.headers.get("via") {
            Some(existing) => format!("{}, 1.1 fh-client", existing.to_str().unwrap_or("")),
            None => "1.1 fh-client".to_string(),
        };
        builder = builder.header("Via", via);

        // Use Full<Bytes> body - cloneable for retries
        let req = builder.body(Full::new(body_bytes.clone()))?;

        // Forward the request using the shared HTTPS-capable client with connection pooling
        let response = self.client.request(req).await?;

        // Build the response, removing hop-by-hop headers
        let (resp_parts, body) = response.into_parts();

        // Extract Content-Length for bytes_out metric (None for chunked/streaming responses)
        let bytes_out = resp_parts.headers
            .get(hyper::header::CONTENT_LENGTH)
            .and_then(|v| v.to_str().ok())
            .and_then(|s| s.parse::<u64>().ok());

        let mut response_builder = Response::builder().status(resp_parts.status);

        for (key, value) in resp_parts.headers.iter() {
            if !is_hop_by_hop(key.as_str()) {
                response_builder = response_builder.header(key, value);
            }
        }

        let response = response_builder.body(body.map_err(|e| e).boxed())?;

        Ok((response, bytes_out))
    }
}

/// Proxy an HTTP request to an upstream server using a shared ProxyClient
/// The client should be created once during startup and reused for all requests
/// Returns ProxyResult with response and body size metrics
pub async fn proxy_request(
    req: Request<Incoming>,
    route: &Route,
    client: &ProxyClient,
    max_body_size: usize,
    client_addr: SocketAddr,
) -> Result<ProxyResult, Box<dyn std::error::Error + Send + Sync>> {
    client.proxy_request(req, route, max_body_size, client_addr, None).await
}

/// Proxy an HTTP request with WAF Phase 2 body inspection
/// The WAF context should already have Phase 1 data from main.rs
pub async fn proxy_request_with_waf(
    req: Request<Incoming>,
    route: &Route,
    client: &ProxyClient,
    max_body_size: usize,
    client_addr: SocketAddr,
    waf_config: Arc<CompiledWafConfig>,
) -> Result<ProxyResult, Box<dyn std::error::Error + Send + Sync>> {
    client.proxy_request(req, route, max_body_size, client_addr, Some((waf_config, None))).await
}
