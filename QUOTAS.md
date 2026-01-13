# Quota System Documentation

This document describes the tenant quota system in fh-admin, including assignment, viewing, editing, and automatic upgrades.

## Overview

The quota system enforces resource limits per tenant:
- **Hard limits** (402 error if exceeded): routes, domains, API keys
- **Soft limits** (auto-upgrade if exceeded): RPS, bandwidth

## Quota Fields

| Field | Type | Description | Enforcement |
|-------|------|-------------|-------------|
| `max_routes` | int | Maximum routes allowed | Hard (402) |
| `max_domains` | int | Maximum domains allowed | Hard (402) |
| `max_apikeys` | int | Maximum API keys allowed | Hard (402) |
| `max_rps` | int | Requests per second limit | Soft (auto-upgrade) |
| `max_bandwidth` | int | Monthly bandwidth in bytes | Soft (auto-upgrade) |

**Note:** Value of `0` means unlimited (no limit enforced).

## Quota Presets

Four predefined quota levels (super-admin can customize names/values):

| Level | Default Name | Domains | RPS | Bandwidth |
|-------|--------------|---------|-----|-----------|
| 1 | Starter | 1 | 100 | 10 GB |
| 2 | Growth | 5 | 500 | 100 GB |
| 3 | Business | 25 | 2,000 | 500 GB |
| 4 | Unlimited | 0 | 0 | 0 |

Presets stored in `fh:quota:presets` HASH. Seeded during first-run setup via `InitializationService.seedAllDefaults()`.

## Redis Keys

### Per-Tenant Quota Storage

| Key | Type | Description |
|-----|------|-------------|
| `fh:tenant:{id}:quota` | HASH | Quota values (max_domains, max_rps, etc.) |
| `fh:tenant:{id}:metadata:quota_preset` | STRING | Current preset: "1", "2", "3", "4", or "custom" |
| `fh:tenant:{id}:quota_warning` | HASH | 80%+ usage warning state |
| `fh:tenant:{id}:last_quota_breach` | STRING | Unix timestamp (blocks downgrade 30 days) |
| `fh:tenant:{id}:metrics:peak_rps` | STRING | Highest RPS observed |

### Billing Cycle Tracking (for monthly bandwidth)

| Key | Type | Description |
|-----|------|-------------|
| `fh:tenant:{id}:billing_cycle_start` | STRING | Unix timestamp of month start |
| `fh:tenant:{id}:billing_cycle_bytes_in` | STRING | Baseline bytes:in at cycle start |
| `fh:tenant:{id}:billing_cycle_bytes_out` | STRING | Baseline bytes:out at cycle start |

### Global Preset Storage

| Key | Type | Description |
|-----|------|-------------|
| `fh:quota:presets` | HASH | Preset definitions (keys: "1"-"4", values: JSON) |

**Preset JSON format:**
```json
{
  "name": "Growth",
  "max_domains": 5,
  "max_rps": 500,
  "max_bandwidth": 107374182400
}
```

### Quota Warning HASH Fields

| Field | Description |
|-------|-------------|
| `rps_warning_at` | Unix timestamp when RPS warning triggered |
| `rps_current` | RPS value at warning time |
| `rps_max` | RPS limit at warning time |
| `bandwidth_warning_at` | Unix timestamp when bandwidth warning triggered |
| `bandwidth_current` | Bandwidth value at warning time |
| `bandwidth_max` | Bandwidth limit at warning time |

## API Endpoints

### Per-Tenant Quota

| Method | Endpoint | Auth | Description |
|--------|----------|------|-------------|
| GET | `/api/tenants/:id/quota` | Tenant or Super-admin | Get quota, preset, and warnings |
| PUT | `/api/tenants/:id/quota` | Super-admin only | Update quotas |

**GET Response:**
```json
{
  "quota": {
    "max_domains": "5",
    "max_rps": "500",
    "max_bandwidth": "107374182400"
  },
  "preset": "2",
  "preset_name": "Growth",
  "warnings": [
    {
      "type": "rps",
      "warning_at": 1704067200,
      "current": 400,
      "max": 500
    }
  ]
}
```

**PUT - Apply Preset:**
```json
{ "preset": "2" }
```

**PUT - Custom Values:**
```json
{
  "max_domains": 10,
  "max_rps": 1000,
  "max_bandwidth": 214748364800
}
```

### Global Quota Presets

| Method | Endpoint | Auth | Description |
|--------|----------|------|-------------|
| GET | `/api/config/quota-presets` | Super-admin | List all presets (1-4) |
| PUT | `/api/config/quota-presets` | Super-admin | Update preset definitions |

**GET Response:**
```json
{
  "presets": {
    "1": { "name": "Starter", "max_domains": 1, "max_rps": 100, "max_bandwidth": 10737418240 },
    "2": { "name": "Growth", "max_domains": 5, "max_rps": 500, "max_bandwidth": 107374182400 },
    "3": { "name": "Business", "max_domains": 25, "max_rps": 2000, "max_bandwidth": 536870912000 },
    "4": { "name": "Unlimited", "max_domains": 0, "max_rps": 0, "max_bandwidth": 0 }
  }
}
```

## Quota Assignment

### During Tenant Creation

1. Tenant assigned a plan (default: "free")
2. Plan's quotas copied to `fh:tenant:{id}:quota`
3. System matches quotas to preset level (1-4 or "custom")
4. Preset stored in `fh:tenant:{id}:metadata:quota_preset`

### During Plan Changes

1. New plan validated and quotas fetched
2. Old quota HASH deleted
3. New quotas applied via HMSET
4. Preset level recalculated

**File:** `fh-admin/server/handlers/tenant_handlers.dart`

## Quota Enforcement

### Hard Limits (QuotaService)

Returns **402 Payment Required** when limit reached:

```dart
// Check before creating route
final response = await quotaService.checkRouteQuota(tenantId);
if (response != null) return response;  // 402 if exceeded

// Check before registering domain
final response = await quotaService.checkDomainQuota(tenantId);

// Check before creating API key
final response = await quotaService.checkApiKeyQuota(tenantId);
```

**File:** `fh-admin/server/services/quota_service.dart`

### Soft Limits (Auto-Upgrade)

RPS and bandwidth are NOT enforced - traffic flows normally. Instead, the AutoUpgradeService monitors usage and upgrades tenants automatically.

## Auto-Upgrade Service

**File:** `fh-admin/server/services/auto_upgrade_service.dart`

### Behavior

- Runs every **5 minutes** as background task
- Checks all tenants for quota breaches
- Never blocks traffic (monitoring only)

### Threshold Actions

| Usage | Action |
|-------|--------|
| < 70% | Clear any existing warning |
| 70-79% | No action |
| 80-99% | Record warning (Redis + audit log) |
| >= 100% | Auto-upgrade to next plan |

### RPS Calculation

```
Current RPS = (requests_delta / elapsed_seconds)

Source: fh:tenant:{id}:metrics:requests counter
Updated: Every 5-minute check cycle
```

### Bandwidth Calculation

```
Monthly Usage = (current_bytes_in - baseline_in) + (current_bytes_out - baseline_out)

Billing cycle resets on 1st of each month
Baselines stored in billing_cycle_bytes_in/out keys
```

### Auto-Upgrade Process

1. Get current plan from `fh:tenant:{id}:metadata:plan`
2. Find next selectable plan by `display_order`
3. Update plan in metadata
4. Apply new plan's quotas to `fh:tenant:{id}:quota`
5. Set `fh:tenant:{id}:last_quota_breach` timestamp
6. Audit log: action=`auto_upgrade`

### Downgrade Protection

After a quota breach:
- `last_quota_breach` timestamp recorded
- Tenant users cannot downgrade for **30 days**
- Super-admin can always override

## UI Components

### Tenant View (Read-Only)

**Widget:** `QuotaUsageBar` / `QuotaUsageBarDouble`
**File:** `fh-admin/lib/ui/widgets/quota_usage_bar.dart`

Displays usage bars with color coding:
- **Primary** (blue): < 80% usage
- **Orange**: >= 80% usage (warning)
- **Red**: > 100% (exceeded)
- **"(unlimited)"** label when limit = 0

Shows: routes, domains, API keys, bandwidth (GB), peak RPS

### Super-Admin View

**Location:** Settings > Tenant Settings > [select tenant]

Features:
1. **Preset dropdown** - Select 1-4 or "Custom"
2. **Field editors** - max_domains, max_rps, max_bandwidth
3. **Warning banner** - Shows 80%+ usage alerts

### Global Preset Editor

**Location:** Settings > Global Settings > Quota Presets

Allows customization of preset names and values for levels 1-4.

## State Management

**File:** `fh-admin/lib/providers/config_provider.dart`

### QuotaState

```dart
class QuotaState {
  final Map<String, String> quota;     // Quota values
  final bool isLoading;
  final String? error;
  final bool isDirty;                  // Unsaved changes
  final String preset;                 // '1'-'4' or 'custom'
  final String? presetName;            // Display name
  final List<QuotaWarning> warnings;   // 80%+ warnings
}
```

### QuotaWarning

```dart
class QuotaWarning {
  final String type;       // 'rps' or 'bandwidth'
  final int warningAt;     // Unix timestamp
  final int current;       // Current value
  final int max;           // Limit value

  int get percentage => (current / max * 100).round();
}
```

## Key Files

| Component | File |
|-----------|------|
| Quota API handlers | `fh-admin/server/handlers/config_handlers.dart` |
| Quota enforcement | `fh-admin/server/services/quota_service.dart` |
| Auto-upgrade service | `fh-admin/server/services/auto_upgrade_service.dart` |
| Frontend state | `fh-admin/lib/providers/config_provider.dart` |
| Usage bar widget | `fh-admin/lib/ui/widgets/quota_usage_bar.dart` |
| Settings screen | `fh-admin/lib/ui/screens/settings/settings_screen.dart` |
| Preset seeding | `fh-admin/server/services/initialization_service.dart` |

---

## Billing System (Agency Tier Only)

The billing system allows Agency tier customers to assign pricing to quota presets and calculate monthly bills for their tenants.

### Availability

Billing features require **Agency license tier**. Access is gated at both:
- Backend: API handlers check `billingService.isAgencyTier()`
- Frontend: Screen shows upgrade prompt if not Agency tier

### Pricing Model

Each quota preset level (1-4) can have a monthly price assigned. Optional overage charges can be enabled for:
- **Bandwidth overage**: Price per GB over the quota limit
- **RPS overage**: Price per 100 RPS over the quota limit

### Billing Calculation

For each tenant, the monthly bill is calculated as:

```
Total = Preset Price + Bandwidth Overage + RPS Overage

Where:
- Preset Price = Price for tenant's current quota preset level
- Bandwidth Overage = (bandwidth_used - bandwidth_limit) * price_per_gb (if enabled and exceeded)
- RPS Overage = ((peak_rps - rps_limit) / 100) * price_per_100_rps (if enabled and exceeded)
```

### API Endpoints

| Method | Endpoint | Description |
|--------|----------|-------------|
| GET | `/api/billing/config` | Get billing configuration |
| PUT | `/api/billing/config` | Update billing settings |
| GET | `/api/billing/presets` | Get preset pricing |
| PUT | `/api/billing/presets` | Update preset pricing |
| GET | `/api/billing/tenants` | List all tenants with billing data |
| GET | `/api/billing/tenants/:id` | Get tenant billing details |
| POST | `/api/billing/calculate` | Recalculate all tenant bills |
| GET | `/api/billing/export` | Export billing data (CSV or JSON) |
| GET | `/api/billing/history` | Get billing history |
| POST | `/api/billing/archive` | Archive current month |
| GET | `/api/billing/history/:period` | Get archived month (YYYY-MM) |

### Redis Keys

| Key | Type | Description |
|-----|------|-------------|
| `fh:billing:config` | HASH | Billing settings (enabled, currency, overage config) |
| `fh:billing:presets` | HASH | Preset pricing (level → cents) |
| `fh:billing:history:{year}:{month}` | HASH | Archived monthly summary |
| `fh:billing:history:{year}:{month}:tenant:{id}` | HASH | Per-tenant archived bill |

### UI Components

**Billing Screen** (`/billing` route):
- **Overview Tab**: Summary cards (total revenue, tenant count, avg bill), history table
- **Tenants Tab**: DataTable with all tenant bills
- **Settings Tab**: Preset pricing and overage charge configuration

### Key Files

| Component | File |
|-----------|------|
| Billing API handlers | `fh-admin/server/handlers/billing_handlers.dart` |
| Billing service | `fh-admin/server/services/billing_service.dart` |
| Frontend state | `fh-admin/lib/providers/billing_provider.dart` |
| Billing screen | `fh-admin/lib/ui/screens/billing/billing_screen.dart` |
