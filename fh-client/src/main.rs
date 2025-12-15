mod config;
mod proxy;
mod routes;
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
use tracing::{error, info, warn, Level};
use tracing_subscriber::FmtSubscriber;

use config::{new_shared_config, watch_config, Config, SharedConfig};
use routes::{new_shared_routes, SharedRoutes};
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
    info!("Tenant ID: {}", config.tenant.id);
    info!("Config file routes: {}", config.routes.len());

    // Create shared config for hot-reload
    let shared_config = new_shared_config(config.clone());

    // Start config file watcher
    watch_config(CONFIG_FILE.to_string(), shared_config.clone()).await?;

    // Create dynamic routes manager
    let shared_routes = new_shared_routes(&config);

    // Connect to Redis
    let redis_state = match RedisState::new(&config.redis.connection_string).await {
        Ok(state) => {
            info!("Redis connection established");
            let state = new_shared_state(state);

            // Try to load routes from Redis if enabled
            if config.redis.routes_enabled {
                match shared_routes.load_from_redis(&state).await {
                    Ok(_) => {
                        let routes = shared_routes.get_routes();
                        info!(
                            "Loaded {} routes from {:?}",
                            routes.len(),
                            routes.source
                        );
                    }
                    Err(e) => {
                        warn!("Failed to load routes from Redis: {}. Using config file routes.", e);
                    }
                }

                // Start pub/sub subscription for route updates
                shared_routes
                    .clone()
                    .start_subscription(state.clone(), config.redis.routes_channel.clone())
                    .await;

                // Start health monitor for reconnection
                shared_routes.clone().start_health_monitor(state.clone()).await;
            }

            Some(state)
        }
        Err(e) => {
            error!(
                "Failed to connect to Redis: {}. Continuing with config file routes only.",
                e
            );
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
        let routes = shared_routes.clone();

        tokio::spawn(async move {
            let service = service_fn(move |req: Request<Incoming>| {
                let config = config.clone();
                let state = state.clone();
                let routes = routes.clone();
                async move { handle_request(req, config, state, routes, remote_addr).await }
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
    _shared_config: SharedConfig,
    state: Option<SharedState>,
    shared_routes: SharedRoutes,
    remote_addr: SocketAddr,
) -> Result<Response<BoxBody<Bytes, hyper::Error>>, hyper::Error> {
    let path = req.uri().path();

    // Extract host from request
    let host = req
        .headers()
        .get("host")
        .and_then(|h| h.to_str().ok())
        .unwrap_or("localhost");

    info!("{} {} {} {}", remote_addr, req.method(), host, path);

    // Find matching route using dynamic routes
    let route = match shared_routes.find_route(host, path) {
        Some(route) => route,
        None => {
            return Ok(proxy::error_response(
                StatusCode::NOT_FOUND,
                "No route found for this host/path",
            ));
        }
    };

    let tenant_id = route.tenant_id.clone();
    let route_id = route.id.clone();

    // Convert Route to RouteConfig for proxy compatibility
    let route_config = config::RouteConfig {
        host: host.to_string(),
        path_prefix: route.path_prefix.clone(),
        upstream: route.upstream.clone(),
        priority: route.priority,
    };

    // Track request in Redis (fire-and-forget)
    if let Some(ref state) = state {
        state.try_increment_request_count(&tenant_id, &route_id).await;
        state.try_increment_connections(&tenant_id).await;
    }

    // Check if this is a WebSocket upgrade request
    let response = if websocket::is_websocket_upgrade(&req) {
        let route_clone = route_config.clone();
        let state_clone = state.clone();
        let tenant_id_clone = tenant_id.clone();

        tokio::spawn(async move {
            if let Some(ref state) = state_clone {
                state.try_increment_websocket_connections(&tenant_id_clone).await;
            }
            if let Err(e) = websocket::handle_websocket(req, &route_clone, state_clone.clone()).await {
                error!("WebSocket error: {}", e);
            }
            if let Some(ref state) = state_clone {
                state.try_decrement_websocket_connections(&tenant_id_clone).await;
            }
        });

        proxy::empty_response(StatusCode::SWITCHING_PROTOCOLS)
    } else {
        // Regular HTTP proxy
        match proxy::proxy_request(req, &route_config).await {
            Ok(response) => response,
            Err(e) => {
                error!("Proxy error: {}", e);
                if let Some(ref state) = state {
                    state.try_increment_error_count(&tenant_id, "proxy").await;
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
        state.try_decrement_connections(&tenant_id).await;
    }

    Ok(response)
}
