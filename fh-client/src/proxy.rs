use bytes::Bytes;
use http_body_util::{combinators::BoxBody, BodyExt, Empty, Full};
use hyper::body::Incoming;
use hyper::header::{HeaderName, HeaderValue, HOST};
use hyper::{Request, Response, StatusCode, Uri};
use hyper_util::client::legacy::Client;
use hyper_util::rt::TokioExecutor;
use std::str::FromStr;
use tracing::debug;

use crate::config::RouteConfig;

/// Headers that should not be forwarded (hop-by-hop headers)
const HOP_BY_HOP_HEADERS: &[&str] = &[
    "connection",
    "keep-alive",
    "proxy-authenticate",
    "proxy-authorization",
    "te",
    "trailers",
    "transfer-encoding",
    "upgrade",
];

/// Check if a header is a hop-by-hop header
fn is_hop_by_hop(header: &str) -> bool {
    HOP_BY_HOP_HEADERS
        .iter()
        .any(|h| h.eq_ignore_ascii_case(header))
}

/// Create a simple error response
pub fn error_response(status: StatusCode, message: &str) -> Response<BoxBody<Bytes, hyper::Error>> {
    Response::builder()
        .status(status)
        .body(
            Full::new(Bytes::from(message.to_string()))
                .map_err(|never| match never {})
                .boxed(),
        )
        .unwrap()
}

/// Create an empty response
pub fn empty_response(status: StatusCode) -> Response<BoxBody<Bytes, hyper::Error>> {
    Response::builder()
        .status(status)
        .body(Empty::<Bytes>::new().map_err(|never| match never {}).boxed())
        .unwrap()
}

/// Proxy an HTTP request to an upstream server
pub async fn proxy_request(
    mut req: Request<Incoming>,
    route: &RouteConfig,
) -> Result<Response<BoxBody<Bytes, hyper::Error>>, Box<dyn std::error::Error + Send + Sync>> {
    // Parse upstream URL
    let upstream_uri: Uri = route.upstream.parse()?;
    let upstream_host = upstream_uri.host().ok_or("No host in upstream URL")?;
    let upstream_port = upstream_uri.port_u16().unwrap_or(80);

    // Build the new URI
    let path_and_query = req
        .uri()
        .path_and_query()
        .map(|pq| pq.as_str())
        .unwrap_or("/");

    let new_uri = format!(
        "{}://{}:{}{}",
        upstream_uri.scheme_str().unwrap_or("http"),
        upstream_host,
        upstream_port,
        path_and_query
    );

    debug!("Proxying request to: {}", new_uri);

    // Update the request URI
    *req.uri_mut() = Uri::from_str(&new_uri)?;

    // Update the Host header
    req.headers_mut().insert(
        HOST,
        HeaderValue::from_str(&format!("{}:{}", upstream_host, upstream_port))?,
    );

    // Remove hop-by-hop headers
    let headers_to_remove: Vec<HeaderName> = req
        .headers()
        .keys()
        .filter(|k| is_hop_by_hop(k.as_str()))
        .cloned()
        .collect();

    for header in headers_to_remove {
        req.headers_mut().remove(&header);
    }

    // Create HTTP client
    let client: Client<_, Incoming> =
        Client::builder(TokioExecutor::new()).build_http();

    // Forward the request
    let response = client.request(req).await?;

    // Build the response, removing hop-by-hop headers
    let (parts, body) = response.into_parts();
    let mut builder = Response::builder().status(parts.status);

    for (key, value) in parts.headers.iter() {
        if !is_hop_by_hop(key.as_str()) {
            builder = builder.header(key, value);
        }
    }

    let response = builder.body(body.map_err(|e| e).boxed())?;

    Ok(response)
}
