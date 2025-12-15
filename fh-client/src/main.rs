mod config;
mod proxy;
mod state;
mod websocket;

use bytes::Bytes;
use http_body_util::combinators::BoxBody;
use hyper::body::Incoming;
use hyper::server::conn::http1;
use hyper::service::service_fn;
use hyper::{Request, Response, StatusCode};
use hyper_util::rt::TokioIo;
use std::net::SocketAddr;
use std::path::Path;
use tokio::net::TcpListener;
use tracing::{error, info, Level};
use tracing_subscriber::FmtSubscriber;

use config::{new_shared_config, watch_config, Config, SharedConfig};
use state::{new_shared_state, RedisState, SharedState};

const CONFIG_FILE: &str = "fh-client.config";

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    // Initialize logging
    let subscriber = FmtSubscriber::builder()
        .with_max_level(Level::INFO)
        .finish();
    tracing::subscriber::set_global_default(subscriber)?;

    info!("Starting fh-client reverse proxy");

    // Load configuration
    let config = Config::load(Path::new(CONFIG_FILE))?;
    info!("Loaded configuration from {}", CONFIG_FILE);
    info!("Listen address: {}", config.server.listen_address);
    info!("Routes configured: {}", config.routes.len());

    // Create shared config for hot-reload
    let shared_config = new_shared_config(config.clone());

    // Start config file watcher
    watch_config(CONFIG_FILE.to_string(), shared_config.clone()).await?;

    // Connect to Redis
    let redis_state = match RedisState::new(&config.redis.connection_string).await {
        Ok(state) => {
            info!("Redis connection established");
            Some(new_shared_state(state))
        }
        Err(e) => {
            error!("Failed to connect to Redis: {}. Continuing without state tracking.", e);
            None
        }
    };

    // Parse listen address
    let addr: SocketAddr = config.server.listen_address.parse()?;

    // Start TCP listener
    let listener = TcpListener::bind(addr).await?;
    info!("Listening on {}", addr);

    // Accept connections
    loop {
        let (stream, remote_addr) = listener.accept().await?;
        let io = TokioIo::new(stream);

        let config = shared_config.clone();
        let state = redis_state.clone();

        tokio::spawn(async move {
            let service = service_fn(move |req: Request<Incoming>| {
                let config = config.clone();
                let state = state.clone();
                async move { handle_request(req, config, state, remote_addr).await }
            });

            if let Err(e) = http1::Builder::new()
                .serve_connection(io, service)
                .with_upgrades()
                .await
            {
                error!("Error serving connection from {}: {}", remote_addr, e);
            }
        });
    }
}

async fn handle_request(
    req: Request<Incoming>,
    shared_config: SharedConfig,
    state: Option<SharedState>,
    remote_addr: SocketAddr,
) -> Result<Response<BoxBody<Bytes, hyper::Error>>, hyper::Error> {
    let config = shared_config.load();
    let path = req.uri().path();

    info!("{} {} {}", remote_addr, req.method(), path);

    // Find matching route
    let route = match config.find_route(path) {
        Some(route) => route.clone(),
        None => {
            return Ok(proxy::error_response(
                StatusCode::NOT_FOUND,
                "No route found for this path",
            ));
        }
    };

    // Track request in Redis
    if let Some(ref state) = state {
        let _ = state.increment_request_count(&route.path_prefix).await;
        let _ = state.increment_connections().await;
    }

    // Check if this is a WebSocket upgrade request
    let response = if websocket::is_websocket_upgrade(&req) {
        // For WebSocket, we need to handle the upgrade differently
        // Return a 101 Switching Protocols response and spawn the relay
        let route_clone = route.clone();
        let state_clone = state.clone();

        tokio::spawn(async move {
            if let Err(e) = websocket::handle_websocket(req, &route_clone, state_clone).await {
                error!("WebSocket error: {}", e);
            }
        });

        // This won't be used since the connection is upgraded
        proxy::empty_response(StatusCode::SWITCHING_PROTOCOLS)
    } else {
        // Regular HTTP proxy
        match proxy::proxy_request(req, &route).await {
            Ok(response) => response,
            Err(e) => {
                error!("Proxy error: {}", e);
                if let Some(ref state) = state {
                    let _ = state.increment_error_count("proxy").await;
                }
                proxy::error_response(
                    StatusCode::BAD_GATEWAY,
                    &format!("Proxy error: {}", e),
                )
            }
        }
    };

    // Track connection end
    if let Some(ref state) = state {
        let _ = state.decrement_connections().await;
    }

    Ok(response)
}
