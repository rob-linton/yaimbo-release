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
//! - `prefilter`: Category prefiltering using Aho-Corasick for fast token detection
//! - `cache`: Request signature caching for repeated requests
//! - `trust`: Trust-tiered threshold adaptation to prevent false positive death spirals
//!
//! ## Request/Response Phases
//!
//! - Phase 1: Request headers only (evaluated before body read)
//! - Phase 2: Request headers + body (evaluated after body buffered)
//! - Phase 3: Response headers only (opt-in, evaluated after upstream response)
//! - Phase 4: Response headers + body (opt-in, evaluated after response buffered)
//!
//! ## Performance Optimizations
//!
//! 1. **Category Prefiltering**: Uses Aho-Corasick to detect attack tokens.
//!    If no tokens found for a category, all rules in that category are skipped.
//!
//! 2. **Request Caching**: Caches WAF results by request signature (method + path + query + body hash).
//!    Provides 10-50x speedup for repeated identical requests.
//!
//! 3. **Transformation Memoization**: Caches transformation results to avoid
//!    re-computing the same transformations on the same values.
//!
//! 4. **Cost-Based Rule Ordering**: Rules are sorted by operator cost so cheap
//!    rules run first, allowing early detection.

// Many types/methods are part of the public API for future phases and dashboard integration
#![allow(dead_code)]

pub mod cache;
pub mod context;
pub mod engine;
pub mod loader;
pub mod operators;
pub mod prefilter;
pub mod transformations;
pub mod trust;

// Re-export key types for convenient access
pub use cache::WafResultCache;
pub use context::{WafRequestContext, WafResponseContext};
pub use engine::WafEngine;
pub use loader::load_waf_config;
pub use trust::{
    BehavioralSignals, IpTrustProfile, TrustCacheStats, TrustConfig, TrustLevel,
    TrustProfileCache,
};

// Re-export types needed for WAF test mode
// (RuleMatch and Severity are defined in this file)

// Performance tier is also commonly used
// (PerformanceTier is defined in this file, so no need for pub use)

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

/// Performance tier for WAF rule classification
///
/// Rules are classified into tiers based on their computational cost:
/// - Essential (High Performance): ~50k+ RPS, basic protection (~30 rules)
/// - Balanced (Standard): ~25k+ RPS, standard protection (~390 rules)
/// - Comprehensive (Maximum Security): ~10k+ RPS, full protection (~505 rules)
///
/// Note: Most OWASP CRS rules use regex (@rx) which has a base cost of 100+,
/// placing them in the Balanced tier. Only rules using fast operators like
/// @pm (Aho-Corasick, cost 50), @ipMatch (cost 60), or simple comparisons
/// (cost 5-25) can qualify for Essential tier.
///
/// Tier selection criteria:
/// - Operator cost (libinjection > regex > Aho-Corasick > string ops)
/// - Variable count (more variables = more evaluations)
/// - Chaining (chained rules require multiple matches)
/// - Paranoia level (PL3+ = Comprehensive)
/// - Character anomaly rules (942420, 942430 = Comprehensive)
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum PerformanceTier {
    /// High performance, basic protection
    /// - ~30 rules, 50k+ RPS
    /// - PL1 rules with cost <= 70 (includes @pm, @ipMatch)
    /// - Up to 5 variables, no chaining
    /// - CRITICAL/ERROR severity only
    /// - Primarily @pm/@pmFromFile and simple comparison rules
    /// - Best for: static sites, CDN, high-RPS APIs where latency is critical
    Essential,

    /// Medium performance, standard protection
    /// - ~390 rules (includes Essential), 25k+ RPS
    /// - PL1-2 rules with cost < 180
    /// - Includes most regex patterns (@rx)
    /// - Excludes libinjection (@detectSqli, @detectXss)
    /// - Best for: most web apps, e-commerce, APIs
    #[default]
    Balanced,

    /// Lower performance, maximum protection
    /// - ~505 rules (all rules), 10k+ RPS
    /// - All PL1-4 rules including libinjection
    /// - Includes character anomaly rules (942420, 942430)
    /// - Best for: banking, healthcare, PCI compliance, high-security targets
    Comprehensive,
}

impl PerformanceTier {
    /// Get the human-readable name
    pub fn name(&self) -> &'static str {
        match self {
            PerformanceTier::Essential => "Essential",
            PerformanceTier::Balanced => "Balanced",
            PerformanceTier::Comprehensive => "Comprehensive",
        }
    }

    /// Parse from string (case-insensitive)
    pub fn from_str(s: &str) -> Option<Self> {
        match s.to_lowercase().as_str() {
            "essential" => Some(PerformanceTier::Essential),
            "balanced" => Some(PerformanceTier::Balanced),
            "comprehensive" => Some(PerformanceTier::Comprehensive),
            _ => None,
        }
    }

    /// Get approximate RPS for this tier
    pub fn expected_rps(&self) -> &'static str {
        match self {
            PerformanceTier::Essential => "50,000+",
            PerformanceTier::Balanced => "25,000+",
            PerformanceTier::Comprehensive => "10,000+",
        }
    }

    /// Get approximate rule count for this tier
    pub fn expected_rules(&self) -> &'static str {
        match self {
            PerformanceTier::Essential => "~30",
            PerformanceTier::Balanced => "~390",
            PerformanceTier::Comprehensive => "~505",
        }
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

    /// Check if this is a high-severity rule (Critical or Error)
    ///
    /// Used for Essential tier filtering - only high-severity rules
    /// are included in the lightweight ruleset.
    pub fn is_critical_or_error(&self) -> bool {
        matches!(self, Severity::Critical | Severity::Error)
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
    /// Stores a list of allowed byte ranges (inclusive)
    ValidateByteRange(Vec<(u8, u8)>),

    /// Always matches (@unconditionalMatch)
    UnconditionalMatch,

    /// Never matches (@noMatch)
    NoMatch,
}

impl WafOperator {
    /// Get the relative cost of evaluating this operator
    ///
    /// Lower values = cheaper to evaluate
    /// Used for sorting rules so cheap checks run first
    pub fn cost(&self) -> u32 {
        match self {
            // Instant - no computation
            WafOperator::NoMatch | WafOperator::UnconditionalMatch => 1,

            // Very cheap - numeric comparison
            WafOperator::Eq(_)
            | WafOperator::Ge(_)
            | WafOperator::Gt(_)
            | WafOperator::Le(_)
            | WafOperator::Lt(_) => 5,

            // Cheap - simple string operations
            WafOperator::StrEq(_) => 10,
            WafOperator::BeginsWith(_) => 12,
            WafOperator::EndsWith(_) => 12,

            // Moderate - string scanning
            WafOperator::Contains(_) => 15,
            WafOperator::Within(patterns) => 15 + patterns.len() as u32,

            // Moderate - byte validation
            WafOperator::ValidateUtf8 => 20,
            WafOperator::ValidateByteRange(ranges) => 20 + ranges.len() as u32,
            WafOperator::ValidateUrlEncoding => 25,

            // Moderate-expensive - Aho-Corasick (linear but multiple patterns)
            WafOperator::PatternMatch(_) => 50,

            // Expensive - IP parsing + network matching
            WafOperator::IpMatch(networks) => 60 + networks.len() as u32 * 2,

            // Expensive - regex evaluation
            // Cost scales with pattern complexity
            WafOperator::Regex(re) => {
                let pattern = re.as_str();
                let base = 100;
                let len_cost = (pattern.len() / 10) as u32;
                let complexity = Self::regex_complexity_score(pattern);
                base + len_cost + complexity
            }

            // Very expensive - heuristic detection (multiple checks)
            WafOperator::DetectSqli => 200,
            WafOperator::DetectXss => 200,
        }
    }

    /// Estimate regex complexity based on pattern characteristics
    ///
    /// Analyzes the pattern for features that typically increase
    /// evaluation time due to backtracking, alternation, or lookaround.
    ///
    /// # Scoring factors
    /// - Backtracking patterns (`.*, .+`) add cost
    /// - Alternation (`|`) adds cost per alternative
    /// - Nested groups increase cost with depth
    /// - Lookahead/lookbehind are expensive
    fn regex_complexity_score(pattern: &str) -> u32 {
        let mut score = 0u32;

        // Backtracking indicators - patterns that can cause exponential matching
        // .* is the worst offender as it can match everything then backtrack
        if pattern.contains(".*") {
            score += 20;
        }
        // .+ is slightly better as it requires at least one char
        if pattern.contains(".+") {
            score += 15;
        }
        // Non-greedy variants are generally better but still have cost
        if pattern.contains(".*?") || pattern.contains(".+?") {
            score += 10;
        }

        // Alternation count - each | means multiple paths to try
        let alternations = pattern.matches('|').count() as u32;
        score += alternations * 5;

        // Nested group depth - deeper nesting = more complex state machine
        let group_depth = pattern
            .chars()
            .fold((0u32, 0u32), |(max, cur), c| match c {
                '(' => (max.max(cur + 1), cur + 1),
                ')' => (max, cur.saturating_sub(1)),
                _ => (max, cur),
            })
            .0;
        score += group_depth * 10;

        // Lookahead/lookbehind are expensive as they require additional matching
        // without consuming input
        if pattern.contains("(?=") || pattern.contains("(?!") {
            score += 30;
        }
        if pattern.contains("(?<=") || pattern.contains("(?<!") {
            score += 40; // Lookbehind is typically more expensive
        }

        // Character class complexity
        let bracket_count = pattern.matches('[').count() as u32;
        score += bracket_count * 2;

        // Repetition operators with ranges {n,m} can be expensive
        if pattern.contains('{') {
            score += 10;
        }

        score
    }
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
    /// Full HTTP request line (e.g., "GET /path HTTP/1.1")
    RequestLine,

    // Headers
    RequestHeaders,
    RequestHeadersNames,
    RequestHeaderByName(String),
    /// Count of a specific header (for &REQUEST_HEADERS:X - returns "0" or "1"+)
    RequestHeaderCount(String),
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

    // File upload variables
    FilesNames,
    FilesSizes,
    FilesContentTypes,

    // Response status and headers (Phase 3)
    /// HTTP response status code as string (e.g., "200", "500")
    ResponseStatus,
    /// HTTP response protocol (e.g., "HTTP/1.1")
    ResponseProtocol,
    /// All response headers (collection)
    ResponseHeaders,
    /// All response header names
    ResponseHeadersNames,
    /// Specific response header by name
    ResponseHeaderByName(String),
    /// Count of a specific response header
    ResponseHeaderCount(String),
    /// Response Content-Type header (shorthand)
    ResponseContentType,
    /// Response Content-Length as string
    ResponseContentLength,

    // Response body (Phase 4)
    /// Full response body (text)
    ResponseBody,
    /// Response body length in bytes
    ResponseBodyLength,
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
                "RESPONSE_HEADERS" => Some(WafVariable::ResponseHeaderByName(var_key.to_string())),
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
            "REQUEST_LINE" => Some(WafVariable::RequestLine),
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
            "FILES_NAMES" => Some(WafVariable::FilesNames),
            "FILES_SIZES" => Some(WafVariable::FilesSizes),
            "FILES_TMPNAMES" | "FILES_CONTENT_TYPES" => Some(WafVariable::FilesContentTypes),
            "REQUEST_COOKIES_NAMES" => Some(WafVariable::RequestCookiesNames),
            "REQUEST_HEADERS_NAMES" => Some(WafVariable::RequestHeadersNames),
            // Response variables (Phase 3/4)
            "RESPONSE_STATUS" => Some(WafVariable::ResponseStatus),
            "RESPONSE_PROTOCOL" => Some(WafVariable::ResponseProtocol),
            "RESPONSE_HEADERS" => Some(WafVariable::ResponseHeaders),
            "RESPONSE_HEADERS_NAMES" => Some(WafVariable::ResponseHeadersNames),
            "RESPONSE_CONTENT_TYPE" => Some(WafVariable::ResponseContentType),
            "RESPONSE_CONTENT_LENGTH" => Some(WafVariable::ResponseContentLength),
            "RESPONSE_BODY" => Some(WafVariable::ResponseBody),
            "RESPONSE_BODY_LENGTH" => Some(WafVariable::ResponseBodyLength),
            _ => None,
        }
    }

    /// Create WafVariable from name and optional selector (for JSON format)
    ///
    /// Handles:
    /// - Normal variables: "REQUEST_HEADERS" with selector "Host" -> RequestHeaderByName("Host")
    /// - Count prefix: "&REQUEST_HEADERS" with selector "Host" -> RequestHeaderCount("Host")
    pub fn from_name_selector(name: &str, selector: Option<&str>) -> Option<Self> {
        // Handle & count prefix
        let (is_count, var_name) = if name.starts_with('&') {
            (true, &name[1..])
        } else {
            (false, name)
        };

        let var_upper = var_name.to_uppercase();

        match (var_upper.as_str(), selector, is_count) {
            // Count variables (& prefix)
            ("REQUEST_HEADERS", Some(sel), true) => Some(WafVariable::RequestHeaderCount(sel.to_string())),
            ("RESPONSE_HEADERS", Some(sel), true) => Some(WafVariable::ResponseHeaderCount(sel.to_string())),
            // Regular variables with selector
            ("REQUEST_HEADERS", Some(sel), false) => Some(WafVariable::RequestHeaderByName(sel.to_string())),
            ("REQUEST_COOKIES", Some(sel), false) => Some(WafVariable::RequestCookieByName(sel.to_string())),
            ("RESPONSE_HEADERS", Some(sel), false) => Some(WafVariable::ResponseHeaderByName(sel.to_string())),
            ("ARGS", Some(sel), false) => Some(WafVariable::ArgsByName(sel.to_string())),
            ("TX", Some(sel), false) => Some(WafVariable::Tx(sel.to_string())),
            ("XML", Some(sel), false) => Some(WafVariable::Xml(sel.to_string())),
            // Without selector - use from_str (but not for count variables)
            (_, None, false) => Self::from_str(var_name),
            // Count variables without selector or unsupported count types
            (_, _, true) => None, // &TX, &ARGS etc. not supported
            // Selector with unknown var name - try without selector
            _ => Self::from_str(var_name),
        }
    }
}

/// A compiled WAF rule ready for evaluation
#[derive(Debug, Clone)]
pub struct CompiledRule {
    /// Rule ID (e.g., "942100")
    pub id: String,

    /// Evaluation phase (1 = request headers, 2 = request body, 3 = response headers, 4 = response body)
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

    /// Stored performance tier from Redis (if set during CRS loading)
    /// When present, this overrides the dynamically calculated tier
    pub stored_performance_tier: Option<PerformanceTier>,

    /// Variable names this rule must not inspect (`!REQUEST_COOKIES:/__utm/`)
    pub excluded_variables: Vec<Regex>,
}

impl CompiledRule {
    /// Whether a reported variable name is excluded from this rule
    pub fn excludes(&self, var_name: &str) -> bool {
        self.excluded_variables.iter().any(|re| re.is_match(var_name))
    }

    /// Calculate the performance tier for this rule based on its characteristics
    ///
    /// Rules are classified into tiers using multiple factors:
    /// 1. Operator cost (most significant factor)
    /// 2. Variable count (multiplies evaluation cost)
    /// 3. Chaining (requires multiple matches)
    /// 4. Paranoia level (higher = more expensive/comprehensive)
    /// 5. Special rules (character anomaly detection)
    ///
    /// Tier thresholds:
    /// - Essential (High Performance): cost <= 70, ≤5 vars, no chain, PL1 only
    /// - Balanced (Standard): cost < 180, ≤8 vars, chain ≤2, PL1-2
    /// - Comprehensive (Maximum Security): everything else
    pub fn calculate_performance_tier(&self) -> PerformanceTier {
        let operator_cost = self.operator.cost();
        let var_count = self.variables.len();
        let has_chain = self.chain_next.is_some();
        let paranoia = self.paranoia_level;

        // Comprehensive tier indicators (low performance, maximum protection)
        // - libinjection operators (cost >= 180)
        // - Character anomaly rules (always expensive)
        // - High paranoia levels (PL3+)
        if operator_cost >= 180 {
            return PerformanceTier::Comprehensive;
        }
        if self.is_character_anomaly_rule() {
            return PerformanceTier::Comprehensive;
        }
        if paranoia >= 3 {
            return PerformanceTier::Comprehensive;
        }

        // Essential tier requirements (high performance, basic protection)
        // - Moderate operator cost (<= 70 includes @pm at cost 50, @ipMatch at ~60)
        // - Up to 5 variables
        // - No chaining
        // - PL1 only
        // - High severity (CRITICAL or ERROR)
        if operator_cost <= 70
            && var_count <= 5
            && !has_chain
            && paranoia == 1
            && self.severity.is_critical_or_error()
        {
            return PerformanceTier::Essential;
        }

        // Everything else is Balanced (medium performance, standard protection)
        PerformanceTier::Balanced
    }

    /// Check if this is a character anomaly rule
    ///
    /// Character anomaly rules (942420, 942430, 942431, 942432) analyze
    /// character distributions and are computationally expensive.
    /// They should only be in the Comprehensive tier.
    fn is_character_anomaly_rule(&self) -> bool {
        matches!(
            self.id.as_str(),
            "942420" | "942430" | "942431" | "942432"
        )
    }

    /// Calculate effective cost including variable multiplier
    ///
    /// The total cost of evaluating a rule is approximately:
    /// base_operator_cost × variable_multiplier
    ///
    /// Rules with many variables are much more expensive because
    /// the operator must be applied to each variable value.
    pub fn effective_cost(&self) -> u32 {
        let base_cost = self.operator.cost();
        let var_multiplier = match self.variables.len() {
            0..=1 => 1,
            2..=3 => 2,
            4..=5 => 3,
            6..=8 => 5,
            _ => 8,
        };
        base_cost * var_multiplier
    }

    /// Check if this rule should be included for the given performance tier
    ///
    /// Uses the stored performance tier from Redis if available, otherwise
    /// falls back to the dynamically calculated tier based on operator cost.
    /// This allows rules to be explicitly assigned to tiers (e.g., protocol
    /// rules marked as "comprehensive" even though they have low operator cost).
    pub fn matches_tier(&self, tier: PerformanceTier) -> bool {
        // Use stored tier from Redis if available, otherwise calculate dynamically
        let rule_tier = self
            .stored_performance_tier
            .unwrap_or_else(|| self.calculate_performance_tier());

        match tier {
            PerformanceTier::Essential => rule_tier == PerformanceTier::Essential,
            PerformanceTier::Balanced => {
                rule_tier == PerformanceTier::Essential || rule_tier == PerformanceTier::Balanced
            }
            PerformanceTier::Comprehensive => true, // Include all rules
        }
    }

    /// Get the effective performance tier for this rule
    ///
    /// Returns the stored tier from Redis if available, otherwise calculates
    /// the tier dynamically based on operator cost and other factors.
    pub fn effective_tier(&self) -> PerformanceTier {
        self.stored_performance_tier
            .unwrap_or_else(|| self.calculate_performance_tier())
    }
}

/// Per-tenant compiled WAF configuration
#[derive(Debug, Clone)]
pub struct CompiledWafConfig {
    /// Phase 1 rules (request headers only)
    pub phase1_rules: Vec<Arc<CompiledRule>>,

    /// Phase 2 rules (request headers + body)
    pub phase2_rules: Vec<Arc<CompiledRule>>,

    /// Phase 3 rules (response headers) - opt-in
    pub phase3_rules: Vec<Arc<CompiledRule>>,

    /// Phase 4 rules (response headers + body) - opt-in
    pub phase4_rules: Vec<Arc<CompiledRule>>,

    /// Whether Phase 3 (response headers) evaluation is enabled
    pub phase3_enabled: bool,

    /// Whether Phase 4 (response body) evaluation is enabled
    pub phase4_enabled: bool,

    /// Maximum paranoia level to evaluate
    pub paranoia_level: u8,

    /// Anomaly score threshold for blocking
    pub anomaly_threshold: i32,

    /// Mode: warn (log) or block
    pub mode: WafMode,

    /// Performance tier (filters which rules are loaded)
    pub performance_tier: PerformanceTier,

    /// Excluded rule IDs (explicitly OFF)
    pub exclusions: HashSet<String>,

    /// Included rule IDs (explicitly ON, override tier filtering)
    pub inclusions: HashSet<String>,

    /// Path whitelist (prefix match)
    pub path_whitelist: Vec<String>,

    /// Enabled categories
    pub enabled_categories: HashSet<String>,

    /// Applied application preset (if any)
    pub applied_preset: Option<String>,
}

impl Default for CompiledWafConfig {
    fn default() -> Self {
        Self {
            phase1_rules: Vec::new(),
            phase2_rules: Vec::new(),
            phase3_rules: Vec::new(),
            phase4_rules: Vec::new(),
            phase3_enabled: false, // Opt-in by default
            phase4_enabled: false, // Opt-in by default
            paranoia_level: 1,
            anomaly_threshold: 5,
            mode: WafMode::Warn,
            performance_tier: PerformanceTier::default(),
            exclusions: HashSet::new(),
            inclusions: HashSet::new(),
            path_whitelist: Vec::new(),
            enabled_categories: HashSet::new(),
            applied_preset: None,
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
    pub severity: Severity,
    pub score_delta: i32,
    pub matched_var: String,
    pub matched_data: String,
    pub message: String,
    /// True if this rule had Block action and would have blocked in block mode
    pub would_block: bool,
}
