//! WAF transformation functions
//!
//! This module provides data normalization functions that are applied
//! to request data before pattern matching. These correspond to
//! ModSecurity's t: transformation functions.

use super::Transformation;
use regex::Regex;
use std::borrow::Cow;
use std::sync::LazyLock;

/// Apply a chain of transformations to a value
///
/// Uses Cow<str> internally to minimize allocations when possible.
pub fn apply_transformations(value: &str, transforms: &[Transformation]) -> String {
    // Fast path: no transformations
    if transforms.is_empty() {
        return value.to_string();
    }

    // Fast path: only t:none
    if transforms.len() == 1 && transforms[0] == Transformation::None {
        return value.to_string();
    }

    // Check for t:none anywhere in the chain (it clears all)
    if transforms.contains(&Transformation::None) {
        return value.to_string();
    }

    // Single transformation - avoid intermediate allocation
    if transforms.len() == 1 {
        return apply_single_transformation(value, transforms[0]);
    }

    // Multiple transformations - chain them
    let mut result = Cow::Borrowed(value);

    for t in transforms {
        result = Cow::Owned(apply_single_transformation(&result, *t));
    }

    result.into_owned()
}

/// Apply a single transformation
fn apply_single_transformation(value: &str, transform: Transformation) -> String {
    match transform {
        Transformation::Lowercase => {
            // Fast path: check if already lowercase
            if value.bytes().all(|b| !b.is_ascii_uppercase()) {
                value.to_string()
            } else {
                value.to_lowercase()
            }
        }

        Transformation::Uppercase => {
            // Fast path: check if already uppercase
            if value.bytes().all(|b| !b.is_ascii_lowercase()) {
                value.to_string()
            } else {
                value.to_uppercase()
            }
        }

        Transformation::UrlDecode => url_decode(value),

        Transformation::UrlDecodeUni => url_decode_uni(value),

        Transformation::HtmlEntityDecode => html_entity_decode(value),

        Transformation::Base64Decode => base64_decode(value),

        Transformation::HexDecode => hex_decode(value),

        Transformation::JsDecode => js_decode(value),

        Transformation::CssDecode => css_decode(value),

        Transformation::Utf8ToUnicode => utf8_to_unicode(value),

        Transformation::RemoveNulls => {
            // Fast path: no nulls
            if !value.contains('\0') {
                value.to_string()
            } else {
                value.replace('\0', "")
            }
        }

        Transformation::RemoveWhitespace => {
            // Fast path: no whitespace
            if !value.bytes().any(|b| b.is_ascii_whitespace()) {
                value.to_string()
            } else {
                value.chars().filter(|c| !c.is_whitespace()).collect()
            }
        }

        Transformation::CompressWhitespace => compress_whitespace(value),

        Transformation::NormalizePath => normalize_path(value),

        Transformation::NormalizePathWin => normalize_path_win(value),

        Transformation::Trim => {
            let trimmed = value.trim();
            if trimmed.len() == value.len() {
                value.to_string()
            } else {
                trimmed.to_string()
            }
        }

        Transformation::TrimLeft => {
            let trimmed = value.trim_start();
            if trimmed.len() == value.len() {
                value.to_string()
            } else {
                trimmed.to_string()
            }
        }

        Transformation::TrimRight => {
            let trimmed = value.trim_end();
            if trimmed.len() == value.len() {
                value.to_string()
            } else {
                trimmed.to_string()
            }
        }

        Transformation::Length => value.len().to_string(),

        Transformation::CmdLine => cmd_line_normalize(value),

        Transformation::ReplaceComments => replace_comments(value),

        Transformation::RemoveComments => remove_comments(value),

        Transformation::None => value.to_string(),
    }
}

/// URL decode (standard percent-encoding)
fn url_decode(value: &str) -> String {
    // Fast path: no percent encoding
    if !value.contains('%') {
        return value.to_string();
    }
    percent_encoding::percent_decode_str(value)
        .decode_utf8_lossy()
        .into_owned()
}

/// URL decode with Unicode support
fn url_decode_uni(value: &str) -> String {
    // Fast path: no percent encoding
    if !value.contains('%') {
        return value.to_string();
    }
    let mut result = String::with_capacity(value.len());
    let bytes = value.as_bytes();
    let mut i = 0;

    while i < bytes.len() {
        if bytes[i] == b'%' {
            // Try %uXXXX format (Unicode)
            if i + 5 < bytes.len() && bytes[i + 1] == b'u' {
                if let Some(ch) = parse_unicode_escape(&bytes[i + 2..i + 6]) {
                    result.push(ch);
                    i += 6;
                    continue;
                }
            }

            // Try %XX format (standard)
            if i + 2 < bytes.len() {
                if let Some(byte) = parse_hex_byte(bytes[i + 1], bytes[i + 2]) {
                    result.push(byte as char);
                    i += 3;
                    continue;
                }
            }
        }

        result.push(bytes[i] as char);
        i += 1;
    }

    result
}

/// Parse %uXXXX Unicode escape
fn parse_unicode_escape(bytes: &[u8]) -> Option<char> {
    if bytes.len() < 4 {
        return None;
    }

    let hex_str = std::str::from_utf8(&bytes[..4]).ok()?;
    let code_point = u32::from_str_radix(hex_str, 16).ok()?;
    char::from_u32(code_point)
}

/// Parse %XX hex byte
fn parse_hex_byte(h1: u8, h2: u8) -> Option<u8> {
    let d1 = hex_digit(h1)?;
    let d2 = hex_digit(h2)?;
    Some((d1 << 4) | d2)
}

fn hex_digit(c: u8) -> Option<u8> {
    match c {
        b'0'..=b'9' => Some(c - b'0'),
        b'a'..=b'f' => Some(c - b'a' + 10),
        b'A'..=b'F' => Some(c - b'A' + 10),
        _ => None,
    }
}

/// HTML entity decode
fn html_entity_decode(value: &str) -> String {
    // Use html-escape crate for basic decoding
    let decoded = html_escape::decode_html_entities(value);

    // Handle numeric entities that might not be covered
    let mut result = decoded.into_owned();

    // Handle &#xHH; and &#DDD; patterns
    static NUMERIC_ENTITY: LazyLock<Regex> =
        LazyLock::new(|| Regex::new(r"&#x([0-9a-fA-F]+);|&#(\d+);").unwrap());

    result = NUMERIC_ENTITY
        .replace_all(&result, |caps: &regex::Captures| {
            if let Some(hex) = caps.get(1) {
                // &#xHH;
                if let Ok(code) = u32::from_str_radix(hex.as_str(), 16) {
                    if let Some(ch) = char::from_u32(code) {
                        return ch.to_string();
                    }
                }
            } else if let Some(dec) = caps.get(2) {
                // &#DDD;
                if let Ok(code) = dec.as_str().parse::<u32>() {
                    if let Some(ch) = char::from_u32(code) {
                        return ch.to_string();
                    }
                }
            }
            caps[0].to_string()
        })
        .into_owned();

    result
}

/// Base64 decode
fn base64_decode(value: &str) -> String {
    use base64::Engine;
    base64::engine::general_purpose::STANDARD
        .decode(value.trim())
        .map(|bytes| String::from_utf8_lossy(&bytes).into_owned())
        .unwrap_or_else(|_| value.to_string())
}

/// Hex decode (convert hex string to bytes)
fn hex_decode(value: &str) -> String {
    let mut result = String::new();
    let mut chars = value.chars().peekable();

    while let Some(c1) = chars.next() {
        if let Some(c2) = chars.next() {
            let hex = format!("{}{}", c1, c2);
            if let Ok(byte) = u8::from_str_radix(&hex, 16) {
                result.push(byte as char);
            } else {
                result.push(c1);
                result.push(c2);
            }
        } else {
            result.push(c1);
        }
    }

    result
}

/// JavaScript string decode
fn js_decode(value: &str) -> String {
    let mut result = String::with_capacity(value.len());
    let mut chars = value.chars().peekable();

    while let Some(c) = chars.next() {
        if c == '\\' {
            match chars.next() {
                Some('n') => result.push('\n'),
                Some('r') => result.push('\r'),
                Some('t') => result.push('\t'),
                Some('\\') => result.push('\\'),
                Some('\'') => result.push('\''),
                Some('"') => result.push('"'),
                Some('0') => result.push('\0'),
                Some('x') => {
                    // \xHH
                    let mut hex = String::new();
                    for _ in 0..2 {
                        if let Some(h) = chars.next() {
                            hex.push(h);
                        }
                    }
                    if let Ok(byte) = u8::from_str_radix(&hex, 16) {
                        result.push(byte as char);
                    }
                }
                Some('u') => {
                    // \uHHHH
                    let mut hex = String::new();
                    for _ in 0..4 {
                        if let Some(h) = chars.next() {
                            hex.push(h);
                        }
                    }
                    if let Ok(code) = u32::from_str_radix(&hex, 16) {
                        if let Some(ch) = char::from_u32(code) {
                            result.push(ch);
                        }
                    }
                }
                Some(other) => {
                    result.push('\\');
                    result.push(other);
                }
                None => result.push('\\'),
            }
        } else {
            result.push(c);
        }
    }

    result
}

/// CSS string decode
fn css_decode(value: &str) -> String {
    let mut result = String::with_capacity(value.len());
    let mut chars = value.chars().peekable();

    while let Some(c) = chars.next() {
        if c == '\\' {
            // CSS escape: \HHHHHH (1-6 hex digits) followed by optional whitespace
            let mut hex = String::new();
            while hex.len() < 6 {
                match chars.peek() {
                    Some(h) if h.is_ascii_hexdigit() => {
                        hex.push(*h);
                        chars.next();
                    }
                    _ => break,
                }
            }

            if !hex.is_empty() {
                // Skip optional whitespace after hex
                if let Some(ws) = chars.peek() {
                    if ws.is_whitespace() {
                        chars.next();
                    }
                }

                if let Ok(code) = u32::from_str_radix(&hex, 16) {
                    if let Some(ch) = char::from_u32(code) {
                        result.push(ch);
                        continue;
                    }
                }
            }

            // Not a valid CSS escape, just include backslash
            result.push('\\');
        } else {
            result.push(c);
        }
    }

    result
}

/// Convert UTF-8 encoded characters to Unicode escape sequences.
/// ASCII characters (0x00-0x7F) are preserved, non-ASCII characters
/// are converted to \uXXXX format.
fn utf8_to_unicode(value: &str) -> String {
    let mut result = String::with_capacity(value.len() * 2);

    for c in value.chars() {
        if c.is_ascii() {
            result.push(c);
        } else {
            // Convert to \uXXXX format
            let code = c as u32;
            if code <= 0xFFFF {
                // Basic Multilingual Plane - single \uXXXX
                result.push_str(&format!("\\u{:04x}", code));
            } else {
                // Supplementary planes - use surrogate pairs
                let high = ((code - 0x10000) >> 10) + 0xD800;
                let low = ((code - 0x10000) & 0x3FF) + 0xDC00;
                result.push_str(&format!("\\u{:04x}\\u{:04x}", high, low));
            }
        }
    }

    result
}

/// Compress multiple whitespace characters into single space
fn compress_whitespace(value: &str) -> String {
    static WS: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"\s+").unwrap());
    WS.replace_all(value, " ").into_owned()
}

/// Normalize path (remove .., /, etc.)
fn normalize_path(value: &str) -> String {
    let mut result = value.to_string();

    // Decode URL encoding first
    result = url_decode(&result);

    // Replace backslashes with forward slashes
    result = result.replace('\\', "/");

    // Remove multiple slashes
    static MULTI_SLASH: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"/+").unwrap());
    result = MULTI_SLASH.replace_all(&result, "/").into_owned();

    // Remove /./ sequences
    while result.contains("/./") {
        result = result.replace("/./", "/");
    }

    // Handle /../ sequences (path traversal)
    static PARENT_DIR: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"/[^/]+/\.\.(/|$)").unwrap());
    while PARENT_DIR.is_match(&result) {
        result = PARENT_DIR.replace(&result, "/").into_owned();
    }

    // Remove leading /../
    while result.starts_with("/../") {
        result = result[3..].to_string();
    }

    result
}

/// Normalize Windows path
fn normalize_path_win(value: &str) -> String {
    let mut result = normalize_path(value);

    // Also handle Windows-specific patterns
    result = result.replace('\\', "/");

    result
}

/// Command line normalization
fn cmd_line_normalize(value: &str) -> String {
    let mut result = value.to_string();

    // Convert to lowercase
    result = result.to_lowercase();

    // Compress whitespace
    result = compress_whitespace(&result);

    // Remove quotes
    result = result.replace('"', "");
    result = result.replace('\'', "");

    // Remove backslash-newline sequences
    result = result.replace("\\\n", "");
    result = result.replace("\\\r\n", "");

    // Replace common shell metacharacters
    result = result.replace('^', "");
    result = result.replace('`', "");

    result.trim().to_string()
}

/// Replace SQL/C-style comments with space
fn replace_comments(value: &str) -> String {
    static COMMENTS: LazyLock<Regex> =
        LazyLock::new(|| Regex::new(r"/\*.*?\*/|--[^\r\n]*|#[^\r\n]*").unwrap());
    COMMENTS.replace_all(value, " ").into_owned()
}

/// Remove SQL/C-style comments entirely
fn remove_comments(value: &str) -> String {
    static COMMENTS: LazyLock<Regex> =
        LazyLock::new(|| Regex::new(r"/\*.*?\*/|--[^\r\n]*|#[^\r\n]*").unwrap());
    COMMENTS.replace_all(value, "").into_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_url_decode() {
        assert_eq!(url_decode("hello%20world"), "hello world");
        assert_eq!(url_decode("test%2F%3A"), "test/:");
        assert_eq!(url_decode("no-encoding"), "no-encoding");
    }

    #[test]
    fn test_url_decode_uni() {
        assert_eq!(url_decode_uni("hello%20world"), "hello world");
        assert_eq!(url_decode_uni("%u0041%u0042"), "AB");
    }

    #[test]
    fn test_html_entity_decode() {
        assert_eq!(html_entity_decode("&lt;script&gt;"), "<script>");
        assert_eq!(html_entity_decode("&#60;"), "<");
        assert_eq!(html_entity_decode("&#x3c;"), "<");
        assert_eq!(html_entity_decode("&amp;"), "&");
    }

    #[test]
    fn test_base64_decode() {
        assert_eq!(base64_decode("SGVsbG8gV29ybGQ="), "Hello World");
        assert_eq!(base64_decode("dGVzdA=="), "test");
    }

    #[test]
    fn test_js_decode() {
        assert_eq!(js_decode(r"\x41\x42"), "AB");
        assert_eq!(js_decode(r"\u0041\u0042"), "AB");
        assert_eq!(js_decode(r"\n\t"), "\n\t");
    }

    #[test]
    fn test_compress_whitespace() {
        assert_eq!(compress_whitespace("hello   world"), "hello world");
        assert_eq!(compress_whitespace("a\t\n  b"), "a b");
    }

    #[test]
    fn test_normalize_path() {
        assert_eq!(normalize_path("/foo/bar/../baz"), "/foo/baz");
        assert_eq!(normalize_path("/foo/./bar"), "/foo/bar");
        assert_eq!(normalize_path("//foo//bar"), "/foo/bar");
        assert_eq!(normalize_path("/foo\\bar"), "/foo/bar");
    }

    #[test]
    fn test_cmd_line_normalize() {
        assert_eq!(cmd_line_normalize("CMD  /C"), "cmd /c");
        assert_eq!(cmd_line_normalize("\"ls\" -la"), "ls -la");
    }

    #[test]
    fn test_replace_comments() {
        assert_eq!(replace_comments("SELECT /* comment */ *"), "SELECT   *");
        assert_eq!(replace_comments("value -- comment\nmore"), "value  \nmore");
    }

    #[test]
    fn test_transformation_chain() {
        let transforms = vec![Transformation::UrlDecode, Transformation::Lowercase];
        assert_eq!(apply_transformations("HELLO%20WORLD", &transforms), "hello world");
    }

    #[test]
    fn test_none_clears_chain() {
        let transforms = vec![Transformation::Lowercase, Transformation::None];
        assert_eq!(apply_transformations("HELLO", &transforms), "HELLO");
    }
}
