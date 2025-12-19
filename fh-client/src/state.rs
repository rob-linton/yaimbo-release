use fred::prelude::*;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use tracing::{info, warn};

use crate::metrics::MetricsAccumulator;

// Re-export types from metrics module for backward compatibility
pub use crate::metrics::{ErrorLogEntry, RequestMetrics};

/// Redis state manager for tracking proxy metrics with resilience
pub struct RedisState {
    client: RedisClient,
    connected: Arc<AtomicBool>,
    connection_string: String,
    /// Batched metrics accumulator (flushes every 100ms)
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

        // Create batched metrics accumulator (starts background flusher)
        let metrics = Arc::new(MetricsAccumulator::new(client.clone()));
        info!("Started batched metrics accumulator (100ms flush interval)");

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

    // --- Fire-and-forget connection gauges (for resilience) ---
    // These use tokio::spawn to avoid blocking the request path

    /// Fire-and-forget connection increment (tenant + global)
    /// Spawns async task - does NOT block the caller
    pub fn try_increment_connections(&self, tenant_id: &str) {
        if !self.is_connected() {
            return;
        }
        let client = self.client.clone();
        let connected = self.connected.clone();
        let tenant_key = format!("fh:tenant:{}:metrics:connections", tenant_id);

        tokio::spawn(async move {
            // Increment tenant counter
            if let Err(e) = client.incr::<i64, _>(&tenant_key).await {
                warn!("Failed to increment connections: {}", e);
                connected.store(false, std::sync::atomic::Ordering::Relaxed);
                return;
            }
            // Also increment global counter
            let _: Result<i64, _> = client.incr("fh:metrics:total:connections").await;
        });
    }

    /// Fire-and-forget connection decrement (tenant + global)
    /// Spawns async task - does NOT block the caller
    pub fn try_decrement_connections(&self, tenant_id: &str) {
        if !self.is_connected() {
            return;
        }
        let client = self.client.clone();
        let connected = self.connected.clone();
        let tenant_key = format!("fh:tenant:{}:metrics:connections", tenant_id);

        tokio::spawn(async move {
            // Decrement tenant counter
            if let Err(e) = client.decr::<i64, _>(&tenant_key).await {
                warn!("Failed to decrement connections: {}", e);
                connected.store(false, std::sync::atomic::Ordering::Relaxed);
                return;
            }
            // Also decrement global counter
            let _: Result<i64, _> = client.decr("fh:metrics:total:connections").await;
        });
    }

    /// Fire-and-forget WebSocket connection increment (tenant + global)
    /// Spawns async task - does NOT block the caller
    pub fn try_increment_websocket_connections(&self, tenant_id: &str) {
        if !self.is_connected() {
            return;
        }
        let client = self.client.clone();
        let connected = self.connected.clone();
        let tenant_key = format!("fh:tenant:{}:metrics:websockets", tenant_id);

        tokio::spawn(async move {
            if let Err(e) = client.incr::<i64, _>(&tenant_key).await {
                warn!("Failed to increment websocket connections: {}", e);
                connected.store(false, std::sync::atomic::Ordering::Relaxed);
                return;
            }
            // Also increment global counter
            let _: Result<i64, _> = client.incr("fh:metrics:total:websockets").await;
        });
    }

    /// Fire-and-forget WebSocket connection decrement (tenant + global)
    /// Spawns async task - does NOT block the caller
    pub fn try_decrement_websocket_connections(&self, tenant_id: &str) {
        if !self.is_connected() {
            return;
        }
        let client = self.client.clone();
        let connected = self.connected.clone();
        let tenant_key = format!("fh:tenant:{}:metrics:websockets", tenant_id);

        tokio::spawn(async move {
            if let Err(e) = client.decr::<i64, _>(&tenant_key).await {
                warn!("Failed to decrement websocket connections: {}", e);
                connected.store(false, std::sync::atomic::Ordering::Relaxed);
                return;
            }
            // Also decrement global counter
            let _: Result<i64, _> = client.decr("fh:metrics:total:websockets").await;
        });
    }

    /// Increment GLOBAL RPS gauge at very start of request (HOT PATH - <50ns)
    ///
    /// MUST be called at the VERY START of request handling, BEFORE any async work.
    /// This ensures accurate global RPS even when route lookup queues under load.
    #[inline(always)]
    pub fn increment_global_rps(&self) {
        self.metrics.increment_global_rps();
    }

    /// Increment tenant-specific RPS gauge (HOT PATH - <100ns)
    ///
    /// Called after route lookup when tenant_id is known.
    #[inline(always)]
    pub fn increment_tenant_rps(&self, tenant_id: &str) {
        self.metrics.increment_tenant_rps(tenant_id);
    }

    /// Record metrics for a completed request (HOT PATH)
    ///
    /// Uses batched accumulator - only atomic increments, no async, no spawns.
    /// Metrics are flushed to Redis every 100ms by background task.
    /// Target latency: <1μs (vs ~35μs with previous tokio::spawn approach)
    pub fn record_request_metrics(&self, metrics: RequestMetrics) {
        self.metrics.record(metrics);
    }

    /// Signal graceful shutdown for metrics flusher
    /// This triggers a final flush before the flusher task exits
    pub fn shutdown_metrics(&self) {
        self.metrics.shutdown();
    }
}

/// Shared Redis state
pub type SharedState = Arc<RedisState>;

/// Create a new shared state
pub fn new_shared_state(state: RedisState) -> SharedState {
    Arc::new(state)
}
