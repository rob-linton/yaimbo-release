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
    pub routes: Vec<RouteConfig>,
}

#[derive(Debug, Clone, Deserialize)]
pub struct ServerConfig {
    pub listen_address: String,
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

#[derive(Debug, Clone, Deserialize)]
pub struct RouteConfig {
    /// Host pattern to match (exact, wildcard like *.example.com, or "*" for any)
    #[serde(default = "default_host")]
    pub host: String,
    pub path_prefix: String,
    pub upstream: String,
    /// Route priority (higher = matched first)
    #[serde(default)]
    pub priority: i32,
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

    /// Find the matching route for a given path
    pub fn find_route(&self, path: &str) -> Option<&RouteConfig> {
        self.routes
            .iter()
            .find(|route| path.starts_with(&route.path_prefix))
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
