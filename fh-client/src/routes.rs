use arc_swap::ArcSwap;
use fred::clients::SubscriberClient;
use fred::prelude::*;
use fred::types::Scanner;
use futures_util::StreamExt;
use parking_lot::RwLock;
use serde::Deserialize;
use std::collections::HashMap;
use std::sync::Arc;
use std::time::{Duration, Instant};
use tracing::{error, info, warn};

use crate::config::{Config, LoadBalancerConfig, UpstreamConfig};
use crate::loadbalancer::LoadBalancer;
use crate::state::SharedState;

/// Source of routes
#[derive(Debug, Clone, PartialEq)]
pub enum RouteSource {
    Redis,
    ConfigFile,
}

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
#[derive(Debug)]
pub struct CachedTenant {
    /// Routes for this tenant
    pub routes: Vec<Route>,
    /// Load balancer config for this tenant (reserved for per-tenant config)
    #[allow(dead_code)]
    pub lb_config: LoadBalancerConfig,
    /// Whether this tenant is enabled
    pub enabled: bool,
    /// When this tenant was loaded (reserved for cache expiry logic)
    #[allow(dead_code)]
    pub loaded_at: Instant,
}

impl CachedTenant {
    /// Find a matching route for the given host and path
    pub fn find_route(&self, host: &str, path: &str) -> Option<&Route> {
        self.routes.iter().find(|route| route.matches(host, path))
    }
}

/// Tenant cache (lazy-loaded on first request)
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

    /// Get a cached tenant (returns None if not cached)
    pub fn get(&self, tenant_id: &str) -> Option<Arc<CachedTenant>> {
        self.tenants.read().get(tenant_id).cloned()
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
    /// Source of the routes
    pub source: RouteSource,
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

        Self {
            routes,
            source: RouteSource::ConfigFile,
        }
    }

    /// Find a matching route for the given host and path
    pub fn find_route(&self, host: &str, path: &str) -> Option<&Route> {
        self.routes.iter().find(|route| route.matches(host, path))
    }

    /// Get the number of routes
    pub fn len(&self) -> usize {
        self.routes.len()
    }

    /// Check if there are no routes
    #[allow(dead_code)]
    pub fn is_empty(&self) -> bool {
        self.routes.is_empty()
    }

    /// Iterate over routes
    pub fn iter(&self) -> impl Iterator<Item = &Route> {
        self.routes.iter()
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
    /// Config for rebuilding fallback routes
    config: Config,
}

impl DynamicRoutes {
    /// Create a new dynamic routes manager
    pub fn new(config: &Config) -> Self {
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
            config: config.clone(),
        }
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

    /// Reset to fallback routes from config file
    fn reset_to_fallback(&self) {
        let fallback_routes = RouteTable::from_config(&self.config);
        self.routes.store(Arc::new(fallback_routes));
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
        // Check cache first
        if let Some(cached) = self.tenant_cache.get(tenant_id) {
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

        // Load per-tenant config overrides (if any)
        let tenant_config: HashMap<String, String> = client
            .hgetall(format!("fh:tenant:{}:config", tenant_id))
            .await
            .unwrap_or_default();

        // Merge tenant config with base config
        let effective_lb_config = self.lb_config.merge_from_redis(&tenant_config);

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

        info!("Lazy-loaded {} routes for tenant {}", routes.len(), tenant_id);

        Ok(Some(CachedTenant {
            routes,
            lb_config: effective_lb_config,
            enabled: true,
            loaded_at: Instant::now(),
        }))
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
            None => self.tenant_cache.get(&tenant_id),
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
        info!("Invalidated cache for tenant {}", tenant_id);
    }

    /// Clear all tenant caches (called on reload_all)
    pub fn clear_tenant_cache(&self) {
        self.tenant_cache.clear();
        info!("Cleared all tenant caches");
    }

    /// Load routes from Redis for all tenants
    pub async fn load_from_redis(&self, state: &SharedState) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
        let client = state.client();

        // Get all tenant IDs
        let tenant_ids: Vec<String> = client.smembers("fh:tenants").await?;

        if tenant_ids.is_empty() {
            info!("No tenants found in Redis, using config file routes");
            self.reset_to_fallback();
            return Ok(());
        }

        let mut all_routes: Vec<Route> = Vec::new();

        for tenant_id in &tenant_ids {
            // Check if tenant is enabled
            let enabled: Option<String> = client
                .get(format!("fh:tenant:{}:enabled", tenant_id))
                .await?;

            if enabled.as_deref() != Some("true") {
                continue;
            }

            // Load per-tenant config overrides (if any)
            let tenant_config: HashMap<String, String> = client
                .hgetall(format!("fh:tenant:{}:config", tenant_id))
                .await
                .unwrap_or_default();

            // Merge tenant config with base config (tenant values override base)
            let effective_lb_config = self.lb_config.merge_from_redis(&tenant_config);

            // Get routes for this tenant
            let routes_hash: HashMap<String, String> = client
                .hgetall(format!("fh:tenant:{}:routes", tenant_id))
                .await?;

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

                        all_routes.push(Route {
                            id: route_id,
                            tenant_id: tenant_id.clone(),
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
        }

        if all_routes.is_empty() {
            info!("No routes found in Redis, using config file routes");
            self.reset_to_fallback();
            return Ok(());
        }

        // Sort by priority (highest first)
        all_routes.sort_by(|a, b| b.priority.cmp(&a.priority));

        info!(
            "Loaded {} routes from Redis for {} tenants",
            all_routes.len(),
            tenant_ids.len()
        );

        self.routes.store(Arc::new(RouteTable {
            routes: all_routes,
            source: RouteSource::Redis,
        }));

        state.set_connected();
        Ok(())
    }

    /// Load routes for a specific tenant from Redis
    pub async fn reload_tenant(&self, state: &SharedState, _tenant_id: &str) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
        // For simplicity, reload all routes
        // A more optimized version would only reload the specific tenant
        self.load_from_redis(state).await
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

                    // Legacy: reload tenant (invalidates cache, will be reloaded on next request)
                    "reload" => {
                        if let Some(tenant_id) = &msg.tenant_id {
                            self.invalidate_tenant(tenant_id);
                            // Also reload into legacy route table for backward compatibility
                            if let Err(e) = self.reload_tenant(state, tenant_id).await {
                                error!("Failed to reload tenant {}: {}", tenant_id, e);
                            }
                        }
                    }

                    // Full reload: reload domain registry + clear tenant cache
                    "reload_all" => {
                        // Reload domain registry
                        if let Err(e) = self.load_domain_registry(state).await {
                            error!("Failed to reload domain registry: {}", e);
                        }
                        // Clear tenant cache (will be lazy-loaded on next request)
                        self.clear_tenant_cache();
                        // Also reload legacy route table for backward compatibility
                        if let Err(e) = self.load_from_redis(state).await {
                            error!("Failed to reload all routes: {}", e);
                        }
                    }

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
                    info!("Redis disconnected, attempting to reload routes...");

                    match self.load_from_redis(&state).await {
                        Ok(_) => {
                            info!("Successfully reconnected and reloaded routes");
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
}

/// Shared dynamic routes
pub type SharedRoutes = Arc<DynamicRoutes>;

/// Create shared dynamic routes
pub fn new_shared_routes(config: &Config) -> SharedRoutes {
    Arc::new(DynamicRoutes::new(config))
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
