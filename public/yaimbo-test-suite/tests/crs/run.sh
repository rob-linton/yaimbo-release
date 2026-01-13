#!/usr/bin/env bash
#
# tests/crs/run.sh - OWASP CRS Test Runner
#
# Runs the OWASP CoreRuleSet test suite (4,100+ tests) against a Yaimbo endpoint
# using go-ftw. Tests are run in "cloud mode" using HTTP status codes.
#
# Usage:
#   ./run.sh --endpoint https://proxy.example.com [options]

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUITE_DIR="$(dirname "$(dirname "$SCRIPT_DIR")")"
source "$SUITE_DIR/lib/common.sh"
source "$SUITE_DIR/lib/checks.sh"

# ============================================================================
# Configuration
# ============================================================================

ENDPOINT=""
HOST=""
OUTPUT_DIR=""
CATEGORY=""
TEST_ID=""
SKIP_TLS_VERIFY=false
TRACE=false
CRS_DIR=""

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
        --category|-c)
            CATEGORY="$2"
            shift 2
            ;;
        --test-id|-t)
            TEST_ID="$2"
            shift 2
            ;;
        --crs-dir)
            CRS_DIR="$2"
            shift 2
            ;;
        --skip-tls-verify|-k)
            SKIP_TLS_VERIFY=true
            shift
            ;;
        --trace)
            TRACE=true
            shift
            ;;
        --help|-h)
            echo "Yaimbo OWASP CRS Test Runner"
            echo ""
            echo "Usage: $0 --endpoint <url> [options]"
            echo ""
            echo "Options:"
            echo "  --endpoint, -e <url>    Target endpoint (required)"
            echo "  --host <host>           Host header override"
            echo "  --output, -o <dir>      Output directory"
            echo "  --category, -c <cat>    Test specific category"
            echo "  --test-id, -t <id>      Test specific test ID"
            echo "  --crs-dir <dir>         Path to CRS tests"
            echo "  --skip-tls-verify, -k   Skip TLS verification"
            echo "  --trace                 Enable trace output"
            echo ""
            echo "Examples:"
            echo "  $0 --endpoint https://proxy.example.com"
            echo "  $0 --endpoint https://proxy.example.com --category REQUEST-942-APPLICATION-ATTACK-SQLI"
            echo "  $0 --endpoint https://proxy.example.com --test-id 942100-1"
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
    log_error "Endpoint is required"
    echo "Usage: $0 --endpoint <url>"
    exit 1
fi

# Check go-ftw is installed
if ! command -v go-ftw &>/dev/null; then
    log_error "go-ftw is not installed"
    echo ""
    echo "Install with:"
    echo "  go install github.com/coreruleset/go-ftw@latest"
    exit 1
fi

# Parse endpoint
PARSED_HOST=$(url_host "$ENDPOINT")
PARSED_PORT=$(url_port "$ENDPOINT")
PARSED_PROTOCOL=$(url_scheme "$ENDPOINT")

# Set defaults
if [[ -z "$HOST" ]]; then
    HOST="$PARSED_HOST"
fi

if [[ -z "$OUTPUT_DIR" ]]; then
    OUTPUT_DIR="$SUITE_DIR/results/crs"
fi
mkdir -p "$OUTPUT_DIR"

# CRS tests location
if [[ -z "$CRS_DIR" ]]; then
    CRS_DIR="$SCRIPT_DIR/coreruleset/tests/regression/tests"
fi

# ============================================================================
# Clone CRS if needed
# ============================================================================

if [[ ! -d "$CRS_DIR" ]]; then
    print_section "Downloading OWASP CoreRuleSet"

    CRS_REPO_DIR="$SCRIPT_DIR/coreruleset"

    if [[ -d "$CRS_REPO_DIR" ]]; then
        log_info "Updating existing CRS repo..."
        git -C "$CRS_REPO_DIR" pull --quiet
    else
        log_info "Cloning CRS repository (4,100+ tests)..."
        git clone --depth 1 https://github.com/coreruleset/coreruleset.git "$CRS_REPO_DIR"
    fi

    CRS_DIR="$CRS_REPO_DIR/tests/regression/tests"

    if [[ -d "$CRS_DIR" ]]; then
        test_count=$(find "$CRS_DIR" -name "*.yaml" | wc -l | tr -d ' ')
        log_success "CRS tests ready: $test_count test files"
    else
        log_error "CRS tests directory not found after clone"
        exit 1
    fi
fi

# ============================================================================
# Generate FTW Config
# ============================================================================

print_header "OWASP CRS Test Suite"

log_info "Endpoint: $ENDPOINT"
log_info "Host: $HOST"
log_info "Protocol: $PARSED_PROTOCOL"
log_info "Port: $PARSED_PORT"
echo ""

print_section "Generating go-ftw Configuration"

FTW_CONFIG="$OUTPUT_DIR/.ftw.yaml"

# Generate config from template
cat > "$FTW_CONFIG" << EOF
# go-ftw configuration for Yaimbo CRS testing
# Auto-generated by yaimbo-test-suite

# Cloud mode: validate via HTTP status codes (Yaimbo doesn't use ModSecurity logs)
mode: cloud

# Test overrides
testoverride:
  input:
    # Target Yaimbo endpoint
    dest_addr: "$PARSED_HOST"
    port: $PARSED_PORT
    protocol: "$PARSED_PROTOCOL"

    # Headers for all tests
    headers:
      Host: "$HOST"
      User-Agent: "go-ftw/yaimbo-test-suite"
EOF

# Add TLS skip if needed (root-level key per go-ftw schema)
if [[ "$SKIP_TLS_VERIFY" == true ]]; then
    cat >> "$FTW_CONFIG" << EOF

# Skip TLS verification for self-signed certs
skip_tls_verification: true
EOF
fi

log_success "Config generated: $FTW_CONFIG"
echo ""

# ============================================================================
# Verify Connectivity
# ============================================================================

print_section "Verifying Connectivity"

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
    exit 1
elif [[ "$HTTP_CODE" == "200" ]]; then
    log_success "Endpoint reachable (HTTP $HTTP_CODE)"
else
    log_warn "Endpoint returned HTTP $HTTP_CODE (may be normal if CRS is active)"
fi

# Test that WAF is active by sending a test attack
TEST_RESPONSE=$(curl -s -o /dev/null -w "%{http_code}" \
    $CURL_OPTS \
    --connect-timeout 10 \
    -H "Host: $HOST" \
    "$ENDPOINT/?test=<script>alert(1)</script>" 2>/dev/null || echo "000")

if [[ "$TEST_RESPONSE" == "403" ]]; then
    log_success "WAF is active (blocked XSS test)"
elif [[ "$TEST_RESPONSE" == "200" ]]; then
    log_warn "WAF may not be active (XSS test was not blocked)"
else
    log_info "WAF test returned: HTTP $TEST_RESPONSE"
fi

echo ""

# ============================================================================
# Run Tests
# ============================================================================

print_section "Running CRS Tests"

TIMESTAMP=$(date +%Y%m%d_%H%M%S)
JSON_FILE="$OUTPUT_DIR/crs_results_$TIMESTAMP.json"
TEXT_FILE="$OUTPUT_DIR/crs_results_$TIMESTAMP.txt"

# Build go-ftw command
FTW_CMD="go-ftw run --config $FTW_CONFIG"

# Add TLS skip flag if needed (go-ftw v1.3+ unified flag)
if [[ "$SKIP_TLS_VERIFY" == true ]]; then
    FTW_CMD="$FTW_CMD --skip-tls-verification"
fi

# Add test directory or specific category
if [[ -n "$CATEGORY" ]]; then
    CATEGORY_DIR="$CRS_DIR/$CATEGORY"
    if [[ ! -d "$CATEGORY_DIR" ]]; then
        log_error "Category not found: $CATEGORY"
        echo ""
        echo "Available categories:"
        ls -1 "$CRS_DIR" | grep "^REQUEST-\|^RESPONSE-" | head -20
        exit 1
    fi
    FTW_CMD="$FTW_CMD --dir $CATEGORY_DIR"
    log_info "Running category: $CATEGORY"
elif [[ -n "$TEST_ID" ]]; then
    FTW_CMD="$FTW_CMD --dir $CRS_DIR -i ${TEST_ID}$"
    log_info "Running test: $TEST_ID"
else
    FTW_CMD="$FTW_CMD --dir $CRS_DIR"
    log_info "Running full test suite (4,100+ tests)"
fi

# Add trace if requested
if [[ "$TRACE" == true ]]; then
    FTW_CMD="$FTW_CMD --trace"
fi

echo ""
log_info "This may take several minutes..."
echo ""

# Run tests and capture output
START_TIME=$(date +%s)

# Run with JSON output
$FTW_CMD --output json 2>&1 | tee "$JSON_FILE" || true

END_TIME=$(date +%s)
DURATION=$((END_TIME - START_TIME))

# Also run for human-readable output (just summary)
$FTW_CMD 2>&1 | tail -30 | tee "$TEXT_FILE" || true

echo ""

# ============================================================================
# Parse Results
# ============================================================================

print_section "Parsing Results"

if [[ -f "$JSON_FILE" ]] && command -v jq &>/dev/null; then
    # Try to parse JSON results (go-ftw output format)
    # go-ftw outputs: {"run": N, "success": [...], "failed": [...], "skipped": [...]}
    # Note: go-ftw appends text output after JSON (e.g., "Error: failed N tests")
    # which causes jq parse errors, but jq can still extract values. Use lenient check.
    TOTAL=$(jq -r '.run // 0' "$JSON_FILE" 2>/dev/null)
    if [[ "$TOTAL" =~ ^[0-9]+$ ]] && [[ "$TOTAL" -gt 0 ]]; then
        PASSED=$(jq -r '.success | length // 0' "$JSON_FILE" 2>/dev/null)
        FAILED=$(jq -r '.failed | length // 0' "$JSON_FILE" 2>/dev/null)
        SKIPPED=$(jq -r '.skipped | length // 0' "$JSON_FILE" 2>/dev/null)

        if [[ $TOTAL -gt 0 ]]; then
            PASS_RATE=$(echo "scale=2; $PASSED * 100 / $TOTAL" | bc)
        else
            PASS_RATE="0"
        fi

        print_metric "Total tests" "$TOTAL"
        print_metric "Passed" "$PASSED"
        print_metric "Failed" "$FAILED"
        print_metric "Skipped" "$SKIPPED"
        print_metric "Pass rate" "${PASS_RATE}%"
        print_metric "Duration" "${DURATION}s"
    else
        # Fallback: count lines with pass/fail indicators
        log_warn "Could not parse JSON results, using text output"
        # Note: grep -c returns exit code 1 when count is 0, so we capture output and default separately
        PASSED=$(grep -c "PASS" "$TEXT_FILE" 2>/dev/null) || PASSED=0
        FAILED=$(grep -c "FAIL" "$TEXT_FILE" 2>/dev/null) || FAILED=0
        print_metric "Passed (approx)" "$PASSED"
        print_metric "Failed (approx)" "$FAILED"
    fi
else
    log_warn "jq not available for JSON parsing"
fi

# ============================================================================
# Generate Summary JSON
# ============================================================================

SUMMARY_FILE="$OUTPUT_DIR/crs_summary_$TIMESTAMP.json"

cat > "$SUMMARY_FILE" << EOF
{
  "test_type": "crs",
  "endpoint": "$ENDPOINT",
  "host": "$HOST",
  "category": "${CATEGORY:-all}",
  "test_id": "${TEST_ID:-all}",
  "timestamp": "$(now_iso)",
  "duration_seconds": $DURATION,
  "results": {
    "total": ${TOTAL:-0},
    "passed": ${PASSED:-0},
    "failed": ${FAILED:-0},
    "skipped": ${SKIPPED:-0},
    "pass_rate": "${PASS_RATE:-0}"
  }
}
EOF

# ============================================================================
# Summary
# ============================================================================

print_section "CRS Test Complete"

echo "Results saved to:"
echo "  JSON:    $JSON_FILE"
echo "  Summary: $SUMMARY_FILE"
echo "  Text:    $TEXT_FILE"
echo ""

# Determine status
if [[ ${FAILED:-0} -eq 0 ]]; then
    log_success "All CRS tests passed!"
    echo "$SUMMARY_FILE"
    exit 0
else
    log_warn "$FAILED tests failed"
    echo "$SUMMARY_FILE"
    exit 1
fi
