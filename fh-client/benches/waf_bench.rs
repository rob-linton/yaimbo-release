//! WAF Engine Benchmarks
//!
//! Run with: cargo bench --bench waf_bench

use criterion::{black_box, criterion_group, criterion_main, Criterion};
use std::collections::HashSet;
use std::sync::Arc;

// Import WAF modules from lib crate
use fh_client::waf::{
    CompiledRule, CompiledWafConfig, PerformanceTier, RuleAction, Severity, Transformation,
    WafEngine, WafMode, WafOperator, WafRequestContext, WafVariable,
    WafResultCache,
    transformations::apply_transformations,
};
use regex::Regex;

fn create_test_context(uri: &str, headers: &[(String, String)]) -> WafRequestContext {
    WafRequestContext::from_headers("GET", uri, headers, "192.168.1.100")
}

fn create_sqli_rules() -> Vec<Arc<CompiledRule>> {
    vec![
        Arc::new(CompiledRule {
            id: "942100".to_string(),
            phase: 1,
            variables: vec![WafVariable::Args, WafVariable::QueryString],
            operator: WafOperator::Regex(Regex::new(r"(?i)union\s+(?:all\s+)?select").unwrap()),
            operator_negated: false,
            transformations: vec![Transformation::Lowercase, Transformation::UrlDecode],
            action: RuleAction::Block,
            severity: Severity::Critical,
            score_delta: 5,
            category: "sqli".to_string(),
            paranoia_level: 1,
            msg: "SQL Injection".to_string(),
            tags: vec![],
            chain_next: None,
            stored_performance_tier: None,
            excluded_variables: vec![],
        }),
        Arc::new(CompiledRule {
            id: "942110".to_string(),
            phase: 1,
            variables: vec![WafVariable::Args],
            operator: WafOperator::Regex(Regex::new(r"(?i)select\s+[\w*,\s]+\s+from").unwrap()),
            operator_negated: false,
            transformations: vec![Transformation::Lowercase],
            action: RuleAction::Score,
            severity: Severity::Critical,
            score_delta: 5,
            category: "sqli".to_string(),
            paranoia_level: 1,
            msg: "SQL Injection".to_string(),
            tags: vec![],
            chain_next: None,
            stored_performance_tier: None,
            excluded_variables: vec![],
        }),
    ]
}

fn create_xss_rules() -> Vec<Arc<CompiledRule>> {
    vec![
        Arc::new(CompiledRule {
            id: "941100".to_string(),
            phase: 1,
            variables: vec![WafVariable::Args, WafVariable::RequestHeaders],
            operator: WafOperator::Regex(Regex::new(r"(?i)<script[^>]*>").unwrap()),
            operator_negated: false,
            transformations: vec![Transformation::HtmlEntityDecode, Transformation::Lowercase],
            action: RuleAction::Block,
            severity: Severity::Critical,
            score_delta: 5,
            category: "xss".to_string(),
            paranoia_level: 1,
            msg: "XSS Attack".to_string(),
            tags: vec![],
            chain_next: None,
            stored_performance_tier: None,
            excluded_variables: vec![],
        }),
    ]
}

fn create_pm_rules() -> Vec<Arc<CompiledRule>> {
    let patterns = vec!["select", "insert", "update", "delete", "union", "drop", "exec", "execute"];
    let ac = aho_corasick::AhoCorasick::builder()
        .ascii_case_insensitive(true)
        .build(&patterns)
        .unwrap();

    vec![
        Arc::new(CompiledRule {
            id: "942200".to_string(),
            phase: 1,
            variables: vec![WafVariable::Args],
            operator: WafOperator::PatternMatch(ac),
            operator_negated: false,
            transformations: vec![Transformation::Lowercase],
            action: RuleAction::Score,
            severity: Severity::Warning,
            score_delta: 3,
            category: "sqli".to_string(),
            paranoia_level: 1,
            msg: "SQL Keywords".to_string(),
            tags: vec![],
            chain_next: None,
            stored_performance_tier: None,
            excluded_variables: vec![],
        }),
    ]
}

fn create_test_config(rules: Vec<Arc<CompiledRule>>) -> CompiledWafConfig {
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
        anomaly_threshold: 10,
        mode: WafMode::Block,
        performance_tier: PerformanceTier::Comprehensive,
        exclusions: HashSet::new(),
        inclusions: HashSet::new(),
        path_whitelist: Vec::new(),
        enabled_categories: categories,
        applied_preset: None,
    }
}

fn bench_clean_request(c: &mut Criterion) {
    let sqli_rules = create_sqli_rules();
    let xss_rules = create_xss_rules();
    let pm_rules = create_pm_rules();

    let mut all_rules = sqli_rules;
    all_rules.extend(xss_rules);
    all_rules.extend(pm_rules);

    let config = create_test_config(all_rules);

    let headers = vec![
        ("Host".to_string(), "example.com".to_string()),
        ("User-Agent".to_string(), "Mozilla/5.0".to_string()),
    ];

    c.bench_function("clean_request_no_match", |b| {
        b.iter(|| {
            let mut ctx = create_test_context("/api/users?page=1&limit=20", &headers);
            black_box(WafEngine::evaluate_phase1(&config, &mut ctx))
        })
    });
}

fn bench_sqli_attack(c: &mut Criterion) {
    let config = create_test_config(create_sqli_rules());

    let headers = vec![
        ("Host".to_string(), "example.com".to_string()),
    ];

    c.bench_function("sqli_attack_blocked", |b| {
        b.iter(|| {
            let mut ctx = create_test_context("/api/users?id=1%20UNION%20SELECT%20*%20FROM%20passwords", &headers);
            black_box(WafEngine::evaluate_phase1(&config, &mut ctx))
        })
    });
}

fn bench_xss_attack(c: &mut Criterion) {
    let config = create_test_config(create_xss_rules());

    let headers = vec![
        ("Host".to_string(), "example.com".to_string()),
    ];

    c.bench_function("xss_attack_blocked", |b| {
        b.iter(|| {
            let mut ctx = create_test_context("/search?q=%3Cscript%3Ealert(1)%3C/script%3E", &headers);
            black_box(WafEngine::evaluate_phase1(&config, &mut ctx))
        })
    });
}

fn bench_pattern_match(c: &mut Criterion) {
    let config = create_test_config(create_pm_rules());

    let headers = vec![];

    c.bench_function("pattern_match_sql_keywords", |b| {
        b.iter(|| {
            let mut ctx = create_test_context("/api?q=select%20name%20from%20users", &headers);
            black_box(WafEngine::evaluate_phase1(&config, &mut ctx))
        })
    });
}

fn bench_transformations(c: &mut Criterion) {
    let transforms = vec![
        Transformation::UrlDecode,
        Transformation::Lowercase,
        Transformation::CompressWhitespace,
    ];

    let input = "SELECT%20%20%20*%20%20FROM%20%20USERS";

    c.bench_function("transformation_chain", |b| {
        b.iter(|| {
            black_box(apply_transformations(input, &transforms))
        })
    });
}

fn bench_many_rules(c: &mut Criterion) {
    // Create 100 rules to simulate real CRS load
    let mut rules = Vec::new();
    for i in 0..100 {
        rules.push(Arc::new(CompiledRule {
            id: format!("9420{:02}", i),
            phase: 1,
            variables: vec![WafVariable::Args],
            operator: WafOperator::Regex(Regex::new(&format!(r"pattern{}", i)).unwrap()),
            operator_negated: false,
            transformations: vec![Transformation::Lowercase],
            action: RuleAction::Score,
            severity: Severity::Warning,
            score_delta: 1,
            category: "test".to_string(),
            paranoia_level: 1,
            msg: "Test rule".to_string(),
            tags: vec![],
            chain_next: None,
            stored_performance_tier: None,
            excluded_variables: vec![],
        }));
    }

    let config = create_test_config(rules);
    let headers = vec![];

    c.bench_function("100_rules_no_match", |b| {
        b.iter(|| {
            let mut ctx = create_test_context("/api?q=normal+request", &headers);
            black_box(WafEngine::evaluate_phase1(&config, &mut ctx))
        })
    });
}

fn bench_variable_extraction(c: &mut Criterion) {
    let headers = vec![
        ("Host".to_string(), "example.com".to_string()),
        ("User-Agent".to_string(), "Mozilla/5.0 (Windows NT 10.0; Win64; x64)".to_string()),
        ("Accept".to_string(), "text/html,application/xhtml+xml".to_string()),
        ("Accept-Language".to_string(), "en-US,en;q=0.9".to_string()),
        ("Cookie".to_string(), "session=abc123; user=test".to_string()),
    ];

    let ctx = create_test_context("/api/search?q=test&page=1&sort=name&order=asc", &headers);

    c.bench_function("extract_args", |b| {
        b.iter(|| {
            black_box(ctx.get_variable(&WafVariable::Args))
        })
    });

    c.bench_function("extract_headers", |b| {
        b.iter(|| {
            black_box(ctx.get_variable(&WafVariable::RequestHeaders))
        })
    });

    c.bench_function("extract_cookies", |b| {
        b.iter(|| {
            black_box(ctx.get_variable(&WafVariable::RequestCookies))
        })
    });
}

fn bench_cache_operations(c: &mut Criterion) {
    let cache = WafResultCache::new();

    // Pre-populate cache with some entries
    for i in 0..100 {
        let sig = WafResultCache::compute_signature(
            "tenant1",
            "GET",
            &format!("/api/endpoint{}", i),
            Some("param=value"),
                &[],
                "192.0.2.1",
                5,
            None,
            0, // generation
        );
        cache.put(sig, fh_client::waf::WafResult::Allow, 0);
    }

    // Benchmark cache hit
    let sig = WafResultCache::compute_signature(
        "tenant1",
        "GET",
        "/api/endpoint50",
        Some("param=value"),
                &[],
                "192.0.2.1",
                5,
        None,
        0, // generation
    );

    c.bench_function("cache_hit", |b| {
        b.iter(|| {
            black_box(cache.get(sig))
        })
    });

    // Benchmark cache miss (signature computation + lookup)
    c.bench_function("cache_miss_lookup", |b| {
        b.iter(|| {
            let sig = WafResultCache::compute_signature(
                "tenant1",
                "GET",
                "/api/nonexistent",
                Some("q=some_value"),
                &[],
                "192.0.2.1",
                5,
                None,
                0, // generation
            );
            black_box(cache.get(sig))
        })
    });

    // Benchmark signature computation only
    c.bench_function("cache_signature_compute", |b| {
        b.iter(|| {
            black_box(WafResultCache::compute_signature(
                "tenant1",
                "GET",
                "/api/users/profile",
                Some("id=12345&format=json"),
                &[],
                "192.0.2.1",
                5,
                None,
                0, // generation
            ))
        })
    });
}

criterion_group!(
    benches,
    bench_clean_request,
    bench_sqli_attack,
    bench_xss_attack,
    bench_pattern_match,
    bench_transformations,
    bench_many_rules,
    bench_variable_extraction,
    bench_cache_operations,
);

criterion_main!(benches);
