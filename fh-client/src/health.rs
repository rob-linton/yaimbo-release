use hyper::{Request, Uri};
use hyper_rustls::HttpsConnectorBuilder;
use hyper_util::client::legacy::connect::HttpConnector;
use hyper_util::client::legacy::Client;
use hyper_util::rt::TokioExecutor;
use std::sync::Arc;
use std::time::Duration;
use tokio::time::timeout;
use tracing::{debug, info, warn};

use crate::loadbalancer::{HealthStatus, LoadBalancer, Upstream};

/// Result of an immediate health check
pub struct HealthCheckResult {
    /// Whether the upstream is healthy
    pub healthy: bool,
    /// If the upstream just transitioned to Dead, contains the upstream URL
    pub became_dead: Option<String>,
}

/// HTTPS-capable connector type
type HttpsConnector = hyper_rustls::HttpsConnector<HttpConnector>;

/// HTTPS-capable client type for health checks
type HttpsClient = Client<HttpsConnector, http_body_util::Empty<bytes::Bytes>>;

/// Health checker for upstream servers with HTTPS support
pub struct HealthChecker {
    /// HTTPS-capable HTTP client for health check requests
    client: HttpsClient,
}

impl HealthChecker {
    /// Create a new health checker with HTTPS support
    ///
    /// # Errors
    /// Returns an error if native root certificates cannot be loaded.
    /// This can happen on minimal container images without CA certificates installed.
    pub fn new() -> Result<Self, String> {
        // Build HTTPS connector with native root certificates
        let https = HttpsConnectorBuilder::new()
            .with_native_roots()
            .map_err(|e| format!("Failed to load native root certificates: {}. Ensure CA certificates are installed (e.g., ca-certificates package).", e))?
            .https_or_http()
            .enable_http1()
            .build();

        // Build client with connection pooling
        let client = Client::builder(TokioExecutor::new())
            .pool_idle_timeout(Duration::from_secs(30))
            .pool_max_idle_per_host(5)
            .build(https);

        Ok(Self { client })
    }

    /// Perform an immediate health check on a specific upstream
    /// Returns true if healthy, false if unhealthy
    pub async fn check_upstream(
        &self,
        upstream: &Upstream,
        health_check_path: &str,
        check_timeout: Duration,
    ) -> bool {
        let url = format!("{}{}", upstream.url, health_check_path);

        debug!("Performing health check on {}", url);

        let uri: Uri = match url.parse() {
            Ok(u) => u,
            Err(e) => {
                warn!("Invalid health check URL {}: {}", url, e);
                return false;
            }
        };

        let req = match Request::builder()
            .method("GET")
            .uri(&uri)
            .header("User-Agent", "fh-client-health-checker")
            .body(http_body_util::Empty::<bytes::Bytes>::new())
        {
            Ok(r) => r,
            Err(e) => {
                warn!("Failed to build health check request for {}: {}", url, e);
                return false;
            }
        };

        match timeout(check_timeout, self.client.request(req)).await {
            Ok(Ok(response)) => {
                let status = response.status();
                let healthy = status.is_success();

                if healthy {
                    debug!("Health check passed for {} (status: {})", upstream.url, status);
                } else {
                    debug!(
                        "Health check failed for {} (status: {})",
                        upstream.url, status
                    );
                }

                upstream.mark_health_checked();
                healthy
            }
            Ok(Err(e)) => {
                debug!("Health check connection error for {}: {}", upstream.url, e);
                upstream.mark_health_checked();
                false
            }
            Err(_) => {
                debug!("Health check timeout for {}", upstream.url);
                upstream.mark_health_checked();
                false
            }
        }
    }

    /// Start background health check loop for a load balancer
    pub async fn start_background_checks(
        self: Arc<Self>,
        load_balancers: Vec<Arc<LoadBalancer>>,
    ) {
        tokio::spawn(async move {
            info!("Health checker background task started");

            loop {
                // Check every 5 seconds for servers that need checking
                tokio::time::sleep(Duration::from_secs(5)).await;

                for lb in &load_balancers {
                    // Skip if no health check configured
                    let health_check_path = match &lb.health_check_path {
                        Some(path) => path.clone(),
                        None => continue,
                    };

                    for upstream in lb.upstreams() {
                        // Only check non-healthy servers at their configured interval
                        if !upstream.should_health_check(lb.health_check_interval) {
                            continue;
                        }

                        let status_before = upstream.status();

                        let healthy = self
                            .check_upstream(upstream, &health_check_path, lb.health_check_timeout)
                            .await;

                        if healthy {
                            if status_before == HealthStatus::Dead {
                                // Promote from Dead to Suspected first
                                upstream.promote_to_suspected();
                                info!(
                                    "Upstream {} promoted from Dead to Suspected after health check",
                                    upstream.url
                                );
                            } else if status_before == HealthStatus::Suspected {
                                // Mark as healthy
                                upstream.mark_success();
                                info!(
                                    "Upstream {} recovered to Healthy after health check",
                                    upstream.url
                                );
                            }
                        } else {
                            // Health check failed, mark failure if not already dead
                            let new_status = upstream.mark_failure();
                            if status_before != HealthStatus::Dead && new_status == HealthStatus::Dead {
                                warn!(
                                    "Upstream {} marked as Dead after failed health check",
                                    upstream.url
                                );
                            }
                        }
                    }
                }
            }
        });
    }
}

// Note: Default is not implemented because new() can fail (returns Result).
// Use HealthChecker::new()? instead.

/// Perform an immediate health check on a failed upstream and handle the result
/// Returns HealthCheckResult with healthy status and whether the upstream transitioned to Dead
pub async fn check_and_update_upstream(
    health_checker: &HealthChecker,
    upstream: &Arc<Upstream>,
    health_check_path: Option<&str>,
    check_timeout: Duration,
) -> HealthCheckResult {
    // If no health check configured, assume unhealthy on failure
    let path = match health_check_path {
        Some(p) => p,
        None => {
            let status_before = upstream.status();
            let new_status = upstream.mark_failure();
            let became_dead = if status_before != HealthStatus::Dead && new_status == HealthStatus::Dead {
                Some(upstream.url.clone())
            } else {
                None
            };
            return HealthCheckResult {
                healthy: false,
                became_dead,
            };
        }
    };

    let healthy = health_checker
        .check_upstream(upstream, path, check_timeout)
        .await;

    if healthy {
        // Server is actually healthy - the request failure was transient
        upstream.mark_success();
        debug!(
            "Upstream {} passed immediate health check - transient failure",
            upstream.url
        );
        HealthCheckResult {
            healthy: true,
            became_dead: None,
        }
    } else {
        // Server is unhealthy - mark failure and potentially mark as dead
        let status_before = upstream.status();
        let new_status = upstream.mark_failure();
        debug!(
            "Upstream {} failed immediate health check - new status: {}",
            upstream.url, new_status
        );

        // Check if upstream just transitioned to Dead
        let became_dead = if status_before != HealthStatus::Dead && new_status == HealthStatus::Dead {
            warn!("Upstream {} transitioned to Dead", upstream.url);
            Some(upstream.url.clone())
        } else {
            None
        };

        HealthCheckResult {
            healthy: false,
            became_dead,
        }
    }
}
