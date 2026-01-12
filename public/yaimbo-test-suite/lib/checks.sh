#!/usr/bin/env bash
#
# checks.sh - Dependency verification for Yaimbo Test Suite
#
# This file provides functions to check for required tools and verify
# connectivity to Yaimbo endpoints.

# Prevent multiple sourcing
[[ -n "$_YAIMBO_CHECKS_LOADED" ]] && return 0
_YAIMBO_CHECKS_LOADED=1

# Source common utilities
_CHECKS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$_CHECKS_DIR/common.sh"

# ============================================================================
# Tool Version Detection
# ============================================================================

# Get version of a tool (returns empty string if not found)
get_tool_version() {
    local tool="$1"

    case "$tool" in
        oha)
            oha --version 2>/dev/null | head -1 | awk '{print $2}'
            ;;
        wrk2)
            wrk2 --version 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+'
            ;;
        wrk)
            wrk --version 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+'
            ;;
        websocat)
            websocat --version 2>/dev/null | head -1 | awk '{print $2}'
            ;;
        go-ftw)
            go-ftw version 2>/dev/null | head -1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+'
            ;;
        jq)
            jq --version 2>/dev/null | sed 's/jq-//'
            ;;
        curl)
            curl --version 2>/dev/null | head -1 | awk '{print $2}'
            ;;
        docker)
            docker --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+'
            ;;
        git)
            git --version 2>/dev/null | awk '{print $3}'
            ;;
        *)
            echo ""
            ;;
    esac
}

# ============================================================================
# Individual Tool Checks
# ============================================================================

# Check if curl is available (required)
check_curl() {
    if command -v curl &>/dev/null; then
        return 0
    fi
    return 1
}

# Check if jq is available (required for reporting)
check_jq() {
    if command -v jq &>/dev/null; then
        return 0
    fi
    return 1
}

# Check if docker is available (required for setup helpers)
check_docker() {
    if command -v docker &>/dev/null; then
        # Also check if Docker daemon is running
        if docker info &>/dev/null; then
            return 0
        else
            log_warn "Docker is installed but daemon is not running"
            return 1
        fi
    fi
    return 1
}

# Check if git is available (required for CRS tests)
check_git() {
    if command -v git &>/dev/null; then
        return 0
    fi
    return 1
}

# Check for a load testing tool (oha preferred, wrk2, wrk as fallbacks)
# Sets LOAD_TEST_TOOL and LOAD_TEST_SUPPORTS_RATE
check_load_test_tool() {
    LOAD_TEST_TOOL=""
    LOAD_TEST_SUPPORTS_RATE=false

    if command -v oha &>/dev/null; then
        LOAD_TEST_TOOL="oha"
        LOAD_TEST_SUPPORTS_RATE=true
        return 0
    elif command -v wrk2 &>/dev/null; then
        LOAD_TEST_TOOL="wrk2"
        LOAD_TEST_SUPPORTS_RATE=true
        return 0
    elif command -v wrk &>/dev/null; then
        LOAD_TEST_TOOL="wrk"
        LOAD_TEST_SUPPORTS_RATE=false
        return 0
    fi

    return 1
}

# Check if websocat is available (required for WebSocket tests)
check_websocat() {
    if command -v websocat &>/dev/null; then
        return 0
    fi
    return 1
}

# Check if go-ftw is available (required for CRS tests)
check_go_ftw() {
    if command -v go-ftw &>/dev/null; then
        return 0
    fi
    return 1
}

# ============================================================================
# Comprehensive Dependency Check
# ============================================================================

# Check all required dependencies
# Returns 0 if all required deps are present, 1 otherwise
# Sets global variables for optional tools
check_all_dependencies() {
    local missing=0
    local optional_missing=0

    print_section "Checking Dependencies"

    # Required: curl
    if check_curl; then
        log_success "curl $(get_tool_version curl)"
    else
        log_error "curl - NOT FOUND (required)"
        missing=$((missing + 1))
    fi

    # Required: jq
    if check_jq; then
        log_success "jq $(get_tool_version jq)"
    else
        log_error "jq - NOT FOUND (required for reports)"
        missing=$((missing + 1))
    fi

    # Required: git
    if check_git; then
        log_success "git $(get_tool_version git)"
    else
        log_error "git - NOT FOUND (required for CRS tests)"
        missing=$((missing + 1))
    fi

    # Required: load testing tool
    if check_load_test_tool; then
        local rate_info=""
        if [[ "$LOAD_TEST_SUPPORTS_RATE" == true ]]; then
            rate_info=" (constant arrival rate)"
        else
            rate_info=" (open-loop only)"
        fi
        log_success "$LOAD_TEST_TOOL $(get_tool_version "$LOAD_TEST_TOOL")$rate_info"
    else
        log_error "Load testing tool - NOT FOUND"
        log_error "  Install one of: oha (preferred), wrk2, wrk"
        missing=$((missing + 1))
    fi

    # Required: websocat
    if check_websocat; then
        log_success "websocat $(get_tool_version websocat)"
    else
        log_error "websocat - NOT FOUND (required for WebSocket tests)"
        missing=$((missing + 1))
    fi

    # Required: go-ftw
    if check_go_ftw; then
        log_success "go-ftw $(get_tool_version go-ftw)"
    else
        log_error "go-ftw - NOT FOUND (required for CRS tests)"
        missing=$((missing + 1))
    fi

    # Optional: docker (for setup helpers)
    if check_docker; then
        log_success "docker $(get_tool_version docker)"
    else
        log_warn "docker - NOT FOUND (optional, needed for setup helpers)"
        optional_missing=$((optional_missing + 1))
    fi

    echo ""

    if [[ $missing -gt 0 ]]; then
        log_error "$missing required dependencies missing"
        log_info "Run './install.sh --install' to install missing dependencies"
        return 1
    fi

    if [[ $optional_missing -gt 0 ]]; then
        log_warn "$optional_missing optional dependencies missing"
    fi

    log_success "All required dependencies available"
    return 0
}

# Quick check for minimum dependencies (curl only)
check_minimum_dependencies() {
    if ! check_curl; then
        log_error "curl is required but not found"
        return 1
    fi
    return 0
}

# ============================================================================
# Connectivity Checks
# ============================================================================

# Check if an endpoint is reachable
# Usage: check_endpoint "https://example.com" [timeout_seconds]
check_endpoint() {
    local url="$1"
    local timeout="${2:-10}"
    local http_code

    http_code=$(curl -s -o /dev/null -w "%{http_code}" \
        --connect-timeout "$timeout" \
        --max-time "$timeout" \
        "$url" 2>/dev/null || echo "000")

    if [[ "$http_code" == "000" ]]; then
        return 1  # Connection failed
    fi

    # Any HTTP response (even 4xx/5xx) means the server is reachable
    return 0
}

# Check Yaimbo proxy health endpoint
# Usage: check_yaimbo_proxy "https://proxy.example.com"
check_yaimbo_proxy() {
    local endpoint="$1"
    local timeout="${2:-10}"
    local response http_code

    # Try the health endpoint (on default backend)
    response=$(curl -s --connect-timeout "$timeout" --max-time "$timeout" \
        -w "\n%{http_code}" \
        "$endpoint/health" 2>/dev/null)

    http_code=$(echo "$response" | tail -1)

    if [[ "$http_code" == "000" ]]; then
        log_error "Cannot connect to $endpoint"
        return 1
    fi

    if [[ "$http_code" == "200" ]]; then
        log_success "Proxy is healthy at $endpoint"
        return 0
    fi

    log_warn "Proxy returned HTTP $http_code (expected 200)"
    return 0  # Still reachable
}

# Check Yaimbo admin API
# Usage: check_yaimbo_admin "https://proxy.example.com"
check_yaimbo_admin() {
    local endpoint="$1"
    local timeout="${2:-10}"
    local response http_code

    # Try the status endpoint
    response=$(curl -s --connect-timeout "$timeout" --max-time "$timeout" \
        -w "\n%{http_code}" \
        "$endpoint/_admin/api/status" 2>/dev/null)

    http_code=$(echo "$response" | tail -1)

    if [[ "$http_code" == "000" ]]; then
        log_warn "Cannot connect to admin API at $endpoint/_admin"
        return 1
    fi

    if [[ "$http_code" == "200" ]]; then
        local status version
        status=$(echo "$response" | head -1 | jq -r '.status // empty' 2>/dev/null)
        version=$(echo "$response" | head -1 | jq -r '.version // empty' 2>/dev/null)

        if [[ "$status" == "ok" ]]; then
            log_success "Admin API available (version: ${version:-unknown})"
            return 0
        fi
    fi

    log_warn "Admin API returned HTTP $http_code"
    return 0  # Still reachable
}

# Check test backends are responding
# Usage: check_test_backends "https://proxy.example.com"
check_test_backends() {
    local endpoint="$1"
    local timeout="${2:-10}"
    local response http_code

    # Try the ping endpoint which goes to test backends
    response=$(curl -s --connect-timeout "$timeout" --max-time "$timeout" \
        -w "\n%{http_code}" \
        "$endpoint/ping" 2>/dev/null)

    http_code=$(echo "$response" | tail -1)

    if [[ "$http_code" == "200" ]]; then
        local body
        body=$(echo "$response" | head -1)
        if [[ "$body" == *"pong from"* ]]; then
            log_success "Test backends responding"
            return 0
        fi
    fi

    log_warn "Test backends may not be configured (HTTP $http_code)"
    return 1
}

# Comprehensive Yaimbo connectivity check
# Usage: check_yaimbo_connectivity "https://proxy.example.com"
check_yaimbo_connectivity() {
    local endpoint="$1"
    local status=0

    print_section "Checking Yaimbo Connectivity"
    log_info "Endpoint: $endpoint"
    echo ""

    if ! check_yaimbo_proxy "$endpoint"; then
        status=1
    fi

    if ! check_yaimbo_admin "$endpoint"; then
        # Admin API not required for basic tests
        log_warn "Admin API not available - some features may be limited"
    fi

    if ! check_test_backends "$endpoint"; then
        # Test backends not required but recommended
        log_warn "Test backends not responding - load tests may fail"
    fi

    echo ""
    return $status
}

# ============================================================================
# WebSocket Connectivity Check
# ============================================================================

# Check WebSocket connectivity
# Usage: check_websocket "wss://proxy.example.com"
check_websocket() {
    local ws_url="$1"
    local timeout="${2:-5}"

    if ! check_websocat; then
        log_warn "websocat not available - skipping WebSocket check"
        return 1
    fi

    local response
    response=$(echo "ping" | timeout "$timeout" websocat -n1 "$ws_url/ws" 2>/dev/null || echo "TIMEOUT")

    if [[ "$response" == *"echo from"* ]] || [[ "$response" == *"pong"* ]]; then
        log_success "WebSocket connectivity OK"
        return 0
    elif [[ "$response" == "TIMEOUT" ]]; then
        log_warn "WebSocket connection timed out"
        return 1
    else
        log_warn "WebSocket test returned: $response"
        return 1
    fi
}

# ============================================================================
# Export Tool Information
# ============================================================================

# Export information about available tools for other scripts
export_tool_info() {
    check_load_test_tool

    export YAIMBO_LOAD_TOOL="${LOAD_TEST_TOOL:-}"
    export YAIMBO_LOAD_RATE_SUPPORT="${LOAD_TEST_SUPPORTS_RATE:-false}"
    export YAIMBO_HAS_JQ=$(check_jq && echo "true" || echo "false")
    export YAIMBO_HAS_WEBSOCAT=$(check_websocat && echo "true" || echo "false")
    export YAIMBO_HAS_GO_FTW=$(check_go_ftw && echo "true" || echo "false")
    export YAIMBO_HAS_DOCKER=$(check_docker && echo "true" || echo "false")
}
