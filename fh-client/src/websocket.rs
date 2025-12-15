use futures_util::{SinkExt, StreamExt};
use hyper::body::Incoming;
use hyper::upgrade::Upgraded;
use hyper::{Request, Uri};
use hyper_util::rt::TokioIo;
use tokio_tungstenite::tungstenite::protocol::{CloseFrame, frame::coding::CloseCode};
use tokio_tungstenite::tungstenite::Message;
use tokio_tungstenite::{connect_async, WebSocketStream};
use tracing::{debug, error, info};

use crate::state::SharedState;

/// Check if a request is a WebSocket upgrade request
pub fn is_websocket_upgrade(req: &Request<Incoming>) -> bool {
    req.headers()
        .get("upgrade")
        .map(|v| v.to_str().unwrap_or("").eq_ignore_ascii_case("websocket"))
        .unwrap_or(false)
}

/// Handle WebSocket upgrade and proxy with a specific upstream URL
/// Note: WebSocket connection tracking is handled by the caller (main.rs)
pub async fn handle_websocket_with_upstream(
    req: Request<Incoming>,
    upstream_url: &str,
    _state: Option<SharedState>,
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
