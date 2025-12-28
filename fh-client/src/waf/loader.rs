//! WAF rule loader from Redis
//!
//! This module handles loading compiled WAF rules from Redis
//! and building the CompiledWafConfig for a tenant.

use super::{
    CompiledRule, CompiledWafConfig, RuleAction, Severity, Transformation, WafMode, WafOperator,
    WafVariable,
};
use fred::prelude::*;
use ipnetwork::IpNetwork;
use regex::Regex;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::sync::Arc;
use tracing::{debug, error, trace, warn};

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

fn tenant_crs_categories(tenant_id: &str) -> String {
    format!("fh:tenant:{}:crs:categories", tenant_id)
}

fn tenant_crs_exclusions(tenant_id: &str) -> String {
    format!("fh:tenant:{}:crs:exclusions", tenant_id)
}

fn tenant_crs_whitelist(tenant_id: &str) -> String {
    format!("fh:tenant:{}:crs:whitelist", tenant_id)
}

/// Variable definition from Redis JSON
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VariableDefinition {
    pub name: String,
    #[serde(default)]
    pub selector: Option<String>,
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
    #[serde(default)]
    pub chain: Option<Box<RuleDefinition>>,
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

    // Load enabled categories (empty = all)
    let enabled_categories: HashSet<String> = redis
        .smembers(tenant_crs_categories(tenant_id))
        .await
        .unwrap_or_default();

    // Load exclusions
    let exclusions: HashSet<String> = redis
        .smembers(tenant_crs_exclusions(tenant_id))
        .await
        .unwrap_or_default();

    // Load path whitelist
    let whitelist_entries: HashSet<String> = redis
        .smembers(tenant_crs_whitelist(tenant_id))
        .await
        .unwrap_or_default();

    let path_whitelist: Vec<String> = whitelist_entries
        .into_iter()
        .filter(|e| e.starts_with("path:"))
        .map(|e| e[5..].to_string())
        .collect();

    // Load all category IDs
    let all_categories: HashSet<String> = redis.smembers(CRS_CATEGORIES_KEY).await.unwrap_or_default();

    // Determine which categories to load
    let categories_to_load: Vec<String> = if enabled_categories.is_empty() {
        all_categories.into_iter().collect()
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

    for category in &categories_to_load {
        let rules_key = format!("{}{}", CRS_RULES_PREFIX, category);
        let rule_data: std::collections::HashMap<String, String> =
            redis.hgetall(&rules_key).await.unwrap_or_default();

        for (rule_id, rule_json) in rule_data {
            match serde_json::from_str::<RuleDefinition>(&rule_json) {
                Ok(def) => {
                    match compile_rule(&def) {
                        Ok(rule) => {
                            let rule = Arc::new(rule);
                            match def.phase {
                                1 => phase1_rules.push(rule),
                                2 => phase2_rules.push(rule),
                                _ => phase1_rules.push(rule), // Default to phase 1
                            }
                        }
                        Err(e) => {
                            warn!(rule_id = %rule_id, error = %e, "Failed to compile rule");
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

    debug!(
        tenant = %tenant_id,
        phase1_rules = phase1_rules.len(),
        phase2_rules = phase2_rules.len(),
        paranoia = paranoia_level,
        mode = ?mode,
        "WAF config loaded (rules sorted by cost)"
    );

    Ok(Some(CompiledWafConfig {
        phase1_rules,
        phase2_rules,
        paranoia_level,
        anomaly_threshold: 5, // Default threshold
        mode,
        exclusions,
        path_whitelist,
        enabled_categories,
    }))
}

/// Compile a rule definition into a CompiledRule
fn compile_rule(def: &RuleDefinition) -> Result<CompiledRule, String> {
    // Parse variables from {name, selector} format
    let variables: Vec<WafVariable> = def
        .variables
        .iter()
        .filter_map(|v| WafVariable::from_name_selector(&v.name, v.selector.as_deref()))
        .collect();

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
    })
}

/// Parse operator string and argument into WafOperator
fn parse_operator(op: &str, arg: &str) -> Result<WafOperator, String> {
    let op_lower = op.to_lowercase();

    match op_lower.as_str() {
        "@rx" | "rx" | "" => {
            // Default operator is regex
            let regex = Regex::new(arg)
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
            let networks: Result<Vec<IpNetwork>, _> = arg
                .split_whitespace()
                .map(|s| s.parse())
                .collect();
            let networks = networks.map_err(|e| format!("Invalid IP/CIDR: {}", e))?;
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
            let parts: Vec<&str> = arg.split('-').collect();
            if parts.len() != 2 {
                return Err(format!("Invalid byte range: {}", arg));
            }
            let min: u8 = parts[0].parse().map_err(|_| "Invalid min byte")?;
            let max: u8 = parts[1].parse().map_err(|_| "Invalid max byte")?;
            Ok(WafOperator::ValidateByteRange(min, max))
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
                VariableDefinition { name: "ARGS".to_string(), selector: None },
                VariableDefinition { name: "REQUEST_COOKIES".to_string(), selector: None },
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
        };

        let rule = compile_rule(&def).unwrap();
        assert_eq!(rule.id, "942100");
        assert_eq!(rule.phase, 2);
        assert_eq!(rule.variables.len(), 2);
        assert_eq!(rule.transformations.len(), 2);
        assert!(matches!(rule.action, RuleAction::Block));
        assert!(matches!(rule.severity, Severity::Critical));
    }
}
