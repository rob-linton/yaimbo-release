#!/bin/bash
# Setup Redis test data for FrontHouse local testing
#
# Creates:
#   - Tenant: "test" with password "changeme"
#   - Domains: test.local, api.test.local
#   - Routes: load-balanced API route, single web route
#
# Usage: ./setup-redis.sh [--clean]

set -e

TENANT_ID="test"
TIMESTAMP=$(date +%s)

# bcrypt hash for password "changeme" (cost 10)
PASSWORD_HASH='$2b$10$dMrbmNNtRNA08KjnaNEUhuYlxNkAYF9iEWTxPMbXT8kKt9m0VbfXm'

# Check for --clean flag
if [ "$1" == "--clean" ]; then
    echo "Cleaning existing test data..."

    # Remove domains
    redis-cli DEL "fh:domain:test.local" > /dev/null 2>&1 || true
    redis-cli DEL "fh:domain:api.test.local" > /dev/null 2>&1 || true

    # Remove tenant data
    redis-cli SREM fh:tenants "$TENANT_ID" > /dev/null 2>&1 || true
    redis-cli DEL "fh:tenant:$TENANT_ID:password" > /dev/null 2>&1 || true
    redis-cli DEL "fh:tenant:$TENANT_ID:enabled" > /dev/null 2>&1 || true
    redis-cli DEL "fh:tenant:$TENANT_ID:status" > /dev/null 2>&1 || true
    redis-cli DEL "fh:tenant:$TENANT_ID:created_at" > /dev/null 2>&1 || true
    redis-cli DEL "fh:tenant:$TENANT_ID:updated_at" > /dev/null 2>&1 || true
    redis-cli DEL "fh:tenant:$TENANT_ID:domains" > /dev/null 2>&1 || true
    redis-cli DEL "fh:tenant:$TENANT_ID:routes" > /dev/null 2>&1 || true
    redis-cli DEL "fh:tenant:$TENANT_ID:config" > /dev/null 2>&1 || true
    redis-cli DEL "fh:tenant:$TENANT_ID:metadata" > /dev/null 2>&1 || true

    echo "Cleaned!"
    echo ""
fi

echo "=== FrontHouse Test Data Setup ==="
echo ""

# Check Redis connection
if ! redis-cli ping > /dev/null 2>&1; then
    echo "ERROR: Cannot connect to Redis at localhost:6379"
    echo "Please start Redis first: brew services start redis"
    exit 1
fi

echo "1. Registering tenant: $TENANT_ID"
redis-cli SADD fh:tenants "$TENANT_ID" > /dev/null

echo "2. Setting tenant credentials and status"
redis-cli SET "fh:tenant:$TENANT_ID:password" "$PASSWORD_HASH" > /dev/null
redis-cli SET "fh:tenant:$TENANT_ID:enabled" "true" > /dev/null
redis-cli SET "fh:tenant:$TENANT_ID:status" "active" > /dev/null
redis-cli SET "fh:tenant:$TENANT_ID:created_at" "$TIMESTAMP" > /dev/null
redis-cli SET "fh:tenant:$TENANT_ID:updated_at" "$TIMESTAMP" > /dev/null

echo "3. Registering domains"
# Register test.local
redis-cli SET "fh:domain:test.local" "$TENANT_ID" > /dev/null
redis-cli SADD "fh:tenant:$TENANT_ID:domains" "test.local" > /dev/null

# Register api.test.local
redis-cli SET "fh:domain:api.test.local" "$TENANT_ID" > /dev/null
redis-cli SADD "fh:tenant:$TENANT_ID:domains" "api.test.local" > /dev/null

echo "4. Setting tenant metadata"
redis-cli HSET "fh:tenant:$TENANT_ID:metadata" \
    company_name "Test Company" \
    contact_email "test@example.com" \
    plan "test" > /dev/null

echo "5. Creating routes"

# API route - load balanced across both backends
redis-cli HSET "fh:tenant:$TENANT_ID:routes" "api" \
    '{"host":"api.test.local","path_prefix":"/","upstreams":[{"url":"http://localhost:8001","weight":1},{"url":"http://localhost:8002","weight":1}],"health_check_path":"/health","health_check_interval":10,"priority":100,"enabled":true}' > /dev/null

# Web route - single backend
redis-cli HSET "fh:tenant:$TENANT_ID:routes" "web" \
    '{"host":"test.local","path_prefix":"/","upstream":"http://localhost:8001","health_check_path":"/ping","priority":0,"enabled":true}' > /dev/null

echo "6. Notifying proxy to reload"
redis-cli PUBLISH fh:routes:updates '{"action":"reload_all"}' > /dev/null

echo ""
echo "=== Setup Complete ==="
echo ""
echo "Tenant: $TENANT_ID"
echo "Password: changeme"
echo ""
echo "Domains:"
echo "  - test.local      -> localhost:8001"
echo "  - api.test.local  -> localhost:8001, localhost:8002 (load balanced)"
echo ""
echo "Add to /etc/hosts:"
echo "  127.0.0.1 test.local api.test.local"
echo ""
echo "Test commands:"
echo "  curl -H 'Host: test.local' http://localhost:8080/ping"
echo "  curl -H 'Host: api.test.local' http://localhost:8080/health"
echo ""
