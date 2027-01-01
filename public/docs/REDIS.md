<p align="center">
  <img src="../assets/logo/yaimbo-logo.svg" alt="Yaimbo" width="80" height="80">
</p>

# Yaimbo Redis Data Model

This document describes the complete Redis data model used by Yaimbo for configuration, routing, and metrics.

---

## Table of Contents

1. [Naming Conventions](#naming-conventions)
2. [Configuration Data Model](#configuration-data-model)
   - [Tenant Registry](#tenant-registry)
   - [Domain Registry](#domain-registry)
   - [TLS / Certificate Management](#tls--certificate-management)
   - [Tenant Identity](#tenant-identity)
   - [Tenant Users](#tenant-users)
   - [Domain Verification](#domain-verification)
   - [API Keys](#api-keys)
   - [Usage Quotas](#usage-quotas)
   - [Audit Log](#audit-log)
   - [Tenant Configuration](#tenant-configuration)
   - [Routes](#routes)
   - [Subscription Plans](#subscription-plans)
   - [Quota Presets](#quota-presets)
   - [Notifications](#notifications)
   - [GeoIP Database](#geoip-database)
   - [AI Assistant Configuration](#ai-assistant-configuration)
   - [License Keys](#license-keys)
   - [Phone-Home Analytics](#phone-home-analytics)
   - [Pub/Sub Channels](#pubsub-channels)
3. [Business Rules](#business-rules)
4. [Global IP Whitelist](#global-ip-whitelist)
5. [Bot Protection](#bot-protection)
   - [Global Signature Definitions](#global-signature-definitions)
   - [Per-Tenant Bot Protection Configuration](#per-tenant-bot-protection-configuration)
   - [Bot Protection Metrics](#bot-protection-metrics)
   - [Bot Protection Pub/Sub](#bot-protection-pubsub)
6. [OWASP CRS / WAF](#owasp-crs--waf)
   - [Global CRS Database](#global-crs-database)
   - [Per-Tenant CRS Configuration](#per-tenant-crs-configuration)
   - [CRS Metrics](#crs-metrics)
   - [CRS Pub/Sub](#crs-pubsub)
7. [DoS Protection](#dos-protection)
   - [Global DoS Configuration](#global-dos-configuration)
   - [Per-Tenant DoS Configuration](#per-tenant-dos-configuration)
   - [DoS Metrics](#dos-metrics)
   - [DoS Pub/Sub](#dos-pubsub)
8. [Trust System](#trust-system)
   - [Per-Tenant Trust Configuration](#per-tenant-trust-configuration)
   - [Trust Profile Data](#trust-profile-data)
   - [Trust Events](#trust-events)
   - [Trust Pub/Sub](#trust-pubsub)
9. [Metrics Data Model](#metrics-data-model)
   - [Per-Tenant Metrics](#per-tenant-metrics)
   - [Global Metrics](#global-metrics)
   - [Multi-Instance Aggregation](#multi-instance-aggregation)
   - [Error Tracking](#error-tracking)
   - [Connection Profiles (Per-IP Behavioral Tracking)](#connection-profiles-per-ip-behavioral-tracking)
10. [Key Reference](#key-reference)
11. [Operations Guide](#operations-guide)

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

### Global Configuration Keys

These keys store system-wide defaults that tenants inherit. Super-admin can edit these via fh-admin.

#### `fh:config:defaults` (Hash)

Global load balancer configuration defaults. Tenants inherit these values unless they override in their own config.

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
| `ws_sticky_enabled` | bool | false | Enable WebSocket sticky sessions |
| `ws_sticky_ttl_seconds` | u64 | 300 | Sticky session TTL after disconnect (30-3600) |

**Operations:**
```bash
# Set global defaults
redis-cli HSET fh:config:defaults \
  dead_upstream_cooldown 30 \
  failures_until_dead 3 \
  max_body_size 10485760

# Get all defaults
redis-cli HGETALL fh:config:defaults

# Get specific field
redis-cli HGET fh:config:defaults max_body_size
```

**Note:** Tenant quotas are assigned from subscription plans. When a new tenant is created without explicit quotas, they are assigned the 'free' plan and quotas are copied from that plan's definition stored in `fh:plan:{id}`.

#### Configuration Resolution Order

When fh-client loads tenant configuration, values are resolved in this priority order:

```
1. Tenant Config Override (fh:tenant:{id}:config)  ← Highest priority
   ↓ (if not set, fall back to)
2. Global Defaults (fh:config:defaults)
   ↓ (if not set, fall back to)
3. Hardcoded Defaults (fh-client.config TOML)     ← Lowest priority
```

This allows:
- System-wide defaults to be managed centrally
- Individual tenants to override specific settings
- TOML file to provide ultimate fallback

---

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

---

### Domain Registry

The domain registry provides global uniqueness enforcement for domain ownership.

#### `fh:domain:{domain}` (String)

Reverse lookup from domain to tenant ID. Ensures each domain belongs to only one tenant.

```
Type: STRING
Value: tenant_id that owns this domain
Purpose: Enforce global domain uniqueness across all tenants
```

**Operations:**
```bash
# Register domain (NX = only if not exists - atomic uniqueness)
redis-cli SET fh:domain:acme.com "acme" NX

# Check domain ownership
redis-cli GET fh:domain:acme.com

# Transfer domain to new tenant (middleware must update both tenant's domain sets)
redis-cli SET fh:domain:acme.com "new-tenant"

# Release domain
redis-cli DEL fh:domain:acme.com
```

**Domain Registration Workflow:**
```bash
# CORRECT: Atomic registration (middleware should do this)
# 1. Try to claim domain globally
result=$(redis-cli SET fh:domain:newdomain.com "acme" NX)
# 2. Only if successful, add to tenant's domain set
if [ "$result" = "OK" ]; then
  redis-cli SADD fh:tenant:acme:domains "newdomain.com"
fi

# CORRECT: Release domain
redis-cli DEL fh:domain:olddomain.com
redis-cli SREM fh:tenant:acme:domains "olddomain.com"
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

### Tenant Identity

#### `fh:tenant:{tenant_id}:password` (String)

Master password for tenant authentication (API access, admin operations).

```
Type: STRING
Value: bcrypt-hashed password (cost factor >= 12)
Required: Yes - tenant is invalid without a password
```

**Operations:**
```bash
# Set password (always store bcrypt hash, NEVER plaintext)
redis-cli SET fh:tenant:acme:password '$2b$12$...'

# Check password exists
redis-cli EXISTS fh:tenant:acme:password

# Delete password (invalidates tenant)
redis-cli DEL fh:tenant:acme:password
```

#### `fh:tenant:{tenant_id}:domains` (Set)

Domains owned by this tenant. Route hosts must belong to owned domains.

```
Type: SET
Members: domain names (e.g., "acme.com", "api.acme.com")
Note: Owning "acme.com" grants rights to route *.acme.com subdomains
```

**Operations:**
```bash
# Add domains
redis-cli SADD fh:tenant:acme:domains "acme.com" "api.acme.com"

# List owned domains
redis-cli SMEMBERS fh:tenant:acme:domains

# Check if tenant owns domain
redis-cli SISMEMBER fh:tenant:acme:domains "acme.com"

# Remove domain (must also delete reverse lookup!)
redis-cli SREM fh:tenant:acme:domains "old.acme.com"
redis-cli DEL fh:domain:old.acme.com
```

#### `fh:tenant:{tenant_id}:metadata` (Hash)

Arbitrary key-value pairs for tenant-specific data.

```
Type: HASH
Fields: Any string key-value pairs
Soft Limits: 100 fields max, 1KB per value
```

**Operations:**
```bash
# Set metadata
redis-cli HSET fh:tenant:acme:metadata \
  company_name "Acme Corp" \
  contact_email "admin@acme.com" \
  plan "enterprise" \
  billing_id "cus_123456"

# Get all metadata
redis-cli HGETALL fh:tenant:acme:metadata

# Get specific field
redis-cli HGET fh:tenant:acme:metadata plan

# Remove field
redis-cli HDEL fh:tenant:acme:metadata deprecated_field

# Delete all metadata
redis-cli DEL fh:tenant:acme:metadata
```

#### `fh:tenant:{tenant_id}:created_at` (String)

Unix timestamp when the tenant was created.

```
Type: STRING
Value: Unix timestamp (seconds since epoch)
```

**Operations:**
```bash
# Set on tenant creation (use current timestamp)
redis-cli SET fh:tenant:acme:created_at "$(date +%s)"

# Get creation time
redis-cli GET fh:tenant:acme:created_at
```

#### `fh:tenant:{tenant_id}:updated_at` (String)

Unix timestamp of last tenant modification (routes, config, domains, etc.).

```
Type: STRING
Value: Unix timestamp (seconds since epoch)
Note: Should be updated by middleware on any tenant data change
```

**Operations:**
```bash
# Update on any change
redis-cli SET fh:tenant:acme:updated_at "$(date +%s)"

# Get last update time
redis-cli GET fh:tenant:acme:updated_at
```

#### `fh:tenant:{tenant_id}:status` (String)

Tenant lifecycle status (more granular than enabled/disabled).

```
Type: STRING
Values: "active" | "suspended" | "pending" | "archived"
Default: "active"
```

| Status | Routes Loaded | Can Modify | Use Case |
|--------|--------------|------------|----------|
| `active` | Yes | Yes | Normal operation |
| `suspended` | No | Yes | Billing issue, temporary block |
| `pending` | No | Yes | Awaiting verification |
| `archived` | No | No | Soft-delete, read-only |

**Operations:**
```bash
# Set status
redis-cli SET fh:tenant:acme:status "active"

# Suspend tenant (billing issue)
redis-cli SET fh:tenant:acme:status "suspended"

# Archive tenant (soft delete)
redis-cli SET fh:tenant:acme:status "archived"

# Get status
redis-cli GET fh:tenant:acme:status
```

---

### Domain Verification

Track which domains have been verified (DNS TXT record, file upload, etc.).

#### `fh:tenant:{tenant_id}:domains:verified` (Set)

Set of domains that have passed ownership verification.

```
Type: SET
Members: verified domain names
Note: Only verified domains should be allowed for route hosts in production
```

**Operations:**
```bash
# Mark domain as verified
redis-cli SADD fh:tenant:acme:domains:verified "acme.com"

# Check if domain is verified
redis-cli SISMEMBER fh:tenant:acme:domains:verified "acme.com"

# List verified domains
redis-cli SMEMBERS fh:tenant:acme:domains:verified

# Revoke verification
redis-cli SREM fh:tenant:acme:domains:verified "acme.com"
```

#### `fh:domain:{domain}:verified_at` (String)

Timestamp when domain was verified.

```
Type: STRING
Value: Unix timestamp
```

**Operations:**
```bash
# Record verification time
redis-cli SET fh:domain:acme.com:verified_at "$(date +%s)"

# Check when verified
redis-cli GET fh:domain:acme.com:verified_at
```

---

### API Keys

Allow tenants to have multiple API keys for programmatic access.

#### `fh:tenant:{tenant_id}:apikeys` (Set)

Set of API key IDs belonging to this tenant.

```
Type: SET
Members: API key IDs (UUIDs or similar)
```

**Operations:**
```bash
# Add API key ID
redis-cli SADD fh:tenant:acme:apikeys "key_abc123"

# List all API keys
redis-cli SMEMBERS fh:tenant:acme:apikeys

# Remove API key
redis-cli SREM fh:tenant:acme:apikeys "key_abc123"
```

#### `fh:apikey:{key_hash}` (String)

Reverse lookup from API key hash to tenant ID.

```
Type: STRING
Value: tenant_id
Note: Key should be hashed (SHA-256) before storage for security
```

**Operations:**
```bash
# Register API key (store hash, not raw key)
KEY_HASH=$(echo -n "raw_api_key_here" | sha256sum | cut -d' ' -f1)
redis-cli SET "fh:apikey:$KEY_HASH" "acme"

# Look up tenant by API key hash
redis-cli GET "fh:apikey:$KEY_HASH"

# Delete API key lookup
redis-cli DEL "fh:apikey:$KEY_HASH"
```

#### `fh:tenant:{tenant_id}:apikey:{key_id}` (Hash)

Metadata for a specific API key.

```
Type: HASH
Fields:
  - name: Human-readable key name
  - created_at: Unix timestamp
  - last_used: Unix timestamp of last use
  - scopes: Comma-separated permissions (e.g., "routes:read,routes:write")
```

**Operations:**
```bash
# Create API key metadata
redis-cli HSET fh:tenant:acme:apikey:key_abc123 \
  name "CI/CD Pipeline" \
  created_at "$(date +%s)" \
  last_used "0" \
  scopes "routes:read,routes:write,config:read"

# Update last used
redis-cli HSET fh:tenant:acme:apikey:key_abc123 last_used "$(date +%s)"

# Get key info
redis-cli HGETALL fh:tenant:acme:apikey:key_abc123

# Delete key metadata
redis-cli DEL fh:tenant:acme:apikey:key_abc123
```

---

### Usage Quotas

Set limits per tenant for resource usage.

#### `fh:tenant:{tenant_id}:quota` (Hash)

Tenant resource limits.

```
Type: HASH
Fields:
  - max_routes: Maximum number of routes
  - max_domains: Maximum number of owned domains
  - max_rps: Maximum requests per second
  - max_bandwidth_mb: Maximum monthly bandwidth in MB
  - max_apikeys: Maximum number of API keys
```

**Operations:**
```bash
# Set quotas (enterprise tier example)
redis-cli HSET fh:tenant:acme:quota \
  max_routes 100 \
  max_domains 50 \
  max_rps 10000 \
  max_bandwidth_mb 1048576 \
  max_apikeys 20

# Get all quotas
redis-cli HGETALL fh:tenant:acme:quota

# Get specific quota
redis-cli HGET fh:tenant:acme:quota max_routes

# Update single quota
redis-cli HSET fh:tenant:acme:quota max_rps 20000
```

---

### Audit Log

Track important tenant changes (last N events).

#### `fh:tenant:{tenant_id}:audit` (List)

Audit trail of tenant modifications.

```
Type: LIST
Max Size: 100 (trim after each push)
Order: LIFO (newest first)
```

**Event JSON Schema:**
```json
{
  "ts": 1702656000,
  "action": "route_added",
  "actor": "api_key:key_abc123",
  "ip": "192.168.1.100",
  "details": {
    "route_id": "api-v1",
    "host": "api.acme.com"
  }
}
```

**Actions:**
| Action | Description |
|--------|-------------|
| `tenant_created` | Tenant was created |
| `tenant_updated` | Tenant settings changed |
| `route_added` | Route was added |
| `route_updated` | Route was modified |
| `route_deleted` | Route was removed |
| `domain_added` | Domain was claimed |
| `domain_removed` | Domain was released |
| `domain_verified` | Domain ownership verified |
| `apikey_created` | API key was created |
| `apikey_deleted` | API key was revoked |
| `password_changed` | Master password changed |
| `status_changed` | Tenant status changed |

**Operations:**
```bash
# Add audit entry (and trim to 100)
redis-cli LPUSH fh:tenant:acme:audit \
  '{"ts":1702656000,"action":"route_added","actor":"api_key:key_abc123","details":{"route_id":"api-v1"}}'
redis-cli LTRIM fh:tenant:acme:audit 0 99

# Get recent events (last 10)
redis-cli LRANGE fh:tenant:acme:audit 0 9

# Get all events
redis-cli LRANGE fh:tenant:acme:audit 0 -1

# Count events
redis-cli LLEN fh:tenant:acme:audit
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
| `ws_sticky_enabled` | bool | false | Enable WebSocket sticky sessions |
| `ws_sticky_ttl_seconds` | u64 | 300 | Sticky session TTL after disconnect (30-3600) |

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

### AI Assistant Configuration

AI Assistant configuration for Claude API integration. Super-admin only.

| Key | Type | Description |
|-----|------|-------------|
| `fh:config:ai:api_key` | STRING | Claude API key (sk-ant-...) |
| `fh:config:ai:updated_at` | STRING | Unix timestamp when key was last updated |

**Example:**
```bash
# Check if API key is configured
redis-cli EXISTS fh:config:ai:api_key

# Get masked preview (for debugging only - key should stay secret)
redis-cli GET fh:config:ai:api_key | head -c 15

# Check when key was last updated
redis-cli GET fh:config:ai:updated_at
```

---

### License Keys

License keys control Yaimbo's feature availability and domain limits. The system supports a 30-day trial, auto-fetch from portal, and graceful degradation.

#### License Status Values

| Status | Description | Admin Impact | Site Impact |
|--------|-------------|--------------|-------------|
| `trial` | Within 30-day trial | Full access | None |
| `active` | Valid license | Full access | None |
| `expired` | Expired, within 14-day grace | Can't add domains/routes | None |
| `expiredNoGrace` | Expired, past grace period | Read-only | `X-Yaimbo-License: expired` header |
| `exceeded` | Domain limit exceeded | Can't add new domains | None |
| `unlicensed` | No license after trial | Read-only | `X-Yaimbo-License: unlicensed` header |
| `released` | License released from instance | Read-only | `X-Yaimbo-License: released` header |

#### `fh:license:status` (String)

Current license status. Read by fh-client for header injection.

```
Type: STRING
Values: trial|active|expired|expiredNoGrace|exceeded|unlicensed|released
Default: trial (for first 30 days)
```

**Operations:**
```bash
# Check current status
redis-cli GET fh:license:status

# Set status (typically done by fh-admin LicenseService)
redis-cli SET fh:license:status "active"
```

#### `fh:license:key` (String)

The raw license key (Ed25519 signed).

```
Type: STRING
Value: base64(JSON payload).base64(Ed25519 signature)
```

#### `fh:license:expires_at` (String)

License expiration timestamp.

```
Type: STRING
Value: Unix timestamp
```

#### `fh:license:max_domains` (String)

Maximum number of domains allowed by the license.

```
Type: STRING
Value: Integer as string
```

#### `fh:license:max_tenants` (String)

Maximum number of tenants allowed by the license. Value of 0 means unlimited (Agency tier).

```
Type: STRING
Value: Integer as string (0 = unlimited)
```

#### `fh:license:tier` (String)

License pricing tier. Determines features and limits.

```
Type: STRING
Value: free | personal | professional | business | agency
```

#### `fh:license:api_access` (String)

Whether REST API access is enabled for this license. Professional+ tiers have API access.

```
Type: STRING
Value: "true" | "false"
```

#### Email Notification Tracking

To prevent duplicate emails, sent timestamps are stored:

```
fh:license:email_sent:14      # 14-day warning sent
fh:license:email_sent:7       # 7-day warning sent
fh:license:email_sent:3       # 3-day warning sent
fh:license:email_sent:1       # 1-day warning sent
fh:license:email_sent:expired # Expiry notification sent
```

**Operations:**
```bash
# Check if 14-day warning was sent
redis-cli GET fh:license:email_sent:14

# Clear all sent flags (after license renewal)
redis-cli DEL fh:license:email_sent:14 fh:license:email_sent:7 \
  fh:license:email_sent:3 fh:license:email_sent:1 fh:license:email_sent:expired
```

#### License Update Notification

When the license status changes, publish to notify fh-client:

```bash
redis-cli PUBLISH fh:routes:updates '{"action":"license_updated"}'
```

fh-client will reload `fh:license:status` and update header injection behavior.

#### Auto-Fetch Mode Keys

For licenses that auto-fetch from the Yaimbo portal:

```
fh:license:id                  # STRING: License ID (UUID from portal)
fh:license:mode                # STRING: "auto" | "manual"
fh:license:portal_url          # STRING: Portal API URL
fh:license:last_fetch          # STRING: Unix timestamp of last fetch
fh:account:email               # STRING: Email from linked yaimbo account
fh:account:token               # STRING: JWT token from yaimbo-web portal
fh:account:refresh_token       # STRING: Refresh token for re-authentication
fh:account:customer_id         # STRING: Customer ID from yaimbo-web
fh:account:token_expires_at    # STRING: Token expiration timestamp
fh:access:users                # SET: Customer IDs authorized to access this instance
fh:access:user:{customer_id}   # HASH: User metadata (email, added_at, added_by)
```

**Operations:**
```bash
# Check activation mode
redis-cli GET fh:license:mode

# Check when license was last fetched
redis-cli GET fh:license:last_fetch

# Check stored account email
redis-cli GET fh:account:email

# List authorized users
redis-cli SMEMBERS fh:access:users

# Get user details
redis-cli HGETALL fh:access:user:uuid-123-abc
```

---

### Instance Access List

Controls which portal users can log in as super-admin on this instance.

#### `fh:access:users` (Set)

Set of customer IDs (UUIDs) that are authorized to access this instance.

```
Type: SET
Members: Portal customer IDs (UUIDs)
```

#### `fh:access:user:{customer_id}` (Hash)

Metadata for each authorized user.

```
Fields:
  email      # User's email address
  added_at   # Unix timestamp when added
  added_by   # Who added this user ("__setup__", "__migration__", or email)
```

**Operations:**
```bash
# Check if a customer is authorized
redis-cli SISMEMBER fh:access:users "uuid-123-abc"

# List all authorized users
redis-cli SMEMBERS fh:access:users

# Get user details
redis-cli HGETALL fh:access:user:uuid-123-abc

# Add a user (normally done via API)
redis-cli SADD fh:access:users "uuid-456-def"
redis-cli HMSET fh:access:user:uuid-456-def email "user@example.com" added_at "1704067200" added_by "admin@example.com"

# Remove a user (normally done via API)
redis-cli SREM fh:access:users "uuid-456-def"
redis-cli DEL fh:access:user:uuid-456-def
```

---

### Billing Configuration (Agency Tier)

Billing features for Agency tier customers to assign pricing and calculate monthly bills.

#### Billing Configuration Keys (Strings)

Billing configuration is stored as individual STRING keys rather than a single HASH.

| Key | Type | Description |
|-----|------|-------------|
| `fh:billing:enabled` | STRING | "true" \| "false" - Master billing toggle |
| `fh:billing:currency` | STRING | Currency code (USD, EUR, GBP) |
| `fh:billing:overage:bandwidth:enabled` | STRING | "true" \| "false" - Enable bandwidth overage billing |
| `fh:billing:overage:bandwidth:price` | STRING | Price per GB in cents |
| `fh:billing:overage:rps:enabled` | STRING | "true" \| "false" - Enable RPS overage billing |
| `fh:billing:overage:rps:price` | STRING | Price per 100 RPS in cents |
| `fh:billing:last_auto_archive` | STRING | Unix timestamp of last monthly auto-archive |

**Operations:**
```bash
# Check if billing is enabled
redis-cli GET fh:billing:enabled

# Set billing configuration
redis-cli SET fh:billing:enabled "true"
redis-cli SET fh:billing:currency "USD"
redis-cli SET fh:billing:overage:bandwidth:enabled "true"
redis-cli SET fh:billing:overage:bandwidth:price "10"  # 10 cents per GB

# Get all billing config
redis-cli MGET fh:billing:enabled fh:billing:currency \
  fh:billing:overage:bandwidth:enabled fh:billing:overage:bandwidth:price \
  fh:billing:overage:rps:enabled fh:billing:overage:rps:price
```

#### Billing Preset Pricing

Billing prices are stored in the quota presets (`fh:quota:presets`) via the `price_monthly` and `price_yearly` fields. See the [Quota Presets](#fhquotapresets-hash) section above for details.

#### `fh:billing:history:{year}:{month}` (Hash)

Archived monthly billing summary.

```
Fields:
  total_revenue    # Total revenue in cents
  tenant_count     # Number of tenants billed
  calculated_at    # Unix timestamp
  currency         # Currency code
```

#### `fh:billing:history:{year}:{month}:tenant:{id}` (Hash)

Per-tenant archived bill.

```
Fields:
  preset           # Preset level ("1", "2", "3", "4", or "custom")
  preset_price     # Preset price in cents
  bandwidth_used_gb        # GB used
  bandwidth_overage_charge # Overage charge in cents
  rps_peak         # Peak RPS observed
  rps_overage_charge       # Overage charge in cents
  total            # Total charge in cents
  calculated_at    # Unix timestamp
```

**Operations:**
```bash
# Get preset prices (from quota presets)
redis-cli HGETALL fh:quota:presets

# Get archived month summary
redis-cli HGETALL fh:billing:history:2026:01

# Get tenant's archived bill
redis-cli HGETALL fh:billing:history:2026:01:tenant:acme

# List all archived months
redis-cli KEYS "fh:billing:history:*" | grep -v tenant
```

#### `fh:billing:invoice_config` (Hash)

Invoice configuration for Agency tier customers.

```
Fields:
  company_name          # Company/agency name on invoices
  company_address       # Full business address
  company_email         # Contact email
  company_phone         # Contact phone
  tax_id                # Tax ID / VAT number
  logo_url              # Logo URL (optional)
  invoice_prefix        # Invoice number prefix (default: "INV-")
  payment_terms         # Payment terms (e.g., "Net 30")
  bank_name             # Bank name
  bank_account          # Account number
  bank_routing          # Routing/SWIFT code
  payment_instructions  # Custom payment notes
  footer_notes          # Default invoice footer text
  auto_send_emails      # "true" | "false" - auto-send on month end
```

**Operations:**
```bash
# Get invoice config
redis-cli HGETALL fh:billing:invoice_config

# Update invoice config
redis-cli HSET fh:billing:invoice_config company_name "Acme Corp"

# Enable auto-send
redis-cli HSET fh:billing:invoice_config auto_send_emails "true"
```

---

### Phone-Home Analytics

Optional anonymous usage analytics for product improvement. All phone-home functionality is opt-in.

#### `fh:config:phone_home:enabled` (String)

Whether phone-home reporting is enabled.

```
Type: STRING
Values: "true" | "false"
Default: "false"
```

**Operations:**
```bash
# Check if phone-home is enabled
redis-cli GET fh:config:phone_home:enabled

# Enable phone-home
redis-cli SET fh:config:phone_home:enabled "true"
```

#### `fh:config:phone_home:url` (String)

The phone-home endpoint URL.

```
Type: STRING
Default: https://portal.yaimbo.example.com/api/phone-home
```

#### `fh:config:phone_home:last_report` (String)

Unix timestamp of the last successful phone-home report.

```
Type: STRING
Value: Unix timestamp
```

**Operations:**
```bash
# Check when last report was sent
redis-cli GET fh:config:phone_home:last_report

# Manually reset (will trigger new report on next check)
redis-cli DEL fh:config:phone_home:last_report
```

#### Phone-Home Data Collected

When enabled, the following anonymous metrics are reported daily:

| Metric | Description |
|--------|-------------|
| `instance_id` | Anonymous UUID (not linked to customer data) |
| `license_id` | License ID (if present) |
| `license_status` | Current license status |
| `version` | Yaimbo version |
| `domains` | Number of configured domains |
| `tenants` | Number of tenants |
| `total_requests` | Total request count |
| `bytes_in`/`bytes_out` | Total bandwidth |
| `errors` | Total error count |
| `features.crs_enabled` | Whether WAF is enabled |
| `features.dos_enabled` | Whether DoS protection is enabled |
| `features.bot_protection_enabled` | Whether bot protection is enabled |

---

### Pub/Sub Channels

#### `fh:routes:updates` (Channel)

Notifies fh-client instances about configuration changes.

```
Type: PUB/SUB Channel
Default channel: fh:routes:updates (configurable via routes_channel)
```

**Message Format:**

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
| `whitelist_added` | `tenant_id`, `entry` | IP/CIDR added to global whitelist (cache invalidated) |
| `whitelist_removed` | `tenant_id`, `entry` | IP/CIDR removed from global whitelist (cache invalidated) |
| `tls_updated` | `domain` | Reload TLS certificate for domain |
| `tls_cert_updated` | `domain` | Reload TLS certificate for domain |
| `tls_removed` | `domain` | Remove TLS certificate from in-memory store |
| `tls_acme_request` | `domain`, `email` | Request new ACME/Let's Encrypt certificate |
| `tls_renew_request` | `domain` | Renew an ACME certificate |
| `license_updated` | - | Reload license status from Redis (for header injection) |
| `upstream_unhealthy` | `tenant_id`, `upstream_url` | Clear WebSocket sticky sessions for unhealthy upstream |
| `reload` | `tenant_id` | (Legacy) Reload routes for specific tenant |
| `reload_all` | - | Reload domain registry + clear all tenant caches |

**Domain-First Architecture:**

fh-client uses a domain-first, lazy-loading architecture:

1. **At startup**: Downloads domain registry (`fh:domain:*` keys) mapping domains to tenant IDs
2. **On request**: Looks up tenant by Host header in domain registry
3. **Lazy loading**: Tenant config/routes loaded on first request for that tenant
4. **Cache invalidation**: Pub/sub messages invalidate cached data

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

**Forced Tenant Mode:**

When `tenant.id` is set to a value other than "default" in `fh-client.config`, the proxy runs in **forced tenant mode**:
- Skips domain registry lookup
- Always uses the configured tenant ID
- Falls back to config file routes if Redis unavailable

**Operations:**
```bash
# Add a new domain
redis-cli SET fh:domain:newdomain.com "acme" NX
redis-cli SADD fh:tenant:acme:domains "newdomain.com"
redis-cli PUBLISH fh:routes:updates '{"action":"domain_added","domain":"newdomain.com","tenant_id":"acme"}'

# Remove a domain
redis-cli DEL fh:domain:olddomain.com
redis-cli SREM fh:tenant:acme:domains "olddomain.com"
redis-cli PUBLISH fh:routes:updates '{"action":"domain_removed","domain":"olddomain.com"}'

# Update tenant config/routes (invalidate cache, will be reloaded on next request)
redis-cli PUBLISH fh:routes:updates '{"action":"tenant_updated","tenant_id":"acme"}'

# Full reload (domain registry + clear all tenant caches)
redis-cli PUBLISH fh:routes:updates '{"action":"reload_all"}'
```

---

## Business Rules

These rules are enforced at the **middleware layer**, not by Redis itself. They are documented here for implementation reference.

### Rule 1: Tenant ID Format

Tenant IDs must be DNS-compatible to allow use in subdomains.

```
Pattern: ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$

Constraints:
- Lowercase letters (a-z), digits (0-9), and hyphens (-) only
- Cannot start or end with a hyphen
- Length: 1-63 characters (DNS label limit)
- Must be globally unique (enforced by fh:tenants set)

Valid:   acme, tenant-123, my-company, a, a1b2c3
Invalid: Acme, -tenant, tenant-, my_company, tenant.name
```

### Rule 2: Domain Uniqueness

Each domain can only belong to ONE tenant globally.

**Registration Flow (Middleware):**
```
1. SET fh:domain:{domain} {tenant_id} NX
   - If returns OK: domain claimed successfully
   - If returns nil: domain already owned by another tenant
2. Only if step 1 succeeds: SADD fh:tenant:{id}:domains {domain}
```

**Release Flow (Middleware):**
```
1. DEL fh:domain:{domain}
2. SREM fh:tenant:{id}:domains {domain}
```

### Rule 3: Route Host Validation

Route host patterns MUST match a domain owned by the tenant.

| Host Pattern | Ownership Requirement |
|--------------|----------------------|
| `api.acme.com` | Tenant must own `api.acme.com` OR `acme.com` |
| `*.acme.com` | Tenant must own `acme.com` |
| `*` (any host) | **FORBIDDEN** for normal tenants (system/default only) |

**Validation Logic:**
```
For exact host "sub.domain.tld":
  1. Check SISMEMBER fh:tenant:{id}:domains "sub.domain.tld"
  2. If not found, check SISMEMBER fh:tenant:{id}:domains "domain.tld"
  3. If neither found, REJECT route

For wildcard "*.domain.tld":
  1. Check SISMEMBER fh:tenant:{id}:domains "domain.tld"
  2. If not found, REJECT route

For "*" (any):
  1. Only allowed if tenant_id == "default" (system tenant)
  2. Otherwise, REJECT route
```

### Rule 4: Tenant Password Requirement

A tenant is invalid without a master password.

```
Validation:
  - fh:tenant:{id}:password MUST exist
  - Value must be a bcrypt hash (starts with $2b$ or $2a$)
  - Cost factor should be >= 12

On Authentication:
  - Hash provided password with bcrypt
  - Compare with stored hash
  - NEVER store or log plaintext passwords
```

### Rule 5: Tenant Status Enforcement

The `status` field controls tenant behavior.

| Status | Effect |
|--------|--------|
| `active` | Routes loaded, modifications allowed |
| `suspended` | Routes NOT loaded, modifications allowed (for admin recovery) |
| `pending` | Routes NOT loaded, modifications allowed (setup phase) |
| `archived` | Routes NOT loaded, modifications BLOCKED (read-only) |

**Middleware Checks:**
```
Before loading routes:
  - Check fh:tenant:{id}:status
  - Only load if status == "active"

Before any modification:
  - Check fh:tenant:{id}:status
  - Block if status == "archived"
```

### Rule 6: Domain Verification (Optional)

For production environments, routes should only use verified domains.

```
Verification Flow:
  1. Generate verification token for domain
  2. User adds DNS TXT record with token
  3. Middleware verifies DNS record
  4. On success:
     - SADD fh:tenant:{id}:domains:verified {domain}
     - SET fh:domain:{domain}:verified_at {timestamp}

Route Validation (strict mode):
  - Check SISMEMBER fh:tenant:{id}:domains:verified {host}
  - Reject if domain not verified
```

---

## Global IP Whitelist

The global IP whitelist allows IPs and CIDR ranges to bypass ALL blocking functionality. Whitelisted IPs skip:
- IP blocklist (exact, CIDR, session blocks)
- Bot protection (signature-based blocking)
- Auto-block (threshold-based blocking)
- Geo-blocking

The whitelist is checked **before** any blocking logic in the request flow.

### `fh:tenant:{tenant_id}:whitelist` (Set)

Set of whitelisted IPs and CIDR ranges.

```
Type: SET
Members: Whitelist entries in format "type:value"
Format: "ip:{address}" | "cidr:{network/prefix}"
```

**Entry Format:**

| Type | Format | Example | Description |
|------|--------|---------|-------------|
| `ip` | `ip:{address}` | `ip:192.168.1.100` | Single IPv4 or IPv6 address |
| `cidr` | `cidr:{network/prefix}` | `cidr:10.0.0.0/8` | CIDR range (IPv4 or IPv6) |

**Operations:**
```bash
# Add IP to whitelist
redis-cli SADD fh:tenant:acme:whitelist "ip:192.168.1.100"

# Add CIDR range to whitelist
redis-cli SADD fh:tenant:acme:whitelist "cidr:10.0.0.0/8"

# List whitelist entries
redis-cli SMEMBERS fh:tenant:acme:whitelist

# Remove entry
redis-cli SREM fh:tenant:acme:whitelist "ip:192.168.1.100"

# Check if entry exists
redis-cli SISMEMBER fh:tenant:acme:whitelist "ip:192.168.1.100"
```

### `fh:tenant:{tenant_id}:whitelist:metadata` (Hash)

Metadata for whitelist entries (notes, who added, when).

```
Type: HASH
Fields: entry -> JSON metadata
```

**Metadata JSON Schema:**
```json
{
  "added_at": "2024-01-15T10:30:00Z",
  "added_by": "admin",
  "note": "Office IP"
}
```

**Operations:**
```bash
# Get metadata for entry
redis-cli HGET fh:tenant:acme:whitelist:metadata "ip:192.168.1.100"

# Set metadata
redis-cli HSET fh:tenant:acme:whitelist:metadata "ip:192.168.1.100" \
  '{"added_at":"2024-01-15T10:30:00Z","added_by":"admin","note":"Office IP"}'
```

### Global Whitelist Pub/Sub

Whitelist changes are published to `fh:routes:updates`:

```json
{"action": "whitelist_added", "tenant_id": "acme", "entry": "ip:192.168.1.100"}
{"action": "whitelist_removed", "tenant_id": "acme", "entry": "ip:192.168.1.100"}
```

| Action | Fields | Description |
|--------|--------|-------------|
| `whitelist_added` | `tenant_id`, `entry` | IP/CIDR added to whitelist |
| `whitelist_removed` | `tenant_id`, `entry` | IP/CIDR removed from whitelist |

**Note:** fh-client invalidates the tenant cache on these events, causing the whitelist to be reloaded on the next request.

---

## WebSocket Sticky Sessions

WebSocket sticky sessions enable multi-instance fh-client deployments to maintain client-to-upstream affinity across reconnections. This feature stores routing state in Redis so any fh-client instance can route a reconnecting client to the same upstream server.

### Configuration

Enable via tenant config (see [Tenant Config](#fhtenanttenantidconfig-hash)):

```bash
# Enable sticky sessions with 5-minute TTL
redis-cli HSET fh:tenant:acme:config \
  ws_sticky_enabled "true" \
  ws_sticky_ttl_seconds 300
```

### `fh:tenant:{tenant_id}:ws:sticky:{ip_hash}` (String)

Maps a hashed client IP to an upstream server URL.

```
Type: STRING
Value: upstream_url (e.g., "http://backend1:8080")
TTL: ws_sticky_ttl_seconds (default 300s, refreshed during active connection)
```

**Key Generation:**
The `ip_hash` is SHA-256(tenant_id + client_ip)[0:16] - a 16-character hex string.

**Operations:**
```bash
# Check sticky mapping
redis-cli GET fh:tenant:acme:ws:sticky:a1b2c3d4e5f6g7h8

# Clear mapping (force re-selection on reconnect)
redis-cli DEL fh:tenant:acme:ws:sticky:a1b2c3d4e5f6g7h8

# Check TTL
redis-cli TTL fh:tenant:acme:ws:sticky:a1b2c3d4e5f6g7h8
```

### `fh:tenant:{tenant_id}:ws:sticky:upstream:{url_hash}` (Set)

Reverse index mapping an upstream URL to all client IPs routed to it. Used for efficient cleanup when an upstream becomes unhealthy.

```
Type: SET
Members: ip_hashes routed to this upstream
TTL: None (cleaned up when upstream removed or all IPs expire)
```

**Key Generation:**
The `url_hash` is SHA-256(upstream_url)[0:16].

**Operations:**
```bash
# List all IPs routed to an upstream
redis-cli SMEMBERS fh:tenant:acme:ws:sticky:upstream:f8e7d6c5b4a39281

# Check count
redis-cli SCARD fh:tenant:acme:ws:sticky:upstream:f8e7d6c5b4a39281
```

### Sticky Session Flow

1. **First WebSocket Connection:**
   - Client connects with IP 192.168.1.100
   - fh-client hashes: SHA-256("acme" + "192.168.1.100")[0:16] → "a1b2c3d4e5f6g7h8"
   - Selects upstream via round-robin: http://backend1:8080
   - Stores: `SET fh:tenant:acme:ws:sticky:a1b2c3d4e5f6g7h8 "http://backend1:8080" EX 300`
   - Adds to reverse index: `SADD fh:tenant:acme:ws:sticky:upstream:f8e7d6... a1b2c3d4e5f6g7h8`

2. **During Connection:**
   - TTL refreshed every 60 seconds while WebSocket is active

3. **Reconnection (within TTL):**
   - Client reconnects (same or different fh-client instance)
   - Looks up: `GET fh:tenant:acme:ws:sticky:a1b2c3d4e5f6g7h8`
   - Finds "http://backend1:8080", validates upstream is Healthy
   - Routes to same upstream, refreshes TTL

4. **Upstream Becomes Unhealthy:**
   - On next reconnect attempt, fh-client checks upstream health
   - If Suspected or Dead: clears mapping, selects new upstream
   - Mapping cleared: `DEL fh:tenant:acme:ws:sticky:a1b2c3d4e5f6g7h8`
   - Removed from reverse index: `SREM fh:tenant:acme:ws:sticky:upstream:f8e7d6... a1b2c3d4e5f6g7h8`

5. **TTL Expiration:**
   - After 5 minutes of no reconnection, mapping auto-expires
   - Next connection gets fresh upstream selection

### Health Policy

Sticky sessions only use **Healthy** upstreams. If the sticky upstream is:
- **Healthy**: Use it, refresh TTL
- **Suspected or Dead**: Clear mapping, select new healthy upstream

This aggressive policy ensures clients always get routed to working backends.

---

## HTTP Sticky Sessions

HTTP sticky sessions enable client-to-upstream affinity for normal HTTP/HTTPS requests. Unlike WebSocket sticky sessions, HTTP sticky is more permissive with health states and supports transparent failover.

### Configuration

Enable via tenant config (see [Tenant Config](#fhtenanttenantidconfig-hash)):

```bash
# Enable HTTP sticky sessions with 5-minute TTL
redis-cli HSET fh:tenant:acme:config \
  http_sticky_enabled "true" \
  http_sticky_ttl_seconds 300
```

| Field | Type | Default | Range | Description |
|-------|------|---------|-------|-------------|
| `http_sticky_enabled` | STRING | "false" | "true"/"false" | Enable HTTP sticky sessions |
| `http_sticky_ttl_seconds` | STRING | "300" | 30-86400 | Session TTL in seconds |

### `fh:tenant:{tenant_id}:http:sticky:{ip_hash}` (String)

Maps a hashed client IP to an upstream server URL.

```
Type: STRING
Value: upstream_url (e.g., "http://backend1:8080")
TTL: http_sticky_ttl_seconds (default 300s, refreshed on each request)
```

**Key Generation:**
The `ip_hash` is SHA-256(tenant_id + client_ip)[0:16] - a 16-character hex string.

**Operations:**
```bash
# Check sticky mapping
redis-cli GET fh:tenant:acme:http:sticky:a1b2c3d4e5f6g7h8

# Clear mapping (force re-selection on next request)
redis-cli DEL fh:tenant:acme:http:sticky:a1b2c3d4e5f6g7h8

# Check TTL
redis-cli TTL fh:tenant:acme:http:sticky:a1b2c3d4e5f6g7h8
```

### `fh:tenant:{tenant_id}:http:sticky:upstream:{url_hash}` (Set)

Reverse index mapping an upstream URL to all client IPs routed to it. Used for efficient cleanup when an upstream becomes unhealthy.

```
Type: SET
Members: ip_hashes routed to this upstream
TTL: None (cleaned up when upstream removed or all IPs expire)
```

**Key Generation:**
The `url_hash` is SHA-256(upstream_url)[0:16].

**Operations:**
```bash
# List all IPs routed to an upstream
redis-cli SMEMBERS fh:tenant:acme:http:sticky:upstream:f8e7d6c5b4a39281

# Check count
redis-cli SCARD fh:tenant:acme:http:sticky:upstream:f8e7d6c5b4a39281
```

### HTTP Sticky Session Flow

1. **First Request:**
   - Client sends request with IP 192.168.1.100
   - fh-client hashes: SHA-256("acme" + "192.168.1.100")[0:16] → "a1b2c3d4e5f6g7h8"
   - Selects upstream via round-robin: http://backend1:8080
   - Stores: `SET fh:tenant:acme:http:sticky:a1b2c3d4e5f6g7h8 "http://backend1:8080" EX 300`
   - Adds to reverse index: `SADD fh:tenant:acme:http:sticky:upstream:f8e7d6... a1b2c3d4e5f6g7h8`

2. **Subsequent Requests:**
   - Looks up: `GET fh:tenant:acme:http:sticky:a1b2c3d4e5f6g7h8`
   - Finds "http://backend1:8080", validates upstream is available
   - Routes to same upstream, refreshes TTL

3. **Upstream Becomes Dead:**
   - Request fails to sticky upstream
   - fh-client selects new upstream, updates mapping
   - Transparent failover - client sees successful response

4. **TTL Expiration:**
   - After 5 minutes of no requests, mapping auto-expires
   - Next request gets fresh upstream selection

### Health Policy (HTTP vs WebSocket)

HTTP sticky sessions use a **permissive** health policy, unlike WebSocket's aggressive policy:

| Upstream State | WebSocket Behavior | HTTP Behavior |
|----------------|-------------------|---------------|
| **Healthy** | Use it | Use it |
| **Suspected** | Clear mapping, select new | Use it (may recover) |
| **Dead** | Clear mapping, select new | Clear mapping, select new |

HTTP sticky allows Suspected upstreams because:
- HTTP requests are short-lived and can easily retry
- Suspected upstreams may recover quickly
- Only Dead upstreams trigger failover

### Failover with Sticky Mapping Update

Unlike WebSocket (which cannot failover), HTTP sticky supports transparent failover:

1. Request arrives for client with existing sticky mapping
2. Sticky upstream is tried first
3. If request fails and upstream becomes Dead:
   - New upstream selected via round-robin
   - Sticky mapping updated to new upstream
   - Request retried on new upstream
4. Client receives successful response (transparent failover)

---

## Bot Protection

Bot protection provides automated blocking of malicious requests using signature-based detection. Signatures are stored globally and enabled per-tenant.

### Global Signature Definitions

#### `fh:bot_signatures:{category_id}` (Hash)

Global signature definitions shared across all tenants. These define the detection rules for each category.

```
Type: HASH
Fields:
  - name: Human-readable category name
  - description: What this category blocks
  - performance: "low" | "medium" | "high" (impact on request latency)
  - ua_patterns: JSON array of User-Agent glob patterns
  - path_patterns: JSON array of path patterns
  - header_rules: JSON array of header conditions
  - methods: JSON array of HTTP methods to block (optional)
```

**Available Categories:**

| Category ID | Name | Performance | Description |
|-------------|------|-------------|-------------|
| `credential_probing` | Credential/Secret Probing | Low | Blocks .env, .git/config, wp-config.php |
| `security_scanners` | Security Scanners | Low | Blocks Nmap, zgrab, Censys, Nuclei |
| `headless_browsers` | Headless Browsers | Low | Blocks HeadlessChrome, PhantomJS, empty UA |
| `bot_frameworks` | Bot Frameworks | Medium | Blocks curl, python-requests, wget (may cause false positives) |
| `phpunit_rce` | PHPUnit RCE (CVE-2017-9841) | Low | Blocks eval-stdin.php exploits |
| `wordpress_attacks` | WordPress Attacks | Medium | Blocks wp-login brute force, xmlrpc |
| `path_traversal` | Path Traversal | High | Blocks ../, /etc/passwd |
| `api_discovery` | API/Endpoint Discovery | Low | Blocks /actuator, /swagger, /metrics |
| `admin_probing` | Admin Panel Discovery | Medium | Blocks /admin, /phpmyadmin, /login |
| `iot_device_probing` | Network/IoT Device Probing | Low | Blocks /sdk, /hnap1, router exploits |
| `shell_backdoor` | Shell/Backdoor Detection | Medium | Blocks /shell.php, /cmd, webshells |
| `protocol_anomalies` | Protocol Anomalies | High | Blocks missing Host/Accept headers |
| `header_anomalies` | Header Anomalies | Low | Blocks Via header (proxy), spoofed XFF, fake browser fingerprints |

**Pattern Types:**

| Pattern | Example | Description |
|---------|---------|-------------|
| Path exact | `"/.env"` | Exact path match |
| Path prefix | `"/admin/*"` | Path prefix (trailing /*) |
| Path contains | `"*phpunit*"` | Contains substring (wrapped in *) |
| UA glob | `"*zgrab*"` | Case-insensitive glob pattern |
| Header missing | `"!Accept-Language"` | Header must NOT be present |
| Header present | `"Cookie"` | Header must be present |
| Header equals | `"X-Bot: true"` | Header equals value |
| Header contains | `"User-Agent: *bot*"` | Header contains substring |
| Special: Browser fingerprint | `"@browser-missing-accept-language"` | Browser UA without Accept-Language |
| Special: Spoofed XFF | `"@xff-spoofed"` | XFF contains localhost/private IPs |

**Operations:**
```bash
# Bot signatures are automatically seeded during fh-admin setup wizard

# List all signature categories
redis-cli KEYS "fh:bot_signatures:*"

# Get signature definition
redis-cli HGETALL fh:bot_signatures:security_scanners

# Add/update a signature field
redis-cli HSET fh:bot_signatures:security_scanners ua_patterns \
  '["*Nmap*", "*zgrab*", "*Censys*"]'
```

---

### Per-Tenant Bot Protection Configuration

#### `fh:tenant:{tenant_id}:bot_protection:categories` (Set)

Set of enabled category IDs for this tenant.

```
Type: SET
Members: category IDs (e.g., "security_scanners", "credential_probing")
```

**Operations:**
```bash
# Enable categories for tenant
redis-cli SADD fh:tenant:acme:bot_protection:categories \
  "security_scanners" "credential_probing" "path_traversal"

# List enabled categories
redis-cli SMEMBERS fh:tenant:acme:bot_protection:categories

# Disable a category
redis-cli SREM fh:tenant:acme:bot_protection:categories "bot_frameworks"
```

#### `fh:tenant:{tenant_id}:bot_protection:whitelist` (Set)

Whitelist entries to exempt specific IPs, paths, or User-Agents from bot protection.

```
Type: SET
Members: Whitelist entries in format "type:value"
Format: "ip:{address}" | "path:{prefix}" | "ua:{pattern}"
```

**Operations:**
```bash
# Add whitelist entries
redis-cli SADD fh:tenant:acme:bot_protection:whitelist \
  "ip:10.0.0.1" \
  "path:/api/health" \
  "ua:MyLegitBot/*"

# List whitelist
redis-cli SMEMBERS fh:tenant:acme:bot_protection:whitelist

# Remove entry
redis-cli SREM fh:tenant:acme:bot_protection:whitelist "ip:10.0.0.1"
```

#### `fh:tenant:{tenant_id}:bot_protection:recent_blocks` (List)

Recent bot protection block events for debugging and display.

```
Type: LIST
Max Size: 100 (trimmed on insert)
Order: LIFO (newest first)
```

**Block Event JSON Schema:**
```json
{
  "ts": 1702656000,
  "ip": "203.0.113.45",
  "category": "security_scanners",
  "path": "/.git/config",
  "ua": "zgrab/0.x",
  "reason": "[security_scanners] User-Agent matches: zgrab/0.x"
}
```

**Operations:**
```bash
# Get recent blocks (last 10)
redis-cli LRANGE fh:tenant:acme:bot_protection:recent_blocks 0 9

# Get all recent blocks (up to 100)
redis-cli LRANGE fh:tenant:acme:bot_protection:recent_blocks 0 99
```

---

### Bot Protection Metrics

Metrics for bot blocks use the same summary-based architecture as other metrics.

#### Counters (INCRBY - Multi-Instance Safe)

| Key Pattern | Description |
|-------------|-------------|
| `fh:tenant:{id}:metrics:bot:total_blocked` | Total requests blocked by bot protection |
| `fh:tenant:{id}:metrics:bot:category:{cat}` | Blocks per category (e.g., security_scanners) |

**Operations:**
```bash
# Get total blocks
redis-cli GET fh:tenant:acme:metrics:bot:total_blocked

# Get blocks per category
redis-cli GET fh:tenant:acme:metrics:bot:category:security_scanners
```

#### Sorted Sets (Top N Tracking)

| Key Pattern | Description |
|-------------|-------------|
| `fh:tenant:{id}:metrics:bot:top_ips` | ZSET: IP → block count (top blocked IPs) |
| `fh:tenant:{id}:metrics:bot:top_paths` | ZSET: path → block count (top blocked paths) |

**Operations:**
```bash
# Get top 10 blocked IPs
redis-cli ZREVRANGE fh:tenant:acme:metrics:bot:top_ips 0 9 WITHSCORES

# Get top 10 blocked paths
redis-cli ZREVRANGE fh:tenant:acme:metrics:bot:top_paths 0 9 WITHSCORES

# Get block count for specific IP
redis-cli ZSCORE fh:tenant:acme:metrics:bot:top_ips "203.0.113.45"
```

---

### Bot Protection Pub/Sub

Bot protection configuration changes are published to `fh:routes:updates`:

```json
{"action": "bot_protection_updated", "tenant_id": "acme"}
{"action": "bot_category_toggled", "tenant_id": "acme", "category": "security_scanners", "enabled": true}
```

**Actions:**

| Action | Fields | Description |
|--------|--------|-------------|
| `bot_protection_updated` | `tenant_id` | Reload bot protection config for tenant |
| `bot_category_toggled` | `tenant_id`, `category`, `enabled` | Category enable/disable notification |

---

## OWASP CRS / WAF

The OWASP Core Rule Set (CRS) provides Web Application Firewall (WAF) protection using ModSecurity-compatible rules. Rules are parsed from the official CRS repository, stored globally, and evaluated per-tenant with configurable paranoia levels and modes.

### Evaluation Flow

```
Request arrives
      │
      ▼
┌─────────────────────────────────────────────────────────────────┐
│ WAF Phase 1: Headers Only (before body read)                    │
│ - Evaluate REQUEST_METHOD, REQUEST_URI, REQUEST_HEADERS         │
│ - Apply anomaly scoring                                         │
│ - Block if threshold exceeded (blocking mode)                   │
└──────────────────────┬──────────────────────────────────────────┘
                       │
                       ▼
┌─────────────────────────────────────────────────────────────────┐
│ WAF Phase 2: Headers + Body (after body buffered)               │
│ - Evaluate REQUEST_BODY, ARGS_POST, FILES                       │
│ - Accumulate with Phase 1 score                                 │
│ - Final block decision                                          │
└─────────────────────────────────────────────────────────────────┘
```

### Global CRS Database

#### `fh:crs:settings` (Hash)

Global CRS settings including version info and MaxMind-style metadata.

```
Type: HASH
Fields:
  - version: CRS version string (e.g., "4.7.0")
  - loaded_at: Unix timestamp when rules were loaded
  - rule_count: Total number of parsed rules
  - source_url: GitHub release URL used for download
  - seeded: "true" if pre-seeded during Docker build (all-in-one only)
```

**Operations:**
```bash
# Get CRS settings
redis-cli HGETALL fh:crs:settings

# Check loaded version
redis-cli HGET fh:crs:settings version
```

#### `fh:crs:status` (String)

Current CRS loading status for progress indication.

```
Type: STRING
Values: "not_configured" | "downloading" | "loading" | "ready" | "error"
```

**Operations:**
```bash
# Check status
redis-cli GET fh:crs:status
```

#### `fh:crs:progress` (String)

JSON progress details during download/load operations.

```
Type: STRING
Value: JSON object with progress details
```

**Schema:**
```json
{
  "phase": "downloading" | "parsing" | "loading",
  "current_file": "REQUEST-942-APPLICATION-ATTACK-SQLI.conf",
  "files_processed": 15,
  "files_total": 25,
  "rules_loaded": 450
}
```

#### `fh:crs:categories` (Set)

Set of all CRS category IDs loaded from rule files.

```
Type: SET
Members: Category IDs derived from rule file names
```

**Standard CRS Categories:**

| Category ID | Name | Rule Range | Description |
|-------------|------|------------|-------------|
| `sqli` | SQL Injection | 942xxx | SQL injection attacks |
| `xss` | Cross-Site Scripting | 941xxx | XSS vectors |
| `rce` | Remote Code Execution | 932xxx | Command injection |
| `lfi` | Local File Inclusion | 930xxx | Path traversal |
| `rfi` | Remote File Inclusion | 931xxx | Remote includes |
| `php` | PHP Attacks | 933xxx | PHP-specific attacks |
| `java` | Java Attacks | 944xxx | Java/Log4j attacks |
| `protocol` | Protocol Enforcement | 920xxx, 921xxx | HTTP violations |
| `scanner` | Scanner Detection | 913xxx | Security scanner detection |
| `session` | Session Fixation | 943xxx | Session attacks |

**Operations:**
```bash
# List all categories
redis-cli SMEMBERS fh:crs:categories
```

#### `fh:crs:category:{id}` (Hash)

Metadata for a single CRS category.

```
Type: HASH
Fields:
  - name: Human-readable category name
  - description: What this category protects against
  - rule_count: Number of rules in this category
  - paranoia_levels: JSON array of supported paranoia levels [1,2,3,4]
```

**Operations:**
```bash
# Get category info
redis-cli HGETALL fh:crs:category:sqli
```

#### `fh:crs:rules:{category}` (Hash)

Pre-compiled rules for a category, stored as JSON for fh-client loading.

```
Type: HASH
Fields: rule_id → JSON rule definition
```

**Rule JSON Schema:**
```json
{
  "id": "942100",
  "phase": 2,
  "variables": ["REQUEST_COOKIES", "ARGS", "REQUEST_BODY"],
  "operator": {"type": "detectSqli"},
  "transformations": ["urlDecodeUni", "lowercase"],
  "action": "block",
  "severity": "critical",
  "score": 5,
  "paranoia_level": 1,
  "category": "sqli",
  "message": "SQL Injection Attack Detected via libinjection",
  "chain_id": null
}
```

**Operations:**
```bash
# Get all SQLi rules
redis-cli HGETALL fh:crs:rules:sqli

# Get specific rule
redis-cli HGET fh:crs:rules:sqli 942100

# Count rules in category
redis-cli HLEN fh:crs:rules:sqli
```

---

### Per-Tenant CRS Configuration

#### `fh:tenant:{tenant_id}:crs:enabled` (String)

Whether CRS is enabled for this tenant.

```
Type: STRING
Values: "true" | "false"
Default: "false" (CRS must be explicitly enabled)
```

#### `fh:tenant:{tenant_id}:crs:mode` (String)

CRS evaluation mode for this tenant.

```
Type: STRING
Values: "off" | "warn" | "block"
Default: "warn" (log matches but don't block)
```

**Mode Descriptions:**

| Mode | Behavior | Use Case |
|------|----------|----------|
| `off` | No evaluation | Temporarily disable WAF |
| `warn` | Evaluate and log, never block | Testing, monitoring, false positive tuning |
| `block` | Evaluate and block on threshold | Production protection |

#### `fh:tenant:{tenant_id}:crs:paranoia_level` (String)

CRS paranoia level (1-4). Higher levels enable more rules but may cause false positives.

```
Type: STRING
Values: "1" | "2" | "3" | "4"
Default: "1" (minimum false positives)
```

**Paranoia Level Descriptions:**

| Level | Rules Active | False Positive Risk | Recommended For |
|-------|-------------|---------------------|-----------------|
| 1 | Core rules only | Very low | All sites (default) |
| 2 | + Stricter patterns | Low | Standard web apps |
| 3 | + Edge cases | Medium | High-security apps |
| 4 | + Aggressive matching | High | Maximum security |

#### `fh:tenant:{tenant_id}:crs:anomaly_threshold` (String)

Anomaly score threshold before blocking/warning.

```
Type: STRING
Values: Integer (default: "5")
```

Rules contribute scores (1-5 based on severity). When cumulative score exceeds threshold, request is blocked (block mode) or logged (warn mode).

#### `fh:tenant:{tenant_id}:crs:enabled_phases` (Set)

WAF evaluation phases enabled for this tenant.

```
Type: SET
Members: "1", "2", "3", "4"
Default: ["1", "2"] (request inspection only)
```

**Phase Descriptions:**

| Phase | Description | Default | Performance Impact |
|-------|-------------|---------|-------------------|
| 1 | Request headers inspection | Enabled | Minimal |
| 2 | Request body inspection | Enabled | Low |
| 3 | Response headers inspection | Disabled | Low |
| 4 | Response body inspection | Disabled | ~24% throughput reduction |

**Notes:**
- Phase 1 and 2 inspect incoming requests and are enabled by default
- Phase 3 and 4 inspect outgoing responses and are opt-in
- Phase 4 requires response body buffering which impacts performance
- Anomaly scores accumulate across all enabled phases

**Operations:**
```bash
# Enable Phase 3/4 for response inspection
redis-cli SADD fh:tenant:acme:crs:enabled_phases 3 4

# Check enabled phases
redis-cli SMEMBERS fh:tenant:acme:crs:enabled_phases

# Disable Phase 4 (keep 1, 2, 3)
redis-cli SREM fh:tenant:acme:crs:enabled_phases 4
```

#### `fh:tenant:{tenant_id}:crs:categories` (Set)

Enabled CRS categories for this tenant.

```
Type: SET
Members: Category IDs (e.g., "sqli", "xss", "rce")
Default: All categories enabled
```

**Operations:**
```bash
# Enable specific categories
redis-cli SADD fh:tenant:acme:crs:categories sqli xss rce lfi

# Disable a category
redis-cli SREM fh:tenant:acme:crs:categories protocol

# List enabled categories
redis-cli SMEMBERS fh:tenant:acme:crs:categories
```

#### `fh:tenant:{tenant_id}:crs:exclusions` (Set)

Rule IDs excluded from evaluation for this tenant.

```
Type: SET
Members: Rule IDs to skip (e.g., "942100", "941100")
```

Use for false positive tuning when a specific rule consistently triggers on legitimate traffic.

**Operations:**
```bash
# Exclude problematic rules
redis-cli SADD fh:tenant:acme:crs:exclusions 942100 942430

# List exclusions
redis-cli SMEMBERS fh:tenant:acme:crs:exclusions
```

#### `fh:tenant:{tenant_id}:crs:whitelist` (Set)

Path patterns exempted from CRS evaluation.

```
Type: SET
Members: Path patterns (e.g., "/api/webhook", "/admin/*")
```

**Operations:**
```bash
# Whitelist paths
redis-cli SADD fh:tenant:acme:crs:whitelist "/api/webhook" "/health"

# List whitelisted paths
redis-cli SMEMBERS fh:tenant:acme:crs:whitelist
```

#### `fh:tenant:{tenant_id}:crs:recent_blocks` (List)

Recent CRS block/warn events for debugging and display.

```
Type: LIST
Max Size: 100 (trimmed on insert)
Order: LIFO (newest first)
```

**Block Event JSON Schema:**
```json
{
  "ts": 1702656000,
  "ip": "203.0.113.45",
  "rule_id": "942100",
  "category": "sqli",
  "severity": "critical",
  "score": 5,
  "total_score": 5,
  "message": "SQL Injection Attack Detected via libinjection",
  "path": "/api/users",
  "matched_data": "' OR 1=1--",
  "mode": "block"
}
```

**Operations:**
```bash
# Get recent blocks (last 10)
redis-cli LRANGE fh:tenant:acme:crs:recent_blocks 0 9
```

---

### CRS Metrics

Metrics for CRS/WAF blocks use the same summary-based architecture as other metrics.

#### Counters (INCRBY - Multi-Instance Safe)

| Key Pattern | Description |
|-------------|-------------|
| `fh:tenant:{id}:metrics:crs:total_blocked` | Total requests blocked by CRS |
| `fh:tenant:{id}:metrics:crs:total_warned` | Total requests logged in warn mode |
| `fh:tenant:{id}:metrics:crs:category:{cat}` | Blocks per category (e.g., sqli, xss) |
| `fh:tenant:{id}:metrics:crs:rule:{rule_id}` | Blocks per specific rule |

**Operations:**
```bash
# Get total CRS blocks
redis-cli GET fh:tenant:acme:metrics:crs:total_blocked

# Get blocks per category
redis-cli GET fh:tenant:acme:metrics:crs:category:sqli

# Get blocks for specific rule
redis-cli GET fh:tenant:acme:metrics:crs:rule:942100
```

#### Sorted Sets (Top N Tracking)

| Key Pattern | Description |
|-------------|-------------|
| `fh:tenant:{id}:metrics:crs:top_ips` | ZSET: IP → block count (top blocked IPs) |
| `fh:tenant:{id}:metrics:crs:top_rules` | ZSET: rule_id → count (most triggered rules) |
| `fh:tenant:{id}:metrics:crs:top_paths` | ZSET: path → count (most attacked paths) |

**Operations:**
```bash
# Get top 10 blocked IPs
redis-cli ZREVRANGE fh:tenant:acme:metrics:crs:top_ips 0 9 WITHSCORES

# Get top 10 triggered rules
redis-cli ZREVRANGE fh:tenant:acme:metrics:crs:top_rules 0 9 WITHSCORES
```

---

### CRS Pub/Sub

CRS configuration changes are published to `fh:routes:updates`:

```json
{"action": "crs_rules_reloaded"}
{"action": "crs_config_updated", "tenant_id": "acme"}
{"action": "crs_category_toggled", "tenant_id": "acme", "category": "sqli", "enabled": false}
```

**Actions:**

| Action | Fields | Description |
|--------|--------|-------------|
| `crs_rules_reloaded` | (none) | Global CRS rules were reloaded; all clients should reload |
| `crs_config_updated` | `tenant_id` | Tenant CRS config changed (mode, paranoia, threshold) |
| `crs_category_toggled` | `tenant_id`, `category`, `enabled` | Category enable/disable for tenant |
| `crs_exclusion_added` | `tenant_id`, `rule_id` | Rule exclusion added |
| `crs_whitelist_added` | `tenant_id`, `path` | Path whitelist entry added |

---

## DoS Protection

DoS protection provides rate limiting and attack detection using sliding window counters, adaptive thresholds, and behavioral fingerprinting. The system operates at TIER 0.5 (after global RPS increment, before domain lookup) for maximum performance.

### Evaluation Flow

```
Request arrives
      │
      ▼
┌─────────────────────────────────────────────────────────────────┐
│ TIER 0: Global RPS Increment (<50ns)                            │
└──────────────────────┬──────────────────────────────────────────┘
                       │
                       ▼
┌─────────────────────────────────────────────────────────────────┐
│ TIER 0.5: DoS Protection (~200ns target)                        │
│ - Check blocked IPs cache (DashMap O(1))                        │
│ - Per-IP sliding window rate check                              │
│ - Per-tenant rate check                                         │
│ - Distributed attack fingerprint check                          │
│ - Slowloris detection                                           │
│ - Decision: Allow | Throttle | Block                            │
└──────────────────────┬──────────────────────────────────────────┘
                       │
                       ▼
┌─────────────────────────────────────────────────────────────────┐
│ TIER 1+: Existing logic (whitelist, blocks, WAF, etc.)          │
└─────────────────────────────────────────────────────────────────┘
```

### Global DoS Configuration

#### `fh:config:dos:defaults` (Hash)

Global default DoS settings that tenants inherit.

```
Type: HASH
Fields: Configuration key-value pairs
```

**Schema:**

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `enabled` | string | "true" | Enable DoS protection |
| `mode` | string | "block" | "off" \| "warn" \| "throttle" \| "block" |
| `ip_burst_limit` | string | "100" | Max requests per second per IP |
| `ip_sustained_limit` | string | "1000" | Max requests per minute per IP |
| `tenant_limit` | string | "10000" | Max RPS for entire tenant |
| `adaptive_enabled` | string | "true" | Learn normal traffic patterns using EMA |
| `slowloris_enabled` | string | "true" | Detect slow-read attacks |
| `ddos_detection_enabled` | string | "true" | Fingerprint clustering for DDoS |
| `auto_block_threshold` | string | "5" | Violations before auto-blocking |
| `auto_block_duration_secs` | string | "3600" | Auto-block duration in seconds |

**Operations:**
```bash
# Set global DoS defaults
redis-cli HSET fh:config:dos:defaults \
  enabled "true" \
  mode "block" \
  ip_burst_limit "100" \
  ip_sustained_limit "1000" \
  tenant_limit "10000"

# Get all DoS defaults
redis-cli HGETALL fh:config:dos:defaults
```

---

### Per-Tenant DoS Configuration

#### `fh:tenant:{tenant_id}:dos:config` (Hash)

Per-tenant DoS configuration (overrides defaults).

```
Type: HASH
Fields: Same as global defaults
```

**Operations:**
```bash
# Set tenant-specific DoS config
redis-cli HSET fh:tenant:acme:dos:config \
  enabled "true" \
  mode "block" \
  ip_burst_limit "200"

# Get tenant DoS config
redis-cli HGETALL fh:tenant:acme:dos:config
```

#### `fh:waf_test:{token}` (String, 30s TTL)

One-time token for a WAF rule test. fh-admin writes it and sends the same token in `X-FH-WAF-Test` to fh-client's internal port. fh-client deletes it, so it works once.

#### `fh:tenant:{tenant_id}:dos:blocked` (Set)

Currently blocked IPs for this tenant.

```
Type: SET
Members: IP addresses
```

**Operations:**
```bash
# Add blocked IP
redis-cli SADD fh:tenant:acme:dos:blocked "203.0.113.45"

# List blocked IPs
redis-cli SMEMBERS fh:tenant:acme:dos:blocked

# Remove blocked IP
redis-cli SREM fh:tenant:acme:dos:blocked "203.0.113.45"

# Check if IP is blocked
redis-cli SISMEMBER fh:tenant:acme:dos:blocked "203.0.113.45"
```

#### `fh:tenant:{tenant_id}:dos:blocked:meta:{ip}` (Hash)

Block metadata for a specific IP.

```
Type: HASH
Fields:
  - reason: Why the IP was blocked
  - blocked_at: Unix timestamp when blocked
  - expires_at: Unix timestamp when block expires
  - penalty_level: Progressive penalty level (0-4)
```

**Operations:**
```bash
# Get block metadata
redis-cli HGETALL fh:tenant:acme:dos:blocked:meta:203.0.113.45

# Set block with expiry
redis-cli HSET fh:tenant:acme:dos:blocked:meta:203.0.113.45 \
  reason "Rate limit exceeded" \
  blocked_at "$(date +%s)" \
  expires_at "$(($(date +%s) + 3600))" \
  penalty_level "1"
```

#### `fh:tenant:{tenant_id}:dos:attacks:history` (List)

Recent attack events for debugging and display.

```
Type: LIST
Max Size: 100 (trimmed on insert)
Order: LIFO (newest first)
```

**Attack Event JSON Schema:**
```json
{
  "ts": 1702656000,
  "ip": "203.0.113.45",
  "type": "http_flood",
  "severity": "high",
  "rps": 150,
  "fingerprint_cluster": 23,
  "action": "blocked"
}
```

**Operations:**
```bash
# Get recent attacks (last 10)
redis-cli LRANGE fh:tenant:acme:dos:attacks:history 0 9
```

---

### DoS Metrics

Metrics for DoS protection use the same summary-based architecture as other metrics.

#### Counters (INCRBY - Multi-Instance Safe)

| Key Pattern | Description |
|-------------|-------------|
| `fh:tenant:{id}:metrics:dos:blocked_count` | Total requests blocked by DoS protection |
| `fh:tenant:{id}:metrics:dos:throttled_count` | Total requests throttled (delayed) |

**Operations:**
```bash
# Get total DoS blocks
redis-cli GET fh:tenant:acme:metrics:dos:blocked_count

# Get total throttled requests
redis-cli GET fh:tenant:acme:metrics:dos:throttled_count
```

#### Sorted Sets (Top N Tracking)

| Key Pattern | Description |
|-------------|-------------|
| `fh:tenant:{id}:metrics:dos:top_offenders` | ZSET: IP → block count (top blocked IPs) |

**Operations:**
```bash
# Get top 10 blocked IPs
redis-cli ZREVRANGE fh:tenant:acme:metrics:dos:top_offenders 0 9 WITHSCORES

# Get block count for specific IP
redis-cli ZSCORE fh:tenant:acme:metrics:dos:top_offenders "203.0.113.45"
```

#### Lists

| Key Pattern | Max Size | Description |
|-------------|----------|-------------|
| `fh:tenant:{id}:metrics:dos:recent_blocks` | 100 | Recent blocks (JSON, LIFO) |

**Recent Block JSON Schema:**
```json
{
  "ts": 1702656000,
  "ip": "203.0.113.45",
  "reason": "burst_limit_exceeded",
  "penalty_level": 2,
  "duration_secs": 3600
}
```

---

### DoS Pub/Sub

DoS configuration changes are published to `fh:routes:updates`:

```json
{"action": "dos_config_updated", "tenant_id": "acme"}
{"action": "dos_ip_blocked", "tenant_id": "acme", "ip": "203.0.113.45", "reason": "Rate limit exceeded", "duration_secs": 3600}
{"action": "dos_ip_unblocked", "tenant_id": "acme", "ip": "203.0.113.45"}
{"action": "dos_attack_detected", "tenant_id": "acme", "type": "http_flood", "severity": "high"}
```

**Actions:**

| Action | Fields | Description |
|--------|--------|-------------|
| `dos_config_updated` | `tenant_id` | Tenant DoS config changed (mode, thresholds) |
| `dos_ip_blocked` | `tenant_id`, `ip`, `reason`, `duration_secs` | IP was blocked |
| `dos_ip_unblocked` | `tenant_id`, `ip` | IP was unblocked |
| `dos_attack_detected` | `tenant_id`, `type`, `severity` | Attack pattern detected |

---

## Trust System

The Trust System provides adaptive WAF threshold management to prevent false positive death spirals. It tracks IP reputation across WAF, DoS, and Bot protection systems, adjusting enforcement thresholds based on historical behavior.

### Trust Levels

| Level | Name | Threshold Adjustment | Description |
|-------|------|---------------------|-------------|
| 0 | Unknown | +0 (normal) | New IP, no history |
| 1 | Establishing | 0 (normal) | Building trust, <100 requests |
| 2 | Trusted | +5 (relaxed) | Established clean history |
| 3 | Suspect | -2 (strict) | Recent violations, recovering |
| 4 | Malicious | instant block | Confirmed attacker |

**Key Innovation:** Warnings don't decrease trust - only actual blocks do. This breaks the death spiral where false positives cascade into permanent blocks.

---

### Per-Tenant Trust Configuration

#### `fh:tenant:{tenant_id}:trust:config` (Hash)

Per-tenant trust system configuration.

```
Type: HASH
Fields: Configuration key-value pairs
```

**Schema:**

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `enabled` | string | "false" | Enable trust system |
| `level_0_adjustment` | string | "0" | Threshold adjustment for Unknown IPs |
| `level_1_adjustment` | string | "0" | Threshold adjustment for Establishing IPs |
| `level_2_adjustment` | string | "5" | Threshold adjustment for Trusted IPs (relaxed) |
| `level_3_adjustment` | string | "-2" | Threshold adjustment for Suspect IPs (strict) |
| `promote_threshold` | string | "100" | Clean requests required to become Trusted |
| `recovery_cooldown_secs` | string | "1800" | Seconds before Suspect can recover |
| `behavioral_enabled` | string | "true" | Use ConnectionProfile behavioral signals |
| `cross_system_enabled` | string | "true" | DoS/Bot violations affect trust |

**Operations:**
```bash
# Enable trust system for tenant
redis-cli HSET fh:tenant:acme:trust:config \
  enabled "true" \
  level_0_adjustment "3" \
  level_2_adjustment "5" \
  behavioral_enabled "true"

# Get tenant trust config
redis-cli HGETALL fh:tenant:acme:trust:config
```

---

### Trust Profile Data

#### `fh:tenant:{tenant_id}:trust:{ip_hash}` (Hash)

Per-IP trust profile tracking request history and trust level.

```
Type: HASH
TTL: 7200 seconds (2 hours) - refreshed on access
```

**Schema:**

| Field | Type | Description |
|-------|------|-------------|
| `level` | string | Current trust level (0-4) |
| `clean` | string | Count of clean requests (no WAF match) |
| `warned` | string | Count of warned requests (WAF match, not blocked) |
| `blocked` | string | Count of blocked requests |
| `last_violation` | string | Unix timestamp of last block |
| `last_request` | string | Unix timestamp of last request |
| `behavioral` | string | Behavioral adjustment score (-10 to +10) |

**Operations:**
```bash
# Get IP trust profile (ip_hash is internal hash of IP)
redis-cli HGETALL fh:tenant:acme:trust:abc123def

# Check trust level
redis-cli HGET fh:tenant:acme:trust:abc123def level

# Manually reset IP to Unknown
redis-cli HMSET fh:tenant:acme:trust:abc123def \
  level "0" \
  clean "0" \
  warned "0" \
  blocked "0" \
  last_violation "0" \
  behavioral "0"
```

---

### Trust Events

#### `fh:tenant:{tenant_id}:trust:events` (List)

Recent trust level change events for audit and monitoring.

```
Type: LIST
Max Length: 100 entries (LIFO, oldest trimmed)
```

**Entry Schema (JSON):**
```json
{
  "timestamp": 1704153600,
  "ip_masked": "192.168.1.xxx",
  "ip_hash": "abc123def",
  "previous_level": 2,
  "previous_level_name": "Trusted",
  "new_level": 3,
  "new_level_name": "Suspect",
  "trigger": "waf_block"
}
```

**Trigger Values:**
- `promotion` - Automatic promotion based on clean requests
- `waf_block` - WAF blocked a request
- `dos_block` - DoS protection blocked a request
- `bot_block` - Bot protection blocked a request
- `admin_reset` - Admin reset IP to Unknown
- `admin_set` - Admin manually set trust level

**Operations:**
```bash
# Get recent trust events
redis-cli LRANGE fh:tenant:acme:trust:events 0 49

# Get count of events
redis-cli LLEN fh:tenant:acme:trust:events
```

---

### Trust Pub/Sub

Trust system configuration updates are published to `fh:routes:updates`:

| Action | Fields | Description |
|--------|--------|-------------|
| `trust_config_updated` | `tenant_id` | Trust configuration was modified |
| `trust_level_set` | `tenant_id`, `ip_hash` | Trust level set by hand; proxies reload the profile |
| `trust_profile_reset` | `tenant_id`, `ip_hash` | Trust profile reset; proxies reload the profile |

**Example:**
```json
{"action": "trust_config_updated", "tenant_id": "acme"}
```

---

## AI Assistant (Professional+ Tier)

AI-powered WAF configuration assistant. Only available for Professional, Business, and Agency tier licenses.

### Configuration Keys

#### `fh:tenant:{tenant_id}:ai_assistant:enabled` (String)

Whether AI assistant is enabled for this tenant.

```
Type: STRING
Values: "true" | "false"
Default: "true" (for eligible tiers)
```

#### `fh:tenant:{tenant_id}:ai_assistant:mode` (String)

Default operation mode for AI assistant.

```
Type: STRING
Values: "plan" | "ask" | "auto"
Default: "plan"
```

| Mode | Description |
|------|-------------|
| `plan` | AI suggests changes but does not apply them (safest) |
| `ask` | AI proposes each change individually for confirmation |
| `auto` | AI applies changes automatically with safety limits |

### Session Keys

#### `fh:tenant:{tenant_id}:ai_assistant:sessions:{session_id}` (Hash)

Stores conversation state for an active AI session.

```
Type: HASH
TTL: 24 hours (extended on activity)
```

**Schema:**

| Field | Type | Description |
|-------|------|-------------|
| `messages` | JSON | Conversation history array |
| `pending_actions` | JSON | Unapplied AI recommendations |
| `started_at` | string | Unix timestamp when session started |
| `last_activity` | string | Unix timestamp of last interaction |

**Operations:**
```bash
# Get session data
redis-cli HGETALL fh:tenant:acme:ai_assistant:sessions:uuid-123

# Clear a session
redis-cli DEL fh:tenant:acme:ai_assistant:sessions:uuid-123
```

### History Key

#### `fh:tenant:{tenant_id}:ai_assistant:history` (List)

Audit trail of AI assistant interactions and actions.

```
Type: LIST
Max Length: 100 entries (LTRIM 0 99)
Order: LIFO (newest first via LPUSH)
```

**Entry Schema (JSON):**
```json
{
  "type": "analyze",
  "timestamp": 1704153600,
  "actor": "tenant:acme",
  "message": "Help reduce false positives",
  "mode": "plan",
  "pending_actions": 3,
  "applied_actions": 0
}
```

| Field | Description |
|-------|-------------|
| `type` | "analyze" or "apply" |
| `timestamp` | Unix timestamp |
| `actor` | Who initiated (tenant:id, user:id, apikey:id, super_admin) |
| `message` | User's original message (for analyze) |
| `mode` | Operation mode used |
| `pending_actions` | Count of recommendations generated |
| `applied_actions` | Count of actions applied |

**Operations:**
```bash
# Get recent history
redis-cli LRANGE fh:tenant:acme:ai_assistant:history 0 49

# Clear history
redis-cli DEL fh:tenant:acme:ai_assistant:history
```

### Proactive Monitoring Keys

AI proactive monitoring runs scheduled health checks and creates notifications for issues.

#### `fh:tenant:{tenant_id}:ai_assistant:proactive:enabled` (String)

Whether proactive monitoring is enabled.

```
Type: STRING
Values: "true" | "false"
Default: "true" (for Professional+ tiers)
```

#### `fh:tenant:{tenant_id}:ai_assistant:proactive:frequency` (String)

How often proactive analysis runs.

```
Type: STRING
Values: "hourly" | "daily" | "weekly"
Default: "daily"
```

#### `fh:tenant:{tenant_id}:ai_assistant:proactive:last_run` (String)

Unix timestamp of last proactive analysis.

```
Type: STRING
Value: Unix timestamp in milliseconds
```

#### `fh:tenant:{tenant_id}:ai_assistant:proactive:last_health_score` (String)

Health score from most recent analysis (0-100).

```
Type: STRING
Value: Integer 0-100
```

#### `fh:tenant:{tenant_id}:ai_assistant:proactive:history` (List)

History of proactive analysis results.

```
Type: LIST
Max Length: 30 entries (LTRIM 0 29)
Order: LIFO (newest first via LPUSH)
```

**Entry Schema (JSON):**
```json
{
  "health_score": 87,
  "issues": [
    {
      "severity": "warning",
      "category": "false_positive",
      "summary": "High false positive rate on /api/webhook",
      "details": "Rule 942100 triggered 847 times...",
      "suggested_action": "Consider excluding this rule"
    }
  ],
  "metrics_summary": {
    "blocks_24h": 1247,
    "false_positive_estimate": "medium",
    "attack_likelihood": "none"
  },
  "timestamp": "2026-01-22T06:00:00Z"
}
```

| Severity | Description |
|----------|-------------|
| `critical` | Urgent security risk or service disruption |
| `warning` | Should be addressed but not urgent |
| `info` | Optimization suggestions |

| Category | Description |
|----------|-------------|
| `false_positive` | Legitimate traffic being blocked |
| `attack` | Ongoing or recent attack detected |
| `config` | Suboptimal configuration settings |
| `trust` | Trust system anomalies |

**Operations:**
```bash
# Get proactive status
redis-cli GET fh:tenant:acme:ai_assistant:proactive:last_health_score

# Get history
redis-cli LRANGE fh:tenant:acme:ai_assistant:proactive:history 0 9
```

### AI Assistant Usage & Cost Tracking (Phase 3)

These keys track AI API usage and costs per tenant.

#### `fh:tenant:{tenant_id}:ai_assistant:usage:events` (List)

Recent usage events (max 1000, LIFO).

**Value:** JSON objects with usage data

```json
{
  "tenant_id": "acme",
  "model": "claude-sonnet-5-6",
  "input_tokens": 5000,
  "output_tokens": 1000,
  "cost_cents": 15,
  "request_type": "analyze",
  "timestamp": 1704153600000
}
```

#### `fh:tenant:{tenant_id}:ai_assistant:usage:{YYYY-MM}:*` (String Counters)

Monthly aggregated usage counters (using INCRBY for atomic updates).

| Key Pattern | Description |
|-------------|-------------|
| `fh:tenant:{id}:ai_assistant:usage:{month}:requests` | Total requests |
| `fh:tenant:{id}:ai_assistant:usage:{month}:input_tokens` | Total input tokens |
| `fh:tenant:{id}:ai_assistant:usage:{month}:output_tokens` | Total output tokens |
| `fh:tenant:{id}:ai_assistant:usage:{month}:cost_cents` | Total cost in cents |
| `fh:tenant:{id}:ai_assistant:usage:{month}:model:{model}:requests` | Requests per model |
| `fh:tenant:{id}:ai_assistant:usage:{month}:model:{model}:tokens` | Tokens per model |

**Example:** `fh:tenant:acme:ai_assistant:usage:2026-01:requests`

#### `fh:ai_assistant:usage:total:*` (String Counters)

Global usage totals (all tenants combined).

| Key Pattern | Description |
|-------------|-------------|
| `fh:ai_assistant:usage:total:requests` | Total requests |
| `fh:ai_assistant:usage:total:input_tokens` | Total input tokens |
| `fh:ai_assistant:usage:total:output_tokens` | Total output tokens |
| `fh:ai_assistant:usage:total:cost_cents` | Total cost in cents |

### AI Assistant Model Routing (Phase 4)

#### `fh:tenant:{tenant_id}:ai_assistant:model_routing` (String)

Model routing configuration for a tenant.

**Value:** JSON configuration

```json
{
  "simple_model": "claude-3-5-haiku-20241022",
  "standard_model": "claude-sonnet-5-6",
  "complex_model": "claude-opus-5-6",
  "auto_route_enabled": true
}
```

**Notes:**
- Simple queries (lookups, status) use cheaper Haiku model
- Standard queries use default Sonnet model
- Complex queries (debugging, analysis) use more capable model
- Auto-routing can be disabled to always use standard model

### AI Assistant Feedback Learning (Phase 4)

These keys track feedback on AI suggestions for improving recommendations.

#### `fh:tenant:{tenant_id}:ai_assistant:feedback` (List)

Recent feedback events (max 1000, LIFO).

**Value:** JSON objects with feedback data

```json
{
  "action_id": "uuid",
  "tenant_id": "acme",
  "tool": "exclude_rule",
  "outcome": "accepted",
  "modification_details": null,
  "timestamp": 1704153600000
}
```

#### `fh:tenant:{tenant_id}:ai_assistant:feedback:*` (String Counters)

Per-tenant feedback aggregates.

| Key Pattern | Description |
|-------------|-------------|
| `fh:tenant:{id}:ai_assistant:feedback:total:accepted` | Accepted suggestions |
| `fh:tenant:{id}:ai_assistant:feedback:total:rejected` | Rejected suggestions |
| `fh:tenant:{id}:ai_assistant:feedback:total:modified` | Modified suggestions |
| `fh:tenant:{id}:ai_assistant:feedback:tool:{tool}:suggested` | Times tool was suggested |
| `fh:tenant:{id}:ai_assistant:feedback:tool:{tool}:accepted` | Times tool was accepted |
| `fh:tenant:{id}:ai_assistant:feedback:tool:{tool}:rejected` | Times tool was rejected |

#### `fh:ai_assistant:feedback:*` (String Counters)

Global feedback totals (all tenants combined).

| Key Pattern | Description |
|-------------|-------------|
| `fh:ai_assistant:feedback:total:accepted` | Total accepted |
| `fh:ai_assistant:feedback:total:rejected` | Total rejected |
| `fh:ai_assistant:feedback:total:modified` | Total modified |
| `fh:ai_assistant:feedback:tool:{tool}:suggested` | Global tool suggestion count |
| `fh:ai_assistant:feedback:tool:{tool}:accepted` | Global tool acceptance count |
| `fh:ai_assistant:feedback:tool:{tool}:rejected` | Global tool rejection count |

**Common Usage Examples:**
```bash
# Get tenant monthly usage
redis-cli GET fh:tenant:acme:ai_assistant:usage:2026-01:requests
redis-cli GET fh:tenant:acme:ai_assistant:usage:2026-01:cost_cents

# Get model routing config
redis-cli GET fh:tenant:acme:ai_assistant:model_routing

# Get feedback stats
redis-cli GET fh:tenant:acme:ai_assistant:feedback:total:accepted
redis-cli GET fh:tenant:acme:ai_assistant:feedback:total:rejected

# Get global usage
redis-cli GET fh:ai_assistant:usage:total:cost_cents

# Get recent feedback events
redis-cli LRANGE fh:tenant:acme:ai_assistant:feedback 0 49
```

---

## Metrics Data Model

Metrics use a **summary-based architecture** with multi-instance support. Each fh-client instance:
- Uses `INCRBY` for shared counters (multi-instance safe, auto-aggregates)
- Uses `SET` with TTL for per-instance gauges (fh-admin aggregates via SCAN)
- Flushes every 100ms regardless of RPS (~89 commands per flush)
- Collection never blocks requests (fire-and-forget semantics)

### Per-Tenant Metrics

All tenant metrics follow the pattern:
```
fh:tenant:{tenant_id}:metrics:{metric_name}
```

#### Counters (INCRBY - Multi-Instance Safe)

| Key Pattern | Description |
|-------------|-------------|
| `fh:tenant:{id}:metrics:requests` | Total requests |
| `fh:tenant:{id}:metrics:status:1xx` | 1xx response count |
| `fh:tenant:{id}:metrics:status:2xx` | 2xx response count |
| `fh:tenant:{id}:metrics:status:3xx` | 3xx response count |
| `fh:tenant:{id}:metrics:status:4xx` | 4xx response count |
| `fh:tenant:{id}:metrics:status:5xx` | 5xx response count |
| `fh:tenant:{id}:metrics:bytes:in` | Total bytes received |
| `fh:tenant:{id}:metrics:bytes:out` | Total bytes sent |
| `fh:tenant:{id}:metrics:latency:sum` | Sum of response times (ms) |
| `fh:tenant:{id}:metrics:latency:count` | Request count for averaging |
| `fh:tenant:{id}:metrics:errors:proxy` | Proxy error count (5xx) |
| `fh:tenant:{id}:metrics:peak_rps` | Peak 1-min RPS (updated by auto_upgrade_service) |

#### Billing Cycle Keys (for monthly bandwidth tracking)

| Key Pattern | Description |
|-------------|-------------|
| `fh:tenant:{id}:billing_cycle_start` | Unix timestamp of current billing cycle start |
| `fh:tenant:{id}:billing_cycle_bytes_in` | bytes:in counter value at cycle start |
| `fh:tenant:{id}:billing_cycle_bytes_out` | bytes:out counter value at cycle start |
| `fh:tenant:{id}:last_quota_breach` | Unix timestamp of last RPS/bandwidth breach (blocks downgrade for 30 days) |

#### Per-Instance Gauges (SET with TTL)

Connection gauges are stored per-instance to support multi-instance deployments:

| Key Pattern | TTL | Description |
|-------------|-----|-------------|
| `fh:tenant:{id}:metrics:instance:{uuid}:connections` | 30s | Instance connection count |
| `fh:tenant:{id}:metrics:instance:{uuid}:websockets` | 30s | Instance WebSocket count |

**Instance Lifecycle:**
- UUID generated at instance startup
- Keys auto-expire when instance stops (30s TTL)
- fh-admin aggregates all instances via `SCAN + SUM`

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

#### Counters (INCRBY - Multi-Instance Safe)

| Key | Description |
|-----|-------------|
| `fh:metrics:total:requests` | Total requests (sum of all status codes) |
| `fh:metrics:total:errors` | Total errors |
| `fh:metrics:total:status:1xx` | Global 1xx responses |
| `fh:metrics:total:status:2xx` | Global 2xx responses |
| `fh:metrics:total:status:3xx` | Global 3xx responses |
| `fh:metrics:total:status:4xx` | Global 4xx responses |
| `fh:metrics:total:status:5xx` | Global 5xx responses |
| `fh:metrics:total:bytes:in` | Global bytes received |
| `fh:metrics:total:bytes:out` | Global bytes sent |
| `fh:metrics:total:latency:sum` | Global latency sum (ms) |
| `fh:metrics:total:latency:count` | Global latency count |

#### Per-Instance Gauges (SET with TTL)

| Key Pattern | TTL | Description |
|-------------|-----|-------------|
| `fh:metrics:instance:{uuid}:connections` | 30s | Instance connection count |
| `fh:metrics:instance:{uuid}:websockets` | 30s | Instance WebSocket count |
| `fh:metrics:instance:{uuid}:heartbeat` | 30s | Instance liveness (unix timestamp) |

#### Health Indicator

| Key | TTL | Description |
|-----|-----|-------------|
| `fh:metrics:health` | 30s | Always "ok" (simplified from old tier system) |

---

### Multi-Instance Aggregation

When running multiple fh-client instances:

1. **Counters** use `INCRBY` - all instances contribute to the same totals atomically
2. **RPS/EPS** is computed by fh-admin from counter deltas (inherently multi-instance safe)
3. **Gauges** use per-instance keys - fh-admin aggregates via `SCAN + MGET + SUM`

```
Example with 3 instances:

fh:metrics:instance:uuid-1:connections = 50
fh:metrics:instance:uuid-2:connections = 30
fh:metrics:instance:uuid-3:connections = 20
                                         ──
Total connections (aggregated by fh-admin) = 100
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

### Connection Profiles (Per-IP Behavioral Tracking)

Track per-IP behavioral patterns for bot detection and traffic analysis. Profiles are stored in a memory-bounded cache (10,000 IPs max, 1-hour TTL) and flushed to Redis every 100ms.

#### `fh:tenant:{id}:metrics:ips:requests` (Sorted Set)

Sorted set of IP addresses ranked by total request count. Enables efficient "top N by requests" queries.

```
Type: SORTED SET (ZSET)
Member: IP address (string)
Score: Total request count (float64)
Updated: ZINCRBY on each flush (delta-based)
```

**Operations:**
```bash
# Get top 10 IPs by requests
redis-cli ZREVRANGE fh:tenant:acme:metrics:ips:requests 0 9 WITHSCORES

# Get total tracked IPs
redis-cli ZCARD fh:tenant:acme:metrics:ips:requests

# Get request count for specific IP
redis-cli ZSCORE fh:tenant:acme:metrics:ips:requests "203.0.113.45"
```

#### `fh:tenant:{id}:metrics:ips:errors` (Sorted Set)

Sorted set of IP addresses ranked by total error count (4xx + 5xx). Enables "top N by errors" queries.

```
Type: SORTED SET (ZSET)
Member: IP address (string)
Score: Total error count (float64)
Updated: ZINCRBY on each flush (delta-based)
```

**Operations:**
```bash
# Get top 10 IPs by errors
redis-cli ZREVRANGE fh:tenant:acme:metrics:ips:errors 0 9 WITHSCORES
```

#### `fh:tenant:{id}:metrics:ips:profile:{ip}` (String)

Full behavioral profile for an IP address, stored as JSON.

```
Type: STRING (JSON)
TTL: 7200 seconds (2 hours)
Updated: SET on each flush (full snapshot)
```

**Profile JSON Schema:**

```json
{
  "first_seen": 1702656000,
  "last_seen": 1702659600,
  "requests": 15420,
  "errors_4xx": 23,
  "errors_5xx": 0,
  "status_1xx": 0,
  "status_2xx": 15200,
  "status_3xx": 197,
  "status_4xx": 23,
  "status_5xx": 0,
  "bytes_in": 1048576,
  "bytes_out": 52428800,
  "user_agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36",
  "ua_consistent": true,
  "unique_ua_count": 1,
  "is_known_bot": false,
  "header_fingerprint": 7,
  "has_accept_language": true,
  "has_referer": true,
  "requests_per_minute": 8.5,
  "burst_detected": false,
  "top_routes": [
    {"route_id": "api-v1", "path": "/api/v1/users", "count": 8420},
    {"route_id": "api-v1", "path": "/api/v1/products", "count": 3200}
  ],
  "unique_paths": 47,
  "robots_txt_accessed": false,
  "sitemap_accessed": false,
  "top_params": [
    {"name": "page", "count": 5200},
    {"name": "limit", "count": 5200}
  ],
  "unique_params": 12,
  "headers_seen": ["Accept", "Accept-Encoding", "Accept-Language", "Host", "User-Agent"],
  "header_count": 5,
  "unusual_headers": false
}
```

**Profile Fields:**

| Field | Type | Description |
|-------|------|-------------|
| `first_seen` | u64 | Unix timestamp when IP first appeared |
| `last_seen` | u64 | Unix timestamp of last request |
| `requests` | u64 | Total request count |
| `errors_4xx` | u64 | Client error count (400-499) |
| `errors_5xx` | u64 | Server error count (500-599) |
| `status_1xx` | u64 | Informational responses |
| `status_2xx` | u64 | Success responses |
| `status_3xx` | u64 | Redirect responses |
| `status_4xx` | u64 | Client errors (same as errors_4xx) |
| `status_5xx` | u64 | Server errors (same as errors_5xx) |
| `bytes_in` | u64 | Total bytes received |
| `bytes_out` | u64 | Total bytes sent |
| `user_agent` | string | Primary User-Agent (max 256 chars) |
| `ua_consistent` | bool | True if UA never changed |
| `unique_ua_count` | u64 | Count of distinct UAs seen |
| `is_known_bot` | bool | UA contains bot/crawler/spider |
| `header_fingerprint` | u32 | Bitfield of common headers present |
| `has_accept_language` | bool | Accept-Language header present |
| `has_referer` | bool | Referer header present |
| `requests_per_minute` | f64 | Average request rate |
| `burst_detected` | bool | True if >10 req/sec detected |
| `top_routes` | array | Top 10 routes by request count |
| `unique_paths` | u64 | Count of distinct paths accessed |
| `robots_txt_accessed` | bool | Accessed /robots.txt |
| `sitemap_accessed` | bool | Accessed /sitemap* |
| `top_params` | array | Top 10 query param names |
| `unique_params` | u64 | Count of distinct param names |
| `headers_seen` | array | List of header names (max 50) |
| `header_count` | u64 | Total unique headers observed |
| `unusual_headers` | bool | Non-standard headers detected |

**Header Fingerprint Bitfield:**

| Bit | Value | Header |
|-----|-------|--------|
| 0 | 0x01 | Accept-Language |
| 1 | 0x02 | Accept-Encoding |
| 2 | 0x04 | Referer |
| 3 | 0x08 | Cookie |
| 4 | 0x10 | DNT |
| 5 | 0x20 | Sec-Fetch-* |
| 6 | 0x40 | Origin |

**Operations:**
```bash
# Get full profile for IP
redis-cli GET "fh:tenant:acme:metrics:ips:profile:203.0.113.45"

# Delete profile (auto-expires after 2h anyway)
redis-cli DEL "fh:tenant:acme:metrics:ips:profile:203.0.113.45"
```

#### Memory Management

Connection profiles use a memory-bounded cache in fh-client:

| Parameter | Value | Description |
|-----------|-------|-------------|
| Max IPs | 10,000 | Maximum profiles in memory cache |
| Idle TTL | 1 hour | Evicted from cache if no requests |
| Redis TTL | 2 hours | Profiles persist longer than cache for debugging |
| Eviction | LRU | Oldest by idle time evicted when at capacity |

**Cache Eviction:**
1. **Background task (60s)**: Removes entries idle > 1 hour
2. **On insert (at capacity)**: Evicts single oldest entry to make room

---

## Key Reference

### Complete Key Hierarchy

```
fh:
├── tenants                                    # SET: All tenant IDs
├── routes:updates                             # CHANNEL: Route reload notifications
│
│ # Global Defaults (Super-Admin Only)
├── config:defaults                            # HASH: Global LB config defaults
├── config:dos:defaults                        # HASH: Global DoS protection defaults
├── config:server_ip                           # STRING: Cached public IP for DNS verification (TTL 300s)
│
│ # Subscription Plans (Super-Admin manages, all users read)
├── plans                                      # SET: All plan IDs
├── plan:{id}                                  # HASH: Plan definition
│   ├── name                                   # Display name
│   ├── description                            # Plan description
│   ├── quotas                                 # JSON: {max_routes, max_domains, max_rps, ...}
│   ├── price_monthly                          # Cents (0=free, -1=custom)
│   ├── price_yearly                           # Cents (optional)
│   ├── features                               # JSON array of feature strings
│   ├── badge                                  # Optional badge text ("Popular")
│   ├── selectable                             # "true" or "false"
│   ├── display_order                          # Sort order (lower=first)
│   ├── created_at                             # Unix timestamp
│   └── updated_at                             # Unix timestamp
│
│ # Quota Presets (Super-Admin editable, 4 fixed levels for agency billing)
├── quota:presets                              # HASH: Preset levels 1-4 → JSON
│   ├── 1                                      # JSON: {name, max_domains, max_rps, max_bandwidth, price_monthly, price_yearly}
│   ├── 2                                      # JSON: {name, max_domains, max_rps, max_bandwidth, price_monthly, price_yearly}
│   ├── 3                                      # JSON: {name, max_domains, max_rps, max_bandwidth, price_monthly, price_yearly}
│   └── 4                                      # JSON: {name, max_domains, max_rps, max_bandwidth, price_monthly, price_yearly}
│
│ # Notifications (Super-Admin only, auto-upgrade alerts)
├── notifications:
│   ├── pending                                # LIST: Notification IDs (FIFO order)
│   └── unread_count                           # STRING: Count of unread notifications
├── notification:{id}                          # HASH: Individual notification data
│   ├── id                                     # Notification UUID
│   ├── type                                   # "auto_upgrade" | "quota_warning" | "quota_exceeded"
│   ├── tenant_id                              # Affected tenant ID
│   ├── tenant_name                            # Tenant display name (cached)
│   ├── old_plan                               # Previous plan (for upgrades)
│   ├── new_plan                               # New plan (for upgrades)
│   ├── reason                                 # Upgrade reason (e.g., "rps_exceeded")
│   ├── timestamp                              # Unix timestamp
│   └── read                                   # "true" | "false"
│
│ # GeoIP Database (Super-Admin Only)
├── geo:
│   ├── settings                               # HASH: MaxMind credentials
│   │   ├── account_id                         # MaxMind account ID
│   │   ├── license_key                        # MaxMind license key (encrypted)
│   │   ├── last_updated                       # Unix timestamp of last update
│   │   ├── country_version                    # Country database version
│   │   └── asn_version                        # ASN database version
│   ├── country:v4                             # ZSET: IPv4 country ranges (score=end_ip)
│   ├── country:v6                             # ZSET: IPv6 country ranges
│   ├── asn:v4                                 # ZSET: IPv4 ASN ranges
│   ├── asn:v6                                 # ZSET: IPv6 ASN ranges
│   ├── status                                 # STRING: ready|loading|error|not_configured
│   └── error                                  # STRING: Last error message
│
│ # AI Assistant Configuration (Super-Admin Only)
├── config:ai:
│   ├── api_key                                # STRING: Claude API key (sk-ant-...)
│   └── updated_at                             # STRING: Unix timestamp of last update
│
│ # Bot Protection Signatures (Global, Super-Admin Only)
├── bot_signatures:{category_id}               # HASH: Signature definition
│   ├── name                                   # Display name
│   ├── description                            # What this category blocks
│   ├── performance                            # "low" | "medium" | "high"
│   ├── ua_patterns                            # JSON array of UA glob patterns
│   ├── path_patterns                          # JSON array of path patterns
│   ├── header_rules                           # JSON array of header conditions
│   └── methods                                # JSON array of blocked methods
│
│ # OWASP CRS / WAF (Global, Super-Admin Only)
├── crs:
│   ├── settings                               # HASH: version, loaded_at, rule_count
│   ├── status                                 # STRING: not_configured|downloading|loading|ready|error
│   ├── progress                               # STRING (JSON): Loading progress details
│   ├── categories                             # SET: All category IDs
│   ├── category:{id}                          # HASH: Category metadata
│   │   ├── name                               # Display name
│   │   ├── description                        # What this category protects against
│   │   ├── rule_count                         # Number of rules
│   │   └── paranoia_levels                    # JSON array [1,2,3,4]
│   ├── rules:{category}                       # HASH: rule_id → JSON rule definition
│   ├── rule:{rule_id}:tier                    # STRING: "essential" | "balanced" | "comprehensive"
│   ├── rule:{rule_id}:cost                    # STRING: Numeric operator cost value
│   ├── stats:essential_count                  # STRING: Count of essential tier rules
│   ├── stats:balanced_count                   # STRING: Count of balanced tier rules
│   ├── stats:comprehensive_count              # STRING: Count of comprehensive tier rules
│   ├── stats:phase1_count                     # STRING: Count of phase 1 (request headers) rules
│   ├── stats:phase2_count                     # STRING: Count of phase 2 (request body) rules
│   ├── stats:phase3_count                     # STRING: Count of phase 3 (response headers) rules
│   ├── stats:phase4_count                     # STRING: Count of phase 4 (response body) rules
│   └── presets                                # HASH: preset_id → JSON preset definition
│
├── domain:{domain}                            # STRING: tenant_id (ownership)
├── domain:{domain}:verified_at                # STRING: Unix timestamp
├── domain:{domain}:verify:token               # STRING: Pending verification token
├── domain:{domain}:tls:mode                   # STRING: "off" | "acme" | "custom"
├── domain:{domain}:tls:status                 # STRING: "pending" | "active" | "expired" | "error"
├── domain:{domain}:tls:cert                   # STRING: PEM certificate (base64)
├── domain:{domain}:tls:key                    # STRING: PEM private key (base64)
├── domain:{domain}:tls:chain                  # STRING: PEM certificate chain (optional)
├── domain:{domain}:tls:expires_at             # STRING: Unix timestamp
├── domain:{domain}:tls:issued_at              # STRING: Unix timestamp
├── domain:{domain}:tls:issuer                 # STRING: Certificate issuer (CN or O)
├── domain:{domain}:tls:subject                # STRING: Certificate subject (CN)
├── domain:{domain}:tls:serial_number          # STRING: Certificate serial number
├── domain:{domain}:tls:signature_algorithm    # STRING: Signature algorithm (e.g., sha256WithRSAEncryption)
├── domain:{domain}:tls:subject_alt_names      # STRING: JSON array of SANs
├── domain:{domain}:tls:error                  # STRING: Last error message
├── domain:{domain}:tls:acme:email             # STRING: ACME contact email
├── domain:{domain}:tls:acme:staging           # STRING: "true" | "false"
│
├── acme:account:{email}                       # STRING: ACME account credentials (JSON)
│
├── apikey:{key_hash}                          # STRING: tenant_id or "__super__" (reverse lookup)
│
├── admin:
│   ├── password                               # STRING: bcrypt hash of super-admin password
│   ├── session:{token}                        # STRING: Admin session data (JSON)
│   ├── apikeys                                # SET: Super-admin API key IDs
│   └── apikey:{keyId}                         # HASH: name, created_at, key_hash, last_used_at
│
│ # First-Run Setup State
├── initialized                                # STRING: "true" when first-run setup complete
├── initialized:timestamp                      # STRING: Unix timestamp of setup completion
│
│ # Instance Identification
├── instance:id                                # STRING: Instance UUID (generated during setup, immutable)
│
│ # License Keys (Yaimbo License System)
├── license:
│   ├── key                                    # STRING: Raw license key (Ed25519 signed)
│   ├── id                                     # STRING: License ID (for auto-fetch from portal)
│   ├── mode                                   # STRING: "auto" | "manual" (activation method)
│   ├── portal_url                             # STRING: Portal API URL (default: https://portal.yaimbo.example.com)
│   ├── last_fetch                             # STRING: Unix timestamp of last portal fetch
│   ├── status                                 # STRING: trial|active|expired|expiredNoGrace|exceeded|unlicensed|released
│   ├── max_domains                            # STRING: Domain limit from license
│   ├── expires_at                             # STRING: Unix timestamp
│   ├── issued_at                              # STRING: Unix timestamp
│   ├── customer                               # STRING: Customer name
│   ├── email                                  # STRING: Customer email
│   ├── license_id                             # STRING: UUID for tracking
│   ├── validated_at                           # STRING: Last validation timestamp
│   ├── public_key                             # STRING: Ed25519 public key (set during setup)
│   ├── bound_at                               # STRING: Unix timestamp when bound to this instance
│   ├── email_sent:14                          # STRING: Unix timestamp when 14-day warning sent
│   ├── email_sent:7                           # STRING: Unix timestamp when 7-day warning sent
│   ├── email_sent:3                           # STRING: Unix timestamp when 3-day warning sent
│   ├── email_sent:1                           # STRING: Unix timestamp when 1-day warning sent
│   └── email_sent:expired                     # STRING: Unix timestamp when expiry email sent
│
├── metrics:
│   ├── total:
│   │   ├── requests                           # Counter (INCRBY): Total requests
│   │   ├── errors                             # Counter (INCRBY): Total errors
│   │   ├── status:{1xx,2xx,3xx,4xx,5xx}      # Counter (INCRBY): Status codes
│   │   ├── bytes:{in,out}                     # Counter (INCRBY): Byte counts
│   │   ├── latency:{sum,count}                # Counter (INCRBY): Latency tracking
│   │   └── crs:score:{sum,count}              # Counter (INCRBY): Global WAF score tracking
│   ├── instance:{uuid}:                       # Per-instance gauges (SET with 30s TTL)
│   │   ├── connections                        # Instance connection count
│   │   ├── websockets                         # Instance WebSocket count
│   │   └── heartbeat                          # Instance liveness (unix timestamp)
│   └── health                                 # STRING: Always "ok" (30s TTL)
│
└── tenant:{tenant_id}:
    │
    │ # Identity & Auth
    ├── password                               # STRING: bcrypt hash
    ├── enabled                                # STRING: "true" or "false"
    ├── status                                 # STRING: active|suspended|pending|archived
    ├── created_at                             # STRING: Unix timestamp
    ├── updated_at                             # STRING: Unix timestamp
    │
    │ # Domains
    ├── domains                                # SET: Owned domain names
    ├── domains:verified                       # SET: Verified domain names
    │
    │ # Metadata & Config
    ├── metadata                               # HASH: Arbitrary key-value pairs
    ├── config                                 # HASH: LB config overrides
    ├── quota                                  # HASH: Resource limits
    │
    │ # Routes
    ├── routes                                 # HASH: Route definitions
    ├── routes:{route_id}:health               # STRING (JSON): Upstream health status
    │                                          # Written by fh-client every 10s with 30s TTL
    │                                          # {route_id, overall_status, upstreams: [{url, status, consecutive_failures, ...}], synced_at}
    │
    │ # API Keys
    ├── apikeys                                # SET: API key IDs
    ├── apikey:{key_id}                        # HASH: Key metadata
    │
    │ # Users
    ├── users                                  # SET: User IDs
    ├── user:{userId}                          # HASH: username, password_hash, role, enabled, created_at, last_login
    │
    │ # Audit
    ├── audit                                  # LIST: Last 100 events (JSON)
    │
    │ # Billing & Auto-Upgrade
    ├── last_quota_breach                      # STRING: Unix timestamp of last RPS/bandwidth breach
    ├── billing_cycle_start                    # STRING: Unix timestamp of billing period start
    ├── billing_cycle_bytes_in                 # STRING: bytes:in counter at cycle start
    ├── billing_cycle_bytes_out                # STRING: bytes:out counter at cycle start
    │
    │ # Permanent IP Blocklist
    ├── blocklist                              # SET: Permanently blocked IPs
    ├── blocklist:meta:{ip}                    # HASH: Block metadata
    │   ├── reason                             # Why blocked
    │   ├── blocked_at                         # Unix timestamp
    │   ├── blocked_by                         # Who blocked (tenant_id or super-admin)
    │   └── auto_expire                        # "true" for session blocks (with expires_at)
    │
    │ # Global IP Whitelist (bypasses ALL blocking)
    ├── whitelist                              # SET: Entries (ip:X, cidr:Y)
    ├── whitelist:metadata                     # HASH: Entry → JSON metadata
    │
    │ # WebSocket Sticky Sessions (per-tenant)
    ├── ws:sticky:{ip_hash}                    # STRING: upstream_url (TTL: ws_sticky_ttl_seconds)
    ├── ws:sticky:upstream:{url_hash}          # SET: ip_hashes routed to this upstream (for cleanup)
    │
    │ # HTTP Sticky Sessions (per-tenant)
    ├── http:sticky:{ip_hash}                  # STRING: upstream_url (TTL: http_sticky_ttl_seconds)
    ├── http:sticky:upstream:{url_hash}        # SET: ip_hashes routed to this upstream (for cleanup)
    │
    │ # Bot Protection (per-tenant configuration)
    ├── bot_protection:
    │   ├── categories                         # SET: Enabled category IDs
    │   ├── whitelist                          # SET: Path/UA exceptions (path:X, ua:Y)
    │   ├── recent_blocks                      # LIST: Last 100 blocks (JSON)
    │   └── auto_block_config                  # HASH: Auto-block settings
    │       ├── mode                           # "off" | "warn" | "block"
    │       ├── threshold                      # Block count to trigger (default: 25)
    │       ├── duration_hours                 # Auto-block duration (default: 24)
    │       ├── reset_mode                     # "daily" | "rolling"
    │       └── last_reset                     # Unix timestamp of last count reset
    │
    │ # OWASP CRS / WAF (per-tenant configuration)
    ├── crs:
    │   ├── enabled                            # STRING: "true" | "false"
    │   ├── mode                               # STRING: "off" | "warn" | "block"
    │   ├── paranoia_level                     # STRING: "1" | "2" | "3" | "4"
    │   ├── anomaly_threshold                  # STRING: Score threshold (default: "5")
    │   ├── enabled_phases                     # SET: "1", "2" (default), opt-in: "3", "4"
    │   ├── performance_tier                   # STRING: "essential" | "balanced" | "comprehensive"
    │   ├── preset                             # STRING: Applied preset ID (wordpress, nodejs, etc.)
    │   ├── preset_applied_at                  # STRING: Unix timestamp when preset was applied
    │   ├── categories                         # SET: Enabled category IDs
    │   ├── exclusions                         # SET: Excluded rule IDs
    │   ├── inclusions                         # SET: Included rule IDs (force-enable)
    │   ├── whitelist                          # SET: Path patterns to skip
    │   ├── recent_blocks                      # LIST: Last 100 blocks (JSON)
    │   └── auto_block_config                  # HASH: Auto-block escalation settings
    │       ├── mode                           # "off" | "warn" | "block"
    │       ├── threshold                      # Integer (default: 5)
    │       ├── duration_hours                 # Integer (default: 24)
    │       ├── reset_mode                     # "daily" | "rolling"
    │       └── last_reset                     # Unix timestamp
    │
    │ # DoS Protection (per-tenant configuration)
    ├── dos:
    │   ├── config                             # HASH: mode, limits, thresholds
    │   ├── blocked                            # SET: Blocked IPs
    │   ├── blocked:meta:{ip}                  # HASH: Block metadata (reason, expiry, penalty)
    │   └── attacks:history                    # LIST: Attack history (JSON)
    │
    │ # Metrics (summary-based, multi-instance safe)
    └── metrics:
        ├── requests                           # Counter (INCRBY): Total requests
        ├── status:{1xx,2xx,3xx,4xx,5xx}       # Counter (INCRBY): Status codes
        ├── bytes:{in,out}                     # Counter (INCRBY): Byte counts
        ├── latency:{sum,count}                # Counter (INCRBY): Latency tracking
        ├── errors:
        │   ├── proxy                          # Counter (INCRBY): Error count
        │   └── recent                         # List: Last 10 errors (JSON)
        ├── peak_rps                           # STRING: Peak 1-min RPS (updated by auto_upgrade_service)
        ├── instance:{uuid}:                   # Per-instance gauges (SET with 30s TTL)
        │   ├── connections                    # Instance connection count
        │   └── websockets                     # Instance WebSocket count
        ├── ips:                               # Connection profiles (per-IP tracking)
        │   ├── requests                       # ZSET: IP → request count
        │   ├── errors                         # ZSET: IP → error count
        │   └── profile:{ip}                   # STRING (JSON): Full behavioral profile (2h TTL)
        ├── bot:                               # Bot protection metrics
        │   ├── total_blocked                  # Counter (INCRBY): Total bot blocks
        │   ├── category:{cat_id}              # Counter (INCRBY): Blocks per category
        │   ├── top_ips                        # ZSET: IP → block count
        │   └── top_paths                      # ZSET: path → block count
        ├── crs:                               # OWASP CRS / WAF metrics
        │   ├── total_blocked                  # Counter (INCRBY): Total CRS blocks
        │   ├── total_warned                   # Counter (INCRBY): Total warn-mode matches
        │   ├── category:{cat}                 # Counter (INCRBY): Blocks per category
        │   ├── warned:category:{cat}          # Counter (INCRBY): Warns per category
        │   ├── rule:{rule_id}                 # Counter (INCRBY): Blocks per rule
        │   ├── score:sum                      # Counter (INCRBY): WAF score sum
        │   ├── score:count                    # Counter (INCRBY): WAF score count (for avg)
        │   ├── top_ips                        # ZSET: IP → block count
        │   ├── top_rules                      # ZSET: rule_id → count
        │   ├── warned:top_rules               # ZSET: Top warned rules
        │   └── top_paths                      # ZSET: path → count
        └── dos:                               # DoS protection metrics
            ├── blocked_count                  # Counter (INCRBY): Total requests blocked
            ├── throttled_count                # Counter (INCRBY): Total requests throttled
            ├── top_offenders                  # ZSET: IP → block count
            └── recent_blocks                  # LIST: Last 100 blocks (JSON)
```

---

## Operations Guide

### Setup a New Tenant

```bash
#!/bin/bash
TENANT_ID="acme"
TIMESTAMP=$(date +%s)

# Generate a bcrypt hash for password "changeme"
# In production, use a proper bcrypt library
PASSWORD_HASH='$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN8/X4.M2EQNQMQQ6QQu'

# 1. Validate tenant ID (DNS-compatible)
if ! [[ "$TENANT_ID" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]]; then
  echo "Invalid tenant ID"
  exit 1
fi

# 2. Register tenant
redis-cli SADD fh:tenants "$TENANT_ID"

# 3. Set password (REQUIRED)
redis-cli SET "fh:tenant:$TENANT_ID:password" "$PASSWORD_HASH"

# 4. Set status and timestamps
redis-cli SET "fh:tenant:$TENANT_ID:status" "active"
redis-cli SET "fh:tenant:$TENANT_ID:enabled" "true"
redis-cli SET "fh:tenant:$TENANT_ID:created_at" "$TIMESTAMP"
redis-cli SET "fh:tenant:$TENANT_ID:updated_at" "$TIMESTAMP"

# 5. Register domains (with global uniqueness check)
for DOMAIN in "acme.com" "api.acme.com"; do
  result=$(redis-cli SET "fh:domain:$DOMAIN" "$TENANT_ID" NX)
  if [ "$result" = "OK" ]; then
    redis-cli SADD "fh:tenant:$TENANT_ID:domains" "$DOMAIN"
    echo "Registered domain: $DOMAIN"
  else
    echo "Domain already owned: $DOMAIN"
  fi
done

# 6. Set metadata
redis-cli HSET "fh:tenant:$TENANT_ID:metadata" \
  company_name "Acme Corporation" \
  contact_email "admin@acme.com" \
  plan "enterprise"

# 7. Set quotas (optional)
redis-cli HSET "fh:tenant:$TENANT_ID:quota" \
  max_routes 50 \
  max_domains 20 \
  max_rps 5000

# 8. Add configuration (optional - omit to use defaults)
redis-cli HSET "fh:tenant:$TENANT_ID:config" \
  max_body_size 52428800

# 9. Add routes (host must be owned domain)
redis-cli HSET "fh:tenant:$TENANT_ID:routes" "api-v1" \
  '{"host":"api.acme.com","path_prefix":"/v1","upstream":"http://localhost:3000","priority":100}'

# 10. Add audit entry
redis-cli LPUSH "fh:tenant:$TENANT_ID:audit" \
  "{\"ts\":$TIMESTAMP,\"action\":\"tenant_created\",\"actor\":\"admin\",\"details\":{}}"

# 11. Notify proxy to reload
redis-cli PUBLISH fh:routes:updates '{"action":"reload_all"}'

echo "Tenant $TENANT_ID created successfully"
```

### View Tenant Status

```bash
#!/bin/bash
TENANT_ID="acme"

echo "=== Tenant: $TENANT_ID ==="

# Basic info
echo "Status: $(redis-cli GET fh:tenant:$TENANT_ID:status)"
echo "Enabled: $(redis-cli GET fh:tenant:$TENANT_ID:enabled)"
echo "Created: $(redis-cli GET fh:tenant:$TENANT_ID:created_at)"
echo "Updated: $(redis-cli GET fh:tenant:$TENANT_ID:updated_at)"

# Domains
echo ""
echo "Domains:"
redis-cli SMEMBERS "fh:tenant:$TENANT_ID:domains"

echo ""
echo "Verified Domains:"
redis-cli SMEMBERS "fh:tenant:$TENANT_ID:domains:verified"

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

### View Global Metrics

```bash
#!/bin/bash

echo "=== Global Metrics ==="

# Status codes
echo "Status codes:"
for code in 1xx 2xx 3xx 4xx 5xx; do
  echo "  $code: $(redis-cli GET fh:metrics:total:status:$code)"
done

# Calculate average latency
SUM=$(redis-cli GET "fh:metrics:total:latency:sum")
COUNT=$(redis-cli GET "fh:metrics:total:latency:count")
if [ -n "$SUM" ] && [ -n "$COUNT" ] && [ "$COUNT" -gt 0 ]; then
  echo "Avg Latency: $((SUM / COUNT)) ms"
fi

# Aggregate connections from all instances
echo ""
echo "Active instances and connections:"
for key in $(redis-cli KEYS "fh:metrics:instance:*:connections"); do
  uuid=$(echo "$key" | sed 's/fh:metrics:instance:\(.*\):connections/\1/')
  conn=$(redis-cli GET "$key")
  ws=$(redis-cli GET "fh:metrics:instance:$uuid:websockets")
  echo "  $uuid: $conn connections, $ws websockets"
done

echo ""
echo "Health: $(redis-cli GET fh:metrics:health)"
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

echo "Deleting tenant: $TENANT_ID"

# 1. Release all domains (delete reverse lookups)
for domain in $(redis-cli SMEMBERS "fh:tenant:$TENANT_ID:domains"); do
  redis-cli DEL "fh:domain:$domain"
  redis-cli DEL "fh:domain:$domain:verified_at"
  echo "Released domain: $domain"
done

# 2. Delete API key reverse lookups
for key_id in $(redis-cli SMEMBERS "fh:tenant:$TENANT_ID:apikeys"); do
  # Get the key hash from key metadata if stored, or iterate all apikey lookups
  redis-cli DEL "fh:tenant:$TENANT_ID:apikey:$key_id"
done
# Note: fh:apikey:{hash} lookups should be cleaned by middleware when keys are created

# 3. Remove from tenant registry
redis-cli SREM fh:tenants "$TENANT_ID"

# 4. Delete identity keys
redis-cli DEL "fh:tenant:$TENANT_ID:password"
redis-cli DEL "fh:tenant:$TENANT_ID:enabled"
redis-cli DEL "fh:tenant:$TENANT_ID:status"
redis-cli DEL "fh:tenant:$TENANT_ID:created_at"
redis-cli DEL "fh:tenant:$TENANT_ID:updated_at"

# 5. Delete domain sets
redis-cli DEL "fh:tenant:$TENANT_ID:domains"
redis-cli DEL "fh:tenant:$TENANT_ID:domains:verified"

# 6. Delete config and metadata
redis-cli DEL "fh:tenant:$TENANT_ID:metadata"
redis-cli DEL "fh:tenant:$TENANT_ID:config"
redis-cli DEL "fh:tenant:$TENANT_ID:quota"
redis-cli DEL "fh:tenant:$TENANT_ID:routes"

# 7. Delete API keys set
redis-cli DEL "fh:tenant:$TENANT_ID:apikeys"

# 8. Delete audit log
redis-cli DEL "fh:tenant:$TENANT_ID:audit"

# 9. Delete metrics (pattern match)
for key in $(redis-cli KEYS "fh:tenant:$TENANT_ID:metrics:*"); do
  redis-cli DEL "$key"
done

# 10. Notify proxy
redis-cli PUBLISH fh:routes:updates '{"action":"reload_all"}'

echo "Tenant $TENANT_ID deleted"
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

### Summary-Based Metrics Architecture

Metrics use a **summary-based architecture** (not per-request):
- fh-client accumulates metrics in memory (atomic counters)
- Background task flushes to Redis every 100ms
- ~89 Redis commands per flush regardless of RPS
- Multi-instance safe via INCRBY (counters) and per-instance SET (gauges)

### Command Count Comparison

| Load | Old System (per 100ms) | New System (per 100ms) |
|------|------------------------|------------------------|
| Light (100 RPS) | ~60 commands | ~89 commands |
| Medium (1K RPS) | ~200 commands | ~89 commands |
| Heavy (10K RPS) | ~800 commands | ~89 commands |
| Extreme (30K RPS) | ~2000 commands | ~89 commands |

**Key insight**: Command count is now **constant regardless of RPS**.

### Per-Instance Gauge Lifecycle

1. **Startup**: fh-client generates UUID, starts writing to instance-specific gauge keys
2. **Running**: SET with 30s TTL on each flush (heartbeat)
3. **Shutdown/Crash**: Keys auto-expire after 30s; fh-admin stops aggregating them

### Bytes Tracking

`bytes:in` and `bytes:out` are tracked when available:
- Request body size captured during buffering
- Response size from Content-Length header (0 for chunked/streaming responses)
