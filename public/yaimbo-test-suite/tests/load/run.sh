#!/usr/bin/env bash
#
# tests/load/run.sh - Load Testing for Yaimbo
#
# Runs HTTP load tests against a Yaimbo endpoint using oha/wrk2/wrk.
#
# Usage:
#   ./run.sh --endpoint https://proxy.example.com [options]
#
# Modes:
#   single  - Constant RPS for specified duration (default)
#   ramp    - Progressive ramp from 1K to 15K RPS
#   stress  - High-load stress test (20K RPS)
#   maxrps  - Binary search to find maximum sustainable RPS

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUITE_DIR="$(dirname "$(dirname "$SCRIPT_DIR")")"
source "$SUITE_DIR/lib/common.sh"
source "$SUITE_DIR/lib/checks.sh"

# ============================================================================
# Configuration
# ============================================================================

ENDPOINT=""
OUTPUT_DIR=""
MODE="single"
TARGET_RPS=1000
DURATION=60
CONNECTIONS=""
HOST=""
PATH_="/ping"
SKIP_TLS_VERIFY=false
HIGH_RPS=""

# ============================================================================
# Argument Parsing
# ============================================================================

while [[ $# -gt 0 ]]; do
    case "$1" in
        --endpoint|-e)
            ENDPOINT="$2"
            shift 2
            ;;
        --output|-o)
            OUTPUT_DIR="$2"
            shift 2
            ;;
        --mode|-m)
            MODE="$2"
            shift 2
            ;;
        --rps|-r)
            TARGET_RPS="$2"
            shift 2
            ;;
        --duration|-d)
            DURATION="$2"
            shift 2
            ;;
        --connections|-c)
            CONNECTIONS="$2"
            shift 2
            ;;
        --host)
            HOST="$2"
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
        --high)
            HIGH_RPS="$2"
            shift 2
            ;;
        --help|-h)
            echo "Yaimbo Load Testing"
            echo ""
            echo "Usage: $0 --endpoint <url> [options]"
            echo ""
            echo "Options:"
            echo "  --endpoint, -e <url>    Target endpoint (required)"
            echo "  --output, -o <dir>      Output directory"
            echo "  --mode, -m <mode>       Test mode: single, ramp, stress, maxrps (default: single)"
            echo "  --rps, -r <n>           Target RPS for single mode (default: 1000)"
            echo "  --duration, -d <sec>    Duration in seconds (default: 60)"
            echo "  --connections, -c <n>   Concurrent connections (default: auto)"
            echo "  --host <host>           Host header override"
            echo "  --path <path>           Request path (default: /ping)"
            echo "  --skip-tls-verify, -k   Skip TLS certificate verification"
            echo "  --high <n>              Upper bound RPS for maxrps mode (default: 100000)"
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

# Detect load testing tool
if ! check_load_test_tool; then
    log_error "No load testing tool found. Install oha, wrk2, or wrk."
    exit 1
fi

# Set default host from endpoint
if [[ -z "$HOST" ]]; then
    HOST=$(url_host "$ENDPOINT")
fi

# Auto-calculate connections
if [[ -z "$CONNECTIONS" ]]; then
    CONNECTIONS=$((TARGET_RPS / 25))
    [[ $CONNECTIONS -lt 50 ]] && CONNECTIONS=50
    [[ $CONNECTIONS -gt 1000 ]] && CONNECTIONS=1000
fi

# Set output directory
if [[ -z "$OUTPUT_DIR" ]]; then
    OUTPUT_DIR="$SUITE_DIR/results/load"
fi
mkdir -p "$OUTPUT_DIR"

print_header "Yaimbo Load Test"

log_info "Endpoint: $ENDPOINT"
log_info "Host: $HOST"
log_info "Path: $PATH_"
log_info "Mode: $MODE"
log_info "Tool: $LOAD_TEST_TOOL"
echo ""

# ============================================================================
# Increase File Descriptor Limit
# ============================================================================

increase_fd_limit 65536
log_info "File descriptor limit: $(get_fd_limit)"
echo ""

# ============================================================================
# Verify Connectivity
# ============================================================================

print_section "Verifying Connectivity"

HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" \
    --connect-timeout 10 \
    -H "Host: $HOST" \
    "$ENDPOINT$PATH_" 2>/dev/null || echo "000")

if [[ "$HTTP_CODE" == "000" ]]; then
    log_error "Cannot connect to $ENDPOINT"
    exit 1
elif [[ "$HTTP_CODE" == "200" ]]; then
    log_success "Endpoint is reachable (HTTP $HTTP_CODE)"
else
    log_warn "Endpoint returned HTTP $HTTP_CODE"
fi

echo ""

# ============================================================================
# Run Load Test
# ============================================================================

RESULTS_FILE="$OUTPUT_DIR/load_${MODE}_$(date +%Y%m%d_%H%M%S).txt"
JSON_FILE="${RESULTS_FILE%.txt}.json"

# Browser-like User-Agent to avoid bot protection
USER_AGENT="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36 YaimboLoadTest/1.0"

run_oha() {
    local rps="$1"
    local dur="$2"
    local conns="$3"
    local output_file="$4"
    local insecure_flag=""

    [[ "$SKIP_TLS_VERIFY" == true ]] && insecure_flag="--insecure"

    oha -c "$conns" -z "${dur}s" -q "$rps" \
        -H "Host: $HOST" \
        -H "User-Agent: $USER_AGENT" \
        $insecure_flag \
        "$ENDPOINT$PATH_" --no-tui | tee "$output_file"
}

run_wrk2() {
    local rps="$1"
    local dur="$2"
    local conns="$3"
    local output_file="$4"

    wrk2 -t8 -c"$conns" -d"${dur}s" -R"$rps" --latency \
        -H "Host: $HOST" \
        -H "User-Agent: $USER_AGENT" \
        "$ENDPOINT$PATH_" | tee "$output_file"
}

run_wrk() {
    local rps="$1"
    local dur="$2"
    local conns="$3"
    local output_file="$4"

    # wrk doesn't support rate limiting, adjust connections instead
    local adjusted_conns=$((rps / 50))
    [[ $adjusted_conns -lt 10 ]] && adjusted_conns=10
    [[ $adjusted_conns -gt 1000 ]] && adjusted_conns=1000

    wrk -t8 -c"$adjusted_conns" -d"${dur}s" --latency \
        -H "Host: $HOST" \
        -H "User-Agent: $USER_AGENT" \
        "$ENDPOINT$PATH_" | tee "$output_file"
}

case "$MODE" in
    single)
        print_section "Single Mode Load Test"
        log_info "Target RPS: $TARGET_RPS"
        log_info "Duration: ${DURATION}s"
        log_info "Connections: $CONNECTIONS"
        echo ""

        case "$LOAD_TEST_TOOL" in
            oha)
                run_oha "$TARGET_RPS" "$DURATION" "$CONNECTIONS" "$RESULTS_FILE"
                ;;
            wrk2)
                run_wrk2 "$TARGET_RPS" "$DURATION" "$CONNECTIONS" "$RESULTS_FILE"
                ;;
            wrk)
                run_wrk "$TARGET_RPS" "$DURATION" "$CONNECTIONS" "$RESULTS_FILE"
                ;;
        esac
        ;;

    ramp)
        print_section "Ramp Mode Load Test"
        log_info "Levels: 1K, 2K, 3K, 5K, 7.5K, 10K, 12K, 15K RPS"
        log_info "Duration per level: 30s"
        echo ""

        # Run ramp test script
        if [[ -x "$SCRIPT_DIR/ramp.sh" ]]; then
            "$SCRIPT_DIR/ramp.sh" --endpoint "$ENDPOINT" --host "$HOST" --output "$OUTPUT_DIR"
        else
            log_error "Ramp test script not found"
            exit 1
        fi
        ;;

    stress)
        print_section "Stress Mode Load Test"
        log_info "Target RPS: 20000"
        log_info "Duration: ${DURATION}s"
        log_info "Connections: 600"
        echo ""

        case "$LOAD_TEST_TOOL" in
            oha)
                run_oha 20000 "$DURATION" 600 "$RESULTS_FILE"
                ;;
            wrk2)
                run_wrk2 20000 "$DURATION" 600 "$RESULTS_FILE"
                ;;
            wrk)
                run_wrk 20000 "$DURATION" 600 "$RESULTS_FILE"
                ;;
        esac
        ;;

    maxrps)
        print_section "Maximum RPS Discovery"
        log_info "Finding maximum sustainable RPS using binary search..."
        echo ""

        # Build options for maxrps script
        MAXRPS_OPTS="--endpoint $ENDPOINT --host $HOST --path $PATH_"
        [[ "$SKIP_TLS_VERIFY" == true ]] && MAXRPS_OPTS="$MAXRPS_OPTS --skip-tls-verify"
        [[ -n "$HIGH_RPS" ]] && MAXRPS_OPTS="$MAXRPS_OPTS --high $HIGH_RPS"
        [[ -n "$DURATION" ]] && MAXRPS_OPTS="$MAXRPS_OPTS --duration $DURATION"
        MAXRPS_OPTS="$MAXRPS_OPTS --output $OUTPUT_DIR"

        if [[ -x "$SCRIPT_DIR/maxrps.sh" ]]; then
            "$SCRIPT_DIR/maxrps.sh" $MAXRPS_OPTS
            exit $?
        else
            log_error "maxrps.sh script not found"
            exit 1
        fi
        ;;

    *)
        log_error "Unknown mode: $MODE"
        exit 1
        ;;
esac

# ============================================================================
# Parse Results
# ============================================================================

print_section "Parsing Results"

parse_oha_results() {
    local file="$1"
    local actual_rps p50 p99 success_rate total

    # oha output format: "  Requests/sec:\t499.9960"
    actual_rps=$(grep "Requests/sec:" "$file" 2>/dev/null | awk -F'[\t ]+' '{print $NF}' | cut -d'.' -f1)
    # oha output format: "  50.00% in 0.2436 ms"
    p50=$(grep "50.00%" "$file" 2>/dev/null | awk '{print $3 " " $4}')
    p99=$(grep "99.00%" "$file" 2>/dev/null | awk '{print $3 " " $4}')
    # oha output format: "  Success rate:\t100.00%"
    success_rate=$(grep "Success rate:" "$file" 2>/dev/null | awk -F'[\t ]+' '{print $NF}')
    # Count status code responses for total
    total=$(grep -E "^\s*\[" "$file" 2>/dev/null | awk '{sum += $2} END {print sum}')

    cat > "$JSON_FILE" << EOF
{
  "tool": "oha",
  "mode": "$MODE",
  "target_rps": $TARGET_RPS,
  "actual_rps": ${actual_rps:-0},
  "duration_seconds": $DURATION,
  "total_requests": ${total:-0},
  "success_rate": "${success_rate:-N/A}",
  "latency": {
    "p50": "${p50:-N/A}",
    "p99": "${p99:-N/A}"
  },
  "timestamp": "$(now_iso)"
}
EOF

    print_metric "Total requests" "${total:-N/A}"
    print_metric "Actual RPS" "${actual_rps:-N/A}"
    print_metric "Success rate" "${success_rate:-N/A}"
    print_metric "p50 latency" "${p50:-N/A}"
    print_metric "p99 latency" "${p99:-N/A}"
}

parse_wrk_results() {
    local file="$1"
    local actual_rps p50 p99 total

    actual_rps=$(grep "Requests/sec:" "$file" 2>/dev/null | awk '{print $2}' | cut -d'.' -f1)
    p50=$(grep "50%" "$file" 2>/dev/null | awk '{print $2}')
    p99=$(grep "99%" "$file" 2>/dev/null | awk '{print $2}')
    total=$(grep "requests in" "$file" 2>/dev/null | awk '{print $1}')

    cat > "$JSON_FILE" << EOF
{
  "tool": "$LOAD_TEST_TOOL",
  "mode": "$MODE",
  "target_rps": $TARGET_RPS,
  "actual_rps": ${actual_rps:-0},
  "duration_seconds": $DURATION,
  "total_requests": ${total:-0},
  "latency": {
    "p50": "${p50:-N/A}",
    "p99": "${p99:-N/A}"
  },
  "timestamp": "$(now_iso)"
}
EOF

    print_metric "Total requests" "${total:-N/A}"
    print_metric "Actual RPS" "${actual_rps:-N/A}"
    print_metric "p50 latency" "${p50:-N/A}"
    print_metric "p99 latency" "${p99:-N/A}"
}

if [[ -f "$RESULTS_FILE" ]]; then
    case "$LOAD_TEST_TOOL" in
        oha)
            parse_oha_results "$RESULTS_FILE"
            ;;
        wrk2|wrk)
            parse_wrk_results "$RESULTS_FILE"
            ;;
    esac
fi

# ============================================================================
# Summary
# ============================================================================

print_section "Load Test Complete"

echo "Results saved to:"
echo "  Raw:  $RESULTS_FILE"
echo "  JSON: $JSON_FILE"
echo ""

# Output JSON path for orchestrator
echo "$JSON_FILE"
