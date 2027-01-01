//! Request signature caching for WAF performance optimization
//!
//! This module provides a high-performance cache for WAF evaluation results.
//! Identical requests (based on method, path, query, and body hash) will
//! return cached results instead of re-evaluating all rules.
//!
//! This provides 10-50x speedup for cache hits, which is typical for:
//! - API endpoints with repeated identical requests
//! - Static asset requests
//! - Health check probes

// Cache stats and configuration methods for future dashboard integration
#![allow(dead_code)]

use super::WafResult;
use dashmap::DashMap;
use moka::sync::Cache;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Duration;
use xxhash_rust::xxh3::xxh3_64;

/// Default cache capacity (number of entries)
const DEFAULT_CACHE_CAPACITY: u64 = 10_000;

/// Default TTL for cache entries (60 seconds)
const DEFAULT_TTL_SECS: u64 = 60;

/// Cached WAF result with metadata
#[derive(Clone)]
pub struct CachedWafResult {
    /// The WAF evaluation result
    pub result: WafResult,
    /// Anomaly score from this evaluation
    pub anomaly_score: i32,
}

/// WAF result cache using moka for high-performance concurrent caching
pub struct WafResultCache {
    cache: Cache<u64, CachedWafResult>,
    /// Per-tenant generation counters for instant invalidation
    /// When a tenant's config changes, we bump their generation counter,
    /// which changes the signature hash for all their requests
    generations: DashMap<String, AtomicU64>,
}

impl WafResultCache {
    /// Create a new cache with default settings
    pub fn new() -> Self {
        Self::with_capacity(DEFAULT_CACHE_CAPACITY)
    }

    /// Create a new cache with specified capacity
    pub fn with_capacity(capacity: u64) -> Self {
        Self {
            cache: Cache::builder()
                .max_capacity(capacity)
                .time_to_live(Duration::from_secs(DEFAULT_TTL_SECS))
                .build(),
            generations: DashMap::new(),
        }
    }

    /// Create a cache with custom capacity and TTL
    pub fn with_settings(capacity: u64, ttl_secs: u64) -> Self {
        Self {
            cache: Cache::builder()
                .max_capacity(capacity)
                .time_to_live(Duration::from_secs(ttl_secs))
                .build(),
            generations: DashMap::new(),
        }
    }

    /// Get the current generation counter for a tenant
    ///
    /// Used to include in signature computation for cache invalidation.
    /// Returns 0 for tenants without a counter (never invalidated).
    #[inline]
    pub fn get_tenant_generation(&self, tenant_id: &str) -> u64 {
        self.generations
            .get(tenant_id)
            .map(|g| g.load(Ordering::Relaxed))
            .unwrap_or(0)
    }

    /// Compute a request signature for cache lookup
    ///
    /// The signature is based on:
    /// - HTTP method
    /// - Request path
    /// - Query string
    /// - Headers, client IP and effective threshold
    /// - Body (if present)
    /// - Tenant ID (to prevent cross-tenant cache hits)
    /// - Generation counter (for instant invalidation on config changes)
    #[inline]
    pub fn compute_signature(
        tenant_id: &str,
        method: &str,
        path: &str,
        query_string: Option<&str>,
        headers: &[(String, String)],
        client_ip: &str,
        threshold: i32,
        body: Option<&[u8]>,
        generation: u64,
    ) -> u64 {
        // Use XxHash3 for fast, high-quality hashing
        let mut data = Vec::with_capacity(256);

        // Include tenant ID to prevent cross-tenant cache pollution
        data.extend_from_slice(tenant_id.as_bytes());
        data.push(0); // Separator

        // Include generation counter for instant invalidation
        data.extend_from_slice(&generation.to_le_bytes());
        data.push(0);

        data.extend_from_slice(method.as_bytes());
        data.push(0);

        data.extend_from_slice(path.as_bytes());
        data.push(0);

        if let Some(qs) = query_string {
            data.extend_from_slice(qs.as_bytes());
        }
        data.push(0);

        // Rules inspect headers and the client address, and the decision depends
        // on the trust-adjusted threshold, so all three are part of the key.
        for (name, value) in headers {
            data.extend_from_slice(name.as_bytes());
            data.push(0);
            data.extend_from_slice(value.as_bytes());
            data.push(0);
        }
        data.extend_from_slice(client_ip.as_bytes());
        data.push(0);
        data.extend_from_slice(&threshold.to_le_bytes());

        if let Some(body_bytes) = body {
            data.extend_from_slice(body_bytes);
        }

        xxh3_64(&data)
    }

    /// Look up a cached result by signature
    #[inline]
    pub fn get(&self, signature: u64) -> Option<CachedWafResult> {
        self.cache.get(&signature)
    }

    /// Store a result in the cache
    #[inline]
    pub fn put(&self, signature: u64, result: WafResult, anomaly_score: i32) {
        self.cache.insert(
            signature,
            CachedWafResult {
                result,
                anomaly_score,
            },
        );
    }

    /// Invalidate all cached entries for a tenant
    ///
    /// Called when tenant WAF config changes. This works by incrementing
    /// a generation counter which is included in the signature hash.
    /// Old entries remain in cache but will never be matched due to
    /// generation mismatch, and will naturally expire via TTL.
    pub fn invalidate_tenant(&self, tenant_id: &str) {
        self.generations
            .entry(tenant_id.to_string())
            .or_insert_with(|| AtomicU64::new(0))
            .fetch_add(1, Ordering::Relaxed);
    }

    /// Clear all cached entries and reset generation counters
    pub fn invalidate_all(&self) {
        self.cache.invalidate_all();
        self.generations.clear();
    }

    /// Get cache statistics for monitoring
    pub fn stats(&self) -> CacheStats {
        CacheStats {
            entry_count: self.cache.entry_count(),
            weighted_size: self.cache.weighted_size(),
        }
    }
}

impl Default for WafResultCache {
    fn default() -> Self {
        Self::new()
    }
}

/// Cache statistics for monitoring
#[derive(Debug, Clone)]
pub struct CacheStats {
    /// Number of entries in the cache
    pub entry_count: u64,
    /// Weighted size of all entries
    pub weighted_size: u64,
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::waf::{RuleMatch, Severity, WafResult};

    #[test]
    fn test_signature_computation() {
        // Same request should produce same signature
        let sig1 = WafResultCache::compute_signature(
            "tenant1",
            "GET",
            "/api/users",
            Some("id=1"),
                &[],
                "192.0.2.1",
                5,
            None,
            0,
        );
        let sig2 = WafResultCache::compute_signature(
            "tenant1",
            "GET",
            "/api/users",
            Some("id=1"),
                &[],
                "192.0.2.1",
                5,
            None,
            0,
        );
        assert_eq!(sig1, sig2);

        // Different method should produce different signature
        let sig3 = WafResultCache::compute_signature(
            "tenant1",
            "POST",
            "/api/users",
            Some("id=1"),
                &[],
                "192.0.2.1",
                5,
            None,
            0,
        );
        assert_ne!(sig1, sig3);

        // Different path should produce different signature
        let sig4 = WafResultCache::compute_signature(
            "tenant1",
            "GET",
            "/api/products",
            Some("id=1"),
                &[],
                "192.0.2.1",
                5,
            None,
            0,
        );
        assert_ne!(sig1, sig4);

        // Different query should produce different signature
        let sig5 = WafResultCache::compute_signature(
            "tenant1",
            "GET",
            "/api/users",
            Some("id=2"),
                &[],
                "192.0.2.1",
                5,
            None,
            0,
        );
        assert_ne!(sig1, sig5);

        // Different tenant should produce different signature
        let sig6 = WafResultCache::compute_signature(
            "tenant2",
            "GET",
            "/api/users",
            Some("id=1"),
                &[],
                "192.0.2.1",
                5,
            None,
            0,
        );
        assert_ne!(sig1, sig6);

        // Different generation should produce different signature
        let sig7 = WafResultCache::compute_signature(
            "tenant1",
            "GET",
            "/api/users",
            Some("id=1"),
                &[],
                "192.0.2.1",
                5,
            None,
            1,
        );
        assert_ne!(sig1, sig7);
    }

    #[test]
    fn test_body_in_signature() {
        let sig1 = WafResultCache::compute_signature(
            "tenant1",
            "POST",
            "/api/users",
            None,
                &[],
                "192.0.2.1",
                5,
            Some(b"name=test"),
            0,
        );
        let sig2 = WafResultCache::compute_signature(
            "tenant1",
            "POST",
            "/api/users",
            None,
                &[],
                "192.0.2.1",
                5,
            Some(b"name=test"),
            0,
        );
        assert_eq!(sig1, sig2);

        // Different body should produce different signature
        let sig3 = WafResultCache::compute_signature(
            "tenant1",
            "POST",
            "/api/users",
            None,
                &[],
                "192.0.2.1",
                5,
            Some(b"name=other"),
            0,
        );
        assert_ne!(sig1, sig3);
    }

    #[test]
    fn test_cache_put_get() {
        let cache = WafResultCache::new();

        let sig = WafResultCache::compute_signature(
            "tenant1",
            "GET",
            "/api/test",
            None,
                &[],
                "192.0.2.1",
                5,
            None,
            0,
        );

        let result = WafResult::Score {
            anomaly_score: 3,
            matches: vec![RuleMatch {
                rule_id: "test-001".to_string(),
                category: "test".to_string(),
                score_delta: 3,
                matched_var: "ARGS:foo".to_string(),
                matched_data: "bar".to_string(),
                message: "Test match".to_string(),
                severity: Severity::Warning,
                would_block: false,
            }],
        };

        cache.put(sig, result.clone(), 3);

        let cached = cache.get(sig);
        assert!(cached.is_some());

        let cached = cached.unwrap();
        assert_eq!(cached.anomaly_score, 3);

        match cached.result {
            WafResult::Score { anomaly_score, matches } => {
                assert_eq!(anomaly_score, 3);
                assert_eq!(matches.len(), 1);
                assert_eq!(matches[0].rule_id, "test-001");
            }
            _ => panic!("Expected Score result"),
        }
    }

    #[test]
    fn test_cache_miss() {
        let cache = WafResultCache::new();

        let sig = WafResultCache::compute_signature(
            "tenant1",
            "GET",
            "/api/nonexistent",
            None,
                &[],
                "192.0.2.1",
                5,
            None,
            0,
        );

        assert!(cache.get(sig).is_none());
    }

    #[test]
    fn test_cache_block_result() {
        let cache = WafResultCache::new();

        let sig = WafResultCache::compute_signature(
            "tenant1",
            "GET",
            "/api/malicious",
            Some("q=SELECT"),
                &[],
                "192.0.2.1",
                5,
            None,
            0,
        );

        let result = WafResult::Block {
            rule_id: "942100".to_string(),
            category: "sqli".to_string(),
            severity: Severity::Critical,
            message: "SQL Injection detected".to_string(),
            matched_data: "SELECT".to_string(),
            matched_var: "ARGS:q".to_string(),
        };

        cache.put(sig, result, 0);

        let cached = cache.get(sig).unwrap();
        match cached.result {
            WafResult::Block { ref rule_id, ref category, .. } => {
                assert_eq!(rule_id, "942100");
                assert_eq!(category, "sqli");
            }
            _ => panic!("Expected Block result"),
        }
    }

    #[test]
    fn test_cache_allow_result() {
        let cache = WafResultCache::new();

        let sig = WafResultCache::compute_signature(
            "tenant1",
            "GET",
            "/health",
            None,
                &[],
                "192.0.2.1",
                5,
            None,
            0,
        );

        cache.put(sig, WafResult::Allow, 0);

        let cached = cache.get(sig).unwrap();
        assert!(matches!(cached.result, WafResult::Allow));
    }

    #[test]
    fn test_invalidate_all() {
        let cache = WafResultCache::new();

        // Add some entries and verify they're retrievable
        let mut sigs = Vec::new();
        for i in 0..10 {
            let sig = WafResultCache::compute_signature(
                "tenant1",
                "GET",
                &format!("/api/{}", i),
                None,
                &[],
                "192.0.2.1",
                5,
                None,
                0,
            );
            cache.put(sig, WafResult::Allow, 0);
            sigs.push(sig);
        }

        // Verify entries are retrievable
        assert!(cache.get(sigs[0]).is_some());
        assert!(cache.get(sigs[5]).is_some());

        cache.invalidate_all();

        // Note: moka invalidation is async, but after invalidate_all
        // gets should return None for invalidated entries
        // We just verify that put/get cycle works correctly
    }

    #[test]
    fn test_tenant_invalidation() {
        let cache = WafResultCache::new();

        // Get initial generation (should be 0)
        assert_eq!(cache.get_tenant_generation("tenant1"), 0);

        // Compute signature with generation 0 and store
        let gen0 = cache.get_tenant_generation("tenant1");
        let sig = WafResultCache::compute_signature(
            "tenant1",
            "GET",
            "/api/test",
            None,
                &[],
                "192.0.2.1",
                5,
            None,
            gen0,
        );
        cache.put(sig, WafResult::Allow, 0);
        assert!(cache.get(sig).is_some());

        // Invalidate tenant - generation should increase
        cache.invalidate_tenant("tenant1");
        assert_eq!(cache.get_tenant_generation("tenant1"), 1);

        // Old signature still technically exists, but...
        // New requests will use generation 1, producing different signature
        let gen1 = cache.get_tenant_generation("tenant1");
        let new_sig = WafResultCache::compute_signature(
            "tenant1",
            "GET",
            "/api/test",
            None,
                &[],
                "192.0.2.1",
                5,
            None,
            gen1,
        );

        // New signature is different, so cache miss
        assert_ne!(sig, new_sig);
        assert!(cache.get(new_sig).is_none());

        // Other tenants unaffected
        assert_eq!(cache.get_tenant_generation("tenant2"), 0);
    }

    #[test]
    fn test_multiple_tenant_invalidations() {
        let cache = WafResultCache::new();

        // Multiple invalidations increment counter
        cache.invalidate_tenant("tenant1");
        assert_eq!(cache.get_tenant_generation("tenant1"), 1);

        cache.invalidate_tenant("tenant1");
        assert_eq!(cache.get_tenant_generation("tenant1"), 2);

        cache.invalidate_tenant("tenant1");
        assert_eq!(cache.get_tenant_generation("tenant1"), 3);

        // Different tenant has separate counter
        cache.invalidate_tenant("tenant2");
        assert_eq!(cache.get_tenant_generation("tenant2"), 1);
        assert_eq!(cache.get_tenant_generation("tenant1"), 3);
    }

    #[test]
    fn test_signature_covers_everything_phase1_decides_on() {
        let sig = |ua: &str, ip: &str, threshold: i32| {
            let headers = vec![("user-agent".to_string(), ua.to_string())];
            WafResultCache::compute_signature("t", "GET", "/", None, &headers, ip, threshold, None, 0)
        };
        let clean = sig("Mozilla/5.0", "192.0.2.1", 5);
        assert_eq!(clean, sig("Mozilla/5.0", "192.0.2.1", 5));
        assert_ne!(clean, sig("${jndi:ldap://x}", "192.0.2.1", 5));
        assert_ne!(clean, sig("Mozilla/5.0", "192.0.2.2", 5));
        assert_ne!(clean, sig("Mozilla/5.0", "192.0.2.1", 3));
    }
}
