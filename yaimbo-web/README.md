# Yaimbo License Portal

Customer-facing license portal for the Yaimbo intelligent reverse proxy platform. Handles license purchase, management, activation, and developer analytics.

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────────────┐
│                        yaimbo-web                                    │
├──────────────────────────────┬──────────────────────────────────────┤
│      Flutter Frontend        │         Dart Backend (Shelf)         │
│   (lib/)                     │         (server/)                    │
├──────────────────────────────┼──────────────────────────────────────┤
│  • Public website            │  • REST API                          │
│  • Customer portal           │  • Ed25519 license signing           │
│  • Developer dashboard       │  • Stripe payment webhooks           │
│  • Riverpod state mgmt       │  • PostgreSQL storage                │
│  • GoRouter navigation       │  • JWT authentication                │
└──────────────────────────────┴──────────────────────────────────────┘
                                        │
                                        ▼
                               ┌─────────────────┐
                               │   PostgreSQL    │
                               │   (optional)    │
                               └─────────────────┘
```

## Tech Stack

| Layer | Technology | Purpose |
|-------|------------|---------|
| Frontend | Flutter Web | SPA compiled to HTML/JS/CSS |
| State | Riverpod v2 | Reactive state management |
| Routing | GoRouter v14 | Declarative navigation with auth guards |
| Backend | Dart Shelf | Lightweight HTTP framework |
| Database | PostgreSQL | Customer/license storage (optional) |
| Payments | Stripe | Subscription billing |
| Crypto | Ed25519 | Offline license verification |
| Auth | JWT + bcrypt | Token-based authentication |

## Project Structure

```
yaimbo-web/
├── lib/                          # Flutter frontend
│   ├── main.dart                 # Entry point, theme config
│   ├── router.dart               # GoRouter with auth redirects
│   ├── providers/                # Riverpod state management
│   │   ├── auth_provider.dart    # Authentication state
│   │   ├── license_provider.dart # License management
│   │   └── developer_provider.dart # Dev dashboard state
│   ├── services/
│   │   └── api_service.dart      # HTTP client + models
│   └── ui/
│       ├── public/               # Public pages (home, pricing, docs)
│       ├── auth/                 # Login/register screens
│       ├── customer/             # Customer portal screens
│       ├── dev/                  # Developer dashboard screens
│       └── widgets/              # Shared components
│
├── server/                       # Dart backend
│   ├── bin/
│   │   ├── server.dart           # Main HTTP server
│   │   └── generate_keypair.dart # Ed25519 key generation
│   ├── handlers/                 # Route handlers
│   │   ├── auth_handlers.dart    # /api/auth/*
│   │   ├── license_handlers.dart # /api/licenses/*
│   │   ├── developer_handlers.dart # /api/dev/*
│   │   └── webhook_handlers.dart # Stripe webhooks
│   ├── services/
│   │   ├── database_service.dart # PostgreSQL operations
│   │   ├── license_generation_service.dart # Ed25519 signing
│   │   ├── stripe_service.dart   # Payment integration
│   │   └── email_service.dart    # Notifications
│   ├── middleware/               # Request middleware
│   │   ├── cors_middleware.dart  # CORS for dev mode
│   │   └── rate_limit_middleware.dart # IP-based rate limiting
│   └── models/                   # Data entities
│
├── web/                          # Flutter web assets
├── assets/                       # Images, icons
├── start.sh                      # Development startup script
├── LICENSING.md                  # License system documentation
└── POSTGRES.md                   # Database schema docs
```

## Key Features

### Public Website
- **Home**: Product overview, hero section, feature highlights
- **Features**: Detailed capability listing
- **Pricing**: Plan comparison, Stripe checkout integration
- **Docs**: Markdown-rendered documentation with code blocks

### Customer Portal (authenticated)
- **Dashboard**: License overview, active/expired counts, domain usage
- **Licenses**: List all purchased licenses with status indicators
- **License Detail**: Download key, view binding info, release instance

### Developer Dashboard (developer-only)
- **Overview**: Key metrics - license counts, customers, usage stats
- **Licenses**: Search, filter, view all licenses across customers
- **Customers**: Customer list with purchase history
- **Analytics**: Usage graphs, trends, per-license metrics
- **Generate**: Manual license creation for special cases

## State Management

Uses **Riverpod v2** with StateNotifier pattern:

```dart
// Provider hierarchy
apiServiceProvider          // Singleton HTTP client
    ↓
authStateProvider           // Auth state + methods
    ↓
isAuthenticatedProvider     // Quick boolean check
isDeveloperProvider         // Quick dev check
    ↓
licenseStateProvider        // License list + methods
developerStateProvider      // Dev dashboard state
    ↓
routerProvider              // GoRouter with auth redirects
```

### Core Providers

| Provider | Type | Purpose |
|----------|------|---------|
| `authStateProvider` | StateNotifier | Login, logout, session management |
| `licenseStateProvider` | StateNotifier | License CRUD, download, release |
| `developerStateProvider` | StateNotifier | Dashboard stats, analytics |
| `routerProvider` | Provider | Navigation with auth guards |

## Routing

GoRouter configuration with automatic auth redirects:

| Route | Screen | Auth Required |
|-------|--------|---------------|
| `/` | Home | No |
| `/features` | Features | No |
| `/pricing` | Pricing | No |
| `/docs` | Documentation | No |
| `/login` | Login | No (redirect if authed) |
| `/register` | Register | No (redirect if authed) |
| `/verification-pending` | Email Verification Pending | No |
| `/verify-email` | Email Verification Handler | No |
| `/portal` | Dashboard | Yes (verified email required) |
| `/portal/licenses` | License List | Yes |
| `/portal/licenses/:id` | License Detail | Yes |
| `/dev` | Dev Overview | Yes (developer) |
| `/dev/licenses` | Dev Licenses | Yes (developer) |
| `/dev/customers` | Dev Customers | Yes (developer) |
| `/dev/analytics` | Dev Analytics | Yes (developer) |
| `/dev/generate` | Generate License | Yes (developer) |

## API Endpoints

### Authentication
| Method | Endpoint | Description |
|--------|----------|-------------|
| POST | `/api/auth/register` | Create customer account (sends verification email) |
| POST | `/api/auth/login` | Authenticate, get JWT (requires verified email) |
| GET | `/api/auth/me` | Current user + licenses |
| DELETE | `/api/auth/me` | Delete current user's account and all data |
| POST | `/api/auth/refresh` | Refresh JWT token |
| POST | `/api/auth/verify-email` | Verify email with token |
| POST | `/api/auth/resend-verification` | Resend verification email (rate limited) |

### Licenses
| Method | Endpoint | Description |
|--------|----------|-------------|
| GET | `/api/licenses/:id/download` | Get license key |
| GET | `/api/licenses/:id/status` | License status |
| POST | `/api/licenses/:id/activate` | Bind to instance |
| POST | `/api/licenses/:id/release` | Release instance binding |
| POST | `/api/licenses/verify` | Verify signature offline |

### Developer (restricted)
| Method | Endpoint | Description |
|--------|----------|-------------|
| GET | `/api/dev/overview` | Dashboard stats |
| GET | `/api/dev/licenses` | List all licenses |
| GET | `/api/dev/licenses/:id` | Get license details with analytics |
| POST | `/api/dev/licenses` | Generate license |
| PUT | `/api/dev/licenses/:id` | Update license (tier, limits, expiry, status) |
| DELETE | `/api/dev/licenses/:id` | Revoke license |
| POST | `/api/dev/licenses/:id/release` | Force release instance binding |
| GET | `/api/dev/customers` | List customers |
| GET | `/api/dev/customers/:id` | Get customer details with licenses |
| GET | `/api/dev/analytics` | Usage analytics |
| GET | `/api/dev/analytics/:licenseId` | Per-license analytics |

### Webhooks
| Method | Endpoint | Description |
|--------|----------|-------------|
| POST | `/api/webhooks/stripe` | Stripe payment events |
| POST | `/api/phone-home` | Instance usage reports |

## Rate Limiting

Public endpoints are protected by IP-based rate limiting to prevent abuse while ensuring legitimate use is never blocked:

| Tier | Limit | Applied To |
|------|-------|------------|
| Login | 50 req / 15 min | `/api/auth/login`, `/api/auth/instance-login` |
| Register | 20 req / hour | `/api/auth/register`, `/api/auth/instance-register` |
| General | 300 req / min | Other public endpoints (verify-email, check-verification, etc.) |

Limits are intentionally very relaxed - they only trigger on obvious bot/attack traffic (hundreds of rapid requests), never on legitimate users even behind shared NAT.

When rate limited, the API returns:
```json
HTTP 429 Too Many Requests
Retry-After: 60

{"error": "Too many requests. Please try again later.", "retry_after": 60}
```

## Development Setup

### Prerequisites
- Flutter SDK 3.10+
- Dart SDK 3.x
- PostgreSQL 14+ (optional)
- Stripe account (optional)

### Environment Variables

```bash
# Backend (required)
YAIMBO_LICENSE_PRIVATE_KEY=...   # Ed25519 private key (base64)
YAIMBO_LICENSE_PUBLIC_KEY=...    # Ed25519 public key (base64)
JWT_SECRET=your-secret-key

# Backend (optional)
DATABASE_URL=postgres://user:pass@localhost:5432/yaimbo
STRIPE_SECRET_KEY=sk_...
STRIPE_WEBHOOK_SECRET=whsec_...
STRIPE_PUBLISHABLE_KEY=pk_...
DEV_PASSWORD=your-secure-dev-password  # Enables developer login with username "developer"

# Frontend
API_URL=http://localhost:8090
```

### Generate Ed25519 Keys

```bash
cd server
dart run bin/generate_keypair.dart
# Follow prompts, save keys to .env
```

### Run Development Servers

**Option 1: Using start.sh**
```bash
./start.sh
# Starts backend on :8090, frontend on :3001
```

**Option 2: Manual**
```bash
# Terminal 1: Backend
cd server
dart run bin/server.dart --dev --port 8090

# Terminal 2: Frontend
flutter run -d chrome --web-port 3001
```

### Access Points
- Frontend: http://localhost:3001
- Backend API: http://localhost:8090
- Health check: http://localhost:8090/health

## Database Schema

See [POSTGRES.md](POSTGRES.md) for full schema documentation.

```sql
customers (
  id UUID PRIMARY KEY,
  email VARCHAR UNIQUE,
  password_hash VARCHAR,
  stripe_customer_id VARCHAR,
  is_developer BOOLEAN,
  created_at TIMESTAMP,
  email_verified BOOLEAN,           -- Email verification status
  verification_token VARCHAR,       -- Verification link token
  verification_token_expires_at TIMESTAMP
)

licenses (
  id UUID PRIMARY KEY,
  customer_id UUID REFERENCES customers,
  license_key TEXT,
  max_domains INT,
  issued_at TIMESTAMP,
  expires_at TIMESTAMP,
  type VARCHAR,  -- trial, monthly, yearly
  status VARCHAR,  -- active, expired, revoked
  bound_instance_id VARCHAR,
  bound_at TIMESTAMP
)

instance_reports (
  id UUID PRIMARY KEY,
  license_id UUID REFERENCES licenses,
  instance_id VARCHAR,
  reported_at TIMESTAMP,
  domain_count INT,
  total_requests BIGINT,
  total_bytes_in BIGINT,
  total_bytes_out BIGINT
)
```

## License System

See [LICENSING.md](LICENSING.md) for complete documentation.

### Key Concepts

**Ed25519 Signing**: Licenses are cryptographically signed. Public key is embedded in fh-admin/fh-client for offline verification.

**Instance Binding**: One license can only be active on one fh-admin instance at a time to prevent sharing.

**Graceful Degradation**: Sites never stop working due to licensing. Expired licenses result in read-only mode and optional header injection.

### License Key Format
```
base64(payload).base64(signature)

Payload: {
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

## UI Components

### Layouts
- `PublicLayout`: Nav bar + footer for public pages
- `CustomerLayout`: Sidebar + content for portal
- `DevLayout`: Sidebar + content for developer dashboard

### Common Patterns
- ConsumerWidget/ConsumerStatefulWidget for Riverpod integration
- Theme-aware colors via `Theme.of(context)`
- Responsive breakpoints at 800px width
- Error display with dismissible containers
- Loading states with CircularProgressIndicator

## Deployment

### Docker (Production)

```dockerfile
FROM debian:bookworm-slim
COPY build/web /app/web
COPY server/bin /app/bin
ENV WEB_ROOT=/app/web
CMD ["dart", "run", "/app/bin/server.dart"]
```

### Environment Modes

| Mode | Database | Stripe | Features |
|------|----------|--------|----------|
| Full | Required | Required | All features |
| API-only | Optional | Optional | License verification only |
| Dev | Optional | Optional | CORS enabled, console emails |

## Design Decisions

1. **Optional Database**: System degrades gracefully without PostgreSQL - license verification still works offline.

2. **Ed25519 Offline Validation**: No network required after initial activation. Portal outages don't affect existing installations.

3. **Instance Binding**: Prevents license sharing while allowing re-activation on different instances.

4. **Phone-Home Opt-In**: Usage analytics disabled by default for privacy.

5. **Riverpod over Provider**: Better typing, more testable, functional approach fits auth-gated app patterns.

## Related Documentation

- [LICENSING.md](LICENSING.md) - License system architecture
- [POSTGRES.md](POSTGRES.md) - Database schema and queries
- [../README.md](../README.md) - Main project documentation
