use arc_swap::ArcSwap;
use fred::clients::SubscriberClient;
use fred::prelude::*;
use serde::Deserialize;
use std::collections::HashMap;
use std::sync::Arc;
use std::time::Duration;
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

/// Dynamic routes manager with Redis integration
pub struct DynamicRoutes {
    routes: Arc<ArcSwap<RouteTable>>,
    /// Load balancer config for creating new load balancers
    lb_config: LoadBalancerConfig,
    /// Config for rebuilding fallback routes
    config: Config,
}

impl DynamicRoutes {
    /// Create a new dynamic routes manager
    pub fn new(config: &Config) -> Self {
        let fallback_routes = RouteTable::from_config(config);

        Self {
            routes: Arc::new(ArcSwap::from_pointee(fallback_routes)),
            lb_config: config.loadbalancer.clone(),
            config: config.clone(),
        }
    }

    /// Get the current route table
    pub fn get_routes(&self) -> Arc<RouteTable> {
        self.routes.load_full()
    }

    /// Reset to fallback routes from config file
    fn reset_to_fallback(&self) {
        let fallback_routes = RouteTable::from_config(&self.config);
        self.routes.store(Arc::new(fallback_routes));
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
        }

        match serde_json::from_str::<UpdateMessage>(payload) {
            Ok(msg) => {
                info!("Received route update: action={}", msg.action);

                match msg.action.as_str() {
                    "reload" => {
                        if let Some(tenant_id) = &msg.tenant_id {
                            if let Err(e) = self.reload_tenant(state, tenant_id).await {
                                error!("Failed to reload tenant {}: {}", tenant_id, e);
                            }
                        }
                    }
                    "reload_all" => {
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
