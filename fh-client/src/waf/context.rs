//! WAF request context
//!
//! This module provides the request context structure that holds
//! all request data needed for WAF rule evaluation.

use super::{Transformation, WafVariable};
use std::borrow::Cow;
use std::collections::HashMap;
use xxhash_rust::xxh3::xxh3_64;

/// A variable value with its name - using Cow for zero-copy where possible
pub type VarValue<'a> = (Cow<'a, str>, Cow<'a, str>);

/// Cache for transformation results
///
/// Memoizes (value_hash, transforms_hash) -> transformed_value
/// to avoid re-computing the same transformations repeatedly.
#[derive(Debug, Clone, Default)]
pub struct TransformCache {
    cache: HashMap<u64, String>,
}

impl TransformCache {
    /// Create a new transform cache
    pub fn new() -> Self {
        Self {
            cache: HashMap::with_capacity(64),
        }
    }

    /// Get cached transformation result
    #[inline]
    pub fn get(&self, key: u64) -> Option<&String> {
        self.cache.get(&key)
    }

    /// Store a transformation result
    #[inline]
    pub fn put(&mut self, key: u64, value: String) {
        self.cache.insert(key, value);
    }

    /// Compute cache key for a value + transformation chain
    #[inline]
    pub fn compute_key(value: &str, transforms: &[Transformation]) -> u64 {
        // Use xxh3 for fast hashing
        let mut data = Vec::with_capacity(value.len() + transforms.len() * 2);
        data.extend_from_slice(value.as_bytes());

        // Add transform IDs to hash
        for t in transforms {
            data.push(*t as u8);
        }

        xxh3_64(&data)
    }

    /// Clear the cache (for reuse between requests)
    pub fn clear(&mut self) {
        self.cache.clear();
    }
}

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

    // Transformation cache (for memoization)
    pub transform_cache: TransformCache,

    // Cached prefilter input (lazily computed)
    prefilter_input: Option<String>,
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
            transform_cache: TransformCache::new(),
            prefilter_input: None,
        }
    }

    /// Set request body (Phase 2)
    pub fn set_body(&mut self, body: &[u8]) {
        self.body_length = body.len();
        self.body = Some(body.to_vec());
        // Invalidate prefilter cache since body changed
        self.prefilter_input = None;
    }

    /// Get concatenated input for category prefiltering
    ///
    /// Lazily computes and caches a string containing all attackable values:
    /// - Query string
    /// - All GET and POST argument values
    /// - Cookie values
    /// - Request body (first 4KB)
    ///
    /// This is used by the category prefilter to quickly determine if
    /// a category's rules should be evaluated.
    pub fn get_prefilter_input(&mut self) -> &str {
        if self.prefilter_input.is_none() {
            let mut input = String::with_capacity(4096);

            // Add query string
            if let Some(ref qs) = self.query_string {
                input.push_str(qs);
                input.push(' ');
            }

            // Add all GET argument values
            for values in self.args_get.values() {
                for v in values {
                    input.push_str(v);
                    input.push(' ');
                }
            }

            // Add all POST argument values
            for values in self.args_post.values() {
                for v in values {
                    input.push_str(v);
                    input.push(' ');
                }
            }

            // Add cookie values
            for v in self.cookies.values() {
                input.push_str(v);
                input.push(' ');
            }

            // Add first 4KB of body (if text)
            if let Some(ref body) = self.body {
                let max_len = body.len().min(4096);
                if let Ok(body_str) = std::str::from_utf8(&body[..max_len]) {
                    input.push_str(body_str);
                }
            }

            self.prefilter_input = Some(input);
        }

        self.prefilter_input.as_ref().unwrap()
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
    /// Returns a vector of (variable_name, value) pairs using Cow for zero-copy.
    pub fn get_variable(&self, var: &WafVariable) -> Vec<VarValue<'_>> {
        match var {
            WafVariable::RequestMethod => {
                vec![(Cow::Borrowed("REQUEST_METHOD"), Cow::Borrowed(&self.method))]
            }

            WafVariable::RequestUri => {
                vec![(Cow::Borrowed("REQUEST_URI"), Cow::Borrowed(&self.uri))]
            }

            WafVariable::RequestUriRaw => {
                vec![(Cow::Borrowed("REQUEST_URI_RAW"), Cow::Borrowed(&self.uri_raw))]
            }

            WafVariable::QueryString => {
                if let Some(ref qs) = self.query_string {
                    vec![(Cow::Borrowed("QUERY_STRING"), Cow::Borrowed(qs))]
                } else {
                    vec![]
                }
            }

            WafVariable::RequestFilename => {
                vec![(Cow::Borrowed("REQUEST_FILENAME"), Cow::Borrowed(&self.path))]
            }

            WafVariable::RequestBasename => {
                let basename = self.path.rsplit('/').next().unwrap_or(&self.path);
                vec![(Cow::Borrowed("REQUEST_BASENAME"), Cow::Borrowed(basename))]
            }

            WafVariable::RequestProtocol => {
                vec![(Cow::Borrowed("REQUEST_PROTOCOL"), Cow::Borrowed(&self.protocol))]
            }

            WafVariable::RequestLine => {
                // Build the full HTTP request line: "METHOD /path HTTP/version"
                let line = format!("{} {} {}", self.method, self.uri_raw, self.protocol);
                vec![(Cow::Borrowed("REQUEST_LINE"), Cow::Owned(line))]
            }

            WafVariable::RequestHeaders => self
                .headers
                .iter()
                .map(|(k, v)| (Cow::Owned(format!("REQUEST_HEADERS:{}", k)), Cow::Borrowed(v.as_str())))
                .collect(),

            WafVariable::RequestHeadersNames => self
                .headers
                .iter()
                .map(|(k, _)| (Cow::Borrowed("REQUEST_HEADERS_NAMES"), Cow::Borrowed(k.as_str())))
                .collect(),

            WafVariable::RequestHeaderByName(name) => {
                self.headers
                    .iter()
                    .filter(|(k, _)| k.eq_ignore_ascii_case(name))
                    .map(|(k, v)| (Cow::Owned(format!("REQUEST_HEADERS:{}", k)), Cow::Borrowed(v.as_str())))
                    .collect()
            }

            WafVariable::RequestHeaderCount(name) => {
                // Count how many headers match this name (case-insensitive)
                let count = self.headers
                    .iter()
                    .filter(|(k, _)| k.eq_ignore_ascii_case(name))
                    .count();
                vec![(Cow::Owned(format!("&REQUEST_HEADERS:{}", name)), Cow::Owned(count.to_string()))]
            }

            WafVariable::RequestCookies => self
                .cookies
                .iter()
                .map(|(k, v)| (Cow::Owned(format!("REQUEST_COOKIES:{}", k)), Cow::Borrowed(v.as_str())))
                .collect(),

            WafVariable::RequestCookiesNames => self
                .cookies
                .keys()
                .map(|k| (Cow::Borrowed("REQUEST_COOKIES_NAMES"), Cow::Borrowed(k.as_str())))
                .collect(),

            WafVariable::RequestCookieByName(name) => {
                if let Some(v) = self.cookies.get(name) {
                    vec![(Cow::Owned(format!("REQUEST_COOKIES:{}", name)), Cow::Borrowed(v.as_str()))]
                } else {
                    vec![]
                }
            }

            WafVariable::Args => {
                let mut result = Vec::new();

                for (k, values) in &self.args_get {
                    for v in values {
                        result.push((Cow::Owned(format!("ARGS:{}", k)), Cow::Borrowed(v.as_str())));
                    }
                }

                for (k, values) in &self.args_post {
                    for v in values {
                        result.push((Cow::Owned(format!("ARGS:{}", k)), Cow::Borrowed(v.as_str())));
                    }
                }

                result
            }

            WafVariable::ArgsGet => self
                .args_get
                .iter()
                .flat_map(|(k, vs)| vs.iter().map(move |v| (Cow::Owned(format!("ARGS_GET:{}", k)), Cow::Borrowed(v.as_str()))))
                .collect(),

            WafVariable::ArgsPost => self
                .args_post
                .iter()
                .flat_map(|(k, vs)| {
                    vs.iter().map(move |v| (Cow::Owned(format!("ARGS_POST:{}", k)), Cow::Borrowed(v.as_str())))
                })
                .collect(),

            WafVariable::ArgsByName(name) => {
                let mut result = Vec::new();

                if let Some(values) = self.args_get.get(name) {
                    for v in values {
                        result.push((Cow::Owned(format!("ARGS:{}", name)), Cow::Borrowed(v.as_str())));
                    }
                }

                if let Some(values) = self.args_post.get(name) {
                    for v in values {
                        result.push((Cow::Owned(format!("ARGS:{}", name)), Cow::Borrowed(v.as_str())));
                    }
                }

                result
            }

            WafVariable::ArgsNames => {
                let mut names: Vec<_> = self.args_get.keys().chain(self.args_post.keys()).collect();
                names.dedup();
                names
                    .into_iter()
                    .map(|k| (Cow::Borrowed("ARGS_NAMES"), Cow::Borrowed(k.as_str())))
                    .collect()
            }

            WafVariable::ArgsGetNames => self
                .args_get
                .keys()
                .map(|k| (Cow::Borrowed("ARGS_GET_NAMES"), Cow::Borrowed(k.as_str())))
                .collect(),

            WafVariable::ArgsPostNames => self
                .args_post
                .keys()
                .map(|k| (Cow::Borrowed("ARGS_POST_NAMES"), Cow::Borrowed(k.as_str())))
                .collect(),

            WafVariable::RequestBody => {
                if let Some(ref body) = self.body {
                    let body_str = String::from_utf8_lossy(body);
                    vec![(Cow::Borrowed("REQUEST_BODY"), body_str)]
                } else {
                    vec![]
                }
            }

            WafVariable::RequestBodyLength => {
                vec![(Cow::Borrowed("REQUEST_BODY_LENGTH"), Cow::Owned(self.body_length.to_string()))]
            }

            WafVariable::RemoteAddr => {
                vec![(Cow::Borrowed("REMOTE_ADDR"), Cow::Borrowed(&self.remote_addr))]
            }

            WafVariable::RemotePort => {
                vec![(Cow::Borrowed("REMOTE_PORT"), Cow::Owned(self.remote_port.to_string()))]
            }

            WafVariable::Tx(name) => {
                if let Some(v) = self.tx.get(name) {
                    vec![(Cow::Owned(format!("TX:{}", name)), Cow::Borrowed(v.as_str()))]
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
                vec![(Cow::Borrowed("ARGS_COMBINED_SIZE"), Cow::Owned(size.to_string()))]
            }

            WafVariable::FilesCombinedSize => {
                // File upload handling not implemented yet
                vec![(Cow::Borrowed("FILES_COMBINED_SIZE"), Cow::Borrowed("0"))]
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
