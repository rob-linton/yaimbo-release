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

### Payload Fields (v2)

```json
{
  "license_id": "uuid",
  "customer_id": "uuid",
  "customer": "Company Name",
  "email": "customer@example.com",
  "max_domains": 10,
  "max_tenants": 2,
  "api_access": true,
  "tier": "professional",
  "issued_at": 1704067200,
  "expires_at": 1735689600,
  "type": "yearly",
  "version": 2
}
```

### Payload Field Reference

| Field | Type | Description |
|-------|------|-------------|
| `license_id` | string | Unique license identifier (UUID) |
| `customer_id` | string | Customer identifier (UUID) |
| `customer` | string | Customer/company name (optional) |
| `email` | string | Customer email address (optional) |
| `max_domains` | int | Domain limit (0 = unlimited) |
| `max_tenants` | int | Tenant limit (0 = unlimited, Agency tier) |
| `api_access` | bool | REST API access allowed (false for Free/Personal) |
| `tier` | string | Pricing tier: free, personal, professional, business, agency |
| `issued_at` | int | Unix timestamp of issuance |
| `expires_at` | int | Unix timestamp of expiry |
| `type` | string | License type: free, monthly, yearly |
| `version` | int | Payload version (current: 2) |

### Backward Compatibility

v1 licenses (without tier fields) are automatically treated as `professional` tier with:
- `max_tenants`: 2
- `api_access`: true
- `tier`: "professional"

### Cryptographic Security

- **Algorithm**: Ed25519 (fast, secure, small signatures)
- **Private key**: Stored securely on license portal only
- **Public key**: Embedded in fh-admin/fh-client for offline validation
- **Validation**: Completely offline - no network calls required

## Pricing Tiers

| Tier | Price | Tenants | Domains | API Access |
|------|-------|---------|---------|------------|
| `free` | $0/forever | 1 | 1 | ✗ |
| `personal` | $10/mo or $99/yr | 1 | 3 | ✗ |
| `professional` | $50/mo or $499/yr | 2 | 10 | ✓ |
| `business` | $150/mo or $1,499/yr | 5 | 50 | ✓ |
| `agency` | $100/mo or $1,000/yr per tenant | ∞ | ∞ | ✓ |

### Tier Details

- **Free**: Forever free, all security features included, 1 tenant, 1 domain, dashboard only
- **Personal**: For individual developers, 1 tenant, 3 domains, dashboard only
- **Professional**: For small teams, 2 tenants, 10 domains, full REST API access
- **Business**: For growing agencies, 5 tenants, 50 domains, full REST API access
- **Agency**: Pay-per-tenant, unlimited tenants and domains, full REST API access

### License Duration Types

| Type | Duration | Use Case |
|------|----------|----------|
| `free` | 100 years | Forever free tier |
| `monthly` | 30 days | Monthly subscription |
| `yearly` | 365 days | Annual subscription |

## License Activation

After purchasing a license, activate it in your Yaimbo instance:

1. Open your Yaimbo admin dashboard
2. Navigate to **Settings → License**
3. Click **"Activate License"**
4. Your license will be automatically detected (linked to your portal account)
5. If you have multiple licenses, select the one to activate

**Note:** Your Yaimbo instance is linked to your portal account during setup.
When you click "Activate License", it automatically finds licenses for your account
and filters out any licenses already bound to other instances.

### Automatic Flow

```
Customer purchases on portal
→ License generated with unique license_id
→ Customer opens fh-admin Settings → License
→ Clicks "Activate License"
→ fh-admin looks up licenses via linked account credentials
→ Unbound licenses are shown (auto-activates if only one)
→ License validated and stored in Redis
→ Daily refresh checks for renewals/updates
```

### Troubleshooting

The "View License Key" option in the portal is for support purposes only.
Manual key entry is available via the REST API (`PUT /api/admin/license`) but has no UI.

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
| `free` | Full access (1 tenant, 1 domain) | Normal |
| `active` | Full access (per tier limits) | Normal |
| `expired` (0-14 days) | Warning banner, can't add domains | Normal |
| `expired` (>14 days) | Reverts to Free tier limits | Normal |
| `exceeded` | Can't add domains/tenants | Normal (existing resources work) |
| `released` | Reverts to Free tier | Normal |

### Free Tier (No Trial)

- Everyone starts on Free tier (no trial expiry pressure)
- Free tier is fully functional (all security features included)
- Limited to 1 tenant, 1 domain, dashboard access only
- Upgrade when ready — no time pressure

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

## Tenant Limits

- License specifies `max_tenants` field (0 = unlimited for Agency tier)
- Count excludes the "default" tenant (super-admin only)
- New tenant creation blocked when limit reached
- Existing tenants continue working even when exceeded

### Default Tenant

- Super-admin only — hidden from tenant users
- Cannot have custom domains — only handles unmatched/fallback requests
- Does NOT count toward tenant limits

## Domain Limits

- License specifies `max_domains` field (0 = unlimited for Agency tier)
- Global counter tracks total domains across all tenants: `fh:metrics:total:domains`
- Counter incremented on domain creation, decremented on deletion
- New domain creation blocked when limit reached
- Existing domains continue working even when exceeded

## API Access

- Controlled by `api_access` field in license payload
- Free & Personal tiers: Dashboard only (API requests return 403)
- Professional, Business, Agency tiers: Full REST API access
- Super-admin API keys always have access regardless of tier

### Agency Tier Pool Allocation

For Agency/MSP deployments:
- License is instance-level (covers all tenants)
- Agency purchases per-tenant slots
- Unlimited domains per tenant
- Usage-based billing via Stripe metered subscriptions

## Phone-Home Analytics (Opt-In)

Optional usage reporting for developer visibility.

### Data Collected

```json
{
  "license_id": "uuid",
  "license_tier": "professional",
  "instance_id": "uuid",
  "reported_at": 1704067200,
  "tenant_count": 2,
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
fh:license:status                 STRING  free|active|expired|expiredNoGrace|exceeded|unlicensed|released
fh:license:max_domains            STRING  Domain limit (0 = unlimited)
fh:license:max_tenants            STRING  Tenant limit (0 = unlimited)
fh:license:api_access             STRING  "true" | "false"
fh:license:tier                   STRING  free|personal|professional|business|agency
fh:license:expires_at             STRING  Unix timestamp
fh:license:issued_at              STRING  Unix timestamp
fh:license:customer               STRING  Customer name
fh:license:email                  STRING  Customer email
fh:license:license_id             STRING  UUID for tracking
fh:license:type                   STRING  free|monthly|yearly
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
| POST | `/api/licenses/:id/upgrade` | Customer | Upgrade to higher tier |
| POST | `/api/licenses/:id/downgrade` | Customer | Downgrade to lower tier |
| POST | `/api/licenses/:id/cancel` | Customer | Cancel subscription (keeps until period end) |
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
| POST | `/api/admin/license/release` | Super-admin | Release license from instance |

## Security Considerations

1. **Private key protection**: Only stored on license portal backend
2. **Offline validation**: No network calls required after initial activation
3. **Signature verification**: Any payload tampering invalidates license
4. **Instance binding**: Prevents license sharing across installations
5. **Graceful degradation**: Never disrupts production sites
6. **API access control**: Free/Personal tiers restricted to dashboard only

## Testing Checklist

### Portal
- [ ] Customer can register and login
- [ ] Stripe checkout creates license for each tier
- [ ] License key emailed to customer
- [ ] Developer can generate licenses manually
- [ ] Phone-home data includes tenant count and tier
- [ ] Agency metered billing tracks tenant usage

### fh-admin
- [ ] Activate license by ID (auto-fetch)
- [ ] Upload license manually (fallback)
- [ ] License signature verified
- [ ] Domain creation blocked at limit
- [ ] Tenant creation blocked at limit
- [ ] API access denied for Free/Personal tiers
- [ ] Default tenant hidden from non-super-admins
- [ ] Default tenant cannot have custom domains
- [ ] Expiry warnings sent at correct intervals

### fh-client
- [ ] License status loaded at startup
- [ ] Headers injected when expired/unlicensed
- [ ] Pub/sub updates license status
