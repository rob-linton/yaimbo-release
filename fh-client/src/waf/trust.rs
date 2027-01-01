//! WAF Trust System
//!
//! Implements trust-tiered threshold adaptation to prevent false positive death spirals.
//!
//! ## Key Innovation
//!
//! Instead of modifying which rules run (which causes death spirals), this system
//! adjusts the **anomaly threshold** based on connection trust level. All rules
//! always run, but the threshold to block varies by trust level.
//!
//! The critical insight is separating **warnings** from **blocks**:
//! - Warnings (score > 0 but < threshold): Logged but DON'T decrease trust
//! - Blocks (score >= threshold): Decrease trust level
//!
//! This prevents legitimate users who occasionally trigger false positives from
//! spiraling into permanent blocks.
//!
//! ## Trust Levels
//!
//! - Level 0 (Unknown): New IP, normal threshold until it earns more
//! - Level 1 (Establishing): Building trust, normal threshold
//! - Level 2 (Trusted): Proven clean history, relaxed threshold (+5)
//! - Level 3 (Suspect): Recent violations, strict threshold (-2)
//! - Level 4 (Malicious): Confirmed attacker, instant block
//!
//! ## Behavioral Integration
//!
//! The system also integrates behavioral signals from ConnectionProfile to
//! further adjust thresholds based on:
//! - User-Agent consistency
//! - Header fingerprint consistency
//! - Burst detection
//! - Error rates
//! - Bot detection

use dashmap::DashMap;
use fred::prelude::*;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
// Hash and Hasher not needed - using custom hash algorithm for cross-language compatibility
use std::net::IpAddr;
use std::sync::atomic::{AtomicBool, AtomicI32, AtomicU64, AtomicU8, Ordering};
use std::sync::Arc;
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tracing::{debug, error, warn};

/// Helper to get current Unix timestamp in seconds
fn now_secs() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}

/// Hash an IP address for Redis key generation
/// Hash an IP address for Redis key storage
///
/// Uses a deterministic hash algorithm that matches the Dart implementation
/// in fh-admin/server/handlers/trust_handlers.dart so that both services
/// generate the same Redis keys.
///
/// Algorithm: hash = ((hash << 5) - hash) + char for each character
pub fn hash_ip(ip: &IpAddr) -> u64 {
    let ip_str = ip.to_string();
    let mut hash: i64 = 0;
    for c in ip_str.chars() {
        hash = ((hash << 5).wrapping_sub(hash)).wrapping_add(c as i64);
        hash &= 0xFFFFFFFFFFFFFFFF_u64 as i64; // 64-bit mask
    }
    hash.unsigned_abs()
}

// =============================================================================
// TRUST LEVELS
// =============================================================================

/// Trust level for an IP address
///
/// Higher levels indicate more trusted connections that receive relaxed thresholds.
/// Lower levels indicate new or suspicious connections that receive stricter thresholds.
#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TrustLevel {
    /// New IP with no history - normal threshold
    Unknown = 0,
    /// Building trust, fewer than 100 clean requests
    Establishing = 1,
    /// Established clean history - relaxed threshold
    Trusted = 2,
    /// Recent violations, in recovery period
    Suspect = 3,
    /// Confirmed attacker - instant block
    Malicious = 4,
}

impl Default for TrustLevel {
    fn default() -> Self {
        TrustLevel::Unknown
    }
}

impl From<u8> for TrustLevel {
    fn from(value: u8) -> Self {
        match value {
            0 => TrustLevel::Unknown,
            1 => TrustLevel::Establishing,
            2 => TrustLevel::Trusted,
            3 => TrustLevel::Suspect,
            4 => TrustLevel::Malicious,
            _ => TrustLevel::Unknown,
        }
    }
}

impl TrustLevel {
    /// Get the threshold adjustment for this trust level
    ///
    /// Positive values make the threshold more lenient (harder to block).
    /// Negative values make the threshold stricter (easier to block).
    pub fn threshold_adjustment(&self) -> i32 {
        match self {
            TrustLevel::Unknown => 0,       // No allowance until it is earned
            TrustLevel::Establishing => 0,  // Normal threshold
            TrustLevel::Trusted => 5,       // Relaxed for trusted IPs
            TrustLevel::Suspect => -2,      // Strict for suspect IPs
            TrustLevel::Malicious => -100,  // Instant block
        }
    }

    /// Get a human-readable name for the trust level
    pub fn name(&self) -> &'static str {
        match self {
            TrustLevel::Unknown => "Unknown",
            TrustLevel::Establishing => "Establishing",
            TrustLevel::Trusted => "Trusted",
            TrustLevel::Suspect => "Suspect",
            TrustLevel::Malicious => "Malicious",
        }
    }
}

// =============================================================================
// BEHAVIORAL SIGNALS
// =============================================================================

/// Behavioral signals extracted from ConnectionProfile
///
/// These signals provide additional context about the connection's behavior
/// to further refine the trust threshold adjustment.
#[derive(Debug, Clone, Default)]
pub struct BehavioralSignals {
    /// Same User-Agent across all requests
    pub ua_consistent: bool,
    /// Consistent header fingerprint (same headers in same order)
    pub header_fingerprint_consistent: bool,
    /// Rapid-fire requests detected (burst behavior)
    pub burst_detected: bool,
    /// Matches known bot User-Agent signatures
    pub is_known_bot: bool,
    /// Ratio of 4xx/5xx errors to total requests
    pub error_rate: f64,
    /// Total requests observed from this IP
    pub request_count: u64,
    /// Accessed robots.txt (polite crawler behavior)
    pub robots_txt_accessed: bool,
}

impl BehavioralSignals {
    /// Calculate the behavioral trust adjustment (-10 to +10)
    ///
    /// Positive values indicate trustworthy behavior.
    /// Negative values indicate suspicious behavior.
    pub fn trust_adjustment(&self) -> i32 {
        let mut adjustment: i32 = 0;

        // Positive signals (indicate legitimate user/bot)
        if self.ua_consistent && self.request_count > 10 {
            adjustment += 2; // Consistent UA is a good sign
        }
        if self.header_fingerprint_consistent && self.request_count > 10 {
            adjustment += 2; // Consistent headers indicate real browser/client
        }
        if self.robots_txt_accessed && !self.is_known_bot {
            adjustment += 2; // Polite crawler behavior
        }
        if self.error_rate < 0.05 && self.request_count > 50 {
            adjustment += 4; // Very low error rate with substantial traffic
        }

        // Negative signals (indicate suspicious behavior)
        if self.burst_detected {
            adjustment -= 3; // Rapid-fire requests are suspicious
        }
        if self.is_known_bot {
            adjustment -= 2; // Known bots get slightly stricter treatment
        }
        if !self.ua_consistent && self.request_count > 5 {
            adjustment -= 3; // UA rotation is suspicious
        }
        if !self.header_fingerprint_consistent && self.request_count > 5 {
            adjustment -= 2; // Header inconsistency is suspicious
        }
        if self.error_rate > 0.3 {
            adjustment -= 5; // High error rate indicates probing
        }

        adjustment.clamp(-10, 10)
    }
}

// =============================================================================
// IP TRUST PROFILE
// =============================================================================

/// Trust profile for a specific IP address
///
/// Tracks the trust level and request statistics for an IP to enable
/// adaptive WAF threshold adjustment.
pub struct IpTrustProfile {
    // Core trust state
    /// Current trust level (0-4)
    pub trust_level: AtomicU8,
    /// Count of completely clean requests (score == 0)
    pub clean_requests: AtomicU64,
    /// Count of requests that triggered warnings (0 < score < threshold)
    pub warned_requests: AtomicU64,
    /// Count of requests that were blocked (score >= threshold)
    pub blocked_requests: AtomicU64,
    /// Unix timestamp of last block event
    pub last_violation: AtomicU64,
    /// Unix timestamp of last request
    pub last_request: AtomicU64,
    /// Unix timestamp when profile was created
    pub created_at: u64,

    // Behavioral integration
    /// Cached behavioral adjustment from ConnectionProfile (-10 to +10)
    behavioral_adjustment: AtomicI32,
    /// Unix timestamp of last behavioral signal update
    behavioral_updated_at: AtomicU64,

    // Persistence tracking
    /// Whether this profile needs to be synced to Redis
    pub needs_sync: AtomicBool,
    /// Unix timestamp of last Redis sync
    last_synced: AtomicU64,
}

impl IpTrustProfile {
    /// Create a new trust profile with Unknown trust level
    ///
    /// New profiles start with needs_sync=true so they sync to Redis
    /// on the next sync cycle (every 30s).
    pub fn new() -> Self {
        let now = now_secs();
        Self {
            trust_level: AtomicU8::new(TrustLevel::Unknown as u8),
            clean_requests: AtomicU64::new(0),
            warned_requests: AtomicU64::new(0),
            blocked_requests: AtomicU64::new(0),
            last_violation: AtomicU64::new(0),
            last_request: AtomicU64::new(now),
            created_at: now,
            behavioral_adjustment: AtomicI32::new(0),
            behavioral_updated_at: AtomicU64::new(0),
            needs_sync: AtomicBool::new(true), // Sync new profiles to Redis
            last_synced: AtomicU64::new(0),
        }
    }

    /// Create a trust profile from Redis hash fields
    pub fn from_redis_fields(fields: &HashMap<String, String>) -> Self {
        let now = now_secs();
        Self {
            trust_level: AtomicU8::new(
                fields
                    .get("level")
                    .and_then(|v| v.parse().ok())
                    .unwrap_or(0),
            ),
            clean_requests: AtomicU64::new(
                fields
                    .get("clean")
                    .and_then(|v| v.parse().ok())
                    .unwrap_or(0),
            ),
            warned_requests: AtomicU64::new(
                fields
                    .get("warned")
                    .and_then(|v| v.parse().ok())
                    .unwrap_or(0),
            ),
            blocked_requests: AtomicU64::new(
                fields
                    .get("blocked")
                    .and_then(|v| v.parse().ok())
                    .unwrap_or(0),
            ),
            last_violation: AtomicU64::new(
                fields
                    .get("last_violation")
                    .and_then(|v| v.parse().ok())
                    .unwrap_or(0),
            ),
            last_request: AtomicU64::new(
                fields
                    .get("last_request")
                    .and_then(|v| v.parse().ok())
                    .unwrap_or(now),
            ),
            created_at: fields
                .get("created_at")
                .and_then(|v| v.parse().ok())
                .unwrap_or(now),
            behavioral_adjustment: AtomicI32::new(
                fields
                    .get("behavioral")
                    .and_then(|v| v.parse().ok())
                    .unwrap_or(0),
            ),
            behavioral_updated_at: AtomicU64::new(0),
            needs_sync: AtomicBool::new(false),
            last_synced: AtomicU64::new(now),
        }
    }

    /// Convert profile to Redis hash fields for persistence
    pub fn to_redis_fields(&self) -> Vec<(String, String)> {
        vec![
            (
                "level".to_string(),
                self.trust_level.load(Ordering::Relaxed).to_string(),
            ),
            (
                "clean".to_string(),
                self.clean_requests.load(Ordering::Relaxed).to_string(),
            ),
            (
                "warned".to_string(),
                self.warned_requests.load(Ordering::Relaxed).to_string(),
            ),
            (
                "blocked".to_string(),
                self.blocked_requests.load(Ordering::Relaxed).to_string(),
            ),
            (
                "last_violation".to_string(),
                self.last_violation.load(Ordering::Relaxed).to_string(),
            ),
            (
                "last_request".to_string(),
                self.last_request.load(Ordering::Relaxed).to_string(),
            ),
            ("created_at".to_string(), self.created_at.to_string()),
            (
                "behavioral".to_string(),
                self.behavioral_adjustment.load(Ordering::Relaxed).to_string(),
            ),
        ]
    }

    /// Get the current trust level
    pub fn get_trust_level(&self) -> TrustLevel {
        TrustLevel::from(self.trust_level.load(Ordering::Relaxed))
    }

    /// Calculate the effective anomaly threshold for this IP
    ///
    /// Combines:
    /// 1. Base threshold (from tenant config, typically 5)
    /// 2. Trust level adjustment (from TrustConfig, or hardcoded defaults)
    /// 3. Behavioral adjustment (capped to ±3 of threshold impact)
    ///
    /// Returns the threshold to use for WAF decisions.
    ///
    /// # Arguments
    /// * `base_threshold` - Base anomaly threshold from tenant WAF config
    /// * `trust_config` - Optional TrustConfig with configurable level adjustments
    pub fn effective_threshold(&self, base_threshold: i32, trust_config: Option<&TrustConfig>) -> i32 {
        let trust_level = self.get_trust_level();

        // Get level adjustment from config if provided, otherwise use hardcoded defaults
        let level_adjustment = match trust_config {
            Some(config) => config.level_adjustment(trust_level),
            None => trust_level.threshold_adjustment(),
        };

        let behavioral = match trust_config {
            Some(config) if !config.behavioral_enabled => 0,
            _ => self.behavioral_adjustment.load(Ordering::Relaxed),
        };
        // Behavioral can modify threshold by up to ±3 points
        let behavioral_capped = (behavioral / 3).clamp(-3, 3);

        let effective = base_threshold + level_adjustment + behavioral_capped;

        // Never go below 0 (except for Malicious which should always block)
        if trust_level == TrustLevel::Malicious {
            0
        } else {
            effective.max(1) // Minimum threshold of 1 for non-malicious
        }
    }

    /// Update behavioral signals from ConnectionProfile
    ///
    /// This should be called periodically (e.g., every 10th request) to
    /// minimize overhead while keeping signals reasonably fresh.
    pub fn update_behavioral(&self, signals: &BehavioralSignals) {
        self.behavioral_adjustment
            .store(signals.trust_adjustment(), Ordering::Relaxed);
        self.behavioral_updated_at.store(now_secs(), Ordering::Relaxed);
    }

    /// Update trust state after WAF evaluation
    ///
    /// This is the core method that implements the death spiral prevention:
    /// - Clean requests (score == 0): May promote trust level
    /// - Warnings (0 < score < threshold): Recorded but DON'T demote
    /// - Blocks (score >= threshold): Demote trust level
    pub fn update_after_request(&self, anomaly_score: i32, was_blocked: bool, config: &TrustConfig) {
        self.last_request.store(now_secs(), Ordering::Relaxed);

        if was_blocked {
            // Checked first: an unconditional deny blocks without adding a score
            self.record_violation();
        } else if anomaly_score == 0 {
            // Completely clean request
            let clean = self.clean_requests.fetch_add(1, Ordering::Relaxed) + 1;
            self.maybe_promote(config);

            // Sync to Redis every 50 clean requests to keep stats updated
            if clean % 50 == 0 {
                self.needs_sync.store(true, Ordering::Relaxed);
            }
        } else {
            // Warning but not blocked - KEY: DON'T demote trust
            // This is what prevents the death spiral
            self.warned_requests.fetch_add(1, Ordering::Relaxed);

            // Every 10th warning, check if we can still promote
            // (excellent behavioral signals can overcome occasional warnings)
            if self.warned_requests.load(Ordering::Relaxed) % 10 == 0 {
                self.maybe_promote_cautiously(config);
            }
        }
    }

    /// Record a block: the only event that decreases trust
    fn record_violation(&self) {
        self.blocked_requests.fetch_add(1, Ordering::Relaxed);
        self.last_violation.store(now_secs(), Ordering::Relaxed);
        self.demote();
        self.needs_sync.store(true, Ordering::Relaxed);
    }

    /// Check if trust level can be promoted based on clean request ratio
    fn maybe_promote(&self, config: &TrustConfig) {
        let clean = self.clean_requests.load(Ordering::Relaxed);
        let warned = self.warned_requests.load(Ordering::Relaxed);
        let blocked = self.blocked_requests.load(Ordering::Relaxed);
        let total = clean + warned + blocked;

        if total == 0 {
            return;
        }

        let clean_ratio = clean as f64 / total as f64;
        let current = self.get_trust_level();

        let new_level = match current {
            TrustLevel::Unknown => {
                // Unknown -> Establishing: 10 clean requests, >90% clean ratio
                if clean >= 10 && clean_ratio > 0.90 {
                    Some(TrustLevel::Establishing)
                } else {
                    None
                }
            }
            TrustLevel::Establishing => {
                // Establishing -> Trusted: 100 clean requests, >95% clean ratio
                if clean >= config.promote_threshold && clean_ratio > 0.95 {
                    Some(TrustLevel::Trusted)
                } else {
                    None
                }
            }
            TrustLevel::Suspect => {
                // Suspect -> Establishing: 50 clean, >98% clean, 30min cooldown
                let time_since_violation =
                    now_secs().saturating_sub(self.last_violation.load(Ordering::Relaxed));
                if clean >= 50 && clean_ratio > 0.98 && time_since_violation > config.recovery_cooldown_secs {
                    // Reset counters for fresh start
                    self.clean_requests.store(0, Ordering::Relaxed);
                    self.warned_requests.store(0, Ordering::Relaxed);
                    self.blocked_requests.store(0, Ordering::Relaxed);
                    Some(TrustLevel::Establishing)
                } else {
                    None
                }
            }
            TrustLevel::Trusted | TrustLevel::Malicious => None,
        };

        if let Some(level) = new_level {
            let old_level = current;
            self.trust_level.store(level as u8, Ordering::Relaxed);
            self.needs_sync.store(true, Ordering::Relaxed);
            debug!(
                "Trust level promoted: {} -> {}",
                old_level.name(),
                level.name()
            );
        }
    }

    /// Check for promotion with stricter criteria
    ///
    /// Used for IPs with warnings - requires excellent behavioral signals
    fn maybe_promote_cautiously(&self, config: &TrustConfig) {
        let behavioral = self.behavioral_adjustment.load(Ordering::Relaxed);
        if behavioral >= 8 {
            // Excellent behavioral signals can accelerate recovery
            self.maybe_promote(config);
        }
    }

    /// Demote trust level after a block
    fn demote(&self) {
        let current = self.get_trust_level();
        let new_level = match current {
            TrustLevel::Unknown => TrustLevel::Suspect,
            TrustLevel::Establishing => TrustLevel::Suspect,
            TrustLevel::Trusted => TrustLevel::Suspect, // One block drops to Suspect
            TrustLevel::Suspect => {
                // Already suspect, check if should go to Malicious
                let blocked = self.blocked_requests.load(Ordering::Relaxed);
                if blocked >= 5 {
                    TrustLevel::Malicious
                } else {
                    TrustLevel::Suspect
                }
            }
            TrustLevel::Malicious => TrustLevel::Malicious,
        };

        if new_level != current {
            self.trust_level.store(new_level as u8, Ordering::Relaxed);
            warn!(
                "Trust level demoted: {} -> {}",
                current.name(),
                new_level.name()
            );
        }
    }

    /// Manually set trust level (for admin actions)
    pub fn set_trust_level(&self, level: TrustLevel) {
        self.trust_level.store(level as u8, Ordering::Relaxed);
        self.needs_sync.store(true, Ordering::Relaxed);
    }

    /// Reset profile to Unknown state (for admin actions)
    pub fn reset(&self) {
        self.trust_level
            .store(TrustLevel::Unknown as u8, Ordering::Relaxed);
        self.clean_requests.store(0, Ordering::Relaxed);
        self.warned_requests.store(0, Ordering::Relaxed);
        self.blocked_requests.store(0, Ordering::Relaxed);
        self.last_violation.store(0, Ordering::Relaxed);
        self.behavioral_adjustment.store(0, Ordering::Relaxed);
        self.needs_sync.store(true, Ordering::Relaxed);
    }

    /// Record a DoS protection violation
    ///
    /// Increments blocked_requests and demotes trust level.
    /// Called when DoS protection blocks a request.
    pub fn record_dos_violation(&self, _reason: &str) {
        self.record_violation();
    }

    /// Record a Bot protection violation
    ///
    /// Increments blocked_requests and demotes trust level.
    /// Called when Bot protection blocks a request.
    pub fn record_bot_violation(&self, _category: &str, _reason: &str) {
        self.record_violation();
    }

    /// Record a DoS throttle event (warning, no demotion)
    ///
    /// Increments warned_requests but does NOT demote trust level.
    /// This matches the WAF behavior where warnings don't decrease trust.
    pub fn record_dos_warning(&self) {
        self.warned_requests.fetch_add(1, Ordering::Relaxed);
    }

    /// Record a WAF Phase 2 block (violation)
    ///
    /// Increments blocked_requests and demotes trust level.
    /// Called when WAF Phase 2 blocks a request during body evaluation.
    /// This is separate from the Phase 1 block handling in update_after_request.
    pub fn record_waf_violation(&self, _rule_id: &str, _category: &str) {
        self.blocked_requests.fetch_add(1, Ordering::Relaxed);
        self.last_violation.store(now_secs(), Ordering::Relaxed);
        self.demote();
        self.needs_sync.store(true, Ordering::Relaxed);
    }
}

impl Default for IpTrustProfile {
    fn default() -> Self {
        Self::new()
    }
}

// =============================================================================
// TRUST PROFILE CACHE
// =============================================================================

/// Maximum number of trust profiles to keep in memory
const MAX_TRUST_PROFILES: usize = 10_000;

/// Longest a request waits for a profile to be restored from Redis
const RESTORE_TIMEOUT: Duration = Duration::from_millis(50);

/// TTL for trust profiles in seconds (2 hours)
const TRUST_PROFILE_TTL_SECS: u64 = 7200;

/// Cache for trust profiles with lazy Redis loading
///
/// Uses DashMap for lock-free concurrent access with background sync
/// for eventual consistency with Redis.
pub struct TrustProfileCache {
    /// In-memory profile storage: (tenant_id, ip_hash) -> profile
    profiles: DashMap<(String, u64), Arc<IpTrustProfile>>,

    /// Whether trust system is enabled
    enabled: AtomicBool,
}

impl TrustProfileCache {
    /// Create a new trust profile cache
    pub fn new() -> Self {
        Self {
            profiles: DashMap::with_capacity(1000),
            enabled: AtomicBool::new(true),
        }
    }

    /// Check if the trust system is enabled
    pub fn is_enabled(&self) -> bool {
        self.enabled.load(Ordering::Relaxed)
    }

    /// Enable or disable the trust system
    pub fn set_enabled(&self, enabled: bool) {
        self.enabled.store(enabled, Ordering::Relaxed);
    }

    /// Get a trust profile for an IP, creating one if it doesn't exist
    ///
    /// This is the hot-path method - ~50ns for cache hit.
    pub fn get_or_create(&self, tenant_id: &str, ip: &IpAddr) -> Arc<IpTrustProfile> {
        let ip_hash = hash_ip(ip);
        let key = (tenant_id.to_string(), ip_hash);

        // Fast path: check if profile exists in memory
        if let Some(profile) = self.profiles.get(&key) {
            return profile.clone();
        }

        // Check if we need to evict BEFORE acquiring entry lock to avoid deadlock
        // evict_oldest iterates the map, so we can't call it while holding entry guard
        if self.profiles.len() >= MAX_TRUST_PROFILES {
            self.evict_oldest();
        }

        // Slow path: create new profile
        let profile = Arc::new(IpTrustProfile::new());

        // Try to insert, but another thread might have inserted first
        match self.profiles.entry(key.clone()) {
            dashmap::mapref::entry::Entry::Occupied(e) => e.get().clone(),
            dashmap::mapref::entry::Entry::Vacant(e) => {
                e.insert(profile.clone());
                profile
            }
        }
    }

    /// Get a trust profile without creating one
    pub fn get(&self, tenant_id: &str, ip: &IpAddr) -> Option<Arc<IpTrustProfile>> {
        let ip_hash = hash_ip(ip);
        let key = (tenant_id.to_string(), ip_hash);
        self.profiles.get(&key).map(|r| r.clone())
    }

    /// Get a profile, restoring it from Redis the first time this process sees
    /// the address. Trust therefore survives restarts, and a level set by an
    /// administrator or the AI assistant takes effect.
    ///
    /// The lookup happens once per address and is bounded, so a slow Redis
    /// delays a request by at most `RESTORE_TIMEOUT`.
    pub async fn get_or_restore(
        &self,
        client: Option<&RedisClient>,
        tenant_id: &str,
        ip: &IpAddr,
    ) -> Arc<IpTrustProfile> {
        if let Some(profile) = self.get(tenant_id, ip) {
            return profile;
        }
        if let Some(client) = client {
            let restore = self.load_from_redis(client, tenant_id, ip);
            if let Ok(Some(profile)) = tokio::time::timeout(RESTORE_TIMEOUT, restore).await {
                return profile;
            }
        }
        self.get_or_create(tenant_id, ip)
    }

    /// Forget a cached profile so the next request reloads it from Redis
    pub fn forget(&self, tenant_id: &str, ip_hash: u64) {
        self.profiles.remove(&(tenant_id.to_string(), ip_hash));
    }

    /// Insert a profile loaded from Redis
    pub fn insert(&self, tenant_id: &str, ip_hash: u64, profile: Arc<IpTrustProfile>) {
        let key = (tenant_id.to_string(), ip_hash);
        self.profiles.insert(key, profile);
    }

    /// Get profiles that need syncing (up to batch_size)
    ///
    /// Iterates over all profiles and collects those with needs_sync flag set.
    /// Atomically clears the flag as it collects.
    pub fn get_sync_batch(&self, batch_size: usize) -> Vec<(String, u64, Arc<IpTrustProfile>)> {
        let mut batch = Vec::with_capacity(batch_size);

        for entry in self.profiles.iter() {
            if batch.len() >= batch_size {
                break;
            }

            let profile = entry.value();
            // Atomically check and clear the needs_sync flag
            if profile.needs_sync.swap(false, Ordering::Relaxed) {
                let (tenant_id, ip_hash) = entry.key();
                batch.push((tenant_id.clone(), *ip_hash, profile.clone()));
            }
        }

        batch
    }

    /// Evict oldest entries when cache is full
    fn evict_oldest(&self) {
        // Simple eviction: remove ~10% of entries based on last_request time
        let now = now_secs();
        let evict_count = MAX_TRUST_PROFILES / 10;
        let mut to_remove = Vec::with_capacity(evict_count);

        for entry in self.profiles.iter() {
            let profile = entry.value();
            let last_request = profile.last_request.load(Ordering::Relaxed);

            // Evict if older than TTL
            if now.saturating_sub(last_request) > TRUST_PROFILE_TTL_SECS {
                to_remove.push(entry.key().clone());
            }

            if to_remove.len() >= evict_count {
                break;
            }
        }

        for key in to_remove {
            self.profiles.remove(&key);
        }

        debug!(
            "Evicted trust profiles, cache size: {}",
            self.profiles.len()
        );
    }

    /// Get statistics about the cache
    pub fn stats(&self) -> TrustCacheStats {
        let mut by_level = [0u64; 5];
        let mut pending_sync = 0usize;

        for entry in self.profiles.iter() {
            let profile = entry.value();
            let level = profile.get_trust_level() as usize;
            if level < 5 {
                by_level[level] += 1;
            }
            if profile.needs_sync.load(Ordering::Relaxed) {
                pending_sync += 1;
            }
        }

        TrustCacheStats {
            total_profiles: self.profiles.len(),
            unknown_count: by_level[0],
            establishing_count: by_level[1],
            trusted_count: by_level[2],
            suspect_count: by_level[3],
            malicious_count: by_level[4],
            pending_sync_count: pending_sync,
        }
    }

    /// Start background task to sync trust profiles to Redis
    ///
    /// This runs every 30 seconds and syncs profiles that have the `needs_sync`
    /// flag set. Profiles are synced in batches to minimize Redis commands.
    ///
    /// Returns the JoinHandle for the spawned task.
    pub fn start_redis_sync(
        self: &Arc<Self>,
        client: RedisClient,
    ) -> tokio::task::JoinHandle<()> {
        let cache = self.clone();

        tokio::spawn(async move {
            let mut interval = tokio::time::interval(Duration::from_secs(30));

            loop {
                interval.tick().await;

                if !cache.is_enabled() {
                    continue;
                }

                // Get batch of profiles needing sync
                let batch = cache.get_sync_batch(100);

                if batch.is_empty() {
                    continue;
                }

                debug!("Syncing {} trust profiles to Redis", batch.len());

                // Sync each profile to Redis
                for (tenant_id, ip_hash, profile) in batch {
                    let key = format!("fh:tenant:{}:trust:{:x}", tenant_id, ip_hash);
                    let fields = profile.to_redis_fields();

                    // Convert to format expected by hset_multiple
                    let field_refs: Vec<(&str, &str)> = fields
                        .iter()
                        .map(|(k, v)| (k.as_str(), v.as_str()))
                        .collect();

                    match client.hset::<(), _, _>(&key, field_refs).await {
                        Ok(_) => {
                            // Set 2 hour TTL on the key
                            if let Err(e) = client.expire::<(), _>(&key, 7200).await {
                                warn!("Failed to set TTL on trust profile {}: {}", key, e);
                            }
                        }
                        Err(e) => {
                            error!("Failed to sync trust profile {}: {}", key, e);
                            // Re-mark as needing sync for retry
                            profile.needs_sync.store(true, Ordering::Relaxed);
                        }
                    }
                }
            }
        })
    }

    /// Load a trust profile from Redis
    ///
    /// This is called on cache miss to lazy-load profiles from Redis.
    pub async fn load_from_redis(
        &self,
        client: &RedisClient,
        tenant_id: &str,
        ip: &IpAddr,
    ) -> Option<Arc<IpTrustProfile>> {
        let ip_hash = hash_ip(ip);
        let key = format!("fh:tenant:{}:trust:{:x}", tenant_id, ip_hash);

        // Try to load from Redis
        match client.hgetall::<HashMap<String, String>, _>(&key).await {
            Ok(fields) if !fields.is_empty() => {
                let profile = Arc::new(IpTrustProfile::from_redis_fields(&fields));
                // Insert into cache
                self.insert(tenant_id, ip_hash, profile.clone());
                debug!("Loaded trust profile from Redis: {}", key);
                Some(profile)
            }
            Ok(_) => None, // Empty - no profile in Redis
            Err(e) => {
                warn!("Failed to load trust profile from Redis {}: {}", key, e);
                None
            }
        }
    }
}

impl Default for TrustProfileCache {
    fn default() -> Self {
        Self::new()
    }
}

/// Statistics about the trust profile cache
#[derive(Debug, Clone, Serialize)]
pub struct TrustCacheStats {
    pub total_profiles: usize,
    pub unknown_count: u64,
    pub establishing_count: u64,
    pub trusted_count: u64,
    pub suspect_count: u64,
    pub malicious_count: u64,
    pub pending_sync_count: usize,
}

// =============================================================================
// TRUST CONFIGURATION
// =============================================================================

/// Trust system configuration (per-tenant)
#[derive(Debug, Clone)]
pub struct TrustConfig {
    /// Whether trust system is enabled
    pub enabled: bool,
    /// Threshold adjustment for Unknown level
    pub level_0_adjustment: i32,
    /// Threshold adjustment for Establishing level
    pub level_1_adjustment: i32,
    /// Threshold adjustment for Trusted level
    pub level_2_adjustment: i32,
    /// Threshold adjustment for Suspect level
    pub level_3_adjustment: i32,
    /// Clean requests needed to become Trusted
    pub promote_threshold: u64,
    /// Seconds before Suspect can recover
    pub recovery_cooldown_secs: u64,
    /// Use behavioral signals from ConnectionProfile
    pub behavioral_enabled: bool,
    /// Integrate with DoS/Bot protection systems
    pub cross_system_enabled: bool,
}

impl Default for TrustConfig {
    fn default() -> Self {
        Self {
            enabled: true,
            level_0_adjustment: 0,
            level_1_adjustment: 0,
            level_2_adjustment: 5,
            level_3_adjustment: -2,
            promote_threshold: 100,
            recovery_cooldown_secs: 1800, // 30 minutes
            behavioral_enabled: true,
            cross_system_enabled: true,
        }
    }
}

impl TrustConfig {
    /// Whether DoS and bot decisions feed this tenant's trust profiles
    pub fn shares_signals(&self) -> bool {
        self.enabled && self.cross_system_enabled
    }

    /// Get the threshold adjustment for a given trust level
    ///
    /// Returns the configurable adjustment value for the specified level.
    /// Malicious level always returns -100 (instant block).
    pub fn level_adjustment(&self, level: TrustLevel) -> i32 {
        match level {
            TrustLevel::Unknown => self.level_0_adjustment,
            TrustLevel::Establishing => self.level_1_adjustment,
            TrustLevel::Trusted => self.level_2_adjustment,
            TrustLevel::Suspect => self.level_3_adjustment,
            TrustLevel::Malicious => -100, // Always instant block
        }
    }

    /// Load configuration from Redis hash
    ///
    /// Keys match what fh-admin stores in `fh:tenant:{id}:trust:config`:
    /// - enabled, level_0_adjustment, level_1_adjustment, level_2_adjustment,
    /// - level_3_adjustment, promote_threshold, recovery_cooldown_secs,
    /// - behavioral_enabled, cross_system_enabled
    pub fn from_redis(map: &HashMap<String, String>) -> Self {
        let mut config = Self::default();

        if let Some(v) = map.get("enabled") {
            config.enabled = v == "true";
        }
        if let Some(v) = map.get("level_0_adjustment") {
            if let Ok(n) = v.parse() {
                config.level_0_adjustment = n;
            }
        }
        if let Some(v) = map.get("level_1_adjustment") {
            if let Ok(n) = v.parse() {
                config.level_1_adjustment = n;
            }
        }
        if let Some(v) = map.get("level_2_adjustment") {
            if let Ok(n) = v.parse() {
                config.level_2_adjustment = n;
            }
        }
        if let Some(v) = map.get("level_3_adjustment") {
            if let Ok(n) = v.parse() {
                config.level_3_adjustment = n;
            }
        }
        if let Some(v) = map.get("promote_threshold") {
            if let Ok(n) = v.parse() {
                config.promote_threshold = n;
            }
        }
        if let Some(v) = map.get("recovery_cooldown_secs") {
            if let Ok(n) = v.parse() {
                config.recovery_cooldown_secs = n;
            }
        }
        if let Some(v) = map.get("behavioral_enabled") {
            config.behavioral_enabled = v == "true";
        }
        if let Some(v) = map.get("cross_system_enabled") {
            config.cross_system_enabled = v == "true";
        }

        config
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_trust_level_transitions() {
        let profile = IpTrustProfile::new();

        // Start at Unknown
        assert_eq!(profile.get_trust_level(), TrustLevel::Unknown);

        // Simulate 10 clean requests
        for _ in 0..10 {
            profile.update_after_request(0, false, &TrustConfig::default());
        }

        // Should be Establishing now
        assert_eq!(profile.get_trust_level(), TrustLevel::Establishing);

        // Simulate 100 more clean requests
        for _ in 0..100 {
            profile.update_after_request(0, false, &TrustConfig::default());
        }

        // Should be Trusted now
        assert_eq!(profile.get_trust_level(), TrustLevel::Trusted);
    }

    #[test]
    fn test_warning_does_not_demote() {
        let profile = IpTrustProfile::new();

        // Get to Trusted level
        for _ in 0..110 {
            profile.update_after_request(0, false, &TrustConfig::default());
        }
        assert_eq!(profile.get_trust_level(), TrustLevel::Trusted);

        // Warnings should not demote
        for _ in 0..10 {
            profile.update_after_request(3, false, &TrustConfig::default()); // Warning, not blocked
        }

        // Still Trusted
        assert_eq!(profile.get_trust_level(), TrustLevel::Trusted);
    }

    #[test]
    fn test_block_demotes_trust() {
        let profile = IpTrustProfile::new();

        // Get to Trusted level
        for _ in 0..110 {
            profile.update_after_request(0, false, &TrustConfig::default());
        }
        assert_eq!(profile.get_trust_level(), TrustLevel::Trusted);

        // One block should demote to Suspect
        profile.update_after_request(10, true, &TrustConfig::default());
        assert_eq!(profile.get_trust_level(), TrustLevel::Suspect);
    }

    #[test]
    fn test_effective_threshold_calculation() {
        let profile = IpTrustProfile::new();
        let base = 5;

        // Unknown: base + 0 = 5 (using default hardcoded values)
        assert_eq!(profile.effective_threshold(base, None), 5);

        // Get to Trusted
        for _ in 0..110 {
            profile.update_after_request(0, false, &TrustConfig::default());
        }

        // Trusted: base + 5 = 10 (using default hardcoded values)
        assert_eq!(profile.effective_threshold(base, None), 10);
    }

    #[test]
    fn test_effective_threshold_with_config() {
        let profile = IpTrustProfile::new();
        let base = 5;

        // Custom config with different adjustments
        let config = TrustConfig {
            level_0_adjustment: 5,  // More lenient for Unknown
            level_1_adjustment: 2,
            level_2_adjustment: 10, // Much more lenient for Trusted
            level_3_adjustment: -5, // Stricter for Suspect
            ..Default::default()
        };

        // Unknown: base + 5 = 10 (using custom config)
        assert_eq!(profile.effective_threshold(base, Some(&config)), 10);

        // Get to Trusted
        for _ in 0..110 {
            profile.update_after_request(0, false, &TrustConfig::default());
        }

        // Trusted: base + 10 = 15 (using custom config)
        assert_eq!(profile.effective_threshold(base, Some(&config)), 15);
    }

    #[test]
    fn test_behavioral_adjustment() {
        let profile = IpTrustProfile::new();

        // Good behavioral signals
        let good_signals = BehavioralSignals {
            ua_consistent: true,
            header_fingerprint_consistent: true,
            burst_detected: false,
            is_known_bot: false,
            error_rate: 0.01,
            request_count: 100,
            robots_txt_accessed: false,
        };

        profile.update_behavioral(&good_signals);

        // Should have positive behavioral adjustment
        let adjustment = profile.behavioral_adjustment.load(Ordering::Relaxed);
        assert!(adjustment > 0);

        // Bad behavioral signals
        let bad_signals = BehavioralSignals {
            ua_consistent: false,
            header_fingerprint_consistent: false,
            burst_detected: true,
            is_known_bot: true,
            error_rate: 0.5,
            request_count: 100,
            robots_txt_accessed: false,
        };

        profile.update_behavioral(&bad_signals);

        // Should have negative behavioral adjustment
        let adjustment = profile.behavioral_adjustment.load(Ordering::Relaxed);
        assert!(adjustment < 0);
    }

    #[test]
    fn test_cache_get_or_create() {
        let cache = TrustProfileCache::new();
        let ip: IpAddr = "192.168.1.1".parse().unwrap();

        // First call creates profile
        let profile1 = cache.get_or_create("tenant1", &ip);
        assert_eq!(profile1.get_trust_level(), TrustLevel::Unknown);

        // Second call returns same profile
        let profile2 = cache.get_or_create("tenant1", &ip);
        assert_eq!(
            Arc::as_ptr(&profile1),
            Arc::as_ptr(&profile2)
        );
    }

    #[test]
    fn test_dos_violation_demotes_trust() {
        let profile = IpTrustProfile::new();

        // Get to Trusted level
        for _ in 0..110 {
            profile.update_after_request(0, false, &TrustConfig::default());
        }
        assert_eq!(profile.get_trust_level(), TrustLevel::Trusted);

        // DoS violation should demote to Suspect
        profile.record_dos_violation("burst_limit");
        assert_eq!(profile.get_trust_level(), TrustLevel::Suspect);

        // Verify blocked_requests was incremented
        assert_eq!(profile.blocked_requests.load(Ordering::Relaxed), 1);
    }

    #[test]
    fn test_bot_violation_demotes_trust() {
        let profile = IpTrustProfile::new();

        // Get to Trusted level
        for _ in 0..110 {
            profile.update_after_request(0, false, &TrustConfig::default());
        }
        assert_eq!(profile.get_trust_level(), TrustLevel::Trusted);

        // Bot violation should demote to Suspect
        profile.record_bot_violation("scrapers", "curl user-agent");
        assert_eq!(profile.get_trust_level(), TrustLevel::Suspect);

        // Verify blocked_requests was incremented
        assert_eq!(profile.blocked_requests.load(Ordering::Relaxed), 1);
    }

    #[test]
    fn test_dos_warning_does_not_demote() {
        let profile = IpTrustProfile::new();

        // Get to Trusted level
        for _ in 0..110 {
            profile.update_after_request(0, false, &TrustConfig::default());
        }
        assert_eq!(profile.get_trust_level(), TrustLevel::Trusted);

        // DoS warning should NOT demote
        for _ in 0..10 {
            profile.record_dos_warning();
        }
        assert_eq!(profile.get_trust_level(), TrustLevel::Trusted);

        // Verify warned_requests was incremented
        assert_eq!(profile.warned_requests.load(Ordering::Relaxed), 10);
    }

    #[test]
    fn test_multiple_violations_escalate_to_malicious() {
        let profile = IpTrustProfile::new();

        // Start at Unknown, first violation goes to Suspect
        profile.record_dos_violation("burst_limit");
        assert_eq!(profile.get_trust_level(), TrustLevel::Suspect);

        // Additional violations while Suspect escalate to Malicious after 5 blocks
        for i in 0..4 {
            profile.record_bot_violation("scrapers", &format!("reason_{}", i));
        }

        // Should now be Malicious (5 total blocks: 1 initial + 4 more)
        assert_eq!(profile.get_trust_level(), TrustLevel::Malicious);
        assert_eq!(profile.blocked_requests.load(Ordering::Relaxed), 5);
    }

    #[test]
    fn test_block_without_score_still_demotes() {
        let profile = IpTrustProfile::new();
        profile.update_after_request(0, true, &TrustConfig::default());
        assert_eq!(profile.get_trust_level(), TrustLevel::Suspect);
        assert_eq!(profile.clean_requests.load(Ordering::Relaxed), 0);
    }

    #[test]
    fn test_config_controls_promotion_and_behavior() {
        let config = TrustConfig { promote_threshold: 20, behavioral_enabled: false, ..Default::default() };
        let profile = IpTrustProfile::new();
        for _ in 0..20 {
            profile.update_after_request(0, false, &config);
        }
        assert_eq!(profile.get_trust_level(), TrustLevel::Trusted);
        profile.update_behavioral(&BehavioralSignals { error_rate: 0.9, request_count: 20, ..Default::default() });
        assert_eq!(profile.effective_threshold(5, Some(&config)), 10);
    }

    #[test]
    fn test_hash_ip_matches_admin() {
        // Same values as test/ai_safety_test.dart in fh-admin
        let hex = |ip: &str| format!("{:x}", hash_ip(&ip.parse().unwrap()));
        assert_eq!(hex("192.168.1.100"), "2c4e151e85bc0dd5");
        assert_eq!(hex("2001:db8:1:2:3:4:5:6"), "6a155dfbf69873d8");
    }
}
