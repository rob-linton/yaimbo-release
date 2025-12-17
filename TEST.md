# Testing FrontHouse

This document describes how to test the FrontHouse system locally.

## Prerequisites

- **Redis** running on localhost:6379
- **Rust** toolchain (for fh-client)
- **Dart SDK** (for test backends)
- **VS Code** with CodeLLDB extension (optional, for debugging)

## Quick Start

```bash
# Terminal 1: Setup Redis and start test backends
cd fh-test-backend
./setup-redis.sh
dart run bin/server.dart --port 8001 --name backend-1 &
dart run bin/server.dart --port 8002 --name backend-2 &

# Terminal 2: Start the proxy
cd fh-client
cargo run --release

# Terminal 3: Test requests
curl -H "Host: api.test.local" http://localhost:8080/health
```

## Test Environment

### Components

| Component | Port | Purpose |
|-----------|------|---------|
| fh-client (proxy) | 8080 | Reverse proxy under test |
| backend-1 | 8001 | Test upstream server |
| backend-2 | 8002 | Test upstream server (load balancing) |
| Redis | 6379 | Configuration and metrics store |

### Test Domains

The setup script configures these domains:

| Domain | Tenant | Routing |
|--------|--------|---------|
| `test.local` | test | Single backend (8001) |
| `api.test.local` | test | Load balanced (8001 + 8002) |

Add to `/etc/hosts`:
```
127.0.0.1 test.local api.test.local
```

## VS Code Launch Configurations

The workspace includes pre-configured launch profiles in `.vscode/launch.json`:

### Individual Components

- **Test Backend 1 (port 8001)** - Dart test server
- **Test Backend 2 (port 8002)** - Dart test server
- **fh-client (proxy) - LLDB** - Rust proxy with debugger
- **fh-admin (dashboard)** - Admin dashboard server

### Compound Configurations

- **Full Test Environment** - Starts both backends + proxy
- **Test Backends Only** - Starts both backends without proxy

### Usage

1. Open VS Code in the `fh` workspace
2. Go to Run and Debug (Ctrl+Shift+D)
3. Select a configuration from the dropdown
4. Press F5 to start

## Redis Test Data

### Setup

```bash
cd fh-test-backend
./setup-redis.sh
```

This creates:
- Tenant `test` with password `changeme`
- Domains `test.local` and `api.test.local`
- Routes for single and load-balanced upstreams

### Cleanup

```bash
./setup-redis.sh --clean
```

### Manual Verification

```bash
# Check tenant exists
redis-cli SMEMBERS fh:tenants

# Check domain mappings
redis-cli GET "fh:domain:test.local"
redis-cli GET "fh:domain:api.test.local"

# Check routes
redis-cli HGETALL "fh:tenant:test:routes"
```

## Test Scenarios

### 1. Lazy Route Loading

Verify routes load on first request, not at startup.

**Expected startup log:**
```
INFO fh_client: Route loading: lazy (per-tenant on first request)
INFO fh_client::routes: Loaded 7 domains from Redis
```

**Should NOT see at startup:**
```
INFO fh_client::routes: Loaded X routes from Redis for Y tenants
```

**First request triggers lazy load:**
```bash
curl -H "Host: api.test.local" http://localhost:8080/health
```

**Expected log on first request:**
```
INFO fh_client::routes: Lazy-loaded 2 routes for tenant test
```

### 2. Load Balancing

Verify requests distribute across backends.

```bash
# Make multiple requests - should alternate between backends
for i in {1..6}; do
  curl -s -H "Host: api.test.local" http://localhost:8080/health | grep -o '"server":"[^"]*"'
done
```

**Expected output (round-robin):**
```
"server":"backend-1"
"server":"backend-2"
"server":"backend-1"
"server":"backend-2"
...
```

### 3. Health Checks

Verify unhealthy backends are removed from rotation.

```bash
# Stop one backend
pkill -f "port 8002"

# Wait for health check (default 10s interval)
sleep 15

# All requests should go to remaining backend
for i in {1..5}; do
  curl -s -H "Host: api.test.local" http://localhost:8080/health | grep -o '"server":"[^"]*"'
done
```

**Expected:** All responses from `backend-1`

### 4. Pub/Sub Cache Invalidation

Verify route cache invalidates on pub/sub message.

```bash
# Invalidate tenant cache
redis-cli PUBLISH fh:routes:updates '{"action":"reload","tenant_id":"test"}'

# Next request should trigger lazy reload
curl -H "Host: api.test.local" http://localhost:8080/health
```

**Expected log:**
```
INFO fh_client::routes: Received route update: reload for tenant test
INFO fh_client::routes: Lazy-loaded 2 routes for tenant test
```

### 5. Single Backend Route

Verify non-load-balanced routes work.

```bash
curl -H "Host: test.local" http://localhost:8080/ping
```

**Expected:** `pong from backend-1`

### 6. Unknown Domain

Verify requests to unknown domains are rejected.

```bash
curl -H "Host: unknown.local" http://localhost:8080/health
```

**Expected:** `403 Forbidden` with "Unknown domain"

### 7. WebSocket Upgrade

Verify WebSocket connections are proxied (requires WebSocket client).

```bash
# Using websocat (install: cargo install websocat)
echo "hello" | websocat -H "Host: api.test.local" ws://localhost:8080/ws
```

## Test Backend Endpoints

The Dart test backends provide these endpoints:

| Endpoint | Method | Response |
|----------|--------|----------|
| `/health` | GET | JSON status with server name |
| `/ping` | GET | `pong from {server-name}` |
| `/info` | GET | Detailed server info |
| `/*` | ANY | Echo request details |

### Example Responses

```bash
# Health check
curl -H "Host: api.test.local" http://localhost:8080/health
{"status":"ok","server":"backend-1","port":8001,"timestamp":"..."}

# Ping
curl -H "Host: test.local" http://localhost:8080/ping
pong from backend-1

# Echo (any path)
curl -H "Host: api.test.local" http://localhost:8080/api/v1/users
{
  "server": "backend-1",
  "request": {
    "method": "GET",
    "path": "/api/v1/users",
    ...
  }
}
```

## Metrics Verification

Check that metrics are being recorded in Redis:

```bash
# Request counts by status
redis-cli HGETALL "fh:tenant:test:metrics:status"

# Request counts by route
redis-cli HGETALL "fh:tenant:test:metrics:routes"

# Recent errors (if any)
redis-cli LRANGE "fh:tenant:test:metrics:errors" 0 10
```

## Troubleshooting

### Proxy won't start

```
Error: Address already in use
```
Another process is using port 8080. Kill it or change `listen_address` in `fh-client.config`.

### Redis connection failed

```
Failed to connect to Redis
```
Ensure Redis is running: `redis-cli ping` should return `PONG`.

### No routes found

```
404 Not Found - No route found for this host/path
```
1. Check domain is registered: `redis-cli GET "fh:domain:your.domain"`
2. Check routes exist: `redis-cli HGETALL "fh:tenant:TENANT_ID:routes"`
3. Run `./setup-redis.sh` to reset test data

### Backend not responding

```
502 Bad Gateway
```
1. Check backend is running: `curl http://localhost:8001/health`
2. Check route upstream URL matches backend port
3. Check health check status in proxy logs

## Cleanup

```bash
# Stop test backends
pkill -f "server.dart"

# Stop proxy
pkill -f "fh-client"

# Clean Redis test data
cd fh-test-backend && ./setup-redis.sh --clean
```
