#!/bin/bash
# Simple API test runner for FrontHouse Admin
# Runs tests and outputs results

BASE_URL="http://localhost:8888"
SUPER_PASSWORD="example-password"
PASS=0
FAIL=0

test_it() {
    local name=$1
    local result=$2
    local expected=$3

    if echo "$result" | grep -q "$expected"; then
        echo "✓ $name"
        PASS=$((PASS + 1))
    else
        echo "✗ $name"
        echo "  Result: $result"
        FAIL=$((FAIL + 1))
    fi
}

echo "=== FrontHouse Admin API Tests ==="
echo ""

# 1. Status (no auth)
echo "--- Status ---"
result=$(curl -s "$BASE_URL/api/status")
test_it "GET /api/status" "$result" '"status":"ok"'

# 2. Login
echo ""
echo "--- Authentication ---"
result=$(curl -s -X POST "$BASE_URL/api/auth/login" -H "Content-Type: application/json" -d "{\"super_password\":\"$SUPER_PASSWORD\"}")
test_it "POST /api/auth/login (super admin)" "$result" '"token":'
TOKEN=$(echo "$result" | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')

if [ -z "$TOKEN" ]; then
    echo "FATAL: Could not get token"
    exit 1
fi

# 3. Session
result=$(curl -s "$BASE_URL/api/auth/session" -H "Authorization: Bearer $TOKEN")
test_it "GET /api/auth/session" "$result" '"is_super_admin":true'

# 4. Invalid login
result=$(curl -s -X POST "$BASE_URL/api/auth/login" -H "Content-Type: application/json" -d '{"super_password":"wrong"}')
test_it "POST /api/auth/login (invalid)" "$result" '"error":'

# 5. List tenants
echo ""
echo "--- Tenants ---"
result=$(curl -s "$BASE_URL/api/tenants" -H "Authorization: Bearer $TOKEN")
test_it "GET /api/tenants" "$result" '"tenants":'

# 6. Get acme tenant
result=$(curl -s "$BASE_URL/api/tenants/acme" -H "Authorization: Bearer $TOKEN")
test_it "GET /api/tenants/acme" "$result" '"id":"acme"'
test_it "  - has routes array" "$result" '"routes":\['
test_it "  - has domains array" "$result" '"domains":\['
test_it "  - has metadata" "$result" '"metadata":'
test_it "  - has config" "$result" '"config":'
test_it "  - has quota" "$result" '"quota":'

# 7. Get default tenant
result=$(curl -s "$BASE_URL/api/tenants/default" -H "Authorization: Bearer $TOKEN")
test_it "GET /api/tenants/default" "$result" '"id":"default"'

# 8. Create test tenant
TEST_TENANT="test-api-$(date +%s)"
result=$(curl -s -X POST "$BASE_URL/api/tenants" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d "{\"id\":\"$TEST_TENANT\",\"password\":\"test123\"}")
test_it "POST /api/tenants (create $TEST_TENANT)" "$result" '"created":true'

# 9. Get test tenant
result=$(curl -s "$BASE_URL/api/tenants/$TEST_TENANT" -H "Authorization: Bearer $TOKEN")
test_it "GET /api/tenants/$TEST_TENANT" "$result" "\"id\":\"$TEST_TENANT\""

# 10. Update tenant
result=$(curl -s -X PUT "$BASE_URL/api/tenants/$TEST_TENANT" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"status":"suspended"}')
test_it "PUT /api/tenants/$TEST_TENANT" "$result" '"updated":true'

# 11. Domains
echo ""
echo "--- Domains ---"
result=$(curl -s "$BASE_URL/api/domains" -H "Authorization: Bearer $TOKEN")
test_it "GET /api/domains" "$result" '"domains":'

TEST_DOMAIN="test-$TEST_TENANT.example.com"
result=$(curl -s -X POST "$BASE_URL/api/domains" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d "{\"domain\":\"$TEST_DOMAIN\",\"tenant_id\":\"$TEST_TENANT\"}")
test_it "POST /api/domains (create)" "$result" '"created":true'

result=$(curl -s "$BASE_URL/api/domains/$TEST_DOMAIN" -H "Authorization: Bearer $TOKEN")
test_it "GET /api/domains/$TEST_DOMAIN" "$result" "\"domain\":\"$TEST_DOMAIN\""

result=$(curl -s -X POST "$BASE_URL/api/domains/$TEST_DOMAIN/verify" -H "Authorization: Bearer $TOKEN")
test_it "POST /api/domains/$TEST_DOMAIN/verify" "$result" '"token":'

result=$(curl -s "$BASE_URL/api/domains/$TEST_DOMAIN/verify/status" -H "Authorization: Bearer $TOKEN")
test_it "GET /api/domains/$TEST_DOMAIN/verify/status" "$result" '"verified":'

# 12. Routes
echo ""
echo "--- Routes ---"
result=$(curl -s "$BASE_URL/api/tenants/$TEST_TENANT/routes" -H "Authorization: Bearer $TOKEN")
test_it "GET /api/tenants/$TEST_TENANT/routes" "$result" '"routes":'

result=$(curl -s -X POST "$BASE_URL/api/tenants/$TEST_TENANT/routes" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"id":"test-route","host":"*.test.com","path_prefix":"/api","upstream":"http://localhost:3000"}')
test_it "POST /api/tenants/$TEST_TENANT/routes (create)" "$result" '"created":true'

result=$(curl -s "$BASE_URL/api/tenants/$TEST_TENANT/routes/test-route" -H "Authorization: Bearer $TOKEN")
test_it "GET /api/tenants/$TEST_TENANT/routes/test-route" "$result" '"id":"test-route"'

result=$(curl -s -X PUT "$BASE_URL/api/tenants/$TEST_TENANT/routes/test-route" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"priority":50}')
test_it "PUT /api/tenants/$TEST_TENANT/routes/test-route" "$result" '"updated":true'

result=$(curl -s -X DELETE "$BASE_URL/api/tenants/$TEST_TENANT/routes/test-route" -H "Authorization: Bearer $TOKEN")
test_it "DELETE /api/tenants/$TEST_TENANT/routes/test-route" "$result" '"deleted":true'

# 13. Config
echo ""
echo "--- Config/Quota/Metadata ---"
result=$(curl -s "$BASE_URL/api/tenants/$TEST_TENANT/config" -H "Authorization: Bearer $TOKEN")
test_it "GET /api/tenants/$TEST_TENANT/config" "$result" '"config":'

result=$(curl -s -X PUT "$BASE_URL/api/tenants/$TEST_TENANT/config" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"max_retries":"3"}')
test_it "PUT /api/tenants/$TEST_TENANT/config" "$result" '"updated":true'

result=$(curl -s "$BASE_URL/api/tenants/$TEST_TENANT/quota" -H "Authorization: Bearer $TOKEN")
test_it "GET /api/tenants/$TEST_TENANT/quota" "$result" '"quota":'

result=$(curl -s -X PUT "$BASE_URL/api/tenants/$TEST_TENANT/quota" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"max_routes":"10"}')
test_it "PUT /api/tenants/$TEST_TENANT/quota" "$result" '"updated":true'

result=$(curl -s "$BASE_URL/api/tenants/$TEST_TENANT/metadata" -H "Authorization: Bearer $TOKEN")
test_it "GET /api/tenants/$TEST_TENANT/metadata" "$result" '"metadata":'

result=$(curl -s -X PUT "$BASE_URL/api/tenants/$TEST_TENANT/metadata" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"test":"value"}')
test_it "PUT /api/tenants/$TEST_TENANT/metadata" "$result" '"updated":true'

# 14. API Keys
echo ""
echo "--- API Keys ---"
result=$(curl -s -X POST "$BASE_URL/api/tenants/$TEST_TENANT/apikeys" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"name":"Test Key"}')
test_it "POST /api/tenants/$TEST_TENANT/apikeys (create)" "$result" '"created":true'
KEY_ID=$(echo "$result" | sed -n 's/.*"id":"\([^"]*\)".*/\1/p')

result=$(curl -s "$BASE_URL/api/tenants/$TEST_TENANT/apikeys" -H "Authorization: Bearer $TOKEN")
test_it "GET /api/tenants/$TEST_TENANT/apikeys" "$result" '"api_keys":'

if [ -n "$KEY_ID" ]; then
    result=$(curl -s -X DELETE "$BASE_URL/api/tenants/$TEST_TENANT/apikeys/$KEY_ID" -H "Authorization: Bearer $TOKEN")
    test_it "DELETE /api/tenants/$TEST_TENANT/apikeys/$KEY_ID" "$result" '"deleted":true'
fi

# 15. Audit
result=$(curl -s "$BASE_URL/api/tenants/$TEST_TENANT/audit" -H "Authorization: Bearer $TOKEN")
test_it "GET /api/tenants/$TEST_TENANT/audit" "$result" '"audit":'

# 16. Cleanup
echo ""
echo "--- Cleanup ---"
result=$(curl -s -X DELETE "$BASE_URL/api/domains/$TEST_DOMAIN" -H "Authorization: Bearer $TOKEN")
test_it "DELETE /api/domains/$TEST_DOMAIN" "$result" '"deleted":true'

result=$(curl -s -X DELETE "$BASE_URL/api/tenants/$TEST_TENANT" -H "Authorization: Bearer $TOKEN")
test_it "DELETE /api/tenants/$TEST_TENANT" "$result" '"deleted":true'

# 17. Logout
result=$(curl -s -X POST "$BASE_URL/api/auth/logout" -H "Authorization: Bearer $TOKEN")
test_it "POST /api/auth/logout" "$result" '"success":true'

# Summary
echo ""
echo "=== Summary ==="
echo "Passed: $PASS"
echo "Failed: $FAIL"
echo ""

if [ $FAIL -gt 0 ]; then
    exit 1
else
    echo "All tests passed!"
    exit 0
fi
