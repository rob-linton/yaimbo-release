//! WAF request context
//!
//! This module provides the request context structure that holds
//! all request data needed for WAF rule evaluation.

use super::WafVariable;
use std::collections::HashMap;

/// Request context for WAF evaluation
///
/// Contains all request data that can be inspected by WAF rules.
/// Built incrementally as request processing progresses:
/// - Phase 1: Headers only (before body read)
/// - Phase 2: Headers + body (after body buffered)
#[derive(Debug, Clone)]
pub struct WafRequestContext {
    // Request line
    pub method: String,
    pub uri: String,
    pub uri_raw: String,
    pub query_string: Option<String>,
    pub path: String,
    pub protocol: String,

    // Headers (pre-parsed)
    pub headers: Vec<(String, String)>,
    pub cookies: HashMap<String, String>,

    // Arguments (pre-parsed)
    pub args_get: HashMap<String, Vec<String>>,
    pub args_post: HashMap<String, Vec<String>>,

    // Body (Phase 2 only)
    pub body: Option<Vec<u8>>,
    pub body_length: usize,

    // Connection
    pub remote_addr: String,
    pub remote_port: u16,

    // Transaction variables (for scoring/chaining)
    pub tx: HashMap<String, String>,
}

impl WafRequestContext {
    /// Create a new context from request headers (Phase 1)
    pub fn from_headers(
        method: &str,
        uri: &str,
        headers: &[(String, String)],
        remote_addr: &str,
    ) -> Self {
        // Parse query string from URI
        let (path, query_string) = if let Some(qpos) = uri.find('?') {
            (uri[..qpos].to_string(), Some(uri[qpos + 1..].to_string()))
        } else {
            (uri.to_string(), None)
        };

        // Parse cookies from Cookie header
        let cookies = Self::parse_cookies(headers);

        // Parse GET args from query string
        let args_get = query_string
            .as_ref()
            .map(|qs| Self::parse_query_string(qs))
            .unwrap_or_default();

        Self {
            method: method.to_string(),
            uri: uri.to_string(),
            uri_raw: uri.to_string(),
            query_string,
            path,
            protocol: "HTTP/1.1".to_string(),
            headers: headers.to_vec(),
            cookies,
            args_get,
            args_post: HashMap::new(),
            body: None,
            body_length: 0,
            remote_addr: remote_addr.to_string(),
            remote_port: 0,
            tx: HashMap::new(),
        }
    }

    /// Set request body (Phase 2)
    pub fn set_body(&mut self, body: &[u8]) {
        self.body_length = body.len();
        self.body = Some(body.to_vec());
    }

    /// Parse POST arguments from form body
    pub fn parse_post_args(&mut self, body: &[u8], content_type: Option<&str>) {
        // Only parse application/x-www-form-urlencoded
        if let Some(ct) = content_type {
            if ct.contains("application/x-www-form-urlencoded") {
                if let Ok(body_str) = std::str::from_utf8(body) {
                    self.args_post = Self::parse_query_string(body_str);
                }
            }
        }
    }

    /// Parse query string into key-value pairs
    fn parse_query_string(qs: &str) -> HashMap<String, Vec<String>> {
        let mut result: HashMap<String, Vec<String>> = HashMap::new();

        for part in qs.split('&') {
            if part.is_empty() {
                continue;
            }

            let (key, value) = if let Some(eq_pos) = part.find('=') {
                let key = percent_encoding::percent_decode_str(&part[..eq_pos])
                    .decode_utf8_lossy()
                    .into_owned();
                let value = percent_encoding::percent_decode_str(&part[eq_pos + 1..])
                    .decode_utf8_lossy()
                    .into_owned();
                (key, value)
            } else {
                let key = percent_encoding::percent_decode_str(part)
                    .decode_utf8_lossy()
                    .into_owned();
                (key, String::new())
            };

            result.entry(key).or_default().push(value);
        }

        result
    }

    /// Parse cookies from Cookie header
    fn parse_cookies(headers: &[(String, String)]) -> HashMap<String, String> {
        let mut cookies = HashMap::new();

        for (name, value) in headers {
            if name.eq_ignore_ascii_case("cookie") {
                for cookie in value.split(';') {
                    let cookie = cookie.trim();
                    if let Some(eq_pos) = cookie.find('=') {
                        let key = cookie[..eq_pos].trim().to_string();
                        let val = cookie[eq_pos + 1..].trim().to_string();
                        cookies.insert(key, val);
                    }
                }
            }
        }

        cookies
    }

    /// Get values for a variable specification
    ///
    /// Returns a vector of (variable_name, value) pairs.
    pub fn get_variable(&self, var: &WafVariable) -> Vec<(String, String)> {
        match var {
            WafVariable::RequestMethod => {
                vec![("REQUEST_METHOD".to_string(), self.method.clone())]
            }

            WafVariable::RequestUri => {
                vec![("REQUEST_URI".to_string(), self.uri.clone())]
            }

            WafVariable::RequestUriRaw => {
                vec![("REQUEST_URI_RAW".to_string(), self.uri_raw.clone())]
            }

            WafVariable::QueryString => {
                if let Some(ref qs) = self.query_string {
                    vec![("QUERY_STRING".to_string(), qs.clone())]
                } else {
                    vec![]
                }
            }

            WafVariable::RequestFilename => {
                vec![("REQUEST_FILENAME".to_string(), self.path.clone())]
            }

            WafVariable::RequestBasename => {
                let basename = self.path.rsplit('/').next().unwrap_or(&self.path);
                vec![("REQUEST_BASENAME".to_string(), basename.to_string())]
            }

            WafVariable::RequestProtocol => {
                vec![("REQUEST_PROTOCOL".to_string(), self.protocol.clone())]
            }

            WafVariable::RequestHeaders => self
                .headers
                .iter()
                .map(|(k, v)| (format!("REQUEST_HEADERS:{}", k), v.clone()))
                .collect(),

            WafVariable::RequestHeadersNames => self
                .headers
                .iter()
                .map(|(k, _)| ("REQUEST_HEADERS_NAMES".to_string(), k.clone()))
                .collect(),

            WafVariable::RequestHeaderByName(name) => {
                self.headers
                    .iter()
                    .filter(|(k, _)| k.eq_ignore_ascii_case(name))
                    .map(|(k, v)| (format!("REQUEST_HEADERS:{}", k), v.clone()))
                    .collect()
            }

            WafVariable::RequestCookies => self
                .cookies
                .iter()
                .map(|(k, v)| (format!("REQUEST_COOKIES:{}", k), v.clone()))
                .collect(),

            WafVariable::RequestCookiesNames => self
                .cookies
                .keys()
                .map(|k| ("REQUEST_COOKIES_NAMES".to_string(), k.clone()))
                .collect(),

            WafVariable::RequestCookieByName(name) => {
                if let Some(v) = self.cookies.get(name) {
                    vec![(format!("REQUEST_COOKIES:{}", name), v.clone())]
                } else {
                    vec![]
                }
            }

            WafVariable::Args => {
                let mut result = Vec::new();

                for (k, values) in &self.args_get {
                    for v in values {
                        result.push((format!("ARGS:{}", k), v.clone()));
                    }
                }

                for (k, values) in &self.args_post {
                    for v in values {
                        result.push((format!("ARGS:{}", k), v.clone()));
                    }
                }

                result
            }

            WafVariable::ArgsGet => self
                .args_get
                .iter()
                .flat_map(|(k, vs)| vs.iter().map(move |v| (format!("ARGS_GET:{}", k), v.clone())))
                .collect(),

            WafVariable::ArgsPost => self
                .args_post
                .iter()
                .flat_map(|(k, vs)| {
                    vs.iter().map(move |v| (format!("ARGS_POST:{}", k), v.clone()))
                })
                .collect(),

            WafVariable::ArgsByName(name) => {
                let mut result = Vec::new();

                if let Some(values) = self.args_get.get(name) {
                    for v in values {
                        result.push((format!("ARGS:{}", name), v.clone()));
                    }
                }

                if let Some(values) = self.args_post.get(name) {
                    for v in values {
                        result.push((format!("ARGS:{}", name), v.clone()));
                    }
                }

                result
            }

            WafVariable::ArgsNames => {
                let mut names: Vec<_> = self.args_get.keys().chain(self.args_post.keys()).collect();
                names.dedup();
                names
                    .into_iter()
                    .map(|k| ("ARGS_NAMES".to_string(), k.clone()))
                    .collect()
            }

            WafVariable::ArgsGetNames => self
                .args_get
                .keys()
                .map(|k| ("ARGS_GET_NAMES".to_string(), k.clone()))
                .collect(),

            WafVariable::ArgsPostNames => self
                .args_post
                .keys()
                .map(|k| ("ARGS_POST_NAMES".to_string(), k.clone()))
                .collect(),

            WafVariable::RequestBody => {
                if let Some(ref body) = self.body {
                    let body_str = String::from_utf8_lossy(body).into_owned();
                    vec![("REQUEST_BODY".to_string(), body_str)]
                } else {
                    vec![]
                }
            }

            WafVariable::RequestBodyLength => {
                vec![("REQUEST_BODY_LENGTH".to_string(), self.body_length.to_string())]
            }

            WafVariable::RemoteAddr => {
                vec![("REMOTE_ADDR".to_string(), self.remote_addr.clone())]
            }

            WafVariable::RemotePort => {
                vec![("REMOTE_PORT".to_string(), self.remote_port.to_string())]
            }

            WafVariable::Tx(name) => {
                if let Some(v) = self.tx.get(name) {
                    vec![(format!("TX:{}", name), v.clone())]
                } else {
                    vec![]
                }
            }

            WafVariable::Xml(_xpath) => {
                // XML parsing not implemented yet
                vec![]
            }

            WafVariable::ArgsCombinedSize => {
                let size: usize = self
                    .args_get
                    .values()
                    .chain(self.args_post.values())
                    .flat_map(|vs| vs.iter())
                    .map(|v| v.len())
                    .sum();
                vec![("ARGS_COMBINED_SIZE".to_string(), size.to_string())]
            }

            WafVariable::FilesCombinedSize => {
                // File upload handling not implemented yet
                vec![("FILES_COMBINED_SIZE".to_string(), "0".to_string())]
            }
        }
    }

    /// Set a transaction variable
    pub fn set_tx(&mut self, name: &str, value: String) {
        self.tx.insert(name.to_string(), value);
    }

    /// Get the anomaly score from transaction variables
    pub fn get_anomaly_score(&self) -> i32 {
        self.tx
            .get("anomaly_score")
            .and_then(|s| s.parse().ok())
            .unwrap_or(0)
    }

    /// Add to the anomaly score
    pub fn add_anomaly_score(&mut self, delta: i32) {
        let current = self.get_anomaly_score();
        self.set_tx("anomaly_score", (current + delta).to_string());
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_from_headers() {
        let headers = vec![
            ("Host".to_string(), "example.com".to_string()),
            ("User-Agent".to_string(), "Mozilla/5.0".to_string()),
            ("Cookie".to_string(), "session=abc123; user=test".to_string()),
        ];

        let ctx = WafRequestContext::from_headers("GET", "/api/users?id=1&name=test", &headers, "192.168.1.1");

        assert_eq!(ctx.method, "GET");
        assert_eq!(ctx.path, "/api/users");
        assert_eq!(ctx.query_string, Some("id=1&name=test".to_string()));
        assert_eq!(ctx.cookies.get("session"), Some(&"abc123".to_string()));
        assert_eq!(ctx.cookies.get("user"), Some(&"test".to_string()));
        assert_eq!(ctx.args_get.get("id"), Some(&vec!["1".to_string()]));
        assert_eq!(ctx.args_get.get("name"), Some(&vec!["test".to_string()]));
    }

    #[test]
    fn test_get_variable() {
        let headers = vec![
            ("Host".to_string(), "example.com".to_string()),
            ("X-Custom".to_string(), "value".to_string()),
        ];

        let ctx = WafRequestContext::from_headers("POST", "/login", &headers, "10.0.0.1");

        // Test method
        let method = ctx.get_variable(&WafVariable::RequestMethod);
        assert_eq!(method.len(), 1);
        assert_eq!(method[0].1, "POST");

        // Test headers
        let all_headers = ctx.get_variable(&WafVariable::RequestHeaders);
        assert_eq!(all_headers.len(), 2);

        // Test specific header
        let host = ctx.get_variable(&WafVariable::RequestHeaderByName("Host".to_string()));
        assert_eq!(host.len(), 1);
        assert_eq!(host[0].1, "example.com");
    }

    #[test]
    fn test_anomaly_score() {
        let mut ctx = WafRequestContext::from_headers("GET", "/", &[], "1.2.3.4");

        assert_eq!(ctx.get_anomaly_score(), 0);

        ctx.add_anomaly_score(5);
        assert_eq!(ctx.get_anomaly_score(), 5);

        ctx.add_anomaly_score(3);
        assert_eq!(ctx.get_anomaly_score(), 8);
    }

    #[test]
    fn test_parse_post_args() {
        let mut ctx = WafRequestContext::from_headers("POST", "/login", &[], "1.2.3.4");

        ctx.parse_post_args(
            b"username=admin&password=secret",
            Some("application/x-www-form-urlencoded"),
        );

        assert_eq!(
            ctx.args_post.get("username"),
            Some(&vec!["admin".to_string()])
        );
        assert_eq!(
            ctx.args_post.get("password"),
            Some(&vec!["secret".to_string()])
        );
    }
}
