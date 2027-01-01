//! Dual HTTP/HTTPS server with TLS termination
//!
//! Runs three listeners:
//! - HTTP on port 80: ACME challenges + redirect to HTTPS
//! - HTTPS on port 443: TLS termination with SNI
//! - HTTP on port 8080: Health checks (internal)

// TlsServer struct fields stored for future configuration use
#![allow(dead_code)]

use hyper::server::conn::http1;
use hyper::service::service_fn;
use hyper::{body::Incoming, Request, Response, StatusCode};
use hyper_util::rt::TokioIo;
use http_body_util::{Full, BodyExt};
use http_body_util::combinators::BoxBody;
use bytes::Bytes;
use rustls::ServerConfig;
use rustls::version::{TLS12, TLS13};
use std::net::SocketAddr;
use std::sync::Arc;
use tokio::net::TcpListener;
use tokio_rustls::TlsAcceptor;
use tracing::{debug, error, info};

use super::acme::AcmeChallenges;
use super::cert_store::CertStore;
use super::sni_resolver::SniResolver;

/// TLS server managing HTTP and HTTPS listeners
pub struct TlsServer {
    cert_store: Arc<CertStore>,
    acme_challenges: Arc<AcmeChallenges>,
    http_addr: SocketAddr,
    https_addr: SocketAddr,
}

impl TlsServer {
    /// Create a new TLS server
    pub fn new(
        cert_store: Arc<CertStore>,
        acme_challenges: Arc<AcmeChallenges>,
        http_addr: SocketAddr,
        https_addr: SocketAddr,
    ) -> Self {
        TlsServer {
            cert_store,
            acme_challenges,
            http_addr,
            https_addr,
        }
    }

    /// Get the certificate store
    pub fn cert_store(&self) -> &Arc<CertStore> {
        &self.cert_store
    }

    /// Create rustls ServerConfig with SNI resolver
    fn create_tls_config(&self) -> Arc<ServerConfig> {
        let resolver = Arc::new(SniResolver::new(self.cert_store.clone()));

        // Explicitly allow only TLS 1.2 and TLS 1.3
        // TLS 1.0/1.1 are not supported by rustls and cannot be negotiated
        let mut config = ServerConfig::builder_with_protocol_versions(&[&TLS13, &TLS12])
            .with_no_client_auth()
            .with_cert_resolver(resolver);

        // Enable ALPN for HTTP/1.1
        config.alpn_protocols = vec![b"http/1.1".to_vec()];

        Arc::new(config)
    }
}

/// Start the TLS server (HTTP + HTTPS listeners)
///
/// The request_handler receives: (request, is_https, remote_addr)
/// - is_https: true for HTTPS connections, false for HTTP
/// - remote_addr: the client's socket address
///
/// Returns handles to the spawned tasks
pub async fn start_tls_server<F, Fut>(
    cert_store: Arc<CertStore>,
    acme_challenges: Arc<AcmeChallenges>,
    http_addr: SocketAddr,
    https_addr: SocketAddr,
    request_handler: F,
) -> Result<(), String>
where
    F: Fn(Request<Incoming>, bool, SocketAddr) -> Fut + Clone + Send + Sync + 'static,
    Fut: std::future::Future<Output = Result<Response<BoxBody<Bytes, hyper::Error>>, hyper::Error>> + Send,
{
    let server = TlsServer::new(cert_store, acme_challenges.clone(), http_addr, https_addr);

    // Create TLS config
    let tls_config = server.create_tls_config();
    let tls_acceptor = TlsAcceptor::from(tls_config);

    // Start HTTP listener (port 80)
    let http_listener = TcpListener::bind(http_addr)
        .await
        .map_err(|e| format!("Failed to bind HTTP on {}: {}", http_addr, e))?;
    info!("HTTP listener started on {}", http_addr);

    // Start HTTPS listener (port 443)
    let https_listener = TcpListener::bind(https_addr)
        .await
        .map_err(|e| format!("Failed to bind HTTPS on {}: {}", https_addr, e))?;
    info!("HTTPS listener started on {}", https_addr);

    // Spawn HTTP handler (ACME challenges + admin proxy + redirect)
    let acme_challenges_http = acme_challenges.clone();
    let https_addr_for_redirect = https_addr;
    let http_handler = request_handler.clone();
    tokio::spawn(async move {
        loop {
            match http_listener.accept().await {
                Ok((stream, remote_addr)) => {
                    let challenges = acme_challenges_http.clone();
                    let redirect_addr = https_addr_for_redirect;
                    let handler = http_handler.clone();

                    tokio::spawn(async move {
                        let io = TokioIo::new(stream);
                        let service = service_fn(move |req: Request<Incoming>| {
                            let challenges = challenges.clone();
                            let handler = handler.clone();
                            async move {
                                // Check if this is an admin request - pass to main handler
                                let path = req.uri().path();
                                if path.starts_with("/_admin") {
                                    return handler(req, false, remote_addr).await;
                                }
                                // Otherwise use HTTP-specific handler (ACME + redirect)
                                handle_http_request(req, &challenges, redirect_addr).await
                            }
                        });

                        if let Err(e) = http1::Builder::new()
                            .serve_connection(io, service)
                            .with_upgrades()  // Support WebSocket upgrades for admin
                            .await
                        {
                            debug!("HTTP connection error from {}: {}", remote_addr, e);
                        }
                    });
                }
                Err(e) => {
                    error!("Failed to accept HTTP connection: {}", e);
                }
            }
        }
    });

    // Spawn HTTPS handler
    let handler = request_handler.clone();
    tokio::spawn(async move {
        loop {
            match https_listener.accept().await {
                Ok((stream, remote_addr)) => {
                    let acceptor = tls_acceptor.clone();
                    let handler = handler.clone();

                    tokio::spawn(async move {
                        // TLS handshake
                        match acceptor.accept(stream).await {
                            Ok(tls_stream) => {
                                let io = TokioIo::new(tls_stream);
                                let service = service_fn(move |req: Request<Incoming>| {
                                    let handler = handler.clone();
                                    async move {
                                        // Call the main request handler with is_https=true
                                        handler(req, true, remote_addr).await
                                    }
                                });

                                if let Err(e) = http1::Builder::new()
                                    .serve_connection(io, service)
                                    .with_upgrades()
                                    .await
                                {
                                    debug!("HTTPS connection error from {}: {}", remote_addr, e);
                                }
                            }
                            Err(e) => {
                                debug!("TLS handshake failed from {}: {}", remote_addr, e);
                            }
                        }
                    });
                }
                Err(e) => {
                    error!("Failed to accept HTTPS connection: {}", e);
                }
            }
        }
    });

    Ok(())
}

/// Handle HTTP request on port 80
///
/// - Serve ACME challenges on /.well-known/acme-challenge/{token}
/// - Redirect all other requests to HTTPS
async fn handle_http_request(
    req: Request<Incoming>,
    challenges: &AcmeChallenges,
    https_addr: SocketAddr,
) -> Result<Response<BoxBody<Bytes, hyper::Error>>, hyper::Error> {
    let path = req.uri().path();

    // ACME challenge
    if path.starts_with("/.well-known/acme-challenge/") {
        let token = path.strip_prefix("/.well-known/acme-challenge/").unwrap_or("");

        if let Some(authorization) = challenges.get(token) {
            debug!("Serving ACME challenge for token: {}", token);
            return Ok(Response::builder()
                .status(StatusCode::OK)
                .header("content-type", "text/plain")
                .body(Full::new(Bytes::from(authorization)).map_err(|never| match never {}).boxed())
                .unwrap());
        } else {
            debug!("ACME challenge not found for token: {}", token);
            return Ok(Response::builder()
                .status(StatusCode::NOT_FOUND)
                .body(Full::new(Bytes::from("Challenge not found")).map_err(|never| match never {}).boxed())
                .unwrap());
        }
    }

    // Redirect to HTTPS
    let host = req
        .headers()
        .get("host")
        .and_then(|h| h.to_str().ok())
        .unwrap_or("localhost");

    // Remove port from host if present
    let host_without_port = host.split(':').next().unwrap_or(host);

    // Construct HTTPS URL, keeping the query string
    let target = req.uri().path_and_query().map(|pq| pq.as_str()).unwrap_or("/");
    let https_url = if https_addr.port() == 443 {
        format!("https://{}{}", host_without_port, target)
    } else {
        format!("https://{}:{}{}", host_without_port, https_addr.port(), target)
    };

    debug!("Redirecting HTTP to HTTPS: {}", https_url);

    Ok(Response::builder()
        .status(StatusCode::MOVED_PERMANENTLY)
        .header("location", https_url)
        .body(Full::new(Bytes::from("Redirecting to HTTPS...")).map_err(|never| match never {}).boxed())
        .unwrap())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_tls_server_creation() {
        let cert_store = Arc::new(CertStore::new().unwrap());
        let challenges = Arc::new(AcmeChallenges::new());
        let http_addr: SocketAddr = "0.0.0.0:80".parse().unwrap();
        let https_addr: SocketAddr = "0.0.0.0:443".parse().unwrap();

        let server = TlsServer::new(cert_store, challenges, http_addr, https_addr);
        let _ = server.create_tls_config();
    }
}
