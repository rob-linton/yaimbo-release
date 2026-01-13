use parking_lot::RwLock;
use serde::Serialize;
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

use crate::config::{LoadBalancerConfig, UpstreamConfig};

/// Health status of an upstream server
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum HealthStatus {
    /// Server is healthy and accepting requests
    Healthy,
    /// Server failed recently, being monitored
    Suspected,
    /// Server has multiple failures, in cooldown
    Dead,
}

impl std::fmt::Display for HealthStatus {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            HealthStatus::Healthy => write!(f, "healthy"),
            HealthStatus::Suspected => write!(f, "suspected"),
            HealthStatus::Dead => write!(f, "dead"),
        }
    }
}

/// An upstream server in the load balancer
pub struct Upstream {
    /// URL of the upstream server
    pub url: String,
    /// Weight for weighted round-robin selection (default: 1).
    /// Higher weight = proportionally more traffic.
    pub weight: u32,
    /// Current health status
    status: RwLock<HealthStatus>,
    /// Number of consecutive failures
    consecutive_failures: AtomicU32,
    /// Time of last failure
    last_failure: RwLock<Option<Instant>>,
    /// Time of last health check
    last_health_check: RwLock<Option<Instant>>,
    /// Configuration for thresholds
    failures_until_dead: u32,
    dead_cooldown: Duration,
    /// Number of active WebSocket connections to this upstream
    active_websockets: AtomicU32,
}

impl Upstream {
    /// Create a new upstream from config
    pub fn new(config: &UpstreamConfig, lb_config: &LoadBalancerConfig) -> Self {
        Self {
            url: config.url.clone(),
            weight: config.weight,
            status: RwLock::new(HealthStatus::Healthy),
            consecutive_failures: AtomicU32::new(0),
            last_failure: RwLock::new(None),
            last_health_check: RwLock::new(None),
            failures_until_dead: lb_config.failures_until_dead,
            dead_cooldown: Duration::from_secs(lb_config.dead_upstream_cooldown),
            active_websockets: AtomicU32::new(0),
        }
    }

    /// Get current health status
    pub fn status(&self) -> HealthStatus {
        *self.status.read()
    }

    /// Check if this upstream is available for requests (not Dead)
    pub fn is_available(&self) -> bool {
        let status = *self.status.read();
        match status {
            HealthStatus::Healthy | HealthStatus::Suspected => true,
            HealthStatus::Dead => {
                // Check if cooldown has passed
                if let Some(last_failure) = *self.last_failure.read() {
                    if last_failure.elapsed() >= self.dead_cooldown {
                        // Cooldown passed, allow retry (will be promoted to Suspected on health check)
                        return true;
                    }
                }
                false
            }
        }
    }

    /// Mark a successful request
    pub fn mark_success(&self) {
        self.consecutive_failures.store(0, Ordering::SeqCst);
        *self.status.write() = HealthStatus::Healthy;
    }

    /// Mark a failed request - returns the new status
    pub fn mark_failure(&self) -> HealthStatus {
        let failures = self.consecutive_failures.fetch_add(1, Ordering::SeqCst) + 1;
        *self.last_failure.write() = Some(Instant::now());

        let new_status = if failures >= self.failures_until_dead {
            HealthStatus::Dead
        } else {
            HealthStatus::Suspected
        };

        *self.status.write() = new_status;
        new_status
    }

    /// Mark health check performed
    pub fn mark_health_checked(&self) {
        *self.last_health_check.write() = Some(Instant::now());
    }

    /// Check if we should perform a health check (for background checker)
    pub fn should_health_check(&self, interval: Duration) -> bool {
        let status = *self.status.read();

        match status {
            HealthStatus::Healthy => false, // Don't check healthy servers in background
            HealthStatus::Suspected | HealthStatus::Dead => {
                // Check if enough time has passed since last check
                if let Some(last_check) = *self.last_health_check.read() {
                    last_check.elapsed() >= interval
                } else {
                    true // Never checked, should check
                }
            }
        }
    }

    /// Promote from Dead to Suspected (after successful health check in cooldown)
    pub fn promote_to_suspected(&self) {
        let mut status = self.status.write();
        if *status == HealthStatus::Dead {
            *status = HealthStatus::Suspected;
        }
    }

    /// Increment active WebSocket connection count
    pub fn increment_websocket(&self) -> u32 {
        self.active_websockets.fetch_add(1, Ordering::SeqCst) + 1
    }

    /// Decrement active WebSocket connection count
    pub fn decrement_websocket(&self) -> u32 {
        let prev = self.active_websockets.fetch_sub(1, Ordering::SeqCst);
        prev.saturating_sub(1)
    }

    /// Get current active WebSocket connection count
    #[allow(dead_code)]
    pub fn websocket_count(&self) -> u32 {
        self.active_websockets.load(Ordering::SeqCst)
    }

    /// Get consecutive failure count (for health status reporting)
    pub fn consecutive_failures(&self) -> u32 {
        self.consecutive_failures.load(Ordering::SeqCst)
    }

    /// Get time since last failure (in seconds), or None if never failed
    pub fn seconds_since_last_failure(&self) -> Option<u64> {
        self.last_failure.read().map(|t| t.elapsed().as_secs())
    }

    /// Get time since last health check (in seconds), or None if never checked
    pub fn seconds_since_last_check(&self) -> Option<u64> {
        self.last_health_check.read().map(|t| t.elapsed().as_secs())
    }
}

impl std::fmt::Debug for Upstream {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Upstream")
            .field("url", &self.url)
            .field("weight", &self.weight)
            .field("status", &*self.status.read())
            .field(
                "consecutive_failures",
                &self.consecutive_failures.load(Ordering::SeqCst),
            )
            .finish()
    }
}

/// Load balancer for a set of upstreams
pub struct LoadBalancer {
    /// All upstream servers
    upstreams: Vec<Arc<Upstream>>,
    /// Current index for round-robin selection
    current_index: AtomicU64,
    /// Total weight of all upstreams (for weighted selection)
    total_weight: u32,
    /// Cumulative weights for O(log n) weighted selection
    /// cumulative_weights[i] = sum of weights[0..=i]
    cumulative_weights: Vec<u32>,
    /// Health check path (None = no health checks)
    pub health_check_path: Option<String>,
    /// Health check interval
    pub health_check_interval: Duration,
    /// Health check timeout
    pub health_check_timeout: Duration,
    /// Max retries per request
    pub max_retries: u32,
    /// Max request body size in bytes
    pub max_body_size: usize,
}

impl LoadBalancer {
    /// Create a new load balancer from route config
    pub fn new(
        upstream_configs: Vec<UpstreamConfig>,
        lb_config: &LoadBalancerConfig,
        health_check_path: Option<String>,
        health_check_interval: Option<u64>,
    ) -> Self {
        let upstreams: Vec<Arc<Upstream>> = upstream_configs
            .iter()
            .map(|cfg| Arc::new(Upstream::new(cfg, lb_config)))
            .collect();

        // Compute cumulative weights for weighted selection
        let mut cumulative_weights = Vec::with_capacity(upstreams.len());
        let mut running_total: u32 = 0;

        for upstream in &upstreams {
            running_total += upstream.weight.max(1); // Treat 0 as 1
            cumulative_weights.push(running_total);
        }

        let total_weight = running_total;
        let interval = health_check_interval.unwrap_or(lb_config.default_health_check_interval);

        Self {
            upstreams,
            current_index: AtomicU64::new(0),
            total_weight,
            cumulative_weights,
            health_check_path,
            health_check_interval: Duration::from_secs(interval),
            health_check_timeout: Duration::from_secs(lb_config.health_check_timeout),
            max_retries: lb_config.max_retries,
            max_body_size: lb_config.max_body_size,
        }
    }

    /// Select the next available upstream using weighted round-robin
    /// Skips Dead upstreams unless all are Dead
    pub fn select(&self) -> Option<Arc<Upstream>> {
        if self.upstreams.is_empty() {
            return None;
        }

        // If all weights are 1, use simple uniform round-robin (optimization)
        if self.total_weight == self.upstreams.len() as u32 {
            return self.select_uniform();
        }

        // Weighted round-robin: try up to total_weight iterations
        for _ in 0..self.total_weight {
            let position = self.current_index.fetch_add(1, Ordering::SeqCst) % self.total_weight as u64;

            // Binary search to find which upstream this position maps to
            let idx = match self.cumulative_weights.binary_search(&(position as u32 + 1)) {
                Ok(i) => i,
                Err(i) => i,
            };

            if idx < self.upstreams.len() {
                let upstream = &self.upstreams[idx];
                if upstream.is_available() {
                    return Some(Arc::clone(upstream));
                }
            }
        }

        // All upstreams are dead - return the first one as last resort
        Some(Arc::clone(&self.upstreams[0]))
    }

    /// Simple uniform round-robin (when all weights are 1)
    fn select_uniform(&self) -> Option<Arc<Upstream>> {
        let len = self.upstreams.len() as u64;

        for _ in 0..len {
            let idx = self.current_index.fetch_add(1, Ordering::SeqCst) % len;
            let upstream = &self.upstreams[idx as usize];

            if upstream.is_available() {
                return Some(Arc::clone(upstream));
            }
        }

        // All upstreams are dead - return the first one as last resort
        Some(Arc::clone(&self.upstreams[0]))
    }

    /// Select an upstream for WebSocket connections using weighted selection
    /// Prefers Healthy over Suspected, and never selects Dead upstreams
    /// (WebSockets cannot failover mid-connection, so we want the healthiest server)
    pub fn select_for_websocket(&self) -> Option<Arc<Upstream>> {
        if self.upstreams.is_empty() {
            return None;
        }

        // If all weights are 1, use simple uniform selection
        if self.total_weight == self.upstreams.len() as u32 {
            return self.select_for_websocket_uniform();
        }

        // Weighted selection: first pass for Healthy upstreams
        for _ in 0..self.total_weight {
            let position = self.current_index.fetch_add(1, Ordering::SeqCst) % self.total_weight as u64;
            let idx = match self.cumulative_weights.binary_search(&(position as u32 + 1)) {
                Ok(i) => i,
                Err(i) => i,
            };

            if idx < self.upstreams.len() {
                let upstream = &self.upstreams[idx];
                if upstream.status() == HealthStatus::Healthy {
                    return Some(Arc::clone(upstream));
                }
            }
        }

        // Second pass: fall back to Suspected upstreams
        for _ in 0..self.total_weight {
            let position = self.current_index.fetch_add(1, Ordering::SeqCst) % self.total_weight as u64;
            let idx = match self.cumulative_weights.binary_search(&(position as u32 + 1)) {
                Ok(i) => i,
                Err(i) => i,
            };

            if idx < self.upstreams.len() {
                let upstream = &self.upstreams[idx];
                if upstream.status() == HealthStatus::Suspected {
                    return Some(Arc::clone(upstream));
                }
            }
        }

        // Don't connect WebSockets to Dead upstreams - return None
        None
    }

    /// Simple uniform WebSocket selection (when all weights are 1)
    fn select_for_websocket_uniform(&self) -> Option<Arc<Upstream>> {
        let len = self.upstreams.len() as u64;
        let start_idx = self.current_index.fetch_add(1, Ordering::SeqCst) % len;

        // First pass: prefer Healthy upstreams
        for i in 0..len {
            let idx = ((start_idx + i) % len) as usize;
            let upstream = &self.upstreams[idx];
            if upstream.status() == HealthStatus::Healthy {
                return Some(Arc::clone(upstream));
            }
        }

        // Second pass: fall back to Suspected upstreams
        for i in 0..len {
            let idx = ((start_idx + i) % len) as usize;
            let upstream = &self.upstreams[idx];
            if upstream.status() == HealthStatus::Suspected {
                return Some(Arc::clone(upstream));
            }
        }

        // Don't connect WebSockets to Dead upstreams - return None
        None
    }

    /// Select the next available upstream after a failure, excluding the failed one
    pub fn select_next_excluding(&self, failed_url: &str) -> Option<Arc<Upstream>> {
        if self.upstreams.len() <= 1 {
            return None; // Can't failover with only one upstream
        }

        let len = self.upstreams.len() as u64;

        // Try to find an available upstream that's not the failed one
        for _ in 0..len {
            let idx = self.current_index.fetch_add(1, Ordering::SeqCst) % len;
            let upstream = &self.upstreams[idx as usize];

            if upstream.url != failed_url && upstream.is_available() {
                return Some(Arc::clone(upstream));
            }
        }

        // No other available upstream found
        None
    }

    /// Get all upstreams (for health checking)
    pub fn upstreams(&self) -> &[Arc<Upstream>] {
        &self.upstreams
    }

    /// Check if any upstream is available
    #[allow(dead_code)]
    pub fn has_available(&self) -> bool {
        self.upstreams.iter().any(|u| u.is_available())
    }

    /// Check if this load balancer has multiple upstreams
    #[allow(dead_code)]
    pub fn is_load_balanced(&self) -> bool {
        self.upstreams.len() > 1
    }

    /// Check if health checks are enabled
    pub fn health_checks_enabled(&self) -> bool {
        self.health_check_path.is_some()
    }

    /// Find an upstream by its URL string (for sticky session lookup)
    ///
    /// Returns the upstream if found in this load balancer's pool.
    /// Used to validate that a sticky session's stored upstream is still valid.
    pub fn find_upstream_by_url(&self, url: &str) -> Option<Arc<Upstream>> {
        self.upstreams
            .iter()
            .find(|u| u.url == url)
            .map(Arc::clone)
    }

    /// Get the number of upstreams
    #[allow(dead_code)]
    pub fn len(&self) -> usize {
        self.upstreams.len()
    }

    /// Check if there are no upstreams
    #[allow(dead_code)]
    pub fn is_empty(&self) -> bool {
        self.upstreams.is_empty()
    }
}

impl std::fmt::Debug for LoadBalancer {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("LoadBalancer")
            .field("upstreams", &self.upstreams)
            .field("health_check_path", &self.health_check_path)
            .field("health_check_interval", &self.health_check_interval)
            .finish()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn test_lb_config() -> LoadBalancerConfig {
        LoadBalancerConfig {
            dead_upstream_cooldown: 1, // 1 second for testing
            failures_until_dead: 3,
            health_check_timeout: 5,
            default_health_check_interval: 10,
            max_retries: 1,
            max_body_size: 10 * 1024 * 1024, // 10MB
            tenant_cache_ttl_secs: 86400,    // 24 hours
        }
    }

    #[test]
    fn test_upstream_initial_state() {
        let config = UpstreamConfig {
            url: "http://localhost:8080".to_string(),
            weight: 1,
        };
        let upstream = Upstream::new(&config, &test_lb_config());

        assert_eq!(upstream.status(), HealthStatus::Healthy);
        assert!(upstream.is_available());
    }

    #[test]
    fn test_upstream_failure_progression() {
        let config = UpstreamConfig {
            url: "http://localhost:8080".to_string(),
            weight: 1,
        };
        let upstream = Upstream::new(&config, &test_lb_config());

        // First failure -> Suspected
        assert_eq!(upstream.mark_failure(), HealthStatus::Suspected);
        assert!(upstream.is_available()); // Still available when suspected

        // Second failure -> still Suspected
        assert_eq!(upstream.mark_failure(), HealthStatus::Suspected);

        // Third failure -> Dead
        assert_eq!(upstream.mark_failure(), HealthStatus::Dead);
        assert!(!upstream.is_available()); // Not available when dead
    }

    #[test]
    fn test_upstream_recovery() {
        let config = UpstreamConfig {
            url: "http://localhost:8080".to_string(),
            weight: 1,
        };
        let upstream = Upstream::new(&config, &test_lb_config());

        // Fail to suspected
        upstream.mark_failure();
        assert_eq!(upstream.status(), HealthStatus::Suspected);

        // Success resets to healthy
        upstream.mark_success();
        assert_eq!(upstream.status(), HealthStatus::Healthy);
    }

    #[test]
    fn test_load_balancer_round_robin() {
        let configs = vec![
            UpstreamConfig {
                url: "http://server1:8080".to_string(),
                weight: 1,
            },
            UpstreamConfig {
                url: "http://server2:8080".to_string(),
                weight: 1,
            },
        ];

        let lb = LoadBalancer::new(configs, &test_lb_config(), None, None);

        // Should alternate between servers
        let first = lb.select().unwrap();
        let second = lb.select().unwrap();

        assert_ne!(first.url, second.url);
    }

    #[test]
    fn test_load_balancer_skip_dead() {
        let configs = vec![
            UpstreamConfig {
                url: "http://server1:8080".to_string(),
                weight: 1,
            },
            UpstreamConfig {
                url: "http://server2:8080".to_string(),
                weight: 1,
            },
        ];

        let lb = LoadBalancer::new(configs, &test_lb_config(), None, None);

        // Mark first server as dead
        for upstream in lb.upstreams() {
            if upstream.url == "http://server1:8080" {
                upstream.mark_failure();
                upstream.mark_failure();
                upstream.mark_failure();
            }
        }

        // Should only return server2
        for _ in 0..10 {
            let selected = lb.select().unwrap();
            assert_eq!(selected.url, "http://server2:8080");
        }
    }

    #[test]
    fn test_select_next_excluding() {
        let configs = vec![
            UpstreamConfig {
                url: "http://server1:8080".to_string(),
                weight: 1,
            },
            UpstreamConfig {
                url: "http://server2:8080".to_string(),
                weight: 1,
            },
        ];

        let lb = LoadBalancer::new(configs, &test_lb_config(), None, None);

        // Should return the other server
        let next = lb.select_next_excluding("http://server1:8080").unwrap();
        assert_eq!(next.url, "http://server2:8080");
    }

    #[test]
    fn test_weighted_round_robin() {
        use std::collections::HashMap;

        let configs = vec![
            UpstreamConfig {
                url: "http://server1:8080".to_string(),
                weight: 1,
            },
            UpstreamConfig {
                url: "http://server2:8080".to_string(),
                weight: 2, // Weight 2 = should get ~50% of traffic
            },
            UpstreamConfig {
                url: "http://server3:8080".to_string(),
                weight: 1,
            },
        ];

        let lb = LoadBalancer::new(configs, &test_lb_config(), None, None);

        // Verify cumulative weights are computed correctly
        assert_eq!(lb.total_weight, 4); // 1 + 2 + 1 = 4
        assert_eq!(lb.cumulative_weights, vec![1, 3, 4]); // [1, 1+2, 1+2+1]

        // Over 100 selections, server2 should get ~50% (weight 2/4)
        let mut counts: HashMap<String, u32> = HashMap::new();
        for _ in 0..100 {
            let selected = lb.select().unwrap();
            *counts.entry(selected.url.clone()).or_insert(0) += 1;
        }

        // server2 should have ~50 selections (±15 for variance)
        let server2_count = *counts.get("http://server2:8080").unwrap_or(&0);
        assert!(
            server2_count >= 35 && server2_count <= 65,
            "server2 got {} selections, expected ~50",
            server2_count
        );

        // server1 and server3 should each have ~25 selections (±15 for variance)
        let server1_count = *counts.get("http://server1:8080").unwrap_or(&0);
        let server3_count = *counts.get("http://server3:8080").unwrap_or(&0);
        assert!(
            server1_count >= 10 && server1_count <= 40,
            "server1 got {} selections, expected ~25",
            server1_count
        );
        assert!(
            server3_count >= 10 && server3_count <= 40,
            "server3 got {} selections, expected ~25",
            server3_count
        );
    }

    #[test]
    fn test_weighted_selection_with_dead_server() {
        let configs = vec![
            UpstreamConfig {
                url: "http://server1:8080".to_string(),
                weight: 2, // Higher weight but will be dead
            },
            UpstreamConfig {
                url: "http://server2:8080".to_string(),
                weight: 1,
            },
        ];

        let lb = LoadBalancer::new(configs, &test_lb_config(), None, None);

        // Mark server1 as dead
        for upstream in lb.upstreams() {
            if upstream.url == "http://server1:8080" {
                upstream.mark_failure();
                upstream.mark_failure();
                upstream.mark_failure();
            }
        }

        // All selections should go to server2 since server1 is dead
        for _ in 0..10 {
            let selected = lb.select().unwrap();
            assert_eq!(selected.url, "http://server2:8080");
        }
    }

    #[test]
    fn test_weight_zero_treated_as_one() {
        let configs = vec![
            UpstreamConfig {
                url: "http://server1:8080".to_string(),
                weight: 0, // Should be treated as 1
            },
            UpstreamConfig {
                url: "http://server2:8080".to_string(),
                weight: 1,
            },
        ];

        let lb = LoadBalancer::new(configs, &test_lb_config(), None, None);

        // total_weight should be 2 (0 treated as 1, plus 1)
        assert_eq!(lb.total_weight, 2);

        // Both servers should be selected roughly equally
        let mut server1_count = 0;
        let mut server2_count = 0;
        for _ in 0..100 {
            let selected = lb.select().unwrap();
            if selected.url == "http://server1:8080" {
                server1_count += 1;
            } else {
                server2_count += 1;
            }
        }

        // Each should get ~50 selections (±20 for variance)
        assert!(
            server1_count >= 30 && server1_count <= 70,
            "server1 got {} selections, expected ~50",
            server1_count
        );
        assert!(
            server2_count >= 30 && server2_count <= 70,
            "server2 got {} selections, expected ~50",
            server2_count
        );
    }
}
