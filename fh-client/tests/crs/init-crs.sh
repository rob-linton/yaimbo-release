#!/bin/bash
# Initialize CRS rules for testing
# This script:
# 1. Creates the test tenant
# 2. Downloads OWASP CRS from GitHub
# 3. Loads rules into Redis
# 4. Configures the test tenant for WAF blocking mode

set -e

REDIS_URL="${REDIS_URL:-redis://redis:6379}"
SUPER_PASSWORD="${SUPER_PASSWORD:-test123}"
ADMIN_PORT=8888

echo "[CRS Loader] Starting fh-admin server..."

# Start fh-admin in background
/app/fh-admin-server --redis="$REDIS_URL" --port=$ADMIN_PORT --super-password="$SUPER_PASSWORD" &
SERVER_PID=$!

# Wait for server to be ready
echo "[CRS Loader] Waiting for fh-admin to be ready..."
for i in {1..30}; do
    if curl -s "http://localhost:$ADMIN_PORT/api/health" > /dev/null 2>&1; then
        echo "[CRS Loader] fh-admin is ready"
        break
    fi
    sleep 1
done

# Login as super admin
echo "[CRS Loader] Logging in as super admin..."
TOKEN=$(curl -s -X POST "http://localhost:$ADMIN_PORT/api/auth/login" \
    -H "Content-Type: application/json" \
    -d '{"username":"super","password":"'"$SUPER_PASSWORD"'"}' \
    | grep -o '"token":"[^"]*"' | cut -d'"' -f4)

if [ -z "$TOKEN" ]; then
    echo "[CRS Loader] ERROR: Failed to login"
    exit 1
fi

AUTH="Authorization: Bearer $TOKEN"

# Create test tenant
echo "[CRS Loader] Creating test tenant 'crs-test'..."
curl -s -X POST "http://localhost:$ADMIN_PORT/api/tenants" \
    -H "$AUTH" \
    -H "Content-Type: application/json" \
    -d '{
        "id": "crs-test",
        "password": "test123",
        "metadata": {"name": "CRS Test Tenant"}
    }' || true

# Check CRS status
echo "[CRS Loader] Checking CRS status..."
CRS_STATUS=$(curl -s "http://localhost:$ADMIN_PORT/api/crs/status" -H "$AUTH")
echo "[CRS Loader] Current CRS status: $CRS_STATUS"

# Download CRS if not ready
if echo "$CRS_STATUS" | grep -q '"status":"not_configured"'; then
    echo "[CRS Loader] Downloading OWASP CRS v4.x..."
    curl -s -X POST "http://localhost:$ADMIN_PORT/api/crs/download" \
        -H "$AUTH" \
        -H "Content-Type: application/json" \
        -d '{"version": "v4.7.0"}'

    # Wait for download
    for i in {1..120}; do
        STATUS=$(curl -s "http://localhost:$ADMIN_PORT/api/crs/status" -H "$AUTH" | grep -o '"status":"[^"]*"' | cut -d'"' -f4)
        if [ "$STATUS" = "downloaded" ] || [ "$STATUS" = "ready" ]; then
            echo "[CRS Loader] Download complete"
            break
        elif [ "$STATUS" = "error" ]; then
            echo "[CRS Loader] ERROR: Download failed"
            exit 1
        fi
        echo "[CRS Loader] Waiting for download... ($STATUS)"
        sleep 2
    done
fi

# Load CRS rules into Redis
CRS_STATUS=$(curl -s "http://localhost:$ADMIN_PORT/api/crs/status" -H "$AUTH")
if echo "$CRS_STATUS" | grep -q '"status":"downloaded"'; then
    echo "[CRS Loader] Loading CRS rules into Redis..."
    curl -s -X POST "http://localhost:$ADMIN_PORT/api/crs/load" -H "$AUTH"

    # Wait for loading
    for i in {1..120}; do
        STATUS=$(curl -s "http://localhost:$ADMIN_PORT/api/crs/status" -H "$AUTH" | grep -o '"status":"[^"]*"' | cut -d'"' -f4)
        if [ "$STATUS" = "ready" ]; then
            echo "[CRS Loader] CRS rules loaded successfully"
            break
        elif [ "$STATUS" = "error" ]; then
            echo "[CRS Loader] ERROR: Loading failed"
            exit 1
        fi
        echo "[CRS Loader] Waiting for load... ($STATUS)"
        sleep 2
    done
fi

# Add localhost domain mapping for crs-test tenant
# (go-ftw sends Host: localhost header)
echo "[CRS Loader] Adding localhost domain mapping..."
curl -s -X POST "http://localhost:$ADMIN_PORT/api/domains" \
    -H "$AUTH" \
    -H "Content-Type: application/json" \
    -d '{"domain": "localhost", "tenant_id": "crs-test"}' || true

# Configure test tenant for blocking mode
echo "[CRS Loader] Configuring test tenant for WAF testing..."
curl -s -X PUT "http://localhost:$ADMIN_PORT/api/tenants/crs-test/crs" \
    -H "$AUTH" \
    -H "Content-Type: application/json" \
    -d '{
        "enabled": true,
        "mode": "block",
        "paranoia_level": 1,
        "anomaly_threshold": 5,
        "performance_tier": "comprehensive"
    }'

# Enable all CRS categories including protocol enforcement
echo "[CRS Loader] Enabling all CRS categories..."
for category in sqli xss rce lfi rfi php java protocol session fixation multipart; do
    curl -s -X PUT "http://localhost:$ADMIN_PORT/api/tenants/crs-test/crs/categories/$category" \
        -H "$AUTH" \
        -H "Content-Type: application/json" \
        -d '{"enabled": true}' || true
done

# Enable all phases for comprehensive testing
echo "[CRS Loader] Enabling all WAF phases..."
curl -s -X PUT "http://localhost:$ADMIN_PORT/api/tenants/crs-test/crs" \
    -H "$AUTH" \
    -H "Content-Type: application/json" \
    -d '{
        "enabled_phases": ["1", "2", "3", "4"]
    }'

# Final status check
echo "[CRS Loader] Final CRS status:"
curl -s "http://localhost:$ADMIN_PORT/api/crs/status" -H "$AUTH" | head -c 500
echo ""

# Stop the server
echo "[CRS Loader] Stopping fh-admin..."
kill $SERVER_PID 2>/dev/null || true

echo "[CRS Loader] CRS initialization complete!"
