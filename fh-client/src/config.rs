// AdminConfig fields for future admin proxy configuration
#![allow(dead_code)]

use arc_swap::ArcSwap;
use notify::{Event, RecommendedWatcher, RecursiveMode, Watcher};
use serde::Deserialize;
use std::path::Path;
use std::sync::Arc;
use tokio::sync::mpsc;
use tracing::{error, info, warn};

#[derive(Debug, Clone, Deserialize)]
pub struct Config {
    pub server: ServerConfig,
    pub redis: RedisConfig,
    #[serde(default)]
    pub tenant: TenantConfig,
    #[serde(default)]
    pub loadbalancer: LoadBalancerConfig,
    #[serde(default)]
    pub admin: AdminConfig,
    #[serde(default)]
    pub routes: Vec<RouteConfig>,
}

/// Admin console configuration
#[derive(Debug, Clone, Deserialize, Default)]
pub struct AdminConfig {
    /// URL of the fh-admin server (e.g., "http://fh-admin:8888")
    /// If not set, FH_ADMIN_URL environment variable is used
    #[serde(default)]
    pub url: Option<String>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct ServerConfig {
    /// Address for internal health checks (default: 0.0.0.0:8080)
    pub listen_address: String,
    /// Address for HTTPS TLS termination (default: 0.0.0.0:443)
    #[serde(default = "default_https_address")]
    pub https_address: String,
    /// Address for HTTP (ACME challenges + redirect to HTTPS) (default: 0.0.0.0:80)
    #[serde(default = "default_http_address")]
    pub http_address: String,
    /// Proxies whose X-Forwarded-For / CF-Connecting-IP headers are believed.
    /// Entries: "private", "cloudflare", an IP or a CIDR.
    #[serde(default = "default_trusted_proxies")]
    pub trusted_proxies: Vec<String>,
}

fn default_trusted_proxies() -> Vec<String> {
    vec!["private".to_string(), "cloudflare".to_string()]
}

fn default_https_address() -> String {
    "0.0.0.0:443".to_string()
}

fn default_http_address() -> String {
    "0.0.0.0:80".to_string()
}

#[derive(Debug, Clone, Deserialize)]
pub struct RedisConfig {
    pub connection_string: String,
    /// Enable dynamic route loading from Redis (default: true)
    #[serde(default = "default_routes_enabled")]
    pub routes_enabled: bool,
    /// Pub/sub channel for route update notifications
    #[serde(default = "default_routes_channel")]
    pub routes_channel: String,
}

fn default_routes_enabled() -> bool {
    true
}

fn default_routes_channel() -> String {
    "fh:routes:updates".to_string()
}

#[derive(Debug, Clone, Deserialize)]
pub struct TenantConfig {
    /// Tenant ID for this instance (used for on-prem single-tenant mode)
    #[serde(default = "default_tenant_id")]
    pub id: String,
}

impl Default for TenantConfig {
    fn default() -> Self {
        Self {
            id: default_tenant_id(),
        }
    }
}

fn default_tenant_id() -> String {
    "default".to_string()
}

/// Load balancer configuration
#[derive(Debug, Clone, Deserialize)]
pub struct LoadBalancerConfig {
    /// Seconds to wait before retrying a dead upstream
    #[serde(default = "default_dead_cooldown")]
    pub dead_upstream_cooldown: u64,
    /// Number of consecutive failures before marking upstream as dead
    #[serde(default = "default_failures_until_dead")]
    pub failures_until_dead: u32,
    /// Timeout in seconds for health check HTTP requests
    #[serde(default = "default_health_timeout")]
    pub health_check_timeout: u64,
    /// Default health check interval in seconds if not specified per-route
    #[serde(default = "default_health_interval")]
    pub default_health_check_interval: u64,
    /// Maximum retry attempts per request; 0 = no retries
    #[serde(default = "default_max_retries")]
    pub max_retries: u32,
    /// Maximum request body size in bytes (default: 10MB)
    /// Requests larger than this will be rejected with 413 Payload Too Large
    #[serde(default = "default_max_body_size")]
    pub max_body_size: usize,
    /// Tenant cache TTL in seconds (default: 86400 = 24 hours)
    /// Cached tenants are reloaded from Redis after this duration.
    /// Set to 0 to disable TTL (cache until pub/sub invalidation).
    #[serde(default = "default_tenant_cache_ttl")]
    pub tenant_cache_ttl_secs: u64,
}

impl Default for LoadBalancerConfig {
    fn default() -> Self {
        Self {
            dead_upstream_cooldown: 30,
            failures_until_dead: 3,
            health_check_timeout: 5,
            default_health_check_interval: 10,
            max_retries: 1,
            max_body_size: default_max_body_size(),
            tenant_cache_ttl_secs: default_tenant_cache_ttl(),
        }
    }
}

fn default_dead_cooldown() -> u64 {
    30
}

fn default_failures_until_dead() -> u32 {
    3
}

fn default_health_timeout() -> u64 {
    5
}

fn default_health_interval() -> u64 {
    10
}

fn default_max_retries() -> u32 {
    1
}

fn default_max_body_size() -> usize {
    10 * 1024 * 1024 // 10MB
}

fn default_tenant_cache_ttl() -> u64 {
    86400 // 24 hours
}

impl LoadBalancerConfig {
    /// Merge Redis config values into this config, using self as defaults.
    /// Any field present in the Redis hash overrides the config file value.
    /// Invalid values (parse errors) fall back to config file defaults.
    pub fn merge_from_redis(&self, redis_config: &std::collections::HashMap<String, String>) -> Self {
        Self {
            dead_upstream_cooldown: redis_config
                .get("dead_upstream_cooldown")
                .and_then(|v| v.parse().ok())
                .unwrap_or(self.dead_upstream_cooldown),
            failures_until_dead: redis_config
                .get("failures_until_dead")
                .and_then(|v| v.parse().ok())
                .unwrap_or(self.failures_until_dead),
            health_check_timeout: redis_config
                .get("health_check_timeout")
                .and_then(|v| v.parse().ok())
                .unwrap_or(self.health_check_timeout),
            default_health_check_interval: redis_config
                .get("default_health_check_interval")
                .and_then(|v| v.parse().ok())
                .unwrap_or(self.default_health_check_interval),
            max_retries: redis_config
                .get("max_retries")
                .and_then(|v| v.parse().ok())
                .unwrap_or(self.max_retries),
            max_body_size: redis_config
                .get("max_body_size")
                .and_then(|v| v.parse().ok())
                .unwrap_or(self.max_body_size),
            tenant_cache_ttl_secs: redis_config
                .get("tenant_cache_ttl_secs")
                .and_then(|v| v.parse().ok())
                .unwrap_or(self.tenant_cache_ttl_secs),
        }
    }
}

/// Upstream server configuration
#[derive(Debug, Clone, Deserialize)]
pub struct UpstreamConfig {
    pub url: String,
    #[serde(default = "default_weight")]
    pub weight: u32,
}

fn default_weight() -> u32 {
    1
}

#[derive(Debug, Clone, Deserialize)]
pub struct RouteConfig {
    /// Host pattern to match (exact, wildcard like *.example.com, or "*" for any)
    #[serde(default = "default_host")]
    pub host: String,
    pub path_prefix: String,
    /// Single upstream (backward compatible)
    #[serde(default)]
    pub upstream: Option<String>,
    /// Multiple upstreams for load balancing
    #[serde(default)]
    pub upstreams: Option<Vec<UpstreamConfig>>,
    /// Route priority (higher = matched first)
    #[serde(default)]
    pub priority: i32,
    /// Health check endpoint path (optional - omit to disable health checks)
    #[serde(default)]
    pub health_check_path: Option<String>,
    /// Override default_health_check_interval for this route
    #[serde(default)]
    pub health_check_interval: Option<u64>,
}

impl RouteConfig {
    /// Get upstreams (handles backward compatibility with single upstream field)
    pub fn get_upstreams(&self) -> Vec<UpstreamConfig> {
        if let Some(ref upstreams) = self.upstreams {
            upstreams.clone()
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

fn default_host() -> String {
    "*".to_string()
}

impl Config {
    /// Load configuration from a TOML file
    pub fn load(path: &Path) -> Result<Self, Box<dyn std::error::Error + Send + Sync>> {
        let content = std::fs::read_to_string(path)?;
        let config: Config = toml::from_str(&content)?;
        Ok(config)
    }
}

/// Shared configuration that can be hot-reloaded
pub type SharedConfig = Arc<ArcSwap<Config>>;

/// Create a new shared configuration
pub fn new_shared_config(config: Config) -> SharedConfig {
    Arc::new(ArcSwap::from_pointee(config))
}

/// Start watching the config file for changes
pub async fn watch_config(
    config_path: String,
    shared_config: SharedConfig,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    let (tx, mut rx) = mpsc::channel::<Result<Event, notify::Error>>(100);

    let mut watcher = RecommendedWatcher::new(
        move |res| {
            let _ = tx.blocking_send(res);
        },
        notify::Config::default(),
    )?;

    let path = Path::new(&config_path);
    watcher.watch(path, RecursiveMode::NonRecursive)?;

    info!("Watching config file for changes: {}", config_path);

    // Keep the watcher alive
    tokio::spawn(async move {
        let _watcher = watcher; // Move watcher into the async block to keep it alive

        while let Some(res) = rx.recv().await {
            match res {
                Ok(event) => {
                    if event.kind.is_modify() || event.kind.is_create() {
                        info!("Config file changed, reloading...");

                        // Small delay to ensure file write is complete
                        tokio::time::sleep(tokio::time::Duration::from_millis(100)).await;

                        match Config::load(Path::new(&config_path)) {
                            Ok(new_config) => {
                                shared_config.store(Arc::new(new_config));
                                info!("Configuration reloaded successfully");
                            }
                            Err(e) => {
                                error!("Failed to reload config: {}", e);
                                warn!("Keeping previous configuration");
                            }
                        }
                    }
                }
                Err(e) => {
                    error!("Config watcher error: {}", e);
                }
            }
        }
    });

    Ok(())
}
