use fred::prelude::*;
use serde::Serialize;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::{SystemTime, UNIX_EPOCH};
use tracing::{info, warn};

/// Comprehensive metrics for a completed request (fire-and-forget recording)
pub struct RequestMetrics {
    pub tenant_id: String,
    pub route_id: String,
    pub method: String,
    pub status_code: u16,
    pub bytes_in: u64,
    pub bytes_out: u64,
    pub latency_ms: u64,
    pub is_error: bool,
    pub error_info: Option<ErrorLogEntry>,
}

/// Error log entry for recent errors list
#[derive(Serialize)]
pub struct ErrorLogEntry {
    pub ts: i64,
    pub method: String,
    pub path: String,
    pub host: String,
    pub status: u16,
    pub error: String,
    pub upstream: String,
    pub route_id: String,
}

/// Redis state manager for tracking proxy metrics with resilience
pub struct RedisState {
    client: RedisClient,
    connected: Arc<AtomicBool>,
    connection_string: String,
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

        Ok(Self {
            client,
            connected: Arc::new(AtomicBool::new(true)),
            connection_string: connection_string.to_string(),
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

    // --- Connection gauges (real-time tracking) ---

    /// Increment active connections for a tenant
    pub async fn increment_connections(&self, tenant_id: &str) -> Result<i64, RedisError> {
        let key = format!("fh:tenant:{}:metrics:connections", tenant_id);
        self.client.incr(&key).await
    }

    /// Decrement active connections for a tenant
    pub async fn decrement_connections(&self, tenant_id: &str) -> Result<i64, RedisError> {
        let key = format!("fh:tenant:{}:metrics:connections", tenant_id);
        self.client.decr(&key).await
    }

    /// Increment WebSocket connections for a tenant
    pub async fn increment_websocket_connections(&self, tenant_id: &str) -> Result<i64, RedisError> {
        let key = format!("fh:tenant:{}:metrics:websockets", tenant_id);
        self.client.incr(&key).await
    }

    /// Decrement WebSocket connections for a tenant
    pub async fn decrement_websocket_connections(&self, tenant_id: &str) -> Result<i64, RedisError> {
        let key = format!("fh:tenant:{}:metrics:websockets", tenant_id);
        self.client.decr(&key).await
    }

    // --- Fire-and-forget versions (for resilience) ---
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

    /// Fire-and-forget: record all metrics for a completed request
    /// Spawns a background task - NEVER blocks the request
    /// Metrics are silently dropped if Redis is disconnected
    pub fn record_request_metrics(&self, metrics: RequestMetrics) {
        if !self.is_connected() {
            return; // Drop metrics silently - performance > metrics
        }

        let client = self.client.clone();
        let connected = self.connected.clone();

        tokio::spawn(async move {
            // Get current timestamps for time-series buckets
            let now = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap_or_default()
                .as_secs();
            let minute = now / 60;
            let hour = now / 3600;

            let t = &metrics.tenant_id;

            // Use pipeline for all operations (single round-trip to Redis)
            let pipeline = client.pipeline();

            // --- Tenant-scoped metrics ---

            // Request count per route
            let _: () = pipeline
                .incr(format!("fh:tenant:{}:metrics:requests:{}", t, metrics.route_id))
                .await
                .unwrap_or_default();

            // Method distribution
            let _: () = pipeline
                .incr(format!("fh:tenant:{}:metrics:method:{}", t, metrics.method))
                .await
                .unwrap_or_default();

            // Bytes in/out
            let _: () = pipeline
                .incr_by(
                    format!("fh:tenant:{}:metrics:bytes:in", t),
                    metrics.bytes_in as i64,
                )
                .await
                .unwrap_or_default();
            let _: () = pipeline
                .incr_by(
                    format!("fh:tenant:{}:metrics:bytes:out", t),
                    metrics.bytes_out as i64,
                )
                .await
                .unwrap_or_default();

            // Latency tracking (for average calculation)
            let _: () = pipeline
                .incr_by(
                    format!("fh:tenant:{}:metrics:latency:sum", t),
                    metrics.latency_ms as i64,
                )
                .await
                .unwrap_or_default();
            let _: () = pipeline
                .incr(format!("fh:tenant:{}:metrics:latency:count", t))
                .await
                .unwrap_or_default();

            // Status code bucket
            let status_bucket = match metrics.status_code {
                100..=199 => "1xx",
                200..=299 => "2xx",
                300..=399 => "3xx",
                400..=499 => "4xx",
                _ => "5xx",
            };
            let _: () = pipeline
                .incr(format!("fh:tenant:{}:metrics:status:{}", t, status_bucket))
                .await
                .unwrap_or_default();

            // Time-series for requests (with TTL for auto-cleanup)
            let req_s_key = format!("fh:tenant:{}:metrics:ts:req:s:{}", t, now);
            let req_m_key = format!("fh:tenant:{}:metrics:ts:req:m:{}", t, minute);
            let req_h_key = format!("fh:tenant:{}:metrics:ts:req:h:{}", t, hour);

            let _: () = pipeline.incr(&req_s_key).await.unwrap_or_default();
            let _: () = pipeline.expire(&req_s_key, 120).await.unwrap_or_default(); // 2 min TTL
            let _: () = pipeline.incr(&req_m_key).await.unwrap_or_default();
            let _: () = pipeline.expire(&req_m_key, 7200).await.unwrap_or_default(); // 2 hour TTL
            let _: () = pipeline.incr(&req_h_key).await.unwrap_or_default();
            let _: () = pipeline.expire(&req_h_key, 172800).await.unwrap_or_default(); // 48 hour TTL

            // --- Global metrics ---

            let _: () = pipeline
                .incr("fh:metrics:total:requests")
                .await
                .unwrap_or_default();
            let _: () = pipeline
                .incr(format!("fh:metrics:total:status:{}", status_bucket))
                .await
                .unwrap_or_default();
            let _: () = pipeline
                .incr_by("fh:metrics:total:bytes:in", metrics.bytes_in as i64)
                .await
                .unwrap_or_default();
            let _: () = pipeline
                .incr_by("fh:metrics:total:bytes:out", metrics.bytes_out as i64)
                .await
                .unwrap_or_default();
            let _: () = pipeline
                .incr_by("fh:metrics:total:latency:sum", metrics.latency_ms as i64)
                .await
                .unwrap_or_default();
            let _: () = pipeline
                .incr("fh:metrics:total:latency:count")
                .await
                .unwrap_or_default();

            // Global time-series
            let g_req_s = format!("fh:metrics:total:ts:req:s:{}", now);
            let g_req_m = format!("fh:metrics:total:ts:req:m:{}", minute);
            let g_req_h = format!("fh:metrics:total:ts:req:h:{}", hour);

            let _: () = pipeline.incr(&g_req_s).await.unwrap_or_default();
            let _: () = pipeline.expire(&g_req_s, 120).await.unwrap_or_default();
            let _: () = pipeline.incr(&g_req_m).await.unwrap_or_default();
            let _: () = pipeline.expire(&g_req_m, 7200).await.unwrap_or_default();
            let _: () = pipeline.incr(&g_req_h).await.unwrap_or_default();
            let _: () = pipeline.expire(&g_req_h, 172800).await.unwrap_or_default();

            // --- Error-specific metrics ---

            if metrics.is_error {
                let _: () = pipeline
                    .incr(format!("fh:tenant:{}:metrics:errors:proxy", t))
                    .await
                    .unwrap_or_default();
                let _: () = pipeline
                    .incr("fh:metrics:total:errors")
                    .await
                    .unwrap_or_default();

                // Tenant error time-series
                let err_s = format!("fh:tenant:{}:metrics:ts:err:s:{}", t, now);
                let err_m = format!("fh:tenant:{}:metrics:ts:err:m:{}", t, minute);
                let err_h = format!("fh:tenant:{}:metrics:ts:err:h:{}", t, hour);

                let _: () = pipeline.incr(&err_s).await.unwrap_or_default();
                let _: () = pipeline.expire(&err_s, 120).await.unwrap_or_default();
                let _: () = pipeline.incr(&err_m).await.unwrap_or_default();
                let _: () = pipeline.expire(&err_m, 7200).await.unwrap_or_default();
                let _: () = pipeline.incr(&err_h).await.unwrap_or_default();
                let _: () = pipeline.expire(&err_h, 172800).await.unwrap_or_default();

                // Global error time-series
                let g_err_s = format!("fh:metrics:total:ts:err:s:{}", now);
                let g_err_m = format!("fh:metrics:total:ts:err:m:{}", minute);
                let g_err_h = format!("fh:metrics:total:ts:err:h:{}", hour);

                let _: () = pipeline.incr(&g_err_s).await.unwrap_or_default();
                let _: () = pipeline.expire(&g_err_s, 120).await.unwrap_or_default();
                let _: () = pipeline.incr(&g_err_m).await.unwrap_or_default();
                let _: () = pipeline.expire(&g_err_m, 7200).await.unwrap_or_default();
                let _: () = pipeline.incr(&g_err_h).await.unwrap_or_default();
                let _: () = pipeline.expire(&g_err_h, 172800).await.unwrap_or_default();

                // Recent errors list (last 10)
                if let Some(ref err) = metrics.error_info {
                    if let Ok(json) = serde_json::to_string(err) {
                        let list_key = format!("fh:tenant:{}:metrics:errors:recent", t);
                        let _: () = pipeline.lpush(&list_key, &json).await.unwrap_or_default();
                        let _: () = pipeline.ltrim(&list_key, 0, 9).await.unwrap_or_default();
                    }
                }
            }

            // Execute all commands in a single round-trip
            // Ignore errors - metrics are expendable, performance is not
            if pipeline.all::<()>().await.is_err() {
                connected.store(false, Ordering::Relaxed);
            }
        });
    }
}

/// Shared Redis state
pub type SharedState = Arc<RedisState>;

/// Create a new shared state
pub fn new_shared_state(state: RedisState) -> SharedState {
    Arc::new(state)
}
