use futures_util::{SinkExt, StreamExt};
use hyper::body::Incoming;
use hyper::upgrade::Upgraded;
use hyper::{Request, Uri};
use hyper_util::rt::TokioIo;
use tokio_tungstenite::{connect_async, WebSocketStream};
use tracing::{debug, error, info};

use crate::config::RouteConfig;
use crate::state::SharedState;

/// Check if a request is a WebSocket upgrade request
pub fn is_websocket_upgrade(req: &Request<Incoming>) -> bool {
    req.headers()
        .get("upgrade")
        .map(|v| v.to_str().unwrap_or("").eq_ignore_ascii_case("websocket"))
        .unwrap_or(false)
}

/// Handle WebSocket upgrade and proxy
pub async fn handle_websocket(
    req: Request<Incoming>,
    route: &RouteConfig,
    state: Option<SharedState>,
) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
    // Parse upstream URL and convert to WebSocket URL
    let upstream_uri: Uri = route.upstream.parse()?;
    let ws_scheme = if upstream_uri.scheme_str() == Some("https") {
        "wss"
    } else {
        "ws"
    };
    let upstream_host = upstream_uri.host().ok_or("No host in upstream URL")?;
    let upstream_port = upstream_uri.port_u16().unwrap_or(80);

    let path_and_query = req
        .uri()
        .path_and_query()
        .map(|pq| pq.as_str())
        .unwrap_or("/");

    let ws_url = format!(
        "{}://{}:{}{}",
        ws_scheme, upstream_host, upstream_port, path_and_query
    );

    info!("WebSocket upgrade to: {}", ws_url);

    // Upgrade the client connection
    let upgraded = hyper::upgrade::on(req).await?;

    // Connect to upstream WebSocket
    let (upstream_ws, _) = connect_async(&ws_url).await?;

    // Track WebSocket connection
    if let Some(ref state) = state {
        let _ = state.increment_websocket_connections().await;
    }

    // Handle bidirectional message passing
    let result = relay_websocket(upgraded, upstream_ws).await;

    // Track WebSocket disconnection
    if let Some(ref state) = state {
        let _ = state.decrement_websocket_connections().await;
    }

    result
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
                        break;
                    }
                }
                Err(e) => {
                    error!("Error receiving from client: {}", e);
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
                    error!("Error receiving from upstream: {}", e);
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
