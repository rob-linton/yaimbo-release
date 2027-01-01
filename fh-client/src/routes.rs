// DynamicRoutes methods for future admin API and dashboard
#![allow(dead_code)]

use arc_swap::ArcSwap;
use dashmap::DashSet;
use fred::clients::SubscriberClient;
use fred::prelude::*;
use fred::types::Scanner;
use futures_util::StreamExt;
use parking_lot::RwLock;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tracing::{debug, error, info, warn};

use crate::blockrules::BlockRuleSet;
use crate::bot_protection::{BotCategory, BotCheckResult, BotProtectionConfig, WhitelistEntry};
use crate::config::{Config, LoadBalancerConfig, UpstreamConfig};
use crate::geo;
use crate::dos_protection::{DosConfig, DosDecision, DosProtectionEngine};
use crate::license::LicenseStatusHolder;
use crate::loadbalancer::{HealthStatus, LoadBalancer};
use crate::state::SharedState;
use crate::waf::{self, CompiledWafConfig, TrustProfileCache, WafResultCache};
use crate::whitelist::GlobalWhitelist;

/// Result of domain-first route lookup
#[derive(Debug)]
pub enum RouteResult {
    /// Route found with tenant ID
    Found(Arc<Route>, String),
    /// Domain is not registered
    UnknownDomain,
    /// Tenant is disabled
    TenantDisabled,
    /// No matching route for path
    NoMatchingRoute,
}

/// Global domain-to-tenant registry (always in sync with Redis)
///
/// # Performance Design
///
/// This uses an ArcSwap-based load-clone-store pattern for lock-free reads:
/// - **Reads (lookup)**: Wait-free via ArcSwap::load() - critical for hot path
/// - **Writes (insert/remove)**: Clone-modify-store pattern
///
/// ## Trade-off
/// The write pattern is intentionally not atomic to avoid locks on reads.
/// During rapid pub/sub bursts, concurrent writes may race and one update
/// could be lost. This is acceptable because:
/// - Domain changes are infrequent (admin operations)
/// - Read path happens millions of times/second
/// - Eventually consistent is fine for routing config
/// - Worst case: a domain change is lost, admin retries
pub struct DomainRegistry {
    /// Map of domain -> tenant_id (atomically swappable for lock-free reads)
    domains: Arc<ArcSwap<HashMap<String, String>>>,
}

impl DomainRegistry {
    /// Create a new empty domain registry
    pub fn new() -> Self {
        Self {
            domains: Arc::new(ArcSwap::from_pointee(HashMap::new())),
        }
    }

    /// Get the tenant ID for a domain (case-insensitive, strips port)
    pub fn lookup(&self, host: &str) -> Option<String> {
        let domains = self.domains.load();
        let host_lower = host.to_lowercase();
        let host_without_port = host_lower.split(':').next().unwrap_or(&host_lower);

        // Try exact match first
        if let Some(tenant_id) = domains.get(host_without_port) {
            return Some(tenant_id.clone());
        }

        // Try wildcard match: for "api.acme.com", check if "*" domain exists
        // (only "default" tenant can have wildcard)
        if let Some(tenant_id) = domains.get("*") {
            return Some(tenant_id.clone());
        }

        None
    }

    /// Store a new domain mapping
    pub fn store(&self, domains: HashMap<String, String>) {
        self.domains.store(Arc::new(domains));
    }

    /// Add a single domain mapping
    pub fn insert(&self, domain: String, tenant_id: String) {
        let mut domains = (**self.domains.load()).clone();
        domains.insert(domain.to_lowercase(), tenant_id);
        self.domains.store(Arc::new(domains));
    }

    /// Remove a domain mapping
    pub fn remove(&self, domain: &str) {
        let mut domains = (**self.domains.load()).clone();
        domains.remove(&domain.to_lowercase());
        self.domains.store(Arc::new(domains));
    }

    /// Get the number of registered domains
    #[allow(dead_code)]
    pub fn len(&self) -> usize {
        self.domains.load().len()
    }

    /// Check if there are no registered domains
    pub fn is_empty(&self) -> bool {
        self.domains.load().is_empty()
    }
}

impl Default for DomainRegistry {
    fn default() -> Self {
        Self::new()
    }
}

/// Cached tenant configuration (lazy-loaded)
pub struct CachedTenant {
    /// Routes for this tenant
    pub routes: Vec<Route>,
    /// Load balancer config for this tenant (reserved for per-tenant config)
    #[allow(dead_code)]
    pub lb_config: LoadBalancerConfig,
    /// Whether this tenant is enabled
    pub enabled: bool,
    /// When this tenant was loaded (used for cache TTL expiry)
    pub loaded_at: Instant,
    /// Session-based blocked IP addresses (auto-expire with connection profile)
    pub blocklist: Arc<DashSet<String>>,
    /// Permanently blocked IP addresses (do not auto-expire)
    pub permanent_blocks: Arc<DashSet<String>>,
    /// Compiled block rules (CIDR, UA patterns, header rules)
    pub block_rules: Arc<RwLock<BlockRuleSet>>,
    /// Bot protection configuration (signature-based blocking)
    pub bot_protection: Option<Arc<BotProtectionConfig>>,
    /// Global whitelist (bypasses ALL blocking)
    pub global_whitelist: Arc<GlobalWhitelist>,
    /// WAF configuration (OWASP CRS rules)
    pub waf_config: Option<Arc<CompiledWafConfig>>,
    /// Trust system configuration (adaptive WAF thresholds)
    pub trust_config: Option<crate::waf::TrustConfig>,
    /// WebSocket sticky sessions enabled
    pub ws_sticky_enabled: bool,
    /// WebSocket sticky session TTL in seconds (default 300)
    pub ws_sticky_ttl_secs: u64,
    /// HTTP sticky sessions enabled
    pub http_sticky_enabled: bool,
    /// HTTP sticky session TTL in seconds (default 300)
    pub http_sticky_ttl_secs: u64,
}

impl CachedTenant {
    /// Find a matching route for the given host and path
    pub fn find_route(&self, host: &str, path: &str) -> Option<&Route> {
        self.routes.iter().find(|route| route.matches(host, path))
    }
}

/// Tenant cache (lazy-loaded on first request)
///
/// # Lock Hygiene Pattern
///
/// The `get()` method uses a drop-before-remove pattern:
/// ```ignore
/// drop(read_guard);  // Release read lock
/// self.remove(tenant_id);  // Then acquire write lock
/// ```
///
/// This is correct lock hygiene to avoid holding a read lock while acquiring
/// a write lock (which could cause deadlock or priority inversion).
///
/// The "race" between drop and remove is benign:
/// - Worst case: Extra Redis load if another thread inserts between operations
/// - This is rare (only on TTL expiry edge) and causes no data corruption
/// - Alternative (holding read lock while removing) would be worse
pub struct TenantCache {
    /// Map of tenant_id -> cached config
    tenants: Arc<RwLock<HashMap<String, Arc<CachedTenant>>>>,
}

impl TenantCache {
    /// Create a new empty tenant cache
    pub fn new() -> Self {
        Self {
            tenants: Arc::new(RwLock::new(HashMap::new())),
        }
    }

    /// Get a cached tenant if still valid (returns None if not cached OR expired)
    pub fn get(&self, tenant_id: &str, ttl_secs: u64) -> Option<Arc<CachedTenant>> {
        let guard = self.tenants.read();
        if let Some(cached) = guard.get(tenant_id) {
            // TTL of 0 means no expiration
            if ttl_secs == 0 || cached.loaded_at.elapsed().as_secs() < ttl_secs {
                return Some(cached.clone());
            }
            // Expired - remove and return None
            let age = cached.loaded_at.elapsed().as_secs();
            drop(guard);
            debug!(
                "Tenant {} cache expired after {}s (TTL: {}s), will reload",
                tenant_id, age, ttl_secs
            );
            self.remove(tenant_id);
        }
        None
    }

    /// Store a tenant in the cache
    pub fn insert(&self, tenant_id: String, tenant: Arc<CachedTenant>) {
        self.tenants.write().insert(tenant_id, tenant);
    }

    /// Remove a tenant from the cache (for invalidation)
    pub fn remove(&self, tenant_id: &str) {
        self.tenants.write().remove(tenant_id);
    }

    /// Clear all cached tenants
    pub fn clear(&self) {
        self.tenants.write().clear();
    }

    /// Get the number of cached tenants
    #[allow(dead_code)]
    pub fn len(&self) -> usize {
        self.tenants.read().len()
    }

    /// Get all cached tenants (for health sync iteration)
    /// Returns a snapshot of (tenant_id, tenant) pairs
    pub fn get_all(&self) -> Vec<(String, Arc<CachedTenant>)> {
        self.tenants
            .read()
            .iter()
            .map(|(k, v)| (k.clone(), v.clone()))
            .collect()
    }

    /// Remove all entries older than TTL (for background cleanup)
    /// Returns the number of entries evicted
    pub fn cleanup_expired(&self, ttl_secs: u64) -> usize {
        if ttl_secs == 0 {
            return 0; // TTL disabled
        }
        let mut guard = self.tenants.write();
        let before = guard.len();
        guard.retain(|tenant_id, cached| {
            let age = cached.loaded_at.elapsed().as_secs();
            if age >= ttl_secs {
                debug!("Evicting dormant tenant {} (age: {}s)", tenant_id, age);
                false
            } else {
                true
            }
        });
        before - guard.len()
    }
}

impl Default for TenantCache {
    fn default() -> Self {
        Self::new()
    }
}

/// Host pattern for matching
#[derive(Debug, Clone)]
pub enum HostPattern {
    /// Exact match (e.g., "api.example.com")
    Exact(String),
    /// Wildcard match (e.g., "*.example.com" stored as "example.com")
    Wildcard(String),
    /// Match any host
    Any,
}

impl HostPattern {
    /// Parse a host pattern from string
    pub fn parse(pattern: &str) -> Self {
        if pattern == "*" {
            HostPattern::Any
        } else if pattern.starts_with("*.") {
            HostPattern::Wildcard(pattern[2..].to_string())
        } else {
            HostPattern::Exact(pattern.to_lowercase())
        }
    }

    /// Check if a host matches this pattern
    pub fn matches(&self, host: &str) -> bool {
        let host_lower = host.to_lowercase();
        // Remove port if present
        let host_without_port = host_lower.split(':').next().unwrap_or(&host_lower);

        match self {
            HostPattern::Any => true,
            HostPattern::Exact(pattern) => host_without_port == pattern,
            HostPattern::Wildcard(suffix) => {
                // For *.example.com, match foo.example.com but not example.com
                host_without_port.ends_with(suffix)
                    && host_without_port.len() > suffix.len()
                    && host_without_port.as_bytes()[host_without_port.len() - suffix.len() - 1] == b'.'
            }
        }
    }
}

/// A single route
#[derive(Debug)]
pub struct Route {
    pub id: String,
    pub tenant_id: String,
    pub host_pattern: HostPattern,
    pub path_prefix: String,
    pub load_balancer: Arc<LoadBalancer>,
    pub priority: i32,
    pub enabled: bool,
}

impl Route {
    /// Check if this route matches the given host and path
    pub fn matches(&self, host: &str, path: &str) -> bool {
        self.enabled && self.host_pattern.matches(host) && path.starts_with(&self.path_prefix)
    }
}

/// Upstream config from Redis JSON
#[derive(Debug, Clone, Deserialize)]
struct RedisUpstreamConfig {
    url: String,
    #[serde(default = "default_weight")]
    weight: u32,
}

fn default_weight() -> u32 {
    1
}

/// Route data from Redis JSON
#[derive(Debug, Clone, Deserialize)]
struct RedisRouteData {
    host: String,
    path_prefix: String,
    /// Single upstream (backward compatible)
    #[serde(default)]
    upstream: Option<String>,
    /// Multiple upstreams for load balancing
    #[serde(default)]
    upstreams: Option<Vec<RedisUpstreamConfig>>,
    #[serde(default)]
    priority: i32,
    #[serde(default = "default_enabled")]
    enabled: bool,
    /// Health check endpoint path
    #[serde(default)]
    health_check_path: Option<String>,
    /// Health check interval override
    #[serde(default)]
    health_check_interval: Option<u64>,
}

impl RedisRouteData {
    /// Get upstreams (handles backward compatibility)
    fn get_upstreams(&self) -> Vec<UpstreamConfig> {
        if let Some(ref upstreams) = self.upstreams {
            upstreams
                .iter()
                .map(|u| UpstreamConfig {
                    url: u.url.clone(),
                    weight: u.weight,
                })
                .collect()
        } else if let Some(ref upstream) = self.upstream {
            vec![UpstreamConfig {
                url: upstream.clone(),
                weight: 1,
            }]
        } else {
            vec![]
        }
    }
}

fn default_enabled() -> bool {
    true
}

/// Table of all routes
#[derive(Debug)]
pub struct RouteTable {
    /// All routes sorted by priority (highest first)
    routes: Vec<Route>,
}

impl RouteTable {
    /// Create a route table from config file routes
    pub fn from_config(config: &Config) -> Self {
        let tenant_id = &config.tenant.id;
        let lb_config = &config.loadbalancer;

        let mut routes: Vec<Route> = config
            .routes
            .iter()
            .enumerate()
            .map(|(idx, route)| {
                let upstreams = route.get_upstreams();
                let load_balancer = Arc::new(LoadBalancer::new(
                    upstreams,
                    lb_config,
                    route.health_check_path.clone(),
                    route.health_check_interval,
                ));

                Route {
                    id: format!("config-{}", idx),
                    tenant_id: tenant_id.clone(),
                    host_pattern: HostPattern::parse(&route.host),
                    path_prefix: route.path_prefix.clone(),
                    load_balancer,
                    priority: route.priority,
                    enabled: true,
                }
            })
            .collect();

        // Sort by priority (highest first)
        routes.sort_by(|a, b| b.priority.cmp(&a.priority));

        Self { routes }
    }

    /// Find a matching route for the given host and path
    pub fn find_route(&self, host: &str, path: &str) -> Option<&Route> {
        self.routes.iter().find(|route| route.matches(host, path))
    }

    /// Get all load balancers (for health checker registration)
    pub fn load_balancers(&self) -> Vec<Arc<LoadBalancer>> {
        self.routes.iter().map(|r| Arc::clone(&r.load_balancer)).collect()
    }
}

/// Dynamic routes manager with Redis integration and domain-first lookup
pub struct DynamicRoutes {
    /// Legacy route table (for backward compatibility during migration)
    routes: Arc<ArcSwap<RouteTable>>,
    /// Domain registry: maps domain -> tenant_id (always in sync)
    domain_registry: DomainRegistry,
    /// Tenant cache: lazy-loaded tenant configurations
    tenant_cache: TenantCache,
    /// Forced tenant ID from config (if tenant.id != "default")
    forced_tenant: Option<String>,
    /// Load balancer config for creating new load balancers
    lb_config: LoadBalancerConfig,
    /// WAF result cache for identical request optimization
    waf_cache: Arc<WafResultCache>,
    /// DoS protection engine (global, shared across all tenants)
    dos_engine: Arc<DosProtectionEngine>,
    /// TLS certificate store for hot-reload (optional)
    cert_store: Option<Arc<crate::tls::CertStore>>,
    /// ACME challenges for certificate requests (optional)
    acme_challenges: Option<Arc<crate::tls::AcmeChallenges>>,
    /// License status for header injection (expired/unlicensed notifications)
    license_status: Arc<LicenseStatusHolder>,
    /// Cached GeoIP database ready status (avoids repeated Redis checks)
    geoip_ready: AtomicBool,
    /// WAF Trust profile cache for adaptive threshold system
    trust_cache: Arc<TrustProfileCache>,
}

impl DynamicRoutes {
    /// Create a new dynamic routes manager
    pub fn new(
        config: &Config,
        cert_store: Option<Arc<crate::tls::CertStore>>,
        acme_challenges: Option<Arc<crate::tls::AcmeChallenges>>,
    ) -> Self {
        let fallback_routes = RouteTable::from_config(config);

        // Check if tenant ID is forced (not "default")
        let forced_tenant = if config.tenant.id != "default" {
            Some(config.tenant.id.clone())
        } else {
            None
        };

        Self {
            routes: Arc::new(ArcSwap::from_pointee(fallback_routes)),
            domain_registry: DomainRegistry::new(),
            tenant_cache: TenantCache::new(),
            forced_tenant,
            lb_config: config.loadbalancer.clone(),
            waf_cache: Arc::new(WafResultCache::new()),
            dos_engine: Arc::new(DosProtectionEngine::new(100_000)), // Max 100K IP limiters
            cert_store,
            acme_challenges,
            license_status: Arc::new(LicenseStatusHolder::new()),
            geoip_ready: AtomicBool::new(false),
            trust_cache: Arc::new(TrustProfileCache::new()),
        }
    }

    /// Get the TLS certificate store (if set)
    pub fn cert_store(&self) -> Option<&Arc<crate::tls::CertStore>> {
        self.cert_store.as_ref()
    }

    /// Load license status from Redis
    pub async fn load_license_status(
        &self,
        state: &SharedState,
    ) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
        self.license_status.load_from_redis(state.client()).await
    }

    /// Get the license header value if it should be injected (expired/unlicensed)
    /// Returns None if no header should be added (trial, active, or within grace period)
    pub fn get_license_header(&self) -> Option<&'static str> {
        self.license_status.get_header_value()
    }

    /// Check if license header should be injected
    pub fn should_inject_license_header(&self) -> bool {
        self.license_status.should_inject_header()
    }

    /// Get the current route table (legacy method for backward compatibility)
    pub fn get_routes(&self) -> Arc<RouteTable> {
        self.routes.load_full()
    }

    /// Check if we're in forced tenant mode
    pub fn is_forced_tenant_mode(&self) -> bool {
        self.forced_tenant.is_some()
    }

    /// Get the forced tenant ID (if any)
    pub fn forced_tenant_id(&self) -> Option<&str> {
        self.forced_tenant.as_deref()
    }

    /// Get the WAF trust profile cache
    ///
    /// Used by the adaptive WAF trust system to look up and update
    /// per-IP trust profiles for dynamic threshold adjustment.
    pub fn trust_cache(&self) -> &Arc<TrustProfileCache> {
        &self.trust_cache
    }

    /// Load domain registry from Redis
    /// This downloads all fh:domain:* keys and builds the domain -> tenant mapping
    pub async fn load_domain_registry(&self, state: &SharedState) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
        let client = state.client();

        // Method 1: Scan for all fh:domain:* keys
        let mut domains: HashMap<String, String> = HashMap::new();
        let mut scanner = client.scan("fh:domain:*", Some(1000), None);

        while let Some(result) = scanner.next().await {
            let mut scan_result = result?;
            let keys = scan_result.take_results().unwrap_or_default();

            for redis_key in keys {
                // Convert RedisKey to String
                let key: String = redis_key.into_string().unwrap_or_default();
                if key.is_empty() {
                    continue;
                }

                // Skip verification timestamps
                if key.ends_with(":verified_at") {
                    continue;
                }

                let domain = key.strip_prefix("fh:domain:").unwrap_or(&key);
                if let Ok(tenant_id) = client.get::<String, _>(&key).await {
                    domains.insert(domain.to_string(), tenant_id);
                }
            }
        }

        info!("Loaded {} domains from Redis", domains.len());
        self.domain_registry.store(domains);
        Ok(())
    }

    /// Load global DoS protection defaults from Redis
    /// These are used as fallback when tenant-specific config is not loaded
    pub async fn load_global_dos_defaults(&self, state: &SharedState) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
        let client = state.client();

        let dos_defaults: HashMap<String, String> = client
            .hgetall("fh:config:dos:defaults")
            .await
            .unwrap_or_default();

        if !dos_defaults.is_empty() {
            let config = DosConfig::from_redis(&dos_defaults);
            info!(
                "Loaded global DoS defaults: mode={:?}, ip_burst={}, tenant_limit={}",
                config.mode, config.ip_burst_limit, config.tenant_limit
            );
            self.dos_engine.set_global_defaults(config);
        } else {
            info!("No global DoS defaults found, using hardcoded defaults");
        }

        Ok(())
    }

    /// Lookup tenant ID by domain (using domain registry)
    pub fn lookup_tenant(&self, host: &str) -> Option<String> {
        // If forced tenant mode, always return the forced tenant
        if let Some(ref tenant_id) = self.forced_tenant {
            return Some(tenant_id.clone());
        }

        // Otherwise, look up in domain registry
        self.domain_registry.lookup(host)
    }

    /// Get tenant config from cache, or lazy-load from Redis if not cached
    pub async fn get_tenant(&self, tenant_id: &str, state: &SharedState) -> Option<Arc<CachedTenant>> {
        // Check cache first (with TTL)
        if let Some(cached) = self.tenant_cache.get(tenant_id, self.lb_config.tenant_cache_ttl_secs) {
            return Some(cached);
        }

        // Lazy load from Redis
        match self.load_tenant_from_redis(tenant_id, state).await {
            Ok(Some(tenant)) => {
                let tenant = Arc::new(tenant);
                self.tenant_cache.insert(tenant_id.to_string(), tenant.clone());
                Some(tenant)
            }
            Ok(None) => {
                // Tenant disabled or not found
                None
            }
            Err(e) => {
                warn!("Failed to load tenant {} from Redis: {}", tenant_id, e);
                None
            }
        }
    }

    /// Load a single tenant's config from Redis
    async fn load_tenant_from_redis(
        &self,
        tenant_id: &str,
        state: &SharedState,
    ) -> Result<Option<CachedTenant>, Box<dyn std::error::Error + Send + Sync>> {
        let client = state.client();

        // Check if tenant is enabled
        let enabled: Option<String> = client
            .get(format!("fh:tenant:{}:enabled", tenant_id))
            .await?;

        if enabled.as_deref() != Some("true") {
            info!("Tenant {} is disabled", tenant_id);
            return Ok(None);
        }

        // Load global config defaults (system-wide)
        let global_defaults: HashMap<String, String> = client
            .hgetall("fh:config:defaults")
            .await
            .unwrap_or_default();

        // Load per-tenant config overrides (if any)
        let tenant_config: HashMap<String, String> = client
            .hgetall(format!("fh:tenant:{}:config", tenant_id))
            .await
            .unwrap_or_default();

        // Merge config with hierarchical resolution:
        // Priority: Tenant Config > Global Defaults > TOML Config
        let config_with_global = self.lb_config.merge_from_redis(&global_defaults);
        let effective_lb_config = config_with_global.merge_from_redis(&tenant_config);

        // Load routes for this tenant
        let routes_hash: HashMap<String, String> = client
            .hgetall(format!("fh:tenant:{}:routes", tenant_id))
            .await?;

        let mut routes: Vec<Route> = Vec::new();

        for (route_id, route_json) in routes_hash {
            match serde_json::from_str::<RedisRouteData>(&route_json) {
                Ok(data) => {
                    let upstreams = data.get_upstreams();
                    if upstreams.is_empty() {
                        warn!(
                            "Route {} for tenant {} has no upstreams, skipping",
                            route_id, tenant_id
                        );
                        continue;
                    }

                    let load_balancer = Arc::new(LoadBalancer::new(
                        upstreams,
                        &effective_lb_config,
                        data.health_check_path.clone(),
                        data.health_check_interval,
                    ));

                    routes.push(Route {
                        id: route_id,
                        tenant_id: tenant_id.to_string(),
                        host_pattern: HostPattern::parse(&data.host),
                        path_prefix: data.path_prefix,
                        load_balancer,
                        priority: data.priority,
                        enabled: data.enabled,
                    });
                }
                Err(e) => {
                    warn!(
                        "Failed to parse route {} for tenant {}: {}",
                        route_id, tenant_id, e
                    );
                }
            }
        }

        // Sort by priority (highest first)
        routes.sort_by(|a, b| b.priority.cmp(&a.priority));

        // Load session blocklist for this tenant
        let blocklist_key = format!("fh:tenant:{}:blocklist", tenant_id);
        let blocked_ips: Vec<String> = client
            .smembers(&blocklist_key)
            .await
            .unwrap_or_default();

        let blocklist = Arc::new(DashSet::new());
        for ip in &blocked_ips {
            blocklist.insert(ip.clone());
        }

        if !blocked_ips.is_empty() {
            info!(
                "Loaded {} session-blocked IPs for tenant {}",
                blocked_ips.len(),
                tenant_id
            );
        }

        // Load permanent blocks for this tenant
        let permanent_key = format!("fh:tenant:{}:blocks:permanent", tenant_id);
        let permanent_ips: Vec<String> = client
            .smembers(&permanent_key)
            .await
            .unwrap_or_default();

        let permanent_blocks = Arc::new(DashSet::new());
        let mut block_rules = BlockRuleSet::new();

        // Load metadata for each permanent block to determine rule type
        for pattern in &permanent_ips {
            let meta_key = format!("fh:tenant:{}:blocks:permanent:meta:{}", tenant_id, pattern);
            let meta: HashMap<String, String> = client
                .hgetall(&meta_key)
                .await
                .unwrap_or_default();

            let reason = meta.get("reason").map(|s| s.as_str()).unwrap_or("Blocked");

            // Add to block rules set (handles type parsing from reason)
            block_rules.add_rule(pattern, reason);

            // Also add to permanent_blocks set for quick IP lookup
            permanent_blocks.insert(pattern.clone());
        }

        if !permanent_ips.is_empty() {
            let stats = block_rules.stats();
            info!(
                "Loaded {} permanent block rules for tenant {}: {:?}",
                permanent_ips.len(),
                tenant_id,
                stats
            );
        }

        // Load bot protection configuration
        let bot_protection = self.load_bot_protection(client, tenant_id).await;

        // Load global whitelist (bypasses ALL blocking)
        let global_whitelist = self.load_global_whitelist(client, tenant_id).await;

        // Load WAF configuration (OWASP CRS rules)
        let waf_config = match waf::load_waf_config(client, tenant_id).await {
            Ok(Some(config)) => {
                info!(
                    "Loaded WAF config for tenant {}: {} phase1 rules, {} phase2 rules, mode={:?}",
                    tenant_id,
                    config.phase1_rules.len(),
                    config.phase2_rules.len(),
                    config.mode
                );
                Some(Arc::new(config))
            }
            Ok(None) => None,
            Err(e) => {
                warn!("Failed to load WAF config for tenant {}: {}", tenant_id, e);
                None
            }
        };

        // Load DoS protection configuration
        let dos_config_map: HashMap<String, String> = client
            .hgetall(format!("fh:tenant:{}:dos:config", tenant_id))
            .await
            .unwrap_or_default();

        if !dos_config_map.is_empty() {
            let dos_config = DosConfig::from_redis(&dos_config_map);
            info!(
                "Loaded DoS config for tenant {}: mode={:?}, ip_burst={}, tenant_limit={}",
                tenant_id, dos_config.mode, dos_config.ip_burst_limit, dos_config.tenant_limit
            );
            self.dos_engine.set_config(tenant_id, dos_config);
        }

        // Load Trust system configuration (adaptive WAF thresholds)
        let trust_config_map: HashMap<String, String> = client
            .hgetall(format!("fh:tenant:{}:trust:config", tenant_id))
            .await
            .unwrap_or_default();

        let trust_config = if !trust_config_map.is_empty() {
            let config = crate::waf::TrustConfig::from_redis(&trust_config_map);
            if config.enabled {
                debug!(
                    "Loaded Trust config for tenant {}: adjustments=[{},{},{},{}], promote_threshold={}",
                    tenant_id,
                    config.level_0_adjustment,
                    config.level_1_adjustment,
                    config.level_2_adjustment,
                    config.level_3_adjustment,
                    config.promote_threshold
                );
            }
            Some(config)
        } else {
            // Use defaults if no config in Redis
            Some(crate::waf::TrustConfig::default())
        };

        // Parse WebSocket sticky session config from tenant config
        let ws_sticky_enabled = tenant_config
            .get("ws_sticky_enabled")
            .map(|v| v == "true")
            .unwrap_or(false);
        let ws_sticky_ttl_secs = tenant_config
            .get("ws_sticky_ttl_seconds")
            .and_then(|v| v.parse::<u64>().ok())
            .unwrap_or(300); // Default 5 minutes

        if ws_sticky_enabled {
            info!(
                "WebSocket sticky sessions enabled for tenant {} (ttl: {}s)",
                tenant_id, ws_sticky_ttl_secs
            );
        }

        // Parse HTTP sticky session config from tenant config
        let http_sticky_enabled = tenant_config
            .get("http_sticky_enabled")
            .map(|v| v == "true")
            .unwrap_or(false);
        let http_sticky_ttl_secs = tenant_config
            .get("http_sticky_ttl_seconds")
            .and_then(|v| v.parse::<u64>().ok())
            .unwrap_or(300); // Default 5 minutes

        if http_sticky_enabled {
            info!(
                "HTTP sticky sessions enabled for tenant {} (ttl: {}s)",
                tenant_id, http_sticky_ttl_secs
            );
        }

        info!("Lazy-loaded {} routes for tenant {}", routes.len(), tenant_id);

        Ok(Some(CachedTenant {
            routes,
            lb_config: effective_lb_config,
            enabled: true,
            loaded_at: Instant::now(),
            blocklist,
            permanent_blocks,
            block_rules: Arc::new(RwLock::new(block_rules)),
            bot_protection,
            global_whitelist,
            waf_config,
            trust_config,
            ws_sticky_enabled,
            ws_sticky_ttl_secs,
            http_sticky_enabled,
            http_sticky_ttl_secs,
        }))
    }

    /// Load bot protection configuration for a tenant
    async fn load_bot_protection(
        &self,
        client: &RedisClient,
        tenant_id: &str,
    ) -> Option<Arc<BotProtectionConfig>> {
        // Get enabled categories for this tenant
        let enabled_categories: Vec<String> = client
            .smembers(format!("fh:tenant:{}:bot_protection:categories", tenant_id))
            .await
            .unwrap_or_default();

        if enabled_categories.is_empty() {
            return None;
        }

        let mut config = BotProtectionConfig::new();

        // Load signature definitions for each enabled category
        for cat_id in &enabled_categories {
            let sig_key = format!("fh:bot_signatures:{}", cat_id);
            let sig_data: HashMap<String, String> = client
                .hgetall(&sig_key)
                .await
                .unwrap_or_default();

            if sig_data.is_empty() {
                warn!(
                    "Bot category '{}' enabled for tenant {} but no signatures found",
                    cat_id, tenant_id
                );
                continue;
            }

            if let Some(category) = BotCategory::from_redis(cat_id, sig_data) {
                config.add_category(category);
            }
        }

        // Load whitelist entries
        let whitelist_entries: Vec<String> = client
            .smembers(format!("fh:tenant:{}:bot_protection:whitelist", tenant_id))
            .await
            .unwrap_or_default();

        for entry_str in &whitelist_entries {
            if let Some(entry) = WhitelistEntry::parse(entry_str) {
                config.add_whitelist(entry);
            }
        }

        if !config.is_empty() {
            let stats = config.stats();
            info!(
                "Loaded bot protection for tenant {}: {} categories, {:?}",
                tenant_id,
                enabled_categories.len(),
                stats
            );
            Some(Arc::new(config))
        } else {
            None
        }
    }

    /// Load global whitelist for a tenant (bypasses ALL blocking)
    async fn load_global_whitelist(
        &self,
        client: &RedisClient,
        tenant_id: &str,
    ) -> Arc<GlobalWhitelist> {
        let entries: Vec<String> = client
            .smembers(format!("fh:tenant:{}:whitelist", tenant_id))
            .await
            .unwrap_or_default();

        let whitelist = GlobalWhitelist::from_entries(entries);

        if !whitelist.is_empty() {
            info!(
                "Loaded global whitelist for tenant {}: {} IPs, {} CIDR ranges",
                tenant_id,
                whitelist.ip_count(),
                whitelist.cidr_count()
            );
        }

        Arc::new(whitelist)
    }

    /// Domain-first route lookup: find route for request
    /// 1. Look up tenant by domain
    /// 2. Get tenant config (lazy-load if needed)
    /// 3. Find matching route within tenant
    pub async fn find_route_for_request(
        &self,
        host: &str,
        path: &str,
        state: Option<&SharedState>,
    ) -> RouteResult {
        // Step 1: Look up tenant by domain
        let tenant_id = match self.lookup_tenant(host) {
            Some(id) => id,
            None => {
                // If domain registry is empty and we have fallback routes, use legacy lookup
                if self.domain_registry.is_empty() {
                    // Fall back to legacy route table
                    let routes = self.routes.load_full();
                    if let Some(route) = routes.find_route(host, path) {
                        return RouteResult::Found(
                            Arc::new(Route {
                                id: route.id.clone(),
                                tenant_id: route.tenant_id.clone(),
                                host_pattern: route.host_pattern.clone(),
                                path_prefix: route.path_prefix.clone(),
                                load_balancer: route.load_balancer.clone(),
                                priority: route.priority,
                                enabled: route.enabled,
                            }),
                            route.tenant_id.clone(),
                        );
                    }
                }
                return RouteResult::UnknownDomain;
            }
        };

        // Step 2: Get tenant config (lazy-load if needed)
        let tenant = match state {
            Some(state) => self.get_tenant(&tenant_id, state).await,
            None => self.tenant_cache.get(&tenant_id, 0),
        };

        let tenant = match tenant {
            Some(t) => t,
            None => {
                // Tenant not found or disabled - check if it's in our fallback config
                if self.forced_tenant.as_deref() == Some(&tenant_id) {
                    // Forced tenant mode - use config file routes
                    let routes = self.routes.load_full();
                    if let Some(route) = routes.find_route(host, path) {
                        return RouteResult::Found(
                            Arc::new(Route {
                                id: route.id.clone(),
                                tenant_id: route.tenant_id.clone(),
                                host_pattern: route.host_pattern.clone(),
                                path_prefix: route.path_prefix.clone(),
                                load_balancer: route.load_balancer.clone(),
                                priority: route.priority,
                                enabled: route.enabled,
                            }),
                            route.tenant_id.clone(),
                        );
                    }
                }
                return RouteResult::TenantDisabled;
            }
        };

        // Check if tenant is enabled
        if !tenant.enabled {
            return RouteResult::TenantDisabled;
        }

        // Step 3: Find matching route within tenant
        match tenant.find_route(host, path) {
            Some(route) => RouteResult::Found(
                Arc::new(Route {
                    id: route.id.clone(),
                    tenant_id: route.tenant_id.clone(),
                    host_pattern: route.host_pattern.clone(),
                    path_prefix: route.path_prefix.clone(),
                    load_balancer: route.load_balancer.clone(),
                    priority: route.priority,
                    enabled: route.enabled,
                }),
                tenant_id,
            ),
            None => RouteResult::NoMatchingRoute,
        }
    }

    /// Invalidate a tenant's cache entry (called on pub/sub update)
    pub fn invalidate_tenant(&self, tenant_id: &str) {
        self.tenant_cache.remove(tenant_id);
        // Also invalidate WAF cache for this tenant (via generation counter)
        self.waf_cache.invalidate_tenant(tenant_id);
        info!("Invalidated cache for tenant {}", tenant_id);
    }

    /// Clear all tenant caches (called on reload_all)
    pub fn clear_tenant_cache(&self) {
        self.tenant_cache.clear();
        // Also clear WAF cache completely
        self.waf_cache.invalidate_all();
        info!("Cleared all tenant caches");
    }

    /// Check if an IP is whitelisted for a tenant (fast path - memory only)
    /// Whitelisted IPs bypass ALL blocking (session, permanent, bot protection)
    /// Returns true if whitelisted, false otherwise
    pub fn is_ip_whitelisted(&self, tenant_id: &str, ip: &str) -> bool {
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            return tenant.global_whitelist.is_whitelisted(ip);
        }
        false
    }

    /// Check if an IP is blocked for a tenant (fast path - memory only)
    /// Checks session blocklist, permanent blocks, and CIDR ranges
    /// Returns Some(reason) if blocked, None if allowed
    pub fn is_ip_blocked(&self, tenant_id: &str, ip: &str) -> Option<String> {
        // Check memory cache (O(1) DashSet lookup)
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            // Check session blocklist first (most likely to have recent blocks)
            if tenant.blocklist.contains(ip) {
                return Some("Session block".to_string());
            }

            // Check compiled block rules (includes exact IPs and CIDR ranges)
            let rules = tenant.block_rules.read();
            if let Some(reason) = rules.check_ip(ip) {
                return Some(reason);
            }
        }

        // If tenant not loaded, no blocklist to check
        None
    }

    /// Check if User-Agent is blocked for a tenant
    /// Returns Some(reason) if blocked, None if allowed
    pub fn is_ua_blocked(&self, tenant_id: &str, user_agent: &str) -> Option<String> {
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            let rules = tenant.block_rules.read();
            return rules.check_user_agent(user_agent);
        }
        None
    }

    /// Check if request headers match any header block rules
    /// Returns Some(reason) if blocked, None if allowed
    pub fn are_headers_blocked(&self, tenant_id: &str, headers: &[(String, String)]) -> Option<String> {
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            let rules = tenant.block_rules.read();
            return rules.check_headers(headers);
        }
        None
    }

    /// Comprehensive block check: IP, User-Agent, headers, and GeoIP
    /// Returns Some(reason) if blocked, None if allowed
    pub fn check_all_blocks(
        &self,
        tenant_id: &str,
        ip: &str,
        user_agent: &str,
        headers: &[(String, String)],
        country_code: Option<&str>,
        asn: Option<&str>,
    ) -> Option<String> {
        // 1. Check IP blocks (session + permanent + CIDR)
        if let Some(reason) = self.is_ip_blocked(tenant_id, ip) {
            return Some(reason);
        }

        // 2. Check User-Agent patterns
        if let Some(reason) = self.is_ua_blocked(tenant_id, user_agent) {
            return Some(reason);
        }

        // 3. Check header rules
        if let Some(reason) = self.are_headers_blocked(tenant_id, headers) {
            return Some(reason);
        }

        // 4. Check geo rules (Country/ASN)
        if let Some(reason) = self.is_geo_blocked(tenant_id, country_code, asn) {
            return Some(reason);
        }

        None
    }

    /// Check if Country/ASN is blocked for a tenant
    /// Returns Some(reason) if blocked, None if allowed
    pub fn is_geo_blocked(
        &self,
        tenant_id: &str,
        country_code: Option<&str>,
        asn: Option<&str>,
    ) -> Option<String> {
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            let rules = tenant.block_rules.read();
            let (country_reason, asn_reason) = rules.check_geo(country_code, asn);
            // Return first match (country takes precedence)
            return country_reason.or(asn_reason);
        }
        None
    }

    /// Check if a tenant has any geo-based block rules
    /// This is used to decide whether to perform a GeoIP lookup
    pub fn has_geo_rules(&self, tenant_id: &str) -> bool {
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            let rules = tenant.block_rules.read();
            return rules.has_geo_rules();
        }
        false
    }

    /// Check if GeoIP database is ready (with caching)
    ///
    /// Returns true if GeoIP is ready for lookups. The result is cached
    /// once GeoIP becomes ready to avoid repeated Redis checks.
    pub async fn is_geoip_ready(&self, state: &SharedState) -> bool {
        // Fast path: already cached as ready
        if self.geoip_ready.load(Ordering::Relaxed) {
            return true;
        }

        // Check Redis and cache if ready
        let ready = geo::is_geoip_ready(state.client()).await;
        if ready {
            self.geoip_ready.store(true, Ordering::Relaxed);
            info!("GeoIP database is ready - caching status");
        }
        ready
    }

    /// Check request against bot protection rules
    /// Returns Some((category, reason)) if blocked, None if allowed or whitelisted
    pub fn check_bot_protection(
        &self,
        tenant_id: &str,
        method: &str,
        path: &str,
        user_agent: &str,
        headers: &[(String, String)],
        client_ip: &str,
    ) -> Option<(String, String)> {
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            if let Some(ref bot_config) = tenant.bot_protection {
                match bot_config.check_request(method, path, user_agent, headers, client_ip) {
                    BotCheckResult::Blocked { category, reason } => {
                        return Some((category, reason));
                    }
                    BotCheckResult::Whitelisted { .. } | BotCheckResult::Allowed => {
                        return None;
                    }
                }
            }
        }
        None
    }

    /// Check if a tenant has bot protection enabled
    pub fn has_bot_protection(&self, tenant_id: &str) -> bool {
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            return tenant.bot_protection.is_some();
        }
        false
    }

    /// Get WAF config for a tenant (if enabled)
    pub fn get_waf_config(&self, tenant_id: &str) -> Option<Arc<CompiledWafConfig>> {
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            return tenant.waf_config.clone();
        }
        None
    }

    /// Check if a tenant has WAF enabled
    pub fn has_waf(&self, tenant_id: &str) -> bool {
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            return tenant.waf_config.is_some();
        }
        false
    }

    /// Get Trust config for a tenant (adaptive WAF thresholds)
    ///
    /// Returns the tenant's TrustConfig for calculating adaptive WAF thresholds.
    /// Falls back to default config if not configured.
    pub fn get_trust_config(&self, tenant_id: &str) -> Option<crate::waf::TrustConfig> {
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            return tenant.trust_config.clone();
        }
        None
    }

    /// Get WebSocket sticky session config for a tenant
    ///
    /// Returns (enabled, ttl_secs) tuple. Default is (false, 300).
    pub fn get_ws_sticky_config(&self, tenant_id: &str) -> (bool, u64) {
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            return (tenant.ws_sticky_enabled, tenant.ws_sticky_ttl_secs);
        }
        (false, 300)
    }

    /// Get HTTP sticky session config for a tenant
    ///
    /// Returns (enabled, ttl_secs) tuple. Default is (false, 300).
    pub fn get_http_sticky_config(&self, tenant_id: &str) -> (bool, u64) {
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            return (tenant.http_sticky_enabled, tenant.http_sticky_ttl_secs);
        }
        (false, 300)
    }

    /// Get the shared WAF result cache
    pub fn waf_cache(&self) -> &WafResultCache {
        &self.waf_cache
    }

    /// Get the DoS protection engine
    pub fn dos_engine(&self) -> &Arc<DosProtectionEngine> {
        &self.dos_engine
    }

    /// Check DoS protection for a request (TIER 0.5)
    ///
    /// Returns a DosDecision indicating whether to Allow, Throttle, or Block.
    pub fn check_dos(
        &self,
        tenant_id: &str,
        client_ip: &str,
        user_agent: &str,
        headers: &[(String, String)],
        path: &str,
    ) -> DosDecision {
        self.dos_engine.check(tenant_id, client_ip, user_agent, headers, path)
    }

    /// Add an IP to the in-memory blocklist for a tenant
    pub fn add_to_blocklist(&self, tenant_id: &str, ip: &str) {
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            tenant.blocklist.insert(ip.to_string());
            info!("Added {} to blocklist for tenant {}", ip, tenant_id);
        }
    }

    /// Remove an IP from the in-memory blocklist for a tenant
    pub fn remove_from_blocklist(&self, tenant_id: &str, ip: &str) {
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            tenant.blocklist.remove(ip);
            info!("Removed {} from blocklist for tenant {}", ip, tenant_id);
        }
    }

    /// Add a block rule for a tenant (permanent blocks with advanced matching)
    /// The reason field determines the rule type: "[CIDR]", "[User-Agent]", "[Header]", etc.
    pub fn add_to_permanent_blocks(&self, tenant_id: &str, pattern: &str, reason: Option<&str>) {
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            let reason_str = reason.unwrap_or("Blocked");

            // Add to permanent blocks set for IP-based rules
            if !reason_str.starts_with("[User-Agent]") && !reason_str.starts_with("[Header]") {
                tenant.permanent_blocks.insert(pattern.to_string());
            }

            // Add to compiled rules
            let mut rules = tenant.block_rules.write();
            rules.add_rule(pattern, reason_str);

            info!(
                "Added block rule for tenant {}: pattern={}, reason={}",
                tenant_id, pattern, reason_str
            );
        }
    }

    /// Remove a block rule from a tenant
    /// For advanced rules (CIDR, UA patterns, headers), this requires cache invalidation
    pub fn remove_from_permanent_blocks(&self, tenant_id: &str, pattern: &str, reason: Option<&str>) {
        if let Some(tenant) = self.tenant_cache.get(tenant_id, 0) {
            let reason_str = reason.unwrap_or("");

            // Remove from permanent blocks set
            tenant.permanent_blocks.remove(pattern);

            // For exact IP blocks, also remove from the compiled rules
            let rules = tenant.block_rules.write();
            rules.exact_ips.remove(pattern);

            // For complex rules (CIDR, patterns), we need to invalidate and reload
            // This is because we store them in Vecs and can't efficiently remove
            if reason_str.starts_with("[CIDR]") ||
               reason_str.starts_with("[User-Agent]") ||
               reason_str.starts_with("[Header]") ||
               reason_str.starts_with("[Country]") ||
               reason_str.starts_with("[ASN]") {
                // Drop the write lock before invalidating
                drop(rules);
                // Invalidate cache - will reload all rules on next request
                self.invalidate_tenant(tenant_id);
                info!(
                    "Removed complex block rule for tenant {}, cache invalidated: pattern={}",
                    tenant_id, pattern
                );
                return;
            }

            info!(
                "Removed {} from permanent blocks for tenant {}",
                pattern, tenant_id
            );
        }
    }

    /// Start the pub/sub subscription for route updates
    pub async fn start_subscription(
        self: Arc<Self>,
        state: SharedState,
        channel: String,
    ) {
        let routes = self.clone();

        tokio::spawn(async move {
            loop {
                if let Err(e) = routes.subscribe_loop(&state, &channel).await {
                    error!("Pub/sub subscription error: {}", e);
                    state.set_disconnected();
                }

                // Wait before reconnecting
                warn!("Pub/sub disconnected, reconnecting in 5 seconds...");
                tokio::time::sleep(Duration::from_secs(5)).await;
            }
        });
    }

    /// Internal subscription loop
    async fn subscribe_loop(
        &self,
        state: &SharedState,
        channel: &str,
    ) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
        // Create a new subscriber client using the same connection config
        let config = RedisConfig::from_url(state.connection_string())?;
        let subscriber = SubscriberClient::new(config, None, None, None);

        subscriber.connect();
        subscriber.wait_for_connect().await?;

        info!("Subscribing to route updates on channel: {}", channel);
        subscriber.subscribe(channel).await?;

        let mut message_stream = subscriber.message_rx();

        while let Ok(message) = message_stream.recv().await {
            if let Some(payload) = message.value.as_str() {
                self.handle_update_message(state, &payload).await;
            }
        }

        Ok(())
    }

    /// Handle a route update message
    async fn handle_update_message(&self, state: &SharedState, payload: &str) {
        #[derive(Deserialize)]
        struct UpdateMessage {
            action: String,
            tenant_id: Option<String>,
            domain: Option<String>,
            ip: Option<String>,
            reason: Option<String>,
            duration_secs: Option<u64>,
            upstream_url: Option<String>,
            ip_hash: Option<String>,
        }

        match serde_json::from_str::<UpdateMessage>(payload) {
            Ok(msg) => {
                info!("Received route update: action={}", msg.action);

                match msg.action.as_str() {
                    // Domain registry updates (immediate)
                    "domain_added" => {
                        if let (Some(domain), Some(tenant_id)) = (&msg.domain, &msg.tenant_id) {
                            self.domain_registry.insert(domain.clone(), tenant_id.clone());
                            info!("Added domain {} -> tenant {}", domain, tenant_id);
                        }
                    }
                    "domain_removed" => {
                        if let Some(domain) = &msg.domain {
                            self.domain_registry.remove(domain);
                            info!("Removed domain {}", domain);
                        }
                    }
                    "domain_changed" => {
                        if let (Some(domain), Some(tenant_id)) = (&msg.domain, &msg.tenant_id) {
                            self.domain_registry.insert(domain.clone(), tenant_id.clone());
                            info!("Changed domain {} -> tenant {}", domain, tenant_id);
                        }
                    }

                    // Tenant cache invalidation (lazy reload on next request)
                    "tenant_updated" => {
                        if let Some(tenant_id) = &msg.tenant_id {
                            self.invalidate_tenant(tenant_id);
                        }
                    }
                    "tenant_removed" => {
                        if let Some(tenant_id) = &msg.tenant_id {
                            self.invalidate_tenant(tenant_id);
                            info!("Removed tenant {}", tenant_id);
                        }
                    }

                    // Reload tenant (invalidates cache, will be lazy-loaded on next request)
                    "reload" => {
                        if let Some(tenant_id) = &msg.tenant_id {
                            self.invalidate_tenant(tenant_id);
                        }
                    }

                    // Full reload: reload domain registry + clear tenant cache
                    "reload_all" => {
                        // Reload domain registry
                        if let Err(e) = self.load_domain_registry(state).await {
                            error!("Failed to reload domain registry: {}", e);
                        }
                        // Clear tenant cache (routes will be lazy-loaded on next request)
                        self.clear_tenant_cache();
                    }

                    // Global DoS defaults updated (hot-reload)
                    "dos_defaults_updated" => {
                        info!("Reloading global DoS defaults");
                        if let Err(e) = self.load_global_dos_defaults(state).await {
                            error!("Failed to reload global DoS defaults: {}", e);
                        }
                    }

                    // IP blocklist updates (session blocks - immediate, in-memory only)
                    "ip_blocked" => {
                        if let (Some(tenant_id), Some(ip)) = (&msg.tenant_id, &msg.ip) {
                            self.add_to_blocklist(tenant_id, ip);
                        }
                    }
                    "ip_unblocked" => {
                        if let (Some(tenant_id), Some(ip)) = (&msg.tenant_id, &msg.ip) {
                            self.remove_from_blocklist(tenant_id, ip);
                        }
                    }

                    // Permanent block updates (immediate, in-memory only)
                    // Reason field determines rule type: "[CIDR]", "[User-Agent]", "[Header]", etc.
                    "permanent_block_added" => {
                        if let (Some(tenant_id), Some(pattern)) = (&msg.tenant_id, &msg.ip) {
                            self.add_to_permanent_blocks(
                                tenant_id,
                                pattern,
                                msg.reason.as_deref(),
                            );
                        }
                    }
                    "permanent_block_removed" => {
                        if let (Some(tenant_id), Some(pattern)) = (&msg.tenant_id, &msg.ip) {
                            self.remove_from_permanent_blocks(
                                tenant_id,
                                pattern,
                                msg.reason.as_deref(),
                            );
                        }
                    }

                    // Global whitelist updates (invalidate tenant cache to reload)
                    "whitelist_added" | "whitelist_removed" => {
                        if let Some(tenant_id) = &msg.tenant_id {
                            self.invalidate_tenant(tenant_id);
                            info!("Whitelist updated for tenant {}, cache invalidated", tenant_id);
                        }
                    }

                    // WAF/CRS config updates
                    "crs_rules_reloaded" => {
                        // Global CRS rules changed - clear all tenant caches
                        self.clear_tenant_cache();
                        info!("CRS rules reloaded, all tenant caches invalidated");
                    }
                    "crs_config_updated" => {
                        // Tenant-specific CRS config changed - invalidate that tenant
                        if let Some(tenant_id) = &msg.tenant_id {
                            self.invalidate_tenant(tenant_id);
                            info!("CRS config updated for tenant {}, cache invalidated", tenant_id);
                        }
                    }

                    // TLS certificate updates (hot-reload)
                    "tls_updated" | "tls_cert_updated" => {
                        if let Some(domain) = &msg.domain {
                            if let Some(cert_store) = &self.cert_store {
                                info!("Reloading TLS certificate for domain {}", domain);
                                if let Err(e) = cert_store.load_domain_cert(state.client(), domain).await {
                                    error!("Failed to reload TLS certificate for {}: {}", domain, e);
                                }
                            } else {
                                warn!("TLS update received but no cert store configured");
                            }
                        }
                    }
                    "tls_removed" => {
                        if let Some(domain) = &msg.domain {
                            if let Some(cert_store) = &self.cert_store {
                                cert_store.remove(domain);
                                info!("Removed TLS certificate for domain {}", domain);
                            }
                        }
                    }
                    "tls_acme_request" | "tls_renew_request" => {
                        if let Some(domain) = &msg.domain {
                            if let (Some(cert_store), Some(acme_challenges)) = (&self.cert_store, &self.acme_challenges) {
                                info!("Processing ACME certificate request for domain {}", domain);

                                // Read ACME config from Redis
                                let email_key = crate::tls::DomainTlsConfig::redis_key_acme_email(domain);
                                let staging_key = crate::tls::DomainTlsConfig::redis_key_acme_staging(domain);

                                let email: Result<Option<String>, _> = state.client().get(&email_key).await;
                                let staging: Result<Option<String>, _> = state.client().get(&staging_key).await;

                                if let Ok(Some(email)) = email {
                                    let is_staging = matches!(staging, Ok(Some(ref s)) if s == "true");

                                    // Spawn async task to handle certificate request
                                    let domain = domain.clone();
                                    let redis = state.client().clone();
                                    let cert_store = cert_store.clone();
                                    let acme_challenges = acme_challenges.clone();

                                    tokio::spawn(async move {
                                        match crate::tls::request_certificate_now(
                                            &redis,
                                            &cert_store,
                                            &acme_challenges,
                                            &domain,
                                            &email,
                                            is_staging,
                                        ).await {
                                            Ok(()) => {
                                                info!("ACME certificate obtained for {}", domain);
                                            }
                                            Err(e) => {
                                                error!("Failed to obtain ACME certificate for {}: {}", domain, e);
                                            }
                                        }
                                    });
                                } else {
                                    error!("ACME request for {} but no email configured", domain);
                                }
                            } else {
                                warn!("ACME request received but ACME not configured");
                            }
                        }
                    }

                    // DoS protection config updates
                    "dos_config_updated" => {
                        if let Some(tenant_id) = &msg.tenant_id {
                            // Tenant-specific DoS config changed - invalidate that tenant's DoS config
                            self.dos_engine.invalidate_config(tenant_id);
                            self.invalidate_tenant(tenant_id);
                            info!("DoS config updated for tenant {}, config invalidated", tenant_id);
                        } else {
                            // Global DoS defaults changed - reload from Redis and clear all state
                            info!("Reloading global DoS defaults and clearing rate limit state");
                            self.dos_engine.clear_all_rate_limits();
                            if let Err(e) = self.load_global_dos_defaults(&state).await {
                                error!("Failed to reload global DoS defaults: {}", e);
                            }
                        }
                    }
                    "dos_ip_blocked" => {
                        // IP manually blocked - add to in-memory block list
                        if let (Some(tenant_id), Some(ip)) = (&msg.tenant_id, &msg.ip) {
                            let reason = msg.reason.as_deref().unwrap_or("Manual block");
                            let duration = msg.duration_secs.unwrap_or(3600);
                            self.dos_engine.block_ip(tenant_id, ip, reason, duration);
                            info!("DoS: Blocked IP {} for tenant {} ({}s)", ip, tenant_id, duration);
                        }
                    }
                    "dos_ip_unblocked" => {
                        // IP manually unblocked - remove from in-memory block list
                        if let (Some(tenant_id), Some(ip)) = (&msg.tenant_id, &msg.ip) {
                            self.dos_engine.unblock_ip(tenant_id, ip);
                            info!("DoS: Unblocked IP {} for tenant {}", ip, tenant_id);
                        }
                    }

                    // License status updates (for header injection)
                    "license_updated" => {
                        info!("Reloading license status");
                        if let Err(e) = self.license_status.load_from_redis(state.client()).await {
                            error!("Failed to reload license status: {}", e);
                        }
                    }

                    // WebSocket sticky session cleanup (when upstream becomes unhealthy)
                    "upstream_unhealthy" => {
                        if let (Some(tenant_id), Some(upstream_url)) =
                            (&msg.tenant_id, &msg.upstream_url)
                        {
                            // Clear WebSocket sticky sessions
                            state.clear_sticky_for_upstream(tenant_id, upstream_url).await;
                            // Clear HTTP sticky sessions
                            state.clear_http_sticky_for_upstream(tenant_id, upstream_url).await;
                            info!(
                                "Cleared sticky sessions (WS + HTTP) for unhealthy upstream: {} (tenant: {})",
                                upstream_url, tenant_id
                            );
                        }
                    }

                    // Changes to data held in the tenant cache: reload on next request
                    "route_created" | "route_updated" | "route_deleted" | "route_toggled"
                    | "routes_reordered" | "bot_config_updated" | "bot_protection_updated"
                    | "bot_category_toggled" | "auto_block_config_updated"
                    | "crs_auto_block_config_updated" | "trust_config_updated"
                    | "blocklist_updated" => {
                        if let Some(tenant_id) = &msg.tenant_id {
                            self.invalidate_tenant(tenant_id);
                        }
                    }

                    // Trust changed in Redis: drop the local copy so it is reloaded
                    "trust_level_set" | "trust_profile_reset" => {
                        let hash = msg.ip_hash.as_deref().and_then(|h| u64::from_str_radix(h, 16).ok());
                        if let (Some(tenant_id), Some(hash)) = (&msg.tenant_id, hash) {
                            self.trust_cache.forget(tenant_id, hash);
                        }
                    }

                    "dos_counters_reset" => {
                        if let Some(tenant_id) = &msg.tenant_id {
                            self.dos_engine.reset_counters(tenant_id);
                        }
                    }

                    // Counters that live only in Redis: nothing cached here
                    "bot_counts_reset" | "crs_block_counts_reset" => {}

                    _ => {
                        warn!("Unknown action: {}", msg.action);
                    }
                }
            }
            Err(e) => {
                warn!("Failed to parse update message: {}", e);
            }
        }
    }

    /// Start health monitor for reconnection
    pub async fn start_health_monitor(self: Arc<Self>, state: SharedState) {
        tokio::spawn(async move {
            let mut backoff = Duration::from_secs(1);
            let max_backoff = Duration::from_secs(30);

            loop {
                tokio::time::sleep(Duration::from_secs(5)).await;

                if !state.is_connected() {
                    info!("Redis disconnected, attempting to reconnect...");

                    // Reload domain registry, DoS defaults, and license status - routes will be lazy-loaded on next request
                    match self.load_domain_registry(&state).await {
                        Ok(_) => {
                            info!("Successfully reconnected to Redis");
                            // Clear tenant cache so routes are refreshed on next request
                            self.clear_tenant_cache();
                            // Reload global DoS defaults
                            if let Err(e) = self.load_global_dos_defaults(&state).await {
                                warn!("Failed to reload global DoS defaults: {}", e);
                            }
                            // Reload license status
                            if let Err(e) = self.license_status.load_from_redis(state.client()).await {
                                warn!("Failed to reload license status: {}", e);
                            }
                            state.set_connected();
                            backoff = Duration::from_secs(1);
                        }
                        Err(e) => {
                            warn!(
                                "Failed to reconnect to Redis: {}. Retrying in {:?}",
                                e, backoff
                            );
                            tokio::time::sleep(backoff).await;
                            backoff = std::cmp::min(backoff * 2, max_backoff);
                        }
                    }
                }
            }
        });
    }

    /// Start hourly cleanup task for expired tenant cache entries
    pub fn start_cache_cleanup_task(self: Arc<Self>) {
        tokio::spawn(async move {
            let mut interval = tokio::time::interval(Duration::from_secs(3600)); // 1 hour
            interval.tick().await; // Skip immediate first tick

            loop {
                interval.tick().await;
                let ttl = self.lb_config.tenant_cache_ttl_secs;
                let evicted = self.tenant_cache.cleanup_expired(ttl);
                if evicted > 0 {
                    info!("Cache cleanup: evicted {} dormant tenants", evicted);
                }
            }
        });
    }

    /// Start background task to sync upstream health status to Redis
    ///
    /// Runs every 10 seconds, writing health status for all cached tenants' routes.
    /// Data expires after 30 seconds (TTL) so stale data auto-cleans if fh-client stops.
    pub fn start_health_sync_task(self: Arc<Self>, state: SharedState) {
        tokio::spawn(async move {
            let mut interval = tokio::time::interval(Duration::from_secs(10));
            interval.tick().await; // Skip immediate first tick

            info!("Health sync task started (10s interval)");

            loop {
                interval.tick().await;

                if !state.is_connected() {
                    debug!("Health sync: Redis not connected, skipping");
                    continue;
                }

                // Get all cached tenants
                let tenants = self.tenant_cache.get_all();

                for (tenant_id, tenant) in tenants {
                    // Skip disabled tenants
                    if !tenant.enabled {
                        continue;
                    }

                    // Sync health for each route
                    for route in &tenant.routes {
                        if let Err(e) = self.sync_route_health(&state, &tenant_id, route).await {
                            warn!(
                                "Failed to sync health for route {} in tenant {}: {}",
                                route.id, tenant_id, e
                            );
                        }
                    }
                }
            }
        });
    }

    /// Sync health status for a single route to Redis
    async fn sync_route_health(
        &self,
        state: &SharedState,
        tenant_id: &str,
        route: &Route,
    ) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);

        // Build upstream health data
        let upstreams: Vec<UpstreamHealthInfo> = route
            .load_balancer
            .upstreams()
            .iter()
            .map(|u| UpstreamHealthInfo {
                url: u.url.clone(),
                status: u.status(),
                consecutive_failures: u.consecutive_failures(),
                last_check_secs_ago: u.seconds_since_last_check(),
                last_failure_secs_ago: u.seconds_since_last_failure(),
            })
            .collect();

        // Calculate overall status
        let all_healthy = upstreams.iter().all(|u| u.status == HealthStatus::Healthy);
        let all_dead = upstreams.iter().all(|u| u.status == HealthStatus::Dead);
        let overall_status = if all_healthy {
            "healthy"
        } else if all_dead {
            "down"
        } else {
            "degraded"
        };

        let health_data = RouteHealthInfo {
            route_id: route.id.clone(),
            overall_status: overall_status.to_string(),
            upstreams,
            synced_at: now,
        };

        // Write to Redis with 30s TTL
        let key = format!("fh:tenant:{}:routes:{}:health", tenant_id, route.id);
        let json = serde_json::to_string(&health_data)?;

        state
            .client()
            .set::<(), _, _>(&key, &json, Some(Expiration::EX(30)), None, false)
            .await?;

        Ok(())
    }
}

/// Health information for a single upstream
#[derive(Debug, Serialize)]
struct UpstreamHealthInfo {
    url: String,
    status: HealthStatus,
    consecutive_failures: u32,
    #[serde(skip_serializing_if = "Option::is_none")]
    last_check_secs_ago: Option<u64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    last_failure_secs_ago: Option<u64>,
}

/// Health information for a route
#[derive(Debug, Serialize)]
struct RouteHealthInfo {
    route_id: String,
    overall_status: String,
    upstreams: Vec<UpstreamHealthInfo>,
    synced_at: u64,
}

/// Shared dynamic routes
pub type SharedRoutes = Arc<DynamicRoutes>;

/// Create shared dynamic routes
pub fn new_shared_routes(
    config: &Config,
    cert_store: Option<Arc<crate::tls::CertStore>>,
    acme_challenges: Option<Arc<crate::tls::AcmeChallenges>>,
) -> SharedRoutes {
    Arc::new(DynamicRoutes::new(config, cert_store, acme_challenges))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_host_pattern_exact() {
        let pattern = HostPattern::parse("api.example.com");
        assert!(pattern.matches("api.example.com"));
        assert!(pattern.matches("API.EXAMPLE.COM"));
        assert!(pattern.matches("api.example.com:8080"));
        assert!(!pattern.matches("foo.example.com"));
        assert!(!pattern.matches("example.com"));
    }

    #[test]
    fn test_host_pattern_wildcard() {
        let pattern = HostPattern::parse("*.example.com");
        assert!(pattern.matches("api.example.com"));
        assert!(pattern.matches("foo.example.com"));
        assert!(pattern.matches("bar.example.com:443"));
        assert!(!pattern.matches("example.com"));
        assert!(!pattern.matches("notexample.com"));
    }

    #[test]
    fn test_host_pattern_any() {
        let pattern = HostPattern::parse("*");
        assert!(pattern.matches("anything.com"));
        assert!(pattern.matches("localhost"));
        assert!(pattern.matches("192.168.1.1:8080"));
    }
}
