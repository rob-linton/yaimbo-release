#!/bin/bash
# FrontHouse Admin API Integration Tests
# Usage: ./test/api_test.sh [base_url] [super_password]

set -e

BASE_URL="${1:-http://localhost:8888}"
SUPER_PASSWORD="${2:-example-password}"
TOKEN=""
TEST_TENANT="test-tenant-$(date +%s)"
TEST_DOMAIN="test-${TEST_TENANT}.example.com"
TEST_ROUTE_ID=""
TEST_API_KEY_ID=""

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

PASSED=0
FAILED=0

# Helper functions
log_test() {
    echo -e "\n${YELLOW}Testing: $1${NC}"
}

log_pass() {
    echo -e "${GREEN}✓ PASS: $1${NC}"
    ((PASSED++))
}

log_fail() {
    echo -e "${RED}✗ FAIL: $1${NC}"
    echo -e "${RED}  Response: $2${NC}"
    ((FAILED++))
}

# Make API request and check response
api_call() {
    local method="$1"
    local endpoint="$2"
    local data="$3"
    local expected_code="${4:-200}"

    local curl_opts=(-s -w "|||%{http_code}")

    if [ -n "$TOKEN" ]; then
        curl_opts+=(-H "Authorization: Bearer $TOKEN")
    fi

    curl_opts+=(-H "Content-Type: application/json")

    if [ "$method" = "POST" ] || [ "$method" = "PUT" ]; then
        if [ -n "$data" ]; then
            curl_opts+=(-d "$data")
        fi
    fi

    local response
    response=$(curl "${curl_opts[@]}" -X "$method" "${BASE_URL}${endpoint}")

    # Split response on ||| delimiter
    local body="${response%|||*}"
    local code="${response##*|||}"

    if [ "$code" = "$expected_code" ]; then
        echo "$body"
        return 0
    else
        echo "Expected $expected_code, got $code: $body" >&2
        return 1
    fi
}

echo "================================================"
echo "FrontHouse Admin API Tests"
echo "Base URL: $BASE_URL"
echo "================================================"

# ==========================================
# STATUS ENDPOINT (No Auth Required)
# ==========================================
log_test "GET /api/status (no auth)"
if result=$(api_call GET "/api/status"); then
    if echo "$result" | jq -e '.status == "ok"' > /dev/null 2>&1; then
        log_pass "Status endpoint returns ok"
    else
        log_fail "Status endpoint" "$result"
    fi
else
    log_fail "Status endpoint" "$result"
fi

# ==========================================
# AUTHENTICATION
# ==========================================
log_test "POST /api/auth/login (super admin)"
if result=$(api_call POST "/api/auth/login" "{\"super_password\":\"$SUPER_PASSWORD\"}"); then
    TOKEN=$(echo "$result" | jq -r '.token')
    if [ -n "$TOKEN" ] && [ "$TOKEN" != "null" ]; then
        log_pass "Super admin login successful"
    else
        log_fail "Super admin login - no token" "$result"
    fi
else
    log_fail "Super admin login" "$result"
fi

log_test "GET /api/auth/session"
if result=$(api_call GET "/api/auth/session"); then
    if echo "$result" | jq -e '.is_super_admin == true' > /dev/null 2>&1; then
        log_pass "Session returns super admin"
    else
        log_fail "Session check" "$result"
    fi
else
    log_fail "Session check" "$result"
fi

log_test "POST /api/auth/login (invalid password)"
if result=$(api_call POST "/api/auth/login" '{"super_password":"wrong"}' "401"); then
    log_pass "Invalid password rejected with 401"
else
    log_fail "Invalid password should return 401" "$result"
fi

# ==========================================
# TENANT CRUD
# ==========================================
log_test "GET /api/tenants (list)"
if result=$(api_call GET "/api/tenants"); then
    if echo "$result" | jq -e '.tenants | type == "array"' > /dev/null 2>&1; then
        log_pass "Tenant list returns array"
    else
        log_fail "Tenant list" "$result"
    fi
else
    log_fail "Tenant list" "$result"
fi

log_test "POST /api/tenants (create)"
if result=$(api_call POST "/api/tenants" "{\"id\":\"$TEST_TENANT\",\"password\":\"test123\",\"metadata\":{\"company\":\"Test Co\"}}"); then
    if echo "$result" | jq -e '.created == true' > /dev/null 2>&1; then
        log_pass "Tenant created successfully"
    else
        log_fail "Tenant creation" "$result"
    fi
else
    log_fail "Tenant creation" "$result"
fi

log_test "GET /api/tenants/:id (get)"
if result=$(api_call GET "/api/tenants/$TEST_TENANT"); then
    if echo "$result" | jq -e ".id == \"$TEST_TENANT\"" > /dev/null 2>&1; then
        log_pass "Tenant retrieved successfully"
        # Verify structure
        if echo "$result" | jq -e '.routes | type == "array"' > /dev/null 2>&1 && \
           echo "$result" | jq -e '.domains | type == "array"' > /dev/null 2>&1 && \
           echo "$result" | jq -e '.metadata | type == "object"' > /dev/null 2>&1; then
            log_pass "Tenant has correct structure (routes, domains, metadata)"
        else
            log_fail "Tenant structure" "$result"
        fi
    else
        log_fail "Tenant retrieval" "$result"
    fi
else
    log_fail "Tenant retrieval" "$result"
fi

log_test "PUT /api/tenants/:id (update)"
if result=$(api_call PUT "/api/tenants/$TEST_TENANT" '{"status":"suspended"}'); then
    if echo "$result" | jq -e '.updated == true' > /dev/null 2>&1; then
        log_pass "Tenant updated successfully"
    else
        log_fail "Tenant update" "$result"
    fi
else
    log_fail "Tenant update" "$result"
fi

log_test "PUT /api/tenants/:id/enabled"
if result=$(api_call PUT "/api/tenants/$TEST_TENANT/enabled" '{"enabled":false}'); then
    if echo "$result" | jq -e '.updated == true' > /dev/null 2>&1; then
        log_pass "Tenant disabled successfully"
    else
        log_fail "Tenant enable/disable" "$result"
    fi
else
    log_fail "Tenant enable/disable" "$result"
fi

log_test "PUT /api/tenants/:id/status"
if result=$(api_call PUT "/api/tenants/$TEST_TENANT/status" '{"status":"active"}'); then
    if echo "$result" | jq -e '.updated == true' > /dev/null 2>&1; then
        log_pass "Tenant status updated"
    else
        log_fail "Tenant status update" "$result"
    fi
else
    log_fail "Tenant status update" "$result"
fi

log_test "PUT /api/tenants/:id/password"
if result=$(api_call PUT "/api/tenants/$TEST_TENANT/password" '{"password":"newpass123"}'); then
    if echo "$result" | jq -e '.updated == true' > /dev/null 2>&1; then
        log_pass "Tenant password updated"
    else
        log_fail "Tenant password update" "$result"
    fi
else
    log_fail "Tenant password update" "$result"
fi

# ==========================================
# DOMAIN CRUD
# ==========================================
log_test "POST /api/domains (create)"
if result=$(api_call POST "/api/domains" "{\"domain\":\"$TEST_DOMAIN\",\"tenant_id\":\"$TEST_TENANT\"}"); then
    if echo "$result" | jq -e '.created == true' > /dev/null 2>&1; then
        log_pass "Domain created successfully"
    else
        log_fail "Domain creation" "$result"
    fi
else
    log_fail "Domain creation" "$result"
fi

log_test "GET /api/domains (list)"
if result=$(api_call GET "/api/domains"); then
    if echo "$result" | jq -e '.domains | type == "array"' > /dev/null 2>&1; then
        log_pass "Domain list returns array"
        # Check if our test domain is in the list
        if echo "$result" | jq -e ".domains[] | select(.domain == \"$TEST_DOMAIN\")" > /dev/null 2>&1; then
            log_pass "Test domain found in list"
        else
            log_fail "Test domain not in list" "$result"
        fi
    else
        log_fail "Domain list" "$result"
    fi
else
    log_fail "Domain list" "$result"
fi

log_test "GET /api/domains/:domain (get)"
if result=$(api_call GET "/api/domains/$TEST_DOMAIN"); then
    if echo "$result" | jq -e ".domain == \"$TEST_DOMAIN\"" > /dev/null 2>&1; then
        log_pass "Domain retrieved successfully"
    else
        log_fail "Domain retrieval" "$result"
    fi
else
    log_fail "Domain retrieval" "$result"
fi

log_test "POST /api/domains/:domain/verify (initiate)"
if result=$(api_call POST "/api/domains/$TEST_DOMAIN/verify"); then
    if echo "$result" | jq -e '.token' > /dev/null 2>&1; then
        log_pass "Domain verification initiated"
    else
        log_fail "Domain verification initiation" "$result"
    fi
else
    log_fail "Domain verification initiation" "$result"
fi

log_test "GET /api/domains/:domain/verify/status"
if result=$(api_call GET "/api/domains/$TEST_DOMAIN/verify/status"); then
    if echo "$result" | jq -e 'has("verified")' > /dev/null 2>&1; then
        log_pass "Domain verification status returned"
    else
        log_fail "Domain verification status" "$result"
    fi
else
    log_fail "Domain verification status" "$result"
fi

# ==========================================
# ROUTE CRUD
# ==========================================
log_test "POST /api/tenants/:id/routes (create)"
if result=$(api_call POST "/api/tenants/$TEST_TENANT/routes" '{"id":"test-route","host":"*.example.com","path_prefix":"/api","upstream":"http://localhost:3000","priority":100}'); then
    if echo "$result" | jq -e '.created == true' > /dev/null 2>&1; then
        TEST_ROUTE_ID=$(echo "$result" | jq -r '.route.id')
        log_pass "Route created successfully (id: $TEST_ROUTE_ID)"
    else
        log_fail "Route creation" "$result"
    fi
else
    log_fail "Route creation" "$result"
fi

log_test "GET /api/tenants/:id/routes (list)"
if result=$(api_call GET "/api/tenants/$TEST_TENANT/routes"); then
    if echo "$result" | jq -e '.routes | type == "array"' > /dev/null 2>&1; then
        log_pass "Route list returns array"
        # Check if our test route is in the list
        if echo "$result" | jq -e ".routes[] | select(.id == \"$TEST_ROUTE_ID\")" > /dev/null 2>&1; then
            log_pass "Test route found in list"
        else
            log_fail "Test route not in list" "$result"
        fi
    else
        log_fail "Route list" "$result"
    fi
else
    log_fail "Route list" "$result"
fi

log_test "GET /api/tenants/:id/routes/:rid (get)"
if result=$(api_call GET "/api/tenants/$TEST_TENANT/routes/$TEST_ROUTE_ID"); then
    if echo "$result" | jq -e ".route.id == \"$TEST_ROUTE_ID\"" > /dev/null 2>&1; then
        log_pass "Route retrieved successfully"
    else
        log_fail "Route retrieval" "$result"
    fi
else
    log_fail "Route retrieval" "$result"
fi

log_test "PUT /api/tenants/:id/routes/:rid (update)"
if result=$(api_call PUT "/api/tenants/$TEST_TENANT/routes/$TEST_ROUTE_ID" '{"priority":50}'); then
    if echo "$result" | jq -e '.updated == true' > /dev/null 2>&1; then
        log_pass "Route updated successfully"
    else
        log_fail "Route update" "$result"
    fi
else
    log_fail "Route update" "$result"
fi

# ==========================================
# CONFIG/QUOTA/METADATA
# ==========================================
log_test "GET /api/tenants/:id/config"
if result=$(api_call GET "/api/tenants/$TEST_TENANT/config"); then
    if echo "$result" | jq -e 'has("config")' > /dev/null 2>&1; then
        log_pass "Config retrieved successfully"
    else
        log_fail "Config retrieval" "$result"
    fi
else
    log_fail "Config retrieval" "$result"
fi

log_test "PUT /api/tenants/:id/config"
if result=$(api_call PUT "/api/tenants/$TEST_TENANT/config" '{"max_retries":"3","max_body_size":"10485760"}'); then
    if echo "$result" | jq -e '.updated == true' > /dev/null 2>&1; then
        log_pass "Config updated successfully"
    else
        log_fail "Config update" "$result"
    fi
else
    log_fail "Config update" "$result"
fi

log_test "GET /api/tenants/:id/quota"
if result=$(api_call GET "/api/tenants/$TEST_TENANT/quota"); then
    if echo "$result" | jq -e 'has("quota")' > /dev/null 2>&1; then
        log_pass "Quota retrieved successfully"
    else
        log_fail "Quota retrieval" "$result"
    fi
else
    log_fail "Quota retrieval" "$result"
fi

log_test "PUT /api/tenants/:id/quota"
if result=$(api_call PUT "/api/tenants/$TEST_TENANT/quota" '{"max_routes":"10","max_domains":"5"}'); then
    if echo "$result" | jq -e '.updated == true' > /dev/null 2>&1; then
        log_pass "Quota updated successfully"
    else
        log_fail "Quota update" "$result"
    fi
else
    log_fail "Quota update" "$result"
fi

log_test "GET /api/tenants/:id/metadata"
if result=$(api_call GET "/api/tenants/$TEST_TENANT/metadata"); then
    if echo "$result" | jq -e 'has("metadata")' > /dev/null 2>&1; then
        log_pass "Metadata retrieved successfully"
    else
        log_fail "Metadata retrieval" "$result"
    fi
else
    log_fail "Metadata retrieval" "$result"
fi

log_test "PUT /api/tenants/:id/metadata"
if result=$(api_call PUT "/api/tenants/$TEST_TENANT/metadata" '{"updated_by":"test","version":"2"}'); then
    if echo "$result" | jq -e '.updated == true' > /dev/null 2>&1; then
        log_pass "Metadata updated successfully"
    else
        log_fail "Metadata update" "$result"
    fi
else
    log_fail "Metadata update" "$result"
fi

# ==========================================
# API KEYS
# ==========================================
log_test "POST /api/tenants/:id/apikeys (create)"
if result=$(api_call POST "/api/tenants/$TEST_TENANT/apikeys" '{"name":"Test Key"}'); then
    if echo "$result" | jq -e '.created == true' > /dev/null 2>&1; then
        TEST_API_KEY_ID=$(echo "$result" | jq -r '.id')
        log_pass "API key created successfully (id: $TEST_API_KEY_ID)"
    else
        log_fail "API key creation" "$result"
    fi
else
    log_fail "API key creation" "$result"
fi

log_test "GET /api/tenants/:id/apikeys (list)"
if result=$(api_call GET "/api/tenants/$TEST_TENANT/apikeys"); then
    if echo "$result" | jq -e '.api_keys | type == "array"' > /dev/null 2>&1; then
        log_pass "API key list returns array"
    else
        log_fail "API key list" "$result"
    fi
else
    log_fail "API key list" "$result"
fi

log_test "DELETE /api/tenants/:id/apikeys/:kid"
if result=$(api_call DELETE "/api/tenants/$TEST_TENANT/apikeys/$TEST_API_KEY_ID"); then
    if echo "$result" | jq -e '.deleted == true' > /dev/null 2>&1; then
        log_pass "API key deleted successfully"
    else
        log_fail "API key deletion" "$result"
    fi
else
    log_fail "API key deletion" "$result"
fi

# ==========================================
# AUDIT LOG
# ==========================================
log_test "GET /api/tenants/:id/audit"
if result=$(api_call GET "/api/tenants/$TEST_TENANT/audit"); then
    if echo "$result" | jq -e '.audit | type == "array"' > /dev/null 2>&1; then
        log_pass "Audit log returns array"
    else
        log_fail "Audit log" "$result"
    fi
else
    log_fail "Audit log" "$result"
fi

# ==========================================
# CLEANUP - Delete test resources
# ==========================================
log_test "DELETE /api/tenants/:id/routes/:rid"
if result=$(api_call DELETE "/api/tenants/$TEST_TENANT/routes/$TEST_ROUTE_ID"); then
    if echo "$result" | jq -e '.deleted == true' > /dev/null 2>&1; then
        log_pass "Route deleted successfully"
    else
        log_fail "Route deletion" "$result"
    fi
else
    log_fail "Route deletion" "$result"
fi

log_test "DELETE /api/domains/:domain"
if result=$(api_call DELETE "/api/domains/$TEST_DOMAIN"); then
    if echo "$result" | jq -e '.deleted == true' > /dev/null 2>&1; then
        log_pass "Domain deleted successfully"
    else
        log_fail "Domain deletion" "$result"
    fi
else
    log_fail "Domain deletion" "$result"
fi

log_test "DELETE /api/tenants/:id"
if result=$(api_call DELETE "/api/tenants/$TEST_TENANT"); then
    if echo "$result" | jq -e '.deleted == true' > /dev/null 2>&1; then
        log_pass "Tenant deleted successfully"
    else
        log_fail "Tenant deletion" "$result"
    fi
else
    log_fail "Tenant deletion" "$result"
fi

# ==========================================
# EXISTING TENANT TESTS (acme, default)
# ==========================================
log_test "GET /api/tenants/acme"
if result=$(api_call GET "/api/tenants/acme"); then
    if echo "$result" | jq -e '.id == "acme"' > /dev/null 2>&1; then
        log_pass "Acme tenant retrieved"
        # Verify all fields
        has_all=true
        for field in id enabled status routes domains metadata config quota; do
            if ! echo "$result" | jq -e "has(\"$field\")" > /dev/null 2>&1; then
                has_all=false
                log_fail "Acme tenant missing field: $field" "$result"
            fi
        done
        if $has_all; then
            log_pass "Acme tenant has all required fields"
        fi
    else
        log_fail "Acme tenant retrieval" "$result"
    fi
else
    log_fail "Acme tenant retrieval" "$result"
fi

log_test "GET /api/tenants/default"
if result=$(api_call GET "/api/tenants/default"); then
    if echo "$result" | jq -e '.id == "default"' > /dev/null 2>&1; then
        log_pass "Default tenant retrieved"
    else
        log_fail "Default tenant retrieval" "$result"
    fi
else
    log_fail "Default tenant retrieval" "$result"
fi

# ==========================================
# LOGOUT
# ==========================================
log_test "POST /api/auth/logout"
if result=$(api_call POST "/api/auth/logout"); then
    if echo "$result" | jq -e '.success == true' > /dev/null 2>&1; then
        log_pass "Logout successful"
    else
        log_fail "Logout" "$result"
    fi
else
    log_fail "Logout" "$result"
fi

# ==========================================
# SUMMARY
# ==========================================
echo ""
echo "================================================"
echo "TEST SUMMARY"
echo "================================================"
echo -e "${GREEN}Passed: $PASSED${NC}"
echo -e "${RED}Failed: $FAILED${NC}"
echo "================================================"

if [ $FAILED -gt 0 ]; then
    exit 1
else
    echo -e "${GREEN}All tests passed!${NC}"
    exit 0
fi
