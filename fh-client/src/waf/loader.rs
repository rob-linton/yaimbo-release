//! WAF rule loader from Redis
//!
//! This module handles loading compiled WAF rules from Redis
//! and building the CompiledWafConfig for a tenant.

// CRS_CATEGORY_PREFIX for future category metadata loading
#![allow(dead_code)]

use super::{
    CompiledRule, CompiledWafConfig, PerformanceTier, RuleAction, Severity, Transformation,
    WafMode, WafOperator, WafVariable,
};
use fred::prelude::*;
use ipnetwork::IpNetwork;
use regex::Regex;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::sync::Arc;
use tracing::{debug, error, info, trace};

/// Redis key prefixes for CRS rules
const CRS_STATUS_KEY: &str = "fh:crs:status";
const CRS_CATEGORIES_KEY: &str = "fh:crs:categories";
const CRS_CATEGORY_PREFIX: &str = "fh:crs:category:";
const CRS_RULES_PREFIX: &str = "fh:crs:rules:";

/// Per-tenant CRS config keys
fn tenant_crs_enabled(tenant_id: &str) -> String {
    format!("fh:tenant:{}:crs:enabled", tenant_id)
}

fn tenant_crs_mode(tenant_id: &str) -> String {
    format!("fh:tenant:{}:crs:mode", tenant_id)
}

fn tenant_crs_paranoia(tenant_id: &str) -> String {
    format!("fh:tenant:{}:crs:paranoia_level", tenant_id)
}

fn tenant_crs_anomaly_threshold(tenant_id: &str) -> String {
    format!("fh:tenant:{}:crs:anomaly_threshold", tenant_id)
}

fn tenant_crs_categories(tenant_id: &str) -> String {
    format!("fh:tenant:{}:crs:categories", tenant_id)
}

fn tenant_crs_exclusions(tenant_id: &str) -> String {
    format!("fh:tenant:{}:crs:exclusions", tenant_id)
}

fn tenant_crs_inclusions(tenant_id: &str) -> String {
    format!("fh:tenant:{}:crs:inclusions", tenant_id)
}

fn tenant_crs_whitelist(tenant_id: &str) -> String {
    format!("fh:tenant:{}:crs:whitelist", tenant_id)
}

fn tenant_crs_performance_tier(tenant_id: &str) -> String {
    format!("fh:tenant:{}:crs:performance_tier", tenant_id)
}

fn tenant_crs_preset(tenant_id: &str) -> String {
    format!("fh:tenant:{}:crs:preset", tenant_id)
}

fn tenant_crs_enabled_phases(tenant_id: &str) -> String {
    format!("fh:tenant:{}:crs:enabled_phases", tenant_id)
}

/// Variable definition from Redis JSON
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VariableDefinition {
    pub name: String,
    #[serde(default)]
    pub selector: Option<String>,
    /// Exclude this variable from the rule (`!ARGS:name`)
    #[serde(default)]
    pub negated: bool,
    /// Select names by pattern (`REQUEST_COOKIES:/__utm/`)
    #[serde(default)]
    pub regex_selector: Option<String>,
}

/// JSON rule definition from Redis
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RuleDefinition {
    pub id: String,
    pub phase: u8,
    pub variables: Vec<VariableDefinition>,
    #[serde(default)]
    pub operator_type: String,
    #[serde(default)]
    pub operator_value: String,
    #[serde(default)]
    pub operator_negated: bool,
    #[serde(default)]
    pub transformations: Vec<String>,
    #[serde(default)]
    pub action: String,
    #[serde(default)]
    pub severity: String,
    #[serde(default)]
    pub score_delta: i32,
    pub category: String,
    #[serde(default = "default_paranoia")]
    pub paranoia_level: u8,
    #[serde(default)]
    pub msg: String,
    #[serde(default)]
    pub tags: Vec<String>,
    /// Next link of a chained rule. Older loaders stored this as `chain_next`.
    #[serde(default, alias = "chain_next")]
    pub chain: Option<Box<RuleDefinition>>,
    /// Performance tier stored in Redis (essential, balanced, comprehensive)
    /// This overrides the dynamically calculated tier based on operator cost
    #[serde(default)]
    pub performance_tier: Option<String>,
}

fn default_paranoia() -> u8 {
    1
}

/// Load WAF configuration for a tenant
///
/// Returns None if CRS is not loaded or tenant has CRS disabled.
pub async fn load_waf_config(
    redis: &RedisClient,
    tenant_id: &str,
) -> Result<Option<CompiledWafConfig>, RedisError> {
    // Check if CRS is loaded globally
    let crs_status: Option<String> = redis.get(CRS_STATUS_KEY).await?;
    if crs_status.as_deref() != Some("ready") {
        trace!("CRS not ready, skipping WAF config for tenant {}", tenant_id);
        return Ok(None);
    }

    // Check if tenant has CRS enabled
    let enabled: Option<String> = redis.get(tenant_crs_enabled(tenant_id)).await?;
    if enabled.as_deref() != Some("true") {
        trace!("CRS disabled for tenant {}", tenant_id);
        return Ok(None);
    }

    debug!("Loading WAF config for tenant {}", tenant_id);

    // Load tenant configuration
    let mode_str: Option<String> = redis.get(tenant_crs_mode(tenant_id)).await?;
    let mode = match mode_str.as_deref() {
        Some("block") => WafMode::Block,
        _ => WafMode::Warn, // Default to warn
    };

    let paranoia_str: Option<String> = redis.get(tenant_crs_paranoia(tenant_id)).await?;
    let paranoia_level = paranoia_str
        .and_then(|s| s.parse().ok())
        .unwrap_or(1);

    // Load anomaly threshold (default 5)
    let threshold_str: Option<String> = redis.get(tenant_crs_anomaly_threshold(tenant_id)).await?;
    let anomaly_threshold = threshold_str
        .and_then(|s| s.parse().ok())
        .unwrap_or(5);

    // Load performance tier (defaults to Balanced)
    let tier_str: Option<String> = redis.get(tenant_crs_performance_tier(tenant_id)).await?;
    let performance_tier = tier_str
        .as_deref()
        .and_then(PerformanceTier::from_str)
        .unwrap_or_default();

    // Load applied preset (if any)
    let applied_preset: Option<String> = redis.get(tenant_crs_preset(tenant_id)).await?;
    let applied_preset = applied_preset.filter(|s| !s.is_empty());

    // Load enabled phases (default: 1, 2 - Phase 3/4 are opt-in)
    let enabled_phases_set: HashSet<String> = redis
        .smembers(tenant_crs_enabled_phases(tenant_id))
        .await
        .unwrap_or_default();

    let enabled_phases: HashSet<u8> = if enabled_phases_set.is_empty() {
        // Default to phases 1 and 2
        HashSet::from([1, 2])
    } else {
        enabled_phases_set
            .iter()
            .filter_map(|s| s.parse::<u8>().ok())
            .filter(|&p| p >= 1 && p <= 4)
            .collect()
    };

    let phase3_enabled = enabled_phases.contains(&3);
    let phase4_enabled = enabled_phases.contains(&4);

    // Load enabled categories (empty = all)
    let enabled_categories: HashSet<String> = redis
        .smembers(tenant_crs_categories(tenant_id))
        .await
        .unwrap_or_default();

    // Load exclusions (rules explicitly turned OFF)
    let exclusions: HashSet<String> = redis
        .smembers(tenant_crs_exclusions(tenant_id))
        .await
        .unwrap_or_default();

    // Load inclusions (rules explicitly turned ON, override tier filtering)
    let inclusions: HashSet<String> = redis
        .smembers(tenant_crs_inclusions(tenant_id))
        .await
        .unwrap_or_default();

    // Load path whitelist
    let whitelist_entries: HashSet<String> = redis
        .smembers(tenant_crs_whitelist(tenant_id))
        .await
        .unwrap_or_default();

    let path_whitelist: Vec<String> = whitelist_entries
        .into_iter()
        .filter_map(|e| parse_path_whitelist_entry(&e))
        .collect();

    // Load all category IDs
    let all_categories: HashSet<String> = redis.smembers(CRS_CATEGORIES_KEY).await.unwrap_or_default();

    // Determine which categories to load
    let categories_to_load: Vec<String> = if enabled_categories.is_empty() {
        // Default categories based on performance tier
        // 'general' category is only enabled for comprehensive tier (causes many false positives)
        let mut categories: Vec<String> = all_categories.into_iter().collect();
        if performance_tier != PerformanceTier::Comprehensive {
            categories.retain(|c| c != "general");
        }
        categories
    } else {
        enabled_categories
            .iter()
            .filter(|c| all_categories.contains(*c))
            .cloned()
            .collect()
    };

    // Load rules from each category
    let mut phase1_rules = Vec::new();
    let mut phase2_rules = Vec::new();
    let mut phase3_rules = Vec::new();
    let mut phase4_rules = Vec::new();
    let mut unsupported_rules = 0;

    for category in &categories_to_load {
        let rules_key = format!("{}{}", CRS_RULES_PREFIX, category);
        let rule_data: std::collections::HashMap<String, String> =
            redis.hgetall(&rules_key).await.unwrap_or_default();

        for (rule_id, rule_json) in rule_data {
            match serde_json::from_str::<RuleDefinition>(&rule_json) {
                Ok(def) => {
                    // Check exclusions first (explicit OFF)
                    if exclusions.contains(&rule_id) {
                        trace!(rule_id = %rule_id, "Rule excluded by explicit exclusion");
                        continue;
                    }

                    // Check inclusions (explicit ON, overrides tier filtering)
                    let is_included = inclusions.contains(&rule_id);

                    match compile_rule(&def) {
                        Ok(rule) => {
                            // If not in inclusions, check performance tier
                            if !is_included && !rule.matches_tier(performance_tier) {
                                trace!(
                                    rule_id = %rule_id,
                                    rule_tier = ?rule.effective_tier(),
                                    stored_tier = ?rule.stored_performance_tier,
                                    selected_tier = ?performance_tier,
                                    "Rule excluded by performance tier"
                                );
                                continue;
                            }

                            if is_included {
                                trace!(rule_id = %rule_id, "Rule included by explicit inclusion (overrides tier)");
                            }

                            let rule = Arc::new(rule);
                            match def.phase {
                                1 => {
                                    if enabled_phases.contains(&1) {
                                        phase1_rules.push(rule);
                                    } else {
                                        trace!(rule_id = %rule_id, phase = 1, "Rule excluded by phase filter");
                                    }
                                }
                                2 => {
                                    if enabled_phases.contains(&2) {
                                        phase2_rules.push(rule);
                                    } else {
                                        trace!(rule_id = %rule_id, phase = 2, "Rule excluded by phase filter");
                                    }
                                }
                                3 => {
                                    if enabled_phases.contains(&3) {
                                        phase3_rules.push(rule);
                                    } else {
                                        trace!(rule_id = %rule_id, phase = 3, "Rule excluded by phase filter");
                                    }
                                }
                                4 => {
                                    if enabled_phases.contains(&4) {
                                        phase4_rules.push(rule);
                                    } else {
                                        trace!(rule_id = %rule_id, phase = 4, "Rule excluded by phase filter");
                                    }
                                }
                                _ => {
                                    // Default to phase 1 for unknown phases
                                    if enabled_phases.contains(&1) {
                                        phase1_rules.push(rule);
                                    }
                                }
                            }
                        }
                        Err(e) => {
                            unsupported_rules += 1;
                            debug!(rule_id = %rule_id, error = %e, "Failed to compile rule");
                        }
                    }
                }
                Err(e) => {
                    error!(rule_id = %rule_id, error = %e, "Failed to parse rule JSON");
                }
            }
        }
    }

    // Sort rules by operator cost (cheapest first)
    // This ensures cheap checks (numeric, string eq) run before expensive ones (regex)
    phase1_rules.sort_by_key(|r| r.operator.cost());
    phase2_rules.sort_by_key(|r| r.operator.cost());
    phase3_rules.sort_by_key(|r| r.operator.cost());
    phase4_rules.sort_by_key(|r| r.operator.cost());

    info!(
        tenant = %tenant_id,
        unsupported_rules,
        phase1_rules = phase1_rules.len(),
        phase2_rules = phase2_rules.len(),
        phase3_rules = phase3_rules.len(),
        phase4_rules = phase4_rules.len(),
        phase3_enabled = phase3_enabled,
        phase4_enabled = phase4_enabled,
        paranoia = paranoia_level,
        mode = ?mode,
        tier = ?performance_tier,
        preset = ?applied_preset,
        "WAF config loaded (rules sorted by cost, filtered by tier and phase)"
    );

    Ok(Some(CompiledWafConfig {
        phase1_rules,
        phase2_rules,
        phase3_rules,
        phase4_rules,
        phase3_enabled,
        phase4_enabled,
        paranoia_level,
        anomaly_threshold,
        mode,
        performance_tier,
        exclusions,
        inclusions,
        path_whitelist,
        enabled_categories,
        applied_preset,
    }))
}

/// Read a whitelist entry as a path prefix. Presets store `path:/x`; the API and
/// the AI assistant store the bare path, which may end in `*`.
fn parse_path_whitelist_entry(entry: &str) -> Option<String> {
    let path = entry.strip_prefix("path:").unwrap_or(entry);
    let prefix = path.trim_end_matches('*');
    prefix.starts_with('/').then(|| prefix.to_string())
}

/// Compile a rule definition into a CompiledRule
fn compile_rule(def: &RuleDefinition) -> Result<CompiledRule, String> {
    // Parse variables from {name, selector} format
    let variables: Vec<WafVariable> = def
        .variables
        .iter()
        .filter(|v| !v.negated)
        .filter_map(|v| WafVariable::from_name_selector(&v.name, v.selector.as_deref()))
        .collect();

    let excluded_variables = def
        .variables
        .iter()
        .filter(|v| v.negated)
        .map(compile_exclusion)
        .collect::<Result<Vec<_>, _>>()?;

    if variables.is_empty() {
        return Err(format!("No valid variables for rule {}", def.id));
    }

    // Parse operator (using operator_type and operator_value)
    let operator = parse_operator(&def.operator_type, &def.operator_value)?;

    // Parse transformations
    let transformations: Vec<Transformation> = def
        .transformations
        .iter()
        .filter_map(|t| Transformation::from_str(t))
        .collect();

    // Parse action
    let action = match def.action.to_lowercase().as_str() {
        // In CRS, `block` means "apply the default action", which in anomaly
        // scoring mode is to add to the score. Only `deny` is unconditional.
        "block" if def.score_delta > 0 => RuleAction::Score,
        "block" | "deny" => RuleAction::Block,
        "pass" => RuleAction::Pass,
        "allow" => RuleAction::Allow,
        _ => RuleAction::Score, // Default to scoring
    };

    // Parse severity
    let severity = Severity::from_str(&def.severity);

    // Parse chain (if any)
    let chain_next = if let Some(ref chain_def) = def.chain {
        Some(Box::new(compile_rule(chain_def)?))
    } else {
        None
    };

    // Parse stored performance tier from Redis (if present)
    // This overrides the dynamically calculated tier based on operator cost
    let stored_performance_tier = def
        .performance_tier
        .as_deref()
        .and_then(PerformanceTier::from_str);

    Ok(CompiledRule {
        id: def.id.clone(),
        phase: def.phase,
        variables,
        operator,
        operator_negated: def.operator_negated,
        transformations,
        action,
        severity,
        score_delta: def.score_delta,
        category: def.category.clone(),
        paranoia_level: def.paranoia_level,
        msg: def.msg.clone(),
        tags: def.tags.clone(),
        chain_next,
        stored_performance_tier,
        excluded_variables,
    })
}

/// Compile `!NAME`, `!NAME:selector` or `!NAME:/pattern/` into a pattern over the
/// variable names the request context reports, e.g. `REQUEST_COOKIES:__utma`
fn compile_exclusion(var: &VariableDefinition) -> Result<Regex, String> {
    let name = regex::escape(&var.name);
    let pattern = match (&var.regex_selector, &var.selector) {
        (Some(re), _) => format!("(?i)^{}:.*(?:{})", name, fix_pcre_regex(re)),
        (None, Some(selector)) => format!("(?i)^{}:{}$", name, regex::escape(selector)),
        (None, None) => format!("(?i)^{}(?::|$)", name),
    };
    Regex::new(&pattern).map_err(|e| format!("Invalid exclusion for {}: {}", var.name, e))
}

/// Fix PCRE regex patterns for Rust's regex crate
///
/// Handles several PCRE-to-Rust incompatibilities:
/// 1. Literal `{` and `}` that aren't valid quantifiers need escaping
/// 2. Unnecessary escapes in character classes (e.g., `\&` -> `&`)
/// 3. PCRE Unicode escapes `\x{XX}` -> Rust `\u{XXXX}`
/// 4. PCRE hex escapes `\xNN` -> Rust `\x{NN}` (for non-ASCII bytes)
fn fix_pcre_regex(pattern: &str) -> String {
    // First pass: fix PCRE hex escapes \xNN and \x{XX} -> consistent format
    let pattern = fix_pcre_hex_escapes(pattern);

    // Second pass: fix unnecessary escapes in character classes
    let pattern = fix_character_class_escapes(&pattern);

    // Third pass: fix literal braces
    fix_literal_braces(&pattern)
}

/// Convert PCRE hex escapes to Rust format
///
/// Handles both:
/// - `\x{XX}` -> `\u{00XX}` (PCRE braced format)
/// - `\xNN` -> `\x{NN}` (PCRE two-digit format, for bytes > 0x7F)
fn fix_pcre_hex_escapes(pattern: &str) -> String {
    let mut result = String::with_capacity(pattern.len() + 32);
    let bytes = pattern.as_bytes();
    let mut i = 0;

    while i < bytes.len() {
        // Look for \x pattern
        if i + 1 < bytes.len() && bytes[i] == b'\\' && bytes[i + 1] == b'x' {
            // Check if it's \x{...} format
            if i + 2 < bytes.len() && bytes[i + 2] == b'{' {
                // Find the closing brace
                let mut j = i + 3;
                while j < bytes.len() && bytes[j] != b'}' {
                    j += 1;
                }

                if j < bytes.len() {
                    // Extract the hex digits
                    let hex = std::str::from_utf8(&bytes[i + 3..j]).unwrap_or("");
                    // Convert \x{XX} to \u{XXXX} (pad to 4 digits)
                    let padded_hex = format!("{:0>4}", hex);
                    result.push_str(&format!("\\u{{{}}}", padded_hex));
                    i = j + 1;
                    continue;
                }
            }
            // Check if it's \xNN format (two hex digits)
            else if i + 3 <= bytes.len() {
                let hex_chars = &bytes[i + 2..i + 4.min(bytes.len())];
                if hex_chars.len() >= 2
                    && hex_chars[0].is_ascii_hexdigit()
                    && hex_chars[1].is_ascii_hexdigit()
                {
                    let hex_str = std::str::from_utf8(hex_chars).unwrap_or("00");
                    // Parse the hex value to check if it's > 0x7F
                    if let Ok(val) = u8::from_str_radix(&hex_str[..2], 16) {
                        if val > 0x7F {
                            // Convert \xNN to \x{NN} for non-ASCII bytes
                            result.push_str(&format!("\\x{{{}}}", &hex_str[..2]));
                        } else {
                            // Keep \xNN as-is for ASCII range
                            result.push_str(&format!("\\x{}", &hex_str[..2]));
                        }
                        i += 4;
                        continue;
                    }
                }
            }
        }

        result.push(bytes[i] as char);
        i += 1;
    }

    result
}

/// Remove unnecessary escape sequences in character classes
///
/// In PCRE, many characters can be escaped inside character classes, but
/// Rust's regex crate only allows specific escapes. Common problematic ones:
/// - \& (ampersand) -> &
/// - \! (exclamation) -> !
/// - \~ (tilde) -> ~
/// - \< \> (angle brackets) -> < >
fn fix_character_class_escapes(pattern: &str) -> String {
    let mut result = String::with_capacity(pattern.len());
    let bytes = pattern.as_bytes();
    let mut i = 0;
    let mut in_char_class = false;
    let mut prev_was_backslash = false;

    while i < bytes.len() {
        let c = bytes[i];

        // Track backslash state
        if c == b'\\' && !prev_was_backslash {
            // Check if next char is something we need to un-escape in char class
            if in_char_class && i + 1 < bytes.len() {
                let next = bytes[i + 1];
                // These chars don't need escaping in Rust regex character classes
                // In char classes, most special chars are literal except: ] ^ - \
                if matches!(next, b'&' | b'!' | b'<' | b'>' | b'~' | b'=' | b':' | b',' | b'@' | b'#' | b'(' | b')' | b'|' | b'*' | b'+' | b'?' | b'{' | b'}' | b'/' | b'`' | b'"' | b'\'') {
                    // Skip the backslash, just add the literal char
                    i += 1;
                    result.push(bytes[i] as char);
                    i += 1;
                    prev_was_backslash = false;
                    continue;
                }
            }
            prev_was_backslash = true;
            result.push(c as char);
            i += 1;
            continue;
        }

        // Track character class state
        if c == b'[' && !prev_was_backslash {
            in_char_class = true;
        } else if c == b']' && !prev_was_backslash && in_char_class {
            in_char_class = false;
        }

        prev_was_backslash = false;
        result.push(c as char);
        i += 1;
    }

    result
}

/// Fix literal braces that aren't valid quantifiers
fn fix_literal_braces(pattern: &str) -> String {
    let mut result = String::with_capacity(pattern.len() + 10);
    let bytes = pattern.as_bytes();
    let mut i = 0;

    while i < bytes.len() {
        let c = bytes[i];

        // Handle escape sequences - pass through as-is
        if c == b'\\' && i + 1 < bytes.len() {
            let next = bytes[i + 1];

            // Handle \x{...} or \u{...} (hex/unicode escapes with braces)
            if (next == b'x' || next == b'u') && i + 2 < bytes.len() && bytes[i + 2] == b'{' {
                // Find the closing brace
                let mut j = i + 3;
                while j < bytes.len() && bytes[j] != b'}' && bytes[j].is_ascii_hexdigit() {
                    j += 1;
                }
                if j < bytes.len() && bytes[j] == b'}' {
                    // Copy the entire escape sequence including braces
                    for k in i..=j {
                        result.push(bytes[k] as char);
                    }
                    i = j + 1;
                    continue;
                }
            }

            // Normal escape sequence
            result.push('\\');
            result.push(next as char);
            i += 2;
            continue;
        }

        // Handle opening brace
        if c == b'{' {
            // Look ahead to see if this is a valid quantifier: {n}, {n,}, {n,m}
            let mut j = i + 1;
            let mut is_quantifier = false;

            // Skip leading digits
            while j < bytes.len() && bytes[j].is_ascii_digit() {
                j += 1;
            }

            // Check if we consumed at least one digit
            if j > i + 1 {
                if j < bytes.len() && bytes[j] == b'}' {
                    // {n} format
                    is_quantifier = true;
                } else if j < bytes.len() && bytes[j] == b',' {
                    j += 1;
                    // Skip more digits after comma
                    while j < bytes.len() && bytes[j].is_ascii_digit() {
                        j += 1;
                    }
                    if j < bytes.len() && bytes[j] == b'}' {
                        // {n,} or {n,m} format
                        is_quantifier = true;
                    }
                }
            }

            if is_quantifier {
                result.push('{');
            } else {
                // Escape the literal brace
                result.push_str("\\{");
            }
            i += 1;
            continue;
        }

        // Handle closing brace - only escape if not part of quantifier
        // (A lone } is technically invalid in regex but we'll escape it)
        if c == b'}' {
            // Check if the result ends with a quantifier pattern
            let is_quantifier_close = {
                let last_brace_pos = result.rfind('{');
                if let Some(pos) = last_brace_pos {
                    // Check if what's between { and } looks like n, n,, or n,m
                    let between = &result[pos + 1..];
                    let looks_like_quantifier = between.chars().all(|c| c.is_ascii_digit() || c == ',')
                        && between.chars().any(|c| c.is_ascii_digit());
                    looks_like_quantifier && !result[..pos].ends_with('\\')
                } else {
                    false
                }
            };

            if is_quantifier_close {
                result.push('}');
            } else {
                result.push_str("\\}");
            }
            i += 1;
            continue;
        }

        result.push(c as char);
        i += 1;
    }

    result
}

/// Parse byte range specification
///
/// Supports formats:
/// - Single value: "32"
/// - Range: "32-126"
/// - Comma-separated: "9,10,13,32-126,128-255"
/// - With spaces: "20, 45-47, 48-57"
fn parse_byte_ranges(arg: &str) -> Result<Vec<(u8, u8)>, String> {
    let mut ranges = Vec::new();

    // Split by comma, handle spaces
    for part in arg.split(',') {
        let part = part.trim();
        if part.is_empty() {
            continue;
        }

        if let Some(dash_pos) = part.find('-') {
            // Range format: min-max
            let min_str = part[..dash_pos].trim();
            let max_str = part[dash_pos + 1..].trim();

            let min: u8 = min_str.parse()
                .map_err(|_| format!("Invalid byte range min: {}", min_str))?;
            let max: u8 = max_str.parse()
                .map_err(|_| format!("Invalid byte range max: {}", max_str))?;

            ranges.push((min, max));
        } else {
            // Single value
            let val: u8 = part.parse()
                .map_err(|_| format!("Invalid byte value: {}", part))?;
            ranges.push((val, val));
        }
    }

    if ranges.is_empty() {
        return Err(format!("Empty byte range: {}", arg));
    }

    Ok(ranges)
}

/// Parse IP/CIDR list
///
/// Supports formats:
/// - Whitespace-separated: "192.168.1.0/24 10.0.0.0/8"
/// - Comma-separated: "127.0.0.1,::1"
/// - Mixed: "192.168.1.1, 10.0.0.0/8 172.16.0.0/12"
fn parse_ip_list(arg: &str) -> Result<Vec<IpNetwork>, String> {
    let mut networks = Vec::new();

    // Replace commas with spaces for uniform splitting
    let normalized = arg.replace(',', " ");

    for part in normalized.split_whitespace() {
        let part = part.trim();
        if part.is_empty() {
            continue;
        }

        // If no CIDR prefix, add /32 for IPv4 or /128 for IPv6
        let network_str = if !part.contains('/') {
            if part.contains(':') {
                format!("{}/128", part)
            } else {
                format!("{}/32", part)
            }
        } else {
            part.to_string()
        };

        let network: IpNetwork = network_str.parse()
            .map_err(|e| format!("Invalid IP/CIDR '{}': {}", part, e))?;
        networks.push(network);
    }

    if networks.is_empty() {
        return Err(format!("No valid IPs in: {}", arg));
    }

    Ok(networks)
}

/// Check if an operator argument contains TX macro references
///
/// TX macros like %{tx.inbound_anomaly_score_threshold} are runtime variables
/// that we can't evaluate at compile time, so we skip these rules.
fn contains_tx_macro(arg: &str) -> bool {
    arg.contains("%{tx.") || arg.contains("%{TX.")
}

/// Parse operator string and argument into WafOperator
fn parse_operator(op: &str, arg: &str) -> Result<WafOperator, String> {
    let op_lower = op.to_lowercase();

    // Macros name ModSecurity runtime variables. Taken literally, a negated
    // operator such as `!@within %{tx.allowed_methods}` would always match.
    if contains_tx_macro(arg) {
        return Err(format!("TX macro not supported: {}", arg));
    }

    match op_lower.as_str() {
        "@rx" | "rx" | "" => {
            // Default operator is regex - fix PCRE patterns for Rust
            let fixed_pattern = fix_pcre_regex(arg);
            let regex = Regex::new(&fixed_pattern)
                .map_err(|e| format!("Invalid regex '{}': {}", arg, e))?;
            Ok(WafOperator::Regex(regex))
        }

        "@pm" | "pm" => {
            // Pattern match - build Aho-Corasick automaton
            let patterns: Vec<&str> = arg.split_whitespace().collect();
            if patterns.is_empty() {
                return Err("@pm requires at least one pattern".to_string());
            }
            let ac = aho_corasick::AhoCorasick::builder()
                .ascii_case_insensitive(true)
                .build(&patterns)
                .map_err(|e| format!("Failed to build Aho-Corasick: {}", e))?;
            Ok(WafOperator::PatternMatch(ac))
        }

        "@pmfromfile" | "pmfromfile" => {
            // Pattern match from file - patterns should be pre-expanded
            let patterns: Vec<&str> = arg.lines().filter(|l| !l.is_empty()).collect();
            if patterns.is_empty() {
                return Err("@pmFromFile requires patterns".to_string());
            }
            let ac = aho_corasick::AhoCorasick::builder()
                .ascii_case_insensitive(true)
                .build(&patterns)
                .map_err(|e| format!("Failed to build Aho-Corasick: {}", e))?;
            Ok(WafOperator::PatternMatch(ac))
        }

        "@detectsqli" | "detectsqli" => Ok(WafOperator::DetectSqli),

        "@detectxss" | "detectxss" => Ok(WafOperator::DetectXss),

        "@beginswith" | "beginswith" => Ok(WafOperator::BeginsWith(arg.to_string())),

        "@contains" | "contains" => Ok(WafOperator::Contains(arg.to_string())),

        "@endswith" | "endswith" => Ok(WafOperator::EndsWith(arg.to_string())),

        "@streq" | "streq" => Ok(WafOperator::StrEq(arg.to_string())),

        "@within" | "within" => {
            let values: Vec<String> = arg.split_whitespace().map(|s| s.to_string()).collect();
            Ok(WafOperator::Within(values))
        }

        "@ipmatch" | "ipmatch" => {
            let networks = parse_ip_list(arg)?;
            Ok(WafOperator::IpMatch(networks))
        }

        "@eq" | "eq" => {
            let n = arg.parse().map_err(|_| format!("Invalid number: {}", arg))?;
            Ok(WafOperator::Eq(n))
        }

        "@ge" | "ge" => {
            let n = arg.parse().map_err(|_| format!("Invalid number: {}", arg))?;
            Ok(WafOperator::Ge(n))
        }

        "@gt" | "gt" => {
            let n = arg.parse().map_err(|_| format!("Invalid number: {}", arg))?;
            Ok(WafOperator::Gt(n))
        }

        "@le" | "le" => {
            let n = arg.parse().map_err(|_| format!("Invalid number: {}", arg))?;
            Ok(WafOperator::Le(n))
        }

        "@lt" | "lt" => {
            let n = arg.parse().map_err(|_| format!("Invalid number: {}", arg))?;
            Ok(WafOperator::Lt(n))
        }

        "@validateutf8encoding" | "validateutf8encoding" => Ok(WafOperator::ValidateUtf8),

        "@validateurlencoding" | "validateurlencoding" => Ok(WafOperator::ValidateUrlEncoding),

        "@validatebyterange" | "validatebyterange" => {
            let ranges = parse_byte_ranges(arg)?;
            Ok(WafOperator::ValidateByteRange(ranges))
        }

        "@unconditionalmatch" | "unconditionalmatch" => Ok(WafOperator::UnconditionalMatch),

        "@nomatch" | "nomatch" => Ok(WafOperator::NoMatch),

        _ => Err(format!("Unknown operator: {}", op)),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parse_operator_regex() {
        let op = parse_operator("@rx", r"(?i)select.*from").unwrap();
        assert!(matches!(op, WafOperator::Regex(_)));
    }

    #[test]
    fn test_parse_operator_pm() {
        let op = parse_operator("@pm", "select insert update delete").unwrap();
        assert!(matches!(op, WafOperator::PatternMatch(_)));
    }

    #[test]
    fn test_parse_operator_string() {
        let op = parse_operator("@beginsWith", "/admin").unwrap();
        assert!(matches!(op, WafOperator::BeginsWith(s) if s == "/admin"));

        let op = parse_operator("@contains", "script").unwrap();
        assert!(matches!(op, WafOperator::Contains(s) if s == "script"));
    }

    #[test]
    fn test_parse_operator_numeric() {
        let op = parse_operator("@gt", "100").unwrap();
        assert!(matches!(op, WafOperator::Gt(100)));

        let op = parse_operator("@le", "50").unwrap();
        assert!(matches!(op, WafOperator::Le(50)));
    }

    #[test]
    fn test_parse_operator_ip() {
        let op = parse_operator("@ipMatch", "192.168.1.0/24 10.0.0.0/8").unwrap();
        match op {
            WafOperator::IpMatch(networks) => assert_eq!(networks.len(), 2),
            _ => panic!("Expected IpMatch"),
        }
    }

    #[test]
    fn test_compile_rule() {
        let def = RuleDefinition {
            id: "942100".to_string(),
            phase: 2,
            variables: vec![
                VariableDefinition { name: "ARGS".to_string(), selector: None, negated: false, regex_selector: None },
                VariableDefinition { name: "REQUEST_COOKIES".to_string(), selector: None, negated: false, regex_selector: None },
            ],
            operator_type: "@rx".to_string(),
            operator_value: r"(?i)select.*from".to_string(),
            operator_negated: false,
            transformations: vec!["lowercase".to_string(), "urlDecodeUni".to_string()],
            action: "block".to_string(),
            severity: "CRITICAL".to_string(),
            score_delta: 5,
            category: "sqli".to_string(),
            paranoia_level: 1,
            msg: "SQL Injection Attack".to_string(),
            tags: vec!["OWASP_CRS".to_string()],
            chain: None,
            performance_tier: None,
        };

        let rule = compile_rule(&def).unwrap();
        assert_eq!(rule.id, "942100");
        assert_eq!(rule.phase, 2);
        assert_eq!(rule.variables.len(), 2);
        assert_eq!(rule.transformations.len(), 2);
        assert!(matches!(rule.action, RuleAction::Score));
        assert!(matches!(rule.severity, Severity::Critical));
    }

    #[test]
    fn test_fix_pcre_regex_literal_braces() {
        // Mustache-style templates: {{.*?}}
        let fixed = fix_pcre_regex("{{.*?}}");
        assert_eq!(fixed, r"\{\{.*?\}\}");
        assert!(Regex::new(&fixed).is_ok());

        // Template literals: {%[^%}]*%}
        let fixed = fix_pcre_regex("{%[^%}]*%}");
        assert!(Regex::new(&fixed).is_ok());

        // Valid quantifiers should be preserved
        let fixed = fix_pcre_regex(r"a{2,3}b{1}c{4,}");
        assert_eq!(fixed, r"a{2,3}b{1}c{4,}");
        assert!(Regex::new(&fixed).is_ok());

        // PHP serialization: [oOcC]:\d+:".+?":\d+:{.*}
        let fixed = fix_pcre_regex(r#"[oOcC]:\d+:".+?":\d+:{.*}"#);
        assert!(Regex::new(&fixed).is_ok());
    }

    #[test]
    fn test_fix_pcre_regex_character_class_escapes() {
        // PCRE allows \& in character classes, Rust regex doesn't
        let fixed = fix_pcre_regex(r"[^:\(\)\&\|\!\<\>\~]");
        assert!(Regex::new(&fixed).is_ok(), "Fixed regex: {}", fixed);

        // The escaped chars should become unescaped inside char class
        // Result should be: [^:()|&!<>~]
        assert!(fixed.contains("&"), "Should contain unescaped &: {}", fixed);
        assert!(fixed.contains("!"), "Should contain unescaped !: {}", fixed);
        assert!(fixed.contains("~"), "Should contain unescaped ~: {}", fixed);
        assert!(!fixed.contains(r"\&"), "Should NOT contain \\&: {}", fixed);
    }

    #[test]
    fn test_fix_pcre_hex_escapes() {
        // PCRE braced format: \x{XX} -> \u{XXXX}
        let fixed = fix_pcre_hex_escapes(r"\x{e2}");
        assert_eq!(fixed, r"\u{00e2}");

        // Multi-digit hex in braced format
        let fixed = fix_pcre_hex_escapes(r"\x{bf}");
        assert_eq!(fixed, r"\u{00bf}");

        // Longer patterns with multiple braced escapes
        let fixed = fix_pcre_hex_escapes(r"test\x{e2}\x{80}\x{82}end");
        assert!(fixed.contains(r"\u{00e2}"));
        assert!(fixed.contains(r"\u{0080}"));
        assert!(fixed.contains(r"\u{0082}"));

        // PCRE two-digit format: \xNN -> \x{NN} for high bytes
        let fixed = fix_pcre_hex_escapes(r"\xa0");
        assert_eq!(fixed, r"\x{a0}");

        // Low byte stays as \xNN
        let fixed = fix_pcre_hex_escapes(r"\x20");
        assert_eq!(fixed, r"\x20");

        // Mixed pattern with ranges in character class
        let fixed = fix_pcre_hex_escapes(r"[\x91[\xa0-\xbf]]");
        assert!(fixed.contains(r"\x{91}"), "Should contain \\x{{91}}: {}", fixed);
        assert!(fixed.contains(r"\x{a0}"), "Should contain \\x{{a0}}: {}", fixed);
        assert!(fixed.contains(r"\x{bf}"), "Should contain \\x{{bf}}: {}", fixed);
    }

    #[test]
    fn test_parse_byte_ranges() {
        // Single range
        let ranges = parse_byte_ranges("32-126").unwrap();
        assert_eq!(ranges, vec![(32, 126)]);

        // Comma-separated ranges with spaces
        let ranges = parse_byte_ranges("20, 45-47, 48-57, 65-90, 95, 97-122").unwrap();
        assert_eq!(ranges.len(), 6);
        assert_eq!(ranges[0], (20, 20));  // Single value
        assert_eq!(ranges[1], (45, 47));
        assert_eq!(ranges[4], (95, 95));  // Single value

        // No spaces
        let ranges = parse_byte_ranges("9,10,13,32-126,128-255").unwrap();
        assert_eq!(ranges.len(), 5);
        assert_eq!(ranges[0], (9, 9));
        assert_eq!(ranges[1], (10, 10));
        assert_eq!(ranges[3], (32, 126));
    }

    #[test]
    fn test_parse_ip_list() {
        // Whitespace-separated
        let networks = parse_ip_list("192.168.1.0/24 10.0.0.0/8").unwrap();
        assert_eq!(networks.len(), 2);

        // Comma-separated without CIDR prefix
        let networks = parse_ip_list("127.0.0.1,::1").unwrap();
        assert_eq!(networks.len(), 2);
        // Should have auto-added /32 and /128
        assert_eq!(networks[0].prefix(), 32);
        assert_eq!(networks[1].prefix(), 128);

        // Mixed
        let networks = parse_ip_list("192.168.1.1, 10.0.0.0/8, 172.16.0.0/12").unwrap();
        assert_eq!(networks.len(), 3);
    }

    #[test]
    fn test_contains_tx_macro() {
        assert!(contains_tx_macro("%{tx.inbound_anomaly_score_threshold}"));
        assert!(contains_tx_macro("%{TX.blocking_paranoia_level}"));
        assert!(!contains_tx_macro("100"));
        assert!(!contains_tx_macro("50"));
    }

    #[test]
    fn test_numeric_operator_tx_macro_rejected() {
        // TX macros should be rejected
        let result = parse_operator("@ge", "%{tx.inbound_anomaly_score_threshold}");
        assert!(result.is_err());

        // Normal numbers should work
        let result = parse_operator("@ge", "100");
        assert!(result.is_ok());
    }

    #[test]
    fn test_byte_range_operator() {
        let op = parse_operator("@validateByteRange", "9,10,13,32-126,128-255").unwrap();
        match op {
            WafOperator::ValidateByteRange(ranges) => {
                assert_eq!(ranges.len(), 5);
            }
            _ => panic!("Expected ValidateByteRange"),
        }
    }

    #[test]
    fn test_ip_match_comma_separated() {
        let op = parse_operator("@ipMatch", "127.0.0.1,::1").unwrap();
        match op {
            WafOperator::IpMatch(networks) => {
                assert_eq!(networks.len(), 2);
            }
            _ => panic!("Expected IpMatch"),
        }
    }

    #[test]
    fn test_chain_and_exclusions_from_json() {
        let def: RuleDefinition = serde_json::from_str(
            r#"{"id":"1","phase":1,"category":"protocol","action":"block","score_delta":5,
                "variables":[{"name":"REQUEST_COOKIES"},
                             {"name":"REQUEST_COOKIES","negated":true,"regex_selector":"__utm"}],
                "operator_type":"contains","operator_value":"evil",
                "chain":{"id":"1","phase":1,"category":"protocol","variables":[{"name":"REQUEST_METHOD"}],
                         "operator_type":"streq","operator_value":"GET"}}"#,
        )
        .unwrap();
        let rule = compile_rule(&def).unwrap();
        assert!(rule.chain_next.is_some());
        assert_eq!(rule.variables.len(), 1);
        assert!(rule.excludes("REQUEST_COOKIES:__utma"));
        assert!(!rule.excludes("REQUEST_COOKIES:session"));
    }

    #[test]
    fn test_path_whitelist_entries() {
        for entry in ["path:/hook/", "/hook/", "/hook/*"] {
            assert_eq!(parse_path_whitelist_entry(entry).as_deref(), Some("/hook/"));
        }
        assert_eq!(parse_path_whitelist_entry("ip:192.0.2.1"), None);
    }

    #[test]
    fn test_runtime_macros_are_rejected() {
        assert!(parse_operator("within", "%{tx.allowed_methods}").is_err());
        assert!(parse_operator("rx", "%{tx.allowed_methods}").is_err());
    }

    #[test]
    fn test_deny_blocks_while_block_scores() {
        let action = |a: &str| {
            let json = format!(
                r#"{{"id":"1","phase":1,"category":"x","action":"{}","score_delta":5,
                     "variables":[{{"name":"ARGS"}}],"operator_type":"contains","operator_value":"x"}}"#,
                a
            );
            compile_rule(&serde_json::from_str(&json).unwrap()).unwrap().action
        };
        assert!(matches!(action("block"), RuleAction::Score));
        assert!(matches!(action("deny"), RuleAction::Block));
    }
}
