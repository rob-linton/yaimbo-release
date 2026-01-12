#!/usr/bin/env bash
#
# init-yaimbo.sh - Initialize Yaimbo (First-Time Setup)
#
# Usage:
#   ./init-yaimbo.sh --endpoint https://localhost --password MySecurePass123
#
# This script:
#   1. Waits for Yaimbo to be ready
#   2. Sets the super-admin password
#   3. Creates the default tenant
#   4. Seeds default configuration
#   5. Completes the setup wizard

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUITE_DIR="$(dirname "$SCRIPT_DIR")"
source "$SUITE_DIR/lib/common.sh"
source "$SUITE_DIR/lib/yaimbo-api.sh"

# ============================================================================
# Configuration
# ============================================================================

ENDPOINT=""
PASSWORD=""
TENANT_ID="default"
SKIP_TLS_VERIFY=false
TIMEOUT=60

# ============================================================================
# Argument Parsing
# ============================================================================

while [[ $# -gt 0 ]]; do
    case "$1" in
        --endpoint|-e)
            ENDPOINT="$2"
            shift 2
            ;;
        --password|-p)
            PASSWORD="$2"
            shift 2
            ;;
        --tenant|-t)
            TENANT_ID="$2"
            shift 2
            ;;
        --skip-tls-verify|-k)
            SKIP_TLS_VERIFY=true
            shift
            ;;
        --timeout)
            TIMEOUT="$2"
            shift 2
            ;;
        --help|-h)
            echo "Initialize Yaimbo (First-Time Setup)"
            echo ""
            echo "Usage: $0 --endpoint <url> --password <password>"
            echo ""
            echo "Options:"
            echo "  --endpoint, -e <url>    Yaimbo endpoint URL (required)"
            echo "  --password, -p <pass>   Super-admin password (required, min 12 chars)"
            echo "  --tenant, -t <id>       Default tenant ID (default: default)"
            echo "  --skip-tls-verify, -k   Skip TLS certificate verification"
            echo "  --timeout <seconds>     Timeout waiting for Yaimbo (default: 60)"
            echo ""
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            exit 1
            ;;
    esac
done

# ============================================================================
# Validation
# ============================================================================

if [[ -z "$ENDPOINT" ]]; then
    log_error "Endpoint URL is required"
    echo "Usage: $0 --endpoint <url> --password <password>"
    exit 1
fi

if [[ -z "$PASSWORD" ]]; then
    log_error "Password is required"
    echo "Usage: $0 --endpoint <url> --password <password>"
    exit 1
fi

if [[ ${#PASSWORD} -lt 12 ]]; then
    log_error "Password must be at least 12 characters"
    exit 1
fi

# Set curl options
CURL_OPTS="-s"
if [[ "$SKIP_TLS_VERIFY" == true ]]; then
    CURL_OPTS="$CURL_OPTS -k"
fi

print_header "Initializing Yaimbo"

log_info "Endpoint: $ENDPOINT"
log_info "Tenant ID: $TENANT_ID"
echo ""

# ============================================================================
# Wait for Yaimbo
# ============================================================================

print_section "Waiting for Yaimbo"

ELAPSED=0
while [[ $ELAPSED -lt $TIMEOUT ]]; do
    response=$(curl $CURL_OPTS --connect-timeout 5 --max-time 10 \
        "$ENDPOINT/_admin/api/status" 2>/dev/null || echo "")

    if [[ -n "$response" ]]; then
        status=$(echo "$response" | jq -r '.status // empty' 2>/dev/null)
        if [[ "$status" == "ok" ]]; then
            log_success "Yaimbo is ready"
            break
        fi
    fi

    sleep 2
    ELAPSED=$((ELAPSED + 2))
    echo -ne "\r  Waiting... ${ELAPSED}s"
done

if [[ $ELAPSED -ge $TIMEOUT ]]; then
    echo ""
    log_error "Timeout waiting for Yaimbo (${TIMEOUT}s)"
    exit 1
fi

echo ""

# ============================================================================
# Check Setup Status
# ============================================================================

print_section "Checking Setup Status"

setup_response=$(curl $CURL_OPTS \
    "$ENDPOINT/_admin/api/setup/status" 2>/dev/null || echo "")

if [[ -z "$setup_response" ]]; then
    log_error "Could not retrieve setup status"
    exit 1
fi

needs_setup=$(echo "$setup_response" | jq -r '.needs_setup // true' 2>/dev/null)
initialized=$(echo "$setup_response" | jq -r '.initialized // false' 2>/dev/null)
has_password=$(echo "$setup_response" | jq -r '.has_password // false' 2>/dev/null)

if [[ "$initialized" == "true" ]]; then
    log_success "Yaimbo is already initialized"
    echo ""
    log_info "To run tests, use:"
    echo "  $SUITE_DIR/run-tests.sh --endpoint $ENDPOINT"
    exit 0
fi

log_info "Setup needed: $needs_setup"
log_info "Has password: $has_password"
echo ""

# ============================================================================
# Set Password
# ============================================================================

if [[ "$has_password" != "true" ]]; then
    print_section "Setting Super-Admin Password"

    password_response=$(curl $CURL_OPTS -X POST \
        -H "Content-Type: application/json" \
        -d "{\"password\": \"$PASSWORD\"}" \
        "$ENDPOINT/_admin/api/setup/password" 2>/dev/null || echo "")

    if echo "$password_response" | jq -e '.success // false' &>/dev/null; then
        log_success "Password set successfully"
    else
        error_msg=$(echo "$password_response" | jq -r '.error // "Unknown error"' 2>/dev/null)
        log_error "Failed to set password: $error_msg"
        exit 1
    fi
else
    log_info "Password already set, skipping"
fi

# ============================================================================
# Create Default Tenant
# ============================================================================

print_section "Creating Default Tenant"

tenant_response=$(curl $CURL_OPTS -X POST \
    -H "Content-Type: application/json" \
    -d "{\"tenant_id\": \"$TENANT_ID\"}" \
    "$ENDPOINT/_admin/api/setup/tenant" 2>/dev/null || echo "")

if echo "$tenant_response" | jq -e '.success // .tenant_id' &>/dev/null; then
    log_success "Tenant '$TENANT_ID' created"
else
    error_msg=$(echo "$tenant_response" | jq -r '.error // "Unknown error"' 2>/dev/null)
    # Check if tenant already exists
    if [[ "$error_msg" == *"already exists"* ]]; then
        log_info "Tenant '$TENANT_ID' already exists"
    else
        log_warn "Tenant creation response: $error_msg"
    fi
fi

# ============================================================================
# Complete Setup
# ============================================================================

print_section "Completing Setup"

complete_response=$(curl $CURL_OPTS -X POST \
    "$ENDPOINT/_admin/api/setup/complete" 2>/dev/null || echo "")

if echo "$complete_response" | jq -e '.success // false' &>/dev/null; then
    log_success "Setup completed - defaults seeded"
else
    # May already be complete
    log_info "Setup completion response received"
fi

# ============================================================================
# Verify
# ============================================================================

print_section "Verifying Setup"

# Check status again
verify_response=$(curl $CURL_OPTS \
    "$ENDPOINT/_admin/api/setup/status" 2>/dev/null || echo "")

initialized=$(echo "$verify_response" | jq -r '.initialized // false' 2>/dev/null)

if [[ "$initialized" == "true" ]]; then
    log_success "Yaimbo is fully initialized!"
else
    log_warn "Setup may not be complete - check manually"
fi

# ============================================================================
# Summary
# ============================================================================

print_section "Setup Complete"

echo "Yaimbo has been initialized at: $ENDPOINT"
echo ""
echo "Admin credentials:"
echo "  Password: (the one you provided)"
echo ""
echo "Next steps:"
echo "  1. Configure test routes:"
echo "     $SUITE_DIR/setup/configure-test-routes.sh --endpoint $ENDPOINT --password <password>"
echo ""
echo "  2. Or run tests directly:"
echo "     $SUITE_DIR/run-tests.sh --endpoint $ENDPOINT"
