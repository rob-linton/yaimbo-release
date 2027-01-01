//! DoS (Denial of Service) Protection Module
//!
//! Provides high-performance rate limiting and attack detection using:
//! - Sliding window rate counters (per-IP and per-tenant)
//! - Progressive penalties (throttle → challenge → block)
//! - Adaptive thresholds that learn normal traffic patterns
//! - Request fingerprinting for distributed attack detection
//! - Slowloris attack detection
//!
//! Designed for minimal latency impact (<500ns) at high RPS (40K+).

// Many methods are part of the public API for future dashboard integration
#![allow(dead_code)]

use arc_swap::ArcSwap;
use dashmap::DashMap;
use serde::{Deserialize, Serialize};
use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{SystemTime, UNIX_EPOCH};
use tracing::{debug, info};

/// DoS protection decision result
#[derive(Debug, Clone)]
pub enum DosDecision {
    /// Allow request to proceed
    Allow,
    /// Throttle: add delay before processing (soft limit)
    Throttle { delay_ms: u64, reason: String },
    /// Block: reject request immediately
    Block { reason: String, ttl_secs: u64 },
    /// Challenge: require proof-of-work or backoff
    Challenge {
        challenge_type: ChallengeType,
        reason: String,
    },
}

/// Types of challenges that can be issued
#[derive(Debug, Clone)]
pub enum ChallengeType {
    /// Rate-limited retry with backoff hint
    Backoff { retry_after_secs: u64 },
}

/// DoS protection mode
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "lowercase")]
pub enum DosMode {
    /// Disabled - no rate limiting
    Off,
    /// Monitor only - log but don't block
    Warn,
    /// Add delays to excessive requests
    Throttle,
    /// Full protection - block excessive requests
    #[default]
    Block,
}

impl DosMode {
    /// Parse mode from string
    pub fn from_str(s: &str) -> Self {
        match s.to_lowercase().as_str() {
            "off" => DosMode::Off,
            "warn" => DosMode::Warn,
            "throttle" => DosMode::Throttle,
            "block" => DosMode::Block,
            _ => DosMode::Block,
        }
    }

    /// Convert to string
    pub fn as_str(&self) -> &'static str {
        match self {
            DosMode::Off => "off",
            DosMode::Warn => "warn",
            DosMode::Throttle => "throttle",
            DosMode::Block => "block",
        }
    }
}

/// Per-tenant DoS configuration
#[derive(Debug, Clone)]
pub struct DosConfig {
    /// Enable DoS protection
    pub enabled: bool,
    /// Protection mode
    pub mode: DosMode,
    /// Per-IP burst limit (requests per second)
    pub ip_burst_limit: u64,
    /// Per-IP sustained limit (requests per minute)
    pub ip_sustained_limit: u64,
    /// Per-tenant limit (requests per second)
    pub tenant_limit: u64,
    /// Enable adaptive thresholds (learn normal patterns)
    pub adaptive_enabled: bool,
    /// Enable slowloris detection
    pub slowloris_enabled: bool,
    /// Slowloris threshold (slow connections before block)
    pub slowloris_threshold: u64,
    /// Enable distributed attack detection
    pub ddos_detection_enabled: bool,
    /// Auto-block after N violations
    pub auto_block_threshold: u64,
    /// Auto-block duration in seconds
    pub auto_block_duration_secs: u64,
}

impl Default for DosConfig {
    fn default() -> Self {
        Self {
            enabled: false,
            mode: DosMode::Block,
            ip_burst_limit: 100,
            ip_sustained_limit: 1000,
            tenant_limit: 10000,
            adaptive_enabled: true,
            slowloris_enabled: true,
            slowloris_threshold: 5,
            ddos_detection_enabled: true,
            auto_block_threshold: 5,
            auto_block_duration_secs: 3600,
        }
    }
}

impl DosConfig {
    /// Create config from Redis hash map
    pub fn from_redis(map: &std::collections::HashMap<String, String>) -> Self {
        let mut config = Self::default();

        if let Some(v) = map.get("enabled") {
            config.enabled = v == "true";
        }
        if let Some(v) = map.get("mode") {
            config.mode = DosMode::from_str(v);
        }
        if let Some(v) = map.get("ip_burst_limit") {
            if let Ok(n) = v.parse() {
                config.ip_burst_limit = n;
            }
        }
        if let Some(v) = map.get("ip_sustained_limit") {
            if let Ok(n) = v.parse() {
                config.ip_sustained_limit = n;
            }
        }
        if let Some(v) = map.get("tenant_limit") {
            if let Ok(n) = v.parse() {
                config.tenant_limit = n;
            }
        }
        if let Some(v) = map.get("adaptive_enabled") {
            config.adaptive_enabled = v == "true";
        }
        if let Some(v) = map.get("slowloris_enabled") {
            config.slowloris_enabled = v == "true";
        }
        if let Some(v) = map.get("slowloris_threshold") {
            if let Ok(n) = v.parse() {
                config.slowloris_threshold = n;
            }
        }
        if let Some(v) = map.get("ddos_detection_enabled") {
            config.ddos_detection_enabled = v == "true";
        }
        if let Some(v) = map.get("auto_block_threshold") {
            if let Ok(n) = v.parse() {
                config.auto_block_threshold = n;
            }
        }
        if let Some(v) = map.get("auto_block_duration_secs") {
            if let Ok(n) = v.parse() {
                config.auto_block_duration_secs = n;
            }
        }

        config
    }
}

// =============================================================================
// SLIDING WINDOW COUNTER
// =============================================================================

/// Sliding window rate counter with sub-second precision.
///
/// Uses a circular buffer of 10 buckets (100ms each) for a 1-second window.
/// Operations are O(1) with atomic increments for lock-free concurrency.
pub struct SlidingWindowCounter {
    /// Buckets of 100ms each (10 buckets = 1 second window)
    buckets: [AtomicU64; 10],
    /// Last update timestamp (100ms bucket index)
    last_bucket_idx: AtomicU64,
    /// Window size multiplier (1 = 1 second, 60 = 60 seconds)
    window_multiplier: u64,
}

impl SlidingWindowCounter {
    /// Create a new sliding window counter
    ///
    /// # Arguments
    /// * `window_secs` - Window size in seconds (1 = 1 second, 60 = 1 minute)
    pub fn new(window_secs: u64) -> Self {
        Self {
            buckets: Default::default(),
            last_bucket_idx: AtomicU64::new(0),
            window_multiplier: window_secs,
        }
    }

    /// Get current timestamp in 100ms units
    #[inline(always)]
    fn current_bucket_time() -> u64 {
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_millis() as u64
            / 100
    }

    /// Increment counter and return current window total.
    ///
    /// This is the HOT PATH - optimized for ~50ns latency.
    #[inline(always)]
    pub fn increment(&self) -> u64 {
        let now = Self::current_bucket_time();
        let bucket_idx = (now % 10) as usize;

        // Get previous bucket index to detect stale buckets
        let last_idx = self.last_bucket_idx.swap(now, Ordering::Relaxed);

        // Clear stale buckets if time has advanced
        if now > last_idx {
            let buckets_elapsed = (now - last_idx).min(10) as usize;
            for i in 1..=buckets_elapsed {
                let idx = ((bucket_idx + 10 - i) % 10) as usize;
                self.buckets[idx].store(0, Ordering::Relaxed);
            }
        }

        // Increment current bucket
        self.buckets[bucket_idx].fetch_add(1, Ordering::Relaxed);

        // Sum all buckets for window total
        self.get_scaled()
    }

    /// Get current window count without incrementing
    #[inline(always)]
    pub fn get(&self) -> u64 {
        self.buckets
            .iter()
            .map(|b| b.load(Ordering::Relaxed))
            .sum()
    }

    /// Get count scaled by window multiplier
    #[inline(always)]
    fn get_scaled(&self) -> u64 {
        let base: u64 = self.buckets
            .iter()
            .map(|b| b.load(Ordering::Relaxed))
            .sum();

        // For windows > 1 second, scale appropriately
        // This is an approximation based on the last second
        if self.window_multiplier > 1 {
            base * self.window_multiplier
        } else {
            base
        }
    }

    /// Reset the counter
    pub fn reset(&self) {
        for bucket in &self.buckets {
            bucket.store(0, Ordering::Relaxed);
        }
    }
}

// =============================================================================
// ADAPTIVE THRESHOLD
// =============================================================================

/// Adaptive threshold that learns normal traffic patterns using EMA.
///
/// Uses exponential moving average to track typical traffic and adjusts
/// thresholds dynamically. Disables learning during detected attacks.
pub struct AdaptiveThreshold {
    /// Base threshold (configurable)
    base_threshold: AtomicU64,
    /// Current dynamic threshold
    current_threshold: AtomicU64,
    /// Historical average (exponential moving average * 100 for precision)
    ema_average_x100: AtomicU64,
    /// Minimum threshold (never go below)
    min_threshold: u64,
    /// Maximum threshold (never exceed)
    max_threshold: u64,
    /// Learning enabled flag
    learning_enabled: AtomicBool,
    /// Number of observations
    observation_count: AtomicU64,
}

impl AdaptiveThreshold {
    /// Create a new adaptive threshold
    ///
    /// # Arguments
    /// * `base` - Default threshold when no learning data
    /// * `min` - Minimum allowed threshold
    /// * `max` - Maximum allowed threshold
    pub fn new(base: u64, min: u64, max: u64) -> Self {
        Self {
            base_threshold: AtomicU64::new(base),
            current_threshold: AtomicU64::new(base),
            ema_average_x100: AtomicU64::new(base * 100),
            min_threshold: min,
            max_threshold: max,
            learning_enabled: AtomicBool::new(true),
            observation_count: AtomicU64::new(0),
        }
    }

    /// Update EMA with new observation
    ///
    /// Uses alpha = 0.05 for slow learning (favors stability)
    pub fn observe(&self, value: u64) {
        if !self.learning_enabled.load(Ordering::Relaxed) {
            return;
        }

        // EMA with alpha = 0.05 (5% new value, 95% old)
        // Using x100 scaling for integer precision
        let old_ema = self.ema_average_x100.load(Ordering::Relaxed);
        let new_ema = (5 * value * 100 + 95 * old_ema) / 100;
        self.ema_average_x100.store(new_ema, Ordering::Relaxed);

        // Increment observation count
        let count = self.observation_count.fetch_add(1, Ordering::Relaxed);

        // Only adjust threshold after sufficient observations (30 seconds)
        if count > 30 {
            // Set threshold to 2.5x the EMA (allows for bursts)
            let ema = new_ema / 100;
            let dynamic = ((ema as f64) * 2.5) as u64;
            let adjusted = dynamic.clamp(self.min_threshold, self.max_threshold);
            self.current_threshold.store(adjusted, Ordering::Relaxed);
        }
    }

    /// Get current threshold
    #[inline(always)]
    pub fn threshold(&self) -> u64 {
        self.current_threshold.load(Ordering::Relaxed)
    }

    /// Get base threshold
    pub fn base(&self) -> u64 {
        self.base_threshold.load(Ordering::Relaxed)
    }

    /// Disable learning (use during attacks)
    pub fn disable_learning(&self) {
        self.learning_enabled.store(false, Ordering::Relaxed);
    }

    /// Enable learning (normal operation)
    pub fn enable_learning(&self) {
        self.learning_enabled.store(true, Ordering::Relaxed);
    }

    /// Check if learning is enabled
    pub fn is_learning(&self) -> bool {
        self.learning_enabled.load(Ordering::Relaxed)
    }
}

// =============================================================================
// IP RATE LIMITER
// =============================================================================

/// Per-IP rate limiter with progressive penalties.
///
/// Tracks burst (1-second) and sustained (1-minute) request rates.
/// Applies escalating penalties for repeat offenders.
pub struct IpRateLimiter {
    /// 1-second window for burst detection
    burst_counter: SlidingWindowCounter,
    /// Sustained rate tracking (approximated from burst)
    sustained_total: AtomicU64,
    /// Current penalty level (0-4)
    penalty_level: AtomicU64,
    /// Total violations
    total_violations: AtomicU64,
    /// When penalty was last applied (unix timestamp)
    last_penalty_time: AtomicU64,
    /// Total blocked requests (for metrics)
    total_blocked: AtomicU64,
    /// Total throttled requests (for metrics)
    total_throttled: AtomicU64,
    /// First seen timestamp
    first_seen: u64,
    /// Last seen timestamp
    last_seen: AtomicU64,
    /// Peak RPS observed
    peak_rps: AtomicU64,
}

impl IpRateLimiter {
    /// Create a new IP rate limiter
    pub fn new() -> Self {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();

        Self {
            burst_counter: SlidingWindowCounter::new(1),
            sustained_total: AtomicU64::new(0),
            penalty_level: AtomicU64::new(0),
            total_violations: AtomicU64::new(0),
            last_penalty_time: AtomicU64::new(0),
            total_blocked: AtomicU64::new(0),
            total_throttled: AtomicU64::new(0),
            first_seen: now,
            last_seen: AtomicU64::new(now),
            peak_rps: AtomicU64::new(0),
        }
    }

    /// Check rate and return decision.
    ///
    /// This is the HOT PATH - optimized for ~100ns latency.
    #[inline]
    pub fn check(&self, burst_limit: u64, sustained_limit: u64) -> DosDecision {
        // Increment and get current burst count
        let burst_count = self.burst_counter.increment();

        // Update sustained total
        self.sustained_total.fetch_add(1, Ordering::Relaxed);

        // Update last seen
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();
        self.last_seen.store(now, Ordering::Relaxed);

        // Update peak RPS if needed
        let current_peak = self.peak_rps.load(Ordering::Relaxed);
        if burst_count > current_peak {
            self.peak_rps.store(burst_count, Ordering::Relaxed);
        }

        let penalty = self.penalty_level.load(Ordering::Relaxed);

        // Apply penalty multiplier to limits (stricter for repeat offenders)
        let penalty_factor = match penalty {
            0 => 1.0,
            1 => 0.75,
            2 => 0.5,
            3 => 0.25,
            _ => 0.1,
        };

        let effective_burst = ((burst_limit as f64) * penalty_factor) as u64;

        // Check burst limit (hard block at 3x)
        if burst_count > effective_burst.saturating_mul(3) {
            self.total_blocked.fetch_add(1, Ordering::Relaxed);
            self.total_violations.fetch_add(1, Ordering::Relaxed);
            self.escalate_penalty();
            return DosDecision::Block {
                reason: format!(
                    "Burst rate exceeded: {}/s (limit {})",
                    burst_count, effective_burst
                ),
                ttl_secs: 60 * (penalty + 1),
            };
        }

        // Check burst limit (throttle at 1x)
        if burst_count > effective_burst {
            self.total_throttled.fetch_add(1, Ordering::Relaxed);
            let delay = (burst_count - effective_burst) * 50; // 50ms per excess request
            return DosDecision::Throttle {
                delay_ms: delay.min(3000), // Cap at 3 seconds
                reason: format!("Burst rate throttled: {}/s", burst_count),
            };
        }

        // Check sustained limit (challenge at 1.5x)
        let sustained_count = self.sustained_total.load(Ordering::Relaxed);
        let effective_sustained = ((sustained_limit as f64) * penalty_factor) as u64;

        if sustained_count > effective_sustained.saturating_mul(3).saturating_div(2) {
            return DosDecision::Challenge {
                challenge_type: ChallengeType::Backoff { retry_after_secs: 1 },
                reason: format!("Rate limit approaching: {} total", sustained_count),
            };
        }

        DosDecision::Allow
    }

    /// Escalate penalty level
    fn escalate_penalty(&self) {
        let current = self.penalty_level.load(Ordering::Relaxed);
        if current < 4 {
            self.penalty_level.fetch_add(1, Ordering::Relaxed);
        }
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();
        self.last_penalty_time.store(now, Ordering::Relaxed);
    }

    /// Decay penalty over time (called periodically)
    pub fn decay_penalty(&self) {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();
        let last = self.last_penalty_time.load(Ordering::Relaxed);

        // Decay penalty every 5 minutes of good behavior
        if now.saturating_sub(last) > 300 {
            let current = self.penalty_level.load(Ordering::Relaxed);
            if current > 0 {
                self.penalty_level.fetch_sub(1, Ordering::Relaxed);
                self.last_penalty_time.store(now, Ordering::Relaxed);
            }
        }
    }

    /// Get penalty level
    pub fn penalty_level(&self) -> u64 {
        self.penalty_level.load(Ordering::Relaxed)
    }

    /// Get total violations
    pub fn total_violations(&self) -> u64 {
        self.total_violations.load(Ordering::Relaxed)
    }

    /// Get total blocked
    pub fn total_blocked(&self) -> u64 {
        self.total_blocked.load(Ordering::Relaxed)
    }

    /// Get total throttled
    pub fn total_throttled(&self) -> u64 {
        self.total_throttled.load(Ordering::Relaxed)
    }

    /// Get peak RPS
    pub fn peak_rps(&self) -> u64 {
        self.peak_rps.load(Ordering::Relaxed)
    }

    /// Get last seen timestamp
    pub fn last_seen(&self) -> u64 {
        self.last_seen.load(Ordering::Relaxed)
    }

    /// Get first seen timestamp
    pub fn first_seen(&self) -> u64 {
        self.first_seen
    }

    /// Reset sustained counter (called periodically)
    pub fn reset_sustained(&self) {
        self.sustained_total.store(0, Ordering::Relaxed);
    }
}

impl Default for IpRateLimiter {
    fn default() -> Self {
        Self::new()
    }
}

// =============================================================================
// REQUEST FINGERPRINT
// =============================================================================

/// Request fingerprint for distributed attack detection.
///
/// Captures behavioral characteristics that identify attack patterns
/// even when requests come from many different IPs.
#[derive(Hash, Eq, PartialEq, Clone, Debug)]
pub struct RequestFingerprint {
    /// User-Agent hash (first 8 bytes)
    pub ua_hash: u64,
    /// Accept-Language hash
    pub accept_lang_hash: u64,
    /// Header order signature (bitmap of common headers)
    pub header_signature: u32,
    /// Path pattern hash (normalized)
    pub path_pattern: u64,
}

impl RequestFingerprint {
    /// Compute fingerprint from request data.
    ///
    /// Optimized for ~200ns latency.
    pub fn compute(
        user_agent: &str,
        accept_language: Option<&str>,
        headers: &[(String, String)],
        path: &str,
    ) -> Self {
        // Hash user agent
        let mut hasher = DefaultHasher::new();
        user_agent.hash(&mut hasher);
        let ua_hash = hasher.finish();

        // Hash accept-language
        let mut hasher = DefaultHasher::new();
        accept_language.unwrap_or("").hash(&mut hasher);
        let accept_lang_hash = hasher.finish();

        // Compute header signature bitmap
        let header_signature = Self::compute_header_signature(headers);

        // Hash normalized path
        let mut hasher = DefaultHasher::new();
        Self::normalize_path(path).hash(&mut hasher);
        let path_pattern = hasher.finish();

        Self {
            ua_hash,
            accept_lang_hash,
            header_signature,
            path_pattern,
        }
    }

    /// Compute header signature as a bitmap
    fn compute_header_signature(headers: &[(String, String)]) -> u32 {
        let mut sig = 0u32;
        for (name, _) in headers {
            let name_lower = name.to_lowercase();
            sig |= match name_lower.as_str() {
                "accept" => 1 << 0,
                "accept-language" => 1 << 1,
                "accept-encoding" => 1 << 2,
                "connection" => 1 << 3,
                "host" => 1 << 4,
                "user-agent" => 1 << 5,
                "cookie" => 1 << 6,
                "referer" => 1 << 7,
                "origin" => 1 << 8,
                "cache-control" => 1 << 9,
                "pragma" => 1 << 10,
                "dnt" => 1 << 11,
                s if s.starts_with("sec-") => 1 << 12,
                s if s.starts_with("x-") => 1 << 13,
                _ => 0,
            };
        }
        sig
    }

    /// Normalize path by replacing numeric segments
    fn normalize_path(path: &str) -> String {
        // Simple normalization: replace numeric path segments
        let mut result = String::with_capacity(path.len());
        let mut last_was_slash = false;
        let mut in_numeric = false;

        for c in path.chars() {
            if c == '/' {
                if in_numeric {
                    result.push_str("{id}");
                    in_numeric = false;
                }
                result.push('/');
                last_was_slash = true;
            } else if last_was_slash && c.is_ascii_digit() {
                in_numeric = true;
                last_was_slash = false;
            } else if in_numeric && c.is_ascii_digit() {
                // Continue numeric segment
            } else {
                if in_numeric {
                    result.push_str("{id}");
                    in_numeric = false;
                }
                result.push(c);
                last_was_slash = false;
            }
        }

        if in_numeric {
            result.push_str("{id}");
        }

        result
    }

    /// Get fingerprint hash for map keys
    pub fn hash_value(&self) -> u64 {
        let mut hasher = DefaultHasher::new();
        self.hash(&mut hasher);
        hasher.finish()
    }
}

// =============================================================================
// DISTRIBUTED ATTACK DETECTOR
// =============================================================================

/// Distributed attack detector using fingerprint clustering.
///
/// Identifies attacks where many different IPs share the same
/// behavioral fingerprint, indicating coordinated bot traffic.
pub struct DistributedAttackDetector {
    /// Fingerprint -> sliding window counter (rate)
    fingerprint_rates: DashMap<u64, Arc<SlidingWindowCounter>>,
    /// Fingerprint -> set of unique IPs (count only)
    fingerprint_ip_counts: DashMap<u64, AtomicU64>,
    /// Threshold: if X unique IPs share same fingerprint, it's suspicious
    ip_threshold: u64,
    /// Threshold: if fingerprint appears Y times per second, it's suspicious
    rate_threshold: u64,
    /// Max fingerprints to track
    max_fingerprints: usize,
}

impl DistributedAttackDetector {
    /// Create a new distributed attack detector
    pub fn new(ip_threshold: u64, rate_threshold: u64) -> Self {
        Self {
            fingerprint_rates: DashMap::new(),
            fingerprint_ip_counts: DashMap::new(),
            ip_threshold,
            rate_threshold,
            max_fingerprints: 10000,
        }
    }

    /// Record a request fingerprint and check for distributed attack.
    ///
    /// Returns Some(reason) if attack detected, None if OK.
    pub fn check(&self, _client_ip: &str, fingerprint: &RequestFingerprint) -> Option<String> {
        let fp_hash = fingerprint.hash_value();

        // Track rate of this fingerprint
        let rate_counter = self
            .fingerprint_rates
            .entry(fp_hash)
            .or_insert_with(|| Arc::new(SlidingWindowCounter::new(1)));
        let rate = rate_counter.increment();

        // Track unique IPs (simplified: just increment counter)
        // In production, would use HyperLogLog for accurate cardinality
        let ip_count = self
            .fingerprint_ip_counts
            .entry(fp_hash)
            .or_insert_with(|| AtomicU64::new(0));
        let unique_ips = ip_count.fetch_add(1, Ordering::Relaxed) + 1;

        // Check for distributed attack patterns
        if unique_ips >= self.ip_threshold && rate >= self.rate_threshold {
            return Some(format!(
                "Distributed attack detected: ~{} IPs, {}/s with same fingerprint",
                unique_ips, rate
            ));
        }

        // Check for very high fingerprint volume
        if rate >= self.rate_threshold * 5 {
            return Some(format!(
                "High-volume attack pattern: {}/s with same fingerprint",
                rate
            ));
        }

        None
    }

    /// Cleanup old fingerprint data
    pub fn cleanup(&self) {
        // Remove fingerprints with zero rate
        self.fingerprint_rates.retain(|_, v| v.get() > 0);

        // Reset IP counts periodically
        self.fingerprint_ip_counts.clear();

        // Limit max fingerprints
        if self.fingerprint_rates.len() > self.max_fingerprints {
            // Remove half of them (simple eviction)
            let to_remove: Vec<u64> = self
                .fingerprint_rates
                .iter()
                .take(self.max_fingerprints / 2)
                .map(|e| *e.key())
                .collect();
            for key in to_remove {
                self.fingerprint_rates.remove(&key);
            }
        }
    }
}

// =============================================================================
// SLOWLORIS DETECTOR
// =============================================================================

/// Slowloris attack detector.
///
/// Tracks slow connections per IP and blocks IPs that maintain
/// many long-lived connections with minimal data transfer.
pub struct SlowlorisDetector {
    /// IP -> count of slow connections
    slow_connections: DashMap<String, AtomicU64>,
    /// Threshold: slow connections per IP before flagging
    threshold: u64,
    /// Connection timeout in seconds
    timeout_secs: u64,
}

impl SlowlorisDetector {
    /// Create a new slowloris detector
    pub fn new(threshold: u64, timeout_secs: u64) -> Self {
        Self {
            slow_connections: DashMap::new(),
            threshold,
            timeout_secs,
        }
    }

    /// Record that a connection ended and check for slowloris pattern.
    ///
    /// Returns true if IP is exhibiting slowloris behavior.
    pub fn connection_ended(&self, client_ip: &str, duration_ms: u64) -> bool {
        // If connection lasted longer than timeout with minimal data, flag it
        if duration_ms > (self.timeout_secs * 1000) {
            let counter = self
                .slow_connections
                .entry(client_ip.to_string())
                .or_insert_with(|| AtomicU64::new(0));
            let count = counter.fetch_add(1, Ordering::Relaxed) + 1;

            if count >= self.threshold {
                return true;
            }
        }
        false
    }

    /// Check if IP is known slowloris attacker
    pub fn is_slowloris(&self, client_ip: &str) -> bool {
        self.slow_connections
            .get(client_ip)
            .map(|c| c.load(Ordering::Relaxed) >= self.threshold)
            .unwrap_or(false)
    }

    /// Cleanup old data
    pub fn cleanup(&self) {
        // Decay counts over time
        for entry in self.slow_connections.iter() {
            let count = entry.load(Ordering::Relaxed);
            if count > 0 {
                entry.store(count.saturating_sub(1), Ordering::Relaxed);
            }
        }

        // Remove zero entries
        self.slow_connections.retain(|_, v| v.load(Ordering::Relaxed) > 0);
    }
}

// =============================================================================
// DOS PROTECTION ENGINE
// =============================================================================

/// Block entry with expiration
struct BlockEntry {
    /// Reason for block
    reason: String,
    /// Expiry timestamp (unix seconds)
    expires_at: u64,
    /// Penalty level when blocked
    penalty_level: u64,
}

/// Main DoS protection engine.
///
/// Coordinates all detection mechanisms and provides the main
/// check() function called on every request at TIER 0.5.
pub struct DosProtectionEngine {
    /// Global defaults (loaded at startup, used when tenant config not loaded)
    global_defaults: ArcSwap<DosConfig>,
    /// Per-tenant configuration
    configs: DashMap<String, Arc<DosConfig>>,
    /// Per-IP rate limiters (keyed by "tenant_id:ip")
    ip_limiters: DashMap<String, Arc<IpRateLimiter>>,
    /// Per-tenant rate limiters
    tenant_limiters: DashMap<String, Arc<SlidingWindowCounter>>,
    /// Per-tenant adaptive thresholds
    tenant_thresholds: DashMap<String, Arc<AdaptiveThreshold>>,
    /// Global rate limiter
    global_limiter: Arc<SlidingWindowCounter>,
    /// Global adaptive threshold
    global_threshold: Arc<AdaptiveThreshold>,
    /// Distributed attack detector
    ddos_detector: Arc<DistributedAttackDetector>,
    /// Slowloris detector
    slowloris_detector: Arc<SlowlorisDetector>,
    /// Blocked IPs (keyed by "tenant_id:ip")
    blocked_ips: DashMap<String, BlockEntry>,
    /// Maximum IP limiters to cache
    max_ip_cache: usize,
    /// Last maintenance timestamp
    last_maintenance: AtomicU64,
}

impl DosProtectionEngine {
    /// Create a new DoS protection engine
    pub fn new(max_ip_cache: usize) -> Self {
        Self {
            global_defaults: ArcSwap::new(Arc::new(DosConfig::default())),
            configs: DashMap::new(),
            ip_limiters: DashMap::new(),
            tenant_limiters: DashMap::new(),
            tenant_thresholds: DashMap::new(),
            global_limiter: Arc::new(SlidingWindowCounter::new(1)),
            global_threshold: Arc::new(AdaptiveThreshold::new(50000, 10000, 200000)),
            ddos_detector: Arc::new(DistributedAttackDetector::new(10, 100)),
            slowloris_detector: Arc::new(SlowlorisDetector::new(5, 30)),
            blocked_ips: DashMap::new(),
            max_ip_cache,
            last_maintenance: AtomicU64::new(0),
        }
    }

    /// Set global defaults (loaded from Redis at startup)
    pub fn set_global_defaults(&self, config: DosConfig) {
        info!(
            "DoS global defaults updated: mode={:?}, ip_burst={}, tenant_limit={}",
            config.mode, config.ip_burst_limit, config.tenant_limit
        );
        self.global_defaults.store(Arc::new(config));
    }

    /// Get global defaults
    pub fn get_global_defaults(&self) -> Arc<DosConfig> {
        self.global_defaults.load_full()
    }

    /// Clear all rate limit state (used when global defaults change)
    pub fn clear_all_rate_limits(&self) {
        self.ip_limiters.clear();
        self.blocked_ips.clear();
        self.configs.clear();
        info!("DoS: Cleared all rate limit state");
    }

    /// Main check function - called at TIER 0.5.
    ///
    /// This is the HOT PATH - target <500ns latency.
    #[inline]
    pub fn check(
        &self,
        tenant_id: &str,
        client_ip: &str,
        user_agent: &str,
        headers: &[(String, String)],
        path: &str,
    ) -> DosDecision {
        // Fast path: check if IP is in block list
        let block_key = format!("{}:{}", tenant_id, client_ip);
        if let Some(entry) = self.blocked_ips.get(&block_key) {
            let now = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap_or_default()
                .as_secs();
            if entry.expires_at > now {
                return DosDecision::Block {
                    reason: entry.reason.clone(),
                    ttl_secs: entry.expires_at - now,
                };
            }
            // Expired - will be cleaned up by maintenance
        }

        // Get tenant config (or use global defaults from Redis)
        let config = self
            .configs
            .get(tenant_id)
            .map(|c| c.clone())
            .unwrap_or_else(|| self.global_defaults.load_full());

        if !config.enabled || config.mode == DosMode::Off {
            return DosDecision::Allow;
        }

        // Check slowloris
        if config.slowloris_enabled && self.slowloris_detector.is_slowloris(client_ip) {
            match config.mode {
                DosMode::Block => {
                    return DosDecision::Block {
                        reason: "Slowloris attack pattern detected".to_string(),
                        ttl_secs: 300,
                    };
                }
                DosMode::Warn => {
                    debug!("DoS (warn): Slowloris pattern from {}", client_ip);
                }
                _ => {}
            }
        }

        // Check per-IP rate
        let ip_limiter = self
            .ip_limiters
            .entry(block_key.clone())
            .or_insert_with(|| Arc::new(IpRateLimiter::new()))
            .clone();

        let ip_decision = ip_limiter.check(config.ip_burst_limit, config.ip_sustained_limit);

        // Handle IP decision based on mode
        match (&ip_decision, &config.mode) {
            (DosDecision::Block { reason, ttl_secs: _ }, DosMode::Block) => {
                // Check if we should auto-block
                if ip_limiter.total_violations() >= config.auto_block_threshold {
                    let now = SystemTime::now()
                        .duration_since(UNIX_EPOCH)
                        .unwrap_or_default()
                        .as_secs();
                    self.blocked_ips.insert(
                        block_key.clone(),
                        BlockEntry {
                            reason: reason.clone(),
                            expires_at: now + config.auto_block_duration_secs,
                            penalty_level: ip_limiter.penalty_level(),
                        },
                    );
                }
                return ip_decision;
            }
            (DosDecision::Block { reason, .. }, DosMode::Warn) => {
                debug!("DoS (warn): {} - {}", client_ip, reason);
            }
            (DosDecision::Block { reason, .. }, DosMode::Throttle) => {
                // Convert block to throttle
                return DosDecision::Throttle {
                    delay_ms: 1000,
                    reason: reason.clone(),
                };
            }
            (DosDecision::Throttle { .. }, DosMode::Block | DosMode::Throttle) => {
                return ip_decision;
            }
            (DosDecision::Throttle { reason, .. }, DosMode::Warn) => {
                debug!("DoS (warn): {} - {}", client_ip, reason);
            }
            _ => {}
        }

        // Check distributed attack detection
        if config.ddos_detection_enabled {
            let accept_lang = headers
                .iter()
                .find(|(k, _)| k.eq_ignore_ascii_case("accept-language"))
                .map(|(_, v)| v.as_str());

            let fingerprint =
                RequestFingerprint::compute(user_agent, accept_lang, headers, path);

            if let Some(reason) = self.ddos_detector.check(client_ip, &fingerprint) {
                match config.mode {
                    DosMode::Block => {
                        return DosDecision::Block {
                            reason,
                            ttl_secs: 300,
                        };
                    }
                    DosMode::Warn => {
                        debug!("DoS (warn): DDoS pattern - {}", reason);
                    }
                    DosMode::Throttle => {
                        return DosDecision::Throttle {
                            delay_ms: 500,
                            reason,
                        };
                    }
                    DosMode::Off => {}
                }
            }
        }

        // Check per-tenant rate
        let tenant_counter = self
            .tenant_limiters
            .entry(tenant_id.to_string())
            .or_insert_with(|| Arc::new(SlidingWindowCounter::new(1)))
            .clone();

        let tenant_rate = tenant_counter.increment();

        // Get tenant threshold (use adaptive if enabled)
        let tenant_limit = if config.adaptive_enabled {
            let threshold = self
                .tenant_thresholds
                .entry(tenant_id.to_string())
                .or_insert_with(|| {
                    Arc::new(AdaptiveThreshold::new(
                        config.tenant_limit,
                        config.tenant_limit / 2,
                        config.tenant_limit * 3,
                    ))
                })
                .clone();
            threshold.observe(tenant_rate);
            threshold.threshold()
        } else {
            config.tenant_limit
        };

        if tenant_rate > tenant_limit.saturating_mul(2) {
            match config.mode {
                DosMode::Block => {
                    return DosDecision::Block {
                        reason: format!("Tenant rate limit exceeded: {}/s", tenant_rate),
                        ttl_secs: 60,
                    };
                }
                DosMode::Throttle | DosMode::Warn => {
                    return DosDecision::Throttle {
                        delay_ms: ((tenant_rate - tenant_limit) / 10).min(1000),
                        reason: format!("Tenant rate throttled: {}/s", tenant_rate),
                    };
                }
                DosMode::Off => {}
            }
        } else if tenant_rate > tenant_limit {
            return DosDecision::Throttle {
                delay_ms: ((tenant_rate - tenant_limit) * 10).min(1000),
                reason: format!("Tenant rate throttled: {}/s", tenant_rate),
            };
        }

        // Check global rate
        let global_rate = self.global_limiter.increment();
        let global_threshold = self.global_threshold.threshold();

        // Update global adaptive threshold
        if config.adaptive_enabled {
            self.global_threshold.observe(global_rate);
        }

        if global_rate > global_threshold.saturating_mul(2) {
            // Under severe attack - disable learning
            self.global_threshold.disable_learning();
            return DosDecision::Throttle {
                delay_ms: 100,
                reason: "Global rate limit - system under load".to_string(),
            };
        }

        DosDecision::Allow
    }

    /// Record slowloris behavior (called after request completes)
    pub fn record_slowloris(&self, client_ip: &str, duration_ms: u64) -> bool {
        self.slowloris_detector.connection_ended(client_ip, duration_ms)
    }

    /// Update tenant configuration
    pub fn set_config(&self, tenant_id: &str, config: DosConfig) {
        info!(
            "DoS config updated for tenant {}: mode={:?}, ip_burst={}, tenant_limit={}",
            tenant_id, config.mode, config.ip_burst_limit, config.tenant_limit
        );
        self.configs
            .insert(tenant_id.to_string(), Arc::new(config));
    }

    /// Get tenant configuration
    pub fn get_config(&self, tenant_id: &str) -> Option<Arc<DosConfig>> {
        self.configs.get(tenant_id).map(|c| c.clone())
    }

    /// Invalidate tenant configuration and clear rate limit state (reload on next request)
    pub fn invalidate_config(&self, tenant_id: &str) {
        self.configs.remove(tenant_id);

        // Clear rate limit state for this tenant
        let prefix = format!("{}:", tenant_id);
        self.ip_limiters.retain(|k, _| !k.starts_with(&prefix));
        self.blocked_ips.retain(|k, _| !k.starts_with(&prefix));
    }

    /// Reset per-IP rate counters for a tenant, keeping explicit blocks
    pub fn reset_counters(&self, tenant_id: &str) {
        let prefix = format!("{}:", tenant_id);
        self.ip_limiters.retain(|k, _| !k.starts_with(&prefix));
        self.tenant_limiters.remove(tenant_id);
    }

    /// Block an IP manually
    pub fn block_ip(&self, tenant_id: &str, ip: &str, reason: &str, duration_secs: u64) {
        let block_key = format!("{}:{}", tenant_id, ip);
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();

        self.blocked_ips.insert(
            block_key,
            BlockEntry {
                reason: reason.to_string(),
                expires_at: now + duration_secs,
                penalty_level: 0,
            },
        );
    }

    /// Unblock an IP manually
    pub fn unblock_ip(&self, tenant_id: &str, ip: &str) -> bool {
        let block_key = format!("{}:{}", tenant_id, ip);
        self.blocked_ips.remove(&block_key).is_some()
    }

    /// Check if IP is blocked
    pub fn is_blocked(&self, tenant_id: &str, ip: &str) -> bool {
        let block_key = format!("{}:{}", tenant_id, ip);
        if let Some(entry) = self.blocked_ips.get(&block_key) {
            let now = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap_or_default()
                .as_secs();
            return entry.expires_at > now;
        }
        false
    }

    /// Get IP limiter for a tenant/IP combo (for metrics)
    pub fn get_ip_limiter(&self, tenant_id: &str, ip: &str) -> Option<Arc<IpRateLimiter>> {
        let key = format!("{}:{}", tenant_id, ip);
        self.ip_limiters.get(&key).map(|l| l.clone())
    }

    /// Get global rate
    pub fn global_rate(&self) -> u64 {
        self.global_limiter.get()
    }

    /// Get global threshold
    pub fn global_threshold(&self) -> u64 {
        self.global_threshold.threshold()
    }

    /// Get tenant rate
    pub fn tenant_rate(&self, tenant_id: &str) -> u64 {
        self.tenant_limiters
            .get(tenant_id)
            .map(|c| c.get())
            .unwrap_or(0)
    }

    /// Get blocked IP count for tenant
    pub fn blocked_ip_count(&self, tenant_id: &str) -> usize {
        let prefix = format!("{}:", tenant_id);
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();

        self.blocked_ips
            .iter()
            .filter(|e| e.key().starts_with(&prefix) && e.expires_at > now)
            .count()
    }

    /// Get total blocked IP count
    pub fn total_blocked_count(&self) -> usize {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();

        self.blocked_ips
            .iter()
            .filter(|e| e.expires_at > now)
            .count()
    }

    /// Background maintenance (call every second)
    pub fn maintenance(&self) {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();

        // Only run once per second
        let last = self.last_maintenance.load(Ordering::Relaxed);
        if now <= last {
            return;
        }
        self.last_maintenance.store(now, Ordering::Relaxed);

        // Evict expired blocks
        self.blocked_ips.retain(|_, entry| entry.expires_at > now);

        // Decay penalties for well-behaved IPs
        for entry in self.ip_limiters.iter() {
            entry.value().decay_penalty();
            entry.value().reset_sustained();
        }

        // Cleanup DDoS detector
        self.ddos_detector.cleanup();

        // Cleanup slowloris detector
        self.slowloris_detector.cleanup();

        // Re-enable learning if global rate is normal
        let global_rate = self.global_limiter.get();
        let base_threshold = self.global_threshold.base();
        if global_rate < base_threshold && !self.global_threshold.is_learning() {
            info!("DoS: Global rate normal, re-enabling adaptive learning");
            self.global_threshold.enable_learning();
        }

        // LRU eviction of IP limiters if over capacity
        if self.ip_limiters.len() > self.max_ip_cache {
            // Find oldest entries
            let mut entries: Vec<(String, u64)> = self
                .ip_limiters
                .iter()
                .map(|e| (e.key().clone(), e.value().last_seen()))
                .collect();
            entries.sort_by_key(|(_, last_seen)| *last_seen);

            let to_remove = self.ip_limiters.len() - self.max_ip_cache;
            for (key, _) in entries.into_iter().take(to_remove) {
                self.ip_limiters.remove(&key);
            }
        }
    }

    /// Get metrics for monitoring
    pub fn get_metrics(&self) -> DosMetrics {
        let now = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();

        DosMetrics {
            global_rps: self.global_limiter.get(),
            global_threshold: self.global_threshold.threshold(),
            active_ip_limiters: self.ip_limiters.len() as u64,
            blocked_ips: self
                .blocked_ips
                .iter()
                .filter(|e| e.expires_at > now)
                .count() as u64,
            adaptive_learning: self.global_threshold.is_learning(),
        }
    }
}

/// Metrics for monitoring the DoS protection system
#[derive(Debug, Clone)]
pub struct DosMetrics {
    pub global_rps: u64,
    pub global_threshold: u64,
    pub active_ip_limiters: u64,
    pub blocked_ips: u64,
    pub adaptive_learning: bool,
}

/// Start DoS protection maintenance background task
///
/// Runs every second to:
/// - Evict expired IP blocks
/// - Decay penalties for well-behaved IPs
/// - Clean up DDoS/slowloris detectors
/// - LRU evict IP limiters when over capacity
pub fn start_maintenance_task(engine: Arc<DosProtectionEngine>) {
    use tokio::time::{interval, MissedTickBehavior};

    info!("Starting DoS protection maintenance task (runs every 1s)");

    let mut tick_interval = interval(std::time::Duration::from_secs(1));
    tick_interval.set_missed_tick_behavior(MissedTickBehavior::Skip);

    tokio::spawn(async move {
        // Skip first immediate tick
        tick_interval.tick().await;

        loop {
            tick_interval.tick().await;
            engine.maintenance();
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_sliding_window_counter() {
        let counter = SlidingWindowCounter::new(1);

        // Increment several times
        for _ in 0..10 {
            counter.increment();
        }

        assert!(counter.get() >= 10);
    }

    #[test]
    fn test_dos_mode_parsing() {
        assert_eq!(DosMode::from_str("off"), DosMode::Off);
        assert_eq!(DosMode::from_str("warn"), DosMode::Warn);
        assert_eq!(DosMode::from_str("throttle"), DosMode::Throttle);
        assert_eq!(DosMode::from_str("block"), DosMode::Block);
        assert_eq!(DosMode::from_str("invalid"), DosMode::Block);
    }

    #[test]
    fn test_request_fingerprint() {
        let headers = vec![
            ("Accept".to_string(), "text/html".to_string()),
            ("Accept-Language".to_string(), "en-US".to_string()),
        ];

        let fp1 = RequestFingerprint::compute(
            "Mozilla/5.0",
            Some("en-US"),
            &headers,
            "/api/users/123",
        );

        let fp2 = RequestFingerprint::compute(
            "Mozilla/5.0",
            Some("en-US"),
            &headers,
            "/api/users/456",
        );

        // Same fingerprint despite different IDs in path
        assert_eq!(fp1.path_pattern, fp2.path_pattern);
    }

    #[test]
    fn test_path_normalization() {
        assert_eq!(
            RequestFingerprint::normalize_path("/api/users/123"),
            "/api/users/{id}"
        );
        assert_eq!(
            RequestFingerprint::normalize_path("/api/123/posts/456"),
            "/api/{id}/posts/{id}"
        );
        assert_eq!(
            RequestFingerprint::normalize_path("/static/file.js"),
            "/static/file.js"
        );
    }

    #[test]
    fn test_ip_rate_limiter_allow() {
        let limiter = IpRateLimiter::new();

        // Should allow under limit
        let decision = limiter.check(100, 1000);
        assert!(matches!(decision, DosDecision::Allow));
    }

    #[test]
    fn test_dos_engine_basic() {
        let engine = DosProtectionEngine::new(1000);

        // Set config
        engine.set_config("test", DosConfig::default());

        // First request should be allowed
        let decision = engine.check(
            "test",
            "192.168.1.1",
            "Mozilla/5.0",
            &[],
            "/api/test",
        );

        assert!(matches!(decision, DosDecision::Allow));
    }

    #[test]
    fn test_block_unblock() {
        let engine = DosProtectionEngine::new(1000);

        engine.block_ip("test", "192.168.1.1", "Test block", 3600);
        assert!(engine.is_blocked("test", "192.168.1.1"));

        engine.unblock_ip("test", "192.168.1.1");
        assert!(!engine.is_blocked("test", "192.168.1.1"));
    }
}
