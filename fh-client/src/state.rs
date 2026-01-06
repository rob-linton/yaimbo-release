use fred::prelude::*;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use tracing::info;

use crate::metrics::MetricsAccumulator;

// Re-export types from metrics module for backward compatibility
pub use crate::metrics::{ErrorLogEntry, RequestMetrics};

/// Redis state manager for tracking proxy metrics with resilience
pub struct RedisState {
    client: RedisClient,
    connected: Arc<AtomicBool>,
    connection_string: String,
    /// Summary-based metrics accumulator (flushes every 100ms)
    metrics: Arc<MetricsAccumulator>,
}

impl RedisState {
    /// Create a new Redis state manager
    pub async fn new(connection_string: &str) -> Result<Self, Box<dyn std::error::Error + Send + Sync>> {
        let config = RedisConfig::from_url(connection_string)?;
        let client = RedisClient::new(config, None, None, None);

        // Connect to Redis
        client.connect();
        client.wait_for_connect().await?;

        info!("Connected to Redis");

        // Create summary-based metrics accumulator (starts background flusher)
        let metrics = Arc::new(MetricsAccumulator::new(client.clone()));
        info!("Started summary-based metrics accumulator (100ms flush interval)");

        Ok(Self {
            client,
            connected: Arc::new(AtomicBool::new(true)),
            connection_string: connection_string.to_string(),
            metrics,
        })
    }

    /// Check if Redis is connected
    pub fn is_connected(&self) -> bool {
        self.connected.load(Ordering::Relaxed)
    }

    /// Mark connection as disconnected
    pub fn set_disconnected(&self) {
        self.connected.store(false, Ordering::Relaxed);
    }

    /// Mark connection as connected
    pub fn set_connected(&self) {
        self.connected.store(true, Ordering::Relaxed);
    }

    /// Get a reference to the underlying Redis client
    pub fn client(&self) -> &RedisClient {
        &self.client
    }

    /// Get the connection string for reconnection
    pub fn connection_string(&self) -> &str {
        &self.connection_string
    }

    // --- Connection gauges (atomic counters, flushed as per-instance SET) ---
    // These are now synchronous atomic operations that get flushed to Redis
    // as per-instance keys with TTL. fh-admin aggregates all instances via SCAN.

    /// Increment connection gauge (tenant + global)
    /// Atomic operation - does NOT spawn a task
    #[inline(always)]
    pub fn try_increment_connections(&self, tenant_id: &str) {
        self.metrics.increment_connections(tenant_id);
    }

    /// Decrement connection gauge (tenant + global)
    /// Atomic operation - does NOT spawn a task
    #[inline(always)]
    pub fn try_decrement_connections(&self, tenant_id: &str) {
        self.metrics.decrement_connections(tenant_id);
    }

    /// Increment WebSocket gauge (tenant + global)
    /// Atomic operation - does NOT spawn a task
    #[inline(always)]
    pub fn try_increment_websocket_connections(&self, tenant_id: &str) {
        self.metrics.increment_websockets(tenant_id);
    }

    /// Decrement WebSocket gauge (tenant + global)
    /// Atomic operation - does NOT spawn a task
    #[inline(always)]
    pub fn try_decrement_websocket_connections(&self, tenant_id: &str) {
        self.metrics.decrement_websockets(tenant_id);
    }

    /// Increment GLOBAL RPS counter at very start of request (HOT PATH - <50ns)
    ///
    /// MUST be called at the VERY START of request handling, BEFORE any async work.
    /// This ensures accurate global RPS even when route lookup queues under load.
    #[inline(always)]
    pub fn increment_global_rps(&self) {
        self.metrics.increment_global_rps();
    }

    /// Increment tenant-specific RPS counter (HOT PATH - <100ns)
    ///
    /// Called after route lookup when tenant_id is known.
    #[inline(always)]
    pub fn increment_tenant_rps(&self, tenant_id: &str) {
        self.metrics.increment_tenant_rps(tenant_id);
    }

    /// Record metrics for a completed request (HOT PATH)
    ///
    /// Uses summary-based accumulator - only atomic increments, no async, no spawns.
    /// Metrics are flushed to Redis every 100ms by background task.
    /// Target latency: <1μs
    pub fn record_request_metrics(&self, metrics: RequestMetrics) {
        self.metrics.record(metrics);
    }

    /// Signal graceful shutdown for metrics flusher
    /// This triggers a final flush before the flusher task exits
    pub fn shutdown_metrics(&self) {
        self.metrics.shutdown();
    }

    /// Record connection profile for per-IP behavioral tracking (HOT PATH)
    ///
    /// Updates the in-memory connection profile for this IP address.
    /// Profiles are flushed to Redis as ZSET+JSON by the background flusher.
    /// Target latency: <1μs
    #[inline(always)]
    pub fn record_connection_profile(
        &self,
        tenant_id: &str,
        client_ip: &str,
        status_code: u16,
        bytes_in: u64,
        bytes_out: u64,
        user_agent: &str,
        headers: &[(String, String)],
        route_id: &str,
        path: &str,
    ) {
        self.metrics.record_connection(
            tenant_id,
            client_ip,
            status_code,
            bytes_in,
            bytes_out,
            user_agent,
            headers,
            route_id,
            path,
        );
    }

    /// Record a bot protection block (HOT PATH)
    ///
    /// Tracks bot blocks by category for metrics dashboard.
    /// Updates in-memory counters that get flushed to Redis every 100ms.
    #[inline(always)]
    pub fn record_bot_block(&self, tenant_id: &str, category: &str, client_ip: &str, path: &str) {
        self.metrics.record_bot_block(tenant_id, category, client_ip, path);
    }

    /// Record a WAF/CRS block (HOT PATH)
    ///
    /// Tracks WAF blocks by rule ID and category for metrics dashboard.
    /// Updates in-memory counters that get flushed to Redis every 100ms.
    #[inline(always)]
    pub fn record_waf_block(
        &self,
        tenant_id: &str,
        rule_id: &str,
        category: &str,
        severity: &str,
        message: &str,
        client_ip: &str,
        path: &str,
    ) {
        self.metrics.record_waf_block(tenant_id, rule_id, category, severity, message, client_ip, path);
    }

    /// Record a WAF/CRS warn event (would-block in warn mode)
    ///
    /// Tracks WAF warns for metrics dashboard visibility.
    /// Updates in-memory counters that get flushed to Redis every 100ms.
    #[inline(always)]
    pub fn record_waf_warn(
        &self,
        tenant_id: &str,
        rule_id: &str,
        category: &str,
        severity: &str,
        message: &str,
        client_ip: &str,
        path: &str,
    ) {
        self.metrics.record_waf_warn(tenant_id, rule_id, category, severity, message, client_ip, path);
    }

    /// Record WAF anomaly score for a request (HOT PATH)
    ///
    /// Call for requests with non-zero anomaly scores.
    /// Enables score distribution tracking for threshold tuning.
    #[inline(always)]
    pub fn record_anomaly_score(&self, tenant_id: &str, score: i32) {
        self.metrics.record_anomaly_score(tenant_id, score);
    }

    /// Record a DoS protection block (HOT PATH)
    ///
    /// Tracks DoS blocks for metrics dashboard visibility.
    /// Updates in-memory counters that get flushed to Redis every 100ms.
    #[inline(always)]
    pub fn record_dos_block(
        &self,
        tenant_id: &str,
        client_ip: &str,
        reason: &str,
        block_type: &str,
        ttl_secs: u64,
        path: &str,
    ) {
        self.metrics.record_dos_block(tenant_id, client_ip, reason, block_type, ttl_secs, path);
    }

    /// Check if the system has been initialized (first-run setup completed)
    ///
    /// Returns true if fh:initialized is set to "true" in Redis.
    /// Used to redirect users to setup wizard on first access.
    pub async fn is_initialized(&self) -> bool {
        match self.client.get::<Option<String>, _>("fh:initialized").await {
            Ok(Some(value)) => value == "true",
            _ => false,
        }
    }
}

/// Shared Redis state
pub type SharedState = Arc<RedisState>;

/// Create a new shared state
pub fn new_shared_state(state: RedisState) -> SharedState {
    Arc::new(state)
}
