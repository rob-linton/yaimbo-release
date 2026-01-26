# Yaimbo Pricing

Simple, transparent pricing. All plans include every feature — you only pay for scale.

## Plans

### Free — $0/forever

For everyone.

| Limit | Value |
|-------|-------|
| Tenants | 1 |
| Domains | 1 |
| API Access | Dashboard only |

**Includes:**
- All security features (WAF, DoS protection, bot blocking)
- Load balancing & health checks
- WebSocket support
- Full admin dashboard

---

### Personal — $10/month or $99/year

For individual developers with multiple domains.

| Limit | Value |
|-------|-------|
| Tenants | 1 |
| Domains | 3 |
| API Access | Dashboard only |

**Includes:**
- Everything in Free
- 3 domains

---

### Professional — $50/month or $499/year

For small teams needing automation and multi-tenant management.

| Limit | Value |
|-------|-------|
| Tenants | 2 |
| Domains | 10 |
| API Access | Full REST API |

**Includes:**
- Everything in Personal
- Full REST API access for automation & CI/CD
- Multi-tenant management
- AI-powered security assistant

---

### Business — $150/month or $1,499/year

For growing agencies and larger deployments.

| Limit | Value |
|-------|-------|
| Tenants | 5 |
| Domains | 50 |
| API Access | Full REST API |

**Includes:**
- Everything in Professional
- 5 tenants for client separation
- 50 domains
- AI-powered security assistant

---

### Agency — $100/month or $1,000/year per tenant

For web agencies, MSPs, and hosting companies. Pay only for what you use.

| Limit | Value |
|-------|-------|
| Tenants | Unlimited (pay per tenant) |
| Domains | Unlimited per tenant |
| API Access | Full REST API |

**Includes:**
- Everything in Business
- Unlimited tenants (billed monthly based on usage)
- Unlimited domains per tenant
- Per-tenant RPS management for customer throttling
- AI-powered security assistant
- Reseller-friendly licensing

---

## Comparison

| Feature | Free | Personal | Professional | Business | Agency |
|---------|------|----------|--------------|----------|--------|
| **Price** | $0 | $99/yr | $499/yr | $1,499/yr | $1,000/yr/tenant |
| **Tenants** | 1 | 1 | 2 | 5 | Unlimited |
| **Domains** | 1 | 3 | 10 | 50 | Unlimited |
| **API Access** | ✗ | ✗ | ✓ | ✓ | ✓ |
| **WAF Protection** | ✓ | ✓ | ✓ | ✓ | ✓ |
| **DoS Protection** | ✓ | ✓ | ✓ | ✓ | ✓ |
| **Bot Blocking** | ✓ | ✓ | ✓ | ✓ | ✓ |
| **Load Balancing** | ✓ | ✓ | ✓ | ✓ | ✓ |
| **Health Checks** | ✓ | ✓ | ✓ | ✓ | ✓ |
| **WebSocket Support** | ✓ | ✓ | ✓ | ✓ | ✓ |
| **AI Assistant** | ✗ | ✗ | ✓ | ✓ | ✓ |
| **RPS Management** | — | — | — | — | ✓ |

> **Note**: Per-tenant quota management (RPS limits, bandwidth limits, quota presets) is only available for Agency tier. All other tiers use shared global license limits.

---

## FAQ

### Do I need to enter a credit card for Free?
No. Free tier requires no payment information. Just download and use.

### What happens if I exceed my limits?
You'll be prompted to upgrade. Existing sites continue working — you just can't add more domains or tenants until you upgrade.

### Can I downgrade?
Yes. You'll need to remove domains/tenants to fit within the lower tier's limits before downgrading.

### What's the difference between tenants and domains?
- **Tenant**: An isolated environment with its own routes, users, and configuration
- **Domain**: A hostname that routes traffic through Yaimbo (e.g., `api.example.com`)

Each tenant can have multiple domains. Domains are counted across all tenants (except Agency, which has unlimited per tenant).

### How does Agency billing work?
Agency tier is usage-based. You're billed monthly based on the number of active tenants. Each tenant costs $100/month or $1,000/year.

### What's included in API access?
Full REST API for:
- Managing tenants, domains, and routes programmatically
- CI/CD integration
- Automation scripts
- Custom integrations

Free and Personal tiers use the admin dashboard only.

### What is the AI Assistant?
The AI Assistant (Professional tier and above) provides intelligent security recommendations for your WAF configuration. It analyzes your traffic patterns, suggests rule optimizations, detects potential false positives, and can send proactive email alerts when it identifies security concerns.

### Is there a trial period?
No trial needed — the Free tier is fully functional forever. Upgrade when you need more scale.

### What happens when my paid license expires?
- **14-day grace period**: Sites keep working, admin becomes read-only
- **After grace period**: Reverts to Free tier limits

---

## Enterprise

Need custom limits, SLAs, or dedicated support? Contact us for enterprise pricing.
