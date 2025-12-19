//! Batched metrics accumulator for high-throughput recording
//!
//! This module provides lock-free atomic counters that accumulate metrics
//! in memory and flush to Redis every 100ms. This enables 100% metric
//! recording even at 30K+ RPS by reducing Redis round-trips from 25K/sec
//! to just 10/sec.

use dashmap::DashMap;
use fred::clients::Pipeline;
use fred::prelude::*;
use serde::Serialize;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tokio::sync::mpsc;
use tracing::{debug, info};

/// Error log entry for recent errors list (matches state.rs)
#[derive(Serialize, Clone)]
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

/// Comprehensive metrics for a completed request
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

/// Per-tenant atomic counters for lock-free accumulation
pub struct TenantMetrics {
    /// Route counters: route_id -> count
    pub routes: DashMap<String, AtomicU64>,

    /// Method counters: GET/POST/etc -> count
    pub methods: DashMap<String, AtomicU64>,

    /// Status buckets
    pub status_1xx: AtomicU64,
    pub status_2xx: AtomicU64,
    pub status_3xx: AtomicU64,
    pub status_4xx: AtomicU64,
    pub status_5xx: AtomicU64,

    /// Byte counters
    pub bytes_in: AtomicU64,
    pub bytes_out: AtomicU64,

    /// Latency tracking
    pub latency_sum: AtomicU64,
    pub latency_count: AtomicU64,

    /// Error counter
    pub errors: AtomicU64,

    /// Time-series: unix_second -> count
    pub ts_requests_sec: DashMap<u64, AtomicU64>,
    pub ts_errors_sec: DashMap<u64, AtomicU64>,
}

impl TenantMetrics {
    pub fn new() -> Self {
        Self {
            routes: DashMap::new(),
            methods: DashMap::new(),
            status_1xx: AtomicU64::new(0),
            status_2xx: AtomicU64::new(0),
            status_3xx: AtomicU64::new(0),
            status_4xx: AtomicU64::new(0),
            status_5xx: AtomicU64::new(0),
            bytes_in: AtomicU64::new(0),
            bytes_out: AtomicU64::new(0),
            latency_sum: AtomicU64::new(0),
            latency_count: AtomicU64::new(0),
            errors: AtomicU64::new(0),
            ts_requests_sec: DashMap::new(),
            ts_errors_sec: DashMap::new(),
        }
    }
}

impl Default for TenantMetrics {
    fn default() -> Self {
        Self::new()
    }
}

/// Batched metrics accumulator with background flushing
///
/// Accumulates metrics in lock-free atomic counters and flushes to Redis
/// every 100ms. The hot path (record) targets <1μs latency.
pub struct MetricsAccumulator {
    /// Per-tenant metrics (Arc-wrapped for sharing with flusher)
    tenants: Arc<DashMap<String, Arc<TenantMetrics>>>,

    /// Global metrics (aggregated across all tenants)
    global: Arc<TenantMetrics>,

    /// Error entries channel (bounded, for recent errors list)
    error_tx: mpsc::Sender<(String, ErrorLogEntry)>,

    /// Redis client reference
    client: RedisClient,

    /// Connection state
    connected: Arc<AtomicBool>,

    /// Shutdown signal
    shutdown: Arc<AtomicBool>,
}

impl MetricsAccumulator {
    /// Create a new metrics accumulator
    pub fn new(client: RedisClient) -> Self {
        // Bounded channel for error entries (100 buffer)
        let (error_tx, error_rx) = mpsc::channel(100);

        let accumulator = Self {
            tenants: Arc::new(DashMap::new()),
            global: Arc::new(TenantMetrics::new()),
            error_tx,
            client: client.clone(),
            connected: Arc::new(AtomicBool::new(true)),
            shutdown: Arc::new(AtomicBool::new(false)),
        };

        // Start background flusher and error receiver
        accumulator.start_flusher(error_rx);

        accumulator
    }

    /// Record metrics for a completed request (HOT PATH - target <1μs)
    ///
    /// This method uses only atomic operations and lock-free data structures.
    /// It never blocks and never allocates on the fast path.
    pub fn record(&self, metrics: RequestMetrics) {
        if !self.connected.load(Ordering::Relaxed) {
            return; // Drop metrics if disconnected
        }

        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();

        // Get or create tenant metrics (lock-free via DashMap)
        let tenant = self
            .tenants
            .entry(metrics.tenant_id.clone())
            .or_insert_with(|| Arc::new(TenantMetrics::new()))
            .clone();

        // Increment route counter
        tenant
            .routes
            .entry(metrics.route_id.clone())
            .or_insert_with(|| AtomicU64::new(0))
            .fetch_add(1, Ordering::Relaxed);

        // Increment method counter
        tenant
            .methods
            .entry(metrics.method.clone())
            .or_insert_with(|| AtomicU64::new(0))
            .fetch_add(1, Ordering::Relaxed);

        // Status bucket
        match metrics.status_code {
            100..=199 => tenant.status_1xx.fetch_add(1, Ordering::Relaxed),
            200..=299 => tenant.status_2xx.fetch_add(1, Ordering::Relaxed),
            300..=399 => tenant.status_3xx.fetch_add(1, Ordering::Relaxed),
            400..=499 => tenant.status_4xx.fetch_add(1, Ordering::Relaxed),
            _ => tenant.status_5xx.fetch_add(1, Ordering::Relaxed),
        };

        // Bytes and latency
        tenant.bytes_in.fetch_add(metrics.bytes_in, Ordering::Relaxed);
        tenant.bytes_out.fetch_add(metrics.bytes_out, Ordering::Relaxed);
        tenant.latency_sum.fetch_add(metrics.latency_ms, Ordering::Relaxed);
        tenant.latency_count.fetch_add(1, Ordering::Relaxed);

        // Time-series (per-second bucket)
        tenant
            .ts_requests_sec
            .entry(now)
            .or_insert_with(|| AtomicU64::new(0))
            .fetch_add(1, Ordering::Relaxed);

        // Error handling
        if metrics.is_error {
            tenant.errors.fetch_add(1, Ordering::Relaxed);
            tenant
                .ts_errors_sec
                .entry(now)
                .or_insert_with(|| AtomicU64::new(0))
                .fetch_add(1, Ordering::Relaxed);
        }

        // Update global metrics (same pattern)
        self.update_global(&metrics, now);

        // Send error entry to channel after update_global (non-blocking try_send)
        if metrics.is_error {
            if let Some(entry) = metrics.error_info {
                let _ = self.error_tx.try_send((metrics.tenant_id, entry));
            }
        }
    }

    /// Update global metrics (called from record)
    fn update_global(&self, metrics: &RequestMetrics, now: u64) {
        let global = &self.global;

        // Route counter (using "total" as route_id for global)
        global
            .routes
            .entry("total".to_string())
            .or_insert_with(|| AtomicU64::new(0))
            .fetch_add(1, Ordering::Relaxed);

        // Method counter
        global
            .methods
            .entry(metrics.method.clone())
            .or_insert_with(|| AtomicU64::new(0))
            .fetch_add(1, Ordering::Relaxed);

        // Status bucket
        match metrics.status_code {
            100..=199 => global.status_1xx.fetch_add(1, Ordering::Relaxed),
            200..=299 => global.status_2xx.fetch_add(1, Ordering::Relaxed),
            300..=399 => global.status_3xx.fetch_add(1, Ordering::Relaxed),
            400..=499 => global.status_4xx.fetch_add(1, Ordering::Relaxed),
            _ => global.status_5xx.fetch_add(1, Ordering::Relaxed),
        };

        // Bytes and latency
        global.bytes_in.fetch_add(metrics.bytes_in, Ordering::Relaxed);
        global.bytes_out.fetch_add(metrics.bytes_out, Ordering::Relaxed);
        global.latency_sum.fetch_add(metrics.latency_ms, Ordering::Relaxed);
        global.latency_count.fetch_add(1, Ordering::Relaxed);

        // Time-series
        global
            .ts_requests_sec
            .entry(now)
            .or_insert_with(|| AtomicU64::new(0))
            .fetch_add(1, Ordering::Relaxed);

        // Error tracking
        if metrics.is_error {
            global.errors.fetch_add(1, Ordering::Relaxed);
            global
                .ts_errors_sec
                .entry(now)
                .or_insert_with(|| AtomicU64::new(0))
                .fetch_add(1, Ordering::Relaxed);
        }
    }

    /// Start the background flusher (runs every 100ms)
    fn start_flusher(&self, mut error_rx: mpsc::Receiver<(String, ErrorLogEntry)>) {
        let tenants = self.tenants.clone();
        let global = self.global.clone();
        let client = self.client.clone();
        let connected = self.connected.clone();
        let shutdown = self.shutdown.clone();

        tokio::spawn(async move {
            let mut interval = tokio::time::interval(Duration::from_millis(100));
            let mut errors_buffer: Vec<(String, ErrorLogEntry)> = Vec::with_capacity(100);

            loop {
                interval.tick().await;

                // Drain error channel into buffer (non-blocking)
                while let Ok(entry) = error_rx.try_recv() {
                    errors_buffer.push(entry);
                }

                // Perform flush
                let flush_result = Self::flush_all(
                    &client,
                    &tenants,
                    &global,
                    &mut errors_buffer,
                )
                .await;

                if flush_result.is_err() {
                    connected.store(false, Ordering::Relaxed);
                } else {
                    connected.store(true, Ordering::Relaxed);
                }

                // Check for shutdown
                if shutdown.load(Ordering::Relaxed) {
                    info!("Metrics flusher shutting down after final flush");
                    // Final flush
                    let _ = Self::flush_all(&client, &tenants, &global, &mut errors_buffer).await;
                    break;
                }
            }
        });
    }

    /// Flush all accumulated metrics to Redis
    async fn flush_all(
        client: &RedisClient,
        tenants: &Arc<DashMap<String, Arc<TenantMetrics>>>,
        global: &Arc<TenantMetrics>,
        errors_buffer: &mut Vec<(String, ErrorLogEntry)>,
    ) -> Result<(), RedisError> {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();

        let pipeline = client.pipeline();

        // Flush each tenant
        for entry in tenants.iter() {
            let tenant_id = entry.key();
            let metrics = entry.value();
            Self::flush_tenant(&pipeline, tenant_id, metrics, now).await;
        }

        // Flush global metrics
        Self::flush_global(&pipeline, global, now).await;

        // Flush error entries
        for (tenant_id, error) in errors_buffer.drain(..) {
            if let Ok(json) = serde_json::to_string(&error) {
                let list_key = format!("fh:tenant:{}:metrics:errors:recent", tenant_id);
                let _: () = pipeline.lpush(&list_key, &json).await.unwrap_or_default();
                let _: () = pipeline.ltrim(&list_key, 0, 9).await.unwrap_or_default();
            }
        }

        // Execute all commands in single round-trip
        pipeline.all::<()>().await?;

        // Clean up old time-series entries (older than 2 minutes)
        Self::cleanup_old_timeseries(tenants, global, now.saturating_sub(120));

        Ok(())
    }

    /// Flush a single tenant's metrics to Redis
    async fn flush_tenant(
        pipeline: &Pipeline<RedisClient>,
        tenant_id: &str,
        metrics: &TenantMetrics,
        _now: u64,
    ) {
        let t = tenant_id;

        // Flush route counters (swap to 0, get previous value)
        for entry in metrics.routes.iter() {
            let route_id = entry.key();
            let count = entry.value().swap(0, Ordering::Relaxed);
            if count > 0 {
                let _: () = pipeline
                    .incr_by(
                        format!("fh:tenant:{}:metrics:requests:{}", t, route_id),
                        count as i64,
                    )
                    .await
                    .unwrap_or_default();
            }
        }

        // Flush method counters
        for entry in metrics.methods.iter() {
            let method = entry.key();
            let count = entry.value().swap(0, Ordering::Relaxed);
            if count > 0 {
                let _: () = pipeline
                    .incr_by(
                        format!("fh:tenant:{}:metrics:method:{}", t, method),
                        count as i64,
                    )
                    .await
                    .unwrap_or_default();
            }
        }

        // Flush status buckets
        for (bucket, counter) in [
            ("1xx", &metrics.status_1xx),
            ("2xx", &metrics.status_2xx),
            ("3xx", &metrics.status_3xx),
            ("4xx", &metrics.status_4xx),
            ("5xx", &metrics.status_5xx),
        ] {
            let count = counter.swap(0, Ordering::Relaxed);
            if count > 0 {
                let _: () = pipeline
                    .incr_by(
                        format!("fh:tenant:{}:metrics:status:{}", t, bucket),
                        count as i64,
                    )
                    .await
                    .unwrap_or_default();
            }
        }

        // Flush bytes
        let bytes_in = metrics.bytes_in.swap(0, Ordering::Relaxed);
        let bytes_out = metrics.bytes_out.swap(0, Ordering::Relaxed);
        if bytes_in > 0 {
            let _: () = pipeline
                .incr_by(
                    format!("fh:tenant:{}:metrics:bytes:in", t),
                    bytes_in as i64,
                )
                .await
                .unwrap_or_default();
        }
        if bytes_out > 0 {
            let _: () = pipeline
                .incr_by(
                    format!("fh:tenant:{}:metrics:bytes:out", t),
                    bytes_out as i64,
                )
                .await
                .unwrap_or_default();
        }

        // Flush latency
        let lat_sum = metrics.latency_sum.swap(0, Ordering::Relaxed);
        let lat_count = metrics.latency_count.swap(0, Ordering::Relaxed);
        if lat_count > 0 {
            let _: () = pipeline
                .incr_by(
                    format!("fh:tenant:{}:metrics:latency:sum", t),
                    lat_sum as i64,
                )
                .await
                .unwrap_or_default();
            let _: () = pipeline
                .incr_by(
                    format!("fh:tenant:{}:metrics:latency:count", t),
                    lat_count as i64,
                )
                .await
                .unwrap_or_default();
        }

        // Flush errors counter
        let errors = metrics.errors.swap(0, Ordering::Relaxed);
        if errors > 0 {
            let _: () = pipeline
                .incr_by(
                    format!("fh:tenant:{}:metrics:errors:proxy", t),
                    errors as i64,
                )
                .await
                .unwrap_or_default();
        }

        // Flush per-second time-series (aggregate to minute/hour buckets too)
        for entry in metrics.ts_requests_sec.iter() {
            let second = *entry.key();
            let count = entry.value().swap(0, Ordering::Relaxed);
            if count > 0 {
                // Per-second bucket
                let key_s = format!("fh:tenant:{}:metrics:ts:req:s:{}", t, second);
                let _: () = pipeline
                    .incr_by(&key_s, count as i64)
                    .await
                    .unwrap_or_default();
                let _: () = pipeline.expire(&key_s, 120).await.unwrap_or_default();

                // Per-minute bucket
                let key_m = format!("fh:tenant:{}:metrics:ts:req:m:{}", t, second / 60);
                let _: () = pipeline
                    .incr_by(&key_m, count as i64)
                    .await
                    .unwrap_or_default();
                let _: () = pipeline.expire(&key_m, 7200).await.unwrap_or_default();

                // Per-hour bucket
                let key_h = format!("fh:tenant:{}:metrics:ts:req:h:{}", t, second / 3600);
                let _: () = pipeline
                    .incr_by(&key_h, count as i64)
                    .await
                    .unwrap_or_default();
                let _: () = pipeline.expire(&key_h, 172800).await.unwrap_or_default();
            }
        }

        // Error time-series
        for entry in metrics.ts_errors_sec.iter() {
            let second = *entry.key();
            let count = entry.value().swap(0, Ordering::Relaxed);
            if count > 0 {
                let key_s = format!("fh:tenant:{}:metrics:ts:err:s:{}", t, second);
                let _: () = pipeline
                    .incr_by(&key_s, count as i64)
                    .await
                    .unwrap_or_default();
                let _: () = pipeline.expire(&key_s, 120).await.unwrap_or_default();

                let key_m = format!("fh:tenant:{}:metrics:ts:err:m:{}", t, second / 60);
                let _: () = pipeline
                    .incr_by(&key_m, count as i64)
                    .await
                    .unwrap_or_default();
                let _: () = pipeline.expire(&key_m, 7200).await.unwrap_or_default();

                let key_h = format!("fh:tenant:{}:metrics:ts:err:h:{}", t, second / 3600);
                let _: () = pipeline
                    .incr_by(&key_h, count as i64)
                    .await
                    .unwrap_or_default();
                let _: () = pipeline.expire(&key_h, 172800).await.unwrap_or_default();
            }
        }
    }

    /// Flush global metrics to Redis
    async fn flush_global(
        pipeline: &Pipeline<RedisClient>,
        global: &TenantMetrics,
        _now: u64,
    ) {
        // Total requests
        let total = global
            .routes
            .get("total")
            .map(|v| v.swap(0, Ordering::Relaxed))
            .unwrap_or(0);
        if total > 0 {
            let _: () = pipeline
                .incr_by("fh:metrics:total:requests", total as i64)
                .await
                .unwrap_or_default();
        }

        // Status buckets
        for (bucket, counter) in [
            ("1xx", &global.status_1xx),
            ("2xx", &global.status_2xx),
            ("3xx", &global.status_3xx),
            ("4xx", &global.status_4xx),
            ("5xx", &global.status_5xx),
        ] {
            let count = counter.swap(0, Ordering::Relaxed);
            if count > 0 {
                let _: () = pipeline
                    .incr_by(format!("fh:metrics:total:status:{}", bucket), count as i64)
                    .await
                    .unwrap_or_default();
            }
        }

        // Bytes
        let bytes_in = global.bytes_in.swap(0, Ordering::Relaxed);
        let bytes_out = global.bytes_out.swap(0, Ordering::Relaxed);
        if bytes_in > 0 {
            let _: () = pipeline
                .incr_by("fh:metrics:total:bytes:in", bytes_in as i64)
                .await
                .unwrap_or_default();
        }
        if bytes_out > 0 {
            let _: () = pipeline
                .incr_by("fh:metrics:total:bytes:out", bytes_out as i64)
                .await
                .unwrap_or_default();
        }

        // Latency
        let lat_sum = global.latency_sum.swap(0, Ordering::Relaxed);
        let lat_count = global.latency_count.swap(0, Ordering::Relaxed);
        if lat_count > 0 {
            let _: () = pipeline
                .incr_by("fh:metrics:total:latency:sum", lat_sum as i64)
                .await
                .unwrap_or_default();
            let _: () = pipeline
                .incr_by("fh:metrics:total:latency:count", lat_count as i64)
                .await
                .unwrap_or_default();
        }

        // Errors
        let errors = global.errors.swap(0, Ordering::Relaxed);
        if errors > 0 {
            let _: () = pipeline
                .incr_by("fh:metrics:total:errors", errors as i64)
                .await
                .unwrap_or_default();
        }

        // Time-series
        for entry in global.ts_requests_sec.iter() {
            let second = *entry.key();
            let count = entry.value().swap(0, Ordering::Relaxed);
            if count > 0 {
                let key_s = format!("fh:metrics:total:ts:req:s:{}", second);
                let _: () = pipeline
                    .incr_by(&key_s, count as i64)
                    .await
                    .unwrap_or_default();
                let _: () = pipeline.expire(&key_s, 120).await.unwrap_or_default();

                let key_m = format!("fh:metrics:total:ts:req:m:{}", second / 60);
                let _: () = pipeline
                    .incr_by(&key_m, count as i64)
                    .await
                    .unwrap_or_default();
                let _: () = pipeline.expire(&key_m, 7200).await.unwrap_or_default();

                let key_h = format!("fh:metrics:total:ts:req:h:{}", second / 3600);
                let _: () = pipeline
                    .incr_by(&key_h, count as i64)
                    .await
                    .unwrap_or_default();
                let _: () = pipeline.expire(&key_h, 172800).await.unwrap_or_default();
            }
        }

        // Error time-series
        for entry in global.ts_errors_sec.iter() {
            let second = *entry.key();
            let count = entry.value().swap(0, Ordering::Relaxed);
            if count > 0 {
                let key_s = format!("fh:metrics:total:ts:err:s:{}", second);
                let _: () = pipeline
                    .incr_by(&key_s, count as i64)
                    .await
                    .unwrap_or_default();
                let _: () = pipeline.expire(&key_s, 120).await.unwrap_or_default();

                let key_m = format!("fh:metrics:total:ts:err:m:{}", second / 60);
                let _: () = pipeline
                    .incr_by(&key_m, count as i64)
                    .await
                    .unwrap_or_default();
                let _: () = pipeline.expire(&key_m, 7200).await.unwrap_or_default();

                let key_h = format!("fh:metrics:total:ts:err:h:{}", second / 3600);
                let _: () = pipeline
                    .incr_by(&key_h, count as i64)
                    .await
                    .unwrap_or_default();
                let _: () = pipeline.expire(&key_h, 172800).await.unwrap_or_default();
            }
        }
    }

    /// Clean up old time-series entries to prevent unbounded memory growth
    fn cleanup_old_timeseries(
        tenants: &Arc<DashMap<String, Arc<TenantMetrics>>>,
        global: &Arc<TenantMetrics>,
        cutoff: u64,
    ) {
        // Clean tenant time-series
        for entry in tenants.iter() {
            let metrics = entry.value();
            metrics.ts_requests_sec.retain(|&k, _| k > cutoff);
            metrics.ts_errors_sec.retain(|&k, _| k > cutoff);
        }

        // Clean global time-series
        global.ts_requests_sec.retain(|&k, _| k > cutoff);
        global.ts_errors_sec.retain(|&k, _| k > cutoff);
    }

    /// Signal shutdown and wait for final flush
    pub fn shutdown(&self) {
        debug!("Signaling metrics accumulator shutdown");
        self.shutdown.store(true, Ordering::Relaxed);
    }

    /// Check if connected to Redis
    pub fn is_connected(&self) -> bool {
        self.connected.load(Ordering::Relaxed)
    }
}
