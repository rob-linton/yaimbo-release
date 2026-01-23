# OWASP CRS Quick Reference

Essential concepts for WAF configuration and tuning.

## Anomaly Scoring

Requests accumulate scores from matched rules. When total exceeds the threshold, request is blocked.

| Severity | Score | Examples |
|----------|-------|----------|
| Critical | 5 | SQL injection, Remote code execution |
| Error | 4 | Cross-site scripting, Path traversal |
| Warning | 3 | Protocol violations, Information disclosure |
| Notice | 2 | Minor anomalies |

**How it works:** Multiple low-severity matches can trigger a block. A request matching 2 warning rules (score 3 each) at threshold 5 would be blocked (total score 6).

## WAF Phases

| Phase | Inspects | Default | Performance Impact |
|-------|----------|---------|-------------------|
| 1 | Request headers | Enabled | Minimal |
| 2 | Request body | Enabled | Low |
| 3 | Response headers | Disabled | Low |
| 4 | Response body | Disabled | ~24% throughput reduction |

**Recommendation:** Keep phases 1-2 enabled. Only enable phase 3-4 if you need outbound data leakage detection and can accept the performance cost.

## Performance Tiers

| Tier | Rules | Use Case |
|------|-------|----------|
| Essential | ~150 | High-traffic sites needing minimal latency |
| Balanced | ~500 | Default recommendation for most sites |
| Comprehensive | ~1500 | Maximum protection, higher latency |

## Key Insights

- **Paranoia level 1-2** suitable for most production sites
- **Paranoia level 3-4** for high-security environments (expect more false positives)
- **Essential tier** catches ~90% of attacks with minimal false positives
- When tuning, prefer **rule exclusions** over lowering the threshold
- Use **path whitelists** for known-safe endpoints (webhooks, health checks)
