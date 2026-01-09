//! WAF operator implementations
//!
//! This module provides the matching logic for each WAF operator type.
//! Uses libinjection for accurate SQLi and XSS detection.

// get_sqli_fingerprint for future SQL injection logging
#![allow(dead_code)]

use super::WafOperator;
use std::net::IpAddr;

impl WafOperator {
    /// Evaluate the operator against a value
    ///
    /// Returns true if the operator matches the value.
    /// For most operators, this means the rule should trigger.
    /// For validation operators, true means INVALID (triggers rule).
    #[inline]
    pub fn evaluate(&self, value: &str) -> bool {
        match self {
            WafOperator::Regex(regex) => regex.is_match(value),

            WafOperator::PatternMatch(ac) => ac.is_match(value),

            WafOperator::DetectSqli => {
                // Fast path: skip very short values (libinjection needs at least a few chars)
                if value.len() < 3 {
                    return false;
                }

                // Use libinjection's SQL injection detection
                // Returns DetectionResult with fingerprint Option<Fingerprint>
                let result = libinjectionrs::detect_sqli(value.as_bytes());
                result.fingerprint.is_some()
            }

            WafOperator::DetectXss => {
                // Fast path: skip very short values
                if value.len() < 3 {
                    return false;
                }

                // Use libinjection's XSS detection
                // Returns XssResult enum (Safe or Xss)
                let result = libinjectionrs::detect_xss(value.as_bytes());
                result.is_injection()
            }

            WafOperator::BeginsWith(pattern) => {
                // Fast path: length check
                value.len() >= pattern.len() && value.starts_with(pattern)
            }

            WafOperator::Contains(pattern) => {
                // Fast path: length check
                value.len() >= pattern.len() && value.contains(pattern)
            }

            WafOperator::EndsWith(pattern) => {
                // Fast path: length check
                value.len() >= pattern.len() && value.ends_with(pattern)
            }

            WafOperator::StrEq(pattern) => {
                // Fast path: length check first
                value.len() == pattern.len() && value == pattern
            }

            WafOperator::Within(patterns) => {
                // Fast path: check if any pattern matches the value's length
                let vlen = value.len();
                patterns.iter().any(|p| p.len() == vlen && p == value)
            }

            WafOperator::IpMatch(networks) => {
                // Fast path: basic IP format check
                if value.is_empty() || value.len() > 45 {
                    return false;
                }
                // Quick check for IP-like characters
                if !value.bytes().all(|b| b.is_ascii_digit() || b == b'.' || b == b':') {
                    return false;
                }
                if let Ok(ip) = value.parse::<IpAddr>() {
                    networks.iter().any(|n| n.contains(ip))
                } else {
                    false
                }
            }

            WafOperator::Eq(n) => value.parse::<i64>().map(|v| v == *n).unwrap_or(false),

            WafOperator::Ge(n) => value.parse::<i64>().map(|v| v >= *n).unwrap_or(false),

            WafOperator::Gt(n) => value.parse::<i64>().map(|v| v > *n).unwrap_or(false),

            WafOperator::Le(n) => value.parse::<i64>().map(|v| v <= *n).unwrap_or(false),

            WafOperator::Lt(n) => value.parse::<i64>().map(|v| v < *n).unwrap_or(false),

            WafOperator::ValidateUtf8 => {
                // Return true if INVALID (triggers rule)
                // Fast path: all ASCII bytes are valid UTF-8
                if value.is_ascii() {
                    return false;
                }
                std::str::from_utf8(value.as_bytes()).is_err()
            }

            WafOperator::ValidateUrlEncoding => {
                // Fast path: no percent signs means valid
                if !value.contains('%') {
                    return false;
                }
                // Return true if INVALID (triggers rule)
                !is_valid_url_encoding(value)
            }

            WafOperator::ValidateByteRange(ranges) => {
                // Fast path: empty string is valid
                if value.is_empty() {
                    return false;
                }
                // Return true if any byte is NOT in any of the allowed ranges (triggers rule)
                value.as_bytes().iter().any(|&b| {
                    !ranges.iter().any(|(min, max)| b >= *min && b <= *max)
                })
            }

            WafOperator::UnconditionalMatch => true,

            WafOperator::NoMatch => false,
        }
    }

    /// Get the SQLi fingerprint if this is a DetectSqli operator and value matches.
    /// Uses libinjection to extract the SQL fingerprint for attack attribution.
    pub fn get_sqli_fingerprint(&self, value: &str) -> Option<String> {
        if matches!(self, WafOperator::DetectSqli) {
            let result = libinjectionrs::detect_sqli(value.as_bytes());
            if let Some(fingerprint) = result.fingerprint {
                return Some(fingerprint.to_string());
            }
        }
        None
    }
}

/// Validate URL encoding
///
/// Returns true if the URL encoding is valid, false otherwise.
fn is_valid_url_encoding(value: &str) -> bool {
    let bytes = value.as_bytes();
    let mut i = 0;

    while i < bytes.len() {
        if bytes[i] == b'%' {
            // Check if we have at least 2 more characters
            if i + 2 >= bytes.len() {
                return false;
            }

            // Check if the next two characters are valid hex
            let hex1 = bytes[i + 1];
            let hex2 = bytes[i + 2];

            if !is_hex_char(hex1) || !is_hex_char(hex2) {
                return false;
            }

            i += 3;
        } else {
            i += 1;
        }
    }

    true
}

#[inline]
fn is_hex_char(c: u8) -> bool {
    matches!(c, b'0'..=b'9' | b'a'..=b'f' | b'A'..=b'F')
}

#[cfg(test)]
mod tests {
    use super::*;
    use regex::Regex;

    #[test]
    fn test_regex_operator() {
        let op = WafOperator::Regex(Regex::new(r"(?i)select.*from").unwrap());
        assert!(op.evaluate("SELECT * FROM users"));
        assert!(op.evaluate("select id from table"));
        assert!(!op.evaluate("normal text"));
    }

    #[test]
    fn test_string_operators() {
        let begins = WafOperator::BeginsWith("/admin".to_string());
        assert!(begins.evaluate("/admin/users"));
        assert!(!begins.evaluate("/api/admin"));

        let contains = WafOperator::Contains("script".to_string());
        assert!(contains.evaluate("<script>alert(1)</script>"));
        assert!(!contains.evaluate("normal text"));

        let ends = WafOperator::EndsWith(".php".to_string());
        assert!(ends.evaluate("/index.php"));
        assert!(!ends.evaluate("/index.html"));

        let eq = WafOperator::StrEq("GET".to_string());
        assert!(eq.evaluate("GET"));
        assert!(!eq.evaluate("POST"));
    }

    #[test]
    fn test_numeric_operators() {
        let eq = WafOperator::Eq(100);
        assert!(eq.evaluate("100"));
        assert!(!eq.evaluate("99"));

        let ge = WafOperator::Ge(100);
        assert!(ge.evaluate("100"));
        assert!(ge.evaluate("101"));
        assert!(!ge.evaluate("99"));

        let gt = WafOperator::Gt(100);
        assert!(gt.evaluate("101"));
        assert!(!gt.evaluate("100"));

        let le = WafOperator::Le(100);
        assert!(le.evaluate("100"));
        assert!(le.evaluate("99"));
        assert!(!le.evaluate("101"));

        let lt = WafOperator::Lt(100);
        assert!(lt.evaluate("99"));
        assert!(!lt.evaluate("100"));
    }

    #[test]
    fn test_url_encoding_validation() {
        assert!(is_valid_url_encoding("hello%20world"));
        assert!(is_valid_url_encoding("test%2F%3A"));
        assert!(!is_valid_url_encoding("invalid%2"));
        assert!(!is_valid_url_encoding("invalid%ZZ"));
        assert!(is_valid_url_encoding("no-encoding"));
    }

    #[test]
    fn test_ip_match() {
        use ipnetwork::IpNetwork;

        let networks = vec![
            "192.168.1.0/24".parse::<IpNetwork>().unwrap(),
            "10.0.0.0/8".parse::<IpNetwork>().unwrap(),
        ];
        let op = WafOperator::IpMatch(networks);

        assert!(op.evaluate("192.168.1.100"));
        assert!(op.evaluate("10.0.0.1"));
        assert!(!op.evaluate("8.8.8.8"));
        assert!(!op.evaluate("not-an-ip"));
    }

    #[test]
    fn test_special_operators() {
        assert!(WafOperator::UnconditionalMatch.evaluate("anything"));
        assert!(!WafOperator::NoMatch.evaluate("anything"));
    }
}
