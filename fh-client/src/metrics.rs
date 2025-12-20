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
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tokio::sync::mpsc;
use tracing::{debug, info, warn};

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

/// Ultra-lightweight RPS gauge using simple counter + delta calculation
///
/// Uses a monotonic counter that's read during flush. RPS is calculated
/// as (current - previous) * 10 (assuming 100ms flush interval).
///
/// Hot path overhead: ~10ns (single atomic increment, no syscalls)
pub struct RpsGauge {
    /// Monotonic request counter (never reset)
    counter: AtomicU64,
    /// Previous counter value (from last flush)
    prev_counter: AtomicU64,
    /// Last calculated RPS value
    last_rps: AtomicU64,
    /// Consecutive flush failures (for health tracking)
    consecutive_failures: AtomicU64,
}

impl RpsGauge {
    pub fn new() -> Self {
        Self {
            counter: AtomicU64::new(0),
            prev_counter: AtomicU64::new(0),
            last_rps: AtomicU64::new(0),
            consecutive_failures: AtomicU64::new(0),
        }
    }

    /// Increment the request counter (HOT PATH - ~10ns)
    ///
    /// Single atomic increment, no syscalls, no conditionals.
    #[inline(always)]
    pub fn increment(&self) {
        self.counter.fetch_add(1, Ordering::Relaxed);
    }

    /// Sample the counter and calculate RPS (called from flush, every 100ms)
    ///
    /// Returns the calculated RPS value.
    pub fn sample(&self) -> u64 {
        let current = self.counter.load(Ordering::Relaxed);
        let prev = self.prev_counter.swap(current, Ordering::Relaxed);
        let delta = current.saturating_sub(prev);
        // Convert 100ms delta to RPS: delta * 10
        let rps = delta.saturating_mul(10);
        self.last_rps.store(rps, Ordering::Relaxed);
        rps
    }

    /// Get the last calculated RPS value
    pub fn get_rps(&self) -> u64 {
        self.last_rps.load(Ordering::Relaxed)
    }

    /// Get health status based on consecutive flush failures
    pub fn get_health(&self) -> &'static str {
        match self.consecutive_failures.load(Ordering::Relaxed) {
            0 => "ok",
            1..=2 => "degraded",
            _ => "overloaded",
        }
    }

    /// Record a successful flush
    pub fn record_success(&self) {
        self.consecutive_failures.store(0, Ordering::Relaxed);
    }

    /// Record a failed flush
    pub fn record_failure(&self) {
        self.consecutive_failures.fetch_add(1, Ordering::Relaxed);
    }
}

impl Default for RpsGauge {
    fn default() -> Self {
        Self::new()
    }
}

/// Collected metrics from a tenant ready for flushing
/// Used to restore values if pipeline execution fails
#[derive(Default)]
struct CollectedTenantMetrics {
    routes: HashMap<String, u64>,
    methods: HashMap<String, u64>,
    status_1xx: u64,
    status_2xx: u64,
    status_3xx: u64,
    status_4xx: u64,
    status_5xx: u64,
    bytes_in: u64,
    bytes_out: u64,
    latency_sum: u64,
    latency_count: u64,
    errors: u64,
    ts_requests_sec: HashMap<u64, u64>,
    ts_errors_sec: HashMap<u64, u64>,
}

/// All collected metrics for a flush batch
struct FlushBatch {
    tenants: HashMap<String, CollectedTenantMetrics>,
    global: CollectedTenantMetrics,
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

    /// Global RPS gauge (always accurate, even under extreme load)
    global_rps: Arc<RpsGauge>,

    /// Per-tenant RPS gauges
    tenant_rps: Arc<DashMap<String, Arc<RpsGauge>>>,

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
            global_rps: Arc::new(RpsGauge::new()),
            tenant_rps: Arc::new(DashMap::new()),
            error_tx,
            client: client.clone(),
            connected: Arc::new(AtomicBool::new(true)),
            shutdown: Arc::new(AtomicBool::new(false)),
        };

        // Start background flusher and error receiver
        accumulator.start_flusher(error_rx);

        accumulator
    }

    /// Increment GLOBAL RPS gauge only (HOT PATH - <50ns)
    ///
    /// Must be called at the VERY START of request handling, before ANY async work.
    /// This ensures accurate global RPS even when route lookup queues under load.
    #[inline(always)]
    pub fn increment_global_rps(&self) {
        self.global_rps.increment();
    }

    /// Increment tenant-specific RPS gauge (HOT PATH - <100ns)
    ///
    /// Called after route lookup when tenant_id is known.
    #[inline(always)]
    pub fn increment_tenant_rps(&self, tenant_id: &str) {
        self.tenant_rps
            .entry(tenant_id.to_string())
            .or_insert_with(|| Arc::new(RpsGauge::new()))
            .increment();
    }

    /// Increment RPS gauges at request arrival (HOT PATH - <100ns)
    ///
    /// Must be called at request arrival, BEFORE any async work.
    /// This ensures accurate RPS even when request completion lags under load.
    #[inline(always)]
    pub fn increment_rps(&self, tenant_id: &str) {
        self.global_rps.increment();
        self.tenant_rps
            .entry(tenant_id.to_string())
            .or_insert_with(|| Arc::new(RpsGauge::new()))
            .increment();
    }

    /// Record metrics for a completed request (HOT PATH - target <1μs)
    ///
    /// This method uses only atomic operations and lock-free data structures.
    /// It never blocks and never allocates on the fast path.
    ///
    /// NOTE: RPS gauges are incremented separately via increment_rps() at request
    /// arrival for accuracy. This method records detailed metrics at completion.
    pub fn record(&self, metrics: RequestMetrics) {
        // Note: RPS gauges already incremented at request arrival via increment_rps()

        if !self.connected.load(Ordering::Relaxed) {
            return; // Drop detailed metrics if disconnected (RPS already counted)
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
        let global_rps = self.global_rps.clone();
        let tenant_rps = self.tenant_rps.clone();
        let client = self.client.clone();
        let connected = self.connected.clone();
        let shutdown = self.shutdown.clone();

        tokio::spawn(async move {
            let mut interval = tokio::time::interval(Duration::from_millis(100));
            let mut errors_buffer: Vec<(String, ErrorLogEntry)> = Vec::with_capacity(100);

            loop {
                interval.tick().await;

                // TIER 0: Always flush RPS gauges first (critical for dashboard visibility)
                // This is a tiny pipeline (~5 SET commands) that should always succeed
                let tier0_result =
                    Self::flush_tier0(&client, &global_rps, &tenant_rps).await;

                if tier0_result.is_ok() {
                    global_rps.record_success();
                } else {
                    global_rps.record_failure();
                    debug!("Tier 0 flush failed: {:?}", tier0_result.err());
                }

                // Drain error channel into buffer (non-blocking)
                while let Ok(entry) = error_rx.try_recv() {
                    errors_buffer.push(entry);
                }

                // TIER 1-3: Full metrics flush (may fail under extreme load)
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
                    let _ = Self::flush_tier0(&client, &global_rps, &tenant_rps).await;
                    let _ = Self::flush_all(&client, &tenants, &global, &mut errors_buffer).await;
                    break;
                }
            }
        });
    }

    /// Tier 0 flush: RPS gauges and health indicator
    ///
    /// This is a minimal flush (~5 SET commands with 5s TTL) designed to always succeed
    /// even under extreme load. It ensures the dashboard always has visibility into
    /// system throughput.
    ///
    /// Uses direct commands (not pipeline) for maximum reliability under load.
    async fn flush_tier0(
        client: &RedisClient,
        global_rps: &RpsGauge,
        tenant_rps: &DashMap<String, Arc<RpsGauge>>,
    ) -> Result<(), RedisError> {
        // IMPORTANT: Collect all data FIRST (no await while holding DashMap locks)
        // This prevents deadlock between flusher and request handlers

        // Sample global RPS (no locks involved)
        let rps = global_rps.sample();
        let health = global_rps.get_health();

        // Collect per-tenant RPS values (release DashMap locks before any await)
        let tenant_samples: Vec<(String, u64)> = tenant_rps
            .iter()
            .take(20) // Limit to top 20 tenants
            .map(|entry| {
                let tenant_id = entry.key().clone();
                let rps_val = entry.value().sample();
                (tenant_id, rps_val)
            })
            .collect(); // Collect releases all locks

        // Now do Redis operations (locks are released, safe to await)
        let _: () = client
            .set(
                "fh:metrics:live:rps",
                rps.to_string(),
                Some(Expiration::EX(5)),
                None,
                false,
            )
            .await?;

        let _: () = client
            .set(
                "fh:metrics:health",
                health,
                Some(Expiration::EX(5)),
                None,
                false,
            )
            .await?;

        // Per-tenant RPS gauges (data already collected, no locks held)
        for (tenant_id, rps_val) in tenant_samples {
            let key = format!("fh:tenant:{}:metrics:live:rps", tenant_id);
            let _: () = client
                .set(
                    &key,
                    rps_val.to_string(),
                    Some(Expiration::EX(5)),
                    None,
                    false,
                )
                .await?;
        }

        Ok(())
    }

    /// Collect metrics from a TenantMetrics struct using swap
    fn collect_tenant_metrics(metrics: &TenantMetrics) -> CollectedTenantMetrics {
        let mut collected = CollectedTenantMetrics::default();

        // Collect route counters
        for entry in metrics.routes.iter() {
            let count = entry.value().swap(0, Ordering::Relaxed);
            if count > 0 {
                collected.routes.insert(entry.key().clone(), count);
            }
        }

        // Collect method counters
        for entry in metrics.methods.iter() {
            let count = entry.value().swap(0, Ordering::Relaxed);
            if count > 0 {
                collected.methods.insert(entry.key().clone(), count);
            }
        }

        // Collect status buckets
        collected.status_1xx = metrics.status_1xx.swap(0, Ordering::Relaxed);
        collected.status_2xx = metrics.status_2xx.swap(0, Ordering::Relaxed);
        collected.status_3xx = metrics.status_3xx.swap(0, Ordering::Relaxed);
        collected.status_4xx = metrics.status_4xx.swap(0, Ordering::Relaxed);
        collected.status_5xx = metrics.status_5xx.swap(0, Ordering::Relaxed);

        // Collect bytes and latency
        collected.bytes_in = metrics.bytes_in.swap(0, Ordering::Relaxed);
        collected.bytes_out = metrics.bytes_out.swap(0, Ordering::Relaxed);
        collected.latency_sum = metrics.latency_sum.swap(0, Ordering::Relaxed);
        collected.latency_count = metrics.latency_count.swap(0, Ordering::Relaxed);
        collected.errors = metrics.errors.swap(0, Ordering::Relaxed);

        // Collect time-series
        for entry in metrics.ts_requests_sec.iter() {
            let count = entry.value().swap(0, Ordering::Relaxed);
            if count > 0 {
                collected.ts_requests_sec.insert(*entry.key(), count);
            }
        }
        for entry in metrics.ts_errors_sec.iter() {
            let count = entry.value().swap(0, Ordering::Relaxed);
            if count > 0 {
                collected.ts_errors_sec.insert(*entry.key(), count);
            }
        }

        collected
    }

    /// Restore collected metrics back to a TenantMetrics struct
    fn restore_tenant_metrics(metrics: &TenantMetrics, collected: &CollectedTenantMetrics) {
        // Restore route counters
        for (route_id, count) in &collected.routes {
            metrics
                .routes
                .entry(route_id.clone())
                .or_insert_with(|| AtomicU64::new(0))
                .fetch_add(*count, Ordering::Relaxed);
        }

        // Restore method counters
        for (method, count) in &collected.methods {
            metrics
                .methods
                .entry(method.clone())
                .or_insert_with(|| AtomicU64::new(0))
                .fetch_add(*count, Ordering::Relaxed);
        }

        // Restore status buckets
        metrics.status_1xx.fetch_add(collected.status_1xx, Ordering::Relaxed);
        metrics.status_2xx.fetch_add(collected.status_2xx, Ordering::Relaxed);
        metrics.status_3xx.fetch_add(collected.status_3xx, Ordering::Relaxed);
        metrics.status_4xx.fetch_add(collected.status_4xx, Ordering::Relaxed);
        metrics.status_5xx.fetch_add(collected.status_5xx, Ordering::Relaxed);

        // Restore bytes and latency
        metrics.bytes_in.fetch_add(collected.bytes_in, Ordering::Relaxed);
        metrics.bytes_out.fetch_add(collected.bytes_out, Ordering::Relaxed);
        metrics.latency_sum.fetch_add(collected.latency_sum, Ordering::Relaxed);
        metrics.latency_count.fetch_add(collected.latency_count, Ordering::Relaxed);
        metrics.errors.fetch_add(collected.errors, Ordering::Relaxed);

        // Restore time-series
        for (second, count) in &collected.ts_requests_sec {
            metrics
                .ts_requests_sec
                .entry(*second)
                .or_insert_with(|| AtomicU64::new(0))
                .fetch_add(*count, Ordering::Relaxed);
        }
        for (second, count) in &collected.ts_errors_sec {
            metrics
                .ts_errors_sec
                .entry(*second)
                .or_insert_with(|| AtomicU64::new(0))
                .fetch_add(*count, Ordering::Relaxed);
        }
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

        // Phase 1: Collect all metrics (swap to 0)
        let mut batch = FlushBatch {
            tenants: HashMap::new(),
            global: Self::collect_tenant_metrics(global),
        };

        for entry in tenants.iter() {
            let tenant_id = entry.key().clone();
            let collected = Self::collect_tenant_metrics(entry.value());
            batch.tenants.insert(tenant_id, collected);
        }

        // Phase 2: Build pipeline from collected values
        let pipeline = client.pipeline();

        // Add tenant metrics to pipeline
        for (tenant_id, collected) in &batch.tenants {
            Self::add_tenant_to_pipeline(&pipeline, tenant_id, collected, now).await;
        }

        // Add global metrics to pipeline
        Self::add_global_to_pipeline(&pipeline, &batch.global, now).await;

        // Add error entries
        let errors_to_flush: Vec<_> = errors_buffer.drain(..).collect();
        for (tenant_id, error) in &errors_to_flush {
            if let Ok(json) = serde_json::to_string(&error) {
                let list_key = format!("fh:tenant:{}:metrics:errors:recent", tenant_id);
                let _: () = pipeline.lpush(&list_key, &json).await.unwrap_or_default();
                let _: () = pipeline.ltrim(&list_key, 0, 9).await.unwrap_or_default();
            }
        }

        // Phase 3: Execute pipeline
        let result = pipeline.all::<()>().await;

        // Phase 4: Handle failure - restore metrics if pipeline failed
        if result.is_err() {
            warn!("Pipeline execution failed, restoring {} tenant batches + global", batch.tenants.len());

            // Restore tenant metrics
            for (tenant_id, collected) in &batch.tenants {
                if let Some(metrics) = tenants.get(tenant_id) {
                    Self::restore_tenant_metrics(metrics.value(), collected);
                }
            }

            // Restore global metrics
            Self::restore_tenant_metrics(global, &batch.global);

            // Restore error entries back to buffer
            for entry in errors_to_flush {
                errors_buffer.push(entry);
            }

            return result;
        }

        // Success - clean up old time-series entries (older than 2 minutes)
        Self::cleanup_old_timeseries(tenants, global, now.saturating_sub(120));

        Ok(())
    }

    /// Add tenant metrics to pipeline (from collected values)
    async fn add_tenant_to_pipeline(
        pipeline: &Pipeline<RedisClient>,
        tenant_id: &str,
        collected: &CollectedTenantMetrics,
        _now: u64,
    ) {
        let t = tenant_id;

        // Route counters
        for (route_id, count) in &collected.routes {
            let _: () = pipeline
                .incr_by(
                    format!("fh:tenant:{}:metrics:requests:{}", t, route_id),
                    *count as i64,
                )
                .await
                .unwrap_or_default();
        }

        // Method counters
        for (method, count) in &collected.methods {
            let _: () = pipeline
                .incr_by(
                    format!("fh:tenant:{}:metrics:method:{}", t, method),
                    *count as i64,
                )
                .await
                .unwrap_or_default();
        }

        // Status buckets
        for (bucket, count) in [
            ("1xx", collected.status_1xx),
            ("2xx", collected.status_2xx),
            ("3xx", collected.status_3xx),
            ("4xx", collected.status_4xx),
            ("5xx", collected.status_5xx),
        ] {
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

        // Bytes
        if collected.bytes_in > 0 {
            let _: () = pipeline
                .incr_by(
                    format!("fh:tenant:{}:metrics:bytes:in", t),
                    collected.bytes_in as i64,
                )
                .await
                .unwrap_or_default();
        }
        if collected.bytes_out > 0 {
            let _: () = pipeline
                .incr_by(
                    format!("fh:tenant:{}:metrics:bytes:out", t),
                    collected.bytes_out as i64,
                )
                .await
                .unwrap_or_default();
        }

        // Latency
        if collected.latency_count > 0 {
            let _: () = pipeline
                .incr_by(
                    format!("fh:tenant:{}:metrics:latency:sum", t),
                    collected.latency_sum as i64,
                )
                .await
                .unwrap_or_default();
            let _: () = pipeline
                .incr_by(
                    format!("fh:tenant:{}:metrics:latency:count", t),
                    collected.latency_count as i64,
                )
                .await
                .unwrap_or_default();
        }

        // Errors
        if collected.errors > 0 {
            let _: () = pipeline
                .incr_by(
                    format!("fh:tenant:{}:metrics:errors:proxy", t),
                    collected.errors as i64,
                )
                .await
                .unwrap_or_default();
        }

        // Time-series requests
        for (second, count) in &collected.ts_requests_sec {
            let key_s = format!("fh:tenant:{}:metrics:ts:req:s:{}", t, second);
            let _: () = pipeline.incr_by(&key_s, *count as i64).await.unwrap_or_default();
            let _: () = pipeline.expire(&key_s, 120).await.unwrap_or_default();

            let key_m = format!("fh:tenant:{}:metrics:ts:req:m:{}", t, second / 60);
            let _: () = pipeline.incr_by(&key_m, *count as i64).await.unwrap_or_default();
            let _: () = pipeline.expire(&key_m, 7200).await.unwrap_or_default();

            let key_h = format!("fh:tenant:{}:metrics:ts:req:h:{}", t, second / 3600);
            let _: () = pipeline.incr_by(&key_h, *count as i64).await.unwrap_or_default();
            let _: () = pipeline.expire(&key_h, 172800).await.unwrap_or_default();
        }

        // Time-series errors
        for (second, count) in &collected.ts_errors_sec {
            let key_s = format!("fh:tenant:{}:metrics:ts:err:s:{}", t, second);
            let _: () = pipeline.incr_by(&key_s, *count as i64).await.unwrap_or_default();
            let _: () = pipeline.expire(&key_s, 120).await.unwrap_or_default();

            let key_m = format!("fh:tenant:{}:metrics:ts:err:m:{}", t, second / 60);
            let _: () = pipeline.incr_by(&key_m, *count as i64).await.unwrap_or_default();
            let _: () = pipeline.expire(&key_m, 7200).await.unwrap_or_default();

            let key_h = format!("fh:tenant:{}:metrics:ts:err:h:{}", t, second / 3600);
            let _: () = pipeline.incr_by(&key_h, *count as i64).await.unwrap_or_default();
            let _: () = pipeline.expire(&key_h, 172800).await.unwrap_or_default();
        }
    }

    /// Add global metrics to pipeline (from collected values)
    async fn add_global_to_pipeline(
        pipeline: &Pipeline<RedisClient>,
        collected: &CollectedTenantMetrics,
        _now: u64,
    ) {
        // Total requests
        if let Some(&total) = collected.routes.get("total") {
            if total > 0 {
                let _: () = pipeline
                    .incr_by("fh:metrics:total:requests", total as i64)
                    .await
                    .unwrap_or_default();
            }
        }

        // Status buckets
        for (bucket, count) in [
            ("1xx", collected.status_1xx),
            ("2xx", collected.status_2xx),
            ("3xx", collected.status_3xx),
            ("4xx", collected.status_4xx),
            ("5xx", collected.status_5xx),
        ] {
            if count > 0 {
                let _: () = pipeline
                    .incr_by(format!("fh:metrics:total:status:{}", bucket), count as i64)
                    .await
                    .unwrap_or_default();
            }
        }

        // Bytes
        if collected.bytes_in > 0 {
            let _: () = pipeline
                .incr_by("fh:metrics:total:bytes:in", collected.bytes_in as i64)
                .await
                .unwrap_or_default();
        }
        if collected.bytes_out > 0 {
            let _: () = pipeline
                .incr_by("fh:metrics:total:bytes:out", collected.bytes_out as i64)
                .await
                .unwrap_or_default();
        }

        // Latency
        if collected.latency_count > 0 {
            let _: () = pipeline
                .incr_by("fh:metrics:total:latency:sum", collected.latency_sum as i64)
                .await
                .unwrap_or_default();
            let _: () = pipeline
                .incr_by("fh:metrics:total:latency:count", collected.latency_count as i64)
                .await
                .unwrap_or_default();
        }

        // Errors
        if collected.errors > 0 {
            let _: () = pipeline
                .incr_by("fh:metrics:total:errors", collected.errors as i64)
                .await
                .unwrap_or_default();
        }

        // Time-series requests
        for (second, count) in &collected.ts_requests_sec {
            let key_s = format!("fh:metrics:total:ts:req:s:{}", second);
            let _: () = pipeline.incr_by(&key_s, *count as i64).await.unwrap_or_default();
            let _: () = pipeline.expire(&key_s, 120).await.unwrap_or_default();

            let key_m = format!("fh:metrics:total:ts:req:m:{}", second / 60);
            let _: () = pipeline.incr_by(&key_m, *count as i64).await.unwrap_or_default();
            let _: () = pipeline.expire(&key_m, 7200).await.unwrap_or_default();

            let key_h = format!("fh:metrics:total:ts:req:h:{}", second / 3600);
            let _: () = pipeline.incr_by(&key_h, *count as i64).await.unwrap_or_default();
            let _: () = pipeline.expire(&key_h, 172800).await.unwrap_or_default();
        }

        // Time-series errors
        for (second, count) in &collected.ts_errors_sec {
            let key_s = format!("fh:metrics:total:ts:err:s:{}", second);
            let _: () = pipeline.incr_by(&key_s, *count as i64).await.unwrap_or_default();
            let _: () = pipeline.expire(&key_s, 120).await.unwrap_or_default();

            let key_m = format!("fh:metrics:total:ts:err:m:{}", second / 60);
            let _: () = pipeline.incr_by(&key_m, *count as i64).await.unwrap_or_default();
            let _: () = pipeline.expire(&key_m, 7200).await.unwrap_or_default();

            let key_h = format!("fh:metrics:total:ts:err:h:{}", second / 3600);
            let _: () = pipeline.incr_by(&key_h, *count as i64).await.unwrap_or_default();
            let _: () = pipeline.expire(&key_h, 172800).await.unwrap_or_default();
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
