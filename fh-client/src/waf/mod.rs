//! OWASP CRS WAF Engine
//!
//! This module implements a native Rust Web Application Firewall (WAF) engine
//! that evaluates OWASP Core Rule Set (CRS) rules against HTTP requests.
//!
//! ## Architecture
//!
//! - `operators`: Pattern matching operators (@rx, @pm, @detectSQLi, etc.)
//! - `transformations`: Data normalization functions (urlDecode, lowercase, etc.)
//! - `context`: Request context for rule evaluation
//! - `engine`: Rule evaluation engine with phase-based processing
//! - `loader`: Load compiled rules from Redis
//!
//! ## Request Phases
//!
//! - Phase 1: Headers only (evaluated before body read)
//! - Phase 2: Headers + body (evaluated after body buffered)

pub mod context;
pub mod engine;
pub mod loader;
pub mod operators;
pub mod transformations;

// Re-export key types for convenient access
pub use context::WafRequestContext;
pub use engine::WafEngine;
pub use loader::load_waf_config;

use ipnetwork::IpNetwork;
use regex::Regex;
use std::collections::HashSet;
use std::sync::Arc;

/// WAF mode: detect (log only) or block (active)
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum WafMode {
    /// Log matches but don't block requests
    Warn,
    /// Actively block matching requests
    Block,
}

impl Default for WafMode {
    fn default() -> Self {
        WafMode::Warn
    }
}

/// Rule severity levels (matching CRS severity)
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Severity {
    Critical,
    Error,
    Warning,
    Notice,
}

impl Severity {
    pub fn from_str(s: &str) -> Self {
        match s.to_uppercase().as_str() {
            "CRITICAL" => Severity::Critical,
            "ERROR" => Severity::Error,
            "WARNING" => Severity::Warning,
            _ => Severity::Notice,
        }
    }
}

/// Rule action after match
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RuleAction {
    /// Block the request (403)
    Block,
    /// Pass (continue to next rule)
    Pass,
    /// Add to anomaly score only
    Score,
    /// Skip all remaining rules (whitelist)
    Allow,
}

impl Default for RuleAction {
    fn default() -> Self {
        RuleAction::Score
    }
}

/// WAF operator types for pattern matching
#[derive(Debug, Clone)]
pub enum WafOperator {
    /// Regex pattern (@rx) - default operator
    Regex(Regex),

    /// Multi-pattern match (@pm/@pmFromFile) - Aho-Corasick automaton
    PatternMatch(aho_corasick::AhoCorasick),

    /// SQL injection detection (@detectSQLi) - libinjection
    DetectSqli,

    /// XSS detection (@detectXSS) - libinjection
    DetectXss,

    /// String begins with (@beginsWith)
    BeginsWith(String),

    /// String contains (@contains)
    Contains(String),

    /// String ends with (@endsWith)
    EndsWith(String),

    /// String equals (@streq)
    StrEq(String),

    /// String is within list (@within)
    Within(Vec<String>),

    /// IP/CIDR match (@ipMatch)
    IpMatch(Vec<IpNetwork>),

    /// Numeric equals (@eq)
    Eq(i64),

    /// Numeric greater than or equal (@ge)
    Ge(i64),

    /// Numeric greater than (@gt)
    Gt(i64),

    /// Numeric less than or equal (@le)
    Le(i64),

    /// Numeric less than (@lt)
    Lt(i64),

    /// Validate UTF-8 encoding (@validateUtf8Encoding)
    ValidateUtf8,

    /// Validate URL encoding (@validateUrlEncoding)
    ValidateUrlEncoding,

    /// Validate byte range (@validateByteRange)
    ValidateByteRange(u8, u8),

    /// Always matches (@unconditionalMatch)
    UnconditionalMatch,

    /// Never matches (@noMatch)
    NoMatch,
}

/// Transformation functions for data normalization
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Transformation {
    // Decoding
    Base64Decode,
    UrlDecode,
    UrlDecodeUni,
    HtmlEntityDecode,
    HexDecode,
    JsDecode,
    CssDecode,
    Utf8ToUnicode,

    // Normalization
    Lowercase,
    Uppercase,
    CompressWhitespace,
    RemoveNulls,
    RemoveWhitespace,
    NormalizePath,
    NormalizePathWin,
    Trim,
    TrimLeft,
    TrimRight,

    // Special
    Length,
    CmdLine,
    ReplaceComments,
    RemoveComments,

    // No transformation (clear inherited)
    None,
}

impl Transformation {
    pub fn from_str(s: &str) -> Option<Self> {
        match s.to_lowercase().as_str() {
            "base64decode" => Some(Transformation::Base64Decode),
            "urldecode" => Some(Transformation::UrlDecode),
            "urldecodeuni" => Some(Transformation::UrlDecodeUni),
            "htmlentitydecode" => Some(Transformation::HtmlEntityDecode),
            "hexdecode" => Some(Transformation::HexDecode),
            "jsdecode" => Some(Transformation::JsDecode),
            "cssdecode" => Some(Transformation::CssDecode),
            "utf8tounicode" => Some(Transformation::Utf8ToUnicode),
            "lowercase" => Some(Transformation::Lowercase),
            "uppercase" => Some(Transformation::Uppercase),
            "compresswhitespace" => Some(Transformation::CompressWhitespace),
            "removenulls" => Some(Transformation::RemoveNulls),
            "removewhitespace" => Some(Transformation::RemoveWhitespace),
            "normalizepath" => Some(Transformation::NormalizePath),
            "normalizepathwin" => Some(Transformation::NormalizePathWin),
            "trim" => Some(Transformation::Trim),
            "trimleft" => Some(Transformation::TrimLeft),
            "trimright" => Some(Transformation::TrimRight),
            "length" => Some(Transformation::Length),
            "cmdline" => Some(Transformation::CmdLine),
            "replacecomments" => Some(Transformation::ReplaceComments),
            "removecomments" => Some(Transformation::RemoveComments),
            "none" => Some(Transformation::None),
            _ => None,
        }
    }
}

/// Variable specification for rule evaluation
#[derive(Debug, Clone)]
pub enum WafVariable {
    // Request line
    RequestMethod,
    RequestUri,
    RequestUriRaw,
    QueryString,
    RequestFilename,
    RequestBasename,
    RequestProtocol,

    // Headers
    RequestHeaders,
    RequestHeadersNames,
    RequestHeaderByName(String),
    RequestCookies,
    RequestCookiesNames,
    RequestCookieByName(String),

    // Arguments
    Args,
    ArgsGet,
    ArgsPost,
    ArgsByName(String),
    ArgsNames,
    ArgsGetNames,
    ArgsPostNames,

    // Body
    RequestBody,
    RequestBodyLength,

    // Connection
    RemoteAddr,
    RemotePort,

    // Transaction (for scoring/chaining)
    Tx(String),

    // XML (for XML bodies)
    Xml(String),

    // Combined sizes
    ArgsCombinedSize,
    FilesCombinedSize,
}

impl WafVariable {
    pub fn from_str(s: &str) -> Option<Self> {
        // Handle specific named variables like REQUEST_HEADERS:User-Agent
        if let Some(colon_pos) = s.find(':') {
            let (var_name, var_key) = s.split_at(colon_pos);
            let var_key = &var_key[1..]; // Skip the colon

            return match var_name.to_uppercase().as_str() {
                "REQUEST_HEADERS" => Some(WafVariable::RequestHeaderByName(var_key.to_string())),
                "REQUEST_COOKIES" => Some(WafVariable::RequestCookieByName(var_key.to_string())),
                "ARGS" => Some(WafVariable::ArgsByName(var_key.to_string())),
                "TX" => Some(WafVariable::Tx(var_key.to_string())),
                "XML" => Some(WafVariable::Xml(var_key.to_string())),
                _ => None,
            };
        }

        match s.to_uppercase().as_str() {
            "REQUEST_METHOD" => Some(WafVariable::RequestMethod),
            "REQUEST_URI" => Some(WafVariable::RequestUri),
            "REQUEST_URI_RAW" => Some(WafVariable::RequestUriRaw),
            "QUERY_STRING" => Some(WafVariable::QueryString),
            "REQUEST_FILENAME" => Some(WafVariable::RequestFilename),
            "REQUEST_BASENAME" => Some(WafVariable::RequestBasename),
            "REQUEST_PROTOCOL" => Some(WafVariable::RequestProtocol),
            "REQUEST_HEADERS" => Some(WafVariable::RequestHeaders),
            "REQUEST_COOKIES" => Some(WafVariable::RequestCookies),
            "ARGS" => Some(WafVariable::Args),
            "ARGS_GET" => Some(WafVariable::ArgsGet),
            "ARGS_POST" => Some(WafVariable::ArgsPost),
            "ARGS_NAMES" => Some(WafVariable::ArgsNames),
            "ARGS_GET_NAMES" => Some(WafVariable::ArgsGetNames),
            "ARGS_POST_NAMES" => Some(WafVariable::ArgsPostNames),
            "REQUEST_BODY" => Some(WafVariable::RequestBody),
            "REQUEST_BODY_LENGTH" => Some(WafVariable::RequestBodyLength),
            "REMOTE_ADDR" => Some(WafVariable::RemoteAddr),
            "REMOTE_PORT" => Some(WafVariable::RemotePort),
            "ARGS_COMBINED_SIZE" => Some(WafVariable::ArgsCombinedSize),
            "FILES_COMBINED_SIZE" => Some(WafVariable::FilesCombinedSize),
            "REQUEST_COOKIES_NAMES" => Some(WafVariable::RequestCookiesNames),
            "REQUEST_HEADERS_NAMES" => Some(WafVariable::RequestHeadersNames),
            _ => None,
        }
    }

    /// Create WafVariable from name and optional selector (for JSON format)
    pub fn from_name_selector(name: &str, selector: Option<&str>) -> Option<Self> {
        match (name.to_uppercase().as_str(), selector) {
            // With selector - specific variable by name
            ("REQUEST_HEADERS", Some(sel)) => Some(WafVariable::RequestHeaderByName(sel.to_string())),
            ("REQUEST_COOKIES", Some(sel)) => Some(WafVariable::RequestCookieByName(sel.to_string())),
            ("ARGS", Some(sel)) => Some(WafVariable::ArgsByName(sel.to_string())),
            ("TX", Some(sel)) => Some(WafVariable::Tx(sel.to_string())),
            ("XML", Some(sel)) => Some(WafVariable::Xml(sel.to_string())),
            // Without selector - use from_str
            (_, None) => Self::from_str(name),
            // Selector with unknown var name - try without selector
            _ => Self::from_str(name),
        }
    }
}

/// A compiled WAF rule ready for evaluation
#[derive(Debug, Clone)]
pub struct CompiledRule {
    /// Rule ID (e.g., "942100")
    pub id: String,

    /// Evaluation phase (1 = headers, 2 = body)
    pub phase: u8,

    /// Variables to check
    pub variables: Vec<WafVariable>,

    /// Operator for matching
    pub operator: WafOperator,

    /// Whether operator is negated
    pub operator_negated: bool,

    /// Transformation chain to apply before matching
    pub transformations: Vec<Transformation>,

    /// Action to take on match
    pub action: RuleAction,

    /// Rule severity
    pub severity: Severity,

    /// Anomaly score delta
    pub score_delta: i32,

    /// Category (e.g., "sqli", "xss")
    pub category: String,

    /// Paranoia level (1-4)
    pub paranoia_level: u8,

    /// Human-readable message
    pub msg: String,

    /// Rule tags for categorization
    pub tags: Vec<String>,

    /// Chained rule (must also match for parent to trigger)
    pub chain_next: Option<Box<CompiledRule>>,
}

/// Per-tenant compiled WAF configuration
#[derive(Debug, Clone)]
pub struct CompiledWafConfig {
    /// Phase 1 rules (headers only)
    pub phase1_rules: Vec<Arc<CompiledRule>>,

    /// Phase 2 rules (headers + body)
    pub phase2_rules: Vec<Arc<CompiledRule>>,

    /// Maximum paranoia level to evaluate
    pub paranoia_level: u8,

    /// Anomaly score threshold for blocking
    pub anomaly_threshold: i32,

    /// Mode: warn (log) or block
    pub mode: WafMode,

    /// Excluded rule IDs
    pub exclusions: HashSet<String>,

    /// Path whitelist (prefix match)
    pub path_whitelist: Vec<String>,

    /// Enabled categories
    pub enabled_categories: HashSet<String>,
}

impl Default for CompiledWafConfig {
    fn default() -> Self {
        Self {
            phase1_rules: Vec::new(),
            phase2_rules: Vec::new(),
            paranoia_level: 1,
            anomaly_threshold: 5,
            mode: WafMode::Warn,
            exclusions: HashSet::new(),
            path_whitelist: Vec::new(),
            enabled_categories: HashSet::new(),
        }
    }
}

/// Result of WAF evaluation
#[derive(Debug, Clone)]
pub enum WafResult {
    /// Request allowed
    Allow,

    /// Request blocked
    Block {
        rule_id: String,
        category: String,
        severity: Severity,
        message: String,
        matched_data: String,
        matched_var: String,
    },

    /// Request scored but below threshold
    Score {
        anomaly_score: i32,
        matches: Vec<RuleMatch>,
    },
}

/// Individual rule match information
#[derive(Debug, Clone)]
pub struct RuleMatch {
    pub rule_id: String,
    pub category: String,
    pub score_delta: i32,
    pub matched_var: String,
    pub matched_data: String,
    pub message: String,
}
