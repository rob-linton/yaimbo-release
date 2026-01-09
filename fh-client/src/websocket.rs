// StickySessionResult.is_new_selection for future sticky session logging
#![allow(dead_code)]

use futures_util::{SinkExt, StreamExt};
use hyper::body::Incoming;
use hyper::upgrade::Upgraded;
use hyper::{Request, Uri};
use hyper_util::rt::TokioIo;
use tokio_tungstenite::tungstenite::protocol::{CloseFrame, frame::coding::CloseCode};
use tokio_tungstenite::tungstenite::Message;
use tokio_tungstenite::{connect_async, WebSocketStream};
use tracing::{debug, error, info};

use std::sync::Arc;

use crate::loadbalancer::{HealthStatus, LoadBalancer, Upstream};
use crate::state::RedisState;

/// Check if a request is a WebSocket upgrade request
pub fn is_websocket_upgrade(req: &Request<Incoming>) -> bool {
    req.headers()
        .get("upgrade")
        .map(|v| v.to_str().unwrap_or("").eq_ignore_ascii_case("websocket"))
        .unwrap_or(false)
}

/// Result of sticky session selection
pub struct StickySessionResult {
    /// Selected upstream
    pub upstream: Arc<Upstream>,
    /// IP hash used for sticky session (for TTL refresh)
    pub ip_hash: String,
    /// Whether this was a new selection (vs using existing sticky)
    pub is_new_selection: bool,
}

/// Select upstream for WebSocket with sticky session support
///
/// This function implements sticky sessions for WebSocket connections:
/// 1. Check Redis for existing client IP → upstream mapping
/// 2. If found and upstream is Healthy, use the sticky upstream
/// 3. If found but upstream is Suspected/Dead, clear mapping and select new
/// 4. If not found, select via normal load balancer and store mapping
///
/// Returns None if no healthy upstreams available.
pub async fn select_websocket_with_sticky(
    load_balancer: &LoadBalancer,
    state: &RedisState,
    tenant_id: &str,
    client_ip: &str,
    ttl_secs: u64,
) -> Option<StickySessionResult> {
    let ip_hash = RedisState::hash_ip_for_sticky(tenant_id, client_ip);

    // Check for existing sticky mapping
    if let Some(sticky_url) = state.get_ws_sticky(tenant_id, &ip_hash).await {
        // Found existing mapping - validate the upstream
        if let Some(upstream) = load_balancer.find_upstream_by_url(&sticky_url) {
            let health = upstream.status();

            // Only use sticky upstream if it's Healthy
            // Break stickiness for Suspected or Dead (user's policy choice)
            if health == HealthStatus::Healthy {
                info!(
                    "WebSocket sticky session hit: {} -> {} (tenant: {})",
                    client_ip, sticky_url, tenant_id
                );
                // Refresh TTL since client is reconnecting
                state.refresh_ws_sticky_ttl(tenant_id, &ip_hash, ttl_secs).await;
                return Some(StickySessionResult {
                    upstream,
                    ip_hash,
                    is_new_selection: false,
                });
            } else {
                // Upstream is Suspected or Dead - clear the stale mapping
                info!(
                    "WebSocket sticky session invalid (upstream {}): clearing {} -> {} (tenant: {})",
                    health, client_ip, sticky_url, tenant_id
                );
                state.clear_ws_sticky(tenant_id, &ip_hash, &sticky_url).await;
            }
        } else {
            // Upstream no longer exists in pool - clear the stale mapping
            info!(
                "WebSocket sticky session stale (upstream removed): clearing {} -> {} (tenant: {})",
                client_ip, sticky_url, tenant_id
            );
            // Can't call clear_ws_sticky without upstream_url for reverse index
            // Just let the TTL expire - it's already orphaned
        }
    }

    // No valid sticky mapping - select new upstream
    let upstream = load_balancer.select_for_websocket()?;

    // Store the new sticky mapping
    state
        .set_ws_sticky(tenant_id, &ip_hash, &upstream.url, ttl_secs)
        .await;

    info!(
        "WebSocket sticky session created: {} -> {} (tenant: {}, ttl: {}s)",
        client_ip, upstream.url, tenant_id, ttl_secs
    );

    Some(StickySessionResult {
        upstream,
        ip_hash,
        is_new_selection: true,
    })
}

/// Handle WebSocket connection after upgrade has completed
/// Takes an already-upgraded connection and relays to upstream
pub async fn handle_websocket_upgraded(
    upgraded: Upgraded,
    upstream_url: &str,
    path_and_query: &str,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    // Parse upstream URL and convert to WebSocket URL
    let upstream_uri: Uri = upstream_url.parse()?;
    let ws_scheme = if upstream_uri.scheme_str() == Some("https") {
        "wss"
    } else {
        "ws"
    };
    let upstream_host = upstream_uri.host().ok_or("No host in upstream URL")?;
    // Fix port detection: use 443 for https/wss, 80 for http/ws
    let upstream_port = upstream_uri.port_u16().unwrap_or_else(|| {
        match upstream_uri.scheme_str() {
            Some("https") | Some("wss") => 443,
            _ => 80,
        }
    });

    let ws_url = format!(
        "{}://{}:{}{}",
        ws_scheme, upstream_host, upstream_port, path_and_query
    );

    info!("WebSocket relay to: {}", ws_url);

    // Connect to upstream WebSocket
    let (upstream_ws, _) = connect_async(&ws_url).await?;

    // Handle bidirectional message passing
    relay_websocket(upgraded, upstream_ws).await
}

/// Relay messages between client and upstream WebSocket connections
async fn relay_websocket(
    client: Upgraded,
    upstream: WebSocketStream<tokio_tungstenite::MaybeTlsStream<tokio::net::TcpStream>>,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    // Wrap the upgraded connection in TokioIo to make it compatible with tokio traits
    let tokio_client = TokioIo::new(client);

    // Convert the upgraded connection to a WebSocket stream
    let client_ws = WebSocketStream::from_raw_socket(
        tokio_client,
        tokio_tungstenite::tungstenite::protocol::Role::Server,
        None,
    )
    .await;

    let (mut client_sink, mut client_stream) = client_ws.split();
    let (mut upstream_sink, mut upstream_stream) = upstream.split();

    // Spawn task to relay client -> upstream
    let client_to_upstream = tokio::spawn(async move {
        while let Some(msg) = client_stream.next().await {
            match msg {
                Ok(msg) => {
                    if msg.is_close() {
                        debug!("Client sent close frame");
                        let _ = upstream_sink.close().await;
                        break;
                    }
                    if let Err(e) = upstream_sink.send(msg).await {
                        error!("Error sending to upstream: {}", e);
                        // Send close frame to upstream on send error
                        let close_frame = CloseFrame {
                            code: CloseCode::Away,
                            reason: "Client connection error".into(),
                        };
                        let _ = upstream_sink.send(Message::Close(Some(close_frame))).await;
                        break;
                    }
                }
                Err(e) => {
                    error!("Client WebSocket error: {}", e);
                    // Send close frame to upstream on client error
                    let close_frame = CloseFrame {
                        code: CloseCode::Away,
                        reason: "Client disconnected".into(),
                    };
                    let _ = upstream_sink.send(Message::Close(Some(close_frame))).await;
                    break;
                }
            }
        }
    });

    // Spawn task to relay upstream -> client
    let upstream_to_client = tokio::spawn(async move {
        while let Some(msg) = upstream_stream.next().await {
            match msg {
                Ok(msg) => {
                    if msg.is_close() {
                        debug!("Upstream sent close frame");
                        let _ = client_sink.close().await;
                        break;
                    }
                    if let Err(e) = client_sink.send(msg).await {
                        error!("Error sending to client: {}", e);
                        break;
                    }
                }
                Err(e) => {
                    error!("Upstream WebSocket error: {}", e);
                    // Send proper close frame to client with reason
                    let close_frame = CloseFrame {
                        code: CloseCode::Away, // 1001 = Going Away
                        reason: "Upstream server disconnected".into(),
                    };
                    let _ = client_sink.send(Message::Close(Some(close_frame))).await;
                    break;
                }
            }
        }
    });

    // Wait for either direction to complete
    tokio::select! {
        _ = client_to_upstream => {},
        _ = upstream_to_client => {},
    }

    debug!("WebSocket connection closed");
    Ok(())
}
