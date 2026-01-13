#!/usr/bin/env bash
#
# run-tests.sh - Yaimbo Test Suite Orchestrator
#
# Main entry point for running the complete test suite against a Yaimbo installation.
#
# Usage:
#   ./run-tests.sh --endpoint <url> [options]
#
# Examples:
#   ./run-tests.sh --endpoint http://localhost:8080
#   ./run-tests.sh --endpoint http://localhost:8080 --quick
#   ./run-tests.sh --endpoint https://proxy.example.com --tests load,crs

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/common.sh"
source "$SCRIPT_DIR/lib/checks.sh"
source "$SCRIPT_DIR/lib/reporter.sh"

# Find bash 4+ for running sub-scripts (macOS ships with bash 3.x)
find_bash4() {
    local bash_path
    for bash_path in /usr/local/bin/bash /opt/homebrew/bin/bash /bin/bash; do
        if [[ -x "$bash_path" ]]; then
            local version=$("$bash_path" -c 'echo ${BASH_VERSION%%.*}' 2>/dev/null)
            if [[ "$version" -ge 4 ]]; then
                echo "$bash_path"
                return 0
            fi
        fi
    done
    echo "bash"  # Fallback to PATH
}
BASH4=$(find_bash4)

# ============================================================================
# Configuration
# ============================================================================

ENDPOINT=""
HOST=""
OUTPUT_DIR=""
TESTS="all"
DURATION=60
REPORT_FORMAT="all"
QUICK_MODE=false
SKIP_TLS_VERIFY=false
PASSWORD=""

# Available test suites
ALL_TESTS="load,crs,websocket,bot,connection"

# ============================================================================
# Argument Parsing
# ============================================================================

while [[ $# -gt 0 ]]; do
    case "$1" in
        --endpoint|-e)
            ENDPOINT="$2"
            shift 2
            ;;
        --host)
            HOST="$2"
            shift 2
            ;;
        --output|-o)
            OUTPUT_DIR="$2"
            shift 2
            ;;
        --tests|-t)
            TESTS="$2"
            shift 2
            ;;
        --duration|-d)
            DURATION="$2"
            shift 2
            ;;
        --report|-r)
            REPORT_FORMAT="$2"
            shift 2
            ;;
        --quick|-q)
            QUICK_MODE=true
            shift
            ;;
        --skip-tls-verify|-k)
            SKIP_TLS_VERIFY=true
            shift
            ;;
        --password|-p)
            PASSWORD="$2"
            shift 2
            ;;
        --help|-h)
            echo "Yaimbo Test Suite"
            echo ""
            echo "Usage: $0 --endpoint <url> [options]"
            echo ""
            echo "Required:"
            echo "  --endpoint, -e <url>    Yaimbo endpoint to test"
            echo ""
            echo "Options:"
            echo "  --host <host>           Host header override"
            echo "  --output, -o <dir>      Output directory (default: ./results)"
            echo "  --tests, -t <tests>     Comma-separated test suites (default: all)"
            echo "                          Options: load,crs,websocket,bot,connection"
            echo "  --duration, -d <sec>    Test duration per suite (default: 60)"
            echo "  --report, -r <format>   Report format: text,json,html,all (default: all)"
            echo "  --quick, -q             Run quick tests (reduced duration/scope)"
            echo "  --skip-tls-verify, -k   Skip TLS certificate verification"
            echo "  --password, -p <pass>   Admin password (for metrics/status)"
            echo ""
            echo "Test Suites:"
            echo "  load       - Load testing (RPS, latency, throughput)"
            echo "  crs        - OWASP CRS/WAF testing (4,100+ tests)"
            echo "  websocket  - WebSocket connection scaling"
            echo "  bot        - Bot detection testing"
            echo "  connection - Connection scaling tests"
            echo ""
            echo "Examples:"
            echo "  $0 --endpoint http://localhost:8080"
            echo "  $0 --endpoint http://localhost:8080 --quick"
            echo "  $0 --endpoint https://proxy.example.com --tests load,crs"
            echo ""
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            echo "Use --help for usage information"
            exit 1
            ;;
    esac
done

# ============================================================================
# Validation
# ============================================================================

# Endpoint is required
if [[ -z "$ENDPOINT" ]]; then
    log_error "Endpoint is required"
    echo ""
    echo "Usage: $0 --endpoint <url>"
    echo "       $0 --help"
    exit 2
fi

# Set defaults
if [[ -z "$HOST" ]]; then
    HOST=$(url_host "$ENDPOINT")
fi

if [[ -z "$OUTPUT_DIR" ]]; then
    OUTPUT_DIR="$SCRIPT_DIR/results/$(date +%Y%m%d_%H%M%S)"
fi
mkdir -p "$OUTPUT_DIR"

# Quick mode adjustments
if [[ "$QUICK_MODE" == true ]]; then
    DURATION=30
    log_info "Quick mode enabled: reduced duration and scope"
fi

# Expand "all" to full test list
if [[ "$TESTS" == "all" ]]; then
    TESTS="$ALL_TESTS"
fi

# Build common options
COMMON_OPTS="--host $HOST"
if [[ "$SKIP_TLS_VERIFY" == true ]]; then
    COMMON_OPTS="$COMMON_OPTS --skip-tls-verify"
fi

# ============================================================================
# Header
# ============================================================================

clear 2>/dev/null || true

echo ""
echo "  ╦ ╦╔═╗╦╔╦╗╔╗ ╔═╗  ╔╦╗╔═╗╔═╗╔╦╗  ╔═╗╦ ╦╦╔╦╗╔═╗"
echo "  ╚╦╝╠═╣║║║║╠╩╗║ ║   ║ ║╣ ╚═╗ ║   ╚═╗║ ║║ ║ ║╣ "
echo "   ╩ ╩ ╩╩╩ ╩╚═╝╚═╝   ╩ ╚═╝╚═╝ ╩   ╚═╝╚═╝╩ ╩ ╚═╝"
echo ""

print_header "Test Suite Configuration"

log_info "Endpoint:    $ENDPOINT"
log_info "Host:        $HOST"
log_info "Tests:       $TESTS"
log_info "Duration:    ${DURATION}s per test"
log_info "Output:      $OUTPUT_DIR"
log_info "Quick mode:  $QUICK_MODE"
echo ""

# ============================================================================
# Dependency Check
# ============================================================================

print_section "Checking Dependencies"

MISSING_DEPS=false

# Check required tools
if ! command -v curl &>/dev/null; then
    log_error "curl is required but not found"
    MISSING_DEPS=true
else
    log_success "curl: $(curl --version | head -1)"
fi

if ! command -v jq &>/dev/null; then
    log_warn "jq not found (reports may be limited)"
else
    log_success "jq: $(jq --version)"
fi

# Check test-specific tools
IFS=',' read -ra TEST_ARRAY <<< "$TESTS"

for test in "${TEST_ARRAY[@]}"; do
    case "$test" in
        load|connection)
            if check_load_test_tool; then
                log_success "Load testing: $LOAD_TEST_TOOL available"
            else
                log_error "No load testing tool found (oha/wrk2/wrk)"
                MISSING_DEPS=true
            fi
            ;;
        crs)
            if command -v go-ftw &>/dev/null; then
                log_success "CRS testing: go-ftw available"
            else
                log_error "go-ftw required for CRS tests"
                echo "  Install: go install github.com/coreruleset/go-ftw@latest"
                MISSING_DEPS=true
            fi
            ;;
        websocket)
            if command -v websocat &>/dev/null; then
                log_success "WebSocket testing: websocat available"
            else
                log_error "websocat required for WebSocket tests"
                echo "  Install: brew install websocat  # macOS"
                echo "           cargo install websocat  # Linux"
                MISSING_DEPS=true
            fi
            ;;
    esac
done

if [[ "$MISSING_DEPS" == true ]]; then
    echo ""
    log_error "Missing dependencies. Run: ./install.sh --install"
    exit 3
fi

echo ""

# ============================================================================
# Connectivity Check
# ============================================================================

print_section "Verifying Endpoint Connectivity"

CURL_OPTS=""
if [[ "$SKIP_TLS_VERIFY" == true ]]; then
    CURL_OPTS="-k"
fi

HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" \
    $CURL_OPTS \
    --connect-timeout 10 \
    -H "Host: $HOST" \
    "$ENDPOINT/health" 2>/dev/null || echo "000")

if [[ "$HTTP_CODE" == "000" ]]; then
    log_error "Cannot connect to $ENDPOINT"
    echo ""
    echo "Check that:"
    echo "  1. The endpoint URL is correct"
    echo "  2. Yaimbo is running"
    echo "  3. Network connectivity is available"
    exit 4
elif [[ "$HTTP_CODE" == "200" ]]; then
    log_success "Endpoint reachable (HTTP $HTTP_CODE)"
else
    log_warn "Endpoint returned HTTP $HTTP_CODE (may be OK if WAF active)"
fi

echo ""

# ============================================================================
# Initialize Reporter
# ============================================================================

init_report "$OUTPUT_DIR" "$ENDPOINT"

# ============================================================================
# Run Test Suites
# ============================================================================

OVERALL_EXIT=0

for test in "${TEST_ARRAY[@]}"; do
    test=$(echo "$test" | tr -d ' ')  # Trim whitespace

    case "$test" in
        load)
            print_header "Load Testing"

            LOAD_OPTS="--endpoint $ENDPOINT $COMMON_OPTS --output $OUTPUT_DIR/load"

            if [[ "$QUICK_MODE" == true ]]; then
                # Quick mode: run maxrps discovery with shorter iterations (5s per test)
                LOAD_OPTS="$LOAD_OPTS --mode maxrps --high 100000 --duration 5"
            else
                # Full mode: maxrps discovery with longer iterations for accuracy
                LOAD_OPTS="$LOAD_OPTS --mode maxrps --high 100000 --duration 10"
            fi

            if "$BASH4" "$SCRIPT_DIR/tests/load/run.sh" $LOAD_OPTS; then
                add_test_result "load" "PASS" "$OUTPUT_DIR/load/maxrps_"*.json 2>/dev/null || add_test_result "load" "PASS" "$OUTPUT_DIR/load/load_single_"*.json 2>/dev/null || true
            else
                add_test_result "load" "FAIL" ""
                OVERALL_EXIT=1
            fi
            ;;

        crs)
            print_header "OWASP CRS Testing"

            CRS_OPTS="--endpoint $ENDPOINT $COMMON_OPTS --output $OUTPUT_DIR/crs"

            if [[ "$QUICK_MODE" == true ]]; then
                # In quick mode, run a subset category
                CRS_OPTS="$CRS_OPTS --category REQUEST-942-APPLICATION-ATTACK-SQLI"
                log_info "Quick mode: testing SQLi category only"
            fi

            if "$BASH4" "$SCRIPT_DIR/tests/crs/run.sh" $CRS_OPTS; then
                # Use raw results file (has .run, .success[], .failed[]) not summary
                RESULTS_FILE=$(ls -t "$OUTPUT_DIR/crs/crs_results_"*.json 2>/dev/null | head -1)
                add_test_result "crs" "PASS" "$RESULTS_FILE"
            else
                RESULTS_FILE=$(ls -t "$OUTPUT_DIR/crs/crs_results_"*.json 2>/dev/null | head -1)
                add_test_result "crs" "FAIL" "$RESULTS_FILE"
                OVERALL_EXIT=1
            fi
            ;;

        websocket)
            print_header "WebSocket Testing"

            WS_OPTS="--endpoint $ENDPOINT $COMMON_OPTS --output $OUTPUT_DIR/websocket --duration $DURATION"

            if [[ "$QUICK_MODE" == true ]]; then
                WS_OPTS="$WS_OPTS --max-connections 100"
            else
                WS_OPTS="$WS_OPTS --max-connections 500"
            fi

            set +e
            "$BASH4" "$SCRIPT_DIR/tests/websocket/run.sh" $WS_OPTS
            WS_EXIT=$?
            set -e

            if [[ $WS_EXIT -eq 0 ]]; then
                SUMMARY_FILE=$(ls -t "$OUTPUT_DIR/websocket/websocket_summary_"*.json 2>/dev/null | head -1)
                add_test_result "websocket" "PASS" "$SUMMARY_FILE"
            elif [[ $WS_EXIT -eq 77 ]]; then
                add_test_result "websocket" "SKIP" ""
                log_info "WebSocket tests skipped"
            else
                SUMMARY_FILE=$(ls -t "$OUTPUT_DIR/websocket/websocket_summary_"*.json 2>/dev/null | head -1)
                add_test_result "websocket" "FAIL" "$SUMMARY_FILE"
                OVERALL_EXIT=1
            fi
            ;;

        bot)
            print_header "Bot Detection Testing"

            BOT_OPTS="--endpoint $ENDPOINT $COMMON_OPTS --output $OUTPUT_DIR/bot --duration $DURATION"

            if [[ "$QUICK_MODE" == true ]]; then
                BOT_OPTS="$BOT_OPTS --simulated-ips 10 --duration 15"
            fi

            if "$BASH4" "$SCRIPT_DIR/tests/bot/run.sh" $BOT_OPTS; then
                SUMMARY_FILE=$(ls -t "$OUTPUT_DIR/bot/bot_summary_"*.json 2>/dev/null | head -1)
                add_test_result "bot" "PASS" "$SUMMARY_FILE"
            else
                SUMMARY_FILE=$(ls -t "$OUTPUT_DIR/bot/bot_summary_"*.json 2>/dev/null | head -1)
                add_test_result "bot" "FAIL" "$SUMMARY_FILE"
                OVERALL_EXIT=1
            fi
            ;;

        connection)
            print_header "Connection Scaling Testing"

            CONN_OPTS="--endpoint $ENDPOINT $COMMON_OPTS --output $OUTPUT_DIR/connection"

            if [[ "$QUICK_MODE" == true ]]; then
                CONN_OPTS="$CONN_OPTS --max-connections 500 --mode scaling --duration 15"
            else
                # Full mode: higher connection limits, longer duration per level
                CONN_OPTS="$CONN_OPTS --max-connections 10000 --duration 30"
            fi

            if "$BASH4" "$SCRIPT_DIR/tests/connection/run.sh" $CONN_OPTS; then
                SUMMARY_FILE=$(ls -t "$OUTPUT_DIR/connection/connection_summary_"*.json 2>/dev/null | head -1)
                add_test_result "connection" "PASS" "$SUMMARY_FILE"
            else
                SUMMARY_FILE=$(ls -t "$OUTPUT_DIR/connection/connection_summary_"*.json 2>/dev/null | head -1)
                add_test_result "connection" "FAIL" "$SUMMARY_FILE"
                OVERALL_EXIT=1
            fi
            ;;

        *)
            log_warn "Unknown test suite: $test (skipping)"
            ;;
    esac

    echo ""
done

# ============================================================================
# Generate Reports
# ============================================================================

generate_reports "$REPORT_FORMAT"

# ============================================================================
# Final Summary
# ============================================================================

print_final_summary

echo ""
echo "Results saved to: $OUTPUT_DIR"
echo ""

if [[ -f "$OUTPUT_DIR/report.html" ]]; then
    echo "View HTML report:"
    echo "  open $OUTPUT_DIR/report.html"
    echo ""
fi

exit $OVERALL_EXIT
