# Testing FrontHouse

This document describes how to test the FrontHouse system locally.

## Prerequisites

- **Redis** running on localhost:6379
- **Rust** toolchain (for fh-client)
- **Dart SDK** (for test backends)
- **VS Code** with CodeLLDB extension (optional, for debugging)
- **websocat** (optional, for WebSocket testing) - install via `brew install websocat` or `cargo install websocat`

## Quick Start

```bash
# Terminal 1: Start the full test environment (recommended)
./start-test-servers.sh

# Terminal 2: Generate test traffic
./start-test.sh 40000 -d 30 --websockets 10
./start-test.sh 10              # 10 requests/second
./start-test.sh --ws 10         # With WebSocket connections

# Or manual setup:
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

---

## Test Scripts

### start-test-servers.sh

The `start-test-servers.sh` script automates the complete test environment setup.

**What it does:**

1. **Checks dependencies** - Verifies `redis-cli`, `dart`, and `cargo` are installed
2. **Verifies Redis** - Ensures Redis is running and accessible
3. **Sets up test data** - Runs `setup-redis.sh` to populate Redis with test tenants, domains, and routes
4. **Installs Dart deps** - Runs `dart pub get` if `.dart_tool` doesn't exist
5. **Starts backends** - Launches two Dart test servers on ports 8001 and 8002
6. **Builds fh-client** - Compiles the Rust proxy in release mode
7. **Starts proxy** - Launches fh-client on port 8080 with `RUST_LOG=info`
8. **Manages PIDs** - Tracks all processes in `.test-pids` for clean shutdown

**Usage:**
```bash
./start-test-servers.sh
# Press Ctrl+C to stop all processes
```

**What gets started:**

| Process | Port | PID Tracking |
|---------|------|--------------|
| backend-1 (Dart) | 8001 | Yes |
| backend-2 (Dart) | 8002 | Yes |
| fh-client (Rust) | 8080 | Yes |

**Cleanup behavior:**
- Ctrl+C triggers the cleanup trap
- Reads PIDs from `.test-pids` and kills each process
- Also runs `pkill` to catch any orphaned processes
- Removes the PID file

---

### start-test.sh

The `start-test.sh` script generates continuous HTTP (and optionally WebSocket) traffic to the proxy for testing real-time metrics.

**Usage:**
```bash
./start-test.sh [options] [requests_per_second]

Options:
  --ws, --websocket   Enable WebSocket connections (requires websocat)
  -h, --help          Show help

Examples:
  ./start-test.sh           # 1 request per second (default)
  ./start-test.sh 10        # 10 requests per second
  ./start-test.sh --ws 10   # 10 req/s + WebSocket connections
  ./start-test.sh 100 --ws  # 100 req/s + WebSocket connections
```

**How it works:**

1. **Rate limiting** - Calculates sleep interval as `1 / RPS` using `bc` for decimal precision
2. **Random selection** - Each request uses:
   - Random host from weighted list (test.local, api.test.local, unknown.local, bad-backend.test.local)
   - Random path from weighted list (/health, /ping, /api/*, /error/*, etc.)
   - Random method from weighted list (mostly GET, some POST/PUT/DELETE)
3. **Request execution** - Uses `curl` with 5-second timeout, captures HTTP status code
4. **Response tracking** - Categorizes responses into 2xx, 3xx, 4xx, 5xx, and connection errors
5. **Progress output** - Shows running totals every N requests (10, 50, or 100 based on RPS)

**WebSocket mode (`--ws`):**

When enabled, the script spawns background WebSocket connections:

- **Frequency**: New connection every ~10 HTTP requests
- **Duration**: Each WebSocket stays open 5-15 seconds (random)
- **Messages**: Sends 3 "hello" messages during lifetime, then "goodbye"
- **Tool**: Uses `websocat` with `-n` flag (don't wait for server close)
- **Host selection**: Random from the same weighted host list

**WebSocket connection flow:**
```
spawn_websocket() {
  (
    echo "hello from traffic generator (1)"
    sleep N
    echo "hello from traffic generator (2)"
    sleep N
    echo "hello from traffic generator (3)"
    sleep N
    echo "goodbye"
  ) | timeout $((DURATION+2)) websocat -n ws://localhost:8080/ws -H "Host: $HOST" &
}
```

**Summary output (Ctrl+C):**
```
======================================
  Traffic Generation Summary
======================================

  Duration:     30s
  Total:        300 requests
  Target rate:  10 req/s
  Actual rate:  10 req/s

  2xx: 250
  3xx: 10
  4xx: 30
  5xx: 5
  Errors: 5 (connection failures)

  WebSockets: 30 connections spawned   # Only shown if --ws enabled
```

**Traffic distribution (weighted):**

| Category | Weight | Examples |
|----------|--------|----------|
| Hosts | 4:3:1:1 | test.local(4), api.test.local(3), unknown.local(1), bad-backend(1) |
| Paths | Varied | /health(3), /ping(2), /(2), /api/*(4), /error/*(7), /redirect(1) |
| Methods | 8:2:1:1 | GET(8), POST(2), PUT(1), DELETE(1) |

---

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
| `/error/<code>` | ANY | Returns specified HTTP status code (400, 500, etc.) |
| `/redirect` | GET | Returns 301 or 302 redirect to /health |
| `/ws` | WS | WebSocket echo - sends back messages with server name |
| `/ws/hold` | WS | WebSocket hold - keeps connection alive, responds to `ping` |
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

# WebSocket echo (requires websocat)
echo "hello" | websocat ws://localhost:8080/ws -H "Host: api.test.local"
echo from backend-1: hello

# WebSocket hold (ping/pong)
echo "ping" | websocat ws://localhost:8080/ws/hold -H "Host: api.test.local"
pong from backend-1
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
