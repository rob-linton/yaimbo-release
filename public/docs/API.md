<p align="center">
  <img src="../assets/logo/yaimbo-logo.svg" alt="Yaimbo" width="80" height="80">
</p>

# Yaimbo REST API Reference

This document provides a comprehensive reference for all REST API endpoints in the Yaimbo admin server.

## Table of Contents

- [Authentication](#authentication)
- [Setup (First-Run)](#setup-first-run)
- [Tenants](#tenants)
- [Domains](#domains)
- [DNS Verification](#dns-verification)
- [TLS / Certificates](#tls--certificates)
- [Routes](#routes)
- [Configuration](#configuration)
- [API Keys](#api-keys)
- [Users](#users)
- [Plans](#plans)
- [Billing (Agency Tier)](#billing-agency-tier)
- [Metrics](#metrics)
- [IP Blocking](#ip-blocking)
- [Global Whitelist](#global-whitelist)
- [Bot Protection](#bot-protection)
- [OWASP CRS / WAF (Global)](#owasp-crs--waf-global)
- [OWASP CRS / WAF (Per-Tenant)](#owasp-crs--waf-per-tenant)
- [DoS Protection](#dos-protection)
- [Trust System](#trust-system)
- [GeoIP Database](#geoip-database)
- [Raw Redis Access](#raw-redis-access)
- [License Management](#license-management)
- [Attack Dashboard](#attack-dashboard)
- [Phone-Home Analytics](#phone-home-analytics)
- [Version Check](#version-check)
- [Billing Report](#billing-report)
- [Notifications](#notifications)
- [AI Assistant](#ai-assistant)
- [Audit Log](#audit-log)
- [WebSocket](#websocket)
- [System Status](#system-status)

---

## Common Headers

All authenticated endpoints require:
```
Authorization: Bearer <token>
```

Or API key authentication:
```
X-API-Key: fh_key_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
```

## Access Levels

| Level | Description |
|-------|-------------|
| **No Auth** | Public endpoint, no authentication required |
| **Any Auth** | Any authenticated user (token or API key) |
| **Tenant** | Authenticated user with access to specific tenant |
| **Tenant Write** | Tenant access + write permissions (not operator API key) |
| **Super-Admin** | Super-admin authentication required |

## Rate Limiting

Public endpoints (no authentication required) are rate-limited to prevent abuse. The limits are very permissive and should not affect normal usage.

| Endpoint | Limit | Window |
|----------|-------|--------|
| `POST /api/auth/login` | 60 requests | 1 minute |
| `POST /api/auth/invite/validate` | 40 requests | 1 minute |
| `POST /api/setup/*` | 120 requests | 1 minute |
| Other public endpoints | 200 requests | 1 minute |

**Rate Limited Response (HTTP 429):**
```json
{
  "error": "Too many requests. Please try again later."
}
```

**Response Headers:**
- `Retry-After`: Seconds until the limit resets
- `X-RateLimit-Limit`: Maximum requests allowed
- `X-RateLimit-Remaining`: Requests remaining (0 when limited)
- `X-RateLimit-Reset`: Unix timestamp when limit resets

**Notes:**
- Rate limiting is per-IP address
- GET requests are not rate-limited (health checks, etc.)
- Authenticated endpoints are not rate-limited
- Respects `X-Forwarded-For` header for clients behind proxies

---

## Authentication

### POST /api/auth/login

Login as super-admin, tenant admin, or operational user.

**Auth:** No Auth

**Request Body (Super-Admin via yaimbo-web):**
```json
{
  "email": "admin@example.com",
  "password": "your-yaimbo-account-password"
}
```

**Request Body (Super-Admin legacy):**
```json
{
  "super_password": "your-super-admin-password"
}
```

**Request Body (Tenant Admin):**
```json
{
  "tenant_id": "acme",
  "password": "tenant-password"
}
```

**Request Body (Operational User):**
```json
{
  "tenant_id": "acme",
  "username": "operator1",
  "password": "user-password"
}
```

**Response:**
```json
{
  "token": "eyJhbGciOiJIUzI1NiIs...",
  "tenant_id": "acme",
  "is_super_admin": false,
  "role": "admin",
  "user_id": "user-123",
  "username": "operator1"
}
```

### POST /api/auth/logout

Invalidate current session.

**Auth:** Any Auth

**Response:**
```json
{
  "success": true
}
```

### GET /api/auth/session

Get current session information.

**Auth:** Any Auth

**Response:**
```json
{
  "tenant_id": "acme",
  "is_super_admin": false,
  "role": "admin",
  "user_id": "user-123",
  "expires_at": "2025-01-15T10:30:00Z"
}
```

---

## Setup (First-Run)

These endpoints only work before the system is initialized.

### GET /api/setup/status

Check initialization state.

**Auth:** No Auth

**Response:**
```json
{
  "initialized": false,
  "has_password": false,
  "needs_setup": true,
  "account_linked": false,
  "account_email": null
}
```

### POST /api/setup/login

Login with yaimbo-web account during setup. Links the account to this instance.

**Auth:** No Auth

**Request Body:**
```json
{
  "email": "user@example.com",
  "password": "password"
}
```

**Response (success):**
```json
{
  "success": true,
  "email": "user@example.com",
  "license_status": "active",
  "license_tier": "free"
}
```

**Response (verification required):**
```json
{
  "verification_required": true,
  "email": "user@example.com"
}
```

### POST /api/setup/register

Register new yaimbo-web account during setup.

**Auth:** No Auth

**Request Body:**
```json
{
  "email": "user@example.com",
  "password": "password"
}
```

**Response:**
```json
{
  "success": true,
  "verification_required": true,
  "email": "user@example.com"
}
```

### POST /api/setup/check-verification

Poll email verification status.

**Auth:** No Auth

**Request Body:**
```json
{
  "email": "user@example.com"
}
```

**Response:**
```json
{
  "verified": true
}
```

### POST /api/setup/resend-verification

Resend verification email.

**Auth:** No Auth

**Request Body:**
```json
{
  "email": "user@example.com"
}
```

**Response:**
```json
{
  "success": true
}
```

### POST /api/setup/password

Set super-admin password (only works once).

**Auth:** No Auth

**Request Body:**
```json
{
  "password": "your-secure-password-12chars",
  "confirm_password": "your-secure-password-12chars"
}
```

**Constraints:** Password must be 12+ characters.

**Response:**
```json
{
  "success": true,
  "message": "Super-admin password set"
}
```

### POST /api/setup/tenant

Create default tenant during setup.

**Auth:** No Auth

**Request Body:**
```json
{
  "password": "tenant-password"
}
```

**Response:**
```json
{
  "success": true,
  "tenant_id": "default"
}
```

### POST /api/setup/complete

Complete setup wizard and seed defaults.

**Auth:** No Auth

**Response:**
```json
{
  "success": true,
  "initialized": true
}
```

### GET /api/setup/server-ip

Get the server's public IP address for DNS configuration.

**Auth:** No Auth

**Response:**
```json
{
  "server_ip": "203.0.113.50"
}
```

### POST /api/setup/dns-check

Check if a domain's DNS A record points to this server.

**Auth:** No Auth

**Request Body:**
```json
{
  "domain": "example.com"
}
```

**Response:**
```json
{
  "domain": "example.com",
  "resolved_ips": ["203.0.113.50"],
  "server_ip": "203.0.113.50",
  "is_pointing_to_server": true,
  "dns_configured": true,
  "message": "DNS is correctly configured"
}
```

### POST /api/setup/tls

Request an ACME (Let's Encrypt) certificate during setup.

**Auth:** No Auth

**Request Body:**
```json
{
  "domain": "example.com",
  "email": "admin@example.com",
  "staging": true
}
```

**Response:**
```json
{
  "success": true,
  "message": "TLS configuration saved. Certificate will be requested when setup completes.",
  "domain": "example.com",
  "staging": true
}
```

### GET /api/setup/tls/status

Poll TLS certificate status during setup.

**Auth:** No Auth

**Query Parameters:**
- `domain` (required): Domain name to check

**Response:**
```json
{
  "domain": "example.com",
  "mode": "acme",
  "status": "active",
  "error": null,
  "expires_at": 1704067200,
  "issued_at": 1701388800
}
```

**Status Values:**
- `not_configured` - No TLS configured
- `pending` - Certificate request in progress
- `active` - Certificate issued and active
- `error` - Certificate request failed (check `error` field)

---

## Tenants

### GET /api/tenants

List all tenants (super-admin) or own tenant (tenant-admin).

**Auth:** Any Auth

**Response:**
```json
{
  "tenants": ["acme", "beta", "default"]
}
```

### POST /api/tenants

Create new tenant.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "id": "new-tenant",
  "status": "active",
  "password": "tenant-password",
  "plan": "starter",
  "metadata": {
    "company": "Acme Inc"
  },
  "quota": {
    "max_routes": 20,
    "max_domains": 10
  }
}
```

**Response:**
```json
{
  "id": "new-tenant",
  "created": true
}
```

### GET /api/tenants/:id

Get tenant details.

**Auth:** Tenant

**Response:**
```json
{
  "id": "acme",
  "enabled": true,
  "status": "active",
  "created_at": 1704067200,
  "updated_at": 1704153600,
  "routes": [...],
  "domains": ["api.acme.com", "app.acme.com"],
  "quota": {
    "max_routes": "20",
    "max_domains": "10"
  },
  "has_password": true
}
```

### PUT /api/tenants/:id

Update tenant.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "enabled": true,
  "metadata": {
    "company": "Acme Corp"
  }
}
```

**Response:**
```json
{
  "updated": true
}
```

### DELETE /api/tenants/:id

Delete tenant (cascades to domains, routes, etc.).

**Auth:** Super-Admin

**Response:**
```json
{
  "deleted": true
}
```

### PUT /api/tenants/:id/password

Update tenant password (without current password verification).

**Auth:** Tenant Write

**Request Body:**
```json
{
  "password": "new-password"
}
```

**Response:**
```json
{
  "updated": true
}
```

### GET /api/tenants/:id/profile

Get tenant profile (email from metadata).

**Auth:** Tenant Access

**Response:**
```json
{
  "email": "contact@example.com"
}
```

### PUT /api/tenants/:id/profile

Update tenant profile.

**Auth:** Tenant Access

**Request Body:**
```json
{
  "email": "newemail@example.com"
}
```

**Response:**
```json
{
  "updated": true
}
```

### PUT /api/tenants/:id/password/change

Change tenant password with current password verification.

**Auth:** Tenant Access

**Request Body:**
```json
{
  "current_password": "oldpassword123",
  "new_password": "newpassword123"
}
```

**Response:**
```json
{
  "updated": true
}
```

**Error (401):**
```json
{
  "error": "Current password is incorrect"
}
```

### PUT /api/tenants/:id/status

Update tenant status.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "status": "active"
}
```

**Values:** `active`, `suspended`, `pending`, `archived`

**Response:**
```json
{
  "updated": true
}
```

### PUT /api/tenants/:id/enabled

Enable or disable tenant.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "enabled": true
}
```

**Response:**
```json
{
  "updated": true
}
```

---

## Domains

### GET /api/domains

List all domains.

**Auth:** Any Auth

**Response:**
```json
{
  "domains": [
    {
      "domain": "api.acme.com",
      "tenant_id": "acme",
      "verified": true,
      "verified_at": 1704067200
    }
  ]
}
```

### POST /api/domains

Register a new domain.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "domain": "new.acme.com",
  "tenant_id": "acme"
}
```

**Response:**
```json
{
  "domain": "new.acme.com",
  "tenant_id": "acme",
  "created": true
}
```

### GET /api/domains/:domain

Get domain details.

**Auth:** Tenant

**Response:**
```json
{
  "domain": "api.acme.com",
  "tenant_id": "acme",
  "verified": true,
  "verified_at": 1704067200
}
```

### DELETE /api/domains/:domain

Delete/release domain.

**Auth:** Tenant Write

**Response:**
```json
{
  "deleted": true
}
```

### POST /api/domains/:domain/verify

Initiate DNS verification. Generates a unique token and returns CNAME record instructions.

**Auth:** Tenant Write

**Response:**
```json
{
  "domain": "api.acme.com",
  "verification_token": "fh-verify-m5x2k9f",
  "cname_record": "_fh-verify.api.acme.com",
  "cname_target": "fh-verify-m5x2k9f.fronthouse.example.com",
  "instructions": "Add a CNAME record: _fh-verify.api.acme.com -> fh-verify-m5x2k9f.fronthouse.example.com"
}
```

Token expires after 24 hours.

### GET /api/domains/:domain/verify/status

Check verification status. Queries Google DNS-over-HTTPS to validate the CNAME record.

**Auth:** Tenant

**Response (already verified):**
```json
{
  "verified": true,
  "verified_at": 1704153600
}
```

**Response (pending - CNAME not found):**
```json
{
  "verified": false,
  "pending": true,
  "cname_record": "_fh-verify.api.acme.com",
  "cname_target": "fh-verify-m5x2k9f.fronthouse.example.com",
  "message": "CNAME record not found. DNS may still be propagating."
}
```

**Response (pending - wrong target):**
```json
{
  "verified": false,
  "pending": true,
  "cname_record": "_fh-verify.api.acme.com",
  "cname_target": "fh-verify-m5x2k9f.fronthouse.example.com",
  "actual_target": "wrong-value.example.com",
  "error": "CNAME target does not match. Expected: fh-verify-m5x2k9f.fronthouse.example.com, found: wrong-value.example.com"
}
```

**Response (verification successful):**
```json
{
  "verified": true,
  "verified_at": 1704153600,
  "message": "Domain ownership verified successfully!"
}
```

**Response (no pending verification):**
```json
{
  "verified": false,
  "pending": false,
  "error": "No pending verification. Please initiate verification first."
}
```

### POST /api/domains/:domain/transfer

Transfer domain to another tenant.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "tenant_id": "new-owner"
}
```

**Response:**
```json
{
  "transferred": true,
  "new_tenant_id": "new-owner"
}
```

---

## DNS Verification

### GET /api/domains/:domain/dns/check

Check if DNS is pointing to this server.

**Auth:** Tenant

**Response:**
```json
{
  "domain": "api.acme.com",
  "resolved_ips": ["203.0.113.50"],
  "server_ip": "203.0.113.50",
  "is_pointing_to_server": true,
  "dns_configured": true,
  "message": "DNS is correctly configured"
}
```

### GET /api/dns/server-ip

Get this server's public IP address.

**Auth:** Any Auth

**Response:**
```json
{
  "server_ip": "203.0.113.50",
  "message": "Server IP detected successfully"
}
```

### GET /api/domains/:domain/dns/instructions

Get DNS setup instructions.

**Auth:** Tenant

**Response:**
```json
{
  "domain": "api.acme.com",
  "server_ip": "203.0.113.50",
  "instructions": {
    "type": "A",
    "name": "api.acme.com",
    "value": "203.0.113.50",
    "ttl": 300
  },
  "steps": [
    "Log into your DNS provider",
    "Add an A record with the values above",
    "Wait for DNS propagation (up to 24 hours)"
  ],
  "notes": [
    "If using Cloudflare, ensure proxy is enabled for SSL"
  ]
}
```

---

## TLS / Certificates

### GET /api/domains/:domain/tls

Get TLS configuration.

**Auth:** Tenant

**Response:**
```json
{
  "domain": "api.acme.com",
  "mode": "acme",
  "status": "active",
  "expires_at": 1712534400,
  "issued_at": 1704758400,
  "issuer": "Let's Encrypt Authority X3",
  "subject": "api.acme.com",
  "serial_number": "03A1B2C3...",
  "signature_algorithm": "sha256WithRSAEncryption",
  "subject_alt_names": ["api.acme.com", "www.api.acme.com"],
  "error": null,
  "acme": {
    "email": "admin@acme.com",
    "staging": false
  }
}
```

**Note:** `subject`, `serial_number`, `signature_algorithm`, and `subject_alt_names` are populated when a certificate is uploaded/issued. They may be null if certificate parsing failed or for older certificates.

### PUT /api/domains/:domain/tls

Update TLS mode.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "mode": "acme",
  "email": "admin@acme.com",
  "staging": false
}
```

**Values for mode:** `off`, `acme`, `custom`

**Response:**
```json
{
  "updated": true,
  "mode": "acme"
}
```

### DELETE /api/domains/:domain/tls

Remove TLS configuration.

**Auth:** Tenant Write

**Response:**
```json
{
  "deleted": true
}
```

### POST /api/domains/:domain/tls/upload

Upload custom PEM certificate.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "cert": "-----BEGIN CERTIFICATE-----\n...\n-----END CERTIFICATE-----",
  "key": "-----BEGIN PRIVATE KEY-----\n...\n-----END PRIVATE KEY-----",
  "chain": "-----BEGIN CERTIFICATE-----\n...\n-----END CERTIFICATE-----"
}
```

**Response:**
```json
{
  "uploaded": true,
  "status": "active",
  "certificate": {
    "subject": "api.acme.com",
    "issuer": "DigiCert Inc",
    "expires_at": 1735689600,
    "sans": ["api.acme.com", "www.api.acme.com"]
  }
}
```

### POST /api/domains/:domain/tls/acme

Request Let's Encrypt certificate.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "email": "admin@acme.com",
  "staging": false
}
```

**Response:**
```json
{
  "requested": true,
  "status": "pending",
  "message": "Certificate request initiated"
}
```

### GET /api/domains/:domain/tls/status

Get certificate status.

**Auth:** Tenant

**Response:**
```json
{
  "domain": "api.acme.com",
  "status": "active",
  "issuer": "Let's Encrypt Authority X3",
  "expires_at": 1712534400,
  "days_until_expiry": 89,
  "error": null
}
```

### POST /api/domains/:domain/tls/renew

Force certificate renewal.

**Auth:** Tenant Write

**Response:**
```json
{
  "renewing": true,
  "message": "Certificate renewal initiated"
}
```

### GET /api/tls/summary

Get TLS summary for dashboard.

**Auth:** Any Auth

**Response:**
```json
{
  "active_count": 12,
  "expiring_soon_count": 2,
  "error_count": 1,
  "not_configured_count": 5,
  "expiring_domains": [
    {
      "domain": "old.acme.com",
      "expires_at": 1705363200,
      "days_until_expiry": 12
    }
  ]
}
```

---

## Routes

### GET /api/tenants/:id/routes

List tenant routes.

**Auth:** Tenant

**Response:**
```json
{
  "routes": [
    {
      "id": "api-route",
      "host": "api.acme.com",
      "path_prefix": "/",
      "upstream": "http://backend:8080",
      "upstreams": [
        {"url": "http://backend1:8080", "weight": 2},
        {"url": "http://backend2:8080", "weight": 1}
      ],
      "priority": 100,
      "enabled": true,
      "health_check_path": "/health",
      "health_check_interval": 30
    }
  ]
}
```

### POST /api/tenants/:id/routes

Create route.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "id": "new-route",
  "host": "api.acme.com",
  "path_prefix": "/v2",
  "upstreams": [
    {"url": "http://backend:8080", "weight": 1}
  ],
  "priority": 50,
  "enabled": true,
  "health_check_path": "/health"
}
```

**Response:**
```json
{
  "route": {...},
  "created": true
}
```

### GET /api/tenants/:id/routes/:rid

Get specific route.

**Auth:** Tenant

**Response:**
```json
{
  "id": "api-route",
  "host": "api.acme.com",
  "path_prefix": "/",
  "upstream": "http://backend:8080",
  "priority": 100,
  "enabled": true
}
```

### PUT /api/tenants/:id/routes/:rid

Update route.

**Auth:** Tenant Write

**Request Body:** Same as POST

**Response:**
```json
{
  "updated": true
}
```

### DELETE /api/tenants/:id/routes/:rid

Delete route.

**Auth:** Tenant Write

**Response:**
```json
{
  "deleted": true
}
```

### POST /api/tenants/:id/routes/reorder

Reorder routes by priority.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "order": ["route-1", "route-2", "route-3"]
}
```

**Response:**
```json
{
  "reordered": true
}
```

### GET /api/tenants/:id/routes/health

Get health status for all routes in a tenant.

**Auth:** Tenant

**Response:**
```json
{
  "health": [
    {
      "route_id": "default",
      "overall_status": "healthy",
      "upstreams": [
        {
          "url": "http://localhost:8001",
          "status": "healthy",
          "consecutive_failures": 0,
          "last_check_secs_ago": 5
        }
      ],
      "synced_at": 1736700000
    }
  ]
}
```

**Overall Status Values:**
- `healthy` - All upstreams healthy
- `degraded` - Some upstreams unhealthy
- `down` - All upstreams dead
- `unknown` - No health data available (fh-client not running or route not loaded)

### GET /api/tenants/:id/routes/:rid/health

Get health status for a specific route.

**Auth:** Tenant

**Response:**
```json
{
  "route_id": "default",
  "overall_status": "degraded",
  "upstreams": [
    {
      "url": "http://localhost:8001",
      "status": "healthy",
      "consecutive_failures": 0,
      "last_check_secs_ago": 5
    },
    {
      "url": "http://localhost:8002",
      "status": "suspected",
      "consecutive_failures": 2,
      "last_check_secs_ago": 5,
      "last_failure_secs_ago": 10
    }
  ],
  "synced_at": 1736700000
}
```

**Upstream Status Values:**
- `healthy` - Upstream is responding normally
- `suspected` - Upstream has failed recently, being monitored
- `dead` - Upstream has multiple failures, in cooldown

---

## Configuration

### GET /api/tenants/:id/config

Get load balancer config overrides.

**Auth:** Tenant

**Response:**
```json
{
  "config": {
    "dead_upstream_cooldown": "30",
    "failures_until_dead": "3",
    "max_retries": "1",
    "max_body_size": "10485760"
  }
}
```

### PUT /api/tenants/:id/config

Update load balancer config.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "dead_upstream_cooldown": "60",
  "failures_until_dead": "5"
}
```

**Response:**
```json
{
  "updated": true
}
```

### GET /api/tenants/:id/quota

Get tenant quotas, preset level, pricing, and any quota warnings.

> **Agency Tier Only**: Returns 403 for non-Agency tier licenses. Per-tenant quotas are only available for Agency tier.

**Auth:** Tenant

**Response:**
```json
{
  "quota": {
    "max_routes": "20",
    "max_domains": "10",
    "max_apikeys": "5",
    "max_rps": "1000",
    "max_bandwidth": "107374182400"
  },
  "preset": "2",
  "preset_name": "Growth",
  "price_monthly": 2500,
  "price_yearly": 25000,
  "warnings": [
    {
      "type": "rps",
      "warning_at": 1704153600,
      "current": 450,
      "max": 500
    }
  ]
}
```

**Notes:**
- `preset`: Current quota preset level ("1"-"4" or "custom")
- `preset_name`: Display name of the preset (e.g., "Starter", "Growth")
- `price_monthly` / `price_yearly`: Pricing in cents (only for presets 1-4)
- `warnings`: Active quota warnings when usage exceeds 80%

### PUT /api/tenants/:id/quota

Update tenant quotas.

> **Agency Tier Only**: Returns 403 for non-Agency tier licenses.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "max_routes": "50",
  "max_domains": "25"
}
```

**Response:**
```json
{
  "updated": true
}
```

### GET /api/tenants/:id/metadata

Get tenant metadata.

**Auth:** Tenant

**Response:**
```json
{
  "metadata": {
    "plan": "starter",
    "plan_changed_at": "1704067200",
    "company": "Acme Inc"
  }
}
```

### PUT /api/tenants/:id/metadata

Update tenant metadata.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "company": "Acme Corporation"
}
```

**Response:**
```json
{
  "updated": true
}
```

### GET /api/config/defaults

Get global config defaults.

**Auth:** Super-Admin

**Response:**
```json
{
  "defaults": {
    "dead_upstream_cooldown": "30",
    "failures_until_dead": "3",
    "max_retries": "1",
    "max_body_size": "10485760"
  }
}
```

### PUT /api/config/defaults

Update global config defaults.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "dead_upstream_cooldown": "45"
}
```

**Response:**
```json
{
  "updated": true
}
```

### GET /api/config/dos-defaults

Get global DoS protection defaults.

**Auth:** Super-Admin

**Response:**
```json
{
  "defaults": {
    "mode": "block",
    "ip_burst_limit": "100",
    "ip_sustained_limit": "1000",
    "tenant_limit": "10000"
  }
}
```

### PUT /api/config/dos-defaults

Update global DoS protection defaults.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "ip_burst_limit": "150"
}
```

**Response:**
```json
{
  "updated": true
}
```

---

## API Keys

### GET /api/tenants/:id/apikeys

List tenant API keys.

**Auth:** Tenant

**Response:**
```json
{
  "apikeys": [
    {
      "id": "key-123",
      "name": "Production Key",
      "created_at": 1704067200,
      "last_used_at": 1704153600
    }
  ]
}
```

### POST /api/tenants/:id/apikeys

Create tenant API key.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "name": "CI/CD Key"
}
```

**Response:**
```json
{
  "key": "fh_key_abc123def456...",
  "id": "key-456",
  "name": "CI/CD Key",
  "created_at": 1704240000
}
```

**Note:** The full key is only returned once at creation time.

### DELETE /api/tenants/:id/apikeys/:kid

Revoke API key.

**Auth:** Tenant Write

**Response:**
```json
{
  "deleted": true
}
```

### GET /api/admin/apikeys

List super-admin API keys.

**Auth:** Super-Admin

**Response:**
```json
{
  "apikeys": [
    {
      "id": "admin-key-1",
      "name": "Automation Key",
      "created_at": 1704067200
    }
  ]
}
```

### POST /api/admin/apikeys

Create super-admin API key.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "name": "Terraform Key"
}
```

**Response:**
```json
{
  "key": "fh_key_xyz789...",
  "id": "admin-key-2",
  "name": "Terraform Key",
  "created_at": 1704240000
}
```

### DELETE /api/admin/apikeys/:kid

Revoke super-admin API key.

**Auth:** Super-Admin

**Response:**
```json
{
  "deleted": true
}
```

---

## Admin Profile

### GET /api/admin/profile

Get super-admin profile.

**Auth:** Super-Admin

**Response:**
```json
{
  "email": "admin@example.com"
}
```

### PUT /api/admin/profile

Update super-admin profile.

**Auth:** Super-Admin

**Request:**
```json
{
  "email": "newemail@example.com"
}
```

**Response:**
```json
{
  "success": true
}
```

### PUT /api/admin/password

Change super-admin password.

**Auth:** Super-Admin

**Request:**
```json
{
  "current_password": "oldpassword123",
  "new_password": "newpassword123"
}
```

**Response:**
```json
{
  "success": true
}
```

**Error (401):**
```json
{
  "error": "Current password is incorrect"
}
```

---

## Instance Access List

Manage which portal users can access this instance as super-admin.

### GET /api/admin/access

List authorized users.

**Auth:** Super-Admin

**Response:**
```json
{
  "users": [
    {
      "customer_id": "uuid-123-abc",
      "email": "admin@example.com",
      "added_at": 1704067200,
      "added_by": "__setup__"
    }
  ]
}
```

### POST /api/admin/access

Add user to access list.

**Auth:** Super-Admin

**Request:**
```json
{
  "customer_id": "uuid-456-def",
  "email": "colleague@example.com"
}
```

**Response:**
```json
{
  "added": true,
  "customer_id": "uuid-456-def",
  "email": "colleague@example.com"
}
```

**Error (409):**
```json
{
  "error": "User is already authorized"
}
```

### DELETE /api/admin/access/:customerId

Remove user from access list.

**Auth:** Super-Admin

**Response:**
```json
{
  "removed": true
}
```

**Error (400):**
```json
{
  "error": "Cannot remove the last authorized user. This would lock you out."
}
```

### GET /api/admin/access/lookup

Lookup portal user by email before adding.

**Auth:** Super-Admin

**Query Parameters:**
- `email` - Email address to lookup

**Response (found):**
```json
{
  "found": true,
  "customer_id": "uuid-456-def",
  "email": "colleague@example.com",
  "already_authorized": false
}
```

**Response (not found):**
```json
{
  "found": false,
  "email": "unknown@example.com",
  "message": "No user found with this email on the portal"
}
```

---

## Users

### GET /api/tenants/:id/users

List tenant users.

**Auth:** Tenant (admin role)

**Response:**
```json
{
  "users": [
    {
      "id": "user-123",
      "username": "operator1",
      "role": "operator",
      "enabled": true,
      "created_at": 1704067200,
      "last_login": 1704153600
    }
  ]
}
```

### POST /api/tenants/:id/users

Create user.

**Auth:** Tenant (admin role)

**Request Body:**
```json
{
  "username": "newuser",
  "password": "secure-password",
  "role": "operator"
}
```

**Values for role:** `admin`, `operator`

**Response:**
```json
{
  "user": {
    "id": "user-456",
    "username": "newuser",
    "role": "operator"
  },
  "created": true
}
```

### GET /api/tenants/:id/users/:uid

Get user details.

**Auth:** Tenant (admin role)

**Response:**
```json
{
  "id": "user-123",
  "username": "operator1",
  "role": "operator",
  "enabled": true,
  "created_at": 1704067200,
  "last_login": 1704153600
}
```

### PUT /api/tenants/:id/users/:uid

Update user.

**Auth:** Tenant (admin role)

**Request Body:**
```json
{
  "role": "admin"
}
```

**Response:**
```json
{
  "updated": true
}
```

### DELETE /api/tenants/:id/users/:uid

Delete user.

**Auth:** Tenant (admin role)

**Response:**
```json
{
  "deleted": true
}
```

### PUT /api/tenants/:id/users/:uid/password

Update user password.

**Auth:** Tenant (admin role or own user)

**Request Body:**
```json
{
  "password": "new-password"
}
```

**Response:**
```json
{
  "updated": true
}
```

### PUT /api/tenants/:id/users/:uid/enabled

Enable or disable user.

**Auth:** Tenant (admin role)

**Request Body:**
```json
{
  "enabled": false
}
```

**Response:**
```json
{
  "updated": true
}
```

---

## Plans

### GET /api/plans

List subscription plans.

**Auth:** Any Auth

**Response:**
```json
{
  "plans": [
    {
      "id": "free",
      "name": "Free",
      "description": "For everyone",
      "quotas": {
        "max_routes": 5,
        "max_domains": 2
      },
      "price_monthly": 0,
      "features": ["5 routes", "2 domains"],
      "selectable": true,
      "display_order": 1
    }
  ]
}
```

### POST /api/plans

Create plan.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "id": "enterprise",
  "name": "Enterprise",
  "description": "For large organizations",
  "quotas": {
    "max_routes": -1,
    "max_domains": -1
  },
  "price_monthly": -1,
  "features": ["Unlimited routes", "Unlimited domains", "Priority support"],
  "selectable": false,
  "display_order": 5,
  "badge": "Contact Us"
}
```

**Response:**
```json
{
  "plan": {...},
  "created": true
}
```

### PUT /api/plans/:id

Update plan.

**Auth:** Super-Admin

**Request Body:** Same as POST

**Response:**
```json
{
  "updated": true
}
```

### DELETE /api/plans/:id

Delete plan (fails if tenants are using it).

**Auth:** Super-Admin

**Response:**
```json
{
  "deleted": true
}
```

### GET /api/tenants/:id/plan

Get tenant's current plan.

**Auth:** Tenant

**Response:**
```json
{
  "plan": {
    "id": "starter",
    "name": "Starter",
    "quotas": {...}
  }
}
```

### PUT /api/tenants/:id/plan

Change tenant's plan.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "plan_id": "pro"
}
```

**Response:**
```json
{
  "updated": true,
  "quotas": {
    "max_routes": "50",
    "max_domains": "25"
  }
}
```

---

## Billing (Agency Tier)

Billing features allow Agency tier customers to assign pricing to quota presets and calculate monthly bills for their tenants. All billing endpoints require Agency license tier.

### GET /api/billing/config

Get billing configuration.

**Auth:** Super-Admin (Agency tier)

**Response:**
```json
{
  "config": {
    "enabled": true,
    "currency": "USD",
    "bandwidth_overage_enabled": true,
    "bandwidth_overage_price_per_gb": 50,
    "rps_overage_enabled": false,
    "rps_overage_price_per_100_rps": 500
  }
}
```

**Error (403):**
```json
{
  "error": "billing_requires_agency_tier",
  "message": "Billing features require Agency license tier."
}
```

### PUT /api/billing/config

Update billing configuration.

**Auth:** Super-Admin (Agency tier)

**Request Body:**
```json
{
  "enabled": true,
  "currency": "USD",
  "bandwidth_overage_enabled": true,
  "bandwidth_overage_price_per_gb": 50,
  "rps_overage_enabled": true,
  "rps_overage_price_per_100_rps": 500
}
```

**Response:**
```json
{
  "updated": true
}
```

### GET /api/billing/presets

Get preset pricing.

**Auth:** Super-Admin (Agency tier)

**Response:**
```json
{
  "presets": {
    "1": {"name": "Starter", "price": 2500},
    "2": {"name": "Growth", "price": 7500},
    "3": {"name": "Business", "price": 15000},
    "4": {"name": "Unlimited", "price": 30000}
  }
}
```

**Note:** Prices are in cents (e.g., 2500 = $25.00).

### PUT /api/billing/presets

Update preset pricing.

**Auth:** Super-Admin (Agency tier)

**Request Body:**
```json
{
  "1": 2500,
  "2": 7500,
  "3": 15000,
  "4": 30000
}
```

**Response:**
```json
{
  "updated": true
}
```

### GET /api/billing/tenants

List all tenants with billing data.

**Auth:** Super-Admin (Agency tier)

**Response:**
```json
{
  "tenants": [
    {
      "tenant_id": "acme",
      "preset": "3",
      "preset_name": "Business",
      "preset_price": 15000,
      "bandwidth_used_gb": 450,
      "bandwidth_limit_gb": 500,
      "bandwidth_overage_gb": 0,
      "bandwidth_overage_charge": 0,
      "peak_rps": 1500,
      "rps_limit": 2000,
      "rps_overage": 0,
      "rps_overage_charge": 0,
      "total_charge": 15000,
      "calculated_at": 1704153600
    }
  ],
  "total_revenue": 75000,
  "tenant_count": 5,
  "average_bill": 15000,
  "currency": "USD"
}
```

### GET /api/billing/tenants/:id

Get billing details for a specific tenant.

**Auth:** Super-Admin (Agency tier)

**Response:**
```json
{
  "tenant_id": "acme",
  "preset": "3",
  "preset_name": "Business",
  "preset_price": 15000,
  "bandwidth_used_gb": 520,
  "bandwidth_limit_gb": 500,
  "bandwidth_overage_gb": 20,
  "bandwidth_overage_charge": 1000,
  "peak_rps": 2100,
  "rps_limit": 2000,
  "rps_overage": 100,
  "rps_overage_charge": 500,
  "total_charge": 16500,
  "calculated_at": 1704153600
}
```

### POST /api/billing/calculate

Recalculate all tenant bills.

**Auth:** Super-Admin (Agency tier)

**Response:**
```json
{
  "calculated": true,
  "tenant_count": 5,
  "total_revenue": 76500,
  "calculated_at": 1704153600
}
```

### GET /api/billing/export

Export billing data.

**Auth:** Super-Admin (Agency tier)

**Query Parameters:**
- `format`: Export format: `csv` or `json` (default: `csv`)
- `period`: Billing period: `current` or `YYYY-MM` (default: `current`)

**Response (CSV):**
```csv
tenant_id,preset,preset_name,preset_price,bandwidth_used_gb,bandwidth_limit_gb,bandwidth_overage_gb,bandwidth_overage_charge,peak_rps,rps_limit,rps_overage,rps_overage_charge,total_charge
acme,3,Business,150.00,520,500,20,10.00,2100,2000,100,5.00,165.00
```

**Response (JSON):**
```json
{
  "billing_period": "2026-01",
  "currency": "USD",
  "total_revenue": 76500,
  "tenants": [...]
}
```

### GET /api/billing/history

Get billing history (archived months).

**Auth:** Super-Admin (Agency tier)

**Response:**
```json
{
  "history": [
    {
      "year": 2025,
      "month": 12,
      "period": "2025-12",
      "total_revenue": 72500,
      "tenant_count": 5,
      "calculated_at": 1704067200,
      "currency": "USD"
    }
  ]
}
```

### POST /api/billing/archive

Archive current month's billing data.

**Auth:** Super-Admin (Agency tier)

**Response:**
```json
{
  "archived": true,
  "period": "2026-01",
  "total_revenue": 76500,
  "tenant_count": 5
}
```

### GET /api/billing/history/:period

Get archived billing data for a specific month.

**Auth:** Super-Admin (Agency tier)

**Response:**
```json
{
  "period": "2025-12",
  "year": 2025,
  "month": 12,
  "total_revenue": 72500,
  "tenant_count": 5,
  "currency": "USD",
  "calculated_at": 1704067200,
  "tenants": [
    {
      "tenant_id": "acme",
      "preset": "3",
      "preset_price": 15000,
      "bandwidth_overage_charge": 0,
      "rps_overage_charge": 0,
      "total_charge": 15000
    }
  ]
}
```

### GET /api/billing/invoice-config

Get invoice configuration for generating tenant invoices.

**Auth:** Super-Admin (Agency tier)

**Response:**
```json
{
  "config": {
    "company_name": "Acme Corp",
    "company_address": "123 Main St, City, State 12345",
    "company_email": "billing@acme.com",
    "company_phone": "+1 555-123-4567",
    "tax_id": "XX-1234567",
    "logo_url": "",
    "invoice_prefix": "INV-",
    "payment_terms": "Net 30",
    "bank_name": "First National Bank",
    "bank_account": "****1234",
    "bank_routing": "****5678",
    "payment_instructions": "Please reference invoice number in payment",
    "footer_notes": "Thank you for your business",
    "auto_send_emails": false
  }
}
```

### PUT /api/billing/invoice-config

Update invoice configuration.

**Auth:** Super-Admin (Agency tier)

**Request:**
```json
{
  "company_name": "Acme Corp",
  "company_email": "billing@acme.com",
  "payment_terms": "Due on receipt",
  "auto_send_emails": true
}
```

**Response:** Same as GET

### POST /api/billing/tenants/:id/send-invoice

Send invoice email to a specific tenant.

**Auth:** Super-Admin (Agency tier)

**Query Params:**
- `period` - Billing period: "current" (default) or "YYYY-MM"

**Response:**
```json
{
  "sent": true,
  "tenant_id": "acme",
  "email": "billing@acme.com",
  "invoice_number": "INV-2026-01-acme",
  "period": "2026-01"
}
```

### POST /api/billing/send-all-invoices

Send invoices to all tenants with configured contact email.

**Auth:** Super-Admin (Agency tier)

**Query Params:**
- `period` - Billing period: "current" (default) or "YYYY-MM"

**Response:**
```json
{
  "sent": 8,
  "failed": 1,
  "skipped": 2,
  "period": "2026-01",
  "failures": [
    {"tenant_id": "bad-tenant", "error": "SMTP error"}
  ]
}
```

---

## Metrics

### GET /api/tenants/:id/metrics/summary

Get real-time metrics summary.

**Auth:** Tenant

**Response:**
```json
{
  "requests": 1234567,
  "errors": 123,
  "status_2xx": 1100000,
  "status_3xx": 50000,
  "status_4xx": 80000,
  "status_5xx": 4567,
  "bytes_in": 5368709120,
  "bytes_out": 10737418240,
  "avg_latency_ms": 45.5,
  "connections": 150,
  "websockets": 25,
  "instances": 3
}
```

### GET /api/tenants/:id/metrics/timeseries

Get time-series metrics.

**Auth:** Tenant

**Query Params:**
- `metric`: `rps`, `latency`, `errors` (default: `rps`)
- `period`: `1m`, `2m`, `5m`, `15m` (default: `2m`)

**Response:**
```json
{
  "timeseries": [
    {
      "timestamp": 1704067200,
      "value": 125.5
    }
  ]
}
```

### GET /api/tenants/:id/metrics/routes

Get per-route metrics.

**Auth:** Tenant

**Response:**
```json
{
  "routes": [
    {
      "route_id": "api-route",
      "requests": 500000,
      "errors": 50,
      "avg_latency_ms": 35.2
    }
  ]
}
```

### GET /api/tenants/:id/metrics/errors

Get recent errors.

**Auth:** Tenant

**Response:**
```json
{
  "errors": [
    {
      "timestamp": 1704153600,
      "route_id": "api-route",
      "upstream": "http://backend1:8080",
      "error": "connection refused",
      "count": 5
    }
  ]
}
```

### GET /api/tenants/:id/metrics/connections

Get per-IP connection profiles with pagination support.

**Auth:** Tenant

**Query Parameters:**
- `limit` - Number of IPs to return (default: 50, max: 200)
- `offset` - Number of IPs to skip for pagination (default: 0)
- `sort` - Sort order: `recent`, `requests`, `errors`, `botBlocks` (default: `recent`)

**Response:**
```json
{
  "connections": [
    {
      "ip": "192.168.1.100",
      "requests": 1500,
      "errors_4xx": 5,
      "errors_5xx": 2,
      "user_agent": "Mozilla/5.0...",
      "first_seen": 1704067200,
      "last_seen": 1704153600,
      "bot_block_count": 0,
      "crs_block_count": 0,
      "dos_block_count": 0,
      "is_blocked": false,
      "auto_blocked": false,
      "is_whitelisted": false
    }
  ],
  "total_tracked": 1234,
  "total_filtered": 500,
  "sort_by": "recent",
  "limit": 50,
  "offset": 0,
  "has_more": true,
  "auto_block_mode": "block",
  "auto_block_threshold": 25,
  "crs_auto_block_mode": "off",
  "crs_auto_block_threshold": 5,
  "dos_auto_block_mode": "off",
  "dos_auto_block_threshold": 5
}
```

### GET /api/tenants/:id/metrics/bot-summary

Get bot protection metrics.

**Auth:** Tenant

**Response:**
```json
{
  "total_blocked": 5000,
  "categories": {
    "scrapers": 2500,
    "spam_bots": 1500,
    "vulnerability_scanners": 1000
  },
  "top_ips": [
    {"ip": "1.2.3.4", "count": 500}
  ],
  "top_paths": [
    {"path": "/wp-admin", "count": 1000}
  ]
}
```

### GET /api/tenants/:id/metrics/crs-summary

Get WAF metrics.

**Auth:** Tenant

**Response:**
```json
{
  "total_blocked": 1000,
  "total_warned": 500,
  "categories": {
    "sqli": 300,
    "xss": 200,
    "rce": 100
  },
  "top_rules": [
    {"rule_id": "942100", "count": 150}
  ],
  "top_ips": [
    {"ip": "5.6.7.8", "count": 100}
  ]
}
```

### GET /api/tenants/:id/metrics/dos-summary

Get DoS protection metrics.

**Auth:** Tenant

**Response:**
```json
{
  "total_blocked": 10000,
  "total_throttled": 5000,
  "top_offenders": [
    {"ip": "9.10.11.12", "count": 5000}
  ],
  "recent_blocks": [...]
}
```

### GET /api/metrics/global

Get global metrics across all tenants.

**Auth:** Super-Admin

**Response:**
```json
{
  "total_requests": 50000000,
  "total_errors": 50000,
  "active_tenants": 25,
  "total_instances": 10
}
```

### GET /api/metrics/instances

Get active fh-client proxy instances with connection counts and health status.

**Auth:** Super-Admin

**Response:**
```json
{
  "instances": [
    {
      "instance_id": "a1b2c3d4-e5f6-7890-abcd-ef1234567890",
      "connections": 150,
      "websockets": 25,
      "last_heartbeat": 1705123456,
      "seconds_since_heartbeat": 2,
      "status": "healthy"
    },
    {
      "instance_id": "b2c3d4e5-f6a7-8901-bcde-f12345678901",
      "connections": 75,
      "websockets": 10,
      "last_heartbeat": 1705123450,
      "seconds_since_heartbeat": 8,
      "status": "degraded"
    }
  ],
  "count": 2,
  "total_connections": 225,
  "total_websockets": 35
}
```

**Instance Status Values:**
- `healthy` - Heartbeat received within last 5 seconds
- `degraded` - Heartbeat 5-15 seconds old (instance may be under load)
- `unhealthy` - Heartbeat >15 seconds old (instance may be failing)
- `unknown` - No heartbeat timestamp available

### DELETE /api/tenants/:id/metrics

Reset/clear all metrics.

**Auth:** Super-Admin

**Response:**
```json
{
  "deleted": true
}
```

---

## IP Blocking

### GET /api/tenants/:id/connections/blocked

Get session-blocked IPs.

**Auth:** Tenant

**Response:**
```json
{
  "blocked": [
    {
      "ip": "1.2.3.4",
      "reason": "Manual block",
      "blocked_at": 1704067200,
      "expires_at": null
    }
  ]
}
```

### POST /api/tenants/:id/connections/:ip/block

Block IP (session-based).

**Auth:** Tenant Write

**Request Body:**
```json
{
  "reason": "Suspicious activity"
}
```

**Response:**
```json
{
  "blocked": true,
  "ip": "1.2.3.4"
}
```

### DELETE /api/tenants/:id/connections/:ip/block

Unblock IP.

**Auth:** Tenant Write

**Response:**
```json
{
  "unblocked": true
}
```

### GET /api/tenants/:id/blocks/permanent

Get permanently blocked IPs.

**Auth:** Tenant

**Response:**
```json
{
  "blocks": [
    {
      "ip": "5.6.7.8",
      "added_at": 1704067200,
      "added_by": "admin",
      "note": "Known attacker"
    }
  ]
}
```

### POST /api/tenants/:id/blocks/permanent

Add permanent IP block.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "ip": "9.10.11.12",
  "note": "Repeated abuse"
}
```

**Response:**
```json
{
  "blocked": true,
  "ip": "9.10.11.12"
}
```

### DELETE /api/tenants/:id/blocks/permanent/:ip

Remove permanent block.

**Auth:** Tenant Write

**Response:**
```json
{
  "removed": true
}
```

---

## Global Whitelist

Whitelisted IPs/CIDRs bypass ALL blocking (IP blocklist, bot protection, DoS, WAF).

### GET /api/tenants/:id/whitelist

Get global whitelist.

**Auth:** Tenant

**Response:**
```json
{
  "whitelist": [
    {
      "entry": "ip:192.168.1.100",
      "type": "ip",
      "added_at": 1704067200,
      "added_by": "admin",
      "note": "Office IP"
    },
    {
      "entry": "cidr:10.0.0.0/8",
      "type": "cidr",
      "added_at": 1704067200,
      "note": "Internal network"
    }
  ]
}
```

### POST /api/tenants/:id/whitelist

Add whitelist entry.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "type": "ip",
  "value": "203.0.113.50",
  "note": "Partner API server"
}
```

**Values for type:** `ip`, `cidr`

**Response:**
```json
{
  "added": true,
  "entry": "ip:203.0.113.50"
}
```

### DELETE /api/tenants/:id/whitelist/:entry

Remove whitelist entry.

**Auth:** Tenant Write

**Note:** Entry is URI-encoded (e.g., `ip%3A192.168.1.100`)

**Response:**
```json
{
  "removed": true
}
```

### PUT /api/tenants/:id/whitelist/:entry

Update whitelist entry metadata.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "note": "Updated description"
}
```

**Response:**
```json
{
  "updated": true
}
```

---

## Bot Protection

### GET /api/bot-signatures

Get all bot signature categories.

**Auth:** Any Auth

**Response:**
```json
{
  "categories": [
    {
      "id": "scrapers",
      "name": "Web Scrapers",
      "description": "Automated content scrapers",
      "performance": "low",
      "ua_patterns": ["*bot*", "*crawler*"],
      "path_patterns": ["/robots.txt"]
    }
  ]
}
```

### GET /api/tenants/:id/bot-protection

Get tenant bot protection config.

**Auth:** Tenant

**Response:**
```json
{
  "enabled_categories": ["scrapers", "spam_bots"],
  "whitelist": [
    {"entry": "path:/health", "type": "path"},
    {"entry": "ua:Googlebot/*", "type": "ua"}
  ],
  "auto_block_config": {
    "mode": "block",
    "threshold": 25,
    "duration_hours": 24,
    "reset_mode": "daily"
  },
  "stats": {
    "total_blocked": 5000
  }
}
```

### PUT /api/tenants/:id/bot-protection/categories

Update all enabled categories.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "categories": ["scrapers", "spam_bots", "vulnerability_scanners"]
}
```

**Response:**
```json
{
  "updated": true
}
```

### PUT /api/tenants/:id/bot-protection/categories/:cat

Toggle single category.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "enabled": true
}
```

**Response:**
```json
{
  "updated": true
}
```

### POST /api/tenants/:id/bot-protection/whitelist

Add path/UA whitelist entry.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "entry": "path:/api/health"
}
```

**Format:** `path:/pattern` or `ua:User-Agent/*`

**Response:**
```json
{
  "added": true,
  "entry": "path:/api/health"
}
```

### DELETE /api/tenants/:id/bot-protection/whitelist/:entry

Remove whitelist entry.

**Auth:** Tenant Write

**Response:**
```json
{
  "removed": true
}
```

### GET /api/tenants/:id/bot-protection/recent-blocks

Get recent bot blocks.

**Auth:** Tenant

**Response:**
```json
{
  "blocks": [
    {
      "timestamp": 1704153600,
      "ip": "1.2.3.4",
      "category": "scrapers",
      "path": "/products",
      "ua": "python-requests/2.28"
    }
  ]
}
```

### GET /api/tenants/:id/bot-protection/auto-block

Get auto-block escalation config.

**Auth:** Tenant

**Response:**
```json
{
  "mode": "block",
  "threshold": 25,
  "duration_hours": 24,
  "reset_mode": "daily",
  "last_reset": 1704067200
}
```

### PUT /api/tenants/:id/bot-protection/auto-block

Update auto-block config.

**Auth:** Tenant Write

**Request Body:**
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

**Response:**
```json
{
  "updated": true
}
```

### POST /api/tenants/:id/bot-protection/auto-block/reset-counts

Reset bot block counts.

**Auth:** Tenant Write

**Response:**
```json
{
  "reset": true
}
```

---

## OWASP CRS / WAF (Global)

Super-admin endpoints for managing the CRS rule database.

### GET /api/crs/releases

List available CRS versions from GitHub.

**Auth:** Super-Admin

**Response:**
```json
{
  "releases": [
    {
      "version": "v4.0.0",
      "published_at": "2024-01-15T00:00:00Z",
      "download_url": "https://github.com/..."
    }
  ]
}
```

### GET /api/crs/settings

Get CRS database settings.

**Auth:** Super-Admin

**Response:**
```json
{
  "version": "v4.0.0",
  "loaded_at": 1704067200,
  "rule_count": 1500
}
```

### GET /api/crs/status

Get CRS loading status.

**Auth:** Super-Admin

**Response:**
```json
{
  "status": "ready",
  "error": null
}
```

**Values:** `not_configured`, `downloading`, `loading`, `ready`, `error`

### GET /api/crs/progress

Get download/load progress.

**Auth:** Super-Admin

**Response:**
```json
{
  "status": "downloading",
  "progress": 45.5,
  "current": "REQUEST-942-APPLICATION-ATTACK-SQLI.conf",
  "total": "150 files"
}
```

### POST /api/crs/download

Download CRS from GitHub.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "version": "v4.0.0"
}
```

**Response:**
```json
{
  "downloading": true,
  "version": "v4.0.0"
}
```

### POST /api/crs/load

Parse and load CRS rules into Redis.

**Auth:** Super-Admin

**Response:**
```json
{
  "loaded": true,
  "rule_count": 1500,
  "categories": 15
}
```

### GET /api/crs/presets

List application presets.

**Auth:** Super-Admin

**Response:**
```json
{
  "presets": [
    {
      "id": "wordpress",
      "name": "WordPress",
      "description": "Optimized for WordPress sites",
      "exclusions": ["942100", "942200"],
      "categories": ["sqli", "xss"]
    }
  ]
}
```

### GET /api/crs/performance-stats

Get rule counts by performance tier.

**Auth:** Super-Admin

**Response:**
```json
{
  "essential": 150,
  "balanced": 500,
  "comprehensive": 1500
}
```

### GET /api/crs/backup

Export CRS rules as JSON backup.

**Auth:** Super-Admin

**Response:**
```json
{
  "backup": {
    "version": "v4.0.0",
    "exported_at": 1704153600,
    "rules": [...]
  }
}
```

### POST /api/crs/restore

Restore CRS rules from backup.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "backup": {...}
}
```

**Response:**
```json
{
  "restored": true
}
```

---

## OWASP CRS / WAF (Per-Tenant)

### GET /api/tenants/:id/crs

Get tenant CRS configuration.

**Auth:** Tenant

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
  "preset_applied_at": 1704067200,
  "categories": ["sqli", "xss", "rce"],
  "exclusions": ["942100"],
  "inclusions": [],
  "whitelist": ["/health", "/api/webhook"]
}
```

### PUT /api/tenants/:id/crs

Update CRS configuration.

**Auth:** Tenant Write

**Request Body:**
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

**Notes:**
- Phase 1 and 2 inspect incoming requests and are enabled by default
- Phase 3 and 4 inspect outgoing responses and are opt-in
- Phase 4 requires response body buffering, which impacts throughput
- Anomaly scores accumulate across all enabled phases (e.g., if request scores 3 in Phase 2 and response scores 3 in Phase 3, total is 6)

**Response:**
```json
{
  "updated": true
}
```

### PUT /api/tenants/:id/crs/categories/:cat

Toggle WAF category.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "enabled": true
}
```

**Response:**
```json
{
  "updated": true
}
```

### GET /api/tenants/:id/crs/categories/:cat/rules

List rules in category.

**Auth:** Tenant

**Response:**
```json
{
  "rules": [
    {
      "id": "942100",
      "name": "SQL Injection Attack Detected",
      "description": "Detects basic SQL injection attempts",
      "tier": "essential",
      "excluded": false,
      "included": false
    }
  ]
}
```

### PUT /api/tenants/:id/crs/categories/:cat/rules

Bulk update rules in category.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "rules": [
    {"id": "942100", "excluded": true},
    {"id": "942200", "excluded": false}
  ]
}
```

**Response:**
```json
{
  "updated": true
}
```

### POST /api/tenants/:id/crs/categories/:cat/reset

Reset category to tier defaults.

**Auth:** Tenant Write

**Response:**
```json
{
  "reset": true
}
```

### POST /api/tenants/:id/crs/exclusions

Add rule exclusion.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "rule_id": "942100",
  "note": "False positive on /api endpoint"
}
```

**Response:**
```json
{
  "added": true,
  "rule_id": "942100"
}
```

### DELETE /api/tenants/:id/crs/exclusions/:rule

Remove rule exclusion.

**Auth:** Tenant Write

**Response:**
```json
{
  "removed": true
}
```

### POST /api/tenants/:id/crs/inclusions

Add rule inclusion (force enable).

**Auth:** Tenant Write

**Request Body:**
```json
{
  "rule_id": "942100"
}
```

**Response:**
```json
{
  "added": true
}
```

### DELETE /api/tenants/:id/crs/inclusions/:rule

Remove rule inclusion.

**Auth:** Tenant Write

**Response:**
```json
{
  "removed": true
}
```

### POST /api/tenants/:id/crs/whitelist

Add path whitelist (skip WAF).

**Auth:** Tenant Write

**Request Body:**
```json
{
  "path": "/health",
  "note": "Health check endpoint"
}
```

**Response:**
```json
{
  "added": true,
  "path": "/health"
}
```

### DELETE /api/tenants/:id/crs/whitelist/:path

Remove path whitelist.

**Auth:** Tenant Write

**Response:**
```json
{
  "removed": true
}
```

### GET /api/tenants/:id/crs/recent-blocks

Get recent WAF blocks.

**Auth:** Tenant

**Response:**
```json
{
  "blocks": [
    {
      "timestamp": 1704153600,
      "ip": "1.2.3.4",
      "rule_id": "942100",
      "rule_message": "SQL Injection Attack Detected",
      "path": "/api/users",
      "method": "POST",
      "score": 8
    }
  ]
}
```

### POST /api/tenants/:id/crs/preset

Apply application preset.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "preset_id": "wordpress"
}
```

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

**Auth:** Tenant Write

**Response:**
```json
{
  "cleared": true
}
```

### POST /api/tenants/:id/crs/test

Evaluate a sample request with the tenant's live rules, without proxying it.

**Auth:** Tenant

**Request Body:** (`path` must start with `/`; the query string can be in `path` or in `query_string`)
```json
{
  "method": "GET",
  "path": "/api/users",
  "query_string": "id=1%27%20UNION%20SELECT%20password%20FROM%20users--",
  "headers": {
    "Accept": "application/json"
  },
  "body": ""
}
```

**Response:**
```json
{
  "test_mode": true,
  "would_block": true,
  "anomaly_score": 5,
  "anomaly_threshold": 5,
  "total_matches": 1,
  "phase1_matches": 0,
  "phase2_matches": 1,
  "matches": [
    {
      "rule_id": "942270",
      "category": "sqli",
      "severity": "Critical",
      "score": 0,
      "message": "Looking for basic sql injection... (anomaly score 5 reached threshold 5)",
      "matched_var": "ARGS:id",
      "matched_data": "1' UNION SELECT password FROM users--",
      "would_block": true
    }
  ]
}
```

### GET /api/tenants/:id/crs/auto-block

Get auto-block escalation config.

**Auth:** Tenant

**Response:**
```json
{
  "mode": "block",
  "threshold": 5,
  "duration_hours": 24,
  "reset_mode": "daily",
  "last_reset": 1704067200
}
```

### PUT /api/tenants/:id/crs/auto-block

Update auto-block config.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "mode": "block",
  "threshold": 10,
  "duration_hours": 48,
  "reset_mode": "rolling"
}
```

**Response:**
```json
{
  "updated": true
}
```

### POST /api/tenants/:id/crs/auto-block/reset

Reset CRS block counts.

**Auth:** Tenant Write

**Response:**
```json
{
  "reset": true
}
```

---

## DoS Protection

### GET /api/tenants/:id/dos

Get DoS protection configuration.

**Auth:** Tenant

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

**Auth:** Tenant Write

**Request Body:**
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

**Response:**
```json
{
  "updated": true
}
```

### GET /api/tenants/:id/dos/status

Get real-time attack status.

**Auth:** Tenant

**Response:**
```json
{
  "under_attack": false,
  "active_blocks": 5,
  "recent_attacks": [
    {
      "type": "http_flood",
      "severity": "medium",
      "started_at": 1704150000,
      "ended_at": 1704153600,
      "source_ips": ["1.2.3.4", "5.6.7.8"]
    }
  ]
}
```

### GET /api/tenants/:id/dos/blocks

Get currently blocked IPs.

**Auth:** Tenant

**Response:**
```json
{
  "blocks": [
    {
      "ip": "1.2.3.4",
      "reason": "burst_limit",
      "blocked_at": 1704153600,
      "expires_at": 1704157200,
      "penalty_level": 2
    }
  ]
}
```

### POST /api/tenants/:id/dos/blocks

Manually block IP.

**Auth:** Tenant Write

**Request Body:**
```json
{
  "ip": "9.10.11.12",
  "note": "Suspected attacker"
}
```

**Response:**
```json
{
  "blocked": true,
  "ip": "9.10.11.12"
}
```

### DELETE /api/tenants/:id/dos/blocks/:ip

Unblock IP.

**Auth:** Tenant Write

**Response:**
```json
{
  "unblocked": true
}
```

### POST /api/tenants/:id/dos/reset-counters

Reset rate limit counters.

**Auth:** Tenant Write

**Response:**
```json
{
  "reset": true
}
```

### GET /api/tenants/:id/dos/attacks

Get attack history.

**Auth:** Tenant

**Response:**
```json
{
  "attacks": [
    {
      "timestamp": 1704150000,
      "type": "http_flood",
      "severity": "high",
      "duration_secs": 3600,
      "source_ips": ["1.2.3.4"],
      "requests_blocked": 50000,
      "impact": {
        "peak_rps": 10000,
        "normal_rps": 100
      }
    }
  ]
}
```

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

### GET /api/tenants/:id/trust

Get trust system configuration and statistics.

**Auth:** Tenant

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

**Auth:** Tenant Write

**Request Body:**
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

**Response:**
```json
{
  "success": true
}
```

### GET /api/tenants/:id/trust/stats

Get trust level distribution statistics only.

**Auth:** Tenant

**Response:**
```json
{
  "total_profiles": 1234,
  "unknown_count": 500,
  "establishing_count": 400,
  "trusted_count": 300,
  "suspect_count": 30,
  "malicious_count": 4
}
```

### GET /api/tenants/:id/trust/events

Get recent trust level change events.

**Auth:** Tenant

**Query Parameters:**
- `limit` - Max events to return (default: 50, max: 100)

**Response:**
```json
{
  "events": [
    {
      "timestamp": 1704153600,
      "ip_masked": "192.168.1.xxx",
      "ip_hash": "abc123",
      "previous_level": 2,
      "previous_level_name": "Trusted",
      "new_level": 3,
      "new_level_name": "Suspect",
      "trigger": "waf_block"
    }
  ]
}
```

### GET /api/tenants/:id/trust/lookup/:ip

Lookup trust profile for a specific IP address.

**Auth:** Tenant

**Response (found):**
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

**Response (not found):**
```json
{
  "found": false,
  "ip": "192.168.1.xxx"
}
```

### POST /api/tenants/:id/trust/reset/:ip

Reset an IP's trust profile to Unknown (level 0).

**Auth:** Super-Admin

**Response:**
```json
{
  "success": true
}
```

### POST /api/tenants/:id/trust/set-level/:ip

Manually set an IP's trust level.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "level": 2
}
```

**Values for level:** `0` (Unknown), `1` (Establishing), `2` (Trusted), `3` (Suspect), `4` (Malicious)

**Response:**
```json
{
  "success": true
}
```

**Error Response (invalid level):**
```json
{
  "error": "Invalid level: must be 0-4"
}
```

---

## GeoIP Database

### GET /api/geoip/settings

Get MaxMind settings.

**Auth:** Super-Admin

**Response:**
```json
{
  "account_id": "123456",
  "license_key": "***masked***",
  "last_updated": 1704067200,
  "country_version": "20240115",
  "asn_version": "20240115"
}
```

### PUT /api/geoip/settings

Update MaxMind credentials.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "account_id": "123456",
  "license_key": "your-license-key"
}
```

**Response:**
```json
{
  "updated": true
}
```

### GET /api/geoip/status

Get database status.

**Auth:** Super-Admin

**Response:**
```json
{
  "status": "ready",
  "country_entries": 500000,
  "asn_entries": 100000,
  "last_updated": 1704067200
}
```

**Values for status:** `ready`, `loading`, `error`, `not_configured`

### GET /api/geoip/progress

Get download/load progress.

**Auth:** Super-Admin

**Response:**
```json
{
  "status": "downloading",
  "progress": 75.5,
  "current_file": "GeoLite2-Country.tar.gz"
}
```

### POST /api/geoip/download

Download databases from MaxMind.

**Auth:** Super-Admin

**Response:**
```json
{
  "downloading": true,
  "message": "Downloading GeoLite2 databases..."
}
```

### POST /api/geoip/load

Parse and load into Redis.

**Auth:** Super-Admin

**Response:**
```json
{
  "loaded": true,
  "country_ranges": 500000,
  "asn_ranges": 100000
}
```

### GET /api/geoip/lookup/:ip

Test GeoIP lookup.

**Auth:** Super-Admin

**Response:**
```json
{
  "ip": "8.8.8.8",
  "country": "US",
  "country_name": "United States",
  "asn": "AS15169",
  "organization": "Google LLC"
}
```

---

## Raw Redis Access

Super-admin only endpoints for direct Redis access.

### GET /api/raw/keys

Scan for keys.

**Auth:** Super-Admin

**Query Params:**
- `pattern`: Key pattern (default: `*`)

**Response:**
```json
{
  "keys": ["fh:tenant:acme:routes", "fh:tenant:acme:config"]
}
```

### GET /api/raw/key/:key

Get key value.

**Auth:** Super-Admin

**Response:**
```json
{
  "key": "fh:tenant:acme:enabled",
  "value": "true",
  "type": "string",
  "ttl": -1
}
```

### PUT /api/raw/key/:key

Set key value.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "value": "new-value",
  "ttl": 3600
}
```

**Response:**
```json
{
  "set": true
}
```

### DELETE /api/raw/key/:key

Delete key.

**Auth:** Super-Admin

**Response:**
```json
{
  "deleted": true
}
```

### POST /api/raw/command

Execute raw Redis command.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "command": "MGET",
  "args": ["key1", "key2", "key3"]
}
```

**Response:**
```json
{
  "result": ["value1", "value2", null]
}
```

### POST /api/pubsub/publish

Publish to Redis channel.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "channel": "fh:routes:updates",
  "message": {
    "action": "reload_all"
  }
}
```

**Response:**
```json
{
  "published": true,
  "subscribers": 3
}
```

---

## License Management

Endpoints for managing Yaimbo license keys.

### GET /api/admin/license

Get current license status.

**Auth:** Super-Admin

**Response:**
```json
{
  "status": "active",
  "has_license": true,
  "grace_days_remaining": 0,
  "max_domains": 100,
  "current_domains": 25,
  "max_tenants": 5,
  "current_tenants": 2,
  "tier": "business",
  "api_access": true,
  "per_tenant_billing": false,
  "message": "License is active",
  "license": {
    "license_id": "lic_abc123",
    "customer": "Acme Inc",
    "email": "admin@acme.com",
    "type": "yearly",
    "issued_at": 1704067200,
    "expires_at": 1735689600,
    "validated_at": 1704153600
  }
}
```

**Response Fields:**
- `status` - License status (see values below)
- `has_license` - Whether a license is installed
- `grace_days_remaining` - Days left in grace period (0 if active or no grace)
- `max_domains` - Domain limit from license
- `current_domains` - Current domain count
- `max_tenants` - Tenant limit from license (0 = unlimited for Agency)
- `current_tenants` - Current tenant count (excluding default)
- `tier` - License tier: `free`, `personal`, `professional`, `business`, `agency`
- `api_access` - Whether REST API access is enabled (Professional+)
- `per_tenant_billing` - Whether per-tenant billing is active (Agency only)
- `message` - Human-readable status message
- `license` - License details (only present if has_license is true)

**Status Values:**
- `active` - Valid license
- `expired` - License expired, within 14-day grace period
- `expiredNoGrace` - License expired, grace period ended
- `exceeded` - Domain limit exceeded
- `unlicensed` - No license installed (free tier)
- `released` - License released to portal

### PUT /api/admin/license

Upload a license key manually.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "license_key": "eyJsaWNlbnNlX2lkIjoibGljXzEyMy..."
}
```

**Response:**
```json
{
  "success": true,
  "status": "active",
  "license_id": "lic_abc123",
  "customer": "Acme Inc",
  "max_domains": 100,
  "expires_at": 1735689600
}
```

**Error (400):**
```json
{
  "error": "Invalid license signature"
}
```

### POST /api/admin/license/activate

Activate a license by ID from the portal. Requires a JWT token from a prior login/lookup call for portal authentication.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "license_id": "lic_abc123",
  "portal_url": "https://portal.yaimbo.example.com",
  "token": "eyJhbGciOiJIUzI1NiIs..."
}
```

**Response:**
```json
{
  "success": true,
  "status": "active",
  "license_id": "lic_abc123",
  "customer": "Acme Inc",
  "max_domains": 100
}
```

**Error (409):**
```json
{
  "error": "License already activated on another instance"
}
```

### POST /api/admin/license/lookup

Lookup licenses by customer email and password. Authenticates with the license portal, then returns a list of licenses for the authenticated user. Credentials are stored for auto-refresh re-authentication.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "email": "customer@example.com",
  "password": "portal-password"
}
```

**Response:**
```json
{
  "success": true,
  "count": 2,
  "licenses": [
    {
      "id": "lic_abc123",
      "tier": "professional",
      "type": "yearly",
      "status": "active",
      "max_domains": 10,
      "max_tenants": 2,
      "expires_at": "2025-12-31T23:59:59Z",
      "is_expired": false,
      "bound_instance_id": null,
      "is_bound": false
    },
    {
      "id": "lic_def456",
      "tier": "business",
      "type": "monthly",
      "status": "active",
      "max_domains": 50,
      "max_tenants": 5,
      "expires_at": "2025-02-28T23:59:59Z",
      "is_expired": false,
      "bound_instance_id": "inst_xyz",
      "is_bound": true
    }
  ]
}
```

**Error (404):**
```json
{
  "error": "No customer found with this email"
}
```

### POST /api/admin/license/lookup-linked

Lookup licenses using stored portal credentials (from account linking during setup). Used by the "Activate License" button in Settings. Does not require email/password - uses the JWT token stored during setup wizard account linking.

**Auth:** Super-Admin

**Request Body:** None (uses stored credentials)

**Response:**
```json
{
  "success": true,
  "count": 2,
  "licenses": [
    {
      "id": "lic_abc123",
      "tier": "professional",
      "type": "yearly",
      "status": "active",
      "max_domains": 10,
      "max_tenants": 2,
      "expires_at": "2025-12-31T23:59:59Z",
      "is_expired": false,
      "bound_instance_id": null,
      "is_bound": false
    }
  ],
  "token": "jwt_token_for_activation"
}
```

**Error (401):**
```json
{
  "error": "lookup_failed",
  "message": "No portal account linked. Please link your account in Settings."
}
```

**Error (401):**
```json
{
  "error": "lookup_failed",
  "message": "Portal session expired. Please re-authenticate."
}
```

### POST /api/admin/license/refresh

Force refresh the license from the portal.

**Auth:** Super-Admin

**Response:**
```json
{
  "success": true,
  "refreshed": true,
  "expires_at": 1735689600
}
```

**Error (404):**
```json
{
  "error": "No license configured for auto-fetch"
}
```

### POST /api/admin/license/release

Release the license back to the portal (for transfer).

**Auth:** Super-Admin

**Response:**
```json
{
  "success": true,
  "released": true,
  "message": "License released. You can now activate it on another instance."
}
```

### GET /api/admin/license/portal-email

Get the stored portal email for UI pre-population. Used by the admin UI to pre-fill the email field when authenticating with the license portal.

**Auth:** Super-Admin

**Response:**
```json
{
  "email": "admin@example.com"
}
```

**Response (no stored email):**
```json
{
  "email": null
}
```

### DELETE /api/admin/license

Remove the license (reverts to trial/unlicensed).

**Auth:** Super-Admin

**Response:**
```json
{
  "success": true,
  "removed": true,
  "new_status": "trial"
}
```

---

## Attack Dashboard

Real-time attack visualization and analytics for the world map dashboard.

### GET /api/public/attacks/map

Get aggregated attack flows for the public marketing map (anonymized).

**Auth:** No Auth

**Query Parameters:**
- `timeRange`: Time range filter: `1h`, `6h`, `24h` (default), `7d`, `30d`

**Response:**
```json
{
  "flows": [
    {
      "origin": {
        "city": "Beijing",
        "country": "CN",
        "lat": 39.9,
        "lon": 116.4
      },
      "destination": {
        "region": "us-east-1",
        "name": "US East (Virginia)",
        "lat": 37.5,
        "lon": -77.5
      },
      "volume": 400,
      "bot": 200,
      "waf": 150,
      "dos": 50
    }
  ],
  "origins": [
    {
      "city": "Beijing",
      "country": "CN",
      "lat": 39.9,
      "lon": 116.4,
      "total": 400
    }
  ],
  "destinations": [
    {
      "region": "us-east-1",
      "name": "US East (Virginia)",
      "lat": 37.5,
      "lon": -77.5,
      "total": 600
    }
  ],
  "period": {
    "start": "2024-01-08T00:00:00Z",
    "end": "2024-01-09T00:00:00Z"
  },
  "totals": {
    "attacks": 5000,
    "bot": 2500,
    "waf": 1800,
    "dos": 700
  }
}
```

### GET /api/public/attacks/stats

Get high-level attack statistics for marketing display.

**Auth:** No Auth

**Response:**
```json
{
  "blockedToday": 15234,
  "blockedThisWeek": 89567,
  "blockedThisMonth": 345678,
  "topAttackTypes": {
    "bot": 45,
    "waf": 35,
    "dos": 20
  },
  "topCountries": [
    {"country": "CN", "count": 12500},
    {"country": "RU", "count": 8900},
    {"country": "US", "count": 5600}
  ]
}
```

### GET /api/dev/attacks/summary

Get global attack totals with customer breakdown.

**Auth:** Super-Admin

**Query Parameters:**
- `timeRange`: Time range filter: `1h`, `6h`, `24h` (default), `7d`, `30d`

**Response:**
```json
{
  "total_attacks": 50000,
  "bot_blocked": 25000,
  "waf_blocked": 18000,
  "waf_warned": 5000,
  "dos_blocked": 7000,
  "dos_throttled": 3000,
  "top_origins": [
    {"city": "Beijing", "country": "CN", "count": 12500}
  ],
  "top_destinations": [
    {"region": "us-east-1", "count": 30000}
  ],
  "by_license": [
    {"license_id": "lic_abc123", "customer": "Acme Inc", "attacks": 15000}
  ]
}
```

### GET /api/dev/attacks/map

Get detailed attack flows with customer attribution.

**Auth:** Super-Admin

**Query Parameters:**
- `timeRange`: Time range filter: `1h`, `6h`, `24h` (default), `7d`, `30d`

**Response:** Same structure as `/api/public/attacks/map`, plus additional fields:

```json
{
  "flows": [...],
  "origins": [...],
  "destinations": [...],
  "period": {...},
  "totals": {...},
  "by_customer": [
    {
      "license_id": "lic_abc123",
      "customer": "Acme Inc",
      "bot": 5000,
      "waf": 3500,
      "dos": 1500
    }
  ]
}
```

### GET /api/dev/attacks/timeline

Get hourly attack counts for time-series charts.

**Auth:** Super-Admin

**Query Parameters:**
- `timeRange`: Time range filter: `1h`, `6h`, `24h` (default), `7d`, `30d`

**Response:**
```json
{
  "timeline": [
    {
      "hour": "2024-01-09T00:00:00Z",
      "bot": 500,
      "waf": 350,
      "dos": 150,
      "total": 1000
    },
    {
      "hour": "2024-01-09T01:00:00Z",
      "bot": 480,
      "waf": 320,
      "dos": 200,
      "total": 1000
    }
  ]
}
```

### GET /api/dev/attacks/flows

Get origin→destination flows for arrow visualization.

**Auth:** Super-Admin

**Query Parameters:**
- `timeRange`: Time range filter: `1h`, `6h`, `24h` (default), `7d`, `30d`
- `limit`: Max flows to return (default: 50)

**Response:**
```json
{
  "flows": [
    {
      "origin": {
        "city": "Beijing",
        "country": "CN",
        "lat": 39.9,
        "lon": 116.4
      },
      "destination": {
        "region": "us-east-1",
        "name": "US East (Virginia)",
        "lat": 37.5,
        "lon": -77.5
      },
      "volume": 400,
      "bot": 200,
      "waf": 150,
      "dos": 50
    }
  ]
}
```

### GET /api/dev/attacks/license/:id

Get per-license attack drill-down.

**Auth:** Super-Admin

**Query Parameters:**
- `timeRange`: Time range filter: `1h`, `6h`, `24h` (default), `7d`, `30d`

**Response:**
```json
{
  "license_id": "lic_abc123",
  "customer": "Acme Inc",
  "total_attacks": 15000,
  "bot_blocked": 7500,
  "waf_blocked": 5000,
  "waf_warned": 1000,
  "dos_blocked": 2500,
  "dos_throttled": 500,
  "top_origins": [
    {"city": "Beijing", "country": "CN", "count": 5000}
  ],
  "destination_region": "us-east-1",
  "bot_by_category": {
    "credential_probing": 3000,
    "scraper": 2500,
    "spam_bot": 2000
  },
  "waf_by_category": {
    "sqli": 2000,
    "xss": 1500,
    "rce": 1000
  }
}
```

---

## Phone-Home Analytics

Optional anonymous usage analytics for product improvement.

### GET /api/admin/phone-home

Get phone-home settings.

**Auth:** Super-Admin

**Response:**
```json
{
  "enabled": false,
  "url": "https://portal.yaimbo.example.com/api/phone-home",
  "last_report": 1704153600
}
```

### PUT /api/admin/phone-home

Update phone-home settings.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "enabled": true,
  "url": "https://portal.yaimbo.example.com/api/phone-home"
}
```

**Response:**
```json
{
  "updated": true
}
```

### POST /api/admin/phone-home/report

Manually trigger a phone-home report.

**Auth:** Super-Admin

**Response:**
```json
{
  "success": true,
  "reported_at": 1704153600
}
```

**Error (400):**
```json
{
  "error": "Phone-home is disabled"
}
```

---

## Version Check

Check for available Yaimbo updates.

### GET /api/admin/version-check

Check if a newer version is available.

**Auth:** Super-Admin

**Response:**
```json
{
  "current_version": "0.1.13",
  "latest_version": "0.1.14",
  "update_available": true,
  "release_notes_url": "https://github.com/rob-linton/yaimbo-release/releases",
  "docker_image": "yaimbo/all-in-one"
}
```

**Note:** Results are cached for 1 hour to avoid spamming the portal.

### POST /api/admin/version-check/dismiss

Dismiss the update banner for a specific version.

**Auth:** Super-Admin

**Request Body:**
```json
{
  "version": "0.1.14"
}
```

**Response:**
```json
{
  "success": true
}
```

### GET /api/admin/version-check/dismissed

Get the version for which the update banner was dismissed.

**Auth:** Super-Admin

**Response:**
```json
{
  "dismissed_version": "0.1.14"
}
```

---

## Billing Report

Super-admin billing report for agency invoicing. Shows tenant usage, costs by quota preset level, and supports CSV export.

### GET /api/billing/report

Get detailed billing data for all tenants.

**Auth:** Super-Admin

**Response:**
```json
{
  "tenants": [
    {
      "tenant_id": "acme",
      "tenant_name": "Acme Corp",
      "email": "admin@acme.com",
      "preset_level": "2",
      "preset_name": "Growth",
      "price_monthly": 2500,
      "price_yearly": 25000,
      "bandwidth_used": 53687091200,
      "peak_rps": 450,
      "billing_cycle_start": 1704067200,
      "status": "active",
      "has_warnings": false
    }
  ],
  "generated_at": 1704153600
}
```

### GET /api/billing/summary

Get aggregated billing summary by quota preset level.

**Auth:** Super-Admin

**Response:**
```json
{
  "by_preset": [
    {
      "level": "1",
      "name": "Starter",
      "price_monthly": 0,
      "price_yearly": 0,
      "tenant_count": 3,
      "subtotal_monthly": 0,
      "subtotal_yearly": 0
    },
    {
      "level": "2",
      "name": "Growth",
      "price_monthly": 2500,
      "price_yearly": 25000,
      "tenant_count": 5,
      "subtotal_monthly": 12500,
      "subtotal_yearly": 125000
    }
  ],
  "total_tenants": 8,
  "total_monthly": 12500,
  "total_yearly": 125000,
  "generated_at": 1704153600
}
```

### GET /api/billing/export

Download billing data as CSV.

**Auth:** Super-Admin

**Response:** CSV file download with Content-Type: text/csv

---

## Notifications

Super-admin notifications for auto-upgrade alerts and system events.

### GET /api/notifications

List notifications with pagination.

**Auth:** Super-Admin

**Query Parameters:**
- `limit` (optional): Number of notifications to return (default: 20)
- `offset` (optional): Pagination offset (default: 0)
- `unread_only` (optional): Filter to unread only (default: false)

**Response:**
```json
{
  "notifications": [
    {
      "id": "notif-uuid-123",
      "type": "auto_upgrade",
      "tenant_id": "acme",
      "tenant_name": "Acme Corp",
      "old_plan": "Starter",
      "new_plan": "Growth",
      "reason": "rps_exceeded",
      "timestamp": 1704153600,
      "read": false
    }
  ],
  "total": 15,
  "unread_count": 3,
  "limit": 20,
  "offset": 0
}
```

### GET /api/notifications/unread-count

Get count of unread notifications.

**Auth:** Super-Admin

**Response:**
```json
{
  "unread_count": 3
}
```

### PUT /api/notifications/:id/read

Mark a notification as read.

**Auth:** Super-Admin

**Response:**
```json
{
  "success": true
}
```

### PUT /api/notifications/read-all

Mark all notifications as read.

**Auth:** Super-Admin

**Response:**
```json
{
  "success": true,
  "marked_count": 5
}
```

### DELETE /api/notifications/:id

Delete/dismiss a notification.

**Auth:** Super-Admin

**Response:**
```json
{
  "success": true
}
```

---

## AI Assistant

AI-powered WAF configuration assistant. Requires **Professional+ tier** license.

### POST /api/tenants/:id/ai-assistant/analyze

Send a message and get AI analysis/recommendations.

**Auth:** Tenant (Professional+ tier required)

**Request:**
```json
{
  "message": "My WordPress site has too many false positives",
  "mode": "plan",
  "session_id": "optional-uuid",
  "history": []
}
```

**Mode values:**
- `plan` (default) - AI suggests but does not apply changes
- `ask` - AI proposes each change individually for confirmation
- `auto` - AI applies changes automatically

**Response:**
```json
{
  "session_id": "uuid",
  "message": "I analyzed your WAF configuration...",
  "pending_actions": [
    {
      "id": "action-uuid-1",
      "tool": "apply_preset",
      "parameters": {"preset_id": "wordpress"},
      "reason": "Detected WordPress paths in 78% of blocked requests",
      "impact": "Will exclude 12 rules known to cause WP false positives"
    }
  ],
  "applied_actions": [],
  "analysis": {
    "health_score": 62,
    "false_positive_estimate": "high",
    "detected_application": "wordpress"
  }
}
```

---

### POST /api/tenants/:id/ai-assistant/apply

Apply approved AI actions.

**Auth:** Tenant (Professional+ tier required, write access)

**Request:**
```json
{
  "session_id": "uuid",
  "action_ids": ["action-uuid-1", "action-uuid-2"]
}
```

**Response:**
```json
{
  "results": [
    {
      "action_id": "action-uuid-1",
      "success": true,
      "message": "Applied WordPress preset"
    }
  ]
}
```

---

### GET /api/tenants/:id/ai-assistant/history

Get AI action history.

**Auth:** Tenant (Professional+ tier required)

**Query params:**
- `limit` - Max entries (default: 50)

**Response:**
```json
{
  "history": [
    {
      "type": "analyze",
      "timestamp": 1704153600,
      "actor": "tenant:acme",
      "message": "Analyze my WAF config",
      "mode": "plan",
      "pending_actions": 3,
      "applied_actions": 0
    }
  ]
}
```

---

### GET /api/tenants/:id/ai-assistant/settings

Get AI assistant settings.

**Auth:** Tenant (Professional+ tier required)

**Response:**
```json
{
  "enabled": true,
  "mode": "plan",
  "available": true
}
```

---

### PUT /api/tenants/:id/ai-assistant/settings

Update AI assistant settings.

**Auth:** Tenant (Professional+ tier required, write access)

**Request:**
```json
{
  "enabled": true,
  "mode": "plan"
}
```

---

### DELETE /api/tenants/:id/ai-assistant/session

Clear current AI session.

**Auth:** Tenant (Professional+ tier required)

**Query params:**
- `session_id` (required) - Session to clear

---

### GET /api/tenants/:id/ai-assistant/context

Get current WAF context (for debugging).

**Auth:** Tenant (Professional+ tier required)

**Response:**
```json
{
  "tenant_id": "acme",
  "timestamp": "2026-01-23T10:30:00Z",
  "metrics_summary": {...},
  "waf_config": {...},
  "recent_blocks": [...],
  "block_analysis": {...},
  "trust_system": {...},
  "dos_status": {...},
  "available_presets": ["wordpress", "nodejs", ...],
  "detected_application_hints": {...}
}
```

---

### GET /api/ai-assistant/status

Get AI assistant configuration status (super-admin only).

**Auth:** Super-admin

**Response:**
```json
{
  "available": true,
  "model": "claude-sonnet-5-6",
  "documentation_loaded": true
}
```

---

### POST /api/tenants/:id/ai-assistant/undo

Undo a previously applied AI action.

**Auth:** Tenant (Professional+ tier required, write access)

**Request:**
```json
{
  "undo": {
    "tool": "undo_exclude_rule",
    "parameters": {"rule_id": "942100"},
    "original_action_id": "action-uuid-1"
  }
}
```

**Response:**
```json
{
  "success": true,
  "message": "Re-enabled rule 942100"
}
```

---

### GET /api/tenants/:id/ai-assistant/sessions

List recent AI sessions.

**Auth:** Tenant (Professional+ tier required)

**Query params:**
- `limit` - Max sessions (default: 10)

**Response:**
```json
{
  "sessions": [
    {
      "id": "session-uuid",
      "started_at": "2026-01-23T10:30:00Z",
      "last_activity": "2026-01-23T10:35:00Z",
      "message_count": 5,
      "pending_actions": 2,
      "applied_actions": 1
    }
  ]
}
```

---

### GET /api/tenants/:id/ai-assistant/sessions/:sessionId

Get a specific AI session with full history.

**Auth:** Tenant (Professional+ tier required)

**Response:**
```json
{
  "id": "session-uuid",
  "messages": [
    {
      "role": "user",
      "content": "Analyze my WAF config",
      "timestamp": 1704153600
    },
    {
      "role": "assistant",
      "content": "I analyzed your configuration...",
      "timestamp": 1704153605,
      "actions": [...]
    }
  ],
  "pending_actions": [...],
  "applied_results": [...],
  "started_at": 1704153600,
  "last_activity": 1704153605
}
```

---

### GET /api/tenants/:id/ai-assistant/proactive/status

Get proactive monitoring status.

**Auth:** Tenant (Professional+ tier required)

**Response:**
```json
{
  "enabled": true,
  "frequency": "daily",
  "last_run": "2026-01-22T06:00:00Z",
  "last_health_score": 87,
  "pending_issues": 1,
  "next_run": "2026-01-23T06:00:00Z"
}
```

---

### PUT /api/tenants/:id/ai-assistant/proactive/settings

Update proactive monitoring settings.

**Auth:** Tenant (Professional+ tier required, write access)

**Request:**
```json
{
  "enabled": true,
  "frequency": "daily"
}
```

**Frequency values:** `hourly`, `daily`, `weekly`

---

### POST /api/tenants/:id/ai-assistant/proactive/trigger

Manually trigger proactive analysis.

**Auth:** Tenant (Professional+ tier required, write access)

**Response:**
```json
{
  "health_score": 85,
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
  }
}
```

---

### GET /api/tenants/:id/ai-assistant/proactive/history

Get proactive analysis history.

**Auth:** Tenant (Professional+ tier required)

**Query params:**
- `limit` - Max entries (default: 10)

**Response:**
```json
{
  "history": [
    {
      "timestamp": "2026-01-22T06:00:00Z",
      "health_score": 87,
      "issues": [...],
      "metrics_summary": {...}
    }
  ]
}
```

### GET /api/tenants/:id/ai-assistant/analyze/stream

Stream AI analysis using Server-Sent Events (SSE).

**Auth:** Tenant (Professional+ tier required)

**Query params:**
- `message` - The user message/query (required)
- `mode` - Operation mode: `plan`, `ask`, `auto` (default: plan)
  - In `auto`, changes that broadly weaken protection or alter routing stay in `pending_actions` until a user approves them
- `session_id` - Optional session ID to continue conversation
- `model` - Optional preferred model override

**Response:** `text/event-stream` (SSE)

**Events:**
```
event: sessionCreated
data: {"session_id": "uuid"}

event: modelSelected
data: {"model": "claude-sonnet-5-6"}

event: status
data: {"status": "Building WAF context..."}

event: textDelta
data: {"text": "I analyzed your..."}

event: pendingActions
data: {"actions": [...]}

event: actionApplied
data: {"action_id": "uuid", "success": true, "message": "..."}

event: complete
data: {"session_id": "uuid", "message": "...", "pending_actions": [...], "usage": {...}}

event: error
data: {"error": "..."}
```

### GET /api/tenants/:id/ai-assistant/usage

Get AI usage statistics for a tenant.

**Auth:** Tenant (Professional+ tier required)

**Query params:**
- `month` - Optional month filter in `YYYY-MM` format (default: current month)

**Response:**
```json
{
  "total_requests": 150,
  "input_tokens": 250000,
  "output_tokens": 50000,
  "total_cost_cents": 135,
  "requests_by_model": {
    "claude-3-5-haiku-20241022": 100,
    "claude-sonnet-5-6": 50
  },
  "tokens_by_model": {
    "claude-3-5-haiku-20241022": 150000,
    "claude-sonnet-5-6": 150000
  },
  "period_start": "2026-01-01T00:00:00Z",
  "period_end": "2026-01-31T23:59:59Z"
}
```

### GET /api/ai-assistant/usage/global

Get global AI usage statistics (super-admin only).

**Auth:** Super-admin

**Response:**
```json
{
  "total_requests": 5000,
  "input_tokens": 10000000,
  "output_tokens": 2000000,
  "total_cost_cents": 4500,
  "requests_by_model": {},
  "tokens_by_model": {},
  "period_start": "2024-01-01T00:00:00Z",
  "period_end": "2026-01-23T12:00:00Z"
}
```

### GET /api/tenants/:id/ai-assistant/model-routing

Get model routing configuration.

**Auth:** Tenant (Professional+ tier required)

**Response:**
```json
{
  "simple_model": "claude-3-5-haiku-20241022",
  "standard_model": "claude-sonnet-5-6",
  "complex_model": "claude-opus-5-6",
  "auto_route_enabled": true
}
```

### PUT /api/tenants/:id/ai-assistant/model-routing

Update model routing configuration.

**Auth:** Tenant (Professional+ tier required, write access)

**Request:**
```json
{
  "simple_model": "claude-3-5-haiku-20241022",
  "standard_model": "claude-sonnet-5-6",
  "complex_model": "claude-opus-5-6",
  "auto_route_enabled": true
}
```

**Response:**
```json
{
  "success": true,
  "config": {
    "simple_model": "claude-3-5-haiku-20241022",
    "standard_model": "claude-sonnet-5-6",
    "complex_model": "claude-opus-5-6",
    "auto_route_enabled": true
  }
}
```

### POST /api/tenants/:id/ai-assistant/feedback

Record feedback on an AI suggestion.

**Auth:** Tenant (Professional+ tier required)

**Request:**
```json
{
  "action_id": "uuid",
  "tool": "exclude_rule",
  "outcome": "accepted",
  "modification_details": null
}
```

Valid outcomes: `accepted`, `rejected`, `modified`

**Response:**
```json
{
  "success": true
}
```

### GET /api/tenants/:id/ai-assistant/feedback/stats

Get feedback statistics for a tenant.

**Auth:** Tenant (Professional+ tier required)

**Response:**
```json
{
  "total_suggestions": 100,
  "accepted": 75,
  "rejected": 15,
  "modified": 10,
  "acceptance_rate": 0.75,
  "by_tool": {
    "exclude_rule": {
      "tool": "exclude_rule",
      "suggested": 40,
      "accepted": 35,
      "rejected": 5
    },
    "apply_preset": {
      "tool": "apply_preset",
      "suggested": 20,
      "accepted": 18,
      "rejected": 2
    }
  }
}
```

### GET /api/tenants/:id/ai-assistant/feedback/recent

Get recent feedback events.

**Auth:** Tenant (Professional+ tier required)

**Query params:**
- `limit` - Max entries (default: 50)

**Response:**
```json
{
  "feedback": [
    {
      "action_id": "uuid",
      "tenant_id": "acme",
      "tool": "exclude_rule",
      "outcome": "accepted",
      "modification_details": null,
      "timestamp": 1704153600000
    }
  ]
}
```

### GET /api/ai-assistant/feedback/global

Get global feedback statistics (super-admin only).

**Auth:** Super-admin

**Response:**
```json
{
  "total_suggestions": 5000,
  "accepted": 3750,
  "rejected": 750,
  "modified": 500,
  "acceptance_rate": 0.75,
  "by_tool": {...}
}
```

### GET /api/admin/ai/settings

Get AI assistant admin settings including API key status.

**Auth:** Super-admin

**Response:**
```json
{
  "has_api_key": true,
  "api_key_preview": "sk-ant-api...xxxx",
  "available": true,
  "model": "claude-sonnet-5-6",
  "updated_at": 1704153600
}
```

### PUT /api/admin/ai/settings

Update AI assistant admin settings (API key).

**Auth:** Super-admin

**Request:**
```json
{
  "api_key": "sk-ant-api0..."
}
```

**Response:**
```json
{
  "success": true
}
```

**Error (400 - Invalid key format):**
```json
{
  "error": "invalid_api_key",
  "message": "API key must start with sk-ant-"
}
```

---

## Audit Log

### GET /api/tenants/:id/audit

Get tenant audit log.

**Auth:** Tenant (admin role)

**Response:**
```json
{
  "audit": [
    {
      "timestamp": 1704153600,
      "action": "route_created",
      "actor": "admin@acme.com",
      "actor_type": "user",
      "details": {
        "route_id": "new-route",
        "host": "api.acme.com"
      }
    }
  ]
}
```

---

## WebSocket

### GET /api/ws/metrics

Real-time metrics streaming.

**Auth:** Bearer token (in query param or WebSocket subprotocol)

**Protocol:** WebSocket

**Message Format (Server → Client):**
```json
{
  "timestamp": 1704153600,
  "tenant_id": "acme",
  "rps": 125.5,
  "latency_ms": 45.2,
  "errors": 2,
  "status_2xx": 120,
  "status_4xx": 3,
  "status_5xx": 2,
  "connections": 150,
  "websockets": 25
}
```

**Update Frequency:** Every 1 second

---

## System Status

### GET /api/status

Check API health.

**Auth:** No Auth

**Response:**
```json
{
  "status": "ok",
  "redis": true,
  "version": "1.0.0"
}
```

---

## Error Responses

All endpoints return errors in this format:

```json
{
  "error": "Error message description"
}
```

### Common HTTP Status Codes

| Code | Description |
|------|-------------|
| 200 | Success |
| 201 | Created |
| 400 | Bad Request - Invalid input |
| 401 | Unauthorized - Missing or invalid auth |
| 403 | Forbidden - Insufficient permissions |
| 404 | Not Found - Resource doesn't exist |
| 409 | Conflict - Resource already exists |
| 429 | Too Many Requests - Rate limited |
| 500 | Internal Server Error |

---

## Rate Limiting

API requests are rate-limited per authentication:

| Auth Type | Limit |
|-----------|-------|
| No Auth | 10 req/min |
| API Key | 1000 req/min |
| Bearer Token | 1000 req/min |

Rate limit headers are included in responses:
```
X-RateLimit-Limit: 1000
X-RateLimit-Remaining: 999
X-RateLimit-Reset: 1704153660
```
