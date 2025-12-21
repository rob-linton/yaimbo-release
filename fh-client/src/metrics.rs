//! Summary-based metrics accumulator for high-throughput recording
//!
//! This module provides a simplified, multi-instance-safe metrics system that:
//! - Uses atomic counters for lock-free hot-path recording
//! - Flushes deltas via INCRBY to shared Redis keys (multi-instance safe)
//! - Uses per-instance SET with TTL for connection gauges
//! - Eliminates per-route, per-method, and time-series tracking for efficiency
//!
//! Command count is constant (~89 commands per flush) regardless of RPS,
//! compared to 2000+ commands in the previous tier-based system.

use dashmap::DashMap;
use fred::prelude::*;
use serde::Serialize;
use std::sync::atomic::{AtomicI64, AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tokio::sync::mpsc;
use tracing::{debug, info, warn};
use uuid::Uuid;

/// Error log entry for recent errors list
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
    pub latency_us: u64,  // Microseconds for sub-millisecond precision
    pub is_error: bool,
    pub error_info: Option<ErrorLogEntry>,
}

/// Simplified metrics counters for a tenant
///
/// All fields use atomics for lock-free concurrent access.
/// Values are cumulative; deltas are computed at flush time via swap.
pub struct TenantMetrics {
    // Current cumulative counters
    requests: AtomicU64,
    errors: AtomicU64,
    status_1xx: AtomicU64,
    status_2xx: AtomicU64,
    status_3xx: AtomicU64,
    status_4xx: AtomicU64,
    status_5xx: AtomicU64,
    bytes_in: AtomicU64,
    bytes_out: AtomicU64,
    latency_sum: AtomicU64,
    latency_count: AtomicU64,

    // Previous values for delta calculation (swap pattern)
    prev_requests: AtomicU64,
    prev_errors: AtomicU64,
    prev_status_1xx: AtomicU64,
    prev_status_2xx: AtomicU64,
    prev_status_3xx: AtomicU64,
    prev_status_4xx: AtomicU64,
    prev_status_5xx: AtomicU64,
    prev_bytes_in: AtomicU64,
    prev_bytes_out: AtomicU64,
    prev_latency_sum: AtomicU64,
    prev_latency_count: AtomicU64,
}

impl TenantMetrics {
    pub fn new() -> Self {
        Self {
            requests: AtomicU64::new(0),
            errors: AtomicU64::new(0),
            status_1xx: AtomicU64::new(0),
            status_2xx: AtomicU64::new(0),
            status_3xx: AtomicU64::new(0),
            status_4xx: AtomicU64::new(0),
            status_5xx: AtomicU64::new(0),
            bytes_in: AtomicU64::new(0),
            bytes_out: AtomicU64::new(0),
            latency_sum: AtomicU64::new(0),
            latency_count: AtomicU64::new(0),
            prev_requests: AtomicU64::new(0),
            prev_errors: AtomicU64::new(0),
            prev_status_1xx: AtomicU64::new(0),
            prev_status_2xx: AtomicU64::new(0),
            prev_status_3xx: AtomicU64::new(0),
            prev_status_4xx: AtomicU64::new(0),
            prev_status_5xx: AtomicU64::new(0),
            prev_bytes_in: AtomicU64::new(0),
            prev_bytes_out: AtomicU64::new(0),
            prev_latency_sum: AtomicU64::new(0),
            prev_latency_count: AtomicU64::new(0),
        }
    }

    /// Record detailed metrics for a completed request (HOT PATH - ~20ns)
    ///
    /// NOTE: Does NOT increment the requests counter - that's done separately
    /// by increment_global_rps()/increment_tenant_rps() at request arrival.
    /// Only atomic increments, no allocations, no syscalls.
    /// latency_us is in MICROSECONDS for sub-millisecond precision.
    #[inline(always)]
    pub fn record(
        &self,
        status_code: u16,
        bytes_in: u64,
        bytes_out: u64,
        latency_us: u64,
        is_error: bool,
    ) {
        // Note: requests counter is NOT incremented here - it's done at request
        // arrival via increment_*_rps() for accurate RPS tracking.
        self.bytes_in.fetch_add(bytes_in, Ordering::Relaxed);
        self.bytes_out.fetch_add(bytes_out, Ordering::Relaxed);
        self.latency_sum.fetch_add(latency_us, Ordering::Relaxed);
        self.latency_count.fetch_add(1, Ordering::Relaxed);

        match status_code {
            100..=199 => self.status_1xx.fetch_add(1, Ordering::Relaxed),
            200..=299 => self.status_2xx.fetch_add(1, Ordering::Relaxed),
            300..=399 => self.status_3xx.fetch_add(1, Ordering::Relaxed),
            400..=499 => self.status_4xx.fetch_add(1, Ordering::Relaxed),
            _ => self.status_5xx.fetch_add(1, Ordering::Relaxed),
        };

        if is_error {
            self.errors.fetch_add(1, Ordering::Relaxed);
        }
    }

    /// Peek at deltas since last commit (for INCRBY to Redis)
    ///
    /// Does NOT modify prev_ values. Call commit_snapshot() after successful flush.
    /// Thread-safe and lock-free.
    pub fn peek_deltas(&self) -> (MetricsDelta, MetricsSnapshot) {
        let snapshot = MetricsSnapshot {
            requests: self.requests.load(Ordering::Relaxed),
            errors: self.errors.load(Ordering::Relaxed),
            status_1xx: self.status_1xx.load(Ordering::Relaxed),
            status_2xx: self.status_2xx.load(Ordering::Relaxed),
            status_3xx: self.status_3xx.load(Ordering::Relaxed),
            status_4xx: self.status_4xx.load(Ordering::Relaxed),
            status_5xx: self.status_5xx.load(Ordering::Relaxed),
            bytes_in: self.bytes_in.load(Ordering::Relaxed),
            bytes_out: self.bytes_out.load(Ordering::Relaxed),
            latency_sum: self.latency_sum.load(Ordering::Relaxed),
            latency_count: self.latency_count.load(Ordering::Relaxed),
        };

        let delta = MetricsDelta {
            requests: snapshot.requests.saturating_sub(self.prev_requests.load(Ordering::Relaxed)),
            errors: snapshot.errors.saturating_sub(self.prev_errors.load(Ordering::Relaxed)),
            status_1xx: snapshot.status_1xx.saturating_sub(self.prev_status_1xx.load(Ordering::Relaxed)),
            status_2xx: snapshot.status_2xx.saturating_sub(self.prev_status_2xx.load(Ordering::Relaxed)),
            status_3xx: snapshot.status_3xx.saturating_sub(self.prev_status_3xx.load(Ordering::Relaxed)),
            status_4xx: snapshot.status_4xx.saturating_sub(self.prev_status_4xx.load(Ordering::Relaxed)),
            status_5xx: snapshot.status_5xx.saturating_sub(self.prev_status_5xx.load(Ordering::Relaxed)),
            bytes_in: snapshot.bytes_in.saturating_sub(self.prev_bytes_in.load(Ordering::Relaxed)),
            bytes_out: snapshot.bytes_out.saturating_sub(self.prev_bytes_out.load(Ordering::Relaxed)),
            latency_sum: snapshot.latency_sum.saturating_sub(self.prev_latency_sum.load(Ordering::Relaxed)),
            latency_count: snapshot.latency_count.saturating_sub(self.prev_latency_count.load(Ordering::Relaxed)),
        };

        (delta, snapshot)
    }

    /// Commit a snapshot to prev_ values (call after successful Redis flush)
    ///
    /// This advances the "last flushed" position so next peek_deltas() returns only new data.
    pub fn commit_snapshot(&self, snapshot: &MetricsSnapshot) {
        self.prev_requests.store(snapshot.requests, Ordering::Relaxed);
        self.prev_errors.store(snapshot.errors, Ordering::Relaxed);
        self.prev_status_1xx.store(snapshot.status_1xx, Ordering::Relaxed);
        self.prev_status_2xx.store(snapshot.status_2xx, Ordering::Relaxed);
        self.prev_status_3xx.store(snapshot.status_3xx, Ordering::Relaxed);
        self.prev_status_4xx.store(snapshot.status_4xx, Ordering::Relaxed);
        self.prev_status_5xx.store(snapshot.status_5xx, Ordering::Relaxed);
        self.prev_bytes_in.store(snapshot.bytes_in, Ordering::Relaxed);
        self.prev_bytes_out.store(snapshot.bytes_out, Ordering::Relaxed);
        self.prev_latency_sum.store(snapshot.latency_sum, Ordering::Relaxed);
        self.prev_latency_count.store(snapshot.latency_count, Ordering::Relaxed);
    }
}

impl Default for TenantMetrics {
    fn default() -> Self {
        Self::new()
    }
}

/// Deltas since last flush (for INCRBY to Redis)
#[derive(Default, Clone)]
pub struct MetricsDelta {
    pub requests: u64,
    pub errors: u64,
    pub status_1xx: u64,
    pub status_2xx: u64,
    pub status_3xx: u64,
    pub status_4xx: u64,
    pub status_5xx: u64,
    pub bytes_in: u64,
    pub bytes_out: u64,
    pub latency_sum: u64,
    pub latency_count: u64,
}

impl MetricsDelta {
    /// Check if this delta has any non-zero values worth flushing
    pub fn is_empty(&self) -> bool {
        self.requests == 0
            && self.errors == 0
            && self.status_1xx == 0
            && self.status_2xx == 0
            && self.status_3xx == 0
            && self.status_4xx == 0
            && self.status_5xx == 0
            && self.bytes_in == 0
            && self.bytes_out == 0
            && self.latency_sum == 0
            && self.latency_count == 0
    }
}

/// Snapshot of current counter values for commit after successful flush
#[derive(Clone)]
pub struct MetricsSnapshot {
    pub requests: u64,
    pub errors: u64,
    pub status_1xx: u64,
    pub status_2xx: u64,
    pub status_3xx: u64,
    pub status_4xx: u64,
    pub status_5xx: u64,
    pub bytes_in: u64,
    pub bytes_out: u64,
    pub latency_sum: u64,
    pub latency_count: u64,
}

/// Per-instance connection gauges (SET with TTL)
///
/// These represent current state of THIS instance only.
/// fh-admin aggregates all instances via SCAN + SUM.
pub struct ConnectionGauges {
    /// Active HTTP connections on this instance
    connections: AtomicI64,
    /// Active WebSocket connections on this instance
    websockets: AtomicI64,
}

impl ConnectionGauges {
    pub fn new() -> Self {
        Self {
            connections: AtomicI64::new(0),
            websockets: AtomicI64::new(0),
        }
    }

    pub fn increment_connections(&self) {
        self.connections.fetch_add(1, Ordering::Relaxed);
    }

    pub fn decrement_connections(&self) {
        self.connections.fetch_sub(1, Ordering::Relaxed);
    }

    pub fn increment_websockets(&self) {
        self.websockets.fetch_add(1, Ordering::Relaxed);
    }

    pub fn decrement_websockets(&self) {
        self.websockets.fetch_sub(1, Ordering::Relaxed);
    }

    pub fn get_connections(&self) -> i64 {
        self.connections.load(Ordering::Relaxed)
    }

    pub fn get_websockets(&self) -> i64 {
        self.websockets.load(Ordering::Relaxed)
    }
}

impl Default for ConnectionGauges {
    fn default() -> Self {
        Self::new()
    }
}

/// Summary-based metrics accumulator with multi-instance support
///
/// Key design principles:
/// - INCRBY for shared counters (multi-instance safe, auto-aggregates)
/// - SET with TTL for per-instance gauges (fh-admin aggregates via SCAN)
/// - Single flush task (no tier system complexity)
/// - ~89 commands per flush regardless of RPS
pub struct MetricsAccumulator {
    /// Instance UUID (generated at startup)
    instance_id: String,

    /// Per-tenant metrics
    tenants: Arc<DashMap<String, Arc<TenantMetrics>>>,

    /// Global metrics (aggregated across all tenants on this instance)
    global: Arc<TenantMetrics>,

    /// Global connection gauges (this instance only)
    global_gauges: Arc<ConnectionGauges>,

    /// Per-tenant connection gauges (this instance only)
    tenant_gauges: Arc<DashMap<String, Arc<ConnectionGauges>>>,

    /// Error entries channel (bounded, for recent errors list)
    error_tx: mpsc::Sender<(String, ErrorLogEntry)>,

    /// Redis client reference
    client: RedisClient,

    /// Shutdown signal
    shutdown: Arc<std::sync::atomic::AtomicBool>,
}

impl MetricsAccumulator {
    /// Create a new metrics accumulator with instance UUID
    pub fn new(client: RedisClient) -> Self {
        // Generate unique instance ID at startup
        let instance_id = Uuid::new_v4().to_string();
        info!("Metrics accumulator starting with instance_id: {}", instance_id);

        // Bounded channel for error entries
        // LIMITATION: Buffer is capped at 100 entries. Under extreme error rates (>100/100ms),
        // errors will be dropped rather than backed up. This prevents memory exhaustion and
        // ensures the error_tx.try_send() call remains non-blocking on the hot path.
        let (error_tx, error_rx) = mpsc::channel(100);

        let accumulator = Self {
            instance_id,
            tenants: Arc::new(DashMap::new()),
            global: Arc::new(TenantMetrics::new()),
            global_gauges: Arc::new(ConnectionGauges::new()),
            tenant_gauges: Arc::new(DashMap::new()),
            error_tx,
            client: client.clone(),
            shutdown: Arc::new(std::sync::atomic::AtomicBool::new(false)),
        };

        // Start single background flusher
        accumulator.start_flusher(error_rx);

        accumulator
    }

    /// Get instance ID (for testing/debugging)
    pub fn instance_id(&self) -> &str {
        &self.instance_id
    }

    /// Increment global RPS counter (HOT PATH - ~10ns)
    ///
    /// Called at request arrival, BEFORE any async work.
    #[inline(always)]
    pub fn increment_global_rps(&self) {
        self.global.requests.fetch_add(1, Ordering::Relaxed);
    }

    /// Increment tenant-specific RPS counter (HOT PATH - ~50ns)
    ///
    /// Called after route lookup when tenant_id is known.
    #[inline(always)]
    pub fn increment_tenant_rps(&self, tenant_id: &str) {
        self.tenants
            .entry(tenant_id.to_string())
            .or_insert_with(|| Arc::new(TenantMetrics::new()))
            .requests
            .fetch_add(1, Ordering::Relaxed);
    }

    /// Record metrics for a completed request (HOT PATH - ~100ns)
    ///
    /// Uses atomic increments only. No allocations on fast path.
    pub fn record(&self, metrics: RequestMetrics) {
        // Record to tenant metrics
        let tenant = self
            .tenants
            .entry(metrics.tenant_id.clone())
            .or_insert_with(|| Arc::new(TenantMetrics::new()))
            .clone();

        tenant.record(
            metrics.status_code,
            metrics.bytes_in,
            metrics.bytes_out,
            metrics.latency_us,
            metrics.is_error,
        );

        // Record to global metrics
        self.global.record(
            metrics.status_code,
            metrics.bytes_in,
            metrics.bytes_out,
            metrics.latency_us,
            metrics.is_error,
        );

        // Send error entry to channel (non-blocking)
        if metrics.is_error {
            if let Some(entry) = metrics.error_info {
                let _ = self.error_tx.try_send((metrics.tenant_id, entry));
            }
        }
    }

    /// Increment connection gauge for tenant (and global)
    pub fn increment_connections(&self, tenant_id: &str) {
        self.global_gauges.increment_connections();
        self.tenant_gauges
            .entry(tenant_id.to_string())
            .or_insert_with(|| Arc::new(ConnectionGauges::new()))
            .increment_connections();
    }

    /// Decrement connection gauge for tenant (and global)
    pub fn decrement_connections(&self, tenant_id: &str) {
        self.global_gauges.decrement_connections();
        if let Some(gauge) = self.tenant_gauges.get(tenant_id) {
            gauge.decrement_connections();
        }
    }

    /// Increment WebSocket gauge for tenant (and global)
    pub fn increment_websockets(&self, tenant_id: &str) {
        self.global_gauges.increment_websockets();
        self.tenant_gauges
            .entry(tenant_id.to_string())
            .or_insert_with(|| Arc::new(ConnectionGauges::new()))
            .increment_websockets();
    }

    /// Decrement WebSocket gauge for tenant (and global)
    pub fn decrement_websockets(&self, tenant_id: &str) {
        self.global_gauges.decrement_websockets();
        if let Some(gauge) = self.tenant_gauges.get(tenant_id) {
            gauge.decrement_websockets();
        }
    }

    /// Start single background flusher (100ms interval)
    fn start_flusher(&self, mut error_rx: mpsc::Receiver<(String, ErrorLogEntry)>) {
        let instance_id = self.instance_id.clone();
        let tenants = self.tenants.clone();
        let global = self.global.clone();
        let global_gauges = self.global_gauges.clone();
        let tenant_gauges = self.tenant_gauges.clone();
        let client = self.client.clone();
        let shutdown = self.shutdown.clone();

        tokio::spawn(async move {
            let mut interval = tokio::time::interval(Duration::from_millis(100));
            let mut errors_buffer: Vec<(String, ErrorLogEntry)> = Vec::with_capacity(100);

            loop {
                interval.tick().await;

                // Check for shutdown
                if shutdown.load(Ordering::Relaxed) {
                    info!("Metrics flusher shutting down after final flush");
                    let _ = Self::flush(
                        &client,
                        &instance_id,
                        &tenants,
                        &global,
                        &global_gauges,
                        &tenant_gauges,
                        &mut errors_buffer,
                    )
                    .await;
                    break;
                }

                // Drain error channel into buffer
                while let Ok(entry) = error_rx.try_recv() {
                    errors_buffer.push(entry);
                }

                // Single flush (INCRBY + SET pattern)
                let result = Self::flush(
                    &client,
                    &instance_id,
                    &tenants,
                    &global,
                    &global_gauges,
                    &tenant_gauges,
                    &mut errors_buffer,
                )
                .await;

                if let Err(e) = result {
                    warn!("Metrics flush failed: {}", e);
                }
            }
        });
    }

    /// Flush all metrics to Redis
    ///
    /// Uses hybrid pattern:
    /// - INCRBY for shared counters (multi-instance safe)
    /// - SET with TTL for per-instance gauges
    async fn flush(
        client: &RedisClient,
        instance_id: &str,
        tenants: &DashMap<String, Arc<TenantMetrics>>,
        global: &TenantMetrics,
        global_gauges: &ConnectionGauges,
        tenant_gauges: &DashMap<String, Arc<ConnectionGauges>>,
        errors_buffer: &mut Vec<(String, ErrorLogEntry)>,
    ) -> Result<(), RedisError> {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();

        // === PHASE 1: Collect all deltas (lock-free reads, no modification yet) ===
        // peek_deltas() returns (delta, snapshot) - snapshot is committed only after success
        let (global_delta, global_snapshot) = global.peek_deltas();
        let tenant_data: Vec<(String, MetricsDelta, MetricsSnapshot)> = tenants
            .iter()
            .take(1000) // Limit to 1000 tenants per flush
            .map(|entry| {
                let tenant_id = entry.key().clone();
                let (delta, snapshot) = entry.value().peek_deltas();
                (tenant_id, delta, snapshot)
            })
            .collect();

        // Collect gauge values
        let global_connections = global_gauges.get_connections();
        let global_websockets = global_gauges.get_websockets();
        let tenant_gauge_values: Vec<(String, i64, i64)> = tenant_gauges
            .iter()
            .take(1000)
            .map(|entry| {
                let tenant_id = entry.key().clone();
                let conns = entry.value().get_connections();
                let ws = entry.value().get_websockets();
                (tenant_id, conns, ws)
            })
            .collect();

        // Drain errors
        let errors_to_flush: Vec<_> = errors_buffer.drain(..).collect();

        // === PHASE 2: Build pipeline ===
        let pipeline = client.pipeline();

        // --- Global counters (INCRBY) ---
        if !global_delta.is_empty() {
            if global_delta.requests > 0 {
                pipeline.incr_by::<(), _>("fh:metrics:total:requests", global_delta.requests as i64).await?;
            }
            if global_delta.errors > 0 {
                pipeline.incr_by::<(), _>("fh:metrics:total:errors", global_delta.errors as i64).await?;
            }
            if global_delta.status_1xx > 0 {
                pipeline.incr_by::<(), _>("fh:metrics:total:status:1xx", global_delta.status_1xx as i64).await?;
            }
            if global_delta.status_2xx > 0 {
                pipeline.incr_by::<(), _>("fh:metrics:total:status:2xx", global_delta.status_2xx as i64).await?;
            }
            if global_delta.status_3xx > 0 {
                pipeline.incr_by::<(), _>("fh:metrics:total:status:3xx", global_delta.status_3xx as i64).await?;
            }
            if global_delta.status_4xx > 0 {
                pipeline.incr_by::<(), _>("fh:metrics:total:status:4xx", global_delta.status_4xx as i64).await?;
            }
            if global_delta.status_5xx > 0 {
                pipeline.incr_by::<(), _>("fh:metrics:total:status:5xx", global_delta.status_5xx as i64).await?;
            }
            if global_delta.bytes_in > 0 {
                pipeline.incr_by::<(), _>("fh:metrics:total:bytes:in", global_delta.bytes_in as i64).await?;
            }
            if global_delta.bytes_out > 0 {
                pipeline.incr_by::<(), _>("fh:metrics:total:bytes:out", global_delta.bytes_out as i64).await?;
            }
            if global_delta.latency_sum > 0 {
                pipeline.incr_by::<(), _>("fh:metrics:total:latency:sum", global_delta.latency_sum as i64).await?;
            }
            if global_delta.latency_count > 0 {
                pipeline.incr_by::<(), _>("fh:metrics:total:latency:count", global_delta.latency_count as i64).await?;
            }
        }

        // --- Global instance gauges (SET with TTL) ---
        let inst_prefix = format!("fh:metrics:instance:{}", instance_id);
        pipeline.set::<(), _, _>(
            format!("{}:connections", inst_prefix),
            global_connections,
            Some(Expiration::EX(30)),
            None,
            false,
        ).await?;
        pipeline.set::<(), _, _>(
            format!("{}:websockets", inst_prefix),
            global_websockets,
            Some(Expiration::EX(30)),
            None,
            false,
        ).await?;
        pipeline.set::<(), _, _>(
            format!("{}:heartbeat", inst_prefix),
            now,
            Some(Expiration::EX(30)),
            None,
            false,
        ).await?;

        // Health indicator (always "ok" - no tier system)
        pipeline.set::<(), _, _>(
            "fh:metrics:health",
            "ok",
            Some(Expiration::EX(30)),
            None,
            false,
        ).await?;

        // --- Per-tenant counters (INCRBY) ---
        for (tenant_id, delta, _snapshot) in &tenant_data {
            if delta.is_empty() {
                continue;
            }

            let prefix = format!("fh:tenant:{}:metrics", tenant_id);

            if delta.requests > 0 {
                pipeline.incr_by::<(), _>(format!("{}:requests", prefix), delta.requests as i64).await?;
            }
            if delta.errors > 0 {
                pipeline.incr_by::<(), _>(format!("{}:errors:proxy", prefix), delta.errors as i64).await?;
            }
            if delta.status_1xx > 0 {
                pipeline.incr_by::<(), _>(format!("{}:status:1xx", prefix), delta.status_1xx as i64).await?;
            }
            if delta.status_2xx > 0 {
                pipeline.incr_by::<(), _>(format!("{}:status:2xx", prefix), delta.status_2xx as i64).await?;
            }
            if delta.status_3xx > 0 {
                pipeline.incr_by::<(), _>(format!("{}:status:3xx", prefix), delta.status_3xx as i64).await?;
            }
            if delta.status_4xx > 0 {
                pipeline.incr_by::<(), _>(format!("{}:status:4xx", prefix), delta.status_4xx as i64).await?;
            }
            if delta.status_5xx > 0 {
                pipeline.incr_by::<(), _>(format!("{}:status:5xx", prefix), delta.status_5xx as i64).await?;
            }
            if delta.bytes_in > 0 {
                pipeline.incr_by::<(), _>(format!("{}:bytes:in", prefix), delta.bytes_in as i64).await?;
            }
            if delta.bytes_out > 0 {
                pipeline.incr_by::<(), _>(format!("{}:bytes:out", prefix), delta.bytes_out as i64).await?;
            }
            if delta.latency_sum > 0 {
                pipeline.incr_by::<(), _>(format!("{}:latency:sum", prefix), delta.latency_sum as i64).await?;
            }
            if delta.latency_count > 0 {
                pipeline.incr_by::<(), _>(format!("{}:latency:count", prefix), delta.latency_count as i64).await?;
            }
        }

        // --- Per-tenant instance gauges (SET with TTL) ---
        for (tenant_id, conns, ws) in &tenant_gauge_values {
            let inst_prefix = format!("fh:tenant:{}:metrics:instance:{}", tenant_id, instance_id);
            pipeline.set::<(), _, _>(
                format!("{}:connections", inst_prefix),
                *conns,
                Some(Expiration::EX(30)),
                None,
                false,
            ).await?;
            pipeline.set::<(), _, _>(
                format!("{}:websockets", inst_prefix),
                *ws,
                Some(Expiration::EX(30)),
                None,
                false,
            ).await?;
        }

        // --- Error entries (LPUSH + LTRIM) ---
        for (tenant_id, error) in &errors_to_flush {
            if let Ok(json) = serde_json::to_string(&error) {
                let list_key = format!("fh:tenant:{}:metrics:errors:recent", tenant_id);
                pipeline.lpush::<(), _, _>(&list_key, &json).await?;
                pipeline.ltrim::<(), _>(&list_key, 0, 9).await?;
            }
        }

        // === PHASE 3: Execute pipeline ===
        let result = pipeline.all::<()>().await;

        if result.is_ok() {
            // === PHASE 4: Commit snapshots (only after successful flush) ===
            // This ensures no data loss on pipeline failure
            global.commit_snapshot(&global_snapshot);
            for (tenant_id, _delta, snapshot) in &tenant_data {
                if let Some(tenant) = tenants.get(tenant_id) {
                    tenant.commit_snapshot(snapshot);
                }
            }
        } else if let Err(ref e) = result {
            debug!("Pipeline execution failed: {}, restoring error buffer", e);
            // Restore errors to buffer for retry
            // Note: Counter deltas are NOT committed, so they'll be included in next flush
            for entry in errors_to_flush {
                errors_buffer.push(entry);
            }
        }

        result
    }

    /// Signal graceful shutdown
    pub fn shutdown(&self) {
        debug!("Signaling metrics accumulator shutdown");
        self.shutdown.store(true, Ordering::Relaxed);
    }
}
