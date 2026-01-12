#!/usr/bin/env bash
#
# tests/connection/run.sh - Connection Scaling Tests
#
# Tests HTTP connection handling and scaling characteristics:
# - Connection scaling (100 -> 5000 concurrent)
# - Connection churn (rapid connect/disconnect)
# - Latency under load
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
MAX_CONNECTIONS=2000
DURATION=30
MODE="all"
SKIP_TLS_VERIFY=false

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
        --max-connections|-c)
            MAX_CONNECTIONS="$2"
            shift 2
            ;;
        --duration|-d)
            DURATION="$2"
            shift 2
            ;;
        --mode|-m)
            MODE="$2"
            shift 2
            ;;
        --skip-tls-verify|-k)
            SKIP_TLS_VERIFY=true
            shift
            ;;
        --help|-h)
            echo "Yaimbo Connection Scaling Test Runner"
            echo ""
            echo "Usage: $0 --endpoint <url> [options]"
            echo ""
            echo "Options:"
            echo "  --endpoint, -e <url>      Target endpoint (required)"
            echo "  --host <host>             Host header override"
            echo "  --output, -o <dir>        Output directory"
            echo "  --max-connections, -c <n> Max connections to test (default: 2000)"
            echo "  --duration, -d <sec>      Duration per level (default: 30)"
            echo "  --mode, -m <mode>         Test mode: scaling, churn, all (default: all)"
            echo "  --skip-tls-verify, -k     Skip TLS verification"
            echo ""
            echo "Modes:"
            echo "  scaling  - Test concurrent connection scaling (100 -> max)"
            echo "  churn    - Test rapid connect/disconnect cycles"
            echo "  all      - Run all tests"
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

# Check oha is installed
if ! check_load_test_tool; then
    log_error "No load testing tool found (oha, wrk2, or wrk required)"
    exit 1
fi

# Set defaults
PARSED_HOST=$(url_host "$ENDPOINT")

if [[ -z "$HOST" ]]; then
    HOST="$PARSED_HOST"
fi

if [[ -z "$OUTPUT_DIR" ]]; then
    OUTPUT_DIR="$SUITE_DIR/results/connection"
fi
mkdir -p "$OUTPUT_DIR"

# File descriptor limit
increase_fd_limit 65536

# ============================================================================
# Test Functions
# ============================================================================

print_header "Connection Scaling Tests"

log_info "Endpoint: $ENDPOINT"
log_info "Host: $HOST"
log_info "Max connections: $MAX_CONNECTIONS"
log_info "Duration per level: ${DURATION}s"
log_info "Mode: $MODE"
log_info "Tool: $LOAD_TEST_TOOL"
log_info "File descriptor limit: $(get_fd_limit)"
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
    log_warn "Endpoint returned HTTP $HTTP_CODE"
fi

echo ""

# ============================================================================
# Results Tracking
# ============================================================================

TIMESTAMP=$(date +%Y%m%d_%H%M%S)
RESULTS_DIR="$OUTPUT_DIR/conn_$TIMESTAMP"
mkdir -p "$RESULTS_DIR"

# ============================================================================
# HTTP Connection Scaling Test
# ============================================================================

run_scaling_test() {
    print_section "HTTP Connection Scaling"

    # Define levels based on max
    if [[ "$MAX_CONNECTIONS" -ge 5000 ]]; then
        LEVELS=(100 500 1000 2000 3000 5000)
    elif [[ "$MAX_CONNECTIONS" -ge 2000 ]]; then
        LEVELS=(100 500 1000 2000)
    elif [[ "$MAX_CONNECTIONS" -ge 1000 ]]; then
        LEVELS=(100 250 500 1000)
    else
        LEVELS=(50 100 250 500)
    fi

    # Filter levels
    FILTERED_LEVELS=()
    for level in "${LEVELS[@]}"; do
        if [[ "$level" -le "$MAX_CONNECTIONS" ]]; then
            FILTERED_LEVELS+=("$level")
        fi
    done

    log_info "Levels: ${FILTERED_LEVELS[*]}"
    echo ""

    SCALING_FILE="$RESULTS_DIR/scaling.txt"
    JSON_FILE="$RESULTS_DIR/scaling.json"

    # Header
    printf "%-10s %-12s %-10s %-10s %-10s %-8s\n" "Conns" "RPS" "p50" "p99" "Success" "Status"
    printf "%-10s %-12s %-10s %-10s %-10s %-8s\n" "-----" "---" "---" "---" "-------" "------"

    # Start JSON
    echo '{"test": "scaling", "levels": [' > "$JSON_FILE"
    FIRST=true

    for conns in "${FILTERED_LEVELS[@]}"; do
        # Calculate RPS to sustain connections
        local rps=$((conns * 2))

        # Temp file for results
        TEMP_FILE=$(mktemp)

        # Run test based on tool
        case "$LOAD_TEST_TOOL" in
            oha)
                oha -c "$conns" -z "${DURATION}s" -q "$rps" \
                    -H "Host: $HOST" \
                    $([[ "$SKIP_TLS_VERIFY" == true ]] && echo "--insecure") \
                    "$ENDPOINT/ping" --no-tui > "$TEMP_FILE" 2>&1
                ;;
            wrk2)
                wrk2 -t8 -c"$conns" -d"${DURATION}s" -R"$rps" --latency \
                    -H "Host: $HOST" \
                    "$ENDPOINT/ping" > "$TEMP_FILE" 2>&1
                ;;
            wrk)
                wrk -t8 -c"$conns" -d"${DURATION}s" --latency \
                    -H "Host: $HOST" \
                    "$ENDPOINT/ping" > "$TEMP_FILE" 2>&1
                ;;
        esac

        # Parse results
        case "$LOAD_TEST_TOOL" in
            oha)
                # oha output format: "  Requests/sec:\t499.9960"
                actual_rps=$(grep "Requests/sec:" "$TEMP_FILE" 2>/dev/null | awk -F'[\t ]+' '{print $NF}' | cut -d'.' -f1)
                # oha output format: "  50.00% in 0.2436 ms"
                p50=$(grep "50.00%" "$TEMP_FILE" 2>/dev/null | awk '{print $3 " " $4}')
                p99=$(grep "99.00%" "$TEMP_FILE" 2>/dev/null | awk '{print $3 " " $4}')
                # oha output format: "  Success rate:\t100.00%"
                success=$(grep "Success rate:" "$TEMP_FILE" 2>/dev/null | awk -F'[\t ]+' '{print $NF}')
                ;;
            wrk2|wrk)
                actual_rps=$(grep "Requests/sec:" "$TEMP_FILE" 2>/dev/null | awk '{print $2}' | cut -d'.' -f1)
                p50=$(grep "50%" "$TEMP_FILE" 2>/dev/null | awk '{print $2}')
                p99=$(grep "99%" "$TEMP_FILE" 2>/dev/null | awk '{print $2}')
                success="N/A"
                ;;
        esac

        # Save raw output
        cp "$TEMP_FILE" "$RESULTS_DIR/scaling_${conns}.txt"
        rm -f "$TEMP_FILE"

        # Determine status
        actual_rps=${actual_rps:-0}
        status="OK"
        if [[ "$actual_rps" -lt $((rps * 50 / 100)) ]]; then
            status="DEGRADED"
        fi

        printf "%-10s %-12s %-10s %-10s %-10s %-8s\n" \
            "$conns" "${actual_rps:-N/A}" "${p50:-N/A}" "${p99:-N/A}" "${success:-N/A}" "$status"

        # Add to JSON
        [[ "$FIRST" == true ]] && FIRST=false || echo "," >> "$JSON_FILE"
        cat >> "$JSON_FILE" << EOF
  {"connections": $conns, "target_rps": $rps, "actual_rps": ${actual_rps:-0}, "p50": "${p50:-N/A}", "p99": "${p99:-N/A}", "success": "${success:-N/A}", "status": "$status"}
EOF

        # Record to text
        echo "Connections: $conns, RPS: ${actual_rps:-N/A}, p50: ${p50:-N/A}, p99: ${p99:-N/A}, Status: $status" >> "$SCALING_FILE"

        # Brief cooldown
        sleep 2
    done

    # Close JSON
    echo '], "timestamp": "'"$(now_iso)"'"}' >> "$JSON_FILE"

    echo ""
    log_success "Scaling test complete"
}

# ============================================================================
# Connection Churn Test
# ============================================================================

run_churn_test() {
    print_section "Connection Churn Test"

    local CHURN_DURATION=${DURATION}
    local CONCURRENT=100
    local RPS=500

    log_info "Duration: ${CHURN_DURATION}s"
    log_info "Concurrent: $CONCURRENT"
    log_info "Rate: $RPS req/s (new connection each)"
    echo ""

    CHURN_FILE="$RESULTS_DIR/churn.txt"
    JSON_FILE="$RESULTS_DIR/churn.json"

    TEMP_FILE=$(mktemp)

    log_info "Running churn test (new connection per request)..."
    echo ""

    case "$LOAD_TEST_TOOL" in
        oha)
            oha -c "$CONCURRENT" -z "${CHURN_DURATION}s" -q "$RPS" \
                --disable-keepalive \
                -H "Host: $HOST" \
                $([[ "$SKIP_TLS_VERIFY" == true ]] && echo "--insecure") \
                "$ENDPOINT/ping" --no-tui > "$TEMP_FILE" 2>&1
            ;;
        wrk2)
            wrk2 -t8 -c"$CONCURRENT" -d"${CHURN_DURATION}s" -R"$RPS" --latency \
                -H "Connection: close" \
                -H "Host: $HOST" \
                "$ENDPOINT/ping" > "$TEMP_FILE" 2>&1
            ;;
        wrk)
            wrk -t8 -c"$CONCURRENT" -d"${CHURN_DURATION}s" --latency \
                -H "Connection: close" \
                -H "Host: $HOST" \
                "$ENDPOINT/ping" > "$TEMP_FILE" 2>&1
            ;;
    esac

    # Parse results
    case "$LOAD_TEST_TOOL" in
        oha)
            total=$(grep "Total:" "$TEMP_FILE" 2>/dev/null | awk '{print $2}')
            actual_rps=$(grep "Requests/sec:" "$TEMP_FILE" 2>/dev/null | awk '{print $2}')
            success=$(grep "Success rate:" "$TEMP_FILE" 2>/dev/null | awk '{print $2}')
            p99=$(grep "99.00%" "$TEMP_FILE" 2>/dev/null | awk '{print $2}')
            ;;
        wrk2|wrk)
            total=$(grep "requests in" "$TEMP_FILE" 2>/dev/null | awk '{print $1}')
            actual_rps=$(grep "Requests/sec:" "$TEMP_FILE" 2>/dev/null | awk '{print $2}')
            success="N/A"
            p99=$(grep "99%" "$TEMP_FILE" 2>/dev/null | awk '{print $2}')
            ;;
    esac

    # Save raw output
    cp "$TEMP_FILE" "$RESULTS_DIR/churn_raw.txt"
    rm -f "$TEMP_FILE"

    print_metric "Total requests" "${total:-N/A}"
    print_metric "Actual RPS" "${actual_rps:-N/A}"
    print_metric "Success rate" "${success:-N/A}"
    print_metric "p99 latency" "${p99:-N/A}"

    # Generate JSON
    cat > "$JSON_FILE" << EOF
{
  "test": "churn",
  "concurrent": $CONCURRENT,
  "target_rps": $RPS,
  "duration_sec": $CHURN_DURATION,
  "total_requests": ${total:-0},
  "actual_rps": "${actual_rps:-N/A}",
  "success_rate": "${success:-N/A}",
  "p99_latency": "${p99:-N/A}",
  "timestamp": "$(now_iso)"
}
EOF

    # Record to text
    cat > "$CHURN_FILE" << EOF
Connection Churn Test
=====================
Duration: ${CHURN_DURATION}s
Concurrent: $CONCURRENT
Target RPS: $RPS
Total requests: ${total:-N/A}
Actual RPS: ${actual_rps:-N/A}
Success rate: ${success:-N/A}
p99 latency: ${p99:-N/A}
EOF

    echo ""
    log_success "Churn test complete"
}

# ============================================================================
# Run Tests
# ============================================================================

case "$MODE" in
    scaling)
        run_scaling_test
        ;;
    churn)
        run_churn_test
        ;;
    all)
        run_scaling_test
        echo ""
        run_churn_test
        ;;
    *)
        log_error "Unknown mode: $MODE"
        echo "Use: scaling, churn, or all"
        exit 1
        ;;
esac

# ============================================================================
# Summary
# ============================================================================

print_section "Connection Tests Complete"

# Generate summary
SUMMARY_FILE="$OUTPUT_DIR/connection_summary_$TIMESTAMP.json"

# Extract scaling metrics if scaling test was run
SCALING_JSON="$RESULTS_DIR/scaling.json"
if [[ -f "$SCALING_JSON" ]] && command -v jq &>/dev/null; then
    # Get last level (max connections tested)
    MAX_CONN_TESTED=$(jq -r '.levels[-1].connections // 0' "$SCALING_JSON" 2>/dev/null)
    # Get max RPS achieved across all levels
    MAX_RPS_ACHIEVED=$(jq -r '[.levels[].actual_rps] | max // 0' "$SCALING_JSON" 2>/dev/null)
    # Get best (lowest) p50 latency
    BEST_P50=$(jq -r '.levels | map(select(.p50 != "N/A")) | sort_by(.p50 | gsub(" ms"; "") | tonumber) | .[0].p50 // "N/A"' "$SCALING_JSON" 2>/dev/null)
    # Get best (lowest) p99 latency
    BEST_P99=$(jq -r '.levels | map(select(.p99 != "N/A")) | sort_by(.p99 | gsub(" ms"; "") | tonumber) | .[0].p99 // "N/A"' "$SCALING_JSON" 2>/dev/null)
else
    MAX_CONN_TESTED=0
    MAX_RPS_ACHIEVED=0
    BEST_P50="N/A"
    BEST_P99="N/A"
fi

cat > "$SUMMARY_FILE" << EOF
{
  "test_type": "connection",
  "endpoint": "$ENDPOINT",
  "host": "$HOST",
  "timestamp": "$(now_iso)",
  "tool": "$LOAD_TEST_TOOL",
  "max_connections": $MAX_CONNECTIONS,
  "duration_per_level": $DURATION,
  "mode": "$MODE",
  "results_dir": "$RESULTS_DIR",
  "scaling": {
    "max_connections": ${MAX_CONN_TESTED:-0},
    "max_rps": ${MAX_RPS_ACHIEVED:-0},
    "best_p50": "${BEST_P50:-N/A}",
    "best_p99": "${BEST_P99:-N/A}"
  }
}
EOF

echo "Results saved to:"
echo "  Directory: $RESULTS_DIR"
echo "  Summary:   $SUMMARY_FILE"
echo ""

echo "$SUMMARY_FILE"
