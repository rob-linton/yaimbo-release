#!/bin/bash
#
# connection-test.sh - Connection scaling tests for FrontHouse
#
# Tests concurrent connection handling rather than RPS throughput.
# Assumes backends and proxy are already running (use run-loadtest.sh first).
#
# Usage: ./connection-test.sh [mode] [options]
#
# Modes:
#   --http        HTTP connection scaling (100 -> 10000 concurrent)
#   --websocket   WebSocket connection scaling (50 -> 5000 concurrent)
#   --churn       Rapid connect/disconnect cycles
#   --all         Run all test modes
#
# Options:
#   --max N       Maximum connections to test (default: 5000)
#   --duration N  Duration per level in seconds (default: 30)
#   --host HOST   Host header (default: api.test.local)
#
# Prerequisites:
#   - oha installed (brew install oha)
#   - websocat installed (brew install websocat)
#   - Backends and proxy running (use run-loadtest.sh first)

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# Configuration
HOST="api.test.local"
PROXY_URL="http://localhost:8080"
WS_URL="ws://localhost:8080"
MAX_CONNECTIONS=5000
DURATION=30
MODE=""

# PID tracking for WebSocket clients
WS_PIDS=()

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        --http)
            MODE="http"
            shift
            ;;
        --websocket|--ws)
            MODE="websocket"
            shift
            ;;
        --churn)
            MODE="churn"
            shift
            ;;
        --all)
            MODE="all"
            shift
            ;;
        --max)
            MAX_CONNECTIONS="$2"
            shift 2
            ;;
        --duration)
            DURATION="$2"
            shift 2
            ;;
        --host)
            HOST="$2"
            shift 2
            ;;
        -h|--help)
            echo "Usage: $0 [mode] [options]"
            echo ""
            echo "Modes:"
            echo "  --http        HTTP connection scaling test"
            echo "  --websocket   WebSocket connection scaling test"
            echo "  --churn       Connection churn test (rapid connect/disconnect)"
            echo "  --all         Run all test modes"
            echo ""
            echo "Options:"
            echo "  --max N       Maximum connections (default: 5000)"
            echo "  --duration N  Duration per level in seconds (default: 30)"
            echo "  --host HOST   Host header (default: api.test.local)"
            echo ""
            echo "Prerequisites:"
            echo "  - Start backends/proxy first: ./run-loadtest.sh --skip-build"
            echo "  - Or manually start fh-client and backend-go"
            echo ""
            exit 0
            ;;
        *)
            echo -e "${RED}Unknown option: $1${NC}"
            exit 1
            ;;
    esac
done

if [[ -z "$MODE" ]]; then
    echo -e "${RED}Error: No mode specified${NC}"
    echo "Use --http, --websocket, --churn, or --all"
    echo "Run with -h for help"
    exit 1
fi

# Cleanup function
cleanup_ws() {
    if [[ ${#WS_PIDS[@]} -gt 0 ]]; then
        echo -ne "  Closing ${#WS_PIDS[@]} WebSocket connections..."
        for pid in "${WS_PIDS[@]}"; do
            kill "$pid" 2>/dev/null || true
        done
        WS_PIDS=()
        echo " done"
    fi
    # Cleanup any stray websocat processes
    pkill -f "websocat.*ws://localhost:8080" 2>/dev/null || true
}

trap cleanup_ws EXIT

# Print header
echo -e "${BLUE}======================================${NC}"
echo -e "${BLUE}  FrontHouse Connection Scaling Test${NC}"
echo -e "${BLUE}======================================${NC}"
echo ""

# Check dependencies
echo -e "${YELLOW}Checking dependencies...${NC}"

MISSING=false
if ! command -v oha &>/dev/null; then
    echo -e "  ${RED}oha${NC} - NOT FOUND (brew install oha)"
    MISSING=true
else
    echo -e "  ${GREEN}oha${NC} - OK"
fi

if ! command -v websocat &>/dev/null; then
    echo -e "  ${RED}websocat${NC} - NOT FOUND (brew install websocat)"
    MISSING=true
else
    echo -e "  ${GREEN}websocat${NC} - OK"
fi

if ! command -v redis-cli &>/dev/null; then
    echo -e "  ${RED}redis-cli${NC} - NOT FOUND"
    MISSING=true
else
    echo -e "  ${GREEN}redis-cli${NC} - OK"
fi

if [[ "$MISSING" == true ]]; then
    echo ""
    echo -e "${RED}Missing dependencies. Please install them first.${NC}"
    exit 1
fi
echo ""

# Check proxy is running
echo -e "${YELLOW}Checking proxy connectivity...${NC}"
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" -H "Host: $HOST" "$PROXY_URL/health" 2>/dev/null || echo "000")
if [[ "$HTTP_CODE" != "200" ]]; then
    echo -e "${RED}Error: Proxy not responding (HTTP $HTTP_CODE)${NC}"
    echo "Start the environment first: ./run-loadtest.sh --skip-build"
    exit 1
fi
echo -e "  ${GREEN}Proxy is healthy${NC}"

# Check WebSocket
WS_TEST=$(echo "ping" | timeout 2 websocat -n1 -H "Host: $HOST" "$WS_URL/ws/hold" 2>/dev/null || echo "FAIL")
if [[ "$WS_TEST" == *"pong"* ]]; then
    echo -e "  ${GREEN}WebSocket is working${NC}"
else
    echo -e "  ${YELLOW}Warning: WebSocket test returned: $WS_TEST${NC}"
fi
echo ""

# Set file descriptor limit
ulimit -n 65536 2>/dev/null || true
echo -e "  File descriptor limit: ${CYAN}$(ulimit -n)${NC}"
echo ""

# Create results directory
RESULTS_DIR="./results/conn-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$RESULTS_DIR"
echo -e "  Results: ${CYAN}$RESULTS_DIR${NC}"
echo ""

# ============================================================================
# Helper Functions
# ============================================================================

# Get total connections from Redis (aggregates all instances)
get_http_gauge() {
    local total=0
    for key in $(redis-cli KEYS "fh:metrics:instance:*:connections" 2>/dev/null); do
        val=$(redis-cli GET "$key" 2>/dev/null || echo "0")
        total=$((total + val))
    done
    echo "$total"
}

# Get WebSocket gauge from Redis
get_ws_gauge() {
    local total=0
    for key in $(redis-cli KEYS "fh:metrics:instance:*:websockets" 2>/dev/null); do
        val=$(redis-cli GET "$key" 2>/dev/null || echo "0")
        total=$((total + val))
    done
    echo "$total"
}

# ============================================================================
# HTTP Connection Scaling Test
# ============================================================================
run_http_test() {
    echo -e "${BLUE}======================================${NC}"
    echo -e "${GREEN}HTTP Connection Scaling Test${NC}"
    echo -e "${BLUE}======================================${NC}"
    echo ""

    # Connection levels
    local LEVELS=(100 500 1000 2000 5000)
    if [[ "$MAX_CONNECTIONS" -ge 10000 ]]; then
        LEVELS=(100 500 1000 2000 5000 10000)
    fi

    echo -e "  Max:      ${CYAN}$MAX_CONNECTIONS${NC} connections"
    echo -e "  Duration: ${CYAN}${DURATION}s${NC} per level"
    echo -e "  Levels:   ${CYAN}${LEVELS[*]}${NC}"
    echo ""

    # Results file
    local RESULTS_FILE="$RESULTS_DIR/http_scaling.txt"
    echo "HTTP Connection Scaling Test" > "$RESULTS_FILE"
    echo "============================" >> "$RESULTS_FILE"
    echo "Timestamp: $(date)" >> "$RESULTS_FILE"
    echo "" >> "$RESULTS_FILE"

    # Header
    printf "%-10s %-12s %-10s %-10s %-10s %-8s\n" "Conns" "RPS" "p50" "p99" "Gauge" "Status"
    printf "%-10s %-12s %-10s %-10s %-10s %-8s\n" "-----" "---" "---" "---" "-----" "------"

    for conns in "${LEVELS[@]}"; do
        if [[ "$conns" -gt "$MAX_CONNECTIONS" ]]; then
            break
        fi

        # Use low RPS to keep connections open (connection-focused, not throughput)
        local rps=$((conns * 2))

        # Run oha
        local OUTPUT="$RESULTS_DIR/http_${conns}.txt"
        oha -c "$conns" -z "${DURATION}s" -q "$rps" \
            -H "Host: $HOST" \
            "$PROXY_URL/health" --no-tui > "$OUTPUT" 2>&1

        # Parse results
        local actual_rps=$(grep "Requests/sec:" "$OUTPUT" 2>/dev/null | awk '{print $2}' | cut -d'.' -f1)
        local p50=$(grep "50.00%" "$OUTPUT" 2>/dev/null | awk '{print $2}')
        local p99=$(grep "99.00%" "$OUTPUT" 2>/dev/null | awk '{print $2}')

        # Check gauge (post-test, connections may have closed)
        local gauge=$(get_http_gauge)

        # Determine status
        local status="OK"
        if [[ -z "$actual_rps" ]] || [[ "$actual_rps" == "0" ]]; then
            status="FAIL"
        fi

        printf "%-10s %-12s %-10s %-10s %-10s %-8s\n" \
            "$conns" "${actual_rps:-N/A}" "${p50:-N/A}" "${p99:-N/A}" "$gauge" "$status"

        # Record to file
        echo "Connections: $conns" >> "$RESULTS_FILE"
        echo "  RPS: ${actual_rps:-N/A}" >> "$RESULTS_FILE"
        echo "  p50: ${p50:-N/A}" >> "$RESULTS_FILE"
        echo "  p99: ${p99:-N/A}" >> "$RESULTS_FILE"
        echo "  Gauge: $gauge" >> "$RESULTS_FILE"
        echo "" >> "$RESULTS_FILE"

        # Brief cooldown
        sleep 2
    done

    echo ""
    echo -e "Results: ${CYAN}$RESULTS_FILE${NC}"
}

# ============================================================================
# WebSocket Connection Scaling Test
# ============================================================================
run_websocket_test() {
    echo -e "${BLUE}======================================${NC}"
    echo -e "${GREEN}WebSocket Connection Scaling Test${NC}"
    echo -e "${BLUE}======================================${NC}"
    echo ""

    # WebSocket levels (lower than HTTP)
    local LEVELS=(50 100 250 500 1000)
    if [[ "$MAX_CONNECTIONS" -ge 2000 ]]; then
        LEVELS=(50 100 250 500 1000 2000)
    fi
    if [[ "$MAX_CONNECTIONS" -ge 5000 ]]; then
        LEVELS=(50 100 250 500 1000 2000 5000)
    fi

    echo -e "  Max:      ${CYAN}$MAX_CONNECTIONS${NC} connections"
    echo -e "  Duration: ${CYAN}${DURATION}s${NC} per level"
    echo -e "  Levels:   ${CYAN}${LEVELS[*]}${NC}"
    echo ""

    # Results file
    local RESULTS_FILE="$RESULTS_DIR/websocket_scaling.txt"
    echo "WebSocket Connection Scaling Test" > "$RESULTS_FILE"
    echo "==================================" >> "$RESULTS_FILE"
    echo "Timestamp: $(date)" >> "$RESULTS_FILE"
    echo "" >> "$RESULTS_FILE"

    # Header
    printf "%-10s %-10s %-10s %-12s %-8s\n" "Target" "Opened" "Gauge" "Accuracy" "Status"
    printf "%-10s %-10s %-10s %-12s %-8s\n" "------" "------" "-----" "--------" "------"

    for target in "${LEVELS[@]}"; do
        if [[ "$target" -gt "$MAX_CONNECTIONS" ]]; then
            break
        fi

        # Clear previous connections
        WS_PIDS=()

        echo -ne "  Opening $target connections..."

        # Spawn WebSocket clients in batches
        local batch=50
        local opened=0

        while [[ "$opened" -lt "$target" ]]; do
            local remaining=$((target - opened))
            local count=$((remaining < batch ? remaining : batch))

            for i in $(seq 1 $count); do
                # Keep connection alive with periodic pings
                (
                    while true; do
                        echo "ping"
                        sleep 5
                    done
                ) | timeout $((DURATION + 10)) websocat -n \
                    -H "Host: $HOST" \
                    "$WS_URL/ws/hold" 2>/dev/null &
                WS_PIDS+=($!)
            done

            opened=$((opened + count))
            sleep 0.1
        done

        echo " done"

        # Wait for connections to establish
        sleep 2

        # Count actual opened connections
        local actual=${#WS_PIDS[@]}

        # Read gauge
        local gauge=$(get_ws_gauge)

        # Calculate accuracy
        local accuracy="N/A"
        if [[ "$target" -gt 0 ]] && [[ "$gauge" -gt 0 ]]; then
            accuracy="$((gauge * 100 / target))%"
        fi

        # Determine status
        local status="OK"
        if [[ "$gauge" -lt $((target * 70 / 100)) ]]; then
            status="LOW"
        elif [[ "$gauge" -gt $((target * 130 / 100)) ]]; then
            status="HIGH"
        fi

        printf "%-10s %-10s %-10s %-12s %-8s\n" \
            "$target" "$actual" "$gauge" "$accuracy" "$status"

        # Record to file
        echo "Target: $target" >> "$RESULTS_FILE"
        echo "  Opened: $actual" >> "$RESULTS_FILE"
        echo "  Gauge: $gauge" >> "$RESULTS_FILE"
        echo "  Accuracy: $accuracy" >> "$RESULTS_FILE"
        echo "  Status: $status" >> "$RESULTS_FILE"
        echo "" >> "$RESULTS_FILE"

        # Hold for duration
        echo -ne "  Holding for ${DURATION}s..."
        sleep "$DURATION"
        echo " done"

        # Check final gauge
        local final_gauge=$(get_ws_gauge)
        echo -e "  Final gauge: ${CYAN}$final_gauge${NC}"

        # Cleanup
        cleanup_ws

        # Wait for gauge to clear
        sleep 3
        local post_gauge=$(get_ws_gauge)
        if [[ "$post_gauge" -le 5 ]]; then
            echo -e "  ${GREEN}[PASS]${NC} Gauge cleared after close"
        else
            echo -e "  ${YELLOW}[WARN]${NC} Gauge still $post_gauge after close"
        fi

        echo ""
        sleep 2
    done

    echo -e "Results: ${CYAN}$RESULTS_FILE${NC}"
}

# ============================================================================
# Connection Churn Test
# ============================================================================
run_churn_test() {
    echo -e "${BLUE}======================================${NC}"
    echo -e "${GREEN}Connection Churn Test${NC}"
    echo -e "${BLUE}======================================${NC}"
    echo ""

    local CHURN_DURATION=60
    local CONCURRENT=100
    local RPS=500

    echo -e "  Duration:   ${CYAN}${CHURN_DURATION}s${NC}"
    echo -e "  Concurrent: ${CYAN}$CONCURRENT${NC}"
    echo -e "  Rate:       ${CYAN}$RPS${NC} req/s (new connection each)"
    echo ""

    # Results file
    local RESULTS_FILE="$RESULTS_DIR/churn_test.txt"
    echo "Connection Churn Test" > "$RESULTS_FILE"
    echo "=====================" >> "$RESULTS_FILE"
    echo "Timestamp: $(date)" >> "$RESULTS_FILE"
    echo "" >> "$RESULTS_FILE"

    # Initial gauge
    local initial=$(get_http_gauge)
    echo -e "Initial gauge: ${CYAN}$initial${NC}"

    echo -e "${YELLOW}Running churn test (new connection per request)...${NC}"
    echo ""

    # Run oha with keep-alive disabled
    local OUTPUT="$RESULTS_DIR/churn_raw.txt"
    oha -c "$CONCURRENT" -z "${CHURN_DURATION}s" -q "$RPS" \
        --disable-keepalive \
        -H "Host: $HOST" \
        "$PROXY_URL/health" --no-tui > "$OUTPUT" 2>&1

    # Parse results
    local total=$(grep "Total:" "$OUTPUT" 2>/dev/null | awk '{print $2}')
    local actual_rps=$(grep "Requests/sec:" "$OUTPUT" 2>/dev/null | awk '{print $2}')
    local success=$(grep "Success rate:" "$OUTPUT" 2>/dev/null | awk '{print $2}')
    local p99=$(grep "99.00%" "$OUTPUT" 2>/dev/null | awk '{print $2}')

    echo "Results:"
    echo -e "  Total requests: ${CYAN}${total:-N/A}${NC}"
    echo -e "  Actual RPS:     ${CYAN}${actual_rps:-N/A}${NC}"
    echo -e "  Success rate:   ${CYAN}${success:-N/A}${NC}"
    echo -e "  p99 latency:    ${CYAN}${p99:-N/A}${NC}"

    # Post-test gauge
    sleep 2
    local final=$(get_http_gauge)
    echo -e "  Final gauge:    ${CYAN}$final${NC}"

    if [[ "$final" -le 5 ]]; then
        echo -e "  ${GREEN}[PASS]${NC} Gauge near zero after churn"
    else
        echo -e "  ${YELLOW}[WARN]${NC} Gauge unexpectedly high: $final"
    fi

    # Record
    echo "Total: $total" >> "$RESULTS_FILE"
    echo "RPS: $actual_rps" >> "$RESULTS_FILE"
    echo "Success: $success" >> "$RESULTS_FILE"
    echo "p99: $p99" >> "$RESULTS_FILE"
    echo "Initial gauge: $initial" >> "$RESULTS_FILE"
    echo "Final gauge: $final" >> "$RESULTS_FILE"

    echo ""
    echo -e "Results: ${CYAN}$RESULTS_FILE${NC}"
}

# ============================================================================
# Main Execution
# ============================================================================

echo -e "${BLUE}======================================${NC}"
echo -e "${GREEN}Starting tests (mode: $MODE)${NC}"
echo -e "${BLUE}======================================${NC}"
echo ""

case "$MODE" in
    http)
        run_http_test
        ;;
    websocket)
        run_websocket_test
        ;;
    churn)
        run_churn_test
        ;;
    all)
        run_http_test
        echo ""
        run_websocket_test
        echo ""
        run_churn_test
        ;;
esac

echo ""
echo -e "${BLUE}======================================${NC}"
echo -e "${GREEN}Connection tests complete!${NC}"
echo -e "${BLUE}======================================${NC}"
echo ""
echo -e "Results saved to: ${CYAN}$RESULTS_DIR${NC}"
echo ""

# Final Redis stats
echo "Final Redis Stats:"
echo -e "  Total requests: ${CYAN}$(redis-cli GET fh:metrics:total:requests 2>/dev/null || echo 'N/A')${NC}"
echo -e "  2xx responses:  ${CYAN}$(redis-cli GET fh:metrics:total:status:2xx 2>/dev/null || echo 'N/A')${NC}"
echo -e "  HTTP gauge:     ${CYAN}$(get_http_gauge)${NC}"
echo -e "  WS gauge:       ${CYAN}$(get_ws_gauge)${NC}"
echo ""
