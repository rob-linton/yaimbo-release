//! Block rules module for advanced IP blocking.
//!
//! Supports multiple rule types:
//! - Exact IP matching (both IPv4 and IPv6)
//! - CIDR range matching (e.g., 192.168.0.0/24)
//! - User-Agent pattern matching (glob patterns)
//! - Header-based rules (presence/absence/value matching)
//! - Country code blocking (requires GeoIP database in Redis)
//! - ASN blocking (requires GeoIP database in Redis)
//!
//! GeoIP-based rules use the `check_geo()` method which takes country/ASN
//! data from the geo module's lookup_geo() function.

// CompiledRule and BlockRuleMeta for future rule metadata display
#![allow(dead_code)]

use dashmap::DashSet;
use globset::{GlobBuilder, GlobMatcher};
use ipnetwork::IpNetwork;
use regex::Regex;
use serde::Deserialize;
use std::collections::HashMap;
use std::net::IpAddr;
use std::sync::Arc;
use tracing::{info, warn};

/// Types of block rules
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum BlockRuleType {
    /// Exact IP address match
    Ip,
    /// CIDR range match (e.g., 192.168.0.0/24)
    Cidr,
    /// Country code match (evaluated via check_geo method)
    Country,
    /// ASN match (evaluated via check_geo method)
    Asn,
    /// User-Agent glob pattern match
    UaPattern,
    /// Header-based rule
    Header,
}

impl BlockRuleType {
    /// Parse rule type from string (as stored in Redis reason field: "[Type] reason")
    pub fn from_reason(reason: &str) -> Self {
        if reason.starts_with("[CIDR]") {
            BlockRuleType::Cidr
        } else if reason.starts_with("[Country]") {
            BlockRuleType::Country
        } else if reason.starts_with("[ASN]") {
            BlockRuleType::Asn
        } else if reason.starts_with("[User-Agent]") {
            BlockRuleType::UaPattern
        } else if reason.starts_with("[Header]") {
            BlockRuleType::Header
        } else {
            // Default to IP for plain IP blocks
            BlockRuleType::Ip
        }
    }
}

/// A compiled block rule ready for matching
#[derive(Debug)]
pub enum CompiledRule {
    /// Exact IP match (stored in DashSet for O(1) lookup)
    ExactIp(String),
    /// CIDR network range
    Cidr(IpNetwork),
    /// User-Agent glob pattern
    UaPattern(GlobMatcher),
    /// Header rule (header_name, condition)
    Header(String, HeaderCondition),
    /// Country code (evaluated via BlockRuleSet::check_geo)
    Country(String),
    /// ASN (evaluated via BlockRuleSet::check_geo)
    Asn(String),
}

/// Header matching conditions
#[derive(Debug, Clone)]
pub enum HeaderCondition {
    /// Header must not exist (pattern: "!Header-Name")
    Missing,
    /// Header must exist (pattern: "Header-Name")
    Present,
    /// Header must equal value (pattern: "Header-Name: value")
    Equals(String),
    /// Header must contain value (pattern: "Header-Name: *value*")
    Contains(String),
    /// Header must match regex (pattern: "Header-Name: /regex/")
    Regex(Regex),
}

impl HeaderCondition {
    /// Parse a header condition from pattern string
    pub fn parse(pattern: &str) -> Option<(String, Self)> {
        let pattern = pattern.trim();

        // Check for negation (missing header): "!Header-Name"
        if pattern.starts_with('!') {
            let header_name = pattern[1..].trim().to_string();
            if !header_name.is_empty() {
                return Some((header_name, HeaderCondition::Missing));
            }
            return None;
        }

        // Check for value matching: "Header-Name: value"
        if let Some(colon_pos) = pattern.find(':') {
            let header_name = pattern[..colon_pos].trim().to_string();
            let value = pattern[colon_pos + 1..].trim();

            if header_name.is_empty() {
                return None;
            }

            // Check for regex: "/pattern/"
            if value.starts_with('/') && value.ends_with('/') && value.len() > 2 {
                let regex_str = &value[1..value.len() - 1];
                if let Ok(regex) = Regex::new(regex_str) {
                    return Some((header_name, HeaderCondition::Regex(regex)));
                }
                warn!("Invalid regex in header rule: {}", regex_str);
                return None;
            }

            // Check for contains: "*value*"
            if value.starts_with('*') && value.ends_with('*') && value.len() > 2 {
                let substring = value[1..value.len() - 1].to_string();
                return Some((header_name, HeaderCondition::Contains(substring)));
            }

            // Exact match
            return Some((header_name, HeaderCondition::Equals(value.to_string())));
        }

        // Just header name means "must be present"
        if !pattern.is_empty() {
            return Some((pattern.to_string(), HeaderCondition::Present));
        }

        None
    }

    /// Check if this condition matches the given header value
    pub fn matches(&self, header_value: Option<&str>) -> bool {
        match self {
            HeaderCondition::Missing => header_value.is_none(),
            HeaderCondition::Present => header_value.is_some(),
            HeaderCondition::Equals(expected) => header_value == Some(expected.as_str()),
            HeaderCondition::Contains(substring) => {
                header_value.map_or(false, |v| v.contains(substring.as_str()))
            }
            HeaderCondition::Regex(regex) => {
                header_value.map_or(false, |v| regex.is_match(v))
            }
        }
    }
}

/// Metadata for a block rule
#[derive(Debug, Clone, Deserialize)]
pub struct BlockRuleMeta {
    pub pattern: String,
    pub reason: String,
    pub blocked_at: i64,
    pub blocked_by: String,
    #[serde(default)]
    pub requests_blocked: u64,
}

/// Set of compiled block rules for a tenant
pub struct BlockRuleSet {
    /// Exact IP blocks (O(1) lookup via DashSet)
    pub exact_ips: Arc<DashSet<String>>,

    /// CIDR ranges (checked in order)
    pub cidr_ranges: Vec<(IpNetwork, String)>, // (network, reason)

    /// User-Agent patterns (checked in order)
    pub ua_patterns: Vec<(GlobMatcher, String)>, // (matcher, reason)

    /// Header rules (checked in order)
    pub header_rules: Vec<(String, HeaderCondition, String)>, // (header, condition, reason)

    /// Country codes for GeoIP blocking (evaluated via check_geo)
    pub country_codes: Vec<(String, String)>, // (country_code, reason)

    /// ASNs for GeoIP blocking (evaluated via check_geo)
    pub asns: Vec<(String, String)>, // (asn, reason)
}

impl BlockRuleSet {
    /// Create a new empty block rule set
    pub fn new() -> Self {
        Self {
            exact_ips: Arc::new(DashSet::new()),
            cidr_ranges: Vec::new(),
            ua_patterns: Vec::new(),
            header_rules: Vec::new(),
            country_codes: Vec::new(),
            asns: Vec::new(),
        }
    }

    /// Add a rule from pattern and reason strings
    pub fn add_rule(&mut self, pattern: &str, reason: &str) {
        let rule_type = BlockRuleType::from_reason(reason);

        match rule_type {
            BlockRuleType::Ip => {
                // Exact IP - add to DashSet
                self.exact_ips.insert(pattern.to_string());
            }
            BlockRuleType::Cidr => {
                // Parse CIDR notation
                match pattern.parse::<IpNetwork>() {
                    Ok(network) => {
                        self.cidr_ranges.push((network, reason.to_string()));
                        info!("Added CIDR block rule: {}", pattern);
                    }
                    Err(e) => {
                        warn!("Invalid CIDR pattern '{}': {}", pattern, e);
                    }
                }
            }
            BlockRuleType::UaPattern => {
                // Parse glob pattern with case-insensitive matching
                // User-Agents often have mixed case (e.g., "Googlebot", "MyBot")
                match GlobBuilder::new(pattern)
                    .case_insensitive(true)
                    .build()
                {
                    Ok(glob) => {
                        self.ua_patterns.push((glob.compile_matcher(), reason.to_string()));
                        info!("Added UA pattern block rule: {}", pattern);
                    }
                    Err(e) => {
                        warn!("Invalid glob pattern '{}': {}", pattern, e);
                    }
                }
            }
            BlockRuleType::Header => {
                // Parse header condition
                if let Some((header, condition)) = HeaderCondition::parse(pattern) {
                    self.header_rules.push((header, condition, reason.to_string()));
                    info!("Added header block rule: {}", pattern);
                } else {
                    warn!("Invalid header pattern: {}", pattern);
                }
            }
            BlockRuleType::Country => {
                self.country_codes.push((pattern.to_string(), reason.to_string()));
                info!("Added country block rule: {}", pattern);
            }
            BlockRuleType::Asn => {
                self.asns.push((pattern.to_string(), reason.to_string()));
                info!("Added ASN block rule: {}", pattern);
            }
        }
    }

    /// Check if an IP is blocked (exact match or CIDR)
    pub fn check_ip(&self, ip: &str) -> Option<String> {
        // Fast path: exact IP match (O(1))
        if self.exact_ips.contains(ip) {
            return Some("IP blocked".to_string());
        }

        // Parse IP for CIDR matching
        if !self.cidr_ranges.is_empty() {
            if let Ok(ip_addr) = ip.parse::<IpAddr>() {
                for (network, reason) in &self.cidr_ranges {
                    if network.contains(ip_addr) {
                        return Some(reason.clone());
                    }
                }
            }
        }

        None
    }

    /// Check if a User-Agent matches any pattern
    pub fn check_user_agent(&self, user_agent: &str) -> Option<String> {
        for (matcher, reason) in &self.ua_patterns {
            if matcher.is_match(user_agent) {
                return Some(reason.clone());
            }
        }
        None
    }

    /// Check if headers match any header rule
    pub fn check_headers(&self, headers: &[(String, String)]) -> Option<String> {
        for (header_name, condition, reason) in &self.header_rules {
            let header_value = headers.iter()
                .find(|(name, _)| name.eq_ignore_ascii_case(header_name))
                .map(|(_, value)| value.as_str());

            if condition.matches(header_value) {
                return Some(reason.clone());
            }
        }
        None
    }

    /// Check if country/ASN matches any geo block rules
    /// Returns (country_reason, asn_reason) if blocked
    pub fn check_geo(&self, country_code: Option<&str>, asn: Option<&str>) -> (Option<String>, Option<String>) {
        let country_match = country_code.and_then(|cc| {
            self.country_codes
                .iter()
                .find(|(code, _)| code.eq_ignore_ascii_case(cc))
                .map(|(_, reason)| reason.clone())
        });

        let asn_match = asn.and_then(|a| {
            self.asns
                .iter()
                .find(|(code, _)| code.eq_ignore_ascii_case(a))
                .map(|(_, reason)| reason.clone())
        });

        (country_match, asn_match)
    }

    /// Check if tenant has any geo-based block rules
    pub fn has_geo_rules(&self) -> bool {
        !self.country_codes.is_empty() || !self.asns.is_empty()
    }

    /// Get statistics about loaded rules
    pub fn stats(&self) -> HashMap<&'static str, usize> {
        let mut stats = HashMap::new();
        stats.insert("exact_ips", self.exact_ips.len());
        stats.insert("cidr_ranges", self.cidr_ranges.len());
        stats.insert("ua_patterns", self.ua_patterns.len());
        stats.insert("header_rules", self.header_rules.len());
        stats.insert("country_codes", self.country_codes.len());
        stats.insert("asns", self.asns.len());
        stats
    }
}

impl Default for BlockRuleSet {
    fn default() -> Self {
        Self::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_exact_ip_matching() {
        let mut rules = BlockRuleSet::new();
        rules.add_rule("192.168.1.100", "Blocked IP");
        rules.add_rule("10.0.0.1", "Another blocked IP");

        assert!(rules.check_ip("192.168.1.100").is_some());
        assert!(rules.check_ip("10.0.0.1").is_some());
        assert!(rules.check_ip("192.168.1.101").is_none());
    }

    #[test]
    fn test_cidr_matching() {
        let mut rules = BlockRuleSet::new();
        rules.add_rule("192.168.0.0/24", "[CIDR] Block local network");
        rules.add_rule("10.0.0.0/8", "[CIDR] Block private range");

        assert!(rules.check_ip("192.168.0.1").is_some());
        assert!(rules.check_ip("192.168.0.254").is_some());
        assert!(rules.check_ip("192.168.1.1").is_none()); // Different /24
        assert!(rules.check_ip("10.1.2.3").is_some());
        assert!(rules.check_ip("11.0.0.1").is_none());
    }

    #[test]
    fn test_ua_pattern_matching() {
        let mut rules = BlockRuleSet::new();
        rules.add_rule("*bot*", "[User-Agent] Block bots");
        rules.add_rule("curl/*", "[User-Agent] Block curl");

        assert!(rules.check_user_agent("Googlebot/2.1").is_some());
        assert!(rules.check_user_agent("MyBot-1.0").is_some());
        assert!(rules.check_user_agent("curl/7.68.0").is_some());
        assert!(rules.check_user_agent("Mozilla/5.0").is_none());
    }

    #[test]
    fn test_header_condition_parsing() {
        // Missing header
        let (name, cond) = HeaderCondition::parse("!Accept-Language").unwrap();
        assert_eq!(name, "Accept-Language");
        assert!(matches!(cond, HeaderCondition::Missing));

        // Present header
        let (name, cond) = HeaderCondition::parse("Cookie").unwrap();
        assert_eq!(name, "Cookie");
        assert!(matches!(cond, HeaderCondition::Present));

        // Equals value
        let (name, cond) = HeaderCondition::parse("X-Bot: true").unwrap();
        assert_eq!(name, "X-Bot");
        assert!(matches!(cond, HeaderCondition::Equals(ref v) if v == "true"));

        // Contains value
        let (name, cond) = HeaderCondition::parse("User-Agent: *bot*").unwrap();
        assert_eq!(name, "User-Agent");
        assert!(matches!(cond, HeaderCondition::Contains(ref v) if v == "bot"));
    }

    #[test]
    fn test_header_matching() {
        let mut rules = BlockRuleSet::new();
        rules.add_rule("!Accept-Language", "[Header] Block requests without Accept-Language");
        rules.add_rule("X-Bot: true", "[Header] Block explicit bot header");

        let headers1: Vec<(String, String)> = vec![
            ("Host".to_string(), "example.com".to_string()),
        ];
        assert!(rules.check_headers(&headers1).is_some()); // Missing Accept-Language

        let headers2: Vec<(String, String)> = vec![
            ("Accept-Language".to_string(), "en-US".to_string()),
        ];
        assert!(rules.check_headers(&headers2).is_none()); // Has Accept-Language

        let headers3: Vec<(String, String)> = vec![
            ("Accept-Language".to_string(), "en-US".to_string()),
            ("X-Bot".to_string(), "true".to_string()),
        ];
        assert!(rules.check_headers(&headers3).is_some()); // Has X-Bot: true
    }

    #[test]
    fn test_rule_type_from_reason() {
        assert_eq!(BlockRuleType::from_reason("Blocked IP"), BlockRuleType::Ip);
        assert_eq!(BlockRuleType::from_reason("[CIDR] Block range"), BlockRuleType::Cidr);
        assert_eq!(BlockRuleType::from_reason("[Country] Block CN"), BlockRuleType::Country);
        assert_eq!(BlockRuleType::from_reason("[ASN] Block datacenter"), BlockRuleType::Asn);
        assert_eq!(BlockRuleType::from_reason("[User-Agent] Block bot"), BlockRuleType::UaPattern);
        assert_eq!(BlockRuleType::from_reason("[Header] Block missing lang"), BlockRuleType::Header);
    }

    #[test]
    fn test_geo_blocking_country() {
        let mut rules = BlockRuleSet::new();
        rules.add_rule("CN", "[Country] Block China");
        rules.add_rule("RU", "[Country] Block Russia");

        // Test country matches
        let (country, asn) = rules.check_geo(Some("CN"), None);
        assert!(country.is_some());
        assert!(asn.is_none());

        let (country, _) = rules.check_geo(Some("RU"), None);
        assert!(country.is_some());

        // Test non-blocked country
        let (country, asn) = rules.check_geo(Some("US"), None);
        assert!(country.is_none());
        assert!(asn.is_none());

        // Test case insensitivity
        let (country, _) = rules.check_geo(Some("cn"), None);
        assert!(country.is_some());

        let (country, _) = rules.check_geo(Some("Cn"), None);
        assert!(country.is_some());
    }

    #[test]
    fn test_geo_blocking_asn() {
        let mut rules = BlockRuleSet::new();
        rules.add_rule("AS14061", "[ASN] Block DigitalOcean");
        rules.add_rule("AS16509", "[ASN] Block Amazon");

        // Test ASN matches
        let (country, asn) = rules.check_geo(None, Some("AS14061"));
        assert!(country.is_none());
        assert!(asn.is_some());

        let (_, asn) = rules.check_geo(None, Some("AS16509"));
        assert!(asn.is_some());

        // Test non-blocked ASN
        let (_, asn) = rules.check_geo(None, Some("AS12345"));
        assert!(asn.is_none());

        // Test case insensitivity
        let (_, asn) = rules.check_geo(None, Some("as14061"));
        assert!(asn.is_some());
    }

    #[test]
    fn test_geo_blocking_combined() {
        let mut rules = BlockRuleSet::new();
        rules.add_rule("CN", "[Country] Block China");
        rules.add_rule("AS14061", "[ASN] Block DigitalOcean");

        // Test both country and ASN blocked
        let (country, asn) = rules.check_geo(Some("CN"), Some("AS14061"));
        assert!(country.is_some());
        assert!(asn.is_some());

        // Test only country blocked
        let (country, asn) = rules.check_geo(Some("CN"), Some("AS12345"));
        assert!(country.is_some());
        assert!(asn.is_none());

        // Test only ASN blocked
        let (country, asn) = rules.check_geo(Some("US"), Some("AS14061"));
        assert!(country.is_none());
        assert!(asn.is_some());
    }

    #[test]
    fn test_has_geo_rules() {
        let empty_rules = BlockRuleSet::new();
        assert!(!empty_rules.has_geo_rules());

        let mut country_rules = BlockRuleSet::new();
        country_rules.add_rule("CN", "[Country] Block China");
        assert!(country_rules.has_geo_rules());

        let mut asn_rules = BlockRuleSet::new();
        asn_rules.add_rule("AS14061", "[ASN] Block datacenter");
        assert!(asn_rules.has_geo_rules());
    }
}
