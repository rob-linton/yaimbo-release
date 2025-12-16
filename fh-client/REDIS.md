# Redis Data Model

This document describes the complete Redis data model used by fh-client for configuration, routing, and metrics.

---

## Table of Contents

1. [Naming Conventions](#naming-conventions)
2. [Configuration Data Model](#configuration-data-model)
   - [Tenant Registry](#tenant-registry)
   - [Tenant Configuration](#tenant-configuration)
   - [Routes](#routes)
   - [Pub/Sub Channels](#pubsub-channels)
3. [Metrics Data Model](#metrics-data-model)
   - [Per-Tenant Metrics](#per-tenant-metrics)
   - [Global Metrics](#global-metrics)
   - [Time-Series Metrics](#time-series-metrics)
   - [Error Tracking](#error-tracking)
4. [Key Reference](#key-reference)
5. [Operations Guide](#operations-guide)

---

## Naming Conventions

### Key Prefix

All fh-client keys use the `fh:` prefix to namespace them within Redis.

### Tenant-Scoped Keys

Tenant-specific data follows the pattern:

```
fh:tenant:{tenant_id}:{category}:{subcategory}
```

**Components:**
- `fh:` - Global namespace prefix
- `tenant:{tenant_id}:` - Tenant isolation scope
- `{category}:` - Data category (routes, config, metrics)
- `{subcategory}` - Specific data type

**Examples:**
```
fh:tenant:acme:routes              # Routes for tenant "acme"
fh:tenant:acme:config              # Config overrides for tenant "acme"
fh:tenant:acme:metrics:requests:api-v1  # Request count for route "api-v1"
```

### Global Keys

Data that spans all tenants uses:

```
fh:{category}:{subcategory}
```

**Examples:**
```
fh:tenants                         # Set of all tenant IDs
fh:metrics:total:requests          # Total requests across all tenants
fh:routes:updates                  # Pub/sub channel for route updates
```

### Naming Rules

| Rule | Example | Notes |
|------|---------|-------|
| Lowercase only | `fh:tenant:acme:config` | Never uppercase |
| Colon separators | `fh:tenant:acme:metrics:status:2xx` | Consistent hierarchy |
| No spaces | `api-v1` not `api v1` | Use hyphens for multi-word IDs |
| Alphanumeric tenant IDs | `acme`, `tenant-123` | Avoid special characters |

---

## Configuration Data Model

### Tenant Registry

The tenant registry tracks all known tenants and their enabled status.

#### `fh:tenants` (Set)

Set of all registered tenant IDs.

```
Type: SET
Members: tenant IDs (strings)
```

**Operations:**
```bash
# Add a tenant
redis-cli SADD fh:tenants "acme"

# List all tenants
redis-cli SMEMBERS fh:tenants

# Remove a tenant
redis-cli SREM fh:tenants "acme"

# Check if tenant exists
redis-cli SISMEMBER fh:tenants "acme"
```

#### `fh:tenant:{tenant_id}:enabled` (String)

Controls whether a tenant's routes are loaded.

```
Type: STRING
Values: "true" or "false"
Default: Not set (treated as disabled)
```

**Operations:**
```bash
# Enable a tenant
redis-cli SET fh:tenant:acme:enabled "true"

# Disable a tenant
redis-cli SET fh:tenant:acme:enabled "false"

# Check status
redis-cli GET fh:tenant:acme:enabled
```

---

### Tenant Configuration

#### `fh:tenant:{tenant_id}:config` (Hash)

Per-tenant load balancer configuration overrides. All fields are optional - omit to use config file defaults.

```
Type: HASH
Fields: Configuration key-value pairs
```

**Schema:**

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `dead_upstream_cooldown` | u64 | 30 | Seconds before retrying a dead upstream |
| `failures_until_dead` | u32 | 3 | Consecutive failures before marking upstream dead |
| `health_check_timeout` | u64 | 5 | Health check request timeout in seconds |
| `default_health_check_interval` | u64 | 10 | Default health check interval in seconds |
| `max_retries` | u32 | 1 | Maximum retry attempts per request |
| `max_body_size` | usize | 10485760 | Maximum request body size in bytes (10MB) |

**Precedence:**
```
Redis fh:tenant:{id}:config > config file [loadbalancer] section
```

**Operations:**
```bash
# Set config overrides
redis-cli HSET fh:tenant:acme:config \
  max_body_size 52428800 \
  dead_upstream_cooldown 60

# Get all config
redis-cli HGETALL fh:tenant:acme:config

# Get specific field
redis-cli HGET fh:tenant:acme:config max_body_size

# Remove override (fall back to default)
redis-cli HDEL fh:tenant:acme:config max_body_size

# Delete all config (use all defaults)
redis-cli DEL fh:tenant:acme:config
```

---

### Routes

#### `fh:tenant:{tenant_id}:routes` (Hash)

Routes define how requests are matched and proxied to upstreams.

```
Type: HASH
Fields: route_id -> JSON route definition
```

**Route JSON Schema:**

```json
{
  "host": "api.example.com",
  "path_prefix": "/v1",
  "upstreams": [
    {"url": "http://backend1:8080", "weight": 1},
    {"url": "http://backend2:8080", "weight": 2}
  ],
  "health_check_path": "/health",
  "health_check_interval": 10,
  "priority": 100,
  "enabled": true
}
```

**Fields:**

| Field | Type | Required | Default | Description |
|-------|------|----------|---------|-------------|
| `host` | string | Yes | - | Host pattern: exact, `*.example.com`, or `*` |
| `path_prefix` | string | Yes | - | Path prefix to match |
| `upstreams` | array | No* | - | List of upstream servers |
| `upstream` | string | No* | - | Single upstream (backward compat) |
| `health_check_path` | string | No | null | Health check endpoint path |
| `health_check_interval` | u64 | No | default | Override default interval |
| `priority` | i32 | No | 0 | Higher = matched first |
| `enabled` | bool | No | true | Whether route is active |

*Either `upstreams` or `upstream` must be provided.

**Upstream Object:**

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `url` | string | required | Backend URL (http:// or https://) |
| `weight` | u32 | 1 | Weight for round-robin distribution |

**Host Pattern Matching:**

| Pattern | Example | Matches |
|---------|---------|---------|
| Exact | `api.example.com` | Only `api.example.com` |
| Wildcard | `*.example.com` | `api.example.com`, `www.example.com` |
| Any | `*` | Any host |

**Operations:**
```bash
# Add a route
redis-cli HSET fh:tenant:acme:routes "api-v1" \
  '{"host":"api.acme.com","path_prefix":"/v1","upstream":"http://localhost:3000","priority":100}'

# Add load-balanced route
redis-cli HSET fh:tenant:acme:routes "api-v2" \
  '{"host":"api.acme.com","path_prefix":"/v2","upstreams":[{"url":"http://backend1:8080","weight":1},{"url":"http://backend2:8080","weight":2}],"health_check_path":"/health","priority":200}'

# Get all routes
redis-cli HGETALL fh:tenant:acme:routes

# Get specific route
redis-cli HGET fh:tenant:acme:routes "api-v1"

# Delete a route
redis-cli HDEL fh:tenant:acme:routes "api-v1"

# Delete all routes
redis-cli DEL fh:tenant:acme:routes
```

---

### Pub/Sub Channels

#### `fh:routes:updates` (Channel)

Notifies fh-client instances to reload routes.

```
Type: PUB/SUB Channel
Default channel: fh:routes:updates (configurable via routes_channel)
```

**Message Format:**

```json
{"action": "reload", "tenant_id": "acme"}
{"action": "reload_all"}
```

**Actions:**

| Action | Description |
|--------|-------------|
| `reload` | Reload routes for specific tenant (requires `tenant_id`) |
| `reload_all` | Reload routes for all tenants |

**Operations:**
```bash
# Reload specific tenant
redis-cli PUBLISH fh:routes:updates '{"action":"reload","tenant_id":"acme"}'

# Reload all tenants
redis-cli PUBLISH fh:routes:updates '{"action":"reload_all"}'
```

---

## Metrics Data Model

Metrics use **fire-and-forget semantics** - collection never blocks requests. If Redis is unavailable, metrics are silently dropped.

### Per-Tenant Metrics

All tenant metrics follow the pattern:
```
fh:tenant:{tenant_id}:metrics:{metric_name}
```

#### Counters (Monotonically Increasing)

| Key Pattern | Description |
|-------------|-------------|
| `fh:tenant:{id}:metrics:requests:{route_id}` | Requests per route |
| `fh:tenant:{id}:metrics:status:1xx` | 1xx response count |
| `fh:tenant:{id}:metrics:status:2xx` | 2xx response count |
| `fh:tenant:{id}:metrics:status:3xx` | 3xx response count |
| `fh:tenant:{id}:metrics:status:4xx` | 4xx response count |
| `fh:tenant:{id}:metrics:status:5xx` | 5xx response count |
| `fh:tenant:{id}:metrics:bytes:in` | Total bytes received |
| `fh:tenant:{id}:metrics:bytes:out` | Total bytes sent |
| `fh:tenant:{id}:metrics:method:{METHOD}` | Requests by HTTP method |
| `fh:tenant:{id}:metrics:latency:sum` | Sum of response times (ms) |
| `fh:tenant:{id}:metrics:latency:count` | Request count for averaging |
| `fh:tenant:{id}:metrics:errors:proxy` | Proxy error count (5xx) |

#### Gauges (Current Values)

| Key Pattern | Description |
|-------------|-------------|
| `fh:tenant:{id}:metrics:connections` | Active HTTP connections |
| `fh:tenant:{id}:metrics:websockets` | Active WebSocket connections |

#### Lists

| Key Pattern | Max Size | Description |
|-------------|----------|-------------|
| `fh:tenant:{id}:metrics:errors:recent` | 10 | Recent errors (JSON, LIFO) |

---

### Global Metrics

Global metrics aggregate across all tenants:
```
fh:metrics:total:{metric_name}
```

#### Counters

| Key | Description |
|-----|-------------|
| `fh:metrics:total:requests` | Total requests |
| `fh:metrics:total:errors` | Total errors |
| `fh:metrics:total:status:1xx` | Global 1xx responses |
| `fh:metrics:total:status:2xx` | Global 2xx responses |
| `fh:metrics:total:status:3xx` | Global 3xx responses |
| `fh:metrics:total:status:4xx` | Global 4xx responses |
| `fh:metrics:total:status:5xx` | Global 5xx responses |
| `fh:metrics:total:bytes:in` | Global bytes received |
| `fh:metrics:total:bytes:out` | Global bytes sent |

#### Gauges

| Key | Description |
|-----|-------------|
| `fh:metrics:total:connections` | Total active connections |
| `fh:metrics:total:websockets` | Total active WebSockets |

---

### Time-Series Metrics

Time-series metrics are bucketed by time period with automatic expiration (TTL).

#### Per-Tenant Time-Series

| Key Pattern | TTL | Bucket |
|-------------|-----|--------|
| `fh:tenant:{id}:metrics:ts:req:s:{unix_second}` | 2 min | Per-second requests |
| `fh:tenant:{id}:metrics:ts:req:m:{unix_minute}` | 2 hr | Per-minute requests |
| `fh:tenant:{id}:metrics:ts:req:h:{unix_hour}` | 48 hr | Per-hour requests |
| `fh:tenant:{id}:metrics:ts:err:s:{unix_second}` | 2 min | Per-second errors |
| `fh:tenant:{id}:metrics:ts:err:m:{unix_minute}` | 2 hr | Per-minute errors |
| `fh:tenant:{id}:metrics:ts:err:h:{unix_hour}` | 48 hr | Per-hour errors |

#### Global Time-Series

| Key Pattern | TTL | Bucket |
|-------------|-----|--------|
| `fh:metrics:total:ts:req:s:{unix_second}` | 2 min | Per-second requests |
| `fh:metrics:total:ts:req:m:{unix_minute}` | 2 hr | Per-minute requests |
| `fh:metrics:total:ts:req:h:{unix_hour}` | 48 hr | Per-hour requests |
| `fh:metrics:total:ts:err:s:{unix_second}` | 2 min | Per-second errors |
| `fh:metrics:total:ts:err:m:{unix_minute}` | 2 hr | Per-minute errors |
| `fh:metrics:total:ts:err:h:{unix_hour}` | 48 hr | Per-hour errors |

**Timestamp Calculation:**
```
unix_second = current_unix_timestamp
unix_minute = current_unix_timestamp / 60
unix_hour   = current_unix_timestamp / 3600
```

---

### Error Tracking

#### Recent Errors List

The `errors:recent` list contains the last 10 errors as JSON objects (LIFO order):

```json
{
  "ts": 1702656000,
  "method": "POST",
  "path": "/api/users",
  "host": "api.example.com",
  "status": 502,
  "error": "connection refused",
  "upstream": "http://backend:8080",
  "route_id": "api-v1"
}
```

**Fields:**

| Field | Type | Description |
|-------|------|-------------|
| `ts` | u64 | Unix timestamp |
| `method` | string | HTTP method |
| `path` | string | Request path |
| `host` | string | Request host |
| `status` | u16 | HTTP status code |
| `error` | string | Error message |
| `upstream` | string | Upstream URL that failed |
| `route_id` | string | Route identifier |

---

## Key Reference

### Complete Key Hierarchy

```
fh:
├── tenants                                    # SET: All tenant IDs
├── routes:updates                             # CHANNEL: Route reload notifications
├── metrics:total:
│   ├── requests                               # Counter: Total requests
│   ├── errors                                 # Counter: Total errors
│   ├── connections                            # Gauge: Active connections
│   ├── websockets                             # Gauge: Active WebSockets
│   ├── status:{1xx,2xx,3xx,4xx,5xx}          # Counter: Status codes
│   ├── bytes:{in,out}                         # Counter: Byte counts
│   └── ts:
│       ├── req:{s,m,h}:{timestamp}           # Counter: Request time-series
│       └── err:{s,m,h}:{timestamp}           # Counter: Error time-series
│
└── tenant:{tenant_id}:
    ├── enabled                                # String: "true" or "false"
    ├── config                                 # Hash: LB config overrides
    ├── routes                                 # Hash: Route definitions
    └── metrics:
        ├── requests:{route_id}                # Counter: Per-route requests
        ├── connections                        # Gauge: Active connections
        ├── websockets                         # Gauge: Active WebSockets
        ├── status:{1xx,2xx,3xx,4xx,5xx}      # Counter: Status codes
        ├── bytes:{in,out}                     # Counter: Byte counts
        ├── method:{METHOD}                    # Counter: Per-method counts
        ├── latency:{sum,count}                # Counter: Latency tracking
        ├── errors:
        │   ├── proxy                          # Counter: Error count
        │   └── recent                         # List: Last 10 errors (JSON)
        └── ts:
            ├── req:{s,m,h}:{timestamp}       # Counter: Request time-series
            └── err:{s,m,h}:{timestamp}       # Counter: Error time-series
```

---

## Operations Guide

### Setup a New Tenant

```bash
#!/bin/bash
TENANT_ID="acme"

# 1. Register tenant
redis-cli SADD fh:tenants "$TENANT_ID"

# 2. Enable tenant
redis-cli SET "fh:tenant:$TENANT_ID:enabled" "true"

# 3. Add configuration (optional)
redis-cli HSET "fh:tenant:$TENANT_ID:config" \
  max_body_size 52428800

# 4. Add routes
redis-cli HSET "fh:tenant:$TENANT_ID:routes" "default" \
  '{"host":"*","path_prefix":"/","upstream":"http://localhost:3000","priority":0}'

# 5. Notify proxy to reload
redis-cli PUBLISH fh:routes:updates '{"action":"reload_all"}'
```

### View Tenant Status

```bash
#!/bin/bash
TENANT_ID="acme"

echo "=== Tenant: $TENANT_ID ==="

# Check enabled
echo "Enabled: $(redis-cli GET fh:tenant:$TENANT_ID:enabled)"

# List routes
echo "Routes:"
redis-cli HGETALL "fh:tenant:$TENANT_ID:routes"

# Show config
echo "Config:"
redis-cli HGETALL "fh:tenant:$TENANT_ID:config"
```

### View Metrics

```bash
#!/bin/bash
TENANT_ID="acme"

echo "=== Metrics for $TENANT_ID ==="

# Active connections
echo "Connections: $(redis-cli GET fh:tenant:$TENANT_ID:metrics:connections)"
echo "WebSockets: $(redis-cli GET fh:tenant:$TENANT_ID:metrics:websockets)"

# Status codes
echo "Status codes:"
for code in 1xx 2xx 3xx 4xx 5xx; do
  echo "  $code: $(redis-cli GET fh:tenant:$TENANT_ID:metrics:status:$code)"
done

# Calculate average latency
SUM=$(redis-cli GET "fh:tenant:$TENANT_ID:metrics:latency:sum")
COUNT=$(redis-cli GET "fh:tenant:$TENANT_ID:metrics:latency:count")
if [ -n "$SUM" ] && [ -n "$COUNT" ] && [ "$COUNT" -gt 0 ]; then
  echo "Avg Latency: $((SUM / COUNT)) ms"
fi

# Recent errors
echo "Recent errors:"
redis-cli LRANGE "fh:tenant:$TENANT_ID:metrics:errors:recent" 0 4
```

### Requests Per Second (Last 60 Seconds)

```bash
#!/bin/bash
TENANT_ID="acme"
NOW=$(date +%s)

echo "Requests per second (last 60s):"
for i in $(seq 0 59); do
  ts=$((NOW - i))
  count=$(redis-cli GET "fh:tenant:$TENANT_ID:metrics:ts:req:s:$ts")
  if [ -n "$count" ]; then
    echo "  -${i}s: $count"
  fi
done
```

### Disable a Tenant

```bash
#!/bin/bash
TENANT_ID="acme"

# Disable (routes will no longer be loaded)
redis-cli SET "fh:tenant:$TENANT_ID:enabled" "false"

# Notify proxy
redis-cli PUBLISH fh:routes:updates '{"action":"reload_all"}'
```

### Delete a Tenant Completely

```bash
#!/bin/bash
TENANT_ID="acme"

# Remove from registry
redis-cli SREM fh:tenants "$TENANT_ID"

# Delete all tenant keys
redis-cli DEL "fh:tenant:$TENANT_ID:enabled"
redis-cli DEL "fh:tenant:$TENANT_ID:config"
redis-cli DEL "fh:tenant:$TENANT_ID:routes"

# Delete metrics (pattern match)
for key in $(redis-cli KEYS "fh:tenant:$TENANT_ID:metrics:*"); do
  redis-cli DEL "$key"
done

# Notify proxy
redis-cli PUBLISH fh:routes:updates '{"action":"reload_all"}'
```

### Reset All Metrics

```bash
#!/bin/bash

# Delete all metric keys (tenant and global)
for key in $(redis-cli KEYS "fh:tenant:*:metrics:*"); do
  redis-cli DEL "$key"
done

for key in $(redis-cli KEYS "fh:metrics:total:*"); do
  redis-cli DEL "$key"
done

echo "All metrics reset"
```

---

## Notes

### Bytes Tracking Limitation

The `bytes:in` and `bytes:out` metrics currently record 0 due to the streaming architecture:
- Request body is consumed during buffering before metrics are recorded
- Response body size is unknown during streaming

### Time-Series TTL Values

| Bucket | TTL | Purpose |
|--------|-----|---------|
| Per-second (`:s:`) | 2 minutes | Real-time monitoring |
| Per-minute (`:m:`) | 2 hours | Short-term trends |
| Per-hour (`:h:`) | 48 hours | Daily patterns |

### Pipeline Efficiency

Metrics are recorded using Redis pipelining for efficiency:
- Single round-trip per request
- ~27-45 operations per request (varies based on error state)
- Fire-and-forget pattern - failures don't block requests
