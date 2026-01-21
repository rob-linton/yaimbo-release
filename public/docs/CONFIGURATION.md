<p align="center">
  <img src="../assets/logo/yaimbo-logo.svg" alt="Yaimbo" width="80" height="80">
</p>

# Yaimbo Configuration Guide

This guide covers advanced configuration options for Yaimbo.

## Table of Contents

- [Environment Variables](#environment-variables)
- [Load Balancer Settings](#load-balancer-settings)
- [WAF Configuration](#waf-configuration)
- [DoS Protection](#dos-protection)
- [TLS/SSL Setup](#tlsssl-setup)
- [Multi-Instance Deployment](#multi-instance-deployment)

---

## Environment Variables

### Container Environment

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `REDIS_PASSWORD` | Yes | - | Redis authentication password |
| `RUST_LOG` | No | `info` | Log level for the proxy |

### Log Levels

| Level | Description |
|-------|-------------|
| `error` | Only errors |
| `warn` | Errors and warnings |
| `info` | Normal operation (recommended) |
| `debug` | Detailed debugging |
| `trace` | Very verbose (performance impact) |

---

## Load Balancer Settings

Configure via the admin dashboard or API. These settings control how traffic is distributed to backends.

### Per-Tenant Configuration

| Setting | Default | Description |
|---------|---------|-------------|
| `dead_upstream_cooldown` | 30 | Seconds before retrying dead upstream |
| `failures_until_dead` | 3 | Consecutive failures to mark dead |
| `health_check_timeout` | 5 | Health check timeout in seconds |
| `max_retries` | 1 | Retry attempts per request |
| `max_body_size` | 10485760 | Max request body (10MB) |

### Example API Call

```bash
curl -X PUT http://localhost/_admin/api/tenants/default/config \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "dead_upstream_cooldown": "60",
    "failures_until_dead": "5"
  }'
```

---

## WAF Configuration

Yaimbo includes OWASP Core Rule Set (CRS) support.

### Paranoia Levels

| Level | Description | False Positives |
|-------|-------------|-----------------|
| 1 | Basic protection | Low |
| 2 | Standard protection (default) | Medium |
| 3 | Increased protection | Higher |
| 4 | Maximum protection | Highest |

### Performance Tiers

| Tier | Description | Rules | Best For |
|------|-------------|-------|----------|
| `essential` | Fast pattern matching (@pm, @ipMatch) | ~30 rules | Static sites, CDNs, high-RPS APIs |
| `balanced` | Standard regex protection (default) | ~390 rules | Most web apps, e-commerce |
| `comprehensive` | Full CRS with libinjection | ~505 rules | Banking, healthcare, PCI compliance |

> **Note:** Most OWASP CRS rules use regex which has higher computational cost, placing them in the balanced tier. Only rules using fast operators like Aho-Corasick pattern matching (@pm) qualify for essential.

### WAF Modes

| Mode | Description |
|------|-------------|
| `off` | WAF disabled |
| `warn` | Log but don't block |
| `block` | Block matching requests (403) |

---

## DoS Protection

Rate limiting and automatic IP blocking.

### Configuration Options

| Setting | Default | Description |
|---------|---------|-------------|
| `ip_burst_limit` | 100 | Max requests/second per IP |
| `ip_sustained_limit` | 1000 | Max requests/minute per IP |
| `tenant_limit` | 10000 | Max total RPS for tenant |
| `auto_block_threshold` | 5 | Violations before auto-block |
| `auto_block_duration_secs` | 3600 | Block duration (1 hour) |

### DoS Modes

| Mode | Description |
|------|-------------|
| `off` | Protection disabled |
| `warn` | Log only |
| `throttle` | Delay excess requests |
| `block` | Block excess requests (429) |

---

## TLS/SSL Setup

### Automatic (ACME/Let's Encrypt)

1. Add domain in admin dashboard
2. Verify DNS ownership
3. Enable ACME mode
4. Certificate issued automatically

### Custom Certificate

Upload PEM-encoded certificate and key via API:

```bash
curl -X POST http://localhost/_admin/api/domains/example.com/tls/upload \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "cert": "-----BEGIN CERTIFICATE-----\n...",
    "key": "-----BEGIN PRIVATE KEY-----\n...",
    "chain": "-----BEGIN CERTIFICATE-----\n..."
  }'
```

---

## Multi-Instance Deployment

### Horizontal Scaling

Deploy multiple proxy instances behind a load balancer:

```yaml
services:
  proxy-1:
    image: yaimbo/proxy:latest
    environment:
      - REDIS_URL=redis://:${REDIS_PASSWORD}@redis:6379

  proxy-2:
    image: yaimbo/proxy:latest
    environment:
      - REDIS_URL=redis://:${REDIS_PASSWORD}@redis:6379

  haproxy:
    image: haproxy:2.8
    ports:
      - "80:80"
      - "443:443"
    # Configure to balance between proxy-1 and proxy-2
```

### Metrics Aggregation

Multi-instance metrics are automatically aggregated:
- Counters use atomic `INCRBY` (auto-aggregates)
- Gauges are per-instance with 30s TTL
- Admin dashboard shows combined totals

---

## Redis Connection

### Connection String Format

```
redis://[:password@]host[:port][/database]
```

Examples:
```
redis://127.0.0.1:6379           # Local, no auth
redis://:mypassword@redis:6379   # With password
redis://:pass@redis:6379/0       # With database
```

### Redis Requirements

- Redis 6.0+ recommended
- Persistence enabled (AOF or RDB)
- 100MB+ memory depending on tenant count

---

## Monitoring

### Health Endpoints

| Endpoint | Description |
|----------|-------------|
| `/health` | Proxy health check |
| `/_admin/api/status` | Admin API status |

### Prometheus Metrics

Metrics are available via the admin API:

```bash
curl http://localhost/_admin/api/metrics/global \
  -H "Authorization: Bearer $TOKEN"
```

---

## Backup and Restore

### Redis Backup

```bash
# Trigger RDB snapshot
docker exec yaimbo redis-cli -a $REDIS_PASSWORD BGSAVE

# Copy backup
docker cp yaimbo:/data/dump.rdb ./backup/
```

### CRS Rules Backup

```bash
# Export via API
curl http://localhost/_admin/api/crs/backup \
  -H "Authorization: Bearer $TOKEN" \
  -o crs-backup.json
```
