#!/usr/bin/env bash
#
# configure-test-routes.sh - Configure Yaimbo for Testing
#
# Usage:
#   ./configure-test-routes.sh --endpoint https://localhost --password MySecurePass123
#
# This script:
#   1. Logs in to the admin API
#   2. Enables CRS/WAF with comprehensive tier
#   3. Enables bot protection
#   4. Verifies test backends are responding
#   5. Verifies configuration is applied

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
ENABLE_CRS=true
ENABLE_BOT=true
ENABLE_DOS=false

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
        --no-crs)
            ENABLE_CRS=false
            shift
            ;;
        --no-bot)
            ENABLE_BOT=false
            shift
            ;;
        --enable-dos)
            ENABLE_DOS=true
            shift
            ;;
        --help|-h)
            echo "Configure Yaimbo for Testing"
            echo ""
            echo "Usage: $0 --endpoint <url> --password <password>"
            echo ""
            echo "Options:"
            echo "  --endpoint, -e <url>    Yaimbo endpoint URL (required)"
            echo "  --password, -p <pass>   Super-admin password (required)"
            echo "  --tenant, -t <id>       Tenant to configure (default: default)"
            echo "  --skip-tls-verify, -k   Skip TLS certificate verification"
            echo "  --no-crs                Don't enable CRS/WAF"
            echo "  --no-bot                Don't enable bot protection"
            echo "  --enable-dos            Enable DoS protection"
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

# Set up curl options for TLS
if [[ "$SKIP_TLS_VERIFY" == true ]]; then
    export CURL_OPTS="-k"
fi

print_header "Configuring Yaimbo for Testing"

log_info "Endpoint: $ENDPOINT"
log_info "Tenant: $TENANT_ID"
echo ""

# Set API endpoint
yaimbo_set_endpoint "$ENDPOINT"

# ============================================================================
# Login
# ============================================================================

print_section "Authenticating"

if yaimbo_login "$PASSWORD"; then
    log_success "Logged in successfully"
else
    log_error "Login failed"
    exit 1
fi

# Ensure we logout on exit
trap yaimbo_logout EXIT

# ============================================================================
# Check Test Backends
# ============================================================================

print_section "Checking Test Backends"

# Check health endpoint
health_response=$(curl -s --max-time 10 "$ENDPOINT/health" 2>/dev/null || echo "")
if [[ -n "$health_response" ]]; then
    server=$(echo "$health_response" | jq -r '.server // empty' 2>/dev/null)
    if [[ -n "$server" ]]; then
        log_success "Test backend responding: $server"
    else
        log_success "Health endpoint responding"
    fi
else
    log_warn "Health endpoint not responding - test backends may not be configured"
fi

# Check ping endpoint
ping_response=$(curl -s --max-time 10 "$ENDPOINT/ping" 2>/dev/null || echo "")
if [[ "$ping_response" == *"pong from"* ]]; then
    log_success "Ping endpoint responding"
else
    log_warn "Ping endpoint not responding as expected"
fi

# ============================================================================
# Configure CRS/WAF
# ============================================================================

if [[ "$ENABLE_CRS" == true ]]; then
    print_section "Configuring CRS/WAF"

    # Check CRS status first
    crs_status=$(yaimbo_get_crs_status)
    status=$(echo "$crs_status" | jq -r '.status // "unknown"' 2>/dev/null)

    if [[ "$status" != "ready" ]]; then
        log_warn "CRS rules not loaded (status: $status)"
        log_info "CRS tests may fail. Load rules via the admin dashboard."
    else
        rule_count=$(echo "$crs_status" | jq -r '.rule_count // 0' 2>/dev/null)
        log_info "CRS rules available: $rule_count"
    fi

    # Enable CRS for tenant
    log_info "Enabling CRS for tenant '$TENANT_ID'..."

    crs_config=$(yaimbo_put "/api/tenants/$TENANT_ID/crs" \
        '{"mode": "block", "paranoia_level": 1, "performance_tier": "comprehensive"}')

    if echo "$crs_config" | jq -e '.mode' &>/dev/null; then
        mode=$(echo "$crs_config" | jq -r '.mode' 2>/dev/null)
        log_success "CRS enabled (mode: $mode)"
    else
        log_warn "CRS configuration response unclear"
    fi
fi

# ============================================================================
# Configure Bot Protection
# ============================================================================

if [[ "$ENABLE_BOT" == true ]]; then
    print_section "Configuring Bot Protection"

    log_info "Bot protection uses signature-based detection"
    log_info "Signatures are loaded during Yaimbo initialization"

    # Get current bot protection status
    bot_config=$(yaimbo_get_bot_config "$TENANT_ID")

    if echo "$bot_config" | jq -e '.categories' &>/dev/null; then
        category_count=$(echo "$bot_config" | jq '.categories | length' 2>/dev/null)
        log_success "Bot protection configured ($category_count categories)"
    else
        log_info "Bot protection configuration retrieved"
    fi
fi

# ============================================================================
# Configure DoS Protection
# ============================================================================

if [[ "$ENABLE_DOS" == true ]]; then
    print_section "Configuring DoS Protection"

    dos_config=$(yaimbo_put "/api/tenants/$TENANT_ID/dos" \
        '{"mode": "throttle", "ip_burst_limit": 100, "ip_sustained_limit": 1000}')

    if echo "$dos_config" | jq -e '.mode' &>/dev/null; then
        mode=$(echo "$dos_config" | jq -r '.mode' 2>/dev/null)
        log_success "DoS protection enabled (mode: $mode)"
    else
        log_warn "DoS protection configuration response unclear"
    fi
fi

# ============================================================================
# Verify Configuration
# ============================================================================

print_section "Verifying Configuration"

# Get tenant details
tenant_info=$(yaimbo_get "/api/tenants/$TENANT_ID")

if echo "$tenant_info" | jq -e '.id // .tenant_id' &>/dev/null; then
    enabled=$(echo "$tenant_info" | jq -r '.enabled // true' 2>/dev/null)
    status=$(echo "$tenant_info" | jq -r '.status // "unknown"' 2>/dev/null)

    log_info "Tenant: $TENANT_ID"
    log_info "  Enabled: $enabled"
    log_info "  Status: $status"
else
    log_warn "Could not retrieve tenant details"
fi

# ============================================================================
# Summary
# ============================================================================

print_section "Configuration Complete"

echo "Yaimbo has been configured for testing:"
echo ""
echo "  Endpoint: $ENDPOINT"
echo "  Tenant: $TENANT_ID"
echo "  CRS/WAF: $(if [[ "$ENABLE_CRS" == true ]]; then echo "enabled"; else echo "disabled"; fi)"
echo "  Bot Protection: $(if [[ "$ENABLE_BOT" == true ]]; then echo "enabled"; else echo "disabled"; fi)"
echo "  DoS Protection: $(if [[ "$ENABLE_DOS" == true ]]; then echo "enabled"; else echo "disabled"; fi)"
echo ""
echo "Run the test suite:"
echo "  $SUITE_DIR/run-tests.sh --endpoint $ENDPOINT"
