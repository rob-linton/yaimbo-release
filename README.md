<p align="center">
  <img src="deploy/yaimbo-install/assets/logo/yaimbo-logo-dark.svg" alt="Yaimbo" width="120" height="120">
</p>

# Yaimbo (FrontHouse)

A high-performance, multi-tenant reverse proxy system with a modern admin dashboard.

Yaimbo consists of two components that work together:

| Component | Description | Technology |
|-----------|-------------|------------|
| **[fh-client](fh-client/)** | Reverse proxy engine | Rust (hyper, tokio) |
| **[fh-admin](fh-admin/)** | Admin dashboard | Flutter Web + Dart backend |

## Features

### Reverse Proxy (fh-client)

- **Transparent proxy mode** - preserves Host headers and Cloudflare headers (CF-Connecting-IP, CF-RAY, etc.)
- **HTTPS upstream support** - connect to TLS backends with native certificate verification
- **Weighted round-robin load balancing** with health-aware upstream selection
- **Circuit breaker pattern** - automatic upstream failure detection and recovery
- **Request body buffering** - enables retry on failover for POST/PUT/PATCH
- **WebSocket proxying** with session affinity
- **Multi-tenant routing** - domain-first architecture with lazy loading
- **Hot-reload** - config file watching and Redis pub/sub for route updates
- **Real-time metrics** - request counts, latency, status codes, errors

### Admin Dashboard (fh-admin)

- **Tenant management** - create, configure, enable/disable tenants
- **Domain registry** - register domains with DNS CNAME verification
- **Route editor** - visual configuration with upstream management
- **Config & quota management** - per-tenant load balancer settings and limits
- **API key management** - create and revoke keys with secure one-time display
- **Real-time metrics** - live dashboard with animated charts
- **Raw Redis browser** - direct key access for super-admins
- **Dark/light themes** with keyboard shortcuts

## Architecture

```
                        PROXY TRAFFIC FLOW
                        ==================

┌──────────┐   HTTPS    ┌─────────────┐   HTTP    ┌─────────────┐   HTTP/S   ┌──────────┐
│  Users   │ ─────────► │ Cloudflare  │ ────────► │  fh-client  │ ─────────► │ Backends │
└──────────┘            │ HAProxy     │           │   (Rust)    │            └──────────┘
                        │ ELB / ALB   │           └──────┬──────┘
                        └─────────────┘                  │
                                        ┌────────────────┼────────────────┐
                                        │ read config    │   write metrics│
                                        ▼                ▼                ▼
                                       ┌───────────────────────────────────┐
                                       │              Redis                │
                                       │                                   │
                                       │  • Routes & Config                │
                                       │  • Domain registry                │
                                       │  • Metrics                        │
                                       │  • Pub/Sub: fh:routes:updates     │
                                       │                                   │
                                       └───────────────────────────────────┘
                                        ▲                ▲                ▲
                                        │ write config   │   read metrics │
                                        │ + PUBLISH      │                │
                                        └────────────────┼────────────────┘
                                                         │
                        ADMIN DASHBOARD                  │
                        ===============                  │
                                                  ┌──────┴──────┐
┌──────────┐   HTTP     ┌─────────────────────────────────────────────────┐
│  Admin   │ ─────────► │                   fh-admin                      │
└──────────┘            │  ┌─────────────┐       ┌─────────────────────┐  │
                        │  │ Flutter Web │ ────► │ Dart Backend (shelf)│  │
                        │  │ (browser)   │ REST  │ • JWT auth          │  │
                        │  └─────────────┘  API  │ • Redis client      │  │
                        │                        └─────────────────────┘  │
                        └─────────────────────────────────────────────────┘


                        HOT RELOAD FLOW
                        ===============

   ┌─────────────┐   1. write config    ┌─────────────┐   3. invalidate    ┌─────────────┐
   │  fh-admin   │ ───────────────────► │    Redis    │      cache         │  fh-client  │
   │             │   2. PUBLISH         │             │ ◄───────────────── │             │
   │             │      reload msg      │  pub/sub    │   4. lazy reload   │             │
   └─────────────┘ ───────────────────► │  channel    │      on next req   └─────────────┘
                                        └──────┬──────┘
                                               │
                                               │ SUBSCRIBE
                                               ▼
                                        fh:routes:updates
```

**Key points:**
- **fh-client** handles all proxy traffic: routes requests to backends, reads config from Redis, writes metrics
- **fh-admin** is a separate management interface: edits tenants/domains/routes in Redis, views metrics
- Both connect to the same Redis instance but serve different purposes
- **Hot reload**: When fh-admin saves changes, it publishes to `fh:routes:updates`; fh-client subscribes and invalidates its cache

### Request Flow

1. Request arrives at fh-client with Host header (e.g., `api.acme.com`)
2. Domain registry lookup maps domain to tenant ID
3. Tenant routes loaded from cache (or lazy-loaded from Redis)
4. Best matching route selected by host pattern + path prefix + priority
5. Request proxied to healthy upstream via weighted round-robin
6. Metrics recorded to Redis (fire-and-forget)

### Edge Integration

FrontHouse is designed as a transparent "bump-in-the-wire" proxy between your edge layer and backends:

```
Browser → Edge (TLS termination) → fh-client (HTTP) → Backend
```

Supported edge layers:
- **Cloudflare** - CF-Connecting-IP, CF-RAY, and X-Forwarded-For headers preserved
- **HAProxy** - X-Forwarded-For chain maintained
- **AWS ELB/ALB** - Works with Flexible SSL mode

All proxy headers are properly chained and passed through to backends.

## Quick Start

### Prerequisites

- **Redis** running on localhost:6379
- **Rust** toolchain (for fh-client)
- **Flutter 3.x** and **Dart** (for fh-admin)

### 1. Start Redis

```bash
# macOS
brew services start redis

# Linux
sudo systemctl start redis

# Docker
docker run -d -p 6379:6379 redis:alpine
```

### 2. Run fh-client (Proxy)

```bash
cd fh-client

# Build
cargo build --release

# Run (uses fh-client.config in current directory)
RUST_LOG=info ./target/release/fh-client
```

The proxy listens on `0.0.0.0:8080` by default.

### 3. Run fh-admin (Dashboard)

```bash
cd fh-admin

# Install dependencies
flutter pub get

# Option A: Quick start script
./start.sh --super-password=your-secret

# Option B: Development mode (two terminals)
# Terminal 1 - Backend:
dart run bin/server.dart --dev --cors-origin=http://localhost:3000 --super-password=your-secret

# Terminal 2 - Flutter:
flutter run -d chrome --web-port=3000
```

Access the dashboard at `http://localhost:8888` (production) or `http://localhost:3000` (dev).

### 4. Create Your First Tenant (via fh-admin)

1. Log in to fh-admin as super-admin with your password
2. Navigate to Tenants → Create Tenant
3. Add a domain (e.g., `api.example.com`)
4. Configure routes with upstream servers
5. Point your DNS CNAME to fh-client (the proxy will now route traffic)

## Configuration

### Configuration Precedence

fh-client supports configuration from both the config file and Redis, with Redis taking priority:

```
Redis tenant config  >  fh-client.config file  >  Built-in defaults
```

| Setting | Config File | Redis Override |
|---------|-------------|----------------|
| Server address, Redis URL | `[server]`, `[redis]` | No (local only) |
| Tenant ID | `[tenant]` | No (local only) |
| Load balancer settings | `[loadbalancer]` | `fh:tenant:{id}:config` hash |
| Routes | `[[routes]]` | `fh:tenant:{id}:routes` hash |

### Hot Reload

fh-client automatically reloads configuration without restart:

**Config file watching:**
- Watches `fh-client.config` for changes
- Applies new `[loadbalancer]` settings on file save
- 100ms debounce to ensure write completion

**Redis pub/sub:**
- Subscribes to `fh:routes:updates` channel
- When fh-admin saves changes, it publishes update notifications
- fh-client invalidates cached tenant data and reloads on next request

```bash
# Manual reload trigger (or done automatically by fh-admin)
redis-cli PUBLISH fh:routes:updates '{"action":"tenant_updated","tenant_id":"acme"}'
```

**Graceful degradation:**
- If Redis disconnects, fh-client continues with cached routes
- Reconnects automatically with exponential backoff
- Falls back to config file routes if no Redis routes exist

### fh-client.config

```toml
[server]
listen_address = "0.0.0.0:8080"

[redis]
connection_string = "redis://127.0.0.1:6379"
routes_enabled = true                    # Load routes from Redis
routes_channel = "fh:routes:updates"     # Pub/sub channel for hot-reload

[tenant]
id = "default"                           # Forced tenant mode (or "default" for domain-based)

[loadbalancer]
dead_upstream_cooldown = 30              # Seconds before retrying dead upstream
failures_until_dead = 3                  # Consecutive failures to mark dead
health_check_timeout = 5                 # Health check timeout (seconds)
default_health_check_interval = 10       # Background check interval
max_retries = 1                          # Retry attempts per request
max_body_size = 10485760                 # Max request body (10MB)

# Fallback routes (used only when Redis has no routes)
[[routes]]
host = "*"
path_prefix = "/"
upstream = "http://localhost:8081"
priority = 0
```

### fh-admin Server Options

```
dart run bin/server.dart [options]

Options:
  -r, --redis=URL           Redis URL (default: redis://127.0.0.1:6379)
  -p, --port=PORT           HTTP port (default: 8888)
  -s, --super-password=PWD  Super-admin password (required)
      --dev                 Development mode (enables CORS)
      --cors-origin=URL     CORS origin for dev mode
  -o, --open                Auto-open browser
```

## Redis Data Model

All keys use the `fh:` prefix. Key patterns:

| Pattern | Type | Description |
|---------|------|-------------|
| `fh:tenants` | SET | All tenant IDs |
| `fh:tenant:{id}:enabled` | STRING | "true" or "false" |
| `fh:tenant:{id}:routes` | HASH | Route definitions (JSON) |
| `fh:tenant:{id}:config` | HASH | Config overrides |
| `fh:tenant:{id}:domains` | SET | Owned domains |
| `fh:domain:{domain}` | STRING | Domain → tenant mapping |
| `fh:tenant:{id}:metrics:*` | Various | Request metrics |

See [fh-client/REDIS.md](fh-client/REDIS.md) for complete schema documentation.

## Development

### fh-client (Rust)

```bash
cd fh-client

cargo build              # Debug build
cargo build --release    # Release build
cargo test               # Run tests
cargo clippy             # Lint
RUST_LOG=debug cargo run # Run with debug logging
```

### fh-admin (Flutter/Dart)

```bash
cd fh-admin

flutter pub get          # Install dependencies
flutter analyze          # Lint/analyze
flutter test             # Run tests
flutter build web        # Production build

# Code generation (for Riverpod/JSON)
dart run build_runner build --delete-conflicting-outputs
```

### Project Structure

```
fh/
├── fh-client/                 # Rust reverse proxy
│   ├── src/
│   │   ├── main.rs            # Entry point, HTTP server
│   │   ├── config.rs          # Config parsing, hot-reload
│   │   ├── routes.rs          # Route matching, Redis sync
│   │   ├── loadbalancer.rs    # Load balancing, health states
│   │   ├── health.rs          # Background health checker
│   │   ├── proxy.rs           # HTTP proxying, failover
│   │   ├── websocket.rs       # WebSocket relay
│   │   └── state.rs           # Metrics, Redis state
│   ├── fh-client.config       # Example configuration
│   ├── Cargo.toml
│   └── README.md              # Detailed proxy documentation
│
├── fh-admin/                  # Flutter admin dashboard
│   ├── bin/
│   │   └── server.dart        # Backend entry point
│   ├── server/                # Dart backend (shelf)
│   │   ├── server.dart        # Server setup
│   │   ├── redis_service.dart # Redis operations
│   │   ├── auth_service.dart  # JWT + bcrypt
│   │   ├── handlers/          # REST API handlers
│   │   └── middleware/        # Auth, CORS
│   ├── lib/                   # Flutter frontend
│   │   ├── main.dart
│   │   ├── providers/         # Riverpod state
│   │   ├── services/          # API client
│   │   └── ui/                # Screens, widgets
│   ├── pubspec.yaml
│   └── README.md              # Detailed dashboard documentation
│
└── README.md                  # This file
```

## Deployment

### Production Checklist

- [ ] Set strong super-admin password
- [ ] Configure Redis authentication if exposed
- [ ] Use HTTPS termination (Cloudflare Flexible SSL or nginx)
- [ ] Set appropriate `max_body_size` for your use case
- [ ] Configure health check paths for all upstreams
- [ ] Set up monitoring for Redis connectivity
- [ ] Review tenant quotas (max_routes, max_rps, etc.)

### Single-Tenant Mode

For simpler deployments without multi-tenancy:

```toml
[redis]
routes_enabled = false    # Disable Redis routes

[tenant]
id = "mycompany"          # Fixed tenant ID

[[routes]]
host = "*"
path_prefix = "/"
upstream = "http://backend:8080"
```

## Documentation

| Document | Description |
|----------|-------------|
| [fh-client/README.md](fh-client/README.md) | Detailed proxy documentation |
| [fh-admin/README.md](fh-admin/README.md) | Dashboard features and API |
| [fh-client/REDIS.md](fh-client/REDIS.md) | Complete Redis schema |

## License

Proprietary - FrontHouse
