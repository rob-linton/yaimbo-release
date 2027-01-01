# fh-client

A high-performance Rust reverse proxy designed to be a **transparent bump-in-the-wire** between Cloudflare and backend infrastructure (e.g., AWS ALB). Features load balancing, health checks, WebSocket support, multi-tenant routing, and real-time metrics via Redis.

## Features

- **Transparent proxy mode** - preserves original Host header and Cloudflare headers
- **Cloudflare-aware header handling** - proper X-Forwarded-For chaining and CF-* header pass-through
- **HTTPS upstream support** - connect to TLS backends with native certificate verification
- **Weighted round-robin load balancing** with health-aware upstream selection
- **Request body buffering** for POST/PUT/PATCH with retry support
- **HTTP/HTTPS health checks** with circuit breaker pattern
- **WebSocket proxying** with proper session affinity
- **Multi-tenant routing** with Redis-based dynamic configuration
- **Hot-reload** for both config file and Redis routes
- **Real-time metrics** persisted to Redis
- **Graceful degradation** when Redis is unavailable
- **Connection pooling** for efficient upstream connections

---

## Cloudflare Integration

fh-client is designed to sit between Cloudflare and your backend infrastructure as an invisible "bump-in-the-wire" proxy. No backend changes required - only update your DNS CNAME to point to fh-client.

### Architecture with Cloudflare

```
┌─────────┐      HTTPS       ┌─────────────┐      HTTP       ┌─────────────┐      HTTP/S      ┌─────────┐
│ Browser │─────────────────►│ Cloudflare  │───────────────►│  fh-client  │─────────────────►│ AWS ALB │
└─────────┘                  │   (Edge)    │                 │  (Proxy)    │                  │         │
                             └─────────────┘                 └─────────────┘                  └────┬────┘
                                   │                               │                               │
                             Terminates TLS                  Transparent                      ┌────┴────┐
                             Adds CF-* headers               Pass-through                     │ Backend │
                             Sets X-Forwarded-*              Chains XFF                       └─────────┘
```

### Deployment Modes

**Cloudflare Flexible SSL** (recommended for simplicity):
- Cloudflare terminates TLS, sends HTTP to fh-client
- fh-client can send HTTP or HTTPS to backend
- No certificates needed on fh-client

**Cloudflare Full/Strict SSL**:
- Cloudflare sends HTTPS to origin
- Requires TLS termination on fh-client (not yet implemented)
- fh-client can send HTTP or HTTPS to backend

### Header Transparency

fh-client preserves and properly chains all proxy headers:

| Header | Behavior | Example |
|--------|----------|---------|
| **Host** | Preserved from original request | `api.example.com` (not replaced) |
| **X-Forwarded-For** | Chained (appends client IP) | `203.0.113.7, 10.0.0.5` |
| **X-Forwarded-Proto** | Preserved from Cloudflare | `https` |
| **X-Forwarded-Host** | Added with original Host | `api.example.com` |
| **Via** | Added to identify proxy | `1.1 fh-client` |
| **CF-Connecting-IP** | Pass-through (unchanged) | `203.0.113.7` |
| **CF-RAY** | Pass-through (unchanged) | `abc123-SJC` |
| **CF-IPCountry** | Pass-through (unchanged) | `US` |
| **True-Client-IP** | Pass-through (unchanged) | `203.0.113.7` |

### Example: Request Through the Stack

```
Original request from browser:
  Host: api.example.com

After Cloudflare:
  Host: api.example.com
  CF-Connecting-IP: 203.0.113.7
  CF-RAY: 7a1234567890abcd-SJC
  X-Forwarded-For: 203.0.113.7
  X-Forwarded-Proto: https

After fh-client (what backend sees):
  Host: api.example.com              ← Original preserved
  CF-Connecting-IP: 203.0.113.7      ← Cloudflare header passed through
  CF-RAY: 7a1234567890abcd-SJC       ← Cloudflare header passed through
  X-Forwarded-For: 203.0.113.7, 10.0.0.5  ← Chained (CF IP + fh-client's client)
  X-Forwarded-Proto: https           ← Preserved from Cloudflare
  X-Forwarded-Host: api.example.com  ← Added by fh-client
  Via: 1.1 fh-client                 ← Added by fh-client
```

### Backend Configuration

For AWS ALB, configure X-Forwarded-For handling:

```bash
# Preserve the header chain (don't let ALB overwrite)
aws elbv2 modify-load-balancer-attributes \
    --load-balancer-arn <ALB-ARN> \
    --attributes "Key=routing.http.xff_header_processing.mode,Value=preserve"
```

For your application, read client IP in order of reliability:

```python
# Best: Direct from Cloudflare (most reliable)
client_ip = request.headers.get('CF-Connecting-IP')

# Fallback: First entry in X-Forwarded-For chain
if not client_ip:
    xff = request.headers.get('X-Forwarded-For', '')
    client_ip = xff.split(',')[0].strip()
```

---

## General Architecture

```
                                    ┌─────────────────────────────────────────┐
                                    │              fh-client                  │
                                    │                                         │
┌─────────┐     HTTP/WS             │  ┌─────────┐    ┌──────────────────┐   │     ┌──────────┐
│ Client  │────────────────────────►│  │ Router  │───►│  Load Balancer   │───┼────►│ Backend1 │
└─────────┘                         │  └─────────┘    │  (Round-Robin)   │   │     └──────────┘
                                    │       │         │                  │   │     ┌──────────┐
                                    │       │         │  Health Checker  │───┼────►│ Backend2 │
                                    │       ▼         └──────────────────┘   │     └──────────┘
                                    │  ┌─────────┐                           │
                                    │  │ Metrics │                           │
                                    │  └────┬────┘                           │
                                    │       │                                │
                                    └───────┼────────────────────────────────┘
                                            │
                                            ▼
                                    ┌───────────────┐
                                    │     Redis     │
                                    │  - Routes     │
                                    │  - Metrics    │
                                    │  - Pub/Sub    │
                                    └───────────────┘
```

---

## Quick Start

```bash
# Build
cargo build --release

# Run (requires fh-client.config in current directory)
./target/release/fh-client
```

---

## Configuration

### Configuration Priority

```
Redis routes > Config file routes
```

When Redis contains routes for any enabled tenant, the `[[routes]]` section in the config file is completely ignored.

### fh-client.config (TOML)

```toml
# =============================================================================
# Server Settings [LOCAL ONLY]
# =============================================================================
[server]
listen_address = "0.0.0.0:8080"

# Proxies whose X-Forwarded-For / CF-Connecting-IP headers are believed.
# Entries: "private" (RFC 1918, loopback, link-local), "cloudflare", an IP or a CIDR.
# Use [] when clients connect directly. Remove "private" if the address of a
# direct client can appear as a private one, e.g. behind Docker Desktop's NAT.
trusted_proxies = ["private", "cloudflare"]

# =============================================================================
# Redis Connection [LOCAL ONLY]
# =============================================================================
[redis]
connection_string = "redis://127.0.0.1:6379"

# Enable dynamic route loading from Redis (default: true)
routes_enabled = true

# Pub/sub channel for route update notifications
routes_channel = "fh:routes:updates"

# =============================================================================
# Tenant Settings [LOCAL ONLY]
# =============================================================================
[tenant]
id = "default"

# =============================================================================
# Load Balancer Settings [REDIS OVERRIDE]
# =============================================================================
[loadbalancer]
dead_upstream_cooldown = 30        # Seconds before retrying dead upstream
failures_until_dead = 3            # Consecutive failures to mark dead
health_check_timeout = 5           # Health check request timeout (seconds)
default_health_check_interval = 10 # Default interval between checks
max_retries = 1                    # Max retry attempts per request
max_body_size = 10485760           # Max request body size (10MB default)

# =============================================================================
# Fallback Routes [REDIS OVERRIDE]
# =============================================================================
# Used ONLY when no Redis routes exist

# Simple single upstream
[[routes]]
host = "*"
path_prefix = "/"
upstream = "http://localhost:8081"
priority = 0

# Load balanced with health checks
[[routes]]
host = "api.example.com"
path_prefix = "/v1"
priority = 100
upstreams = [
    { url = "http://backend1:8080", weight = 1 },
    { url = "http://backend2:8080", weight = 1 }
]
health_check_path = "/health"
health_check_interval = 10
```

### Configuration Sections

| Section | Override by Redis | Description |
|---------|-------------------|-------------|
| `[server]` | No | Instance-specific settings |
| `[redis]` | No | Redis connection settings |
| `[tenant]` | No | Tenant ID for metrics tagging |
| `[loadbalancer]` | Yes | Load balancer tunables |
| `[[routes]]` | Yes | Fallback routes when Redis empty |

---

## Redis Schema

All keys follow the multi-tenant pattern: `fh:tenant:{tenant_id}:*`

### Tenant Registry

```
fh:tenants                          SET of tenant IDs
fh:tenant:{tenant_id}:enabled       "true" or "false"
```

### Routes (Hash)

**Key:** `fh:tenant:{tenant_id}:routes`

Each field is a route ID, value is JSON:

```json
{
  "host": "api.example.com",
  "path_prefix": "/v1",
  "upstreams": [
    {"url": "http://backend1:8080", "weight": 1},
    {"url": "http://backend2:8080", "weight": 1}
  ],
  "health_check_path": "/health",
  "health_check_interval": 10,
  "priority": 100,
  "enabled": true
}
```

**Backward compatible format** (single upstream):

```json
{
  "host": "*",
  "path_prefix": "/",
  "upstream": "http://localhost:8081",
  "priority": 0
}
```

### Per-Tenant Config (Hash)

**Key:** `fh:tenant:{tenant_id}:config`

Override load balancer settings per-tenant. All fields are optional - omit to use config file defaults.

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `dead_upstream_cooldown` | u64 | 30 | Seconds before retrying dead upstream |
| `failures_until_dead` | u32 | 3 | Failures before marking upstream dead |
| `health_check_timeout` | u64 | 5 | Health check timeout in seconds |
| `default_health_check_interval` | u64 | 10 | Default health check interval |
| `max_retries` | u32 | 1 | Max retry attempts per request |
| `max_body_size` | usize | 10485760 | Max request body size in bytes (10MB) |

**Precedence:** Redis `fh:tenant:{id}:config` > config file `[loadbalancer]` section

**Example:**

```bash
# Set custom max body size (50MB) and longer cooldown for tenant "acme"
redis-cli HSET fh:tenant:acme:config \
  max_body_size 52428800 \
  dead_upstream_cooldown 60

# View tenant config
redis-cli HGETALL fh:tenant:acme:config

# Remove a specific override (fall back to config file default)
redis-cli HDEL fh:tenant:acme:config max_body_size
```

### Domain Registry

**Key:** `fh:domain:{domain}` → `tenant_id`

The domain registry maps domains to tenant IDs, enabling domain-first routing.

```bash
# Register a domain for tenant "acme"
redis-cli SET fh:domain:api.acme.com "acme" NX
redis-cli SADD fh:tenant:acme:domains "api.acme.com"

# Check domain ownership
redis-cli GET fh:domain:api.acme.com
```

### Route Updates (Pub/Sub)

**Channel:** `fh:routes:updates` (configurable)

**Message format:**

```json
// Domain registry updates (immediate - update in-memory registry)
{"action": "domain_added", "domain": "api.acme.com", "tenant_id": "acme"}
{"action": "domain_removed", "domain": "api.acme.com"}
{"action": "domain_changed", "domain": "api.acme.com", "tenant_id": "new-owner"}

// Tenant cache invalidation (lazy - reloaded on next request)
{"action": "tenant_updated", "tenant_id": "acme"}
{"action": "tenant_removed", "tenant_id": "acme"}

// Legacy actions (still supported)
{"action": "reload", "tenant_id": "acme"}
{"action": "reload_all"}
```

**Actions:**

| Action | Fields | Description |
|--------|--------|-------------|
| `domain_added` | `domain`, `tenant_id` | Register new domain in registry |
| `domain_removed` | `domain` | Remove domain from registry |
| `domain_changed` | `domain`, `tenant_id` | Update domain ownership |
| `tenant_updated` | `tenant_id` | Invalidate tenant cache (reloaded on next request) |
| `tenant_removed` | `tenant_id` | Invalidate and remove tenant from cache |
| `reload` | `tenant_id` | (Legacy) Reload routes for specific tenant |
| `reload_all` | - | Reload domain registry + clear all tenant caches |

### Adding Routes via Redis CLI

```bash
# Add tenant to registry
redis-cli SADD fh:tenants "acme"
redis-cli SET fh:tenant:acme:enabled "true"

# Add a route
redis-cli HSET fh:tenant:acme:routes "api-v1" '{"host":"api.acme.com","path_prefix":"/v1","upstream":"http://localhost:3000","priority":100}'

# Notify proxy to reload
redis-cli PUBLISH fh:routes:updates '{"action":"reload","tenant_id":"acme"}'
```

---

## Metrics

All metrics are stored in Redis with **fire-and-forget semantics** - the proxy continues if Redis fails, silently dropping metrics. Performance is never impacted by metric collection.

Metrics are batched using Redis pipelining (single round-trip per request, ~35 operations).

### Per-Tenant Metrics

| Key Pattern | Type | Description |
|-------------|------|-------------|
| `fh:tenant:{id}:metrics:requests:{route_id}` | Counter | Requests per route |
| `fh:tenant:{id}:metrics:connections` | Gauge | Active HTTP connections |
| `fh:tenant:{id}:metrics:websockets` | Gauge | Active WebSocket connections |
| `fh:tenant:{id}:metrics:status:1xx` | Counter | 1xx responses |
| `fh:tenant:{id}:metrics:status:2xx` | Counter | 2xx responses |
| `fh:tenant:{id}:metrics:status:3xx` | Counter | 3xx responses |
| `fh:tenant:{id}:metrics:status:4xx` | Counter | 4xx responses |
| `fh:tenant:{id}:metrics:status:5xx` | Counter | 5xx responses |
| `fh:tenant:{id}:metrics:bytes:in` | Counter | Total bytes received |
| `fh:tenant:{id}:metrics:bytes:out` | Counter | Total bytes sent |
| `fh:tenant:{id}:metrics:method:{METHOD}` | Counter | Requests by HTTP method |
| `fh:tenant:{id}:metrics:latency:sum` | Counter | Sum of response times (ms) |
| `fh:tenant:{id}:metrics:latency:count` | Counter | Request count for avg calculation |
| `fh:tenant:{id}:metrics:errors:proxy` | Counter | Proxy errors (5xx responses) |
| `fh:tenant:{id}:metrics:errors:recent` | List | Last 10 errors (JSON, capped) |

**Note:** `bytes:in` and `bytes:out` currently record 0 due to the streaming architecture. The request body is consumed during buffering before metrics are recorded, and response body size is unknown during streaming.

### Time-Series Metrics (Auto-Expiring)

For real-time graphs, metrics are bucketed by time with automatic TTL cleanup:

| Key Pattern | TTL | Description |
|-------------|-----|-------------|
| `fh:tenant:{id}:metrics:ts:req:s:{unix_second}` | 2 min | Requests per second |
| `fh:tenant:{id}:metrics:ts:req:m:{unix_minute}` | 2 hr | Requests per minute |
| `fh:tenant:{id}:metrics:ts:req:h:{unix_hour}` | 48 hr | Requests per hour |
| `fh:tenant:{id}:metrics:ts:err:s:{unix_second}` | 2 min | Errors per second |
| `fh:tenant:{id}:metrics:ts:err:m:{unix_minute}` | 2 hr | Errors per minute |
| `fh:tenant:{id}:metrics:ts:err:h:{unix_hour}` | 48 hr | Errors per hour |

### Global Metrics

| Key | Type | Description |
|-----|------|-------------|
| `fh:metrics:total:requests` | Counter | Total requests across all tenants |
| `fh:metrics:total:errors` | Counter | Total errors across all tenants |
| `fh:metrics:total:connections` | Gauge | Active connections (all tenants) |
| `fh:metrics:total:websockets` | Gauge | Active WebSockets (all tenants) |
| `fh:metrics:total:status:1xx` | Counter | Global 1xx responses |
| `fh:metrics:total:status:2xx` | Counter | Global 2xx responses |
| `fh:metrics:total:status:3xx` | Counter | Global 3xx responses |
| `fh:metrics:total:status:4xx` | Counter | Global 4xx responses |
| `fh:metrics:total:status:5xx` | Counter | Global 5xx responses |
| `fh:metrics:total:bytes:in` | Counter | Global bytes received |
| `fh:metrics:total:bytes:out` | Counter | Global bytes sent |
| `fh:metrics:total:ts:req:s:{unix_second}` | Counter | Global requests/second (TTL 2m) |
| `fh:metrics:total:ts:req:m:{unix_minute}` | Counter | Global requests/minute (TTL 2h) |
| `fh:metrics:total:ts:req:h:{unix_hour}` | Counter | Global requests/hour (TTL 48h) |
| `fh:metrics:total:ts:err:s:{unix_second}` | Counter | Global errors/second (TTL 2m) |
| `fh:metrics:total:ts:err:m:{unix_minute}` | Counter | Global errors/minute (TTL 2h) |
| `fh:metrics:total:ts:err:h:{unix_hour}` | Counter | Global errors/hour (TTL 48h) |

### Recent Errors List

The `errors:recent` key contains the last 10 errors as JSON entries:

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

### Viewing Metrics

```bash
# View active connections for tenant "acme"
redis-cli GET fh:tenant:acme:metrics:connections

# View status code distribution
redis-cli MGET fh:tenant:acme:metrics:status:{1xx,2xx,3xx,4xx,5xx}

# Calculate average latency
sum=$(redis-cli GET fh:tenant:acme:metrics:latency:sum)
count=$(redis-cli GET fh:tenant:acme:metrics:latency:count)
echo "Average: $((sum / count)) ms"

# View last 10 errors
redis-cli LRANGE fh:tenant:acme:metrics:errors:recent 0 9

# Get requests per second for last 60 seconds
for i in $(seq 0 59); do
  ts=$(($(date +%s) - i))
  redis-cli GET "fh:tenant:acme:metrics:ts:req:s:$ts"
done

# View all metrics for tenant "acme"
redis-cli KEYS "fh:tenant:acme:metrics:*"

# View global totals
redis-cli MGET fh:metrics:total:requests fh:metrics:total:errors
```

---

## Load Balancing

### Weighted Round-Robin

Traffic is distributed across upstreams based on their configured weights:

```toml
upstreams = [
    { url = "http://backend1:8080", weight = 1 },  # Gets ~25% of traffic
    { url = "http://backend2:8080", weight = 2 },  # Gets ~50% of traffic
    { url = "http://backend3:8080", weight = 1 }   # Gets ~25% of traffic
]
```

**Weight behavior:**
- Weight `0` is treated as `1` (minimum weight)
- When all weights are equal, falls back to simple round-robin (optimization)
- Dead upstreams are skipped regardless of weight
- WebSocket connections prefer Healthy upstreams, respect weights

### Request Body Buffering

POST, PUT, and PATCH request bodies are buffered before forwarding. This enables:

- **Retry on failover**: If the first upstream fails, the request body can be replayed on the next upstream
- **Size limits**: Bodies exceeding `max_body_size` are rejected with 413 Payload Too Large

```toml
[loadbalancer]
max_body_size = 10485760  # 10MB (default)
```

**Note**: Large request bodies consume memory during buffering. Adjust `max_body_size` based on your use case.

### Health States

```
                    ┌─────────────┐
                    │   HEALTHY   │◄────────────────┐
                    └──────┬──────┘                 │
                           │                        │
                    request fails              health check
                    + health check fails        succeeds
                           │                        │
                           ▼                        │
                    ┌─────────────┐                 │
         ┌─────────►│  SUSPECTED  │─────────────────┘
         │          └──────┬──────┘
         │                 │
    health check      consecutive
    succeeds          failures (3)
         │                 │
         │                 ▼
         │          ┌─────────────┐
         └──────────│    DEAD     │
                    └─────────────┘
                           │
                    after cooldown (30s)
                    try health check
                           │
                           ▼
                    back to SUSPECTED
```

### Request Flow with Failover

```
1. Incoming request
2. Select upstream (round-robin, skip DEAD)
3. Send request to upstream
   ├─ SUCCESS → mark healthy, return response
   └─ FAILURE (connection error)
       │
       ▼
4. Immediate health check on failed upstream
   ├─ PASS → mark HEALTHY, return original error
   └─ FAIL → mark SUSPECTED/DEAD
       │
       ▼
5. Select next available upstream
6. Retry request (max 1 retry)
   ├─ SUCCESS → return response
   └─ FAILURE → return 502 Bad Gateway
```

### Load Balancer Settings

| Setting | Default | Description |
|---------|---------|-------------|
| `dead_upstream_cooldown` | 30s | Wait time before retrying dead upstream |
| `failures_until_dead` | 3 | Consecutive failures to mark as dead |
| `health_check_timeout` | 5s | HTTP timeout for health checks |
| `default_health_check_interval` | 10s | Background health check interval |
| `max_retries` | 1 | Retry attempts per request (0 = disabled) |
| `max_body_size` | 10MB | Max request body size for buffering |

---

## WebSocket Handling

WebSockets require special handling because they are **stateful, persistent connections**.

### Key Differences from HTTP

| Aspect | HTTP Requests | WebSocket Connections |
|--------|--------------|----------------------|
| Server selection | Round-robin per request | Selected once at upgrade |
| On upstream failure | Retry on next server | Send close frame, client reconnects |
| Failover | Transparent | Not possible (stateful) |
| Health preference | Uses available (including Suspected) | Prefers Healthy, never Dead |

### WebSocket Flow

```
1. Client initiates WebSocket upgrade
2. Proxy selects HEALTHY upstream (never Dead)
3. Connection established: Client ←→ Proxy ←→ Backend
4. All messages routed to same backend for connection lifetime
5. If backend crashes:
   - Proxy sends Close frame (1001 Going Away) to client
   - Client handles reconnection
   - New connection may go to different backend
```

### WebSocket Close Codes

| Code | Name | When Used |
|------|------|-----------|
| 1001 | Going Away | Upstream server disconnected |

---

## Hot Reload

### Config File Hot Reload

The proxy automatically watches `fh-client.config` for changes:

```
1. File change detected (modify/create)
2. 100ms delay (ensure write complete)
3. Parse new config
   ├─ SUCCESS → Apply new configuration
   └─ FAILURE → Keep previous config, log error
```

**Note:** Hot reload applies to the `SharedConfig` but routes loaded from Redis take priority.

### Redis Route Hot Reload

Routes are reloaded via pub/sub:

```
1. External system publishes to fh:routes:updates
2. Proxy receives message
3. Reloads routes from Redis
4. Atomically swaps route table (no downtime)
```

### Automatic Reconnection

If Redis disconnects:

```
1. Proxy continues with cached routes
2. Health monitor checks connection every 5 seconds
   - Uses exponential backoff on repeated failures (max 30s)
3. Pub/sub reconnects with fixed 5-second retry
4. On reconnection:
   - Reloads routes from Redis
   - Resumes pub/sub subscription
   - Resumes metrics collection
```

---

## Multi-Tenant Architecture

### Domain-First Routing

fh-client uses a **domain-first, lazy-loading architecture** for efficient multi-tenant routing:

1. **At startup:** Downloads domain registry (`fh:domain:*` keys) mapping domains → tenant IDs
2. **On request:** Looks up tenant by Host header in domain registry (O(1) HashMap)
3. **Lazy loading:** Tenant config/routes loaded on first request for that tenant
4. **Cache invalidation:** Pub/sub messages invalidate cached data in real-time

```
Request Flow:
  HTTP Request → Extract Host header
       ↓
  Domain Registry lookup (O(1) HashMap)
       ↓
  Unknown domain? → 403 Forbidden
       ↓
  Tenant in cache? → Yes → Use cached routes
       ↓ No
  Lazy-load from Redis:
    - fh:tenant:{id}:enabled
    - fh:tenant:{id}:config
    - fh:tenant:{id}:routes
       ↓
  Cache tenant → Route matching → Proxy request
```

### How Multi-Tenancy Works

1. **Domain Registry:** Global map of `fh:domain:{domain}` → tenant_id
2. **Tenant Registry:** All tenant IDs stored in `fh:tenants` set
3. **Per-Tenant Routes:** Routes stored at `fh:tenant:{id}:routes`
4. **Lazy Loading:** Tenant config loaded on first request, cached in memory
5. **Metrics Isolation:** Each tenant has isolated metric keys
6. **Unknown Domain Rejection:** Requests for unregistered domains return 403 Forbidden

### Request Routing Examples

```
Request: GET api.acme.com/v1/users
  1. Look up "api.acme.com" in domain registry → tenant "acme"
  2. Get tenant "acme" from cache (or lazy-load from Redis)
  3. Find matching route in tenant's routes
  4. Proxy to upstream
  5. Metrics recorded under fh:tenant:acme:metrics:*

Request: GET unknown-domain.com/anything
  1. Look up "unknown-domain.com" in domain registry → NOT FOUND
  2. Return 403 Forbidden
```

### Forced Tenant Mode

When `tenant.id` is set to a value other than `"default"` in `fh-client.config`, the proxy runs in **forced tenant mode**:

- Skips domain registry lookup entirely
- Always uses the configured tenant ID
- Falls back to config file routes if Redis unavailable
- Useful for single-tenant deployments or testing

```toml
[tenant]
id = "acme"  # Force all requests to use tenant "acme"
```

### Single-Tenant Mode (No Redis)

For on-premises deployments without Redis:

```toml
[redis]
routes_enabled = false  # Disable Redis routes

[tenant]
id = "mycompany"  # All metrics tagged with this ID

[[routes]]
# Define routes in config file
```

---

## Module Structure

```
src/
├── main.rs          # Entry point, server setup, request handling
├── config.rs        # Config parsing, hot-reload, SharedConfig
├── routes.rs        # Route matching, DynamicRoutes, Redis integration
├── loadbalancer.rs  # LoadBalancer, Upstream, health states
├── health.rs        # HealthChecker, background health checks
├── proxy.rs         # HTTP proxying, retry logic, failover
├── websocket.rs     # WebSocket upgrade, bidirectional relay
└── state.rs         # RedisState, metrics, fire-and-forget operations
```

### Key Types

| Type | Location | Purpose |
|------|----------|---------|
| `Config` | config.rs | Parsed TOML configuration |
| `SharedConfig` | config.rs | Hot-reloadable config (ArcSwap) |
| `DynamicRoutes` | routes.rs | Route manager with Redis sync |
| `RouteTable` | routes.rs | Immutable snapshot of routes |
| `LoadBalancer` | loadbalancer.rs | Round-robin selection, health tracking |
| `Upstream` | loadbalancer.rs | Single backend server state |
| `HealthChecker` | health.rs | Background health monitoring |
| `RedisState` | state.rs | Metrics and state persistence |

---

## Startup Logging

```
INFO  === fh-client Reverse Proxy ===
INFO  Configuration loaded from: fh-client.config
INFO    Listen address: 0.0.0.0:8080
INFO    Tenant ID: default
INFO    Redis: redis://127.0.0.1:6379
INFO    Config file routes: 2
INFO  Load balancer settings:
INFO    Dead upstream cooldown: 30s
INFO    Failures until dead: 3
INFO    Health check timeout: 5s
INFO    Default health check interval: 10s
INFO    Max retries: 1
INFO    Max body size: 10MB
INFO  Domain-first mode: tenant determined by Host header
INFO  Redis connection established
INFO  Domain registry loaded from Redis
INFO  Loaded 5 domains from Redis
INFO  Route configuration:
INFO    Source: Redis
INFO    Total routes: 2
INFO    (Config file routes ignored - using Redis routes)
INFO    Route /v1: 2 upstreams (load balanced)
INFO      - http://backend1:8080 (weight: 1, status: healthy)
INFO      - http://backend2:8080 (weight: 1, status: healthy)
INFO      Health check: /health (interval: 10s)
INFO    Route /: http://localhost:8081
INFO  Starting background health checker...
INFO  Listening on 0.0.0.0:8080
```

**Forced tenant mode logging:**

```
INFO  Forced tenant mode: acme
INFO  Redis connection established
```

---

## Dependencies

| Crate | Purpose |
|-------|---------|
| `hyper` | HTTP server and client |
| `hyper-rustls` | HTTPS connector for upstream TLS connections |
| `rustls` | TLS implementation (using ring crypto backend) |
| `tokio` | Async runtime |
| `fred` | Redis client |
| `tokio-tungstenite` | WebSocket support |
| `arc-swap` | Lock-free atomic swapping |
| `parking_lot` | Fast synchronization primitives |
| `notify` | File system watching |
| `serde` / `toml` | Configuration parsing |
| `tracing` | Structured logging |

---

## Building

```bash
# Debug build
cargo build

# Release build (optimized)
cargo build --release

# Run tests
cargo test

# Run with logging
RUST_LOG=info cargo run
```

---

## License

Part of the FrontHouse project.
