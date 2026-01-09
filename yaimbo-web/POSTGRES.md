# PostgreSQL Database Documentation

The Yaimbo License Portal uses PostgreSQL as an **optional** persistent storage layer. The system is designed to operate in two modes: full-featured mode with PostgreSQL, or limited mode without it.

## Table of Contents

- [Connection Configuration](#connection-configuration)
- [Database Schema](#database-schema)
- [Operating Modes](#operating-modes)
- [Feature Comparison](#feature-comparison)
- [Schema Initialization](#schema-initialization)
- [Backup and Recovery](#backup-and-recovery)

---

## Connection Configuration

### Environment Variable

```bash
DATABASE_URL=postgres://user:password@host:port/database
```

### Connection String Format

```
postgres://username:password@hostname:port/database_name
```

**Example:**
```bash
DATABASE_URL=postgres://yaimbo:secretpassword@localhost:5432/yaimbo_portal
```

### CLI Option

```bash
dart run bin/server.dart --db-url="postgres://user:pass@localhost:5432/yaimbo"
```

### Docker Compose

```yaml
services:
  portal:
    image: yaimbo/portal
    environment:
      DATABASE_URL: postgres://yaimbo:${POSTGRES_PASSWORD}@postgres:5432/yaimbo
    depends_on:
      - postgres

  postgres:
    image: postgres:16-alpine
    environment:
      POSTGRES_USER: yaimbo
      POSTGRES_PASSWORD: ${POSTGRES_PASSWORD}
      POSTGRES_DB: yaimbo
    volumes:
      - postgres_data:/var/lib/postgresql/data
```

---

## Database Schema

### Tables Overview

| Table | Purpose | Records |
|-------|---------|---------|
| `customers` | User accounts (buyers and developers) | ~thousands |
| `licenses` | License keys and their status | ~thousands |
| `instance_reports` | Phone-home analytics data | ~millions |
| `renewal_notifications` | Tracks sent renewal emails (dedup) | ~thousands |

### customers

Stores user account information for portal access and Stripe integration.

```sql
CREATE TABLE customers (
  id UUID PRIMARY KEY,
  email VARCHAR(255) UNIQUE NOT NULL,
  password_hash VARCHAR(255),
  stripe_customer_id VARCHAR(255),
  created_at TIMESTAMP NOT NULL DEFAULT NOW(),
  is_developer BOOLEAN DEFAULT FALSE,
  email_verified BOOLEAN DEFAULT FALSE,
  verification_token VARCHAR(255),
  verification_token_expires_at TIMESTAMP,
  verification_resend_count INT DEFAULT 0,
  verification_resend_reset_at TIMESTAMP,
  pending_instance_id VARCHAR(255),
  refresh_token VARCHAR(255),
  refresh_token_expires_at TIMESTAMP
);
```

| Column | Type | Description |
|--------|------|-------------|
| `id` | UUID | Primary key (v4 UUID) |
| `email` | VARCHAR(255) | Unique email address |
| `password_hash` | VARCHAR(255) | bcrypt hash for portal login |
| `stripe_customer_id` | VARCHAR(255) | Stripe customer ID (cus_xxx) |
| `created_at` | TIMESTAMP | Account creation time |
| `is_developer` | BOOLEAN | Developer dashboard access |
| `email_verified` | BOOLEAN | Whether email has been verified |
| `verification_token` | VARCHAR(255) | Email verification token (UUID v4) |
| `verification_token_expires_at` | TIMESTAMP | Token expiration (24 hours from creation) |
| `verification_resend_count` | INT | Resend attempts in current hour |
| `verification_resend_reset_at` | TIMESTAMP | When resend counter resets |
| `pending_instance_id` | VARCHAR(255) | Instance ID waiting for email verification to complete binding |
| `refresh_token` | VARCHAR(255) | Refresh token for instance auth (longer lived than JWT) |
| `refresh_token_expires_at` | TIMESTAMP | When refresh token expires |

### licenses

Stores license keys and their lifecycle state.

```sql
CREATE TABLE licenses (
  id UUID PRIMARY KEY,
  customer_id UUID NOT NULL REFERENCES customers(id),
  license_key TEXT NOT NULL,
  max_domains INT NOT NULL,
  issued_at TIMESTAMP NOT NULL,
  expires_at TIMESTAMP NOT NULL,
  type VARCHAR(50) NOT NULL,
  status VARCHAR(50) NOT NULL DEFAULT 'active',
  stripe_subscription_id VARCHAR(255),
  stripe_subscription_item_id VARCHAR(255),
  bound_instance_id VARCHAR(255),
  bound_at TIMESTAMP,
  tier VARCHAR(50) NOT NULL DEFAULT 'professional',
  max_tenants INT NOT NULL DEFAULT 2,
  api_access BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE INDEX idx_licenses_customer_id ON licenses(customer_id);
CREATE INDEX idx_licenses_bound_instance_id ON licenses(bound_instance_id);
```

| Column | Type | Description |
|--------|------|-------------|
| `id` | UUID | Primary key (v4 UUID) |
| `customer_id` | UUID | Foreign key to customers |
| `license_key` | TEXT | Ed25519-signed license key |
| `max_domains` | INT | Domain limit (0 = unlimited) |
| `issued_at` | TIMESTAMP | License creation time |
| `expires_at` | TIMESTAMP | License expiration time |
| `type` | VARCHAR(50) | `free`, `monthly`, `yearly` |
| `status` | VARCHAR(50) | `active`, `expired`, `revoked`, `pending` |
| `stripe_subscription_id` | VARCHAR(255) | Stripe subscription ID (sub_xxx) |
| `stripe_subscription_item_id` | VARCHAR(255) | Stripe subscription item ID (si_xxx) for Agency metered billing |
| `bound_instance_id` | VARCHAR(255) | fh-admin instance UUID |
| `bound_at` | TIMESTAMP | When license was bound |
| `tier` | VARCHAR(50) | `free`, `personal`, `professional`, `business`, `agency` |
| `max_tenants` | INT | Tenant limit (0 = unlimited for Agency) |
| `api_access` | BOOLEAN | Whether API access is enabled |

### instance_reports

Stores phone-home analytics from fh-admin instances (opt-in).

```sql
CREATE TABLE instance_reports (
  id UUID PRIMARY KEY,
  license_id UUID NOT NULL REFERENCES licenses(id),
  instance_id VARCHAR(255) NOT NULL,
  reported_at TIMESTAMP NOT NULL,
  domain_count INT NOT NULL,
  total_requests BIGINT NOT NULL,
  total_bytes_in BIGINT NOT NULL,
  total_bytes_out BIGINT NOT NULL,
  domains JSONB
);

CREATE INDEX idx_instance_reports_license_id ON instance_reports(license_id);
CREATE INDEX idx_instance_reports_reported_at ON instance_reports(reported_at);
```

| Column | Type | Description |
|--------|------|-------------|
| `id` | UUID | Primary key (v4 UUID) |
| `license_id` | UUID | Foreign key to licenses |
| `instance_id` | VARCHAR(255) | fh-admin instance UUID |
| `reported_at` | TIMESTAMP | When report was received |
| `domain_count` | INT | Number of active domains |
| `total_requests` | BIGINT | Total requests since startup |
| `total_bytes_in` | BIGINT | Total inbound bytes |
| `total_bytes_out` | BIGINT | Total outbound bytes |
| `domains` | JSONB | Per-domain metrics (optional) |

**domains JSONB format:**
```json
[
  {"name": "api.example.com", "requests": 1000, "bytes_in": 50000, "bytes_out": 150000},
  {"name": "app.example.com", "requests": 500, "bytes_in": 25000, "bytes_out": 75000}
]
```

### renewal_notifications

Tracks sent renewal notification emails to avoid duplicates.

```sql
CREATE TABLE renewal_notifications (
  notification_key VARCHAR(255) PRIMARY KEY,
  sent_at TIMESTAMP NOT NULL
);
```

| Column | Type | Description |
|--------|------|-------------|
| `notification_key` | VARCHAR(255) | Unique key for notification (e.g., `{license_id}:{billing_period}`) |
| `sent_at` | TIMESTAMP | When notification was sent |

---

## Operating Modes

### Mode 1: Full Mode (With PostgreSQL)

When `DATABASE_URL` is configured, all features are available:

```
┌────────────────────────────────────────────────────────────┐
│                    FULL MODE (PostgreSQL)                   │
├────────────────────────────────────────────────────────────┤
│                                                            │
│  ✓ Customer registration and login                         │
│  ✓ License generation and management                       │
│  ✓ Stripe checkout and subscription handling               │
│  ✓ License activation/release (instance binding)           │
│  ✓ Phone-home analytics collection                         │
│  ✓ Developer dashboard (admin view)                        │
│  ✓ Customer portal (license management)                    │
│  ✓ Email notifications (renewal, expiry warnings)          │
│                                                            │
└────────────────────────────────────────────────────────────┘
```

**Startup log:**
```
Connected to PostgreSQL database
Stripe integration enabled
Yaimbo License Portal Server running on http://0.0.0.0:8080
```

### Mode 2: Limited Mode (Without PostgreSQL)

When `DATABASE_URL` is not set, the server runs in API-only mode:

```
┌────────────────────────────────────────────────────────────┐
│               LIMITED MODE (No PostgreSQL)                  │
├────────────────────────────────────────────────────────────┤
│                                                            │
│  ✓ License key verification (cryptographic only)           │
│  ✓ Public key endpoint                                     │
│  ✓ Health check endpoints                                  │
│  ✓ Static Flutter web serving                              │
│                                                            │
│  ✗ Customer accounts (no registration/login)               │
│  ✗ License generation (can only verify existing keys)      │
│  ✗ Stripe payments (disabled)                              │
│  ✗ Instance binding (licenses work without binding)        │
│  ✗ Phone-home analytics (silently dropped)                 │
│  ✗ Developer/Customer dashboards (404)                     │
│                                                            │
└────────────────────────────────────────────────────────────┘
```

**Startup log:**
```
WARNING: No DATABASE_URL set, running without database support
WARNING: Stripe credentials not set, payment processing disabled
No web assets found at /app/web - API only mode
Yaimbo License Portal Server running on http://0.0.0.0:8080
```

---

## Feature Comparison

| Feature | With PostgreSQL | Without PostgreSQL |
|---------|----------------|-------------------|
| **License Verification** | ✓ Full (DB + crypto) | ✓ Crypto-only |
| **Public Key Endpoint** | ✓ | ✓ |
| **Health Checks** | ✓ | ✓ |
| **Customer Registration** | ✓ | ✗ |
| **Customer Login** | ✓ | ✗ |
| **License Generation** | ✓ | ✗ |
| **Stripe Checkout** | ✓ (with Stripe env) | ✗ |
| **Stripe Webhooks** | ✓ (with Stripe env) | ✗ |
| **License Activation** | ✓ | ✗ |
| **License Release** | ✓ | ✗ |
| **Instance Binding** | ✓ | ✗ |
| **Phone-Home Analytics** | ✓ | ✗ |
| **Developer Dashboard** | ✓ | ✗ |
| **Customer Portal** | ✓ | ✗ |
| **Email Notifications** | ✓ | ✗ |
| **License Download** | ✓ | ✗ |
| **Expiring License Alerts** | ✓ | ✗ |

### Use Cases for Limited Mode

1. **Offline License Validation** - Validate pre-generated license keys without network access to the database
2. **Testing/Development** - Quick server startup for frontend development
3. **Air-Gapped Deployments** - Environments without persistent storage
4. **Stateless Verification** - Microservice that only verifies license signatures

### How Limited Mode Verification Works

Without a database, the `/api/licenses/verify` endpoint still works using cryptographic verification:

```
Request:
POST /api/licenses/verify
{"license_key": "eyJsaWNlbnNlX2lkIjoiYWJjMTIzIiwi..."}

Response (success):
{
  "valid": true,
  "license_id": "abc123",
  "customer_id": "cust456",
  "email": "user@example.com",
  "max_domains": 10,
  "expires_at": "2025-12-31T23:59:59Z",
  "type": "yearly"
}

Response (invalid signature):
{
  "valid": false,
  "error": "Invalid license signature"
}

Response (expired):
{
  "valid": false,
  "error": "License expired"
}
```

The verification uses Ed25519 signature validation against the embedded public key, requiring no database lookup.

---

## Schema Initialization

The schema is automatically created on first connection via `initSchema()`:

```dart
await db.initSchema();
```

This method is idempotent - it uses `CREATE TABLE IF NOT EXISTS` and `CREATE INDEX IF NOT EXISTS`, making it safe to call on every startup.

### Manual Initialization

If you prefer to create the schema manually:

```bash
psql -h localhost -U yaimbo -d yaimbo_portal -f schema.sql
```

**schema.sql:**
```sql
CREATE TABLE IF NOT EXISTS customers (
  id UUID PRIMARY KEY,
  email VARCHAR(255) UNIQUE NOT NULL,
  password_hash VARCHAR(255),
  stripe_customer_id VARCHAR(255),
  created_at TIMESTAMP NOT NULL DEFAULT NOW(),
  is_developer BOOLEAN DEFAULT FALSE,
  email_verified BOOLEAN DEFAULT FALSE,
  verification_token VARCHAR(255),
  verification_token_expires_at TIMESTAMP,
  verification_resend_count INT DEFAULT 0,
  verification_resend_reset_at TIMESTAMP,
  pending_instance_id VARCHAR(255),
  refresh_token VARCHAR(255),
  refresh_token_expires_at TIMESTAMP
);

CREATE TABLE IF NOT EXISTS licenses (
  id UUID PRIMARY KEY,
  customer_id UUID NOT NULL REFERENCES customers(id),
  license_key TEXT NOT NULL,
  max_domains INT NOT NULL,
  issued_at TIMESTAMP NOT NULL,
  expires_at TIMESTAMP NOT NULL,
  type VARCHAR(50) NOT NULL,
  status VARCHAR(50) NOT NULL DEFAULT 'active',
  stripe_subscription_id VARCHAR(255),
  stripe_subscription_item_id VARCHAR(255),
  bound_instance_id VARCHAR(255),
  bound_at TIMESTAMP,
  tier VARCHAR(50) NOT NULL DEFAULT 'professional',
  max_tenants INT NOT NULL DEFAULT 2,
  api_access BOOLEAN NOT NULL DEFAULT TRUE
);

CREATE TABLE IF NOT EXISTS instance_reports (
  id UUID PRIMARY KEY,
  license_id UUID NOT NULL REFERENCES licenses(id),
  instance_id VARCHAR(255) NOT NULL,
  reported_at TIMESTAMP NOT NULL,
  domain_count INT NOT NULL,
  total_requests BIGINT NOT NULL,
  total_bytes_in BIGINT NOT NULL,
  total_bytes_out BIGINT NOT NULL,
  domains JSONB
);

CREATE TABLE IF NOT EXISTS renewal_notifications (
  notification_key VARCHAR(255) PRIMARY KEY,
  sent_at TIMESTAMP NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_licenses_customer_id ON licenses(customer_id);
CREATE INDEX IF NOT EXISTS idx_licenses_bound_instance_id ON licenses(bound_instance_id);
CREATE INDEX IF NOT EXISTS idx_instance_reports_license_id ON instance_reports(license_id);
CREATE INDEX IF NOT EXISTS idx_instance_reports_reported_at ON instance_reports(reported_at);
```

---

## Backup and Recovery

### pg_dump Backup

```bash
# Full backup
pg_dump -h localhost -U yaimbo -d yaimbo_portal > backup.sql

# Compressed backup
pg_dump -h localhost -U yaimbo -d yaimbo_portal | gzip > backup.sql.gz

# Schema only
pg_dump -h localhost -U yaimbo -d yaimbo_portal --schema-only > schema.sql

# Data only
pg_dump -h localhost -U yaimbo -d yaimbo_portal --data-only > data.sql
```

### Restore

```bash
# From SQL file
psql -h localhost -U yaimbo -d yaimbo_portal < backup.sql

# From compressed
gunzip -c backup.sql.gz | psql -h localhost -U yaimbo -d yaimbo_portal
```

### Docker Backup

```bash
# Backup from Docker container
docker exec -t postgres pg_dump -U yaimbo yaimbo_portal > backup.sql

# Restore to Docker container
docker exec -i postgres psql -U yaimbo yaimbo_portal < backup.sql
```

### Recommended Backup Strategy

| Data Type | Frequency | Retention |
|-----------|-----------|-----------|
| `customers` | Daily | 30 days |
| `licenses` | Daily | 30 days |
| `instance_reports` | Weekly | 90 days |

**Note:** `instance_reports` can grow large. Consider archiving old records:

```sql
-- Archive reports older than 90 days
DELETE FROM instance_reports WHERE reported_at < NOW() - INTERVAL '90 days';
```

---

## Query Examples

### Get Active Licenses Expiring Soon

```sql
SELECT l.*, c.email
FROM licenses l
JOIN customers c ON l.customer_id = c.id
WHERE l.status = 'active'
  AND l.expires_at <= NOW() + INTERVAL '7 days'
  AND l.expires_at > NOW()
ORDER BY l.expires_at;
```

### Get License Usage Summary

```sql
SELECT
  COUNT(*) FILTER (WHERE status = 'active') as active,
  COUNT(*) FILTER (WHERE status = 'expired') as expired,
  COUNT(*) FILTER (WHERE type = 'trial') as trials,
  COUNT(DISTINCT customer_id) as customers
FROM licenses;
```

### Get Recent Phone-Home Data

```sql
SELECT
  l.id as license_id,
  c.email,
  ir.domain_count,
  ir.total_requests,
  ir.reported_at
FROM instance_reports ir
JOIN licenses l ON ir.license_id = l.id
JOIN customers c ON l.customer_id = c.id
WHERE ir.reported_at > NOW() - INTERVAL '24 hours'
ORDER BY ir.reported_at DESC;
```

### Find Unused Licenses (Never Bound)

```sql
SELECT l.*, c.email
FROM licenses l
JOIN customers c ON l.customer_id = c.id
WHERE l.bound_instance_id IS NULL
  AND l.status = 'active'
ORDER BY l.issued_at DESC;
```

---

## Troubleshooting

### Connection Refused

```
Failed to connect to database: SocketException: Connection refused
```

**Solutions:**
1. Check PostgreSQL is running: `pg_isready -h localhost`
2. Verify connection string format
3. Check firewall/network rules
4. For Docker: ensure correct service name in `DATABASE_URL`

### Authentication Failed

```
Failed to connect to database: password authentication failed
```

**Solutions:**
1. Verify username/password in connection string
2. Check `pg_hba.conf` allows connections from your host
3. For Docker: ensure `POSTGRES_PASSWORD` matches

### SSL Connection Required

```
Failed to connect to database: SSL connection is required
```

The current implementation disables SSL for simplicity. For production with SSL:

1. Use a managed PostgreSQL service (AWS RDS, Cloud SQL)
2. Modify `database_service.dart` to enable SSL:

```dart
settings: const ConnectionSettings(sslMode: SslMode.require),
```

### Database Does Not Exist

```
FATAL: database "yaimbo_portal" does not exist
```

**Solutions:**
```bash
# Create database
createdb -h localhost -U postgres yaimbo_portal

# Or in psql
psql -h localhost -U postgres -c "CREATE DATABASE yaimbo_portal;"
```

---

## Performance Considerations

### Indexes

The schema includes indexes for common query patterns:

| Index | Table | Column(s) | Purpose |
|-------|-------|-----------|---------|
| `idx_licenses_customer_id` | licenses | customer_id | Customer license lookup |
| `idx_licenses_bound_instance_id` | licenses | bound_instance_id | Instance binding check |
| `idx_instance_reports_license_id` | instance_reports | license_id | Analytics queries |
| `idx_instance_reports_reported_at` | instance_reports | reported_at | Time-range queries |

### Connection Pooling

For high-traffic deployments, consider using PgBouncer:

```yaml
services:
  pgbouncer:
    image: edoburu/pgbouncer
    environment:
      DATABASE_URL: postgres://yaimbo:password@postgres:5432/yaimbo_portal
      POOL_MODE: transaction
      MAX_CLIENT_CONN: 100
```

### Analytics Table Maintenance

The `instance_reports` table can grow quickly. Implement regular cleanup:

```sql
-- Add a cron job to run this weekly
DELETE FROM instance_reports
WHERE reported_at < NOW() - INTERVAL '90 days';

-- Reclaim space
VACUUM ANALYZE instance_reports;
```
