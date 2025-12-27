//! WAF operator implementations
//!
//! This module provides the matching logic for each WAF operator type.

use super::WafOperator;
use regex::Regex;
use std::net::IpAddr;
use std::sync::LazyLock;

/// Placeholder SQLi detection patterns (basic heuristics)
/// TODO: Replace with libinjection when Rust 2024 edition is stable
static SQLI_PATTERNS: LazyLock<Regex> = LazyLock::new(|| {
    // Basic SQL injection detection patterns
    Regex::new(concat!(
        r"(?i)",
        r"(?:union\s+(?:all\s+)?select",
        r"|select\s+[\w*,\s]+\s+from",
        r"|insert\s+into",
        r"|update\s+\w+\s+set",
        r"|delete\s+from",
        r"|drop\s+(?:table|database)",
        r"|--\s*$",
        r"|;\s*--",
        r"|\b(?:and|or)\s+\d+\s*=\s*\d+",
        r"|order\s+by\s+\d+",
        r"|group\s+by\s+\d+",
        r"|\bhaving\s+\d+",
        r"|(?:benchmark|sleep|waitfor|pg_sleep)\s*\(",
        r")"
    )).unwrap()
});

/// Placeholder XSS detection patterns (basic heuristics)
/// TODO: Replace with libinjection when Rust 2024 edition is stable
static XSS_PATTERNS: LazyLock<Regex> = LazyLock::new(|| {
    // Basic XSS detection patterns
    Regex::new(concat!(
        r"(?i)",
        r"(?:<script[^>]*>",
        r"|javascript\s*:",
        r"|on(?:error|load|click|mouseover|focus|blur)\s*=",
        r"|<img[^>]+onerror",
        r"|<svg[^>]+onload",
        r"|<iframe",
        r"|<object",
        r"|<embed",
        r"|<form[^>]+action",
        r"|expression\s*\(",
        r"|vbscript\s*:",
        r")"
    )).unwrap()
});

impl WafOperator {
    /// Evaluate the operator against a value
    ///
    /// Returns true if the operator matches the value.
    /// For most operators, this means the rule should trigger.
    /// For validation operators, true means INVALID (triggers rule).
    pub fn evaluate(&self, value: &str) -> bool {
        match self {
            WafOperator::Regex(regex) => regex.is_match(value),

            WafOperator::PatternMatch(ac) => ac.is_match(value),

            WafOperator::DetectSqli => {
                // Placeholder SQLi detection using regex patterns
                // TODO: Replace with libinjection when Rust 2024 edition is stable
                SQLI_PATTERNS.is_match(value)
            }

            WafOperator::DetectXss => {
                // Placeholder XSS detection using regex patterns
                // TODO: Replace with libinjection when Rust 2024 edition is stable
                XSS_PATTERNS.is_match(value)
            }

            WafOperator::BeginsWith(pattern) => value.starts_with(pattern),

            WafOperator::Contains(pattern) => value.contains(pattern),

            WafOperator::EndsWith(pattern) => value.ends_with(pattern),

            WafOperator::StrEq(pattern) => value == pattern,

            WafOperator::Within(patterns) => patterns.iter().any(|p| p == value),

            WafOperator::IpMatch(networks) => {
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
                std::str::from_utf8(value.as_bytes()).is_err()
            }

            WafOperator::ValidateUrlEncoding => {
                // Return true if INVALID (triggers rule)
                !is_valid_url_encoding(value)
            }

            WafOperator::ValidateByteRange(min, max) => {
                // Return true if any byte is outside range (triggers rule)
                value.as_bytes().iter().any(|&b| b < *min || b > *max)
            }

            WafOperator::UnconditionalMatch => true,

            WafOperator::NoMatch => false,
        }
    }

    /// Get the SQLi fingerprint if this is a DetectSqli operator and value matches
    /// TODO: Return proper fingerprint when libinjection is available
    pub fn get_sqli_fingerprint(&self, value: &str) -> Option<String> {
        if matches!(self, WafOperator::DetectSqli) {
            if SQLI_PATTERNS.is_match(value) {
                // Placeholder fingerprint until libinjection is available
                return Some("sqli_detected".to_string());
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
