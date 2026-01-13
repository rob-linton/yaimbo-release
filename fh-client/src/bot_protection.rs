//! Bot protection module for automated threat detection.
//!
//! Provides signature-based blocking of malicious bots using:
//! - User-Agent pattern matching (glob patterns)
//! - Path prefix and regex matching
//! - Header-based rules
//!
//! Categories are derived from honeypot analysis and can be
//! enabled/disabled per tenant via Redis configuration.

// BotCategory metadata fields and PathMatcher for future admin dashboard
#![allow(dead_code)]

use globset::{GlobBuilder, GlobMatcher};
use regex::Regex;
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use tracing::{info, warn};

/// Performance impact level for a bot protection category
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum PerformanceImpact {
    /// Simple string/prefix match, <1μs per request
    Low,
    /// Multiple pattern matches or regex, 1-10μs per request
    Medium,
    /// Complex regex or multiple header inspections, 10-50μs per request
    High,
}

impl Default for PerformanceImpact {
    fn default() -> Self {
        PerformanceImpact::Low
    }
}

/// Path matching strategies
#[derive(Debug)]
pub enum PathMatcher {
    /// Exact path match
    Exact(String),
    /// Path prefix match (e.g., "/admin" matches "/admin/users")
    Prefix(String),
    /// Regex pattern match
    Regex(Regex),
    /// Contains substring anywhere in path
    Contains(String),
}

impl PathMatcher {
    /// Check if path matches this pattern
    pub fn matches(&self, path: &str) -> bool {
        match self {
            PathMatcher::Exact(pattern) => path == pattern,
            PathMatcher::Prefix(prefix) => path.starts_with(prefix),
            PathMatcher::Regex(regex) => regex.is_match(path),
            PathMatcher::Contains(substring) => path.contains(substring),
        }
    }

    /// Parse a path pattern string into a PathMatcher
    /// Patterns:
    /// - "/exact/path" - exact match (no wildcards)
    /// - "/prefix/*" - prefix match (ends with /*)
    /// - "/regex/.*pattern/" - regex (wrapped in /)
    /// - "*substring*" - contains (wrapped in *)
    pub fn parse(pattern: &str) -> Option<Self> {
        let pattern = pattern.trim();
        if pattern.is_empty() {
            return None;
        }

        // Regex pattern: /pattern/
        if pattern.starts_with('/') && pattern.ends_with('/') && pattern.len() > 2 {
            // Check if this is actually a regex (contains regex metacharacters)
            let inner = &pattern[1..pattern.len() - 1];
            if inner.contains('*') || inner.contains('+') || inner.contains('?')
                || inner.contains('[') || inner.contains('(') || inner.contains('|')
                || inner.contains('.') || inner.contains('^') || inner.contains('$') {
                match Regex::new(inner) {
                    Ok(regex) => return Some(PathMatcher::Regex(regex)),
                    Err(e) => {
                        warn!("Invalid regex pattern '{}': {}", inner, e);
                        return None;
                    }
                }
            }
        }

        // Contains pattern: *substring*
        if pattern.starts_with('*') && pattern.ends_with('*') && pattern.len() > 2 {
            let substring = pattern[1..pattern.len() - 1].to_string();
            return Some(PathMatcher::Contains(substring));
        }

        // Prefix pattern: /path/*
        if pattern.ends_with("/*") {
            let prefix = pattern[..pattern.len() - 1].to_string(); // Keep trailing /
            return Some(PathMatcher::Prefix(prefix));
        }

        // Prefix pattern: /path* (without trailing slash)
        if pattern.ends_with('*') {
            let prefix = pattern[..pattern.len() - 1].to_string();
            return Some(PathMatcher::Prefix(prefix));
        }

        // Default: exact match
        Some(PathMatcher::Exact(pattern.to_string()))
    }
}

/// Header condition for bot detection
#[derive(Debug)]
pub enum HeaderCondition {
    /// Header must not exist
    Missing(String),
    /// Header must exist
    Present(String),
    /// Header must equal value (case-insensitive)
    Equals(String, String),
    /// Header must contain substring (case-insensitive)
    Contains(String, String),
    /// Header must match regex
    Regex(String, Regex),
    /// Browser UA (Mozilla/*) without Accept-Language header
    /// Pattern: @browser-missing-accept-language
    BrowserMissingAcceptLanguage,
    /// X-Forwarded-For contains suspicious IPs (localhost, private ranges)
    /// Pattern: @xff-spoofed
    XffSpoofed,
}

impl HeaderCondition {
    /// Parse a header condition from pattern string
    /// Patterns:
    /// - "!Header-Name" - header must be missing
    /// - "Header-Name" - header must be present
    /// - "Header-Name: value" - header must equal value
    /// - "Header-Name: *substring*" - header must contain substring
    /// - "Header-Name: /regex/" - header must match regex
    /// - "@browser-missing-accept-language" - browser UA without Accept-Language
    /// - "@xff-spoofed" - X-Forwarded-For contains suspicious IPs
    pub fn parse(pattern: &str) -> Option<Self> {
        let pattern = pattern.trim();

        // Special patterns starting with @
        if pattern.starts_with('@') {
            return match pattern {
                "@browser-missing-accept-language" => Some(HeaderCondition::BrowserMissingAcceptLanguage),
                "@xff-spoofed" => Some(HeaderCondition::XffSpoofed),
                _ => {
                    warn!("Unknown special header pattern: {}", pattern);
                    None
                }
            };
        }

        // Missing header: "!Header-Name"
        if pattern.starts_with('!') {
            let header_name = pattern[1..].trim().to_string();
            if !header_name.is_empty() {
                return Some(HeaderCondition::Missing(header_name));
            }
            return None;
        }

        // Value matching: "Header-Name: value"
        if let Some(colon_pos) = pattern.find(':') {
            let header_name = pattern[..colon_pos].trim().to_string();
            let value = pattern[colon_pos + 1..].trim();

            if header_name.is_empty() {
                return None;
            }

            // Regex: "/pattern/"
            if value.starts_with('/') && value.ends_with('/') && value.len() > 2 {
                let regex_str = &value[1..value.len() - 1];
                match Regex::new(regex_str) {
                    Ok(regex) => return Some(HeaderCondition::Regex(header_name, regex)),
                    Err(e) => {
                        warn!("Invalid regex in header rule: {}", e);
                        return None;
                    }
                }
            }

            // Contains: "*substring*"
            if value.starts_with('*') && value.ends_with('*') && value.len() > 2 {
                let substring = value[1..value.len() - 1].to_string();
                return Some(HeaderCondition::Contains(header_name, substring));
            }

            // Exact match
            return Some(HeaderCondition::Equals(header_name, value.to_string()));
        }

        // Just header name means "must be present"
        if !pattern.is_empty() {
            return Some(HeaderCondition::Present(pattern.to_string()));
        }

        None
    }

    /// Check if this condition matches the given headers
    pub fn matches(&self, headers: &[(String, String)]) -> bool {
        match self {
            HeaderCondition::Missing(name) => {
                !headers.iter().any(|(h, _)| h.eq_ignore_ascii_case(name))
            }
            HeaderCondition::Present(name) => {
                headers.iter().any(|(h, _)| h.eq_ignore_ascii_case(name))
            }
            HeaderCondition::Equals(name, expected) => {
                headers
                    .iter()
                    .find(|(h, _)| h.eq_ignore_ascii_case(name))
                    .map_or(false, |(_, v)| v.eq_ignore_ascii_case(expected))
            }
            HeaderCondition::Contains(name, substring) => {
                headers
                    .iter()
                    .find(|(h, _)| h.eq_ignore_ascii_case(name))
                    .map_or(false, |(_, v)| v.to_lowercase().contains(&substring.to_lowercase()))
            }
            HeaderCondition::Regex(name, regex) => {
                headers
                    .iter()
                    .find(|(h, _)| h.eq_ignore_ascii_case(name))
                    .map_or(false, |(_, v)| regex.is_match(v))
            }
            HeaderCondition::BrowserMissingAcceptLanguage => {
                // Check if User-Agent looks like a browser (starts with Mozilla/)
                // but Accept-Language header is missing
                let ua = headers
                    .iter()
                    .find(|(h, _)| h.eq_ignore_ascii_case("user-agent"))
                    .map(|(_, v)| v.as_str())
                    .unwrap_or("");
                let is_browser = ua.starts_with("Mozilla/");
                let has_accept_lang = headers
                    .iter()
                    .any(|(h, _)| h.eq_ignore_ascii_case("accept-language"));
                is_browser && !has_accept_lang
            }
            HeaderCondition::XffSpoofed => {
                // Check if X-Forwarded-For contains suspicious IPs
                // (localhost, private ranges, etc.)
                headers
                    .iter()
                    .find(|(h, _)| h.eq_ignore_ascii_case("x-forwarded-for"))
                    .map(|(_, v)| {
                        v.contains("127.0.0.1")
                            || v.contains("localhost")
                            || v.contains("::1")
                            || v.contains("0.0.0.0")
                            || Self::contains_private_ip(v)
                    })
                    .unwrap_or(false)
            }
        }
    }

    /// Check if a string contains a private IP address (10.x, 192.168.x, 172.16-31.x)
    fn contains_private_ip(value: &str) -> bool {
        // Check for 10.x.x.x
        if value.contains("10.") {
            // Verify it's actually a 10.x address, not just "10." in text
            for part in value.split(',') {
                let trimmed = part.trim();
                if trimmed.starts_with("10.") {
                    return true;
                }
            }
        }
        // Check for 192.168.x.x
        if value.contains("192.168.") {
            return true;
        }
        // Check for 172.16-31.x.x
        for i in 16..=31 {
            if value.contains(&format!("172.{}.", i)) {
                return true;
            }
        }
        false
    }
}

/// A bot protection category with compiled rules
///
/// Path patterns are split by type for optimal lookup:
/// - exact_paths: O(1) HashSet lookup for exact matches
/// - prefix_paths: O(n) iteration for prefix matches
/// - contains_patterns: O(n*m) iteration for substring matches
/// - regex_patterns: O(n*regex) iteration for regex matches
#[derive(Debug)]
pub struct BotCategory {
    /// Category identifier (e.g., "credential_probing")
    pub id: String,
    /// Human-readable name (e.g., "Credential/Secret Probing")
    pub name: String,
    /// Description of what this category blocks
    pub description: String,
    /// Performance impact level
    pub performance: PerformanceImpact,
    /// User-Agent glob patterns (case-insensitive)
    pub ua_patterns: Vec<GlobMatcher>,
    // Optimized path storage - split by pattern type for fast lookup
    /// Exact path matches - O(1) HashSet lookup
    exact_paths: HashSet<String>,
    /// Prefix path matches - checked with starts_with
    prefix_paths: Vec<String>,
    /// Contains patterns - substring search
    contains_patterns: Vec<String>,
    /// Regex patterns - compiled regex matchers
    regex_patterns: Vec<Regex>,
    /// Header conditions
    pub header_rules: Vec<HeaderCondition>,
    /// HTTP method restrictions (empty = all methods)
    pub methods: HashSet<String>,
}

impl BotCategory {
    /// Create a new empty category
    pub fn new(id: &str, name: &str, description: &str, performance: PerformanceImpact) -> Self {
        Self {
            id: id.to_string(),
            name: name.to_string(),
            description: description.to_string(),
            performance,
            ua_patterns: Vec::new(),
            exact_paths: HashSet::new(),
            prefix_paths: Vec::new(),
            contains_patterns: Vec::new(),
            regex_patterns: Vec::new(),
            header_rules: Vec::new(),
            methods: HashSet::new(),
        }
    }

    /// Add a User-Agent glob pattern
    pub fn add_ua_pattern(&mut self, pattern: &str) {
        match GlobBuilder::new(pattern)
            .case_insensitive(true)
            .build()
        {
            Ok(glob) => {
                self.ua_patterns.push(glob.compile_matcher());
            }
            Err(e) => {
                warn!("Invalid UA glob pattern '{}': {}", pattern, e);
            }
        }
    }

    /// Add a path pattern - routes to optimized storage by pattern type
    pub fn add_path_pattern(&mut self, pattern: &str) {
        if let Some(matcher) = PathMatcher::parse(pattern) {
            match matcher {
                PathMatcher::Exact(s) => {
                    self.exact_paths.insert(s);
                }
                PathMatcher::Prefix(s) => {
                    self.prefix_paths.push(s);
                }
                PathMatcher::Contains(s) => {
                    self.contains_patterns.push(s);
                }
                PathMatcher::Regex(r) => {
                    self.regex_patterns.push(r);
                }
            }
        }
    }

    /// Add a header condition
    pub fn add_header_rule(&mut self, pattern: &str) {
        if let Some(condition) = HeaderCondition::parse(pattern) {
            self.header_rules.push(condition);
        }
    }

    /// Get total path pattern count (for logging)
    pub fn path_pattern_count(&self) -> usize {
        self.exact_paths.len() + self.prefix_paths.len() +
        self.contains_patterns.len() + self.regex_patterns.len()
    }

    /// Check if a request matches this category
    /// Returns Some(reason) if blocked, None if allowed
    ///
    /// Check order is optimized for performance:
    /// 1. Method restriction (fast, early exit)
    /// 2. User-Agent patterns (glob matching)
    /// 3. Exact paths (O(1) HashSet lookup)
    /// 4. Prefix paths (O(n) starts_with)
    /// 5. Contains patterns (O(n*m) substring search)
    /// 6. Regex patterns (slowest)
    /// 7. Header rules
    pub fn check_request(
        &self,
        method: &str,
        path: &str,
        user_agent: &str,
        headers: &[(String, String)],
    ) -> Option<String> {
        // Check method restriction (fast, early exit)
        if !self.methods.is_empty() && !self.methods.contains(&method.to_uppercase()) {
            return None;
        }

        // Check User-Agent patterns
        for matcher in &self.ua_patterns {
            if matcher.is_match(user_agent) {
                return Some(format!("[{}] User-Agent matches: {}", self.id, user_agent));
            }
        }

        // Check exact paths first - O(1) HashSet lookup
        if self.exact_paths.contains(path) {
            return Some(format!("[{}] Path matches pattern: {}", self.id, path));
        }

        // Check prefix paths - O(n) iteration with starts_with
        for prefix in &self.prefix_paths {
            if path.starts_with(prefix) {
                return Some(format!("[{}] Path matches pattern: {}", self.id, path));
            }
        }

        // Check contains patterns - O(n*m) substring search
        for substring in &self.contains_patterns {
            if path.contains(substring) {
                return Some(format!("[{}] Path matches pattern: {}", self.id, path));
            }
        }

        // Check regex patterns - slowest, check last
        for regex in &self.regex_patterns {
            if regex.is_match(path) {
                return Some(format!("[{}] Path matches pattern: {}", self.id, path));
            }
        }

        // Check header rules
        for condition in &self.header_rules {
            if condition.matches(headers) {
                return Some(format!("[{}] Header condition matched", self.id));
            }
        }

        None
    }

    /// Load category from Redis hash data
    pub fn from_redis(id: &str, data: HashMap<String, String>) -> Option<Self> {
        let name = data.get("name").cloned().unwrap_or_else(|| id.to_string());
        let description = data.get("description").cloned().unwrap_or_default();
        let performance = match data.get("performance").map(|s| s.as_str()) {
            Some("high") => PerformanceImpact::High,
            Some("medium") => PerformanceImpact::Medium,
            _ => PerformanceImpact::Low,
        };

        let mut category = BotCategory::new(id, &name, &description, performance);

        // Parse UA patterns from JSON array
        if let Some(ua_json) = data.get("ua_patterns") {
            if let Ok(patterns) = serde_json::from_str::<Vec<String>>(ua_json) {
                for pattern in patterns {
                    category.add_ua_pattern(&pattern);
                }
            }
        }

        // Parse path patterns from JSON array
        if let Some(path_json) = data.get("path_patterns") {
            if let Ok(patterns) = serde_json::from_str::<Vec<String>>(path_json) {
                for pattern in patterns {
                    category.add_path_pattern(&pattern);
                }
            }
        }

        // Parse header rules from JSON array
        if let Some(header_json) = data.get("header_rules") {
            if let Ok(patterns) = serde_json::from_str::<Vec<String>>(header_json) {
                for pattern in patterns {
                    category.add_header_rule(&pattern);
                }
            }
        }

        // Parse method restrictions from JSON array
        if let Some(methods_json) = data.get("methods") {
            if let Ok(methods) = serde_json::from_str::<Vec<String>>(methods_json) {
                for method in methods {
                    category.methods.insert(method.to_uppercase());
                }
            }
        }

        Some(category)
    }
}

/// Whitelist entry types
#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub enum WhitelistEntry {
    /// Exempt a specific IP address
    Ip(String),
    /// Exempt a path prefix
    Path(String),
    /// Exempt a User-Agent pattern (glob)
    UserAgent(String),
}

impl WhitelistEntry {
    /// Parse a whitelist entry from string
    /// Format: "ip:1.2.3.4", "path:/api/health", "ua:MyBot/*"
    pub fn parse(entry: &str) -> Option<Self> {
        let entry = entry.trim();
        if entry.starts_with("ip:") {
            Some(WhitelistEntry::Ip(entry[3..].to_string()))
        } else if entry.starts_with("path:") {
            Some(WhitelistEntry::Path(entry[5..].to_string()))
        } else if entry.starts_with("ua:") {
            Some(WhitelistEntry::UserAgent(entry[3..].to_string()))
        } else {
            None
        }
    }
}

/// Result of a bot protection check
#[derive(Debug)]
pub enum BotCheckResult {
    /// Request is allowed
    Allowed,
    /// Request is blocked by bot protection
    Blocked {
        category: String,
        reason: String,
    },
    /// Request is whitelisted (exempt from bot protection)
    Whitelisted {
        reason: String,
    },
}

/// Bot protection configuration for a tenant
pub struct BotProtectionConfig {
    /// Enabled categories (category_id -> BotCategory)
    pub categories: HashMap<String, BotCategory>,
    /// Whitelist entries
    pub whitelist_ips: HashSet<String>,
    pub whitelist_paths: Vec<String>,
    pub whitelist_ua_patterns: Vec<GlobMatcher>,
}

impl BotProtectionConfig {
    /// Create a new empty configuration
    pub fn new() -> Self {
        Self {
            categories: HashMap::new(),
            whitelist_ips: HashSet::new(),
            whitelist_paths: Vec::new(),
            whitelist_ua_patterns: Vec::new(),
        }
    }

    /// Add a category to the configuration
    pub fn add_category(&mut self, category: BotCategory) {
        info!(
            "Added bot protection category: {} ({} UA patterns, {} path patterns, {} header rules)",
            category.id,
            category.ua_patterns.len(),
            category.path_pattern_count(),
            category.header_rules.len()
        );
        self.categories.insert(category.id.clone(), category);
    }

    /// Add a whitelist entry
    pub fn add_whitelist(&mut self, entry: WhitelistEntry) {
        match entry {
            WhitelistEntry::Ip(ip) => {
                self.whitelist_ips.insert(ip);
            }
            WhitelistEntry::Path(path) => {
                self.whitelist_paths.push(path);
            }
            WhitelistEntry::UserAgent(pattern) => {
                if let Ok(glob) = GlobBuilder::new(&pattern)
                    .case_insensitive(true)
                    .build()
                {
                    self.whitelist_ua_patterns.push(glob.compile_matcher());
                }
            }
        }
    }

    /// Check if a request is whitelisted
    fn is_whitelisted(
        &self,
        client_ip: &str,
        path: &str,
        user_agent: &str,
    ) -> Option<String> {
        // Check IP whitelist
        if self.whitelist_ips.contains(client_ip) {
            return Some(format!("IP {} is whitelisted", client_ip));
        }

        // Check path whitelist
        for prefix in &self.whitelist_paths {
            if path.starts_with(prefix) {
                return Some(format!("Path {} matches whitelist prefix {}", path, prefix));
            }
        }

        // Check UA whitelist
        for matcher in &self.whitelist_ua_patterns {
            if matcher.is_match(user_agent) {
                return Some(format!("User-Agent matches whitelist pattern"));
            }
        }

        None
    }

    /// Check a request against all enabled categories
    pub fn check_request(
        &self,
        method: &str,
        path: &str,
        user_agent: &str,
        headers: &[(String, String)],
        client_ip: &str,
    ) -> BotCheckResult {
        // Check whitelist first (early exit)
        if let Some(reason) = self.is_whitelisted(client_ip, path, user_agent) {
            return BotCheckResult::Whitelisted { reason };
        }

        // Check each enabled category in order
        for category in self.categories.values() {
            if let Some(reason) = category.check_request(method, path, user_agent, headers) {
                return BotCheckResult::Blocked {
                    category: category.id.clone(),
                    reason,
                };
            }
        }

        BotCheckResult::Allowed
    }

    /// Check if any categories are configured
    pub fn is_empty(&self) -> bool {
        self.categories.is_empty()
    }

    /// Get statistics about loaded rules
    pub fn stats(&self) -> HashMap<&str, usize> {
        let mut stats = HashMap::new();
        stats.insert("categories", self.categories.len());
        stats.insert("whitelist_ips", self.whitelist_ips.len());
        stats.insert("whitelist_paths", self.whitelist_paths.len());
        stats.insert("whitelist_ua_patterns", self.whitelist_ua_patterns.len());

        let total_ua: usize = self.categories.values().map(|c| c.ua_patterns.len()).sum();
        let total_path: usize = self.categories.values().map(|c| c.path_pattern_count()).sum();
        let total_header: usize = self.categories.values().map(|c| c.header_rules.len()).sum();

        stats.insert("total_ua_patterns", total_ua);
        stats.insert("total_path_patterns", total_path);
        stats.insert("total_header_rules", total_header);

        stats
    }
}

impl Default for BotProtectionConfig {
    fn default() -> Self {
        Self::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_path_matcher_exact() {
        let matcher = PathMatcher::parse("/.env").unwrap();
        assert!(matcher.matches("/.env"));
        assert!(!matcher.matches("/.env.local"));
        assert!(!matcher.matches("/foo/.env"));
    }

    #[test]
    fn test_path_matcher_prefix() {
        let matcher = PathMatcher::parse("/admin/*").unwrap();
        assert!(matcher.matches("/admin/"));
        assert!(matcher.matches("/admin/users"));
        assert!(matcher.matches("/admin/settings/security"));
        assert!(!matcher.matches("/administrator"));
    }

    #[test]
    fn test_path_matcher_contains() {
        let matcher = PathMatcher::parse("*phpunit*").unwrap();
        assert!(matcher.matches("/vendor/phpunit/src"));
        assert!(matcher.matches("/phpunit"));
        assert!(!matcher.matches("/php/unit"));
    }

    #[test]
    fn test_path_matcher_regex() {
        let matcher = PathMatcher::parse("/\\.env.*$/").unwrap();
        if let PathMatcher::Regex(r) = matcher {
            assert!(r.is_match("/.env"));
            assert!(r.is_match("/.env.local"));
            assert!(r.is_match("/.env.production"));
        } else {
            panic!("Expected regex matcher");
        }
    }

    #[test]
    fn test_header_condition_missing() {
        let condition = HeaderCondition::parse("!Accept-Language").unwrap();
        let headers_without: Vec<(String, String)> = vec![
            ("Host".to_string(), "example.com".to_string()),
        ];
        let headers_with: Vec<(String, String)> = vec![
            ("Accept-Language".to_string(), "en-US".to_string()),
        ];
        assert!(condition.matches(&headers_without));
        assert!(!condition.matches(&headers_with));
    }

    #[test]
    fn test_header_condition_present() {
        let condition = HeaderCondition::parse("Cookie").unwrap();
        let headers_without: Vec<(String, String)> = vec![
            ("Host".to_string(), "example.com".to_string()),
        ];
        let headers_with: Vec<(String, String)> = vec![
            ("Cookie".to_string(), "session=abc".to_string()),
        ];
        assert!(!condition.matches(&headers_without));
        assert!(condition.matches(&headers_with));
    }

    #[test]
    fn test_header_condition_equals() {
        let condition = HeaderCondition::parse("X-Bot: true").unwrap();
        let headers_match: Vec<(String, String)> = vec![
            ("X-Bot".to_string(), "true".to_string()),
        ];
        let headers_no_match: Vec<(String, String)> = vec![
            ("X-Bot".to_string(), "false".to_string()),
        ];
        assert!(condition.matches(&headers_match));
        assert!(!condition.matches(&headers_no_match));
    }

    #[test]
    fn test_header_condition_contains() {
        let condition = HeaderCondition::parse("User-Agent: *bot*").unwrap();
        let headers_match: Vec<(String, String)> = vec![
            ("User-Agent".to_string(), "Googlebot/2.1".to_string()),
        ];
        let headers_no_match: Vec<(String, String)> = vec![
            ("User-Agent".to_string(), "Mozilla/5.0".to_string()),
        ];
        assert!(condition.matches(&headers_match));
        assert!(!condition.matches(&headers_no_match));
    }

    #[test]
    fn test_bot_category_ua_match() {
        let mut category = BotCategory::new(
            "security_scanners",
            "Security Scanners",
            "Blocks known scanners",
            PerformanceImpact::Low,
        );
        category.add_ua_pattern("*zgrab*");
        category.add_ua_pattern("*Nmap*");

        let headers: Vec<(String, String)> = vec![];

        assert!(category.check_request("GET", "/", "zgrab/0.x", &headers).is_some());
        assert!(category.check_request("GET", "/", "Nmap Scripting Engine", &headers).is_some());
        assert!(category.check_request("GET", "/", "Mozilla/5.0", &headers).is_none());
    }

    #[test]
    fn test_bot_category_path_match() {
        let mut category = BotCategory::new(
            "credential_probing",
            "Credential Probing",
            "Blocks sensitive file access",
            PerformanceImpact::Low,
        );
        category.add_path_pattern("/.env");
        category.add_path_pattern("/.git/*");

        let headers: Vec<(String, String)> = vec![];

        assert!(category.check_request("GET", "/.env", "curl/7.0", &headers).is_some());
        assert!(category.check_request("GET", "/.git/config", "curl/7.0", &headers).is_some());
        assert!(category.check_request("GET", "/api/users", "curl/7.0", &headers).is_none());
    }

    #[test]
    fn test_whitelist_ip() {
        let mut config = BotProtectionConfig::new();

        let mut category = BotCategory::new(
            "test",
            "Test",
            "Test category",
            PerformanceImpact::Low,
        );
        category.add_path_pattern("/.env");
        config.add_category(category);

        config.add_whitelist(WhitelistEntry::Ip("10.0.0.1".to_string()));

        let headers: Vec<(String, String)> = vec![];

        // Whitelisted IP should be allowed
        match config.check_request("GET", "/.env", "curl/7.0", &headers, "10.0.0.1") {
            BotCheckResult::Whitelisted { .. } => {}
            _ => panic!("Expected whitelisted result"),
        }

        // Non-whitelisted IP should be blocked
        match config.check_request("GET", "/.env", "curl/7.0", &headers, "10.0.0.2") {
            BotCheckResult::Blocked { .. } => {}
            _ => panic!("Expected blocked result"),
        }
    }

    #[test]
    fn test_whitelist_entry_parse() {
        assert_eq!(
            WhitelistEntry::parse("ip:1.2.3.4"),
            Some(WhitelistEntry::Ip("1.2.3.4".to_string()))
        );
        assert_eq!(
            WhitelistEntry::parse("path:/api/health"),
            Some(WhitelistEntry::Path("/api/health".to_string()))
        );
        assert_eq!(
            WhitelistEntry::parse("ua:MyBot/*"),
            Some(WhitelistEntry::UserAgent("MyBot/*".to_string()))
        );
        assert_eq!(WhitelistEntry::parse("invalid"), None);
    }

    #[test]
    fn test_header_condition_browser_missing_accept_language() {
        let condition = HeaderCondition::parse("@browser-missing-accept-language").unwrap();

        // Browser UA without Accept-Language should match
        let headers_browser_no_lang: Vec<(String, String)> = vec![
            ("User-Agent".to_string(), "Mozilla/5.0 (Windows NT 10.0; Win64; x64)".to_string()),
            ("Accept".to_string(), "text/html".to_string()),
        ];
        assert!(condition.matches(&headers_browser_no_lang));

        // Browser UA with Accept-Language should NOT match
        let headers_browser_with_lang: Vec<(String, String)> = vec![
            ("User-Agent".to_string(), "Mozilla/5.0 (Windows NT 10.0; Win64; x64)".to_string()),
            ("Accept-Language".to_string(), "en-US,en;q=0.9".to_string()),
        ];
        assert!(!condition.matches(&headers_browser_with_lang));

        // Non-browser UA without Accept-Language should NOT match
        let headers_curl: Vec<(String, String)> = vec![
            ("User-Agent".to_string(), "curl/7.0".to_string()),
        ];
        assert!(!condition.matches(&headers_curl));

        // No User-Agent at all should NOT match
        let headers_no_ua: Vec<(String, String)> = vec![
            ("Accept".to_string(), "text/html".to_string()),
        ];
        assert!(!condition.matches(&headers_no_ua));
    }

    #[test]
    fn test_header_condition_xff_spoofed() {
        let condition = HeaderCondition::parse("@xff-spoofed").unwrap();

        // XFF with localhost should match
        let headers_localhost: Vec<(String, String)> = vec![
            ("X-Forwarded-For".to_string(), "127.0.0.1".to_string()),
        ];
        assert!(condition.matches(&headers_localhost));

        // XFF with private IP (10.x) should match
        let headers_private_10: Vec<(String, String)> = vec![
            ("X-Forwarded-For".to_string(), "203.0.113.7, 10.0.0.1".to_string()),
        ];
        assert!(condition.matches(&headers_private_10));

        // XFF with private IP (192.168.x) should match
        let headers_private_192: Vec<(String, String)> = vec![
            ("X-Forwarded-For".to_string(), "192.168.1.100, 203.0.113.7".to_string()),
        ];
        assert!(condition.matches(&headers_private_192));

        // XFF with private IP (172.16.x) should match
        let headers_private_172: Vec<(String, String)> = vec![
            ("X-Forwarded-For".to_string(), "172.16.0.1".to_string()),
        ];
        assert!(condition.matches(&headers_private_172));

        // XFF with IPv6 localhost should match
        let headers_ipv6_localhost: Vec<(String, String)> = vec![
            ("X-Forwarded-For".to_string(), "::1, 2001:db8::1".to_string()),
        ];
        assert!(condition.matches(&headers_ipv6_localhost));

        // XFF with public IP only should NOT match
        let headers_public: Vec<(String, String)> = vec![
            ("X-Forwarded-For".to_string(), "203.0.113.7, 198.51.100.1".to_string()),
        ];
        assert!(!condition.matches(&headers_public));

        // No XFF header should NOT match
        let headers_no_xff: Vec<(String, String)> = vec![
            ("User-Agent".to_string(), "Mozilla/5.0".to_string()),
        ];
        assert!(!condition.matches(&headers_no_xff));
    }

    #[test]
    fn test_header_condition_via_present() {
        // Via header detection uses the existing "Present" variant
        let condition = HeaderCondition::parse("Via").unwrap();

        // Request with Via header should match
        let headers_with_via: Vec<(String, String)> = vec![
            ("Via".to_string(), "1.1 proxy.example.com".to_string()),
            ("User-Agent".to_string(), "Mozilla/5.0".to_string()),
        ];
        assert!(condition.matches(&headers_with_via));

        // Request without Via header should NOT match
        let headers_without_via: Vec<(String, String)> = vec![
            ("User-Agent".to_string(), "Mozilla/5.0".to_string()),
        ];
        assert!(!condition.matches(&headers_without_via));
    }
}
