//! WAF request context
//!
//! This module provides the request context structure that holds
//! all request data needed for WAF rule evaluation.

// Response context and transformation cache for future phase 3/4 support
#![allow(dead_code)]

use super::{Transformation, WafVariable};
use quick_xml::events::Event;
use quick_xml::Reader;
use std::borrow::Cow;
use std::collections::HashMap;
use xxhash_rust::xxh3::xxh3_64;

/// A variable value with its name - using Cow for zero-copy where possible
pub type VarValue<'a> = (Cow<'a, str>, Cow<'a, str>);

/// Metadata for an uploaded file from multipart/form-data
#[derive(Debug, Clone)]
pub struct FileUpload {
    /// Field name in the form
    pub field_name: String,
    /// Original filename from Content-Disposition
    pub filename: String,
    /// Content-Type of the file
    pub content_type: Option<String>,
    /// Size of the file content in bytes
    pub size: usize,
}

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

    // File upload metadata (extracted from multipart/form-data)
    pub files: Vec<FileUpload>,
    pub files_combined_size: usize,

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
            files: Vec::new(),
            files_combined_size: 0,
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

            // Anything a rule can inspect must appear here, otherwise an attack
            // in that field skips its whole category. The URI is added raw and
            // decoded because rules match after urlDecode.
            input.push_str(&self.uri);
            input.push(' ');
            input.push_str(&percent_encoding::percent_decode_str(&self.uri).decode_utf8_lossy());
            input.push(' ');

            for (name, value) in &self.headers {
                input.push_str(name);
                input.push(' ');
                input.push_str(value);
                input.push(' ');
            }

            // Decoded argument names and values
            for (name, values) in self.args_get.iter().chain(self.args_post.iter()) {
                input.push_str(name);
                input.push(' ');
                for v in values {
                    input.push_str(v);
                    input.push(' ');
                }
            }

            for (name, value) in &self.cookies {
                input.push_str(name);
                input.push(' ');
                input.push_str(value);
                input.push(' ');
            }

            for file in &self.files {
                input.push_str(&file.filename);
                input.push(' ');
            }

            // The whole body: a cap here would let padding hide a payload
            if let Some(ref body) = self.body {
                input.push_str(&String::from_utf8_lossy(body));
            }

            self.prefilter_input = Some(input);
        }

        self.prefilter_input.as_ref().unwrap()
    }

    /// Parse POST arguments from form body
    pub fn parse_post_args(&mut self, body: &[u8], content_type: Option<&str>) {
        if let Some(ct) = content_type {
            if ct.contains("application/x-www-form-urlencoded") {
                if let Ok(body_str) = std::str::from_utf8(body) {
                    self.args_post = Self::parse_query_string(body_str);
                }
            } else if ct.contains("multipart/form-data") {
                self.parse_multipart(body, ct);
            }
        }
    }

    /// Parse multipart/form-data content
    fn parse_multipart(&mut self, body: &[u8], content_type: &str) {
        // Extract boundary from Content-Type: multipart/form-data; boundary=----WebKitFormBoundary...
        let boundary = content_type
            .split(';')
            .find_map(|part| {
                let part = part.trim();
                if part.starts_with("boundary=") {
                    Some(part[9..].trim_matches('"'))
                } else {
                    None
                }
            });

        let boundary = match boundary {
            Some(b) => b,
            None => return,
        };

        // Create boundary markers
        let boundary_marker = format!("--{}", boundary);
        let boundary_bytes = boundary_marker.as_bytes();

        // Split body into parts by boundary
        let mut pos = 0;
        let mut files_combined_size: usize = 0;

        while pos < body.len() {
            // Find start of part (after boundary)
            if let Some(start) = Self::find_subsequence(&body[pos..], boundary_bytes) {
                pos += start + boundary_bytes.len();

                // Check for end marker (--)
                if pos + 2 <= body.len() && &body[pos..pos + 2] == b"--" {
                    break;
                }

                // Skip CRLF after boundary
                if pos + 2 <= body.len() && &body[pos..pos + 2] == b"\r\n" {
                    pos += 2;
                }

                // Find the end of headers (double CRLF)
                if let Some(header_end) = Self::find_subsequence(&body[pos..], b"\r\n\r\n") {
                    let headers_section = &body[pos..pos + header_end];
                    let content_start = pos + header_end + 4;

                    // Find end of content (next boundary)
                    let content_end = if let Some(next_boundary) =
                        Self::find_subsequence(&body[content_start..], boundary_bytes)
                    {
                        // Subtract 2 for preceding \r\n
                        content_start + next_boundary.saturating_sub(2)
                    } else {
                        body.len()
                    };

                    let content_len = content_end.saturating_sub(content_start);

                    // Parse headers
                    if let Ok(headers_str) = std::str::from_utf8(headers_section) {
                        let (field_name, filename, part_content_type) =
                            Self::parse_multipart_headers(headers_str);

                        if let Some(field_name) = field_name {
                            if let Some(filename) = filename {
                                // This is a file upload
                                self.files.push(FileUpload {
                                    field_name: field_name.clone(),
                                    filename,
                                    content_type: part_content_type,
                                    size: content_len,
                                });
                                files_combined_size += content_len;
                            } else {
                                // Regular form field - add to args_post
                                if content_end > content_start {
                                    if let Ok(value) =
                                        std::str::from_utf8(&body[content_start..content_end])
                                    {
                                        self.args_post
                                            .entry(field_name)
                                            .or_default()
                                            .push(value.to_string());
                                    }
                                }
                            }
                        }
                    }

                    pos = content_end;
                } else {
                    break;
                }
            } else {
                break;
            }
        }

        self.files_combined_size = files_combined_size;
    }

    /// Parse headers from a multipart part
    fn parse_multipart_headers(headers: &str) -> (Option<String>, Option<String>, Option<String>) {
        let mut field_name = None;
        let mut filename = None;
        let mut content_type = None;

        for line in headers.lines() {
            let line_lower = line.to_lowercase();

            if line_lower.starts_with("content-disposition:") {
                // Parse: Content-Disposition: form-data; name="file"; filename="test.txt"
                for part in line.split(';') {
                    let part = part.trim();
                    if part.starts_with("name=") || part.starts_with("name =") {
                        let value = part.splitn(2, '=').nth(1).unwrap_or("");
                        field_name = Some(value.trim_matches('"').to_string());
                    } else if part.starts_with("filename=") || part.starts_with("filename =") {
                        let value = part.splitn(2, '=').nth(1).unwrap_or("");
                        filename = Some(value.trim_matches('"').to_string());
                    }
                }
            } else if line_lower.starts_with("content-type:") {
                content_type = Some(line[13..].trim().to_string());
            }
        }

        (field_name, filename, content_type)
    }

    /// Find subsequence in a byte slice
    fn find_subsequence(haystack: &[u8], needle: &[u8]) -> Option<usize> {
        haystack
            .windows(needle.len())
            .position(|window| window == needle)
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

            WafVariable::Xml(selector) => {
                // Parse XML body and extract element content
                if let Some(body) = &self.body {
                    self.extract_xml_values(body, selector)
                } else {
                    vec![]
                }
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
                vec![(
                    Cow::Borrowed("FILES_COMBINED_SIZE"),
                    Cow::Owned(self.files_combined_size.to_string()),
                )]
            }

            WafVariable::FilesNames => {
                self.files
                    .iter()
                    .map(|f| {
                        (
                            Cow::Owned(format!("FILES_NAMES:{}", f.field_name)),
                            Cow::Owned(f.filename.clone()),
                        )
                    })
                    .collect()
            }

            WafVariable::FilesSizes => {
                self.files
                    .iter()
                    .map(|f| {
                        (
                            Cow::Owned(format!("FILES_SIZES:{}", f.field_name)),
                            Cow::Owned(f.size.to_string()),
                        )
                    })
                    .collect()
            }

            WafVariable::FilesContentTypes => {
                self.files
                    .iter()
                    .filter_map(|f| {
                        f.content_type.as_ref().map(|ct| {
                            (
                                Cow::Owned(format!("FILES:{}", f.field_name)),
                                Cow::Owned(ct.clone()),
                            )
                        })
                    })
                    .collect()
            }

            // Response variables are not available in request context
            WafVariable::ResponseStatus
            | WafVariable::ResponseProtocol
            | WafVariable::ResponseHeaders
            | WafVariable::ResponseHeadersNames
            | WafVariable::ResponseHeaderByName(_)
            | WafVariable::ResponseHeaderCount(_)
            | WafVariable::ResponseContentType
            | WafVariable::ResponseContentLength
            | WafVariable::ResponseBody
            | WafVariable::ResponseBodyLength => {
                vec![]
            }
        }
    }

    /// Extract values from XML body
    ///
    /// Supports simple element name matching (e.g., "Body" matches <soap:Body>)
    /// and path-style selectors (e.g., "/Envelope/Body").
    /// Returns all text content from matching elements.
    fn extract_xml_values<'a>(&'a self, body: &'a [u8], selector: &str) -> Vec<VarValue<'a>> {
        let mut results = Vec::new();

        // Parse the selector - support both element names and simple paths
        let target_elements: Vec<&str> = if selector.starts_with('/') {
            // Path-like selector: /Envelope/Body -> ["Envelope", "Body"]
            selector.split('/').filter(|s| !s.is_empty()).collect()
        } else {
            // Simple element name
            vec![selector]
        };

        if target_elements.is_empty() {
            return results;
        }

        // Parse XML and extract matching element content
        let mut reader = Reader::from_reader(body);
        reader.config_mut().trim_text(true);

        let mut buf = Vec::new();
        let mut current_path: Vec<String> = Vec::new();
        let mut capture_text = false;
        let mut match_depth = 0;

        loop {
            match reader.read_event_into(&mut buf) {
                Ok(Event::Start(e)) => {
                    // Extract local name (without namespace prefix)
                    let name = String::from_utf8_lossy(e.local_name().as_ref()).to_string();
                    current_path.push(name.clone());

                    // Check if we should capture text from this element
                    if Self::matches_selector(&current_path, &target_elements) {
                        capture_text = true;
                        match_depth = current_path.len();
                    }
                }
                Ok(Event::End(_)) => {
                    if capture_text && current_path.len() == match_depth {
                        capture_text = false;
                    }
                    current_path.pop();
                }
                Ok(Event::Text(e)) => {
                    if capture_text {
                        if let Ok(text) = e.unescape() {
                            let text = text.trim();
                            if !text.is_empty() {
                                let var_name = format!("XML:{}", selector);
                                results.push((Cow::Owned(var_name), Cow::Owned(text.to_string())));
                            }
                        }
                    }
                }
                Ok(Event::CData(e)) => {
                    if capture_text {
                        if let Ok(text) = std::str::from_utf8(&e) {
                            let text = text.trim();
                            if !text.is_empty() {
                                let var_name = format!("XML:{}", selector);
                                results.push((Cow::Owned(var_name), Cow::Owned(text.to_string())));
                            }
                        }
                    }
                }
                Ok(Event::Eof) => break,
                Err(_) => break, // Malformed XML - stop parsing
                _ => {}
            }
            buf.clear();
        }

        results
    }

    /// Check if current path matches the selector
    fn matches_selector(current_path: &[String], target_elements: &[&str]) -> bool {
        if target_elements.len() == 1 {
            // Simple element name match - check if last element matches
            if let Some(last) = current_path.last() {
                return last.eq_ignore_ascii_case(target_elements[0]);
            }
        } else {
            // Path match - check if path ends with target elements
            if current_path.len() >= target_elements.len() {
                let start = current_path.len() - target_elements.len();
                for (i, target) in target_elements.iter().enumerate() {
                    if !current_path[start + i].eq_ignore_ascii_case(target) {
                        return false;
                    }
                }
                return true;
            }
        }
        false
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

/// Response context for WAF Phase 3/4 evaluation
///
/// Contains response data that can be inspected by WAF rules.
/// - Phase 3: Response headers only (before body inspection)
/// - Phase 4: Response headers + body (after body buffered)
#[derive(Debug, Clone)]
pub struct WafResponseContext {
    // Response status
    pub status_code: u16,
    pub protocol: String,

    // Response headers (pre-parsed)
    pub headers: Vec<(String, String)>,

    // Response body (Phase 4 only)
    pub body: Option<Vec<u8>>,
    pub body_length: usize,

    // Transaction variables (shared with request context for cross-phase scoring)
    pub tx: HashMap<String, String>,

    // Transformation cache (for memoization)
    pub transform_cache: TransformCache,

    // Cached prefilter input (lazily computed)
    prefilter_input: Option<String>,
}

impl WafResponseContext {
    /// Create a new context from response parts (Phase 3 - headers only)
    pub fn from_response_parts(
        status_code: u16,
        protocol: &str,
        headers: &[(String, String)],
    ) -> Self {
        Self {
            status_code,
            protocol: protocol.to_string(),
            headers: headers.to_vec(),
            body: None,
            body_length: 0,
            tx: HashMap::new(),
            transform_cache: TransformCache::new(),
            prefilter_input: None,
        }
    }

    /// Create context with anomaly score carried from request phases
    pub fn from_response_parts_with_score(
        status_code: u16,
        protocol: &str,
        headers: &[(String, String)],
        request_anomaly_score: i32,
    ) -> Self {
        let mut ctx = Self::from_response_parts(status_code, protocol, headers);
        if request_anomaly_score > 0 {
            ctx.set_tx("anomaly_score", request_anomaly_score.to_string());
        }
        ctx
    }

    /// Set response body (Phase 4)
    pub fn set_body(&mut self, body: &[u8]) {
        self.body_length = body.len();
        self.body = Some(body.to_vec());
        // Invalidate prefilter cache since body changed
        self.prefilter_input = None;
    }

    /// Get concatenated input for category prefiltering
    ///
    /// Lazily computes and caches a string containing inspectable values:
    /// - Response body (first 4KB)
    pub fn get_prefilter_input(&mut self) -> &str {
        if self.prefilter_input.is_none() {
            let mut input = String::with_capacity(4096);

            // The whole body: a cap here would let padding hide a payload
            if let Some(ref body) = self.body {
                input.push_str(&String::from_utf8_lossy(body));
            }

            self.prefilter_input = Some(input);
        }

        self.prefilter_input.as_ref().unwrap()
    }

    /// Get values for a response variable specification
    ///
    /// Returns a vector of (variable_name, value) pairs using Cow for zero-copy.
    pub fn get_variable(&self, var: &WafVariable) -> Vec<VarValue<'_>> {
        match var {
            WafVariable::ResponseStatus => {
                vec![(Cow::Borrowed("RESPONSE_STATUS"), Cow::Owned(self.status_code.to_string()))]
            }

            WafVariable::ResponseProtocol => {
                vec![(Cow::Borrowed("RESPONSE_PROTOCOL"), Cow::Borrowed(&self.protocol))]
            }

            WafVariable::ResponseHeaders => self
                .headers
                .iter()
                .map(|(k, v)| (Cow::Owned(format!("RESPONSE_HEADERS:{}", k)), Cow::Borrowed(v.as_str())))
                .collect(),

            WafVariable::ResponseHeadersNames => self
                .headers
                .iter()
                .map(|(k, _)| (Cow::Borrowed("RESPONSE_HEADERS_NAMES"), Cow::Borrowed(k.as_str())))
                .collect(),

            WafVariable::ResponseHeaderByName(name) => {
                self.headers
                    .iter()
                    .filter(|(k, _)| k.eq_ignore_ascii_case(name))
                    .map(|(k, v)| (Cow::Owned(format!("RESPONSE_HEADERS:{}", k)), Cow::Borrowed(v.as_str())))
                    .collect()
            }

            WafVariable::ResponseHeaderCount(name) => {
                let count = self.headers
                    .iter()
                    .filter(|(k, _)| k.eq_ignore_ascii_case(name))
                    .count();
                vec![(Cow::Owned(format!("&RESPONSE_HEADERS:{}", name)), Cow::Owned(count.to_string()))]
            }

            WafVariable::ResponseContentType => {
                self.headers
                    .iter()
                    .find(|(k, _)| k.eq_ignore_ascii_case("content-type"))
                    .map(|(_, v)| vec![(Cow::Borrowed("RESPONSE_CONTENT_TYPE"), Cow::Borrowed(v.as_str()))])
                    .unwrap_or_default()
            }

            WafVariable::ResponseContentLength => {
                self.headers
                    .iter()
                    .find(|(k, _)| k.eq_ignore_ascii_case("content-length"))
                    .map(|(_, v)| vec![(Cow::Borrowed("RESPONSE_CONTENT_LENGTH"), Cow::Borrowed(v.as_str()))])
                    .unwrap_or_else(|| vec![(Cow::Borrowed("RESPONSE_CONTENT_LENGTH"), Cow::Owned(self.body_length.to_string()))])
            }

            WafVariable::ResponseBody => {
                if let Some(ref body) = self.body {
                    let body_str = String::from_utf8_lossy(body);
                    vec![(Cow::Borrowed("RESPONSE_BODY"), body_str)]
                } else {
                    vec![]
                }
            }

            WafVariable::ResponseBodyLength => {
                vec![(Cow::Borrowed("RESPONSE_BODY_LENGTH"), Cow::Owned(self.body_length.to_string()))]
            }

            WafVariable::Tx(name) => {
                if let Some(v) = self.tx.get(name) {
                    vec![(Cow::Owned(format!("TX:{}", name)), Cow::Borrowed(v.as_str()))]
                } else {
                    vec![]
                }
            }

            // Request-phase variables are not available in response context
            _ => vec![],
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

    /// Set the anomaly score (for carrying from request phases)
    pub fn set_anomaly_score(&mut self, score: i32) {
        self.set_tx("anomaly_score", score.to_string());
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

    #[test]
    fn test_parse_multipart() {
        let mut ctx = WafRequestContext::from_headers("POST", "/upload", &[], "1.2.3.4");

        // Create a multipart body
        let body = b"--boundary123\r\n\
Content-Disposition: form-data; name=\"description\"\r\n\r\n\
Test file upload\r\n\
--boundary123\r\n\
Content-Disposition: form-data; name=\"file\"; filename=\"test.txt\"\r\n\
Content-Type: text/plain\r\n\r\n\
Hello World!\r\n\
--boundary123\r\n\
Content-Disposition: form-data; name=\"image\"; filename=\"photo.jpg\"\r\n\
Content-Type: image/jpeg\r\n\r\n\
JPEG DATA HERE\r\n\
--boundary123--\r\n";

        ctx.parse_post_args(body, Some("multipart/form-data; boundary=boundary123"));

        // Check regular form field was parsed
        assert_eq!(
            ctx.args_post.get("description"),
            Some(&vec!["Test file upload".to_string()])
        );

        // Check files were parsed
        assert_eq!(ctx.files.len(), 2);

        // First file
        assert_eq!(ctx.files[0].field_name, "file");
        assert_eq!(ctx.files[0].filename, "test.txt");
        assert_eq!(ctx.files[0].content_type, Some("text/plain".to_string()));
        assert_eq!(ctx.files[0].size, 12); // "Hello World!"

        // Second file
        assert_eq!(ctx.files[1].field_name, "image");
        assert_eq!(ctx.files[1].filename, "photo.jpg");
        assert_eq!(ctx.files[1].content_type, Some("image/jpeg".to_string()));

        // Combined size
        assert_eq!(ctx.files_combined_size, ctx.files[0].size + ctx.files[1].size);
    }

    #[test]
    fn test_files_combined_size_variable() {
        let mut ctx = WafRequestContext::from_headers("POST", "/upload", &[], "1.2.3.4");

        // Add some files manually
        ctx.files = vec![
            FileUpload {
                field_name: "file1".to_string(),
                filename: "a.txt".to_string(),
                content_type: Some("text/plain".to_string()),
                size: 100,
            },
            FileUpload {
                field_name: "file2".to_string(),
                filename: "b.txt".to_string(),
                content_type: None,
                size: 200,
            },
        ];
        ctx.files_combined_size = 300;

        // Test FILES_COMBINED_SIZE variable
        let values = ctx.get_variable(&WafVariable::FilesCombinedSize);
        assert_eq!(values.len(), 1);
        assert_eq!(values[0].1.as_ref(), "300");

        // Test FILES_NAMES variable
        let values = ctx.get_variable(&WafVariable::FilesNames);
        assert_eq!(values.len(), 2);
        assert_eq!(values[0].1.as_ref(), "a.txt");
        assert_eq!(values[1].1.as_ref(), "b.txt");

        // Test FILES_SIZES variable
        let values = ctx.get_variable(&WafVariable::FilesSizes);
        assert_eq!(values.len(), 2);
        assert_eq!(values[0].1.as_ref(), "100");
        assert_eq!(values[1].1.as_ref(), "200");
    }
}
