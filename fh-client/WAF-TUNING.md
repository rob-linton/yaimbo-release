# WAF False Positive Tuning Guide

This guide helps you tune your OWASP CRS WAF configuration to minimize false positives while maintaining strong security protection.

## Understanding False Positives

A **false positive** occurs when the WAF blocks or warns on legitimate traffic. Common causes:

1. **Application-specific patterns**: Your app may use syntax that resembles attack patterns
2. **User-generated content**: Rich text editors, code snippets, or technical discussions
3. **API payloads**: GraphQL queries, SQL-like filter syntax, or complex JSON structures
4. **Overly aggressive settings**: High paranoia level or low anomaly threshold

## Quick Start: Recommended Settings

For most applications, start with these settings:

| Setting | Recommended Value | Notes |
|---------|-------------------|-------|
| **Mode** | Warn | Start in warn mode to observe without blocking |
| **Performance Tier** | Standard | Good balance of protection and performance |
| **Paranoia Level** | PL1 | Lowest false positive rate |
| **Anomaly Threshold** | 5 | Default, blocks only high-confidence attacks |

## Step-by-Step Tuning Process

### Step 1: Start in Warn Mode

1. Navigate to **OWASP Rules** in the admin dashboard
2. Set **Mode** to **Warn**
3. Enable the WAF and let it run for 24-48 hours
4. Review the **Recent Blocks** panel to identify false positives

### Step 2: Identify Problematic Rules

In the Recent Blocks panel, look for patterns:

- **Same rule triggering repeatedly**: Likely a false positive for your application
- **Legitimate paths being flagged**: May need path whitelisting
- **Specific user inputs**: May need rule exclusion

Click on any block to view rule details and see common false positive scenarios.

### Step 3: Apply Targeted Fixes

For each false positive, choose the appropriate fix:

#### Option A: Path Whitelist (Recommended for webhooks/APIs)

Use when specific paths should bypass WAF entirely:

```
Path: /api/webhooks/*
Path: /api/internal/*
Path: /.well-known/*
```

Best for:
- Webhook endpoints receiving external payloads
- Internal APIs not exposed to users
- Health check endpoints

#### Option B: Disable Specific Rule

Use when a single rule causes false positives across your application:

1. Find the rule in the **Recent Blocks** or expand the category
2. Toggle the rule OFF
3. The rule will be added to your exclusions list

Common rules to disable by application type:

| Application Type | Often Disabled Rules | Reason |
|-----------------|---------------------|--------|
| **CMS/Blog** | 941100, 941110 | Rich text with HTML tags |
| **Code Editor** | 942100, 942200 | SQL-like syntax in code |
| **GraphQL** | 942100, 942180 | Query structure resembles SQL |
| **Search API** | 942100, 941100 | Filter syntax triggers SQLi/XSS |

#### Option C: Use Application Preset

Apply a pre-configured preset for common platforms:

1. Go to **Application Presets** section
2. Select your platform (WordPress, Node.js, Django, etc.)
3. Click to apply

Presets automatically:
- Set appropriate performance tier
- Disable known false-positive rules for that platform
- Add recommended path whitelists

### Step 4: Test Your Configuration

Use the **Test WAF** button to verify your tuning:

1. Click **Test WAF** in the configuration card
2. Enter a sample request that was previously blocked
3. Verify it now passes (or only warns)

Example test payloads:

```
# Test SQL injection detection
Query String: id=1' OR '1'='1

# Test XSS detection
Query String: name=<script>alert(1)</script>

# Test legitimate content that was false positive
Body: {"filter": "status = 'active' AND created > '2024-01-01'"}
```

### Step 5: Switch to Block Mode

Once you've tuned your configuration:

1. Set **Mode** to **Block**
2. Monitor the **Recent Blocks** panel for the first 24 hours
3. Adjust if new false positives appear

## Performance Tier Selection

### High Performance (Essential)
- ~100 rules, 50k+ RPS
- Basic protection using pattern matching only
- **Best for**: Static sites, CDN-cached content, very high-traffic APIs
- **Limitation**: No libinjection, may miss sophisticated SQLi/XSS

### Standard (Balanced)
- ~300 rules, 25k+ RPS
- Includes regex patterns for comprehensive detection
- **Best for**: Most web applications, e-commerce, SaaS
- **Good balance** of security and performance

### Maximum Security (Comprehensive)
- ~500+ rules, 10k+ RPS
- Full libinjection, character anomaly detection
- **Best for**: Banking, healthcare, PCI compliance, high-value targets
- **May require more tuning** due to stricter rules

## Paranoia Level Guide

| Level | Description | False Positive Risk |
|-------|-------------|-------------------|
| **PL1** | Standard rules, high confidence | Low |
| **PL2** | Additional patterns, moderate confidence | Moderate |
| **PL3** | Aggressive detection, some edge cases | High |
| **PL4** | Maximum paranoia, many edge cases | Very High |

**Recommendation**: Start at PL1, only increase if you need stronger protection and are willing to do more tuning.

## Anomaly Threshold Tuning

The anomaly threshold determines how many rule matches are needed to block a request:

| Threshold | Behavior | Use Case |
|-----------|----------|----------|
| 5 (default) | Block after 1-2 critical rules | Balanced protection |
| 10 | Block after 2-3 rule matches | Fewer false positives |
| 25 | Block only obvious attacks | High tolerance for edge cases |
| 50+ | Block only severe multi-rule attacks | Very permissive |

Each rule adds a score based on severity:
- **Critical**: +5 points
- **Error**: +4 points
- **Warning**: +3 points
- **Notice**: +2 points

## Common False Positive Patterns

### SQL Injection Rules (942xxx)

**Symptom**: Legitimate queries with SQL-like syntax blocked

**Common triggers**:
- GraphQL field selections: `{ users { id name } }`
- Filter APIs: `?filter=status='active'`
- Search queries: `?q=John's Restaurant`

**Solutions**:
1. Whitelist the specific API path
2. Disable rules 942100, 942180 for GraphQL apps
3. Use the **REST API** or **GraphQL** preset

### XSS Rules (941xxx)

**Symptom**: Rich text content blocked

**Common triggers**:
- HTML in CMS content: `<p><strong>Hello</strong></p>`
- Markdown editors: `[link](javascript:...)`
- Code snippets: `<script>console.log('test')</script>`

**Solutions**:
1. Whitelist content submission endpoints
2. Disable rules 941100, 941110, 941120 for CMS apps
3. Use the **WordPress** or **CMS** preset

### Remote Code Execution Rules (932xxx)

**Symptom**: Command-like strings in user input blocked

**Common triggers**:
- File paths: `/var/log/app.log`
- Shell commands in documentation: `npm install express`
- CI/CD webhook payloads

**Solutions**:
1. Whitelist webhook endpoints
2. Disable specific RCE rules for documentation sites

## Category Reference

| Category | Rule Range | What it Detects |
|----------|-----------|-----------------|
| **SQLi** | 942xxx | SQL injection attacks |
| **XSS** | 941xxx | Cross-site scripting |
| **RCE** | 932xxx | Remote code execution, command injection |
| **LFI** | 930xxx | Local file inclusion, path traversal |
| **RFI** | 931xxx | Remote file inclusion |
| **PHP** | 933xxx | PHP-specific attacks |
| **Java** | 944xxx | Java/Log4j attacks |
| **Protocol** | 920xxx, 921xxx | HTTP protocol violations |

## Monitoring & Ongoing Tuning

After initial tuning, maintain your WAF configuration:

1. **Weekly Review**: Check Recent Blocks for new false positives
2. **After Deployments**: New features may trigger rules
3. **Log Analysis**: Use the metrics dashboard to track block trends
4. **Rule Updates**: When CRS is updated, review changelog for new rules

## Getting Help

- **Rule Details**: Click any rule to see description and common false positives
- **Test Feature**: Use Test WAF to verify changes before going to block mode
- **Presets**: Start with an application preset and customize from there
- **Support**: Check CRS documentation at https://coreruleset.org/docs/
