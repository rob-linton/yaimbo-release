// WafBlockInfo.matched_data and HttpStickyResult.is_new_selection for future logging
#![allow(dead_code)]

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
use crate::loadbalancer::{HealthStatus, LoadBalancer, Upstream};
use crate::routes::Route;
use crate::state::RedisState;
use crate::waf::{CompiledWafConfig, WafEngine, WafMode, WafRequestContext, WafResponseContext, WafResult};

/// WAF block result (returned when request/response is blocked by WAF rules)
#[derive(Debug, Clone)]
pub struct WafBlockInfo {
    pub rule_id: String,
    pub category: String,
    pub severity: crate::waf::Severity,
    pub message: String,
    pub matched_var: String,
    pub matched_data: String,
    /// Which phase blocked (1, 2, 3, or 4)
    pub phase: u8,
}

/// Internal result from do_proxy_request
struct InternalProxyResult {
    response: Response<BoxBody<Bytes, hyper::Error>>,
    bytes_out: Option<u64>,
    /// WAF Phase 3/4 block info (if blocked)
    waf_block: Option<WafBlockInfo>,
}

/// Result of a proxy request including body size metrics
pub struct ProxyResult {
    pub response: Response<BoxBody<Bytes, hyper::Error>>,
    pub bytes_in: u64,
    pub bytes_out: Option<u64>, // None if Content-Length not present (chunked/streaming)
    pub waf_block: Option<WafBlockInfo>, // Set if WAF Phase 2 blocked the request
    pub waf_warn: Option<WafBlockInfo>, // Set if WAF Phase 2 would block in warn mode
    pub unhealthy_upstream: Option<String>, // Set if an upstream just transitioned to Dead
    pub failover_upstream: Option<String>, // Set if request failed over to a different upstream (for sticky session updates)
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

// ============================================================================
// Response buffering for Phase 3/4 WAF evaluation
// ============================================================================

/// Content types that should never be buffered for Phase 4 inspection
/// These are typically large, binary, or streaming content
const STREAMING_CONTENT_TYPES: &[&str] = &[
    "video/",
    "audio/",
    "image/",
    "application/octet-stream",
    "application/zip",
    "application/gzip",
    "application/x-tar",
    "application/pdf",
    "font/",
];

/// Determine if a response should be buffered for Phase 4 WAF inspection
///
/// Returns false (skip buffering) for:
/// - WebSocket upgrade responses (101 Switching Protocols)
/// - Streaming content types (video/*, audio/*, image/*, etc.)
/// - Responses larger than max_body_size (based on Content-Length)
/// - Chunked responses without Content-Length (unknown size)
///
/// Phase 4 buffering is opt-in and has significant performance impact.
pub fn should_buffer_response(
    status: StatusCode,
    headers: &http::HeaderMap,
    max_body_size: usize,
) -> bool {
    // Skip WebSocket upgrades - these are long-lived connections
    if status == StatusCode::SWITCHING_PROTOCOLS {
        debug!("Skipping Phase 4: WebSocket upgrade response");
        return false;
    }

    // Skip 204 No Content and 304 Not Modified (no body)
    if status == StatusCode::NO_CONTENT || status == StatusCode::NOT_MODIFIED {
        return false;
    }

    // Skip streaming content types
    if let Some(content_type) = headers.get(hyper::header::CONTENT_TYPE) {
        if let Ok(ct_str) = content_type.to_str() {
            let ct_lower = ct_str.to_lowercase();
            for prefix in STREAMING_CONTENT_TYPES {
                if ct_lower.starts_with(prefix) {
                    debug!(content_type = %ct_str, "Skipping Phase 4: streaming content type");
                    return false;
                }
            }
        }
    }

    // Check Content-Length - skip if too large or missing (chunked)
    if let Some(content_length) = headers.get(hyper::header::CONTENT_LENGTH) {
        if let Ok(len_str) = content_length.to_str() {
            if let Ok(len) = len_str.parse::<usize>() {
                if len > max_body_size {
                    debug!(
                        content_length = len,
                        max_body_size = max_body_size,
                        "Skipping Phase 4: response too large"
                    );
                    return false;
                }
                // Size is within limits - buffer it
                return true;
            }
        }
    }

    // No Content-Length header (likely chunked/streaming) - skip buffering
    // We can't know the size upfront, and streaming responses shouldn't be buffered
    debug!("Skipping Phase 4: no Content-Length (chunked/streaming response)");
    false
}

/// Buffer a response body for Phase 4 WAF inspection
///
/// Returns Ok(bytes) if buffering succeeds within size limit.
/// Returns Err(()) if buffering fails or exceeds limit.
///
/// This function is only called when should_buffer_response() returns true,
/// so we know Content-Length is present and within limits.
pub async fn buffer_response_body(
    body: Incoming,
    max_size: usize,
) -> Result<Bytes, ()> {
    let collected = match body.collect().await {
        Ok(c) => c,
        Err(e) => {
            warn!("Failed to buffer response body for Phase 4: {}", e);
            return Err(());
        }
    };

    let bytes = collected.to_bytes();

    // Double-check size (Content-Length may have been inaccurate)
    if bytes.len() > max_size {
        warn!(
            "Response body {} bytes exceeds max {} bytes for Phase 4",
            bytes.len(),
            max_size
        );
        return Err(());
    }

    Ok(bytes)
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
    ///
    /// # Errors
    /// Returns an error if native root certificates cannot be loaded.
    /// This can happen on minimal container images without CA certificates installed.
    pub fn new(health_checker: Arc<HealthChecker>) -> Result<Self, String> {
        // Build HTTPS connector with native root certificates
        let https = HttpsConnectorBuilder::new()
            .with_native_roots()
            .map_err(|e| format!("Failed to load native root certificates: {}. Ensure CA certificates are installed (e.g., ca-certificates package).", e))?
            .https_or_http()
            .enable_http1()
            .build();

        // Build client with connection pooling
        // NOTE: pool_max_idle_per_host tuned for high RPS (20K+) load testing
        let client = Client::builder(TokioExecutor::new())
            .pool_idle_timeout(Duration::from_secs(90))
            .pool_max_idle_per_host(500)
            .build(https);

        Ok(Self {
            client,
            health_checker,
        })
    }

    /// Proxy a request using load balancing with retry
    /// Buffers the request body to enable retry on failover
    /// Returns ProxyResult with response and body size metrics
    /// If waf_params is provided, runs WAF Phase 2 evaluation after body buffering
    /// The optional i32 in waf_params is the trust-adjusted effective threshold
    /// If initial_upstream is provided, uses it instead of calling lb.select() (for sticky sessions)
    pub async fn proxy_request(
        &self,
        req: Request<Incoming>,
        route: &Route,
        max_body_size: usize,
        client_addr: SocketAddr,
        waf_params: Option<(Arc<CompiledWafConfig>, Option<&mut WafRequestContext>, Option<i32>)>,
        initial_upstream: Option<Arc<Upstream>>,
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
                unhealthy_upstream: None,
                failover_upstream: None,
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

        // Track request anomaly score from Phase 1/2 for continuity to Phase 3/4
        let mut request_anomaly_score: i32 = 0;

        // Extract WAF config for Phase 3/4 (after Phase 2 consumes waf_params)
        let waf_config_for_response: Option<Arc<CompiledWafConfig>> = waf_params.as_ref().map(|(c, _, _)| c.clone());

        // WAF Phase 2 evaluation (after body is available)
        if let Some((waf_config, waf_ctx_opt, effective_threshold)) = waf_params {
            // Check if path is whitelisted - skip Phase 2 entirely
            let path = parts.uri.path();
            let client_ip = client_addr.ip().to_string();
            if WafEngine::should_bypass(&waf_config, path, &client_ip) {
                debug!("WAF Phase 2 bypassed for whitelisted path: {}", path);
                // Continue without Phase 2 evaluation
            } else {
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

            // Run Phase 2 evaluation with trust-adjusted threshold if provided
            let waf_result = if let Some(threshold) = effective_threshold {
                WafEngine::evaluate_phase2_with_threshold(&waf_config, waf_ctx, threshold)
            } else {
                WafEngine::evaluate_phase2(&waf_config, waf_ctx)
            };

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
                                phase: 2,
                            }),
                            waf_warn: None,
                            unhealthy_upstream: None,
                            failover_upstream: None,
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
                            phase: 2,
                        });
                    }
                }
                WafResult::Score { anomaly_score, matches } => {
                    // Capture anomaly score for Phase 3/4 continuity
                    request_anomaly_score = anomaly_score;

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
                                phase: 2,
                            });
                        }
                    }
                }
                WafResult::Allow => {}
            }
            } // end else (not whitelisted)
        } // end if let Some(waf_params)

        // Select first upstream (use provided initial_upstream for sticky sessions, or lb.select())
        let upstream = match initial_upstream {
            Some(u) => u,
            None => match lb.select() {
                Some(u) => u,
                None => {
                    error!("No upstreams available for route {}", route.path_prefix);
                    return Ok(ProxyResult {
                        response: error_response(StatusCode::BAD_GATEWAY, "No upstream servers available"),
                        bytes_in,
                        bytes_out: Some(0),
                        waf_block: None,
                        waf_warn: waf_warn_info,
                        unhealthy_upstream: None,
                        failover_upstream: None,
                    });
                }
            }
        };

        debug!(
            "Selected upstream {} for route {}",
            upstream.url, route.path_prefix
        );

        // Try the request with the buffered body
        let result = self.do_proxy_request(
            &parts,
            &body_bytes,
            &upstream,
            client_addr,
            waf_config_for_response.as_deref(),
            max_body_size,
            request_anomaly_score,
        ).await;

        match result {
            Ok(InternalProxyResult { response, bytes_out, waf_block }) => {
                // Success - mark upstream healthy and return
                upstream.mark_success();
                // Use Phase 3/4 waf_block if present, otherwise use Phase 2 waf_warn as waf_warn
                Ok(ProxyResult { response, bytes_in, bytes_out, waf_block, waf_warn: waf_warn_info, unhealthy_upstream: None, failover_upstream: None })
            }
            Err(e) => {
                warn!(
                    "Request to {} failed: {}. Attempting failover...",
                    upstream.url, e
                );

                // Perform immediate health check on the failed upstream
                let health_result = check_and_update_upstream(
                    &self.health_checker,
                    &upstream,
                    lb.health_check_path.as_deref(),
                    lb.health_check_timeout,
                )
                .await;

                // Track if any upstream became dead for pub/sub notification
                let mut unhealthy_upstream = health_result.became_dead;

                if health_result.healthy {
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
                            unhealthy_upstream,
                            failover_upstream: None,
                        });
                    }
                };

                debug!(
                    "Failing over to upstream {} for route {}",
                    next_upstream.url, route.path_prefix
                );

                // Retry on the next upstream - body_bytes can be reused since it's cloneable
                match self.do_proxy_request(
                    &parts,
                    &body_bytes,
                    &next_upstream,
                    client_addr,
                    waf_config_for_response.as_deref(),
                    max_body_size,
                    request_anomaly_score,
                ).await {
                    Ok(InternalProxyResult { response, bytes_out, waf_block }) => {
                        next_upstream.mark_success();
                        // Set failover_upstream so caller can update sticky session mapping
                        Ok(ProxyResult { response, bytes_in, bytes_out, waf_block, waf_warn: waf_warn_info, unhealthy_upstream, failover_upstream: Some(next_upstream.url.clone()) })
                    }
                    Err(retry_err) => {
                        warn!(
                            "Retry to {} also failed: {}",
                            next_upstream.url, retry_err
                        );
                        // Check if retry upstream also became dead
                        let retry_status_before = next_upstream.status();
                        let retry_new_status = next_upstream.mark_failure();
                        if retry_status_before != crate::loadbalancer::HealthStatus::Dead
                            && retry_new_status == crate::loadbalancer::HealthStatus::Dead
                            && unhealthy_upstream.is_none()
                        {
                            unhealthy_upstream = Some(next_upstream.url.clone());
                        }

                        Ok(ProxyResult {
                            response: error_response(StatusCode::BAD_GATEWAY, "All upstream servers failed"),
                            bytes_in,
                            bytes_out: Some(0),
                            waf_block: None,
                            waf_warn: waf_warn_info,
                            unhealthy_upstream,
                            failover_upstream: None,
                        })
                    }
                }
            }
        }
    }

    /// Internal method to send a request to a specific upstream with buffered body
    /// Returns InternalProxyResult with response, bytes_out, and optional WAF block info
    /// If waf_config is provided, runs Phase 3/4 evaluation on the response
    /// request_anomaly_score carries the score from Phase 1/2 for score continuity
    async fn do_proxy_request(
        &self,
        parts: &http::request::Parts,
        body_bytes: &Bytes,
        upstream: &Arc<Upstream>,
        client_addr: SocketAddr,
        waf_config: Option<&CompiledWafConfig>,
        max_body_size: usize,
        request_anomaly_score: i32,
    ) -> Result<InternalProxyResult, Box<dyn std::error::Error + Send + Sync>>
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

        // WAF Phase 3/4 evaluation (response inspection)
        if let Some(config) = waf_config {
            // Convert headers for WAF context
            let headers_vec: Vec<(String, String)> = resp_parts.headers.iter()
                .filter_map(|(k, v)| v.to_str().ok().map(|v| (k.as_str().to_string(), v.to_string())))
                .collect();

            // Get protocol version from response (e.g., "HTTP/1.1")
            let protocol = format!("{:?}", resp_parts.version);

            // Phase 3: Response header inspection
            if config.phase3_enabled && !config.phase3_rules.is_empty() {
                let mut response_ctx = WafResponseContext::from_response_parts_with_score(
                    resp_parts.status.as_u16(),
                    &protocol,
                    &headers_vec,
                    request_anomaly_score,
                );

                let phase3_result = WafEngine::evaluate_phase3(config, &mut response_ctx);

                match phase3_result {
                    WafResult::Block { rule_id, category, severity, message, matched_var, matched_data } => {
                        if config.mode == WafMode::Block {
                            warn!(
                                "WAF Phase 3 blocked response: rule={}, category={}, severity={:?}, var={}, msg={}",
                                rule_id, category, severity, matched_var, message
                            );
                            // Drop the body and return 502 with block info
                            drop(body);
                            return Ok(InternalProxyResult {
                                response: error_response(StatusCode::BAD_GATEWAY, "Response blocked by security rules"),
                                bytes_out: Some(0),
                                waf_block: Some(WafBlockInfo {
                                    rule_id,
                                    category,
                                    severity,
                                    message,
                                    matched_var,
                                    matched_data,
                                    phase: 3,
                                }),
                            });
                        } else {
                            warn!(
                                "WAF Phase 3 would block response (warn mode): rule={}, category={}, msg={}",
                                rule_id, category, message
                            );
                        }
                    }
                    _ => {}
                }
            }

            // Phase 4: Response body inspection (if enabled and body should be buffered)
            if config.phase4_enabled
                && !config.phase4_rules.is_empty()
                && should_buffer_response(resp_parts.status, &resp_parts.headers, max_body_size)
            {
                // Buffer the response body for inspection
                match buffer_response_body(body, max_body_size).await {
                    Ok(body_bytes) => {
                        let mut response_ctx = WafResponseContext::from_response_parts_with_score(
                            resp_parts.status.as_u16(),
                            &protocol,
                            &headers_vec,
                            request_anomaly_score,
                        );
                        response_ctx.set_body(&body_bytes);

                        let phase4_result = WafEngine::evaluate_phase4(config, &mut response_ctx);

                        match phase4_result {
                            WafResult::Block { rule_id, category, severity, message, matched_var, matched_data } => {
                                if config.mode == WafMode::Block {
                                    warn!(
                                        "WAF Phase 4 blocked response: rule={}, category={}, severity={:?}, var={}, msg={}",
                                        rule_id, category, severity, matched_var, message
                                    );
                                    return Ok(InternalProxyResult {
                                        response: error_response(StatusCode::BAD_GATEWAY, "Response blocked by security rules"),
                                        bytes_out: Some(0),
                                        waf_block: Some(WafBlockInfo {
                                            rule_id,
                                            category,
                                            severity,
                                            message,
                                            matched_var,
                                            matched_data,
                                            phase: 4,
                                        }),
                                    });
                                } else {
                                    warn!(
                                        "WAF Phase 4 would block response (warn mode): rule={}, category={}, msg={}",
                                        rule_id, category, message
                                    );
                                }
                            }
                            _ => {}
                        }

                        // Return the buffered body (Phase 4 didn't block)
                        let mut response_builder = Response::builder().status(resp_parts.status);
                        for (key, value) in resp_parts.headers.iter() {
                            if !is_hop_by_hop(key.as_str()) {
                                response_builder = response_builder.header(key, value);
                            }
                        }
                        let response = response_builder.body(
                            Full::new(body_bytes).map_err(|never| match never {}).boxed()
                        )?;
                        return Ok(InternalProxyResult {
                            response,
                            bytes_out,
                            waf_block: None,
                        });
                    }
                    Err(()) => {
                        // Buffering failed - skip Phase 4 and stream the response
                        // This shouldn't happen since we checked Content-Length, but handle gracefully
                        warn!("Phase 4 body buffering failed, streaming response without inspection");
                        // We consumed the body trying to buffer it, so we need to return an error
                        return Ok(InternalProxyResult {
                            response: error_response(StatusCode::BAD_GATEWAY, "Response body buffering failed"),
                            bytes_out: Some(0),
                            waf_block: None,
                        });
                    }
                }
            }
        }

        // Default path: stream response without Phase 4 buffering
        let mut response_builder = Response::builder().status(resp_parts.status);

        for (key, value) in resp_parts.headers.iter() {
            if !is_hop_by_hop(key.as_str()) {
                response_builder = response_builder.header(key, value);
            }
        }

        let response = response_builder.body(body.map_err(|e| e).boxed())?;

        Ok(InternalProxyResult {
            response,
            bytes_out,
            waf_block: None,
        })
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
    client.proxy_request(req, route, max_body_size, client_addr, None, None).await
}

/// Proxy an HTTP request with WAF Phase 2 body inspection
/// The WAF context should already have Phase 1 data from main.rs
/// Optional effective_threshold from trust system for Phase 2 evaluation
pub async fn proxy_request_with_waf(
    req: Request<Incoming>,
    route: &Route,
    client: &ProxyClient,
    max_body_size: usize,
    client_addr: SocketAddr,
    waf_config: Arc<CompiledWafConfig>,
    effective_threshold: Option<i32>,
) -> Result<ProxyResult, Box<dyn std::error::Error + Send + Sync>> {
    client.proxy_request(req, route, max_body_size, client_addr, Some((waf_config, None, effective_threshold)), None).await
}

/// Proxy an HTTP request with sticky session support
/// Uses the pre-selected upstream from sticky session lookup
pub async fn proxy_request_with_sticky(
    req: Request<Incoming>,
    route: &Route,
    client: &ProxyClient,
    max_body_size: usize,
    client_addr: SocketAddr,
    initial_upstream: Arc<Upstream>,
) -> Result<ProxyResult, Box<dyn std::error::Error + Send + Sync>> {
    client.proxy_request(req, route, max_body_size, client_addr, None, Some(initial_upstream)).await
}

/// Proxy an HTTP request with both WAF and sticky session support
/// Optional effective_threshold from trust system for Phase 2 evaluation
pub async fn proxy_request_with_waf_and_sticky(
    req: Request<Incoming>,
    route: &Route,
    client: &ProxyClient,
    max_body_size: usize,
    client_addr: SocketAddr,
    waf_config: Arc<CompiledWafConfig>,
    initial_upstream: Arc<Upstream>,
    effective_threshold: Option<i32>,
) -> Result<ProxyResult, Box<dyn std::error::Error + Send + Sync>> {
    client.proxy_request(req, route, max_body_size, client_addr, Some((waf_config, None, effective_threshold)), Some(initial_upstream)).await
}

/// Result of HTTP sticky session selection
pub struct HttpStickyResult {
    /// Selected upstream
    pub upstream: Arc<Upstream>,
    /// IP hash used for sticky session (for TTL refresh)
    pub ip_hash: String,
    /// Whether this was a new selection (vs using existing sticky)
    pub is_new_selection: bool,
}

/// Select upstream for HTTP with sticky session support
///
/// This function implements sticky sessions for HTTP requests:
/// 1. Check Redis for existing client IP → upstream mapping
/// 2. If found and upstream is not Dead, use the sticky upstream
/// 3. If found but upstream is Dead, clear mapping and select new
/// 4. If not found, select via normal load balancer and store mapping
///
/// Unlike WebSocket sticky sessions, HTTP is more permissive:
/// - Allows Suspected upstreams (HTTP can retry/failover)
/// - Only breaks stickiness when upstream is Dead
///
/// Returns None if no available upstreams.
pub async fn select_http_with_sticky(
    load_balancer: &LoadBalancer,
    state: &RedisState,
    tenant_id: &str,
    client_ip: &str,
    ttl_secs: u64,
) -> Option<HttpStickyResult> {
    let ip_hash = RedisState::hash_ip_for_sticky(tenant_id, client_ip);

    // Check for existing sticky mapping
    if let Some(sticky_url) = state.get_http_sticky(tenant_id, &ip_hash).await {
        // Found existing mapping - validate the upstream
        if let Some(upstream) = load_balancer.find_upstream_by_url(&sticky_url) {
            let health = upstream.status();

            // HTTP is more permissive - allow Healthy and Suspected
            // Only break stickiness for Dead upstreams
            if health != HealthStatus::Dead {
                debug!(
                    "HTTP sticky session hit: {} -> {} (tenant: {}, health: {:?})",
                    client_ip, sticky_url, tenant_id, health
                );
                // Refresh TTL on each request
                state.refresh_http_sticky_ttl(tenant_id, &ip_hash, ttl_secs).await;
                return Some(HttpStickyResult {
                    upstream,
                    ip_hash,
                    is_new_selection: false,
                });
            } else {
                // Upstream is Dead - clear the stale mapping
                info!(
                    "HTTP sticky session invalid (upstream Dead): clearing {} -> {} (tenant: {})",
                    client_ip, sticky_url, tenant_id
                );
                state.clear_http_sticky(tenant_id, &ip_hash, &sticky_url).await;
            }
        } else {
            // Upstream no longer exists in pool - clear the stale mapping
            info!(
                "HTTP sticky session stale (upstream removed): clearing {} -> {} (tenant: {})",
                client_ip, sticky_url, tenant_id
            );
            // Can't call clear_http_sticky without upstream_url for reverse index
            // Just let the TTL expire - it's already orphaned
        }
    }

    // No valid sticky mapping - select new upstream
    let upstream = load_balancer.select()?;

    // Store the new sticky mapping
    state
        .set_http_sticky(tenant_id, &ip_hash, &upstream.url, ttl_secs)
        .await;

    info!(
        "HTTP sticky session created: {} -> {} (tenant: {}, ttl: {}s)",
        client_ip, upstream.url, tenant_id, ttl_secs
    );

    Some(HttpStickyResult {
        upstream,
        ip_hash,
        is_new_selection: true,
    })
}
