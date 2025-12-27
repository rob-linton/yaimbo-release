//! WAF rule evaluation engine
//!
//! This module provides the main rule evaluation logic for the WAF.
//! Rules are evaluated in phases (1 = headers, 2 = body) with support
//! for anomaly scoring and rule chaining.

use super::context::WafRequestContext;
use super::transformations::apply_transformations;
use super::{CompiledRule, CompiledWafConfig, RuleAction, RuleMatch, Severity, WafMode, WafResult};
use std::sync::Arc;
use tracing::{debug, trace, warn};

/// Maximum length of matched data to include in results
const MAX_MATCHED_DATA_LEN: usize = 200;

/// WAF Engine - stateless rule evaluator
pub struct WafEngine;

impl WafEngine {
    /// Evaluate Phase 1 rules (headers only)
    ///
    /// Called BEFORE body is read, during route lookup.
    /// Returns early if a blocking rule matches.
    pub fn evaluate_phase1(
        config: &CompiledWafConfig,
        request: &mut WafRequestContext,
    ) -> WafResult {
        Self::evaluate_rules(&config.phase1_rules, config, request)
    }

    /// Evaluate Phase 2 rules (headers + body)
    ///
    /// Called AFTER body is buffered, before proxying.
    /// Continues from Phase 1 anomaly score if provided.
    pub fn evaluate_phase2(
        config: &CompiledWafConfig,
        request: &mut WafRequestContext,
    ) -> WafResult {
        Self::evaluate_rules(&config.phase2_rules, config, request)
    }

    /// Evaluate a set of rules against the request
    fn evaluate_rules(
        rules: &[Arc<CompiledRule>],
        config: &CompiledWafConfig,
        request: &mut WafRequestContext,
    ) -> WafResult {
        let mut matches = Vec::new();

        // Check path whitelist first (fast exit)
        for path_prefix in &config.path_whitelist {
            if request.path.starts_with(path_prefix) {
                debug!(path = %request.path, whitelist = %path_prefix, "Request path whitelisted, skipping WAF");
                return WafResult::Allow;
            }
        }

        for rule in rules {
            // Skip rules above configured paranoia level
            if rule.paranoia_level > config.paranoia_level {
                continue;
            }

            // Skip excluded rules
            if config.exclusions.contains(&rule.id) {
                trace!(rule_id = %rule.id, "Rule excluded, skipping");
                continue;
            }

            // Skip disabled categories
            if !config.enabled_categories.is_empty()
                && !config.enabled_categories.contains(&rule.category)
            {
                continue;
            }

            // Evaluate the rule
            if let Some(rule_match) = Self::evaluate_rule(rule, request, config) {
                match rule.action {
                    RuleAction::Block => {
                        // In warn mode, log but don't block
                        if config.mode == WafMode::Warn {
                            warn!(
                                rule_id = %rule.id,
                                category = %rule.category,
                                message = %rule.msg,
                                matched_var = %rule_match.matched_var,
                                "WAF rule matched (warn mode)"
                            );
                            matches.push(rule_match);
                            continue;
                        }

                        return WafResult::Block {
                            rule_id: rule.id.clone(),
                            category: rule.category.clone(),
                            severity: rule.severity,
                            message: rule.msg.clone(),
                            matched_data: rule_match.matched_data,
                            matched_var: rule_match.matched_var,
                        };
                    }

                    RuleAction::Score => {
                        request.add_anomaly_score(rule.score_delta);
                        matches.push(rule_match);

                        let current_score = request.get_anomaly_score();
                        trace!(
                            rule_id = %rule.id,
                            score_delta = rule.score_delta,
                            total_score = current_score,
                            threshold = config.anomaly_threshold,
                            "Rule matched, score updated"
                        );

                        // Check if anomaly threshold exceeded
                        if current_score >= config.anomaly_threshold {
                            // In warn mode, log but don't block
                            if config.mode == WafMode::Warn {
                                warn!(
                                    total_score = current_score,
                                    threshold = config.anomaly_threshold,
                                    "Anomaly threshold exceeded (warn mode)"
                                );
                                continue;
                            }

                            return WafResult::Block {
                                rule_id: "anomaly_threshold".to_string(),
                                category: "anomaly".to_string(),
                                severity: Severity::Critical,
                                message: format!(
                                    "Anomaly score {} exceeds threshold {}",
                                    current_score, config.anomaly_threshold
                                ),
                                matched_data: String::new(),
                                matched_var: String::new(),
                            };
                        }
                    }

                    RuleAction::Pass => {
                        // Log match but continue
                        trace!(rule_id = %rule.id, "Rule matched with pass action");
                    }

                    RuleAction::Allow => {
                        // Skip all remaining rules
                        debug!(rule_id = %rule.id, "Rule matched with allow action, skipping remaining rules");
                        return WafResult::Allow;
                    }
                }
            }
        }

        let anomaly_score = request.get_anomaly_score();
        if matches.is_empty() && anomaly_score == 0 {
            WafResult::Allow
        } else {
            WafResult::Score {
                anomaly_score,
                matches,
            }
        }
    }

    /// Evaluate a single rule against request context
    fn evaluate_rule(
        rule: &CompiledRule,
        request: &WafRequestContext,
        config: &CompiledWafConfig,
    ) -> Option<RuleMatch> {
        // Get values for each variable
        for var in &rule.variables {
            let values = request.get_variable(var);

            for (var_name, value) in values {
                // Apply transformation chain (avoid allocation if no transforms)
                let transformed: std::borrow::Cow<'_, str> = if rule.transformations.is_empty() {
                    value
                } else {
                    std::borrow::Cow::Owned(apply_transformations(&value, &rule.transformations))
                };

                // Execute operator (handle negation)
                let matched = rule.operator.evaluate(&transformed);
                let final_match = if rule.operator_negated { !matched } else { matched };

                if final_match {
                    // Check chained rule (if any)
                    if let Some(ref chain_rule) = rule.chain_next {
                        if Self::evaluate_rule(chain_rule, request, config).is_none() {
                            continue; // Chain didn't match
                        }
                    }

                    return Some(RuleMatch {
                        rule_id: rule.id.clone(),
                        category: rule.category.clone(),
                        score_delta: rule.score_delta,
                        matched_var: var_name.into_owned(),
                        matched_data: truncate_matched_data(&transformed),
                        message: rule.msg.clone(),
                    });
                }
            }
        }

        None
    }

    /// Check if a request should bypass WAF entirely
    ///
    /// This is called before full WAF evaluation for quick whitelist checks.
    pub fn should_bypass(config: &CompiledWafConfig, path: &str, client_ip: &str) -> bool {
        // Check path whitelist
        for path_prefix in &config.path_whitelist {
            if path.starts_with(path_prefix) {
                return true;
            }
        }

        // Could add IP whitelist check here if needed
        let _ = client_ip;

        false
    }
}

/// Truncate matched data for logging (avoid huge payloads)
fn truncate_matched_data(data: &str) -> String {
    if data.len() > MAX_MATCHED_DATA_LEN {
        format!("{}...[truncated]", &data[..MAX_MATCHED_DATA_LEN])
    } else {
        data.to_string()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::waf::{RuleAction, Severity, Transformation, WafMode, WafOperator, WafVariable};
    use regex::Regex;
    use std::collections::HashSet;

    fn make_test_config(rules: Vec<Arc<CompiledRule>>, mode: WafMode) -> CompiledWafConfig {
        let mut categories = HashSet::new();
        for rule in &rules {
            categories.insert(rule.category.clone());
        }

        CompiledWafConfig {
            phase1_rules: rules,
            phase2_rules: Vec::new(),
            paranoia_level: 4,
            anomaly_threshold: 5,
            mode,
            exclusions: HashSet::new(),
            path_whitelist: Vec::new(),
            enabled_categories: categories,
        }
    }

    fn make_test_rule(id: &str, operator: WafOperator, action: RuleAction) -> CompiledRule {
        CompiledRule {
            id: id.to_string(),
            phase: 1,
            variables: vec![WafVariable::Args],
            operator,
            operator_negated: false,
            transformations: vec![Transformation::Lowercase],
            action,
            severity: Severity::Warning,
            score_delta: 5,
            category: "test".to_string(),
            paranoia_level: 1,
            msg: "Test rule".to_string(),
            tags: vec![],
            chain_next: None,
        }
    }

    #[test]
    fn test_simple_block() {
        let rule = make_test_rule(
            "test-001",
            WafOperator::Regex(Regex::new(r"(?i)select.*from").unwrap()),
            RuleAction::Block,
        );
        let config = make_test_config(vec![Arc::new(rule)], WafMode::Block);

        let headers = vec![];
        let mut ctx =
            WafRequestContext::from_headers("GET", "/api?q=SELECT+*+FROM+users", &headers, "1.2.3.4");

        let result = WafEngine::evaluate_phase1(&config, &mut ctx);

        match result {
            WafResult::Block { rule_id, .. } => assert_eq!(rule_id, "test-001"),
            _ => panic!("Expected block result"),
        }
    }

    #[test]
    fn test_warn_mode_no_block() {
        let rule = make_test_rule(
            "test-001",
            WafOperator::Regex(Regex::new(r"(?i)select.*from").unwrap()),
            RuleAction::Block,
        );
        let config = make_test_config(vec![Arc::new(rule)], WafMode::Warn);

        let headers = vec![];
        let mut ctx =
            WafRequestContext::from_headers("GET", "/api?q=SELECT+*+FROM+users", &headers, "1.2.3.4");

        let result = WafEngine::evaluate_phase1(&config, &mut ctx);

        match result {
            WafResult::Score { matches, .. } => {
                assert_eq!(matches.len(), 1);
                assert_eq!(matches[0].rule_id, "test-001");
            }
            _ => panic!("Expected score result in warn mode"),
        }
    }

    #[test]
    fn test_anomaly_scoring() {
        let rule1 = CompiledRule {
            id: "test-001".to_string(),
            phase: 1,
            variables: vec![WafVariable::QueryString],
            operator: WafOperator::Contains("admin".to_string()),
            operator_negated: false,
            transformations: vec![Transformation::Lowercase],
            action: RuleAction::Score,
            severity: Severity::Warning,
            score_delta: 3,
            category: "test".to_string(),
            paranoia_level: 1,
            msg: "Admin keyword".to_string(),
            tags: vec![],
            chain_next: None,
        };

        let rule2 = CompiledRule {
            id: "test-002".to_string(),
            phase: 1,
            variables: vec![WafVariable::QueryString],
            operator: WafOperator::Contains("select".to_string()),
            operator_negated: false,
            transformations: vec![Transformation::Lowercase],
            action: RuleAction::Score,
            severity: Severity::Warning,
            score_delta: 3,
            category: "test".to_string(),
            paranoia_level: 1,
            msg: "Select keyword".to_string(),
            tags: vec![],
            chain_next: None,
        };

        let config = make_test_config(vec![Arc::new(rule1), Arc::new(rule2)], WafMode::Block);

        let headers = vec![];
        let mut ctx = WafRequestContext::from_headers("GET", "/api?q=admin+select", &headers, "1.2.3.4");

        let result = WafEngine::evaluate_phase1(&config, &mut ctx);

        match result {
            WafResult::Block { rule_id, .. } => {
                // Should block when score exceeds threshold (3 + 3 = 6 >= 5)
                assert_eq!(rule_id, "anomaly_threshold");
            }
            _ => panic!("Expected block due to anomaly threshold"),
        }
    }

    #[test]
    fn test_path_whitelist() {
        let rule = make_test_rule(
            "test-001",
            WafOperator::UnconditionalMatch,
            RuleAction::Block,
        );

        let mut config = make_test_config(vec![Arc::new(rule)], WafMode::Block);
        config.path_whitelist.push("/health".to_string());

        let headers = vec![];
        let mut ctx = WafRequestContext::from_headers("GET", "/health", &headers, "1.2.3.4");

        let result = WafEngine::evaluate_phase1(&config, &mut ctx);

        match result {
            WafResult::Allow => {}
            _ => panic!("Expected allow due to path whitelist"),
        }
    }

    #[test]
    fn test_rule_exclusion() {
        let rule = make_test_rule(
            "test-001",
            WafOperator::UnconditionalMatch,
            RuleAction::Block,
        );

        let mut config = make_test_config(vec![Arc::new(rule)], WafMode::Block);
        config.exclusions.insert("test-001".to_string());

        let headers = vec![];
        let mut ctx = WafRequestContext::from_headers("GET", "/api", &headers, "1.2.3.4");

        let result = WafEngine::evaluate_phase1(&config, &mut ctx);

        match result {
            WafResult::Allow => {}
            _ => panic!("Expected allow due to rule exclusion"),
        }
    }

    #[test]
    fn test_paranoia_level_filter() {
        let rule = CompiledRule {
            id: "test-001".to_string(),
            phase: 1,
            variables: vec![WafVariable::Args],
            operator: WafOperator::UnconditionalMatch,
            operator_negated: false,
            transformations: vec![],
            action: RuleAction::Block,
            severity: Severity::Warning,
            score_delta: 5,
            category: "test".to_string(),
            paranoia_level: 3, // High paranoia
            msg: "Test rule".to_string(),
            tags: vec![],
            chain_next: None,
        };

        let mut config = make_test_config(vec![Arc::new(rule)], WafMode::Block);
        config.paranoia_level = 2; // Config set to level 2

        let headers = vec![];
        let mut ctx = WafRequestContext::from_headers("GET", "/api?test=1", &headers, "1.2.3.4");

        let result = WafEngine::evaluate_phase1(&config, &mut ctx);

        match result {
            WafResult::Allow => {}
            _ => panic!("Expected allow because rule paranoia (3) > config paranoia (2)"),
        }
    }
}
