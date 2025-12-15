use fred::prelude::*;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use tracing::{info, warn};

/// Redis state manager for tracking proxy metrics with resilience
pub struct RedisState {
    client: RedisClient,
    connected: Arc<AtomicBool>,
    connection_string: String,
}

impl RedisState {
    /// Create a new Redis state manager
    pub async fn new(connection_string: &str) -> Result<Self, Box<dyn std::error::Error + Send + Sync>> {
        let config = RedisConfig::from_url(connection_string)?;
        let client = RedisClient::new(config, None, None, None);

        // Connect to Redis
        client.connect();
        client.wait_for_connect().await?;

        info!("Connected to Redis");

        Ok(Self {
            client,
            connected: Arc::new(AtomicBool::new(true)),
            connection_string: connection_string.to_string(),
        })
    }

    /// Check if Redis is connected
    pub fn is_connected(&self) -> bool {
        self.connected.load(Ordering::Relaxed)
    }

    /// Mark connection as disconnected
    pub fn set_disconnected(&self) {
        self.connected.store(false, Ordering::Relaxed);
    }

    /// Mark connection as connected
    pub fn set_connected(&self) {
        self.connected.store(true, Ordering::Relaxed);
    }

    /// Get a reference to the underlying Redis client
    pub fn client(&self) -> &RedisClient {
        &self.client
    }

    /// Get the connection string for reconnection
    pub fn connection_string(&self) -> &str {
        &self.connection_string
    }

    // --- Tenant-scoped metrics ---

    /// Increment the request count for a tenant's route
    pub async fn increment_request_count(&self, tenant_id: &str, route_id: &str) -> Result<i64, RedisError> {
        let key = format!("fh:tenant:{}:metrics:requests:{}", tenant_id, route_id);
        self.client.incr(&key).await
    }

    /// Increment active connections for a tenant
    pub async fn increment_connections(&self, tenant_id: &str) -> Result<i64, RedisError> {
        let key = format!("fh:tenant:{}:metrics:connections", tenant_id);
        self.client.incr(&key).await
    }

    /// Decrement active connections for a tenant
    pub async fn decrement_connections(&self, tenant_id: &str) -> Result<i64, RedisError> {
        let key = format!("fh:tenant:{}:metrics:connections", tenant_id);
        self.client.decr(&key).await
    }

    /// Increment WebSocket connections for a tenant
    pub async fn increment_websocket_connections(&self, tenant_id: &str) -> Result<i64, RedisError> {
        let key = format!("fh:tenant:{}:metrics:websockets", tenant_id);
        self.client.incr(&key).await
    }

    /// Decrement WebSocket connections for a tenant
    pub async fn decrement_websocket_connections(&self, tenant_id: &str) -> Result<i64, RedisError> {
        let key = format!("fh:tenant:{}:metrics:websockets", tenant_id);
        self.client.decr(&key).await
    }

    /// Increment error count for a tenant
    pub async fn increment_error_count(&self, tenant_id: &str, error_type: &str) -> Result<i64, RedisError> {
        let key = format!("fh:tenant:{}:metrics:errors:{}", tenant_id, error_type);
        self.client.incr(&key).await
    }

    // --- Global metrics (aggregated across all tenants) ---

    /// Increment total request count across all tenants
    pub async fn increment_total_requests(&self) -> Result<i64, RedisError> {
        self.client.incr("fh:metrics:total:requests").await
    }

    /// Increment total error count across all tenants
    pub async fn increment_total_errors(&self) -> Result<i64, RedisError> {
        self.client.incr("fh:metrics:total:errors").await
    }

    // --- Fire-and-forget versions (for resilience) ---

    /// Fire-and-forget request count increment (won't block on failure)
    pub async fn try_increment_request_count(&self, tenant_id: &str, route_id: &str) {
        if self.is_connected() {
            if let Err(e) = self.increment_request_count(tenant_id, route_id).await {
                warn!("Failed to increment request count: {}", e);
                self.set_disconnected();
            }
            // Also increment global counter
            let _ = self.increment_total_requests().await;
        }
    }

    /// Fire-and-forget connection increment
    pub async fn try_increment_connections(&self, tenant_id: &str) {
        if self.is_connected() {
            if let Err(e) = self.increment_connections(tenant_id).await {
                warn!("Failed to increment connections: {}", e);
                self.set_disconnected();
            }
        }
    }

    /// Fire-and-forget connection decrement
    pub async fn try_decrement_connections(&self, tenant_id: &str) {
        if self.is_connected() {
            if let Err(e) = self.decrement_connections(tenant_id).await {
                warn!("Failed to decrement connections: {}", e);
                self.set_disconnected();
            }
        }
    }

    /// Fire-and-forget WebSocket connection increment
    pub async fn try_increment_websocket_connections(&self, tenant_id: &str) {
        if self.is_connected() {
            if let Err(e) = self.increment_websocket_connections(tenant_id).await {
                warn!("Failed to increment websocket connections: {}", e);
                self.set_disconnected();
            }
        }
    }

    /// Fire-and-forget WebSocket connection decrement
    pub async fn try_decrement_websocket_connections(&self, tenant_id: &str) {
        if self.is_connected() {
            if let Err(e) = self.decrement_websocket_connections(tenant_id).await {
                warn!("Failed to decrement websocket connections: {}", e);
                self.set_disconnected();
            }
        }
    }

    /// Fire-and-forget error count increment
    pub async fn try_increment_error_count(&self, tenant_id: &str, error_type: &str) {
        if self.is_connected() {
            if let Err(e) = self.increment_error_count(tenant_id, error_type).await {
                warn!("Failed to increment error count: {}", e);
                self.set_disconnected();
            }
            // Also increment global counter
            let _ = self.increment_total_errors().await;
        }
    }
}

/// Shared Redis state
pub type SharedState = Arc<RedisState>;

/// Create a new shared state
pub fn new_shared_state(state: RedisState) -> SharedState {
    Arc::new(state)
}
