#!/usr/bin/env bash
#
# tests/load/maxrps.sh - Maximum RPS Discovery Test
#
# Uses binary search to efficiently find the maximum sustainable RPS
# that the system can handle while maintaining acceptable latency and
# success rate thresholds.
#
# Algorithm:
#   1. Start with low/high bounds (default: 100 - 100000 RPS)
#   2. Test the midpoint for a short duration
#   3. If success rate >= threshold and p99 <= limit, search higher
#   4. Otherwise, search lower
#   5. Continue until bounds converge (within tolerance)
#
# Usage:
#   ./maxrps.sh --endpoint https://proxy.example.com [options]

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
PATH_="/ping"
SKIP_TLS_VERIFY=false

# Search bounds
LOW_RPS=100
HIGH_RPS=100000

# Test parameters
TEST_DURATION=10          # Seconds per test iteration
SUCCESS_THRESHOLD=99      # Minimum success rate (%)
P99_LIMIT_MS=100          # Maximum acceptable p99 latency (ms)
CONVERGENCE_TOLERANCE=100 # Stop when high-low <= this value
MAX_ITERATIONS=15         # Safety limit on iterations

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
        --path)
            PATH_="$2"
            shift 2
            ;;
        --skip-tls-verify|-k)
            SKIP_TLS_VERIFY=true
            shift
            ;;
        --low)
            LOW_RPS="$2"
            shift 2
            ;;
        --high)
            HIGH_RPS="$2"
            shift 2
            ;;
        --duration|-d)
            TEST_DURATION="$2"
            shift 2
            ;;
        --success-threshold)
            SUCCESS_THRESHOLD="$2"
            shift 2
            ;;
        --p99-limit)
            P99_LIMIT_MS="$2"
            shift 2
            ;;
        --help|-h)
            echo "Yaimbo Maximum RPS Discovery Test"
            echo ""
            echo "Uses binary search to find the maximum sustainable RPS."
            echo ""
            echo "Usage: $0 --endpoint <url> [options]"
            echo ""
            echo "Options:"
            echo "  --endpoint, -e <url>    Target endpoint (required)"
            echo "  --host <host>           Host header override"
            echo "  --output, -o <dir>      Output directory"
            echo "  --path <path>           Request path (default: /ping)"
            echo "  --skip-tls-verify, -k   Skip TLS verification"
            echo "  --low <n>               Lower bound RPS (default: 100)"
            echo "  --high <n>              Upper bound RPS (default: 100000)"
            echo "  --duration, -d <sec>    Duration per test (default: 10)"
            echo "  --success-threshold <n> Min success rate % (default: 99)"
            echo "  --p99-limit <ms>        Max p99 latency ms (default: 100)"
            echo ""
            echo "Example:"
            echo "  $0 --endpoint https://localhost:443 -k --high 20000"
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

if ! check_load_test_tool; then
    log_error "No load testing tool found. Install oha, wrk2, or wrk."
    exit 1
fi

if [[ -z "$HOST" ]]; then
    HOST=$(url_host "$ENDPOINT")
fi

if [[ -z "$OUTPUT_DIR" ]]; then
    OUTPUT_DIR="$SUITE_DIR/results/load"
fi
mkdir -p "$OUTPUT_DIR"

# Browser-like User-Agent to avoid bot protection
USER_AGENT="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36 YaimboLoadTest/1.0"

# ============================================================================
# Test Function
# ============================================================================

# Run a single RPS test and return results
# Returns: actual_rps success_rate p99_ms
test_rps() {
    local target_rps="$1"
    local temp_file=$(mktemp)
    local insecure_flag=""

    # Calculate connections (roughly 1 connection per 20-25 RPS)
    local conns=$((target_rps / 20))
    [[ $conns -lt 10 ]] && conns=10
    [[ $conns -gt 500 ]] && conns=500

    [[ "$SKIP_TLS_VERIFY" == true ]] && insecure_flag="--insecure"

    # Run the test
    case "$LOAD_TEST_TOOL" in
        oha)
            oha -c "$conns" -z "${TEST_DURATION}s" -q "$target_rps" \
                -H "Host: $HOST" \
                -H "User-Agent: $USER_AGENT" \
                $insecure_flag \
                "$ENDPOINT$PATH_" --no-tui > "$temp_file" 2>&1 || true
            ;;
        wrk2)
            wrk2 -t4 -c"$conns" -d"${TEST_DURATION}s" -R"$target_rps" --latency \
                -H "Host: $HOST" \
                -H "User-Agent: $USER_AGENT" \
                "$ENDPOINT$PATH_" > "$temp_file" 2>&1 || true
            ;;
        wrk)
            local adjusted_conns=$((target_rps / 50))
            [[ $adjusted_conns -gt 500 ]] && adjusted_conns=500
            wrk -t4 -c"$adjusted_conns" -d"${TEST_DURATION}s" --latency \
                -H "Host: $HOST" \
                -H "User-Agent: $USER_AGENT" \
                "$ENDPOINT$PATH_" > "$temp_file" 2>&1 || true
            ;;
    esac

    # Parse results
    local actual_rps=0
    local success_rate=0
    local p99_ms=9999

    case "$LOAD_TEST_TOOL" in
        oha)
            actual_rps=$(grep "Requests/sec:" "$temp_file" 2>/dev/null | awk -F'[\t ]+' '{print $NF}' | cut -d'.' -f1)
            # Parse success rate (format: "Success rate:	100.00%")
            local sr=$(grep "Success rate:" "$temp_file" 2>/dev/null | awk -F'[\t ]+' '{print $NF}' | tr -d '%')
            success_rate=${sr%.*}  # Remove decimals
            # Parse p99 (format: "99.00% in 1.2345 ms")
            local p99_raw=$(grep "99.00%" "$temp_file" 2>/dev/null | awk '{print $3}')
            local p99_unit=$(grep "99.00%" "$temp_file" 2>/dev/null | awk '{print $4}')
            if [[ "$p99_unit" == "ms" ]]; then
                p99_ms=${p99_raw%.*}
            elif [[ "$p99_unit" == "s" ]]; then
                p99_ms=$(echo "$p99_raw * 1000" | bc | cut -d'.' -f1)
            else
                p99_ms=${p99_raw%.*}
            fi
            ;;
        wrk2|wrk)
            actual_rps=$(grep "Requests/sec:" "$temp_file" 2>/dev/null | awk '{print $2}' | cut -d'.' -f1)
            # wrk doesn't report success rate directly, check for errors
            local errors=$(grep -E "(Socket errors|Non-2xx)" "$temp_file" 2>/dev/null | wc -l)
            if [[ $errors -eq 0 ]]; then
                success_rate=100
            else
                success_rate=95  # Approximate
            fi
            # Parse p99 (format varies)
            p99_raw=$(grep "99%" "$temp_file" 2>/dev/null | awk '{print $2}')
            # Convert to ms if needed
            if [[ "$p99_raw" == *"ms" ]]; then
                p99_ms=${p99_raw%ms}
            elif [[ "$p99_raw" == *"s" ]]; then
                p99_ms=$(echo "${p99_raw%s} * 1000" | bc | cut -d'.' -f1)
            elif [[ "$p99_raw" == *"us" ]]; then
                p99_ms=1
            else
                p99_ms=${p99_raw:-9999}
            fi
            ;;
    esac

    rm -f "$temp_file"

    # Default values if parsing failed
    actual_rps=${actual_rps:-0}
    success_rate=${success_rate:-0}
    p99_ms=${p99_ms:-9999}

    echo "$actual_rps $success_rate $p99_ms"
}

# Check if a test result passes thresholds
# Args: success_rate p99_ms actual_rps target_rps
check_pass() {
    local success_rate="$1"
    local p99_ms="$2"
    local actual_rps="$3"
    local target_rps="$4"

    # Must meet success rate threshold
    if [[ $success_rate -lt $SUCCESS_THRESHOLD ]]; then
        return 1
    fi

    # Must meet p99 latency threshold
    if [[ $p99_ms -gt $P99_LIMIT_MS ]]; then
        return 1
    fi

    # Must achieve at least 90% of target RPS
    local min_rps=$((target_rps * 90 / 100))
    if [[ $actual_rps -lt $min_rps ]]; then
        return 1
    fi

    return 0
}

# ============================================================================
# Main Test
# ============================================================================

print_header "Maximum RPS Discovery Test"

log_info "Endpoint: $ENDPOINT"
log_info "Host: $HOST"
log_info "Path: $PATH_"
log_info "Tool: $LOAD_TEST_TOOL"
log_info "Search range: $LOW_RPS - $HIGH_RPS RPS"
log_info "Duration per test: ${TEST_DURATION}s"
log_info "Success threshold: ${SUCCESS_THRESHOLD}%"
log_info "P99 limit: ${P99_LIMIT_MS}ms"
echo ""

increase_fd_limit 65536

# ============================================================================
# Verify Connectivity
# ============================================================================

print_section "Verifying Connectivity"

CURL_OPTS="-s --connect-timeout 10"
[[ "$SKIP_TLS_VERIFY" == true ]] && CURL_OPTS="$CURL_OPTS -k"

HTTP_CODE=$(curl $CURL_OPTS -o /dev/null -w "%{http_code}" \
    -H "Host: $HOST" \
    "$ENDPOINT$PATH_" 2>/dev/null || echo "000")

if [[ "$HTTP_CODE" == "000" ]]; then
    log_error "Cannot connect to $ENDPOINT"
    exit 1
elif [[ "$HTTP_CODE" == "200" ]]; then
    log_success "Endpoint reachable (HTTP $HTTP_CODE)"
else
    log_warn "Endpoint returned HTTP $HTTP_CODE"
fi

echo ""

# ============================================================================
# Binary Search
# ============================================================================

print_section "Binary Search for Maximum RPS"

TIMESTAMP=$(date +%Y%m%d_%H%M%S)
RESULTS_FILE="$OUTPUT_DIR/maxrps_$TIMESTAMP.txt"
JSON_FILE="$OUTPUT_DIR/maxrps_$TIMESTAMP.json"

# Header
printf "%-6s %-10s %-10s %-10s %-8s %-8s\n" "Iter" "Target" "Actual" "Success%" "P99(ms)" "Result" | tee "$RESULTS_FILE"
printf "%-6s %-10s %-10s %-10s %-8s %-8s\n" "----" "------" "------" "--------" "-------" "------" | tee -a "$RESULTS_FILE"

# Initialize JSON
cat > "$JSON_FILE" << EOF
{
  "test_type": "maxrps",
  "endpoint": "$ENDPOINT",
  "host": "$HOST",
  "path": "$PATH_",
  "tool": "$LOAD_TEST_TOOL",
  "config": {
    "initial_low": $LOW_RPS,
    "initial_high": $HIGH_RPS,
    "test_duration": $TEST_DURATION,
    "success_threshold": $SUCCESS_THRESHOLD,
    "p99_limit_ms": $P99_LIMIT_MS
  },
  "iterations": [
EOF

low=$LOW_RPS
high=$HIGH_RPS
max_sustained=0
iteration=0
FIRST_ITER=true

while [[ $((high - low)) -gt $CONVERGENCE_TOLERANCE ]] && [[ $iteration -lt $MAX_ITERATIONS ]]; do
    iteration=$((iteration + 1))

    # Calculate midpoint
    mid=$(( (low + high) / 2 ))

    # Run test
    result=$(test_rps $mid)
    actual_rps=$(echo "$result" | awk '{print $1}')
    success_rate=$(echo "$result" | awk '{print $2}')
    p99_ms=$(echo "$result" | awk '{print $3}')

    # Check if this RPS level passes
    if check_pass "$success_rate" "$p99_ms" "$actual_rps" "$mid"; then
        status="PASS"
        low=$mid
        if [[ $actual_rps -gt $max_sustained ]]; then
            max_sustained=$actual_rps
        fi
    else
        status="FAIL"
        high=$mid
    fi

    # Print result
    printf "%-6s %-10s %-10s %-10s %-8s %-8s\n" \
        "$iteration" "$mid" "$actual_rps" "${success_rate}%" "$p99_ms" "$status" | tee -a "$RESULTS_FILE"

    # Add to JSON
    if [[ "$FIRST_ITER" == true ]]; then
        FIRST_ITER=false
    else
        echo "," >> "$JSON_FILE"
    fi

    cat >> "$JSON_FILE" << EOF
    {
      "iteration": $iteration,
      "target_rps": $mid,
      "actual_rps": $actual_rps,
      "success_rate": $success_rate,
      "p99_ms": $p99_ms,
      "status": "$status",
      "new_low": $low,
      "new_high": $high
    }
EOF

    # Brief pause between iterations
    sleep 2
done

echo ""

# ============================================================================
# Verification Run
# ============================================================================

print_section "Verification Run"

log_info "Running verification test at $low RPS for ${TEST_DURATION}s..."

result=$(test_rps $low)
verify_rps=$(echo "$result" | awk '{print $1}')
verify_success=$(echo "$result" | awk '{print $2}')
verify_p99=$(echo "$result" | awk '{print $3}')

if check_pass "$verify_success" "$verify_p99" "$verify_rps" "$low"; then
    log_success "Verification PASSED at $low RPS"
    final_max=$low
else
    log_warn "Verification showed degradation, using last known good: $max_sustained RPS"
    final_max=$max_sustained
fi

# ============================================================================
# Summary
# ============================================================================

# Close JSON
cat >> "$JSON_FILE" << EOF
  ],
  "summary": {
    "max_sustainable_rps": $final_max,
    "search_iterations": $iteration,
    "verification": {
      "target_rps": $low,
      "actual_rps": $verify_rps,
      "success_rate": $verify_success,
      "p99_ms": $verify_p99
    },
    "timestamp": "$(now_iso)"
  }
}
EOF

print_section "Maximum RPS Discovery Complete"

echo ""
echo -e "  ${BOLD}╔═══════════════════════════════════════════╗${NC}"
echo -e "  ${BOLD}║                                           ║${NC}"
printf "  ${BOLD}║  Maximum Sustainable RPS: %-15s ║${NC}\n" "$final_max"
echo -e "  ${BOLD}║                                           ║${NC}"
echo -e "  ${BOLD}╚═══════════════════════════════════════════╝${NC}"
echo ""

print_metric "Search iterations" "$iteration"
print_metric "Final verified RPS" "$verify_rps"
print_metric "Success rate" "${verify_success}%"
print_metric "P99 latency" "${verify_p99}ms"

echo ""
echo "Results saved to:"
echo "  Raw:  $RESULTS_FILE"
echo "  JSON: $JSON_FILE"
echo ""

# Output JSON path for orchestrator
echo "$JSON_FILE"
