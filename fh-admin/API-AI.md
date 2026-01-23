# Yaimbo API Reference - WAF & Security Endpoints

This document contains the API endpoints relevant to WAF configuration and security tuning.

## Metrics (Security Summary)

### GET /api/tenants/:id/metrics/bot-summary

Get bot protection metrics.

**Response:**
```json
{
  "total_blocked": 5000,
  "categories": {"scrapers": 2500, "spam_bots": 1500},
  "top_ips": [{"ip": "1.2.3.4", "count": 500}],
  "top_paths": [{"path": "/wp-admin", "count": 1000}]
}
```

### GET /api/tenants/:id/metrics/crs-summary

Get WAF metrics.

**Response:**
```json
{
  "total_blocked": 1000,
  "total_warned": 500,
  "categories": {"sqli": 300, "xss": 200, "rce": 100},
  "top_rules": [{"rule_id": "942100", "count": 150}],
  "top_ips": [{"ip": "5.6.7.8", "count": 100}]
}
```

### GET /api/tenants/:id/metrics/dos-summary

Get DoS protection metrics.

**Response:**
```json
{
  "total_blocked": 10000,
  "total_throttled": 5000,
  "top_offenders": [{"ip": "9.10.11.12", "count": 5000}]
}
```

---

## IP Blocking

### GET /api/tenants/:id/connections/blocked

Get session-blocked IPs.

### POST /api/tenants/:id/connections/:ip/block

Block IP (session-based).

**Request:** `{"reason": "Suspicious activity"}`

### DELETE /api/tenants/:id/connections/:ip/block

Unblock IP.

### GET /api/tenants/:id/blocks/permanent

Get permanently blocked IPs.

### POST /api/tenants/:id/blocks/permanent

Add permanent IP block.

**Request:** `{"ip": "9.10.11.12", "note": "Repeated abuse"}`

### DELETE /api/tenants/:id/blocks/permanent/:ip

Remove permanent block.

---

## Global Whitelist

Whitelisted IPs/CIDRs bypass ALL blocking (IP blocklist, bot protection, DoS, WAF).

### GET /api/tenants/:id/whitelist

Get global whitelist.

### POST /api/tenants/:id/whitelist

Add whitelist entry.

**Request:** `{"type": "ip", "value": "203.0.113.50", "note": "Partner API"}`

**Values for type:** `ip`, `cidr`

### DELETE /api/tenants/:id/whitelist/:entry

Remove whitelist entry. Entry is URI-encoded (e.g., `ip%3A192.168.1.100`)

### PUT /api/tenants/:id/whitelist/:entry

Update whitelist entry metadata.

**Request:** `{"note": "Updated description"}`

---

## Bot Protection

### GET /api/bot-signatures

Get all bot signature categories.

### GET /api/tenants/:id/bot-protection

Get tenant bot protection config.

**Response:**
```json
{
  "enabled_categories": ["scrapers", "spam_bots"],
  "whitelist": [{"entry": "path:/health", "type": "path"}],
  "auto_block_config": {
    "mode": "block",
    "threshold": 25,
    "duration_hours": 24,
    "reset_mode": "daily"
  }
}
```

### PUT /api/tenants/:id/bot-protection/categories

Update all enabled categories.

**Request:** `{"categories": ["scrapers", "spam_bots", "vulnerability_scanners"]}`

### PUT /api/tenants/:id/bot-protection/categories/:cat

Toggle single category.

**Request:** `{"enabled": true}`

### POST /api/tenants/:id/bot-protection/whitelist

Add path/UA whitelist entry.

**Request:** `{"entry": "path:/api/health"}` (Format: `path:/pattern` or `ua:User-Agent/*`)

### DELETE /api/tenants/:id/bot-protection/whitelist/:entry

Remove whitelist entry.

### GET /api/tenants/:id/bot-protection/recent-blocks

Get recent bot blocks.

### GET /api/tenants/:id/bot-protection/auto-block

Get auto-block escalation config.

### PUT /api/tenants/:id/bot-protection/auto-block

Update auto-block config.

**Request:**
```json
{
  "mode": "block",
  "threshold": 30,
  "duration_hours": 48,
  "reset_mode": "rolling"
}
```

**Values for mode:** `off`, `warn`, `block`
**Values for reset_mode:** `daily`, `rolling`

### POST /api/tenants/:id/bot-protection/auto-block/reset-counts

Reset bot block counts.

---

## OWASP CRS / WAF (Global)

Super-admin endpoints for managing the CRS rule database.

### GET /api/crs/releases

List available CRS versions from GitHub.

### GET /api/crs/settings

Get CRS database settings (version, loaded_at, rule_count).

### GET /api/crs/status

Get CRS loading status.

**Values:** `not_configured`, `downloading`, `loading`, `ready`, `error`

### GET /api/crs/presets

List application presets.

**Response:**
```json
{
  "presets": [{
    "id": "wordpress",
    "name": "WordPress",
    "description": "Optimized for WordPress sites",
    "exclusions": ["942100", "942200"],
    "categories": ["sqli", "xss"]
  }]
}
```

### GET /api/crs/performance-stats

Get rule counts by performance tier.

**Response:** `{"essential": 150, "balanced": 500, "comprehensive": 1500}`

---

## OWASP CRS / WAF (Per-Tenant)

### GET /api/tenants/:id/crs

Get tenant CRS configuration.

**Response:**
```json
{
  "enabled": true,
  "mode": "block",
  "paranoia_level": 2,
  "anomaly_threshold": 5,
  "enabled_phases": ["1", "2"],
  "performance_tier": "balanced",
  "preset": "wordpress",
  "categories": ["sqli", "xss", "rce"],
  "exclusions": ["942100"],
  "inclusions": [],
  "whitelist": ["/health", "/api/webhook"]
}
```

### PUT /api/tenants/:id/crs

Update CRS configuration.

**Request:**
```json
{
  "enabled": true,
  "mode": "block",
  "paranoia_level": 2,
  "anomaly_threshold": 8,
  "performance_tier": "balanced",
  "enabled_phases": ["1", "2", "3", "4"]
}
```

**Values for mode:** `off`, `warn`, `block`
**Values for paranoia_level:** `1`, `2`, `3`, `4`
**Values for performance_tier:** `essential`, `balanced`, `comprehensive`
**Values for enabled_phases:** Array of `"1"`, `"2"`, `"3"`, `"4"` (default: `["1", "2"]`)

#### WAF Phases

| Phase | Description | Default | Performance Impact |
|-------|-------------|---------|-------------------|
| 1 | Request headers inspection | Enabled | Minimal |
| 2 | Request body inspection | Enabled | Low |
| 3 | Response headers inspection | Disabled | Low |
| 4 | Response body inspection | Disabled | ~24% throughput reduction |

### PUT /api/tenants/:id/crs/categories/:cat

Toggle WAF category.

**Request:** `{"enabled": true}`

### GET /api/tenants/:id/crs/categories/:cat/rules

List rules in category with exclusion/inclusion status.

### PUT /api/tenants/:id/crs/categories/:cat/rules

Bulk update rules in category.

**Request:** `{"rules": [{"id": "942100", "excluded": true}]}`

### POST /api/tenants/:id/crs/categories/:cat/reset

Reset category to tier defaults.

### POST /api/tenants/:id/crs/exclusions

Add rule exclusion.

**Request:** `{"rule_id": "942100", "note": "False positive on /api"}`

### DELETE /api/tenants/:id/crs/exclusions/:rule

Remove rule exclusion.

### POST /api/tenants/:id/crs/inclusions

Add rule inclusion (force enable).

**Request:** `{"rule_id": "942100"}`

### DELETE /api/tenants/:id/crs/inclusions/:rule

Remove rule inclusion.

### POST /api/tenants/:id/crs/whitelist

Add path whitelist (skip WAF).

**Request:** `{"path": "/health", "note": "Health check endpoint"}`

### DELETE /api/tenants/:id/crs/whitelist/:path

Remove path whitelist.

### GET /api/tenants/:id/crs/recent-blocks

Get recent WAF blocks.

**Response:**
```json
{
  "blocks": [{
    "timestamp": 1704153600,
    "ip": "1.2.3.4",
    "rule_id": "942100",
    "rule_message": "SQL Injection Attack Detected",
    "path": "/api/users",
    "method": "POST",
    "score": 8
  }]
}
```

### POST /api/tenants/:id/crs/preset

Apply application preset.

**Request:** `{"preset_id": "wordpress"}`

**Response:**
```json
{
  "applied": true,
  "preset_id": "wordpress",
  "exclusions_added": 25,
  "categories_enabled": ["sqli", "xss"]
}
```

### DELETE /api/tenants/:id/crs/preset

Clear applied preset.

### POST /api/tenants/:id/crs/test

Test WAF rules against sample request.

**Request:**
```json
{
  "method": "POST",
  "path": "/api/users",
  "query_string": "id=1 OR 1=1",
  "headers": {"Content-Type": "application/json"},
  "body": "{\"name\": \"<script>alert(1)</script>\"}"
}
```

**Response:**
```json
{
  "would_block": true,
  "total_score": 15,
  "threshold": 5,
  "matched_rules": [{
    "rule_id": "942100",
    "message": "SQL Injection Attack Detected",
    "score": 8,
    "matched_data": "1 OR 1=1"
  }]
}
```

### GET /api/tenants/:id/crs/auto-block

Get auto-block escalation config.

### PUT /api/tenants/:id/crs/auto-block

Update auto-block config.

**Request:**
```json
{
  "mode": "block",
  "threshold": 10,
  "duration_hours": 48,
  "reset_mode": "rolling"
}
```

### POST /api/tenants/:id/crs/auto-block/reset

Reset CRS block counts.

---

## DoS Protection

### GET /api/tenants/:id/dos

Get DoS protection configuration.

**Response:**
```json
{
  "enabled": true,
  "mode": "block",
  "ip_burst_limit": 100,
  "ip_sustained_limit": 1000,
  "tenant_limit": 10000,
  "adaptive_enabled": true,
  "slowloris_enabled": true,
  "ddos_detection_enabled": true,
  "auto_block_threshold": 5,
  "auto_block_duration_secs": 3600
}
```

### PUT /api/tenants/:id/dos

Update DoS protection config.

**Request:**
```json
{
  "enabled": true,
  "mode": "block",
  "ip_burst_limit": 150,
  "ip_sustained_limit": 2000,
  "auto_block_threshold": 10
}
```

**Values for mode:** `off`, `warn`, `throttle`, `block`

### GET /api/tenants/:id/dos/status

Get real-time attack status.

**Response:**
```json
{
  "under_attack": false,
  "active_blocks": 5,
  "recent_attacks": [{
    "type": "http_flood",
    "severity": "medium",
    "started_at": 1704150000,
    "ended_at": 1704153600,
    "source_ips": ["1.2.3.4", "5.6.7.8"]
  }]
}
```

### GET /api/tenants/:id/dos/blocks

Get currently blocked IPs.

### POST /api/tenants/:id/dos/blocks

Manually block IP.

**Request:** `{"ip": "9.10.11.12", "note": "Suspected attacker"}`

### DELETE /api/tenants/:id/dos/blocks/:ip

Unblock IP.

### POST /api/tenants/:id/dos/reset-counters

Reset rate limit counters.

### GET /api/tenants/:id/dos/attacks

Get attack history.

---

## Trust System

The Trust System provides adaptive WAF threshold management based on IP behavior.

### Trust Levels

| Level | Name | Threshold Adjustment | Description |
|-------|------|---------------------|-------------|
| 0 | Unknown | +3 (stricter) | New IP, no history |
| 1 | Establishing | 0 (normal) | Building trust |
| 2 | Trusted | +5 (relaxed) | Clean history |
| 3 | Suspect | -2 (strict) | Recent violations |
| 4 | Malicious | instant block | Confirmed attacker |

### GET /api/tenants/:id/trust

Get trust system configuration and statistics.

**Response:**
```json
{
  "config": {
    "enabled": true,
    "level_0_adjustment": 3,
    "level_1_adjustment": 0,
    "level_2_adjustment": 5,
    "level_3_adjustment": -2,
    "promote_threshold": 100,
    "recovery_cooldown_secs": 1800,
    "behavioral_enabled": true,
    "cross_system_enabled": true
  },
  "stats": {
    "total_profiles": 1234,
    "unknown_count": 500,
    "establishing_count": 400,
    "trusted_count": 300,
    "suspect_count": 30,
    "malicious_count": 4
  }
}
```

### PUT /api/tenants/:id/trust

Update trust system configuration.

**Request:**
```json
{
  "enabled": true,
  "level_0_adjustment": 3,
  "level_2_adjustment": 5,
  "promote_threshold": 100,
  "recovery_cooldown_secs": 1800,
  "behavioral_enabled": true,
  "cross_system_enabled": true
}
```

### GET /api/tenants/:id/trust/stats

Get trust level distribution statistics only.

### GET /api/tenants/:id/trust/events

Get recent trust level change events.

**Query Parameters:** `limit` (default: 50, max: 100)

### GET /api/tenants/:id/trust/lookup/:ip

Lookup trust profile for a specific IP address.

**Response:**
```json
{
  "found": true,
  "ip": "192.168.1.xxx",
  "trust_level": 2,
  "trust_level_name": "Trusted",
  "clean_requests": 1234,
  "warned_requests": 5,
  "blocked_requests": 0,
  "last_violation": 0,
  "last_request": 1704153600,
  "behavioral_adjustment": 6
}
```

### POST /api/tenants/:id/trust/reset/:ip

Reset an IP's trust profile to Unknown (level 0). **Auth:** Super-Admin

### POST /api/tenants/:id/trust/set-level/:ip

Manually set an IP's trust level. **Auth:** Super-Admin

**Request:** `{"level": 2}`

**Values for level:** `0` (Unknown), `1` (Establishing), `2` (Trusted), `3` (Suspect), `4` (Malicious)
