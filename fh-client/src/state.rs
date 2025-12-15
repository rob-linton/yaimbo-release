use fred::prelude::*;
use std::sync::Arc;
use tracing::info;

/// Redis state manager for tracking proxy metrics
pub struct RedisState {
    client: RedisClient,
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

        Ok(Self { client })
    }

    /// Increment the request count for a route
    pub async fn increment_request_count(&self, route: &str) -> Result<i64, RedisError> {
        let key = format!("fh:requests:{}", route);
        self.client.incr(&key).await
    }

    /// Increment active connections
    pub async fn increment_connections(&self) -> Result<i64, RedisError> {
        self.client.incr("fh:connections:active").await
    }

    /// Decrement active connections
    pub async fn decrement_connections(&self) -> Result<i64, RedisError> {
        self.client.decr("fh:connections:active").await
    }

    /// Get current active connections
    #[allow(dead_code)]
    pub async fn get_active_connections(&self) -> Result<i64, RedisError> {
        let result: Option<i64> = self.client.get("fh:connections:active").await?;
        Ok(result.unwrap_or(0))
    }

    /// Get request count for a route
    #[allow(dead_code)]
    pub async fn get_request_count(&self, route: &str) -> Result<i64, RedisError> {
        let key = format!("fh:requests:{}", route);
        let result: Option<i64> = self.client.get(&key).await?;
        Ok(result.unwrap_or(0))
    }

    /// Record a WebSocket connection
    pub async fn increment_websocket_connections(&self) -> Result<i64, RedisError> {
        self.client.incr("fh:websocket:active").await
    }

    /// Record WebSocket disconnection
    pub async fn decrement_websocket_connections(&self) -> Result<i64, RedisError> {
        self.client.decr("fh:websocket:active").await
    }

    /// Log an error occurrence
    pub async fn increment_error_count(&self, error_type: &str) -> Result<i64, RedisError> {
        let key = format!("fh:errors:{}", error_type);
        self.client.incr(&key).await
    }
}

/// Shared Redis state
pub type SharedState = Arc<RedisState>;

/// Create a new shared state
pub fn new_shared_state(state: RedisState) -> SharedState {
    Arc::new(state)
}

