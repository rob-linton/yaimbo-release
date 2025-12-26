#!/bin/bash
# =============================================================================
# FrontHouse Test Tenant Initialization Script
# =============================================================================
# This script initializes Redis with the default tenant from fh-client.config
# and optionally creates a sample "acme" tenant for testing.
#
# Usage:
#   ./init-test-tenant.sh              # Initialize default tenant only
#   ./init-test-tenant.sh --with-demo  # Also create demo "acme" tenant
#
# Prerequisites:
#   - Redis server running on localhost:6379
#   - redis-cli available in PATH
# =============================================================================

set -e

REDIS_CLI="${REDIS_CLI:-redis-cli}"
TIMESTAMP=$(date +%s)

# Sample bcrypt hash for password "changeme" (cost factor 12)
# In production, generate real hashes using bcrypt library
DEFAULT_PASSWORD_HASH='$2b$12$LQv3c1yqBWVHxkd0LHAkCOYz6TtxMQJqhN8/X4.MEQNQMQQ6QQQu'

# Check Redis connection
echo "Checking Redis connection..."
if ! $REDIS_CLI ping > /dev/null 2>&1; then
  echo "Error: Cannot connect to Redis. Is redis-server running?"
  exit 1
fi
echo "Redis connection OK"
echo ""

# =============================================================================
# Initialize Default Tenant
# =============================================================================
# The "default" tenant has special privileges:
# - Can use "*" (any) host pattern in routes
# - Used for system-level routing when no tenant matches
# =============================================================================

init_default_tenant() {
  local TENANT_ID="default"

  echo "=== Initializing Default Tenant ==="

  # 1. Register tenant
  $REDIS_CLI SADD fh:tenants "$TENANT_ID" > /dev/null

  # 2. Set password
  $REDIS_CLI SET "fh:tenant:$TENANT_ID:password" "$DEFAULT_PASSWORD_HASH" > /dev/null

  # 3. Set status and timestamps
  $REDIS_CLI SET "fh:tenant:$TENANT_ID:status" "active" > /dev/null
  $REDIS_CLI SET "fh:tenant:$TENANT_ID:enabled" "true" > /dev/null
  $REDIS_CLI SET "fh:tenant:$TENANT_ID:created_at" "$TIMESTAMP" > /dev/null
  $REDIS_CLI SET "fh:tenant:$TENANT_ID:updated_at" "$TIMESTAMP" > /dev/null

  # 4. Register domains (default tenant owns localhost and wildcard)
  $REDIS_CLI SET "fh:domain:localhost" "$TENANT_ID" > /dev/null
  $REDIS_CLI SADD "fh:tenant:$TENANT_ID:domains" "localhost" "*" > /dev/null
  # Mark localhost as verified
  $REDIS_CLI SADD "fh:tenant:$TENANT_ID:domains:verified" "localhost" > /dev/null
  $REDIS_CLI SET "fh:domain:localhost:verified_at" "$TIMESTAMP" > /dev/null

  # 5. Set metadata
  $REDIS_CLI HSET "fh:tenant:$TENANT_ID:metadata" \
    description "Default system tenant from fh-client.config" \
    created_by "system" \
    plan "system" > /dev/null

  # 6. Set quotas (unlimited for default tenant)
  $REDIS_CLI HSET "fh:tenant:$TENANT_ID:quota" \
    max_routes 0 \
    max_domains 0 \
    max_rps 0 \
    max_bandwidth_mb 0 \
    max_apikeys 0 > /dev/null
  # Note: 0 = unlimited

  # 7. Add config defaults from fh-client.config [loadbalancer] section
  $REDIS_CLI HSET "fh:tenant:$TENANT_ID:config" \
    dead_upstream_cooldown 30 \
    failures_until_dead 3 \
    health_check_timeout 5 \
    default_health_check_interval 10 \
    max_retries 1 \
    max_body_size 10485760 > /dev/null

  # 8. Add routes from fh-client.config [[routes]] section
  # Default catch-all route with load balancing
  $REDIS_CLI HSET "fh:tenant:$TENANT_ID:routes" "default" \
    '{"host":"*","path_prefix":"/","upstreams":[{"url":"http://localhost:8081","weight":1},{"url":"http://localhost:8082","weight":1}],"health_check_path":"/ping","health_check_interval":10,"priority":0}' > /dev/null

  # 9. Add audit entry
  $REDIS_CLI LPUSH "fh:tenant:$TENANT_ID:audit" \
    "{\"ts\":$TIMESTAMP,\"action\":\"tenant_created\",\"actor\":\"init-test-tenant.sh\",\"details\":{\"source\":\"fh-client.config\"}}" > /dev/null

  echo "  Tenant ID:  $TENANT_ID"
  echo "  Password:   changeme (bcrypt hashed)"
  echo "  Domains:    localhost, * (wildcard)"
  echo "  Routes:     default -> localhost:8081/8082 (load balanced)"
  echo "  Status:     active"
  echo ""
}

# =============================================================================
# Initialize Demo "Acme" Tenant
# =============================================================================
# A sample tenant for testing multi-tenant functionality
# =============================================================================

init_demo_tenant() {
  local TENANT_ID="acme"

  echo "=== Initializing Demo Tenant: acme ==="

  # 1. Register tenant
  $REDIS_CLI SADD fh:tenants "$TENANT_ID" > /dev/null

  # 2. Set password
  $REDIS_CLI SET "fh:tenant:$TENANT_ID:password" "$DEFAULT_PASSWORD_HASH" > /dev/null

  # 3. Set status and timestamps
  $REDIS_CLI SET "fh:tenant:$TENANT_ID:status" "active" > /dev/null
  $REDIS_CLI SET "fh:tenant:$TENANT_ID:enabled" "true" > /dev/null
  $REDIS_CLI SET "fh:tenant:$TENANT_ID:created_at" "$TIMESTAMP" > /dev/null
  $REDIS_CLI SET "fh:tenant:$TENANT_ID:updated_at" "$TIMESTAMP" > /dev/null

  # 4. Register domains
  for DOMAIN in "acme.local" "api.acme.local"; do
    result=$($REDIS_CLI SET "fh:domain:$DOMAIN" "$TENANT_ID" NX)
    if [ "$result" = "OK" ]; then
      $REDIS_CLI SADD "fh:tenant:$TENANT_ID:domains" "$DOMAIN" > /dev/null
    fi
  done
  # Mark domains as verified
  $REDIS_CLI SADD "fh:tenant:$TENANT_ID:domains:verified" "acme.local" "api.acme.local" > /dev/null
  $REDIS_CLI SET "fh:domain:acme.local:verified_at" "$TIMESTAMP" > /dev/null
  $REDIS_CLI SET "fh:domain:api.acme.local:verified_at" "$TIMESTAMP" > /dev/null

  # 5. Set metadata
  $REDIS_CLI HSET "fh:tenant:$TENANT_ID:metadata" \
    company_name "Acme Corporation" \
    contact_email "admin@acme.local" \
    plan "enterprise" \
    billing_id "cus_demo_acme" \
    industry "technology" > /dev/null

  # 6. Set quotas
  $REDIS_CLI HSET "fh:tenant:$TENANT_ID:quota" \
    max_routes 50 \
    max_domains 20 \
    max_rps 5000 \
    max_bandwidth_mb 102400 \
    max_apikeys 10 > /dev/null

  # 7. Add config (slightly different from defaults for testing)
  $REDIS_CLI HSET "fh:tenant:$TENANT_ID:config" \
    dead_upstream_cooldown 60 \
    failures_until_dead 5 \
    health_check_timeout 10 \
    default_health_check_interval 15 \
    max_retries 2 \
    max_body_size 52428800 > /dev/null

  # 8. Add routes
  # API route
  $REDIS_CLI HSET "fh:tenant:$TENANT_ID:routes" "api-v1" \
    '{"host":"api.acme.local","path_prefix":"/v1","upstream":"http://localhost:3001","health_check_path":"/health","priority":100}' > /dev/null

  # Web route
  $REDIS_CLI HSET "fh:tenant:$TENANT_ID:routes" "web" \
    '{"host":"acme.local","path_prefix":"/","upstream":"http://localhost:3002","priority":0}' > /dev/null

  # 9. Create a demo API key
  local KEY_ID="key_demo_001"
  $REDIS_CLI SADD "fh:tenant:$TENANT_ID:apikeys" "$KEY_ID" > /dev/null
  $REDIS_CLI HSET "fh:tenant:$TENANT_ID:apikey:$KEY_ID" \
    name "Demo API Key" \
    created_at "$TIMESTAMP" \
    last_used "0" \
    scopes "routes:read,routes:write,config:read" > /dev/null

  # 10. Add audit entries
  $REDIS_CLI LPUSH "fh:tenant:$TENANT_ID:audit" \
    "{\"ts\":$TIMESTAMP,\"action\":\"tenant_created\",\"actor\":\"init-test-tenant.sh\",\"details\":{\"source\":\"demo\"}}" > /dev/null
  $REDIS_CLI LPUSH "fh:tenant:$TENANT_ID:audit" \
    "{\"ts\":$TIMESTAMP,\"action\":\"apikey_created\",\"actor\":\"init-test-tenant.sh\",\"details\":{\"key_id\":\"$KEY_ID\"}}" > /dev/null

  echo "  Tenant ID:  $TENANT_ID"
  echo "  Password:   changeme (bcrypt hashed)"
  echo "  Domains:    acme.local, api.acme.local"
  echo "  Routes:     api-v1 -> localhost:3001, web -> localhost:3002"
  echo "  API Keys:   $KEY_ID (demo)"
  echo "  Status:     active"
  echo ""
}

# =============================================================================
# Main
# =============================================================================

echo "=============================================="
echo "FrontHouse Redis Initialization"
echo "=============================================="
echo ""

# Always initialize default tenant
init_default_tenant

# Optionally initialize demo tenant
if [ "$1" = "--with-demo" ]; then
  init_demo_tenant
fi

# Notify proxy to reload
$REDIS_CLI PUBLISH fh:routes:updates '{"action":"reload_all"}' > /dev/null

echo "=============================================="
echo "Initialization Complete!"
echo "=============================================="
echo ""
echo "Tenants created:"
$REDIS_CLI SMEMBERS fh:tenants
echo ""
echo "To verify:"
echo "  redis-cli SMEMBERS fh:tenants"
echo "  redis-cli HGETALL fh:tenant:default:routes"
echo "  redis-cli SMEMBERS fh:tenant:default:domains"
echo ""
echo "To add demo tenant:"
echo "  ./init-test-tenant.sh --with-demo"
echo ""
