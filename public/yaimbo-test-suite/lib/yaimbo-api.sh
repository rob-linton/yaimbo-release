#!/usr/bin/env bash
#
# yaimbo-api.sh - Yaimbo Admin API helpers for Test Suite
#
# This file provides functions to interact with the Yaimbo admin API
# for configuration and metrics retrieval.

# Prevent multiple sourcing
[[ -n "$_YAIMBO_API_LOADED" ]] && return 0
_YAIMBO_API_LOADED=1

# Source common utilities
_API_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$_API_DIR/common.sh"

# ============================================================================
# API Configuration
# ============================================================================

# Global variables for API state
YAIMBO_API_TOKEN=""
YAIMBO_API_ENDPOINT=""

# Set the API endpoint
# Usage: yaimbo_set_endpoint "https://proxy.example.com"
yaimbo_set_endpoint() {
    YAIMBO_API_ENDPOINT="$1"
}

# ============================================================================
# Authentication
# ============================================================================

# Login to Yaimbo admin API
# Usage: yaimbo_login "password"
# Returns: 0 on success, 1 on failure
# Sets YAIMBO_API_TOKEN on success
yaimbo_login() {
    local password="$1"
    local response http_code body

    if [[ -z "$YAIMBO_API_ENDPOINT" ]]; then
        log_error "API endpoint not set. Call yaimbo_set_endpoint first."
        return 1
    fi

    response=$(curl -s -X POST \
        -H "Content-Type: application/json" \
        -d "{\"password\": \"$password\"}" \
        -w "\n%{http_code}" \
        "$YAIMBO_API_ENDPOINT/_admin/api/auth/login" 2>/dev/null)

    http_code=$(echo "$response" | tail -1)
    body=$(echo "$response" | head -n -1)

    if [[ "$http_code" == "200" ]]; then
        YAIMBO_API_TOKEN=$(echo "$body" | jq -r '.token // empty' 2>/dev/null)
        if [[ -n "$YAIMBO_API_TOKEN" ]]; then
            log_debug "Successfully logged in to Yaimbo API"
            return 0
        fi
    fi

    log_error "Login failed (HTTP $http_code)"
    return 1
}

# Logout from Yaimbo admin API
yaimbo_logout() {
    if [[ -z "$YAIMBO_API_TOKEN" ]]; then
        return 0
    fi

    curl -s -X POST \
        -H "Authorization: Bearer $YAIMBO_API_TOKEN" \
        "$YAIMBO_API_ENDPOINT/_admin/api/auth/logout" &>/dev/null || true

    YAIMBO_API_TOKEN=""
}

# ============================================================================
# API Requests
# ============================================================================

# Make an authenticated GET request
# Usage: yaimbo_get "/api/tenants"
yaimbo_get() {
    local path="$1"
    local full_url="$YAIMBO_API_ENDPOINT/_admin$path"

    curl -s \
        -H "Authorization: Bearer $YAIMBO_API_TOKEN" \
        -H "Accept: application/json" \
        "$full_url" 2>/dev/null
}

# Make an authenticated POST request
# Usage: yaimbo_post "/api/path" '{"key": "value"}'
yaimbo_post() {
    local path="$1"
    local data="$2"
    local full_url="$YAIMBO_API_ENDPOINT/_admin$path"

    curl -s -X POST \
        -H "Authorization: Bearer $YAIMBO_API_TOKEN" \
        -H "Content-Type: application/json" \
        -H "Accept: application/json" \
        -d "$data" \
        "$full_url" 2>/dev/null
}

# Make an authenticated PUT request
# Usage: yaimbo_put "/api/path" '{"key": "value"}'
yaimbo_put() {
    local path="$1"
    local data="$2"
    local full_url="$YAIMBO_API_ENDPOINT/_admin$path"

    curl -s -X PUT \
        -H "Authorization: Bearer $YAIMBO_API_TOKEN" \
        -H "Content-Type: application/json" \
        -H "Accept: application/json" \
        -d "$data" \
        "$full_url" 2>/dev/null
}

# ============================================================================
# Status & Health
# ============================================================================

# Get API status (no auth required)
# Usage: yaimbo_get_status
yaimbo_get_status() {
    curl -s "$YAIMBO_API_ENDPOINT/_admin/api/status" 2>/dev/null
}

# Check if API is ready
# Usage: yaimbo_is_ready
yaimbo_is_ready() {
    local status
    status=$(yaimbo_get_status | jq -r '.status // empty' 2>/dev/null)
    [[ "$status" == "ok" ]]
}

# Check if setup is needed
# Usage: yaimbo_needs_setup
yaimbo_needs_setup() {
    local response
    response=$(curl -s "$YAIMBO_API_ENDPOINT/_admin/api/setup/status" 2>/dev/null)
    local needs_setup
    needs_setup=$(echo "$response" | jq -r '.needs_setup // true' 2>/dev/null)
    [[ "$needs_setup" == "true" ]]
}

# ============================================================================
# Tenant Operations
# ============================================================================

# List all tenants
yaimbo_list_tenants() {
    yaimbo_get "/api/tenants"
}

# Get default tenant ID
yaimbo_get_default_tenant() {
    echo "default"
}

# ============================================================================
# Metrics
# ============================================================================

# Get global metrics
yaimbo_get_global_metrics() {
    yaimbo_get "/api/metrics/global"
}

# Get tenant metrics summary
# Usage: yaimbo_get_tenant_metrics "tenant_id"
yaimbo_get_tenant_metrics() {
    local tenant_id="${1:-default}"
    yaimbo_get "/api/tenants/$tenant_id/metrics/summary"
}

# Get recent errors
# Usage: yaimbo_get_recent_errors "tenant_id"
yaimbo_get_recent_errors() {
    local tenant_id="${1:-default}"
    yaimbo_get "/api/tenants/$tenant_id/metrics/errors"
}

# ============================================================================
# CRS / WAF Configuration
# ============================================================================

# Get CRS configuration for a tenant
# Usage: yaimbo_get_crs_config "tenant_id"
yaimbo_get_crs_config() {
    local tenant_id="${1:-default}"
    yaimbo_get "/api/tenants/$tenant_id/crs"
}

# Enable CRS for a tenant
# Usage: yaimbo_enable_crs "tenant_id" "mode" "paranoia_level"
yaimbo_enable_crs() {
    local tenant_id="${1:-default}"
    local mode="${2:-block}"
    local paranoia="${3:-1}"

    yaimbo_put "/api/tenants/$tenant_id/crs" \
        "{\"mode\": \"$mode\", \"paranoia_level\": $paranoia, \"performance_tier\": \"comprehensive\"}"
}

# Get CRS status
yaimbo_get_crs_status() {
    yaimbo_get "/api/crs/status"
}

# ============================================================================
# Bot Protection Configuration
# ============================================================================

# Get bot protection config for a tenant
# Usage: yaimbo_get_bot_config "tenant_id"
yaimbo_get_bot_config() {
    local tenant_id="${1:-default}"
    yaimbo_get "/api/tenants/$tenant_id/bot-protection"
}

# Enable bot protection category
# Usage: yaimbo_enable_bot_category "tenant_id" "category_id"
yaimbo_enable_bot_category() {
    local tenant_id="${1:-default}"
    local category="$2"

    yaimbo_put "/api/tenants/$tenant_id/bot-protection/categories/$category" \
        '{"enabled": true}'
}

# ============================================================================
# DoS Protection Configuration
# ============================================================================

# Get DoS config for a tenant
# Usage: yaimbo_get_dos_config "tenant_id"
yaimbo_get_dos_config() {
    local tenant_id="${1:-default}"
    yaimbo_get "/api/tenants/$tenant_id/dos"
}

# Enable DoS protection
# Usage: yaimbo_enable_dos "tenant_id" "mode"
yaimbo_enable_dos() {
    local tenant_id="${1:-default}"
    local mode="${2:-throttle}"

    yaimbo_put "/api/tenants/$tenant_id/dos" \
        "{\"mode\": \"$mode\"}"
}

# ============================================================================
# Setup Operations (No Auth Required)
# ============================================================================

# Set super-admin password during initial setup
# Usage: yaimbo_setup_password "password"
yaimbo_setup_password() {
    local password="$1"

    curl -s -X POST \
        -H "Content-Type: application/json" \
        -d "{\"password\": \"$password\"}" \
        "$YAIMBO_API_ENDPOINT/_admin/api/setup/password" 2>/dev/null
}

# Create default tenant during setup
# Usage: yaimbo_setup_tenant "tenant_id"
yaimbo_setup_tenant() {
    local tenant_id="${1:-default}"

    curl -s -X POST \
        -H "Content-Type: application/json" \
        -d "{\"tenant_id\": \"$tenant_id\"}" \
        "$YAIMBO_API_ENDPOINT/_admin/api/setup/tenant" 2>/dev/null
}

# Complete setup (seeds defaults)
yaimbo_setup_complete() {
    curl -s -X POST \
        "$YAIMBO_API_ENDPOINT/_admin/api/setup/complete" 2>/dev/null
}

# Check DNS for a domain
# Usage: yaimbo_check_dns "example.com"
yaimbo_check_dns() {
    local domain="$1"

    curl -s -X POST \
        -H "Content-Type: application/json" \
        -d "{\"domain\": \"$domain\"}" \
        "$YAIMBO_API_ENDPOINT/_admin/api/setup/dns-check" 2>/dev/null
}

# ============================================================================
# Utility Functions
# ============================================================================

# Wait for Yaimbo to be ready
# Usage: yaimbo_wait_ready [timeout_seconds]
yaimbo_wait_ready() {
    local timeout="${1:-60}"
    local elapsed=0

    log_info "Waiting for Yaimbo to be ready..."

    while [[ $elapsed -lt $timeout ]]; do
        if yaimbo_is_ready; then
            log_success "Yaimbo is ready"
            return 0
        fi
        sleep 2
        elapsed=$((elapsed + 2))
        echo -ne "\r  Waiting... ${elapsed}s"
    done

    echo ""
    log_error "Timeout waiting for Yaimbo (${timeout}s)"
    return 1
}

# Get version from status
yaimbo_get_version() {
    yaimbo_get_status | jq -r '.version // "unknown"' 2>/dev/null
}
