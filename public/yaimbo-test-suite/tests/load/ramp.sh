#!/usr/bin/env bash
#
# tests/load/ramp.sh - Progressive Load Ramp Test
#
# Runs a progressive ramp-up test from 1K to 15K RPS to identify
# the breaking point of the system.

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
DURATION_PER_LEVEL=30
COOLDOWN=10

# RPS levels for ramp test
LEVELS=(1000 2000 3000 5000 7500 10000 12000 15000)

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
        --help|-h)
            echo "Yaimbo Ramp Load Test"
            echo ""
            echo "Usage: $0 --endpoint <url> [options]"
            echo ""
            echo "Options:"
            echo "  --endpoint, -e <url>    Target endpoint (required)"
            echo "  --host <host>           Host header"
            echo "  --output, -o <dir>      Output directory"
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
    exit 1
fi

if ! check_load_test_tool; then
    log_error "No load testing tool found"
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
# Run Ramp Test
# ============================================================================

print_header "Ramp Load Test"

log_info "Endpoint: $ENDPOINT"
log_info "Host: $HOST"
log_info "Levels: ${LEVELS[*]} RPS"
log_info "Duration per level: ${DURATION_PER_LEVEL}s"
log_info "Cooldown between levels: ${COOLDOWN}s"
log_info "Tool: $LOAD_TEST_TOOL"
echo ""

RESULTS_FILE="$OUTPUT_DIR/ramp_$(date +%Y%m%d_%H%M%S).txt"
JSON_FILE="${RESULTS_FILE%.txt}.json"

# Print header
printf "%-10s %-12s %-10s %-10s %-8s\n" "Target" "Actual RPS" "p50" "p99" "Status" | tee "$RESULTS_FILE"
printf "%-10s %-12s %-10s %-10s %-8s\n" "------" "----------" "---" "---" "------" | tee -a "$RESULTS_FILE"

# Initialize JSON
echo '{"tool": "'$LOAD_TEST_TOOL'", "levels": [' > "$JSON_FILE"

FIRST=true
MAX_RPS=0
BREAKING_POINT=""

for rps in "${LEVELS[@]}"; do
    # Calculate connections
    conns=$((rps / 25))
    [[ $conns -lt 50 ]] && conns=50
    [[ $conns -gt 400 ]] && conns=400

    # Run test
    TEMP_FILE=$(mktemp)

    case "$LOAD_TEST_TOOL" in
        oha)
            oha -c "$conns" -z "${DURATION_PER_LEVEL}s" -q "$rps" \
                -H "Host: $HOST" \
                -H "User-Agent: $USER_AGENT" \
                "$ENDPOINT/ping" --no-tui > "$TEMP_FILE" 2>&1
            ;;
        wrk2)
            wrk2 -t8 -c"$conns" -d"${DURATION_PER_LEVEL}s" -R"$rps" --latency \
                -H "Host: $HOST" \
                -H "User-Agent: $USER_AGENT" \
                "$ENDPOINT/ping" > "$TEMP_FILE" 2>&1
            ;;
        wrk)
            adjusted_conns=$((rps / 50))
            [[ $adjusted_conns -gt 400 ]] && adjusted_conns=400
            wrk -t8 -c"$adjusted_conns" -d"${DURATION_PER_LEVEL}s" --latency \
                -H "Host: $HOST" \
                -H "User-Agent: $USER_AGENT" \
                "$ENDPOINT/ping" > "$TEMP_FILE" 2>&1
            ;;
    esac

    # Parse results
    case "$LOAD_TEST_TOOL" in
        oha)
            actual_rps=$(grep "Requests/sec:" "$TEMP_FILE" 2>/dev/null | awk '{print $2}' | cut -d'.' -f1)
            p50=$(grep "50.00%" "$TEMP_FILE" 2>/dev/null | awk '{print $2}')
            p99=$(grep "99.00%" "$TEMP_FILE" 2>/dev/null | awk '{print $2}')
            ;;
        wrk2|wrk)
            actual_rps=$(grep "Requests/sec:" "$TEMP_FILE" 2>/dev/null | awk '{print $2}' | cut -d'.' -f1)
            p50=$(grep "50%" "$TEMP_FILE" 2>/dev/null | awk '{print $2}')
            p99=$(grep "99%" "$TEMP_FILE" 2>/dev/null | awk '{print $2}')
            ;;
    esac

    rm -f "$TEMP_FILE"

    # Determine status
    actual_rps=${actual_rps:-0}
    status="OK"
    achieved_pct=$((actual_rps * 100 / rps))

    if [[ $achieved_pct -lt 80 ]]; then
        status="DEGRADED"
        if [[ -z "$BREAKING_POINT" ]]; then
            BREAKING_POINT=$rps
        fi
    fi

    if [[ $actual_rps -gt $MAX_RPS ]]; then
        MAX_RPS=$actual_rps
    fi

    # Print result
    printf "%-10s %-12s %-10s %-10s %-8s\n" \
        "${rps}" "${actual_rps:-N/A}" "${p50:-N/A}" "${p99:-N/A}" "$status" | tee -a "$RESULTS_FILE"

    # Add to JSON
    if [[ "$FIRST" == true ]]; then
        FIRST=false
    else
        echo "," >> "$JSON_FILE"
    fi

    cat >> "$JSON_FILE" << EOF
  {
    "target_rps": $rps,
    "actual_rps": ${actual_rps:-0},
    "p50": "${p50:-N/A}",
    "p99": "${p99:-N/A}",
    "status": "$status"
  }
EOF

    # Cooldown
    if [[ $rps -ne ${LEVELS[-1]} ]]; then
        echo -ne "  Cooldown ${COOLDOWN}s...\r"
        sleep $COOLDOWN
    fi
done

# Close JSON
cat >> "$JSON_FILE" << EOF
],
  "summary": {
    "max_rps": $MAX_RPS,
    "breaking_point": ${BREAKING_POINT:-null},
    "timestamp": "$(now_iso)"
  }
}
EOF

# ============================================================================
# Summary
# ============================================================================

echo ""
print_section "Ramp Test Complete"

print_metric "Max sustained RPS" "$MAX_RPS"
if [[ -n "$BREAKING_POINT" ]]; then
    print_metric "Breaking point" "${BREAKING_POINT} RPS"
else
    print_metric "Breaking point" "Not reached"
fi

echo ""
echo "Results saved to:"
echo "  Raw:  $RESULTS_FILE"
echo "  JSON: $JSON_FILE"
