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

// ConnectionProfile fields and methods for future per-connection analytics
#![allow(dead_code)]

use dashmap::DashMap;
use fred::prelude::*;
use parking_lot::RwLock;
use serde::Serialize;
use std::collections::HashSet;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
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

/// Bot block entry for recent blocks list
#[derive(Serialize, Clone)]
pub struct BotBlockEntry {
    pub ts: i64,
    pub ip: String,
    pub category: String,
    pub path: String,
}

/// WAF block entry for recent blocks list
#[derive(Serialize, Clone)]
pub struct WafBlockEntry {
    pub ts: i64,
    pub ip: String,
    pub rule_id: String,
    pub category: String,
    pub severity: String,
    pub message: String,
    pub path: String,
}

/// DoS block entry for recent blocks list
#[derive(Serialize, Clone)]
pub struct DosBlockEntry {
    pub ts: i64,
    pub ip: String,
    pub reason: String,
    pub block_type: String,  // "block", "throttle", "challenge"
    pub ttl_secs: u64,
    pub path: String,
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

// ============================================================================
// Connection Profile System (Per-IP Behavioral Tracking)
// ============================================================================

/// Maximum number of IPs to track in the profile cache
const MAX_PROFILE_CACHE_SIZE: usize = 10_000;

/// TTL for profile entries (1 hour)
const PROFILE_TTL_SECS: u64 = 3600;

/// Maximum User-Agent length to store
const MAX_UA_LENGTH: usize = 256;

/// Maximum header names to track per IP
const MAX_HEADER_NAMES: usize = 50;

/// Maximum routes to track per IP
const MAX_TOP_ROUTES: usize = 10;

/// Maximum query params to track per IP
const MAX_TOP_PARAMS: usize = 10;

/// Header fingerprint bitfield flags
pub mod header_flags {
    pub const HAS_ACCEPT_LANGUAGE: u32 = 1 << 0;
    pub const HAS_ACCEPT_ENCODING: u32 = 1 << 1;
    pub const HAS_REFERER: u32 = 1 << 2;
    pub const HAS_COOKIE: u32 = 1 << 3;
    pub const HAS_DNT: u32 = 1 << 4;
    pub const HAS_SEC_FETCH: u32 = 1 << 5;
    pub const HAS_ORIGIN: u32 = 1 << 6;
}

/// Route entry with request count
#[derive(Clone, Serialize)]
pub struct RouteEntry {
    pub route_id: String,
    pub path: String,
    pub count: u64,
}

/// Query parameter entry with count
#[derive(Clone, Serialize)]
pub struct ParamEntry {
    pub name: String,
    pub count: u64,
}

/// Deltas for connection profile flush (request and error increments)
pub struct ProfileDeltas {
    pub requests: u64,
    pub errors_4xx: u64,
    pub errors_5xx: u64,
}

/// Snapshot of connection profile counter values for commit after flush
///
/// This must be passed to commit_flush() to avoid race conditions where
/// requests arriving between peek and commit would be lost.
pub struct ProfileSnapshot {
    pub requests: u64,
    pub errors_4xx: u64,
    pub errors_5xx: u64,
}

/// Connection profile for per-IP behavioral tracking
///
/// Tracks request patterns, headers, user-agents, and timing data
/// for bot detection and traffic analysis.
pub struct ConnectionProfile {
    // Identity
    pub tenant_id: String,
    pub first_seen: Instant,
    pub last_seen: AtomicU64,  // Unix timestamp for serialization

    // Request counters (atomics for lock-free hot path)
    pub requests: AtomicU64,
    pub errors_4xx: AtomicU64,
    pub errors_5xx: AtomicU64,
    pub status_1xx: AtomicU64,
    pub status_2xx: AtomicU64,
    pub status_3xx: AtomicU64,
    pub bytes_in: AtomicU64,
    pub bytes_out: AtomicU64,

    // Previous values for delta calculation
    prev_requests: AtomicU64,
    prev_errors_4xx: AtomicU64,
    prev_errors_5xx: AtomicU64,

    // User-Agent fingerprint (RwLock for rare writes)
    user_agent: RwLock<String>,
    ua_consistent: AtomicBool,
    unique_ua_count: AtomicU64,
    is_known_bot: AtomicBool,

    // Header fingerprint
    header_fingerprint: AtomicU64,
    header_fingerprint_consistent: AtomicBool,

    // Request timing (circular buffer of last 5 timestamps)
    request_times: RwLock<[u64; 5]>,
    request_time_index: AtomicU64,
    burst_detected: AtomicBool,

    // Route tracking (top 10)
    top_routes: RwLock<Vec<RouteEntry>>,
    unique_path_count: AtomicU64,
    robots_txt_accessed: AtomicBool,
    sitemap_accessed: AtomicBool,

    // Query param tracking (top 10)
    top_params: RwLock<Vec<ParamEntry>>,
    unique_param_count: AtomicU64,

    // Header names seen
    header_names: RwLock<HashSet<String>>,
    unusual_headers: AtomicBool,

    // GeoIP caching (looked up once per connection profile)
    country_code: RwLock<Option<String>>,
    asn: RwLock<Option<String>>,
    geo_looked_up: AtomicBool,

    // Flush tracking
    needs_flush: AtomicBool,
}

impl ConnectionProfile {
    /// Create a new connection profile for an IP
    pub fn new(tenant_id: String, user_agent: &str, header_fingerprint: u32, header_names: HashSet<String>) -> Self {
        let now_secs = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();

        let is_bot = Self::detect_known_bot(user_agent);
        let has_unusual = Self::has_unusual_headers(&header_names);

        Self {
            tenant_id,
            first_seen: Instant::now(),
            last_seen: AtomicU64::new(now_secs),
            requests: AtomicU64::new(0),  // Will be incremented by record_first_request
            errors_4xx: AtomicU64::new(0),
            errors_5xx: AtomicU64::new(0),
            status_1xx: AtomicU64::new(0),
            status_2xx: AtomicU64::new(0),
            status_3xx: AtomicU64::new(0),
            bytes_in: AtomicU64::new(0),
            bytes_out: AtomicU64::new(0),
            prev_requests: AtomicU64::new(0),
            prev_errors_4xx: AtomicU64::new(0),
            prev_errors_5xx: AtomicU64::new(0),
            user_agent: RwLock::new(user_agent.chars().take(MAX_UA_LENGTH).collect()),
            ua_consistent: AtomicBool::new(true),
            unique_ua_count: AtomicU64::new(1),
            is_known_bot: AtomicBool::new(is_bot),
            header_fingerprint: AtomicU64::new(header_fingerprint as u64),
            header_fingerprint_consistent: AtomicBool::new(true),
            request_times: RwLock::new([now_secs; 5]),
            request_time_index: AtomicU64::new(0),
            burst_detected: AtomicBool::new(false),
            top_routes: RwLock::new(Vec::with_capacity(MAX_TOP_ROUTES)),
            unique_path_count: AtomicU64::new(0),
            robots_txt_accessed: AtomicBool::new(false),
            sitemap_accessed: AtomicBool::new(false),
            top_params: RwLock::new(Vec::with_capacity(MAX_TOP_PARAMS)),
            unique_param_count: AtomicU64::new(0),
            header_names: RwLock::new(header_names),
            unusual_headers: AtomicBool::new(has_unusual),
            country_code: RwLock::new(None),
            asn: RwLock::new(None),
            geo_looked_up: AtomicBool::new(false),
            needs_flush: AtomicBool::new(true),
        }
    }

    /// Record the first request for a new profile (called right after new())
    ///
    /// This records status, bytes, route, and params that aren't captured in new()
    pub fn record_first_request(
        &self,
        status_code: u16,
        bytes_in: u64,
        bytes_out: u64,
        route_id: &str,
        path: &str,
        query_params: &[&str],
    ) {
        // Increment request counter
        self.requests.fetch_add(1, Ordering::Relaxed);

        // Record bytes
        self.bytes_in.fetch_add(bytes_in, Ordering::Relaxed);
        self.bytes_out.fetch_add(bytes_out, Ordering::Relaxed);

        // Update status counter
        match status_code {
            100..=199 => { self.status_1xx.fetch_add(1, Ordering::Relaxed); }
            200..=299 => { self.status_2xx.fetch_add(1, Ordering::Relaxed); }
            300..=399 => { self.status_3xx.fetch_add(1, Ordering::Relaxed); }
            400..=499 => { self.errors_4xx.fetch_add(1, Ordering::Relaxed); }
            _ => { self.errors_5xx.fetch_add(1, Ordering::Relaxed); }
        }

        // Record route
        self.update_route(route_id, path);

        // Check for crawler paths
        let path_lower = path.to_lowercase();
        if path_lower.contains("robots.txt") {
            self.robots_txt_accessed.store(true, Ordering::Relaxed);
        }
        if path_lower.contains("sitemap") {
            self.sitemap_accessed.store(true, Ordering::Relaxed);
        }

        // Record query params
        for param in query_params {
            self.update_param(param);
        }

        self.needs_flush.store(true, Ordering::Relaxed);
    }

    /// Record a request from this IP (HOT PATH)
    #[inline]
    pub fn record_request(
        &self,
        status_code: u16,
        bytes_in: u64,
        bytes_out: u64,
        user_agent: &str,
        header_fingerprint: u32,
        new_headers: &HashSet<String>,
        route_id: &str,
        path: &str,
        query_params: &[&str],
    ) {
        let now_secs = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();

        // Update last seen
        self.last_seen.store(now_secs, Ordering::Relaxed);

        // Increment request counter
        self.requests.fetch_add(1, Ordering::Relaxed);

        // Update bytes
        self.bytes_in.fetch_add(bytes_in, Ordering::Relaxed);
        self.bytes_out.fetch_add(bytes_out, Ordering::Relaxed);

        // Update status counters
        match status_code {
            100..=199 => { self.status_1xx.fetch_add(1, Ordering::Relaxed); }
            200..=299 => { self.status_2xx.fetch_add(1, Ordering::Relaxed); }
            300..=399 => { self.status_3xx.fetch_add(1, Ordering::Relaxed); }
            400..=499 => { self.errors_4xx.fetch_add(1, Ordering::Relaxed); }
            _ => { self.errors_5xx.fetch_add(1, Ordering::Relaxed); }
        }

        // Check User-Agent consistency
        {
            let stored_ua = self.user_agent.read();
            if stored_ua.as_str() != user_agent.chars().take(MAX_UA_LENGTH).collect::<String>() {
                self.ua_consistent.store(false, Ordering::Relaxed);
                self.unique_ua_count.fetch_add(1, Ordering::Relaxed);
            }
        }

        // Check header fingerprint consistency
        let stored_fp = self.header_fingerprint.load(Ordering::Relaxed) as u32;
        if stored_fp != header_fingerprint {
            self.header_fingerprint_consistent.store(false, Ordering::Relaxed);
        }

        // Add new header names (up to cap)
        {
            let mut headers = self.header_names.write();
            for h in new_headers {
                if headers.len() < MAX_HEADER_NAMES {
                    if headers.insert(h.clone()) && Self::is_unusual_header(h) {
                        self.unusual_headers.store(true, Ordering::Relaxed);
                    }
                }
            }
        }

        // Update request timing (circular buffer for burst detection)
        {
            let idx = self.request_time_index.fetch_add(1, Ordering::Relaxed) as usize % 5;
            let mut times = self.request_times.write();
            times[idx] = now_secs;

            // Check for burst (>10 requests in 1 second)
            let oldest = times.iter().min().copied().unwrap_or(0);
            if now_secs - oldest <= 1 && self.requests.load(Ordering::Relaxed) >= 10 {
                self.burst_detected.store(true, Ordering::Relaxed);
            }
        }

        // Update route tracking
        self.update_route(route_id, path);

        // Check for crawler paths
        let path_lower = path.to_lowercase();
        if path_lower.contains("robots.txt") {
            self.robots_txt_accessed.store(true, Ordering::Relaxed);
        }
        if path_lower.contains("sitemap") {
            self.sitemap_accessed.store(true, Ordering::Relaxed);
        }

        // Update query param tracking
        for param in query_params {
            self.update_param(param);
        }

        // Mark as needing flush
        self.needs_flush.store(true, Ordering::Relaxed);
    }

    /// Update route tracking (top 10 by count)
    pub fn update_route(&self, route_id: &str, path: &str) {
        let mut routes = self.top_routes.write();

        // Find existing entry
        if let Some(entry) = routes.iter_mut().find(|e| e.route_id == route_id && e.path == path) {
            entry.count += 1;
            // Re-sort by count descending
            routes.sort_by(|a, b| b.count.cmp(&a.count));
            return;
        }

        // New route
        self.unique_path_count.fetch_add(1, Ordering::Relaxed);

        if routes.len() < MAX_TOP_ROUTES {
            // Room to add
            routes.push(RouteEntry {
                route_id: route_id.to_string(),
                path: path.to_string(),
                count: 1,
            });
            routes.sort_by(|a, b| b.count.cmp(&a.count));
        } else {
            // Check if we can replace lowest count entry
            if let Some(last) = routes.last() {
                if last.count == 1 {
                    routes.pop();
                    routes.push(RouteEntry {
                        route_id: route_id.to_string(),
                        path: path.to_string(),
                        count: 1,
                    });
                }
            }
        }
    }

    /// Update query param tracking (top 10 by count)
    pub fn update_param(&self, param_name: &str) {
        let mut params = self.top_params.write();

        // Find existing entry
        if let Some(entry) = params.iter_mut().find(|e| e.name == param_name) {
            entry.count += 1;
            params.sort_by(|a, b| b.count.cmp(&a.count));
            return;
        }

        // New param
        self.unique_param_count.fetch_add(1, Ordering::Relaxed);

        if params.len() < MAX_TOP_PARAMS {
            params.push(ParamEntry {
                name: param_name.to_string(),
                count: 1,
            });
            params.sort_by(|a, b| b.count.cmp(&a.count));
        } else {
            if let Some(last) = params.last() {
                if last.count == 1 {
                    params.pop();
                    params.push(ParamEntry {
                        name: param_name.to_string(),
                        count: 1,
                    });
                }
            }
        }
    }

    /// Detect if User-Agent indicates a known bot
    fn detect_known_bot(ua: &str) -> bool {
        let ua_lower = ua.to_lowercase();
        ua_lower.contains("bot")
            || ua_lower.contains("crawler")
            || ua_lower.contains("spider")
            || ua_lower.contains("curl")
            || ua_lower.contains("wget")
            || ua_lower.contains("python")
            || ua_lower.contains("go-http")
            || ua_lower.contains("java/")
            || ua_lower.contains("httpclient")
    }

    /// Check if a header name is unusual (not standard browser headers)
    fn is_unusual_header(name: &str) -> bool {
        let name_lower = name.to_lowercase();
        name_lower.starts_with("x-bot")
            || name_lower.starts_with("x-crawler")
            || (name_lower.starts_with("x-") && !name_lower.starts_with("x-forwarded")
                && !name_lower.starts_with("x-real")
                && !name_lower.starts_with("x-request"))
    }

    /// Check if header set contains unusual headers
    fn has_unusual_headers(headers: &HashSet<String>) -> bool {
        headers.iter().any(|h| Self::is_unusual_header(h))
    }

    /// Get age in seconds since first seen
    pub fn age_secs(&self) -> u64 {
        self.first_seen.elapsed().as_secs()
    }

    /// Get seconds since last request
    pub fn idle_secs(&self) -> u64 {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();
        now.saturating_sub(self.last_seen.load(Ordering::Relaxed))
    }

    /// Check if this profile is stale (no activity for TTL)
    pub fn is_stale(&self) -> bool {
        self.idle_secs() > PROFILE_TTL_SECS
    }

    /// Check if GeoIP has been looked up for this profile
    pub fn geo_looked_up(&self) -> bool {
        self.geo_looked_up.load(Ordering::Relaxed)
    }

    /// Get cached country code if available
    pub fn get_country_code(&self) -> Option<String> {
        self.country_code.read().clone()
    }

    /// Get cached ASN if available
    pub fn get_asn(&self) -> Option<String> {
        self.asn.read().clone()
    }

    /// Set GeoIP info (called once after lookup)
    pub fn set_geo_info(&self, country_code: Option<String>, asn: Option<String>) {
        *self.country_code.write() = country_code;
        *self.asn.write() = asn;
        self.geo_looked_up.store(true, Ordering::Relaxed);
    }

    /// Peek at deltas since last flush, returning (deltas, snapshot)
    ///
    /// The snapshot must be passed to commit_flush() after successful Redis write
    /// to avoid losing data from requests that arrive between peek and commit.
    pub fn peek_deltas(&self) -> (ProfileDeltas, ProfileSnapshot) {
        let snapshot = ProfileSnapshot {
            requests: self.requests.load(Ordering::Relaxed),
            errors_4xx: self.errors_4xx.load(Ordering::Relaxed),
            errors_5xx: self.errors_5xx.load(Ordering::Relaxed),
        };

        let deltas = ProfileDeltas {
            requests: snapshot.requests.saturating_sub(self.prev_requests.load(Ordering::Relaxed)),
            errors_4xx: snapshot.errors_4xx.saturating_sub(self.prev_errors_4xx.load(Ordering::Relaxed)),
            errors_5xx: snapshot.errors_5xx.saturating_sub(self.prev_errors_5xx.load(Ordering::Relaxed)),
        };

        (deltas, snapshot)
    }

    /// Commit snapshot values as previous (after successful flush)
    ///
    /// IMPORTANT: Must use the snapshot from peek_deltas(), not current values,
    /// to avoid losing data from requests that arrive between peek and commit.
    pub fn commit_flush(&self, snapshot: &ProfileSnapshot) {
        self.prev_requests.store(snapshot.requests, Ordering::Relaxed);
        self.prev_errors_4xx.store(snapshot.errors_4xx, Ordering::Relaxed);
        self.prev_errors_5xx.store(snapshot.errors_5xx, Ordering::Relaxed);
        self.needs_flush.store(false, Ordering::Relaxed);
    }

    /// Serialize profile to JSON for Redis storage
    pub fn to_json(&self) -> serde_json::Value {
        let first_seen = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs()
            .saturating_sub(self.age_secs());

        let requests = self.requests.load(Ordering::Relaxed);
        let errors_4xx = self.errors_4xx.load(Ordering::Relaxed);
        let errors_5xx = self.errors_5xx.load(Ordering::Relaxed);
        let header_fp = self.header_fingerprint.load(Ordering::Relaxed) as u32;

        // Calculate requests per minute based on age
        let age_secs = self.age_secs();
        let requests_per_minute = if age_secs > 0 {
            (requests as f64 / age_secs as f64) * 60.0
        } else {
            0.0
        };

        serde_json::json!({
            "first_seen": first_seen,
            "last_seen": self.last_seen.load(Ordering::Relaxed),
            "requests": requests,
            "errors_4xx": errors_4xx,
            "errors_5xx": errors_5xx,
            "status_1xx": self.status_1xx.load(Ordering::Relaxed),
            "status_2xx": self.status_2xx.load(Ordering::Relaxed),
            "status_3xx": self.status_3xx.load(Ordering::Relaxed),
            "status_4xx": errors_4xx,  // 4xx errors = 4xx status codes
            "status_5xx": errors_5xx,  // 5xx errors = 5xx status codes
            "bytes_in": self.bytes_in.load(Ordering::Relaxed),
            "bytes_out": self.bytes_out.load(Ordering::Relaxed),
            "user_agent": *self.user_agent.read(),
            "ua_consistent": self.ua_consistent.load(Ordering::Relaxed),
            "unique_ua_count": self.unique_ua_count.load(Ordering::Relaxed),
            "is_known_bot": self.is_known_bot.load(Ordering::Relaxed),
            "header_fingerprint": header_fp,
            "has_accept_language": (header_fp & header_flags::HAS_ACCEPT_LANGUAGE) != 0,
            "has_referer": (header_fp & header_flags::HAS_REFERER) != 0,
            "requests_per_minute": requests_per_minute,
            "burst_detected": self.burst_detected.load(Ordering::Relaxed),
            "top_routes": *self.top_routes.read(),
            "unique_paths": self.unique_path_count.load(Ordering::Relaxed),
            "robots_txt_accessed": self.robots_txt_accessed.load(Ordering::Relaxed),
            "sitemap_accessed": self.sitemap_accessed.load(Ordering::Relaxed),
            "top_params": *self.top_params.read(),
            "unique_params": self.unique_param_count.load(Ordering::Relaxed),
            "headers_seen": self.header_names.read().iter().cloned().collect::<Vec<_>>(),
            "header_count": self.header_names.read().len(),
            "unusual_headers": self.unusual_headers.load(Ordering::Relaxed),
        })
    }

    /// Extract behavioral signals for the WAF trust system
    ///
    /// This method extracts key behavioral indicators from the connection profile
    /// for use by the adaptive WAF trust system. The signals help determine
    /// whether to relax or tighten the anomaly threshold for this IP.
    ///
    /// Should be called periodically (e.g., every 10th request) rather than
    /// on every request to minimize overhead.
    pub fn to_behavioral_signals(&self) -> crate::waf::trust::BehavioralSignals {
        let requests = self.requests.load(Ordering::Relaxed);
        let errors_4xx = self.errors_4xx.load(Ordering::Relaxed);
        let errors_5xx = self.errors_5xx.load(Ordering::Relaxed);

        let error_rate = if requests > 0 {
            (errors_4xx + errors_5xx) as f64 / requests as f64
        } else {
            0.0
        };

        crate::waf::trust::BehavioralSignals {
            ua_consistent: self.ua_consistent.load(Ordering::Relaxed),
            header_fingerprint_consistent: self.header_fingerprint_consistent.load(Ordering::Relaxed),
            burst_detected: self.burst_detected.load(Ordering::Relaxed),
            is_known_bot: self.is_known_bot.load(Ordering::Relaxed),
            error_rate,
            request_count: requests,
            robots_txt_accessed: self.robots_txt_accessed.load(Ordering::Relaxed),
        }
    }
}

/// Compute header fingerprint bitfield from request headers
pub fn compute_header_fingerprint(headers: &[(String, String)]) -> u32 {
    let mut fingerprint = 0u32;

    for (name, _) in headers {
        let name_lower = name.to_lowercase();
        if name_lower == "accept-language" {
            fingerprint |= header_flags::HAS_ACCEPT_LANGUAGE;
        } else if name_lower == "accept-encoding" {
            fingerprint |= header_flags::HAS_ACCEPT_ENCODING;
        } else if name_lower == "referer" || name_lower == "referrer" {
            fingerprint |= header_flags::HAS_REFERER;
        } else if name_lower == "cookie" {
            fingerprint |= header_flags::HAS_COOKIE;
        } else if name_lower == "dnt" {
            fingerprint |= header_flags::HAS_DNT;
        } else if name_lower.starts_with("sec-fetch") {
            fingerprint |= header_flags::HAS_SEC_FETCH;
        } else if name_lower == "origin" {
            fingerprint |= header_flags::HAS_ORIGIN;
        }
    }

    fingerprint
}

/// Extract client IP from request headers (priority chain)
///
/// Returns the real client IP, handling proxies like Cloudflare.
pub fn extract_client_ip(headers: &[(String, String)], remote_addr: &str) -> String {
    // Priority 1: CF-Connecting-IP (Cloudflare)
    for (name, value) in headers {
        if name.eq_ignore_ascii_case("cf-connecting-ip") {
            return value.trim().to_string();
        }
    }

    // Priority 2: True-Client-IP (Cloudflare Enterprise)
    for (name, value) in headers {
        if name.eq_ignore_ascii_case("true-client-ip") {
            return value.trim().to_string();
        }
    }

    // Priority 3: X-Forwarded-For (first IP)
    for (name, value) in headers {
        if name.eq_ignore_ascii_case("x-forwarded-for") {
            if let Some(first_ip) = value.split(',').next() {
                return first_ip.trim().to_string();
            }
        }
    }

    // Priority 4: X-Real-IP
    for (name, value) in headers {
        if name.eq_ignore_ascii_case("x-real-ip") {
            return value.trim().to_string();
        }
    }

    // Fallback: TCP remote address (strip port if present)
    if let Some(idx) = remote_addr.rfind(':') {
        // Check if this is IPv6 (contains multiple colons)
        if remote_addr.matches(':').count() > 1 {
            // IPv6: [::1]:8080 or ::1
            if remote_addr.starts_with('[') {
                if let Some(end) = remote_addr.find(']') {
                    return remote_addr[1..end].to_string();
                }
            }
            return remote_addr.to_string();
        }
        // IPv4: 127.0.0.1:8080
        return remote_addr[..idx].to_string();
    }
    remote_addr.to_string()
}

/// Extract query parameter names from URL path
pub fn extract_query_params(path: &str) -> Vec<&str> {
    if let Some(query_start) = path.find('?') {
        let query = &path[query_start + 1..];
        query.split('&')
            .filter_map(|pair| {
                let name = pair.split('=').next()?;
                if name.is_empty() { None } else { Some(name) }
            })
            .collect()
    } else {
        Vec::new()
    }
}

// ============================================================================
// End Connection Profile System
// ============================================================================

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

    // WAF anomaly score tracking (for distribution visualization)
    score_sum: AtomicU64,
    score_count: AtomicU64,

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
    prev_score_sum: AtomicU64,
    prev_score_count: AtomicU64,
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
            score_sum: AtomicU64::new(0),
            score_count: AtomicU64::new(0),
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
            prev_score_sum: AtomicU64::new(0),
            prev_score_count: AtomicU64::new(0),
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

    /// Record WAF anomaly score for a request (HOT PATH - ~10ns)
    ///
    /// Only call for requests that have a non-zero anomaly score.
    /// This enables score distribution tracking for threshold tuning.
    #[inline(always)]
    pub fn record_score(&self, score: i32) {
        if score > 0 {
            self.score_sum.fetch_add(score as u64, Ordering::Relaxed);
            self.score_count.fetch_add(1, Ordering::Relaxed);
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
            score_sum: self.score_sum.load(Ordering::Relaxed),
            score_count: self.score_count.load(Ordering::Relaxed),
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
            score_sum: snapshot.score_sum.saturating_sub(self.prev_score_sum.load(Ordering::Relaxed)),
            score_count: snapshot.score_count.saturating_sub(self.prev_score_count.load(Ordering::Relaxed)),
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
        self.prev_score_sum.store(snapshot.score_sum, Ordering::Relaxed);
        self.prev_score_count.store(snapshot.score_count, Ordering::Relaxed);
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
    pub score_sum: u64,
    pub score_count: u64,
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
            && self.score_sum == 0
            && self.score_count == 0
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
    pub score_sum: u64,
    pub score_count: u64,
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

    /// Connection profiles per IP (keyed by "tenant_id:ip")
    /// Max 10,000 entries with 1-hour TTL eviction
    connection_profiles: Arc<DashMap<String, Arc<ConnectionProfile>>>,

    /// Error entries channel (bounded, for recent errors list)
    error_tx: mpsc::Sender<(String, ErrorLogEntry)>,

    /// Bot block entries channel (bounded, for recent blocks list)
    bot_block_tx: mpsc::Sender<(String, BotBlockEntry)>,

    /// WAF block entries channel (bounded, for recent blocks list)
    waf_block_tx: mpsc::Sender<(String, WafBlockEntry)>,

    /// WAF warn entries channel (bounded, for warn mode tracking)
    waf_warn_tx: mpsc::Sender<(String, WafBlockEntry)>,

    /// DoS block entries channel (bounded, for recent blocks list)
    dos_block_tx: mpsc::Sender<(String, DosBlockEntry)>,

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

        // Bounded channel for bot block entries (similar limits as errors)
        let (bot_block_tx, bot_block_rx) = mpsc::channel(100);

        // Bounded channel for WAF block entries
        let (waf_block_tx, waf_block_rx) = mpsc::channel(100);

        // Bounded channel for WAF warn entries (warn mode - would-block tracking)
        let (waf_warn_tx, waf_warn_rx) = mpsc::channel(100);

        // Bounded channel for DoS block entries
        let (dos_block_tx, dos_block_rx) = mpsc::channel(100);

        let connection_profiles = Arc::new(DashMap::new());

        let accumulator = Self {
            instance_id,
            tenants: Arc::new(DashMap::new()),
            global: Arc::new(TenantMetrics::new()),
            global_gauges: Arc::new(ConnectionGauges::new()),
            tenant_gauges: Arc::new(DashMap::new()),
            connection_profiles: connection_profiles.clone(),
            error_tx,
            bot_block_tx,
            waf_block_tx,
            waf_warn_tx,
            dos_block_tx,
            client: client.clone(),
            shutdown: Arc::new(std::sync::atomic::AtomicBool::new(false)),
        };

        // Start single background flusher
        accumulator.start_flusher(error_rx, bot_block_rx, waf_block_rx, waf_warn_rx, dos_block_rx);

        // Start connection profile eviction task
        Self::start_profile_evictor(
            connection_profiles,
            accumulator.shutdown.clone(),
            accumulator.client.clone(),
        );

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

    /// Record WAF anomaly score for a request (HOT PATH - ~50ns)
    ///
    /// Call this for requests that have a non-zero anomaly score.
    /// This enables score distribution tracking for threshold tuning.
    #[inline(always)]
    pub fn record_anomaly_score(&self, tenant_id: &str, score: i32) {
        if score > 0 {
            // Record to tenant metrics
            let tenant = self
                .tenants
                .entry(tenant_id.to_string())
                .or_insert_with(|| Arc::new(TenantMetrics::new()))
                .clone();

            tenant.record_score(score);

            // Also record to global metrics
            self.global.record_score(score);
        }
    }

    /// Record a bot protection block (HOT PATH - ~50ns)
    ///
    /// Sends block entry to channel for background flushing to Redis.
    /// Non-blocking - drops entry if channel is full.
    #[inline(always)]
    pub fn record_bot_block(&self, tenant_id: &str, category: &str, client_ip: &str, path: &str) {
        let entry = BotBlockEntry {
            ts: SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_secs() as i64)
                .unwrap_or(0),
            ip: client_ip.to_string(),
            category: category.to_string(),
            path: path.to_string(),
        };
        let _ = self.bot_block_tx.try_send((tenant_id.to_string(), entry));
    }

    /// Record a WAF block (HOT PATH - ~50ns)
    ///
    /// Sends block entry to channel for background flushing to Redis.
    /// Non-blocking - drops entry if channel is full.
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
        let entry = WafBlockEntry {
            ts: SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_secs() as i64)
                .unwrap_or(0),
            ip: client_ip.to_string(),
            rule_id: rule_id.to_string(),
            category: category.to_string(),
            severity: severity.to_string(),
            message: message.to_string(),
            path: path.to_string(),
        };
        let _ = self.waf_block_tx.try_send((tenant_id.to_string(), entry));
    }

    /// Record a WAF warn (warn mode would-block) (HOT PATH - ~50ns)
    ///
    /// Sends warn entry to channel for background flushing to Redis.
    /// Non-blocking - drops entry if channel is full.
    /// Used when WAF is in warn mode to track what would have been blocked.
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
        let entry = WafBlockEntry {
            ts: SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_secs() as i64)
                .unwrap_or(0),
            ip: client_ip.to_string(),
            rule_id: rule_id.to_string(),
            category: category.to_string(),
            severity: severity.to_string(),
            message: message.to_string(),
            path: path.to_string(),
        };
        let _ = self.waf_warn_tx.try_send((tenant_id.to_string(), entry));
    }

    /// Record a DoS block (HOT PATH - ~50ns)
    ///
    /// Sends block entry to channel for background flushing to Redis.
    /// Non-blocking - drops entry if channel is full.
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
        let entry = DosBlockEntry {
            ts: SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|d| d.as_secs() as i64)
                .unwrap_or(0),
            ip: client_ip.to_string(),
            reason: reason.to_string(),
            block_type: block_type.to_string(),
            ttl_secs,
            path: path.to_string(),
        };
        let _ = self.dos_block_tx.try_send((tenant_id.to_string(), entry));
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

    /// Record connection profile for an IP address
    ///
    /// Creates or updates the behavioral profile for the client IP.
    /// Called after request completion with full request details.
    pub fn record_connection(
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
        let cache_key = format!("{}:{}", tenant_id, client_ip);

        // Compute header fingerprint and collect header names
        let fingerprint = compute_header_fingerprint(headers);
        let header_names: HashSet<String> = headers.iter().map(|(k, _)| k.clone()).collect();
        let query_params = extract_query_params(path);

        // Try to get existing profile
        if let Some(profile) = self.connection_profiles.get(&cache_key) {
            profile.record_request(
                status_code,
                bytes_in,
                bytes_out,
                user_agent,
                fingerprint,
                &header_names,
                route_id,
                path,
                &query_params,
            );
            return;
        }

        // Check cache size limit before inserting
        if self.connection_profiles.len() >= MAX_PROFILE_CACHE_SIZE {
            // Find and remove the oldest entry (highest idle time = longest since last activity)
            let mut oldest_key = None;
            let mut oldest_idle = 0u64;  // Start at 0, find the highest idle time

            for entry in self.connection_profiles.iter() {
                let idle = entry.value().idle_secs();
                if idle > oldest_idle {
                    oldest_idle = idle;
                    oldest_key = Some(entry.key().clone());
                }
            }

            if let Some(key) = oldest_key {
                self.connection_profiles.remove(&key);
            }
        }

        // Create new profile (starts with requests=0, we'll increment via record_first_request)
        let profile = Arc::new(ConnectionProfile::new(
            tenant_id.to_string(),
            user_agent,
            fingerprint,
            header_names.clone(),
        ));

        // Record the first request's full data (status, bytes, route, params)
        profile.record_first_request(
            status_code,
            bytes_in,
            bytes_out,
            route_id,
            path,
            &query_params,
        );

        self.connection_profiles.insert(cache_key, profile);
    }

    /// Get connection profiles reference (for flush)
    pub fn connection_profiles(&self) -> &Arc<DashMap<String, Arc<ConnectionProfile>>> {
        &self.connection_profiles
    }

    /// Start background profile eviction task (60s interval)
    fn start_profile_evictor(
        profiles: Arc<DashMap<String, Arc<ConnectionProfile>>>,
        shutdown: Arc<std::sync::atomic::AtomicBool>,
        client: RedisClient,
    ) {
        tokio::spawn(async move {
            let mut interval = tokio::time::interval(Duration::from_secs(60));

            loop {
                interval.tick().await;

                if shutdown.load(Ordering::Relaxed) {
                    debug!("Profile evictor shutting down");
                    break;
                }

                // Count profiles before eviction
                let before_count = profiles.len();

                // Phase 1: Collect stale entries (idle > 1 hour)
                let stale_keys: Vec<String> = profiles
                    .iter()
                    .filter(|e| e.value().is_stale())
                    .map(|e| e.key().clone())
                    .collect();

                // Remove stale entries and clean up auto-expire blocks
                for key in &stale_keys {
                    // Key format is "tenant_id:ip"
                    if let Some((tenant_id, ip)) = key.split_once(':') {
                        // Check if this IP has an auto-expire block and clean it up
                        Self::cleanup_auto_expire_block(&client, tenant_id, ip).await;
                    }
                    profiles.remove(key);
                }

                // Phase 2: If still over limit, remove oldest
                if profiles.len() > MAX_PROFILE_CACHE_SIZE {
                    // Collect keys with idle times
                    let mut entries: Vec<(String, u64)> = profiles
                        .iter()
                        .map(|e| (e.key().clone(), e.value().idle_secs()))
                        .collect();

                    // Sort by idle time descending (oldest first)
                    entries.sort_by(|a, b| b.1.cmp(&a.1));

                    // Remove oldest until at limit
                    let to_remove = profiles.len() - MAX_PROFILE_CACHE_SIZE;
                    for (key, _) in entries.into_iter().take(to_remove) {
                        // Key format is "tenant_id:ip"
                        if let Some((tenant_id, ip)) = key.split_once(':') {
                            Self::cleanup_auto_expire_block(&client, tenant_id, ip).await;
                        }
                        profiles.remove(&key);
                    }
                }

                let evicted = before_count.saturating_sub(profiles.len());
                if evicted > 0 {
                    debug!("Evicted {} stale connection profiles, {} remaining", evicted, profiles.len());
                }
            }
        });
    }

    /// Clean up auto-expire block when a profile is evicted
    async fn cleanup_auto_expire_block(client: &RedisClient, tenant_id: &str, ip: &str) {
        // Check if this IP has an auto-expire block
        let meta_key = format!("fh:tenant:{}:blocklist:meta:{}", tenant_id, ip);
        let auto_expire: Option<String> = match client.hget(&meta_key, "auto_expire").await {
            Ok(v) => v,
            Err(_) => return,  // Silent fail - not critical
        };

        if auto_expire.as_deref() == Some("true") || auto_expire.as_deref() == Some("1") {
            // Remove the block
            let blocklist_key = format!("fh:tenant:{}:blocklist", tenant_id);
            let _: Result<i64, _> = client.srem(&blocklist_key, ip).await;

            // Remove metadata
            let _: Result<i64, _> = client.del(&meta_key).await;

            // Publish notification
            let msg = serde_json::json!({
                "action": "ip_unblocked",
                "tenant_id": tenant_id,
                "ip": ip
            });
            let _: Result<i64, _> = client.publish("fh:routes:updates", msg.to_string()).await;

            info!("Auto-removed block for {} (profile expired)", ip);
        }
    }

    /// Start single background flusher (100ms interval)
    fn start_flusher(
        &self,
        mut error_rx: mpsc::Receiver<(String, ErrorLogEntry)>,
        mut bot_block_rx: mpsc::Receiver<(String, BotBlockEntry)>,
        mut waf_block_rx: mpsc::Receiver<(String, WafBlockEntry)>,
        mut waf_warn_rx: mpsc::Receiver<(String, WafBlockEntry)>,
        mut dos_block_rx: mpsc::Receiver<(String, DosBlockEntry)>,
    ) {
        let instance_id = self.instance_id.clone();
        let tenants = self.tenants.clone();
        let global = self.global.clone();
        let global_gauges = self.global_gauges.clone();
        let tenant_gauges = self.tenant_gauges.clone();
        let connection_profiles = self.connection_profiles.clone();
        let client = self.client.clone();
        let shutdown = self.shutdown.clone();

        tokio::spawn(async move {
            let mut interval = tokio::time::interval(Duration::from_millis(100));
            let mut errors_buffer: Vec<(String, ErrorLogEntry)> = Vec::with_capacity(100);
            let mut bot_blocks_buffer: Vec<(String, BotBlockEntry)> = Vec::with_capacity(100);
            let mut waf_blocks_buffer: Vec<(String, WafBlockEntry)> = Vec::with_capacity(100);
            let mut waf_warns_buffer: Vec<(String, WafBlockEntry)> = Vec::with_capacity(100);
            let mut dos_blocks_buffer: Vec<(String, DosBlockEntry)> = Vec::with_capacity(100);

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
                        &connection_profiles,
                        &mut errors_buffer,
                        &mut bot_blocks_buffer,
                        &mut waf_blocks_buffer,
                        &mut waf_warns_buffer,
                        &mut dos_blocks_buffer,
                    )
                    .await;
                    break;
                }

                // Drain error channel into buffer
                while let Ok(entry) = error_rx.try_recv() {
                    errors_buffer.push(entry);
                }

                // Drain bot block channel into buffer
                while let Ok(entry) = bot_block_rx.try_recv() {
                    bot_blocks_buffer.push(entry);
                }

                // Drain WAF block channel into buffer
                while let Ok(entry) = waf_block_rx.try_recv() {
                    waf_blocks_buffer.push(entry);
                }

                // Drain WAF warn channel into buffer
                while let Ok(entry) = waf_warn_rx.try_recv() {
                    waf_warns_buffer.push(entry);
                }

                // Drain DoS block channel into buffer
                while let Ok(entry) = dos_block_rx.try_recv() {
                    dos_blocks_buffer.push(entry);
                }

                // Single flush (INCRBY + SET pattern)
                let result = Self::flush(
                    &client,
                    &instance_id,
                    &tenants,
                    &global,
                    &global_gauges,
                    &tenant_gauges,
                    &connection_profiles,
                    &mut errors_buffer,
                    &mut bot_blocks_buffer,
                    &mut waf_blocks_buffer,
                    &mut waf_warns_buffer,
                    &mut dos_blocks_buffer,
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
    /// - ZINCRBY for connection profile rankings
    /// - SET for connection profile JSON data
    async fn flush(
        client: &RedisClient,
        instance_id: &str,
        tenants: &DashMap<String, Arc<TenantMetrics>>,
        global: &TenantMetrics,
        global_gauges: &ConnectionGauges,
        tenant_gauges: &DashMap<String, Arc<ConnectionGauges>>,
        connection_profiles: &DashMap<String, Arc<ConnectionProfile>>,
        errors_buffer: &mut Vec<(String, ErrorLogEntry)>,
        bot_blocks_buffer: &mut Vec<(String, BotBlockEntry)>,
        waf_blocks_buffer: &mut Vec<(String, WafBlockEntry)>,
        waf_warns_buffer: &mut Vec<(String, WafBlockEntry)>,
        dos_blocks_buffer: &mut Vec<(String, DosBlockEntry)>,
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

        // Drain bot blocks
        let bot_blocks_to_flush: Vec<_> = bot_blocks_buffer.drain(..).collect();

        // Drain WAF blocks
        let waf_blocks_to_flush: Vec<_> = waf_blocks_buffer.drain(..).collect();

        // Drain WAF warns (warn mode would-block entries)
        let waf_warns_to_flush: Vec<_> = waf_warns_buffer.drain(..).collect();

        // Drain DoS blocks
        let dos_blocks_to_flush: Vec<_> = dos_blocks_buffer.drain(..).collect();

        // Collect connection profiles that need flushing (limit to 1000 per cycle)
        // Store (tenant_id, ip, profile, deltas, snapshot) for proper commit pattern
        let profiles_to_flush: Vec<(String, String, Arc<ConnectionProfile>, ProfileDeltas, ProfileSnapshot)> = connection_profiles
            .iter()
            .filter(|e| e.value().needs_flush.load(Ordering::Relaxed))
            .take(1000)
            .map(|e| {
                // key format: "tenant_id:ip"
                let key = e.key().clone();
                let parts: Vec<&str> = key.splitn(2, ':').collect();
                let tenant_id = parts.first().unwrap_or(&"").to_string();
                let ip = parts.get(1).unwrap_or(&"").to_string();
                let (deltas, snapshot) = e.value().peek_deltas();
                (tenant_id, ip, e.value().clone(), deltas, snapshot)
            })
            .collect();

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
            // WAF anomaly score tracking (for distribution analysis)
            if global_delta.score_sum > 0 {
                pipeline.incr_by::<(), _>("fh:metrics:total:crs:score:sum", global_delta.score_sum as i64).await?;
            }
            if global_delta.score_count > 0 {
                pipeline.incr_by::<(), _>("fh:metrics:total:crs:score:count", global_delta.score_count as i64).await?;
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
            // WAF anomaly score tracking (for distribution analysis)
            if delta.score_sum > 0 {
                pipeline.incr_by::<(), _>(format!("{}:crs:score:sum", prefix), delta.score_sum as i64).await?;
            }
            if delta.score_count > 0 {
                pipeline.incr_by::<(), _>(format!("{}:crs:score:count", prefix), delta.score_count as i64).await?;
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

        // --- Bot block entries (INCRBY for counters, ZINCRBY for rankings, LPUSH for recent) ---
        // Group blocks by tenant to batch per-category increments
        use std::collections::HashMap as StdHashMap;
        let mut bot_blocks_by_tenant: StdHashMap<String, Vec<&BotBlockEntry>> = StdHashMap::new();
        for (tenant_id, entry) in &bot_blocks_to_flush {
            bot_blocks_by_tenant
                .entry(tenant_id.clone())
                .or_default()
                .push(entry);
        }

        for (tenant_id, entries) in &bot_blocks_by_tenant {
            // Count blocks per category
            let mut category_counts: StdHashMap<&str, i64> = StdHashMap::new();
            for entry in entries {
                *category_counts.entry(&entry.category).or_default() += 1;
            }

            // Increment total bot blocks
            let total_blocks = entries.len() as i64;
            pipeline.incr_by::<(), _>(
                format!("fh:tenant:{}:metrics:bot:total_blocked", tenant_id),
                total_blocks,
            ).await?;

            // Increment per-category counters
            for (category, count) in &category_counts {
                pipeline.incr_by::<(), _>(
                    format!("fh:tenant:{}:metrics:bot:category:{}", tenant_id, category),
                    *count,
                ).await?;
            }

            // Update top IPs and paths ZSETs
            for entry in entries {
                pipeline.zincrby::<(), _, _>(
                    format!("fh:tenant:{}:metrics:bot:top_ips", tenant_id),
                    1.0,
                    &entry.ip,
                ).await?;
                pipeline.zincrby::<(), _, _>(
                    format!("fh:tenant:{}:metrics:bot:top_paths", tenant_id),
                    1.0,
                    &entry.path,
                ).await?;
            }

            // Add recent blocks (limit to 100)
            for entry in entries.iter().take(10) {
                if let Ok(json) = serde_json::to_string(entry) {
                    pipeline.lpush::<(), _, _>(
                        format!("fh:tenant:{}:bot_protection:recent_blocks", tenant_id),
                        &json,
                    ).await?;
                }
            }
            // Trim to 100 entries
            pipeline.ltrim::<(), _>(
                format!("fh:tenant:{}:bot_protection:recent_blocks", tenant_id),
                0,
                99,
            ).await?;
        }

        // --- WAF block entries (INCRBY for counters, ZINCRBY for rankings, LPUSH for recent) ---
        // Group WAF blocks by tenant
        let mut waf_blocks_by_tenant: StdHashMap<String, Vec<&WafBlockEntry>> = StdHashMap::new();
        for (tenant_id, entry) in &waf_blocks_to_flush {
            waf_blocks_by_tenant
                .entry(tenant_id.clone())
                .or_default()
                .push(entry);
        }

        for (tenant_id, entries) in &waf_blocks_by_tenant {
            // Count blocks per category and per rule
            let mut category_counts: StdHashMap<&str, i64> = StdHashMap::new();
            let mut rule_counts: StdHashMap<&str, i64> = StdHashMap::new();
            for entry in entries {
                *category_counts.entry(&entry.category).or_default() += 1;
                *rule_counts.entry(&entry.rule_id).or_default() += 1;
            }

            // Increment total WAF blocks
            let total_blocks = entries.len() as i64;
            pipeline.incr_by::<(), _>(
                format!("fh:tenant:{}:metrics:crs:total_blocked", tenant_id),
                total_blocks,
            ).await?;

            // Increment per-category counters
            for (category, count) in &category_counts {
                pipeline.incr_by::<(), _>(
                    format!("fh:tenant:{}:metrics:crs:category:{}", tenant_id, category),
                    *count,
                ).await?;
            }

            // Update top IPs, rules, and paths ZSETs + per-rule counters
            for entry in entries {
                pipeline.zincrby::<(), _, _>(
                    format!("fh:tenant:{}:metrics:crs:top_ips", tenant_id),
                    1.0,
                    &entry.ip,
                ).await?;
                pipeline.zincrby::<(), _, _>(
                    format!("fh:tenant:{}:metrics:crs:top_rules", tenant_id),
                    1.0,
                    &entry.rule_id,
                ).await?;
                pipeline.zincrby::<(), _, _>(
                    format!("fh:tenant:{}:metrics:crs:top_paths", tenant_id),
                    1.0,
                    &entry.path,
                ).await?;
                // Per-rule counter (exact counts for all rules, not just top)
                pipeline.incr_by::<(), _>(
                    format!("fh:tenant:{}:metrics:crs:rule:{}", tenant_id, entry.rule_id),
                    1,
                ).await?;
            }

            // Add recent WAF blocks (limit to 100)
            for entry in entries.iter().take(10) {
                if let Ok(json) = serde_json::to_string(entry) {
                    pipeline.lpush::<(), _, _>(
                        format!("fh:tenant:{}:crs:recent_blocks", tenant_id),
                        &json,
                    ).await?;
                }
            }
            // Trim to 100 entries
            pipeline.ltrim::<(), _>(
                format!("fh:tenant:{}:crs:recent_blocks", tenant_id),
                0,
                99,
            ).await?;
        }

        // --- WAF warn entries (INCRBY for total_warned counter only) ---
        // Warn mode entries are counted but not added to recent_blocks (which is for actual blocks)
        // Group WAF warns by tenant
        let mut waf_warns_by_tenant: StdHashMap<String, Vec<&WafBlockEntry>> = StdHashMap::new();
        for (tenant_id, entry) in &waf_warns_to_flush {
            waf_warns_by_tenant
                .entry(tenant_id.clone())
                .or_default()
                .push(entry);
        }

        for (tenant_id, entries) in &waf_warns_by_tenant {
            // Increment total WAF warns
            let total_warns = entries.len() as i64;
            pipeline.incr_by::<(), _>(
                format!("fh:tenant:{}:metrics:crs:total_warned", tenant_id),
                total_warns,
            ).await?;

            // Also track per-category warns for visibility
            let mut category_counts: StdHashMap<&str, i64> = StdHashMap::new();
            for entry in entries {
                *category_counts.entry(&entry.category).or_default() += 1;
            }
            for (category, count) in &category_counts {
                pipeline.incr_by::<(), _>(
                    format!("fh:tenant:{}:metrics:crs:warned:category:{}", tenant_id, category),
                    *count,
                ).await?;
            }

            // Track warned rules in a separate ZSET for analysis
            for entry in entries {
                pipeline.zincrby::<(), _, _>(
                    format!("fh:tenant:{}:metrics:crs:warned:top_rules", tenant_id),
                    1.0,
                    &entry.rule_id,
                ).await?;
            }
        }

        // --- DoS block entries (INCRBY for counters, ZINCRBY for rankings, LPUSH for recent) ---
        // Group DoS blocks by tenant
        let mut dos_blocks_by_tenant: StdHashMap<String, Vec<&DosBlockEntry>> = StdHashMap::new();
        for (tenant_id, entry) in &dos_blocks_to_flush {
            dos_blocks_by_tenant
                .entry(tenant_id.clone())
                .or_default()
                .push(entry);
        }

        for (tenant_id, entries) in &dos_blocks_by_tenant {
            // Count blocks and throttles
            let mut block_count: i64 = 0;
            let mut throttle_count: i64 = 0;
            for entry in entries {
                match entry.block_type.as_str() {
                    "block" => block_count += 1,
                    "throttle" => throttle_count += 1,
                    _ => block_count += 1,
                }
            }

            // Increment total DoS blocked
            if block_count > 0 {
                pipeline.incr_by::<(), _>(
                    format!("fh:tenant:{}:metrics:dos:blocked_count", tenant_id),
                    block_count,
                ).await?;
            }

            // Increment total DoS throttled
            if throttle_count > 0 {
                pipeline.incr_by::<(), _>(
                    format!("fh:tenant:{}:metrics:dos:throttled_count", tenant_id),
                    throttle_count,
                ).await?;
            }

            // Update top offenders ZSET
            for entry in entries {
                pipeline.zincrby::<(), _, _>(
                    format!("fh:tenant:{}:metrics:dos:top_offenders", tenant_id),
                    1.0,
                    &entry.ip,
                ).await?;
            }

            // Add recent DoS blocks (limit to 100)
            for entry in entries.iter().take(10) {
                if let Ok(json) = serde_json::to_string(entry) {
                    pipeline.lpush::<(), _, _>(
                        format!("fh:tenant:{}:dos:recent_blocks", tenant_id),
                        &json,
                    ).await?;
                }
            }
            // Trim to 100 entries
            pipeline.ltrim::<(), _>(
                format!("fh:tenant:{}:dos:recent_blocks", tenant_id),
                0,
                99,
            ).await?;
        }

        // --- Connection profiles (ZINCRBY for rankings, SET for profile data) ---
        for (tenant_id, ip, profile, deltas, _snapshot) in &profiles_to_flush {
            if tenant_id.is_empty() || ip.is_empty() {
                continue;
            }

            let req_delta = deltas.requests;
            let err_delta = deltas.errors_4xx + deltas.errors_5xx;

            // ZINCRBY for request count ranking
            if req_delta > 0 {
                pipeline.zincrby::<(), _, _>(
                    format!("fh:tenant:{}:metrics:ips:requests", tenant_id),
                    req_delta as f64,
                    ip.as_str(),
                ).await?;
            }

            // ZINCRBY for error count ranking
            if err_delta > 0 {
                pipeline.zincrby::<(), _, _>(
                    format!("fh:tenant:{}:metrics:ips:errors", tenant_id),
                    err_delta as f64,
                    ip.as_str(),
                ).await?;
            }

            // SET profile JSON (with 2-hour TTL - longer than cache TTL for persistence)
            let profile_json = profile.to_json().to_string();
            pipeline.set::<(), _, _>(
                format!("fh:tenant:{}:metrics:ips:profile:{}", tenant_id, ip),
                profile_json,
                Some(Expiration::EX(7200)), // 2 hours
                None,
                false,
            ).await?;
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
            // Commit connection profiles with their snapshots
            for (_tenant_id, _ip, profile, _deltas, snapshot) in &profiles_to_flush {
                profile.commit_flush(snapshot);
            }

            // === PHASE 5: Check auto-block thresholds for bot blocks ===
            // Collect unique IPs per tenant from bot blocks
            for (tenant_id, entries) in &bot_blocks_by_tenant {
                let ips: Vec<String> = entries.iter().map(|e| e.ip.clone()).collect::<std::collections::HashSet<_>>().into_iter().collect();
                if !ips.is_empty() {
                    if let Err(e) = Self::check_auto_block_thresholds(client, tenant_id, &ips).await {
                        warn!("Failed to check auto-block thresholds for tenant {}: {}", tenant_id, e);
                    }
                }
            }

            // === PHASE 6: Check auto-block thresholds for CRS/WAF blocks ===
            // Collect unique IPs per tenant from WAF blocks
            for (tenant_id, entries) in &waf_blocks_by_tenant {
                let ips: Vec<String> = entries.iter().map(|e| e.ip.clone()).collect::<std::collections::HashSet<_>>().into_iter().collect();
                if !ips.is_empty() {
                    if let Err(e) = Self::check_crs_auto_block_thresholds(client, tenant_id, &ips).await {
                        warn!("Failed to check CRS auto-block thresholds for tenant {}: {}", tenant_id, e);
                    }
                }
            }
        } else if let Err(ref e) = result {
            debug!("Pipeline execution failed: {}, restoring buffers", e);
            // Restore errors, bot blocks, WAF blocks, and WAF warns to buffer for retry
            // Note: Counter deltas are NOT committed, so they'll be included in next flush
            for entry in errors_to_flush {
                errors_buffer.push(entry);
            }
            for entry in bot_blocks_to_flush {
                bot_blocks_buffer.push(entry);
            }
            for entry in waf_blocks_to_flush {
                waf_blocks_buffer.push(entry);
            }
            for entry in waf_warns_to_flush {
                waf_warns_buffer.push(entry);
            }
            for entry in dos_blocks_to_flush {
                dos_blocks_buffer.push(entry);
            }
        }

        result
    }

    /// Signal graceful shutdown
    pub fn shutdown(&self) {
        debug!("Signaling metrics accumulator shutdown");
        self.shutdown.store(true, Ordering::Relaxed);
    }

    /// Check and trigger auto-blocks for IPs that exceed the bot block threshold
    ///
    /// This is called after bot blocks are flushed. It checks each IP's current
    /// score in the bot:top_ips ZSET against the tenant's threshold configuration.
    ///
    /// Modes:
    /// - "off": No tracking or blocking
    /// - "warn": Track and log what would be blocked, but don't actually block
    /// - "block": Actually block IPs that exceed threshold
    pub async fn check_auto_block_thresholds(
        client: &RedisClient,
        tenant_id: &str,
        ips: &[String],
    ) -> Result<(), RedisError> {
        if ips.is_empty() {
            return Ok(());
        }

        // Load auto-block config for this tenant
        let config_key = format!("fh:tenant:{}:bot_protection:auto_block_config", tenant_id);
        let config: std::collections::HashMap<String, String> = client.hgetall(&config_key).await.unwrap_or_default();

        // Parse mode - support both new 'mode' field and legacy 'enabled' boolean
        let mode = config.get("mode").map(|s| s.as_str()).unwrap_or_else(|| {
            // Legacy: convert enabled boolean to mode
            if config.get("enabled").map(|v| v == "true").unwrap_or(false) {
                "block"
            } else {
                "off"
            }
        });

        // Check if mode is active (warn or block)
        if mode == "off" {
            return Ok(());
        }

        let is_warn_mode = mode == "warn";

        let threshold: u64 = config.get("threshold")
            .and_then(|v| v.parse().ok())
            .unwrap_or(25);

        let duration_hours: u64 = config.get("duration_hours")
            .and_then(|v| v.parse().ok())
            .unwrap_or(24);

        if threshold == 0 {
            return Ok(());  // Disabled via threshold=0
        }

        // Load whitelist to skip whitelisted IPs
        let whitelist_key = format!("fh:tenant:{}:bot_protection:whitelist", tenant_id);
        let whitelist: Vec<String> = client.smembers(&whitelist_key).await.unwrap_or_default();
        let whitelisted_ips: std::collections::HashSet<String> = whitelist.iter()
            .filter_map(|entry| {
                if entry.starts_with("ip:") {
                    Some(entry[3..].to_string())
                } else {
                    None
                }
            })
            .collect();

        let top_ips_key = format!("fh:tenant:{}:metrics:bot:top_ips", tenant_id);

        // Check each IP's current score
        for ip in ips {
            // Skip if whitelisted
            if whitelisted_ips.contains(ip) {
                continue;
            }

            // Get current score
            let score: Option<f64> = client.zscore(&top_ips_key, ip).await.ok().flatten();
            let current_count = score.map(|s| s as u64).unwrap_or(0);

            if current_count >= threshold {
                // Check if already blocked
                let blocklist_key = format!("fh:tenant:{}:blocklist", tenant_id);
                let is_blocked: bool = client.sismember(&blocklist_key, ip).await.unwrap_or(false);

                if !is_blocked {
                    if is_warn_mode {
                        // Warn mode: log but don't actually block
                        info!(
                            "WARN MODE: IP {} would be auto-blocked for tenant {} (bot blocks: {} >= threshold: {})",
                            ip, tenant_id, current_count, threshold
                        );

                        // Publish warning notification (for UI to show "would be blocked")
                        let msg = serde_json::json!({
                            "action": "ip_would_be_blocked",
                            "tenant_id": tenant_id,
                            "ip": ip,
                            "bot_blocks": current_count,
                            "threshold": threshold,
                            "mode": "warn",
                        });
                        let _: Result<i64, _> = client.publish("fh:routes:updates", msg.to_string()).await;
                    } else {
                        // Block mode: actually block the IP
                        let now = SystemTime::now()
                            .duration_since(UNIX_EPOCH)
                            .unwrap_or_default()
                            .as_secs();

                        let expires_at = now + (duration_hours * 3600);

                        // Add to blocklist
                        let _: Result<i64, _> = client.sadd(&blocklist_key, ip).await;

                        // Add metadata
                        let meta_key = format!("fh:tenant:{}:blocklist:meta:{}", tenant_id, ip);
                        let reason = format!("Auto-blocked: exceeded {} bot blocks", threshold);

                        // Build metadata as a vector of (field, value) tuples
                        let meta_values: Vec<(&str, String)> = vec![
                            ("reason", reason.clone()),
                            ("blocked_at", now.to_string()),
                            ("blocked_by", "auto-block".to_string()),
                            ("auto_blocked", "true".to_string()),
                            ("trigger_threshold", threshold.to_string()),
                            ("block_count", current_count.to_string()),
                            ("expires_at", expires_at.to_string()),
                        ];

                        let _: Result<i64, _> = client.hset(&meta_key, meta_values).await;
                        // Set TTL on metadata to match expiry
                        let _: Result<bool, _> = client.expire(&meta_key, (duration_hours * 3600) as i64).await;

                        // Publish notification
                        let msg = serde_json::json!({
                            "action": "ip_blocked",
                            "tenant_id": tenant_id,
                            "ip": ip,
                            "reason": reason,
                            "auto_blocked": true,
                            "expires_at": expires_at,
                        });
                        let _: Result<i64, _> = client.publish("fh:routes:updates", msg.to_string()).await;

                        info!(
                            "Auto-blocked IP {} for tenant {} (bot blocks: {} >= threshold: {})",
                            ip, tenant_id, current_count, threshold
                        );
                    }
                }
            }
        }

        Ok(())
    }

    /// Check and trigger auto-blocks for IPs that exceed the CRS/WAF block threshold
    ///
    /// This is called after WAF blocks are flushed. It checks each IP's current
    /// score in the crs:top_ips ZSET against the tenant's CRS auto-block configuration.
    ///
    /// Modes:
    /// - "off": No tracking or blocking
    /// - "warn": Track and log what would be blocked, but don't actually block
    /// - "block": Actually block IPs that exceed threshold
    pub async fn check_crs_auto_block_thresholds(
        client: &RedisClient,
        tenant_id: &str,
        ips: &[String],
    ) -> Result<(), RedisError> {
        if ips.is_empty() {
            return Ok(());
        }

        // Load CRS auto-block config for this tenant
        let config_key = format!("fh:tenant:{}:crs:auto_block_config", tenant_id);
        let config: std::collections::HashMap<String, String> = client.hgetall(&config_key).await.unwrap_or_default();

        // Parse mode (no legacy support needed - this is new)
        let mode = config.get("mode").map(|s| s.as_str()).unwrap_or("off");

        // Check if mode is active (warn or block)
        if mode == "off" {
            return Ok(());
        }

        let is_warn_mode = mode == "warn";

        // Default threshold is 5 (lower than bot protection's 25) since WAF violations are more serious
        let threshold: u64 = config.get("threshold")
            .and_then(|v| v.parse().ok())
            .unwrap_or(5);

        let duration_hours: u64 = config.get("duration_hours")
            .and_then(|v| v.parse().ok())
            .unwrap_or(24);

        if threshold == 0 {
            return Ok(());  // Disabled via threshold=0
        }

        // Load global whitelist to skip whitelisted IPs
        let whitelist_key = format!("fh:tenant:{}:whitelist", tenant_id);
        let whitelist: Vec<String> = client.smembers(&whitelist_key).await.unwrap_or_default();
        let whitelisted_ips: std::collections::HashSet<String> = whitelist.iter()
            .filter_map(|entry| {
                if entry.starts_with("ip:") {
                    Some(entry[3..].to_string())
                } else {
                    None
                }
            })
            .collect();

        let top_ips_key = format!("fh:tenant:{}:metrics:crs:top_ips", tenant_id);

        // Check each IP's current score
        for ip in ips {
            // Skip if whitelisted
            if whitelisted_ips.contains(ip) {
                continue;
            }

            // Get current score
            let score: Option<f64> = client.zscore(&top_ips_key, ip).await.ok().flatten();
            let current_count = score.map(|s| s as u64).unwrap_or(0);

            if current_count >= threshold {
                // Check if already blocked
                let blocklist_key = format!("fh:tenant:{}:blocklist", tenant_id);
                let is_blocked: bool = client.sismember(&blocklist_key, ip).await.unwrap_or(false);

                if !is_blocked {
                    if is_warn_mode {
                        // Warn mode: log but don't actually block
                        info!(
                            "WARN MODE: IP {} would be auto-blocked for tenant {} (WAF violations: {} >= threshold: {})",
                            ip, tenant_id, current_count, threshold
                        );

                        // Publish warning notification (for UI to show "would be blocked")
                        let msg = serde_json::json!({
                            "action": "ip_would_be_blocked",
                            "tenant_id": tenant_id,
                            "ip": ip,
                            "crs_blocks": current_count,
                            "threshold": threshold,
                            "mode": "warn",
                            "trigger_source": "crs",
                        });
                        let _: Result<i64, _> = client.publish("fh:routes:updates", msg.to_string()).await;
                    } else {
                        // Block mode: actually block the IP
                        let now = SystemTime::now()
                            .duration_since(UNIX_EPOCH)
                            .unwrap_or_default()
                            .as_secs();

                        let expires_at = now + (duration_hours * 3600);

                        // Add to blocklist
                        let _: Result<i64, _> = client.sadd(&blocklist_key, ip).await;

                        // Add metadata
                        let meta_key = format!("fh:tenant:{}:blocklist:meta:{}", tenant_id, ip);
                        let reason = format!("Auto-blocked: exceeded {} WAF violations", threshold);

                        // Build metadata as a vector of (field, value) tuples
                        let meta_values: Vec<(&str, String)> = vec![
                            ("reason", reason.clone()),
                            ("blocked_at", now.to_string()),
                            ("blocked_by", "crs-auto-block".to_string()),
                            ("auto_blocked", "true".to_string()),
                            ("trigger_source", "crs".to_string()),
                            ("trigger_threshold", threshold.to_string()),
                            ("block_count", current_count.to_string()),
                            ("expires_at", expires_at.to_string()),
                        ];

                        let _: Result<i64, _> = client.hset(&meta_key, meta_values).await;
                        // Set TTL on metadata to match expiry
                        let _: Result<bool, _> = client.expire(&meta_key, (duration_hours * 3600) as i64).await;

                        // Publish notification
                        let msg = serde_json::json!({
                            "action": "ip_blocked",
                            "tenant_id": tenant_id,
                            "ip": ip,
                            "reason": reason,
                            "auto_blocked": true,
                            "trigger_source": "crs",
                            "expires_at": expires_at,
                        });
                        let _: Result<i64, _> = client.publish("fh:routes:updates", msg.to_string()).await;

                        info!(
                            "Auto-blocked IP {} for tenant {} (WAF violations: {} >= threshold: {})",
                            ip, tenant_id, current_count, threshold
                        );
                    }
                }
            }
        }

        Ok(())
    }
}
