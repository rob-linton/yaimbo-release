# Yaimbo Licensing System

This document describes the Yaimbo licensing system architecture and implementation.

## Overview

The Yaimbo licensing system consists of three components:

1. **License Portal** (`yaimbo-web/`) - Customer-facing web portal for license purchase and management
2. **License Validation** (`fh-admin/`) - Server-side license verification and enforcement
3. **License Headers** (`fh-client/`) - Proxy-level license status injection

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                YAIMBO LICENSE PORTAL                             │
│                    (yaimbo-web/)                                 │
│  ┌──────────────┐  ┌──────────────┐  ┌────────────────────────┐ │
│  │   Public     │  │   Customer   │  │   Developer Dashboard  │ │
│  │   Website    │  │   Portal     │  │   (analytics, mgmt)    │ │
│  └──────────────┘  └──────────────┘  └────────────────────────┘ │
│                           │                       │              │
│                           ▼                       ▼              │
│                ┌─────────────────────────────────────┐          │
│                │     License Generation              │          │
│                │  (Ed25519 signing, Stripe, email)   │          │
│                └──────────────┬──────────────────────┘          │
└───────────────────────────────┼─────────────────────────────────┘
                                │
              License key delivered via email or auto-fetch
                                │
                                ▼
┌─────────────────────────────────────────────────────────────────┐
│                    YAIMBO INSTANCE                               │
│  ┌──────────────┐              ┌──────────────┐                 │
│  │   fh-admin   │◄────────────►│    Redis     │                 │
│  │  (validates) │              │  (stores)    │                 │
│  └──────┬───────┘              └──────────────┘                 │
│         │                                                        │
│         │ enforces limits              ┌──────────────┐         │
│         ▼                              │  fh-client   │         │
│  ┌──────────────┐                      │ (injects     │         │
│  │   Domain     │                      │  headers if  │         │
│  │   Creation   │                      │  expired)    │         │
│  │   Blocked    │                      └──────┬───────┘         │
│  └──────────────┘                             │                 │
│                                               │ opt-in          │
└───────────────────────────────────────────────┼─────────────────┘
                                                │
                                      Phone-home analytics
                                                │
                                                ▼
                               ┌────────────────────────────┐
                               │  Developer Dashboard       │
                               │  (usage metrics)           │
                               └────────────────────────────┘
```

## License Key Format

### Structure

License keys use a two-part format separated by a dot:

```
base64(JSON payload).base64(Ed25519 signature)
```

### Payload Fields

```json
{
  "license_id": "uuid",
  "customer_id": "uuid",
  "email": "customer@example.com",
  "max_domains": 50,
  "issued_at": 1704067200,
  "expires_at": 1735689600,
  "type": "yearly",
  "version": 1
}
```

### Cryptographic Security

- **Algorithm**: Ed25519 (fast, secure, small signatures)
- **Private key**: Stored securely on license portal only
- **Public key**: Embedded in fh-admin/fh-client for offline validation
- **Validation**: Completely offline - no network calls required

## License Types

| Type | Duration | Use Case |
|------|----------|----------|
| `trial` | 14 days | Evaluation period |
| `monthly` | 30 days | Subscription billing |
| `yearly` | 365 days | Annual subscription |

## Activation Methods

### Method 1: Automatic Download (Primary)

```
Customer purchases on portal
→ License generated with unique license_id
→ Customer enters license_id in fh-admin Settings
→ fh-admin fetches license from portal: GET /api/licenses/{id}/download
→ License validated and stored in Redis
→ Daily refresh checks for renewals/updates
```

### Method 2: Manual Upload (Fallback)

```
Customer purchases on portal
→ License key emailed to customer
→ Customer copies license key into fh-admin Settings
→ License validated locally and stored
```

**Use cases for manual:**
- Air-gapped installations (no outbound internet)
- Firewall restrictions
- Customer preference

## Instance Binding

Each license can only be active on **one Yaimbo instance** at a time to prevent license sharing.

### How It Works

1. **Instance ID**: UUID generated during first-run setup, stored in `fh:instance:id`
2. **Binding**: On first activation, instance_id is registered with the portal
3. **Verification**: Subsequent fetches verify instance_id matches bound instance
4. **Transfer**: Customer can release binding via portal, then re-activate on new instance

### Binding Behavior

| Scenario | Result |
|----------|--------|
| First activation | License bound to this instance |
| Same instance refreshes | Works normally |
| Different instance tries to use | Rejected with 409 Conflict |
| Manual upload (air-gapped) | No binding enforced |
| Customer releases via portal | License can be re-activated elsewhere |

## Degradation Strategy

**Critical principle**: Sites NEVER stop working. Security features stay active.

### License States

| State | Admin Access | Site Behavior |
|-------|--------------|---------------|
| `trial` | Full access | Normal |
| `active` | Full access | Normal |
| `expired` (0-14 days) | Warning banner, can't add domains | Normal |
| `expired` (>14 days) | Read-only mode | `X-Yaimbo-License: expired` header |
| `exceeded` | Can't add domains | Normal (existing domains work) |
| `unlicensed` | Read-only mode | `X-Yaimbo-License: unlicensed` header |

### 30-Day Free Trial

- Starts from first installation (`fh:initialized:timestamp`)
- Full functionality during trial
- No license required for first 30 days
- After trial: license required for write operations

### 14-Day Grace Period

- After license expires, customers have 14 days to renew
- During grace: warning banners, can't add new domains/routes
- After grace: read-only mode, header injection on sites

### Email Notifications

Countdown emails sent to super-admin email:
- 14 days before expiry
- 7 days before expiry
- 3 days before expiry
- 1 day before expiry
- On expiry

## Domain Limits

- License specifies `max_domains` field
- Global counter tracks total domains across all tenants: `fh:metrics:total:domains`
- Counter incremented on domain creation, decremented on deletion
- New domain creation blocked when limit reached
- Existing domains continue working even when exceeded

### MSP Pool Allocation

For MSP deployments:
- License is instance-level (covers all tenants)
- MSP purchases license with N domains (e.g., `max_domains: 100`)
- All tenants share from this pool
- Per-tenant quotas can be set as subset of pool

## Phone-Home Analytics (Opt-In)

Optional usage reporting for developer visibility.

### Data Collected

```json
{
  "license_key": "...",
  "instance_id": "uuid",
  "reported_at": 1704067200,
  "domain_count": 15,
  "total_requests": 1234567,
  "total_bytes_in": 987654321,
  "total_bytes_out": 123456789,
  "domains": [
    {"name": "api.example.com", "requests": 50000, "bytes_in": 1000000},
    {"name": "www.example.com", "requests": 30000, "bytes_in": 500000}
  ]
}
```

### Privacy Considerations

- **Opt-in only**: Disabled by default
- **No PII**: Domain names only, no request content
- **Aggregate metrics**: No individual request data
- **Clear disclosure**: UI explains what is collected

## Redis Key Schema

### License Keys (fh-admin)

```
fh:instance:id                    STRING  Instance UUID (immutable)
fh:license:key                    STRING  Raw license key (signed)
fh:license:id                     STRING  License ID (for auto-fetch)
fh:license:mode                   STRING  "auto" | "manual"
fh:license:portal_url             STRING  Portal API URL
fh:license:last_fetch             STRING  Unix timestamp
fh:license:status                 STRING  trial|active|expired|exceeded|unlicensed
fh:license:max_domains            STRING  Domain limit
fh:license:expires_at             STRING  Unix timestamp
fh:license:issued_at              STRING  Unix timestamp
fh:license:customer               STRING  Customer name
fh:license:email                  STRING  Customer email
fh:license:license_id             STRING  UUID for tracking
fh:license:validated_at           STRING  Last validation timestamp
fh:license:public_key             STRING  Ed25519 public key
```

### Email Tracking

```
fh:license:email_sent:14          STRING  Timestamp when 14-day warning sent
fh:license:email_sent:7           STRING  Timestamp when 7-day warning sent
fh:license:email_sent:3           STRING  Timestamp when 3-day warning sent
fh:license:email_sent:1           STRING  Timestamp when 1-day warning sent
fh:license:email_sent:expired     STRING  Timestamp when expiry email sent
```

### Phone-Home Configuration

```
fh:config:phone_home:enabled      STRING  "true" | "false"
fh:config:phone_home:url          STRING  Portal phone-home endpoint
fh:config:phone_home:last_report  STRING  Timestamp of last report
```

### SMTP Configuration

```
fh:config:smtp                    HASH    host, port, user, password
```

## API Endpoints

### License Portal (yaimbo-web)

| Method | Endpoint | Auth | Description |
|--------|----------|------|-------------|
| POST | `/api/auth/register` | None | Customer registration |
| POST | `/api/auth/login` | None | Customer login |
| GET | `/api/auth/me` | Customer | Get current user |
| GET | `/api/licenses/:id/download` | License ID | Download license key |
| GET | `/api/licenses/:id/status` | License ID | Check license status |
| POST | `/api/licenses/:id/activate` | License ID | Bind to instance |
| POST | `/api/licenses/:id/release` | Customer | Release instance binding |
| POST | `/api/phone-home` | License key | Receive usage data |
| POST | `/api/webhooks/stripe` | Stripe sig | Handle payments |

### Developer Dashboard

| Method | Endpoint | Auth | Description |
|--------|----------|------|-------------|
| GET | `/api/dev/overview` | Developer | Dashboard stats |
| GET | `/api/dev/licenses` | Developer | List all licenses |
| POST | `/api/dev/licenses` | Developer | Generate license manually |
| DELETE | `/api/dev/licenses/:id` | Developer | Revoke license |
| POST | `/api/dev/licenses/:id/release` | Developer | Force release binding |
| GET | `/api/dev/customers` | Developer | List customers |
| GET | `/api/dev/analytics` | Developer | Usage analytics |

### fh-admin License Endpoints

| Method | Endpoint | Auth | Description |
|--------|----------|------|-------------|
| GET | `/api/admin/license` | Super-admin | Get license status |
| PUT | `/api/admin/license` | Super-admin | Upload license manually |
| POST | `/api/admin/license/activate` | Super-admin | Activate by license_id |
| POST | `/api/admin/license/refresh` | Super-admin | Force refresh from portal |
| DELETE | `/api/admin/license` | Super-admin | Remove license |
| GET | `/api/admin/license/trial` | Super-admin | Get trial status |

## Security Considerations

1. **Private key protection**: Only stored on license portal backend
2. **Offline validation**: No network calls required after initial activation
3. **Signature verification**: Any payload tampering invalidates license
4. **Instance binding**: Prevents license sharing across installations
5. **Graceful degradation**: Never disrupts production sites

## Testing Checklist

### Portal
- [ ] Customer can register and login
- [ ] Stripe checkout creates license
- [ ] License key emailed to customer
- [ ] Developer can generate licenses manually
- [ ] Phone-home data received and displayed

### fh-admin
- [ ] Activate license by ID (auto-fetch)
- [ ] Upload license manually (fallback)
- [ ] License signature verified
- [ ] Domain creation blocked at limit
- [ ] Trial period works correctly
- [ ] Expiry warnings sent at correct intervals

### fh-client
- [ ] License status loaded at startup
- [ ] Headers injected when expired/unlicensed
- [ ] Pub/sub updates license status
