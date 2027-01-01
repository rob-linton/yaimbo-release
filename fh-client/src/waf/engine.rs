//! WAF rule evaluation engine
//!
//! This module provides the main rule evaluation logic for the WAF.
//! Rules are evaluated in phases with support for anomaly scoring and rule chaining:
//! - Phase 1: Request headers (before body read)
//! - Phase 2: Request headers + body (after body buffered)
//! - Phase 3: Response headers (after upstream response, opt-in)
//! - Phase 4: Response headers + body (after response buffered, opt-in)
//!
//! ## Performance Optimizations
//!
//! 1. **Category Prefiltering**: Uses PREFILTER to skip categories with no attack tokens
//! 2. **Transform Caching**: Memoizes transformation results via context.transform_cache
//! 3. **Cost-Based Ordering**: Rules are sorted by operator cost (done in loader)
//! 4. **Early Exit**: Cheap rules evaluate first, enabling early detection

use super::context::{TransformCache, WafRequestContext, WafResponseContext};
use super::prefilter::PREFILTER;
use super::transformations::apply_transformations;
use super::{CompiledRule, CompiledWafConfig, RuleAction, RuleMatch, Severity, WafMode, WafResult};
use std::collections::HashSet;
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
        Self::evaluate_rules(&config.phase1_rules, config, request, None)
    }

    /// Evaluate Phase 1 rules with a dynamic threshold override
    ///
    /// This variant allows the trust system to provide a per-IP threshold
    /// that differs from the tenant's configured threshold.
    ///
    /// # Arguments
    /// * `config` - The compiled WAF configuration
    /// * `request` - The request context to evaluate
    /// * `threshold_override` - Dynamic threshold from trust system (replaces config.anomaly_threshold)
    pub fn evaluate_phase1_with_threshold(
        config: &CompiledWafConfig,
        request: &mut WafRequestContext,
        threshold_override: i32,
    ) -> WafResult {
        Self::evaluate_rules(&config.phase1_rules, config, request, Some(threshold_override))
    }

    /// Evaluate Phase 2 rules (headers + body)
    ///
    /// Called AFTER body is buffered, before proxying.
    /// Continues from Phase 1 anomaly score if provided.
    pub fn evaluate_phase2(
        config: &CompiledWafConfig,
        request: &mut WafRequestContext,
    ) -> WafResult {
        Self::evaluate_rules(&config.phase2_rules, config, request, None)
    }

    /// Evaluate Phase 2 rules with a dynamic threshold override
    ///
    /// This variant allows the trust system to provide a per-IP threshold
    /// that differs from the tenant's configured threshold.
    pub fn evaluate_phase2_with_threshold(
        config: &CompiledWafConfig,
        request: &mut WafRequestContext,
        threshold_override: i32,
    ) -> WafResult {
        Self::evaluate_rules(&config.phase2_rules, config, request, Some(threshold_override))
    }

    /// Evaluate Phase 3 rules (response headers only)
    ///
    /// Called AFTER upstream response received, BEFORE sending to client.
    /// Only evaluates if phase3_enabled is true and phase3_rules is non-empty.
    pub fn evaluate_phase3(
        config: &CompiledWafConfig,
        response: &mut WafResponseContext,
        threshold: i32,
    ) -> WafResult {
        if !config.phase3_enabled || config.phase3_rules.is_empty() {
            return WafResult::Allow;
        }
        Self::evaluate_response_rules(&config.phase3_rules, config, response, threshold)
    }

    /// Evaluate Phase 4 rules (response headers + body)
    ///
    /// Called AFTER response body is buffered.
    /// Only evaluates if phase4_enabled is true and phase4_rules is non-empty.
    pub fn evaluate_phase4(
        config: &CompiledWafConfig,
        response: &mut WafResponseContext,
        threshold: i32,
    ) -> WafResult {
        if !config.phase4_enabled || config.phase4_rules.is_empty() {
            return WafResult::Allow;
        }
        Self::evaluate_response_rules(&config.phase4_rules, config, response, threshold)
    }

    /// Evaluate a set of rules against the request
    ///
    /// # Arguments
    /// * `rules` - The rules to evaluate
    /// * `config` - The compiled WAF configuration
    /// * `request` - The request context to evaluate
    /// * `threshold_override` - Optional dynamic threshold from trust system
    fn evaluate_rules(
        rules: &[Arc<CompiledRule>],
        config: &CompiledWafConfig,
        request: &mut WafRequestContext,
        threshold_override: Option<i32>,
    ) -> WafResult {
        let mut matches = Vec::new();

        // Use dynamic threshold if provided, otherwise use config threshold
        let effective_threshold = threshold_override.unwrap_or(config.anomaly_threshold);

        // Check path whitelist first (fast exit)
        for path_prefix in &config.path_whitelist {
            if request.path.starts_with(path_prefix) {
                debug!(path = %request.path, whitelist = %path_prefix, "Request path whitelisted, skipping WAF");
                return WafResult::Allow;
            }
        }

        // The trust system returns a zero threshold only for a confirmed attacker:
        // refuse the request whether or not this particular one matches a rule.
        if effective_threshold <= 0 {
            let message = "Client address is classified as malicious by the trust system";
            if config.mode == WafMode::Block {
                return WafResult::Block {
                    rule_id: "trust_malicious".to_string(),
                    category: "reputation".to_string(),
                    severity: Severity::Critical,
                    message: message.to_string(),
                    matched_data: String::new(),
                    matched_var: "REMOTE_ADDR".to_string(),
                };
            }
            matches.push(RuleMatch {
                rule_id: "trust_malicious".to_string(),
                category: "reputation".to_string(),
                severity: Severity::Critical,
                score_delta: 0,
                matched_var: "REMOTE_ADDR".to_string(),
                matched_data: String::new(),
                message: message.to_string(),
                would_block: true,
            });
        }

        // OPTIMIZATION: Category prefiltering
        // Determine which categories can be skipped based on input content
        let prefilter_input = request.get_prefilter_input();
        let mut skipped_categories: HashSet<&str> = HashSet::new();

        // Check each unique category against the prefilter
        for rule in rules.iter() {
            let cat = rule.category.as_str();
            if !skipped_categories.contains(cat) && !PREFILTER.may_contain(cat, prefilter_input) {
                skipped_categories.insert(cat);
                trace!(category = %cat, "Category prefilter: no attack tokens found, skipping");
            }
        }

        for rule in rules {
            // OPTIMIZATION: Skip rules from prefiltered categories
            if skipped_categories.contains(rule.category.as_str()) {
                continue;
            }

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
                            // Mark as would_block for warn mode metrics
                            let mut warn_match = rule_match;
                            warn_match.would_block = true;
                            matches.push(warn_match);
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
                            threshold = effective_threshold,
                            "Rule matched, score updated"
                        );

                        // Check if anomaly threshold exceeded (using dynamic threshold)
                        if current_score >= effective_threshold {
                            // Report the rule that crossed the threshold, so that
                            // dashboards and the AI layer can attribute the block
                            if config.mode == WafMode::Warn {
                                warn!(
                                    rule_id = %rule.id,
                                    total_score = current_score,
                                    threshold = effective_threshold,
                                    "Anomaly threshold exceeded (warn mode)"
                                );
                                if let Some(last) = matches.last_mut() {
                                    last.would_block = true;
                                }
                                continue;
                            }

                            let last = matches.pop();
                            let (matched_data, matched_var) = last
                                .map(|m| (m.matched_data, m.matched_var))
                                .unwrap_or_default();
                            return WafResult::Block {
                                rule_id: rule.id.clone(),
                                category: rule.category.clone(),
                                severity: rule.severity,
                                message: format!(
                                    "{} (anomaly score {} reached threshold {})",
                                    rule.msg, current_score, effective_threshold
                                ),
                                matched_data,
                                matched_var,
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

    /// Evaluate a set of rules against the response
    ///
    /// Similar to evaluate_rules but works with WafResponseContext.
    /// Used for Phase 3 (response headers) and Phase 4 (response body) evaluation.
    fn evaluate_response_rules(
        rules: &[Arc<CompiledRule>],
        config: &CompiledWafConfig,
        response: &mut WafResponseContext,
        threshold: i32,
    ) -> WafResult {
        let mut matches = Vec::new();

        // Note: Path whitelist already checked in request phase, skip for responses

        // OPTIMIZATION: Category prefiltering
        // Determine which categories can be skipped based on response content
        let prefilter_input = response.get_prefilter_input();
        let mut skipped_categories: HashSet<&str> = HashSet::new();

        // Check each unique category against the prefilter
        for rule in rules.iter() {
            let cat = rule.category.as_str();
            if !skipped_categories.contains(cat) && !PREFILTER.may_contain(cat, prefilter_input) {
                skipped_categories.insert(cat);
                trace!(category = %cat, "Response category prefilter: no attack tokens found, skipping");
            }
        }

        for rule in rules {
            // OPTIMIZATION: Skip rules from prefiltered categories
            if skipped_categories.contains(rule.category.as_str()) {
                continue;
            }

            // Skip rules above configured paranoia level
            if rule.paranoia_level > config.paranoia_level {
                continue;
            }

            // Skip excluded rules
            if config.exclusions.contains(&rule.id) {
                trace!(rule_id = %rule.id, "Response rule excluded, skipping");
                continue;
            }

            // Skip disabled categories
            if !config.enabled_categories.is_empty()
                && !config.enabled_categories.contains(&rule.category)
            {
                continue;
            }

            // Evaluate the rule against response context
            if let Some(rule_match) = Self::evaluate_response_rule(rule, response, config) {
                match rule.action {
                    RuleAction::Block => {
                        // In warn mode, log but don't block
                        if config.mode == WafMode::Warn {
                            warn!(
                                rule_id = %rule.id,
                                category = %rule.category,
                                message = %rule.msg,
                                matched_var = %rule_match.matched_var,
                                "Response WAF rule matched (warn mode)"
                            );
                            let mut warn_match = rule_match;
                            warn_match.would_block = true;
                            matches.push(warn_match);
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
                        response.add_anomaly_score(rule.score_delta);
                        matches.push(rule_match);

                        let current_score = response.get_anomaly_score();
                        trace!(
                            rule_id = %rule.id,
                            score_delta = rule.score_delta,
                            total_score = current_score,
                            threshold = threshold,
                            "Response rule matched, score updated"
                        );

                        // Check if anomaly threshold exceeded
                        if current_score >= threshold {
                            // Report the rule that crossed the threshold, so that
                            // dashboards and the AI layer can attribute the block
                            if config.mode == WafMode::Warn {
                                warn!(
                                    rule_id = %rule.id,
                                    total_score = current_score,
                                    threshold = threshold,
                                    "Response anomaly threshold exceeded (warn mode)"
                                );
                                if let Some(last) = matches.last_mut() {
                                    last.would_block = true;
                                }
                                continue;
                            }

                            let last = matches.pop();
                            let (matched_data, matched_var) = last
                                .map(|m| (m.matched_data, m.matched_var))
                                .unwrap_or_default();
                            return WafResult::Block {
                                rule_id: rule.id.clone(),
                                category: rule.category.clone(),
                                severity: rule.severity,
                                message: format!(
                                    "{} (anomaly score {} reached threshold {})",
                                    rule.msg, current_score, threshold
                                ),
                                matched_data,
                                matched_var,
                            };
                        }
                    }

                    RuleAction::Pass => {
                        trace!(rule_id = %rule.id, "Response rule matched with pass action");
                    }

                    RuleAction::Allow => {
                        debug!(rule_id = %rule.id, "Response rule matched with allow action, skipping remaining rules");
                        return WafResult::Allow;
                    }
                }
            }
        }

        let anomaly_score = response.get_anomaly_score();
        if matches.is_empty() && anomaly_score == 0 {
            WafResult::Allow
        } else {
            WafResult::Score {
                anomaly_score,
                matches,
            }
        }
    }

    /// Evaluate a single rule against response context
    fn evaluate_response_rule(
        rule: &CompiledRule,
        response: &mut WafResponseContext,
        config: &CompiledWafConfig,
    ) -> Option<RuleMatch> {
        // Get values for each variable
        for var in &rule.variables {
            // Collect values into owned vector to avoid borrow conflicts
            let values: Vec<(String, String)> = response
                .get_variable(var)
                .into_iter()
                .map(|(name, value)| (name.into_owned(), value.into_owned()))
                .collect();

            for (var_name, value) in values {
                if rule.excludes(&var_name) {
                    continue;
                }

                // OPTIMIZATION: Use transform cache for memoization
                let transformed: String = if rule.transformations.is_empty() {
                    value.clone()
                } else {
                    // Check cache first
                    let cache_key = TransformCache::compute_key(&value, &rule.transformations);
                    if let Some(cached) = response.transform_cache.get(cache_key) {
                        cached.clone()
                    } else {
                        // Compute and cache
                        let result = apply_transformations(&value, &rule.transformations);
                        response.transform_cache.put(cache_key, result.clone());
                        result
                    }
                };

                // Execute operator (handle negation)
                let matched = rule.operator.evaluate(&transformed);
                let final_match = if rule.operator_negated { !matched } else { matched };

                if final_match {
                    // Check chained rule (if any)
                    // Note: Chained rules for responses also need response context
                    if let Some(ref chain_rule) = rule.chain_next {
                        if Self::evaluate_response_rule(chain_rule, response, config).is_none() {
                            continue; // Chain didn't match
                        }
                    }

                    return Some(RuleMatch {
                        rule_id: rule.id.clone(),
                        category: rule.category.clone(),
                        severity: rule.severity,
                        score_delta: rule.score_delta,
                        matched_var: var_name,
                        matched_data: truncate_matched_data(&transformed),
                        message: rule.msg.clone(),
                        would_block: false, // Set by caller based on action + mode
                    });
                }
            }
        }

        None
    }

    /// Evaluate a single rule against request context
    fn evaluate_rule(
        rule: &CompiledRule,
        request: &mut WafRequestContext,
        config: &CompiledWafConfig,
    ) -> Option<RuleMatch> {
        // Get values for each variable
        for var in &rule.variables {
            // Collect values into owned vector to avoid borrow conflicts
            let values: Vec<(String, String)> = request
                .get_variable(var)
                .into_iter()
                .map(|(name, value)| (name.into_owned(), value.into_owned()))
                .collect();

            for (var_name, value) in values {
                if rule.excludes(&var_name) {
                    continue;
                }

                // OPTIMIZATION: Use transform cache for memoization
                let transformed: String = if rule.transformations.is_empty() {
                    value.clone()
                } else {
                    // Check cache first
                    let cache_key = TransformCache::compute_key(&value, &rule.transformations);
                    if let Some(cached) = request.transform_cache.get(cache_key) {
                        cached.clone()
                    } else {
                        // Compute and cache
                        let result = apply_transformations(&value, &rule.transformations);
                        request.transform_cache.put(cache_key, result.clone());
                        result
                    }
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
                        severity: rule.severity,
                        score_delta: rule.score_delta,
                        matched_var: var_name,
                        matched_data: truncate_matched_data(&transformed),
                        message: rule.msg.clone(),
                        would_block: false, // Set by caller based on action + mode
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
    use crate::waf::{PerformanceTier, RuleAction, Severity, Transformation, WafMode, WafOperator, WafVariable};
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
            phase3_rules: Vec::new(),
            phase4_rules: Vec::new(),
            phase3_enabled: false,
            phase4_enabled: false,
            paranoia_level: 4,
            anomaly_threshold: 5,
            mode,
            performance_tier: PerformanceTier::Comprehensive,
            exclusions: HashSet::new(),
            inclusions: HashSet::new(),
            path_whitelist: Vec::new(),
            enabled_categories: categories,
            applied_preset: None,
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
            stored_performance_tier: None,
            excluded_variables: vec![],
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
            stored_performance_tier: None,
            excluded_variables: vec![],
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
            stored_performance_tier: None,
            excluded_variables: vec![],
        };

        let config = make_test_config(vec![Arc::new(rule1), Arc::new(rule2)], WafMode::Block);

        let headers = vec![];
        let mut ctx = WafRequestContext::from_headers("GET", "/api?q=admin+select", &headers, "1.2.3.4");

        let result = WafEngine::evaluate_phase1(&config, &mut ctx);

        match result {
            WafResult::Block { rule_id, .. } => {
                // Should block when score exceeds threshold (3 + 3 = 6 >= 5)
                assert_eq!(rule_id, "test-002");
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
            stored_performance_tier: None,
            excluded_variables: vec![],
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

    fn blocked(
        category: &str,
        variable: WafVariable,
        needle: &str,
        uri: &str,
        headers: &[(String, String)],
        body: Option<&[u8]>,
    ) -> bool {
        let mut rule = make_test_rule("r", WafOperator::Contains(needle.to_string()), RuleAction::Score);
        rule.category = category.to_string();
        rule.variables = vec![variable];
        let config = make_test_config(vec![Arc::new(rule)], WafMode::Block);
        let mut ctx = WafRequestContext::from_headers("POST", uri, headers, "192.0.2.1");
        if let Some(body) = body {
            ctx.set_body(body);
        }
        matches!(WafEngine::evaluate_phase1(&config, &mut ctx), WafResult::Block { .. })
    }

    #[test]
    fn test_prefilter_does_not_hide_attacks() {
        assert!(blocked("lfi", WafVariable::RequestUri, "etc/passwd", "/a/../../etc/passwd", &[], None));

        let headers = vec![("user-agent".to_string(), "${jndi:ldap://x.example/a}".to_string())];
        assert!(blocked("java", WafVariable::RequestHeaders, "jndi", "/", &headers, None));

        let mut padded = vec![b'a'; 5000];
        padded.extend_from_slice(b"<script>alert(1)");
        assert!(blocked("xss", WafVariable::RequestBody, "<script", "/", &[], Some(&padded)));
    }

    #[test]
    fn test_trust_threshold_governs_scored_rules() {
        let rule = make_test_rule("r", WafOperator::Contains("evil".to_string()), RuleAction::Score);
        let config = make_test_config(vec![Arc::new(rule)], WafMode::Block);
        let run = |threshold| {
            let mut ctx = WafRequestContext::from_headers("GET", "/?q=evil", &[], "192.0.2.1");
            WafEngine::evaluate_phase1_with_threshold(&config, &mut ctx, threshold)
        };
        assert!(matches!(run(5), WafResult::Block { .. }));
        assert!(matches!(run(10), WafResult::Score { anomaly_score: 5, .. }));
    }

    #[test]
    fn test_malicious_client_is_refused_without_a_rule_match() {
        let mut config = make_test_config(vec![], WafMode::Block);
        let mut ctx = WafRequestContext::from_headers("GET", "/", &[], "192.0.2.1");
        assert!(matches!(
            WafEngine::evaluate_phase1_with_threshold(&config, &mut ctx, 0),
            WafResult::Block { .. }
        ));

        config.mode = WafMode::Warn;
        assert!(matches!(
            WafEngine::evaluate_phase1_with_threshold(&config, &mut ctx, 0),
            WafResult::Score { .. }
        ));
    }
}
