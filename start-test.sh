#!/bin/bash
#
# start-test.sh - Generate HTTP traffic to fh-client using oha
#
# Usage: ./start-test.sh [options] [requests_per_second]
#
# Options:
#   -d, --duration <s>    Test duration in seconds (default: 30)
#   -c, --connections <n> Number of connections (default: auto)
#   --host <host>         Host header to use (default: api.test.local)
#   --path <path>         Path to request (default: /health)
#   --errors              Include error simulation (400, 500, 503)
#   --multi-route         Split traffic across multiple routes
#   --websockets <n>      Maintain N WebSocket connections during test
#   -q, --quiet           Minimal output (no TUI)
#
# Examples:
#   ./start-test.sh              # 100 req/s for 30s (default)
#   ./start-test.sh 1000         # 1000 req/s for 30s
#   ./start-test.sh 5000 -d 60   # 5000 req/s for 60s
#   ./start-test.sh --errors 500 # 500 req/s with error distribution
#   ./start-test.sh --multi-route --errors 1000  # Full mixed workload
#   ./start-test.sh --websockets 10 500  # 500 req/s + 10 WebSocket connections
#
# Press Ctrl+C to stop early.

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# Configuration defaults
PROXY_URL="http://localhost:8080"
HOST="api.test.local"
PATH_="/health"
RPS=100
DURATION=30
CONNECTIONS=""
QUIET=false
ERRORS=false
MULTI_ROUTE=false
WEBSOCKETS=0
WS_PIDS=()

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        -d|--duration)
            DURATION="$2"
            shift 2
            ;;
        -c|--connections)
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
        --errors)
            ERRORS=true
            shift
            ;;
        --multi-route)
            MULTI_ROUTE=true
            shift
            ;;
        --websockets)
            WEBSOCKETS="$2"
            shift 2
            ;;
        -q|--quiet)
            QUIET=true
            shift
            ;;
        -h|--help)
            head -25 "$0" | tail -24
            exit 0
            ;;
        -*)
            echo -e "${RED}Unknown option: $1${NC}"
            exit 1
            ;;
        *)
            RPS="$1"
            shift
            ;;
    esac
done

# Validate RPS
if ! [[ "$RPS" =~ ^[0-9]+$ ]] || [[ "$RPS" -lt 1 ]]; then
    echo -e "${RED}Error: Invalid requests per second: $RPS${NC}"
    exit 1
fi

# Auto-calculate connections if not specified
# Rule of thumb: connections = max(RPS / 25, 50), capped at 1000
if [[ -z "$CONNECTIONS" ]]; then
    CONNECTIONS=$((RPS / 25))
    [[ $CONNECTIONS -lt 50 ]] && CONNECTIONS=50
    [[ $CONNECTIONS -gt 1000 ]] && CONNECTIONS=1000
fi

# Check for oha
if ! command -v oha &>/dev/null; then
    echo -e "${RED}Error: oha not found${NC}"
    echo "Install with: brew install oha"
    echo "         or: cargo install oha"
    exit 1
fi

# Print header
echo -e "${BLUE}======================================${NC}"
echo -e "${BLUE}  FrontHouse Traffic Generator${NC}"
echo -e "${BLUE}======================================${NC}"
echo ""
echo -e "  Target:      ${CYAN}$PROXY_URL$PATH_${NC}"
echo -e "  Host:        ${CYAN}$HOST${NC}"
echo -e "  Rate:        ${CYAN}$RPS${NC} requests/second"
echo -e "  Duration:    ${CYAN}${DURATION}s${NC}"
echo -e "  Connections: ${CYAN}$CONNECTIONS${NC}"
if [[ "$MULTI_ROUTE" == true ]]; then
    echo -e "  Multi-route: ${GREEN}enabled${NC} (/health, /info, /ping)"
fi
if [[ "$ERRORS" == true ]]; then
    echo -e "  Errors:      ${GREEN}enabled${NC} (400, 500, 503)"
fi
if [[ "$WEBSOCKETS" -gt 0 ]]; then
    echo -e "  WebSockets:  ${CYAN}$WEBSOCKETS${NC} persistent connections"
fi
echo ""

# Check if proxy is reachable
echo -e "${YELLOW}Checking proxy connectivity...${NC}"
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" -H "Host: $HOST" "$PROXY_URL/health" 2>/dev/null || echo "000")
if [[ "$HTTP_CODE" == "000" ]]; then
    echo -e "${RED}Error: Cannot reach proxy at $PROXY_URL${NC}"
    echo -e "Make sure fh-client is running (./start-test-servers.sh)"
    exit 1
elif [[ "$HTTP_CODE" != "200" ]]; then
    echo -e "${YELLOW}Warning: Health check returned HTTP $HTTP_CODE${NC}"
fi
echo -e "${GREEN}Proxy is reachable${NC}"
echo ""

# Clear previous metrics for accurate test measurement
echo -e "${YELLOW}Clearing previous metrics...${NC}"
redis-cli DEL fh:metrics:total:requests \
    fh:metrics:total:status:1xx fh:metrics:total:status:2xx fh:metrics:total:status:3xx \
    fh:metrics:total:status:4xx fh:metrics:total:status:5xx fh:metrics:total:errors \
    fh:metrics:total:latency:sum fh:metrics:total:latency:count \
    fh:metrics:total:bytes:in fh:metrics:total:bytes:out > /dev/null 2>&1 || true
echo ""

# WebSocket connection management
start_websockets() {
    if [[ "$WEBSOCKETS" -le 0 ]]; then
        return 0
    fi

    if ! command -v websocat &>/dev/null; then
        echo -e "${YELLOW}Warning: websocat not found, skipping WebSocket test${NC}"
        echo -e "${YELLOW}Install with: brew install websocat${NC}"
        return 1
    fi

    echo -e "${CYAN}Starting $WEBSOCKETS WebSocket connections...${NC}"
    for i in $(seq 1 $WEBSOCKETS); do
        # Connect to /ws/hold endpoint which keeps connection alive
        # Use tail -f /dev/null to keep stdin open (websocat needs this in background)
        # Use host in URL (websocat -H doesn't work reliably for Host header)
        (tail -f /dev/null | websocat "ws://${HOST}:8080/ws/hold") &
        WS_PIDS+=($!)
    done
    sleep 0.5  # Brief pause to let connections establish
    echo -e "${GREEN}WebSocket connections established${NC}"
    return 0
}

cleanup_websockets() {
    if [[ ${#WS_PIDS[@]} -gt 0 ]]; then
        echo -e "${YELLOW}Closing WebSocket connections...${NC}"
        for pid in "${WS_PIDS[@]}"; do
            # Kill process group (negative PID) to get subshell and children
            kill -- -$pid 2>/dev/null || kill $pid 2>/dev/null || true
        done
        # Also cleanup any stray websocat processes for ws/hold
        pkill -f "websocat.*ws/hold" 2>/dev/null || true
        WS_PIDS=()
    fi
}

# Cleanup on exit
cleanup() {
    cleanup_websockets
    # Kill any remaining oha processes
    jobs -p | xargs -r kill 2>/dev/null || true
}
trap cleanup EXIT

# Build oha command
OHA_CMD="oha -c $CONNECTIONS -z ${DURATION}s -q $RPS -H \"Host: $HOST\" \"$PROXY_URL$PATH_\""

if [[ "$QUIET" == true ]]; then
    OHA_CMD="$OHA_CMD --no-tui"
fi

# Start WebSocket connections if requested (don't fail if websocat missing)
start_websockets || true

echo -e "${GREEN}Starting load test...${NC}"
echo -e "${YELLOW}Press Ctrl+C to stop${NC}"
echo ""

# Run oha
START_TIME=$(date +%s)

if [[ "$ERRORS" == true ]] && [[ "$MULTI_ROUTE" == true ]]; then
    # Full mixed workload: multiple routes + errors
    echo -e "${CYAN}Running full mixed workload (multi-route + errors)...${NC}"
    echo ""

    # Traffic distribution:
    # 40% /health, 20% /info, 10% /ping, 10% /error/400, 10% /error/500, 10% /error/503
    oha -c $((CONNECTIONS * 40 / 100)) -z ${DURATION}s -q $((RPS * 40 / 100)) \
        -H "Host: $HOST" "$PROXY_URL/health" --no-tui &
    oha -c $((CONNECTIONS * 20 / 100)) -z ${DURATION}s -q $((RPS * 20 / 100)) \
        -H "Host: $HOST" "$PROXY_URL/info" --no-tui &
    oha -c $((CONNECTIONS * 10 / 100)) -z ${DURATION}s -q $((RPS * 10 / 100)) \
        -H "Host: $HOST" "$PROXY_URL/ping" --no-tui &
    oha -c $((CONNECTIONS * 10 / 100)) -z ${DURATION}s -q $((RPS * 10 / 100)) \
        -H "Host: $HOST" "$PROXY_URL/error/400" --no-tui &
    oha -c $((CONNECTIONS * 10 / 100)) -z ${DURATION}s -q $((RPS * 10 / 100)) \
        -H "Host: $HOST" "$PROXY_URL/error/500" --no-tui &
    oha -c $((CONNECTIONS * 10 / 100)) -z ${DURATION}s -q $((RPS * 10 / 100)) \
        -H "Host: $HOST" "$PROXY_URL/error/503" --no-tui &

    wait 2>/dev/null || true

elif [[ "$MULTI_ROUTE" == true ]]; then
    # Multi-route without errors
    echo -e "${CYAN}Running multi-route workload...${NC}"
    echo ""

    # Traffic distribution: 50% /health, 30% /info, 20% /ping
    oha -c $((CONNECTIONS * 50 / 100)) -z ${DURATION}s -q $((RPS * 50 / 100)) \
        -H "Host: $HOST" "$PROXY_URL/health" --no-tui &
    oha -c $((CONNECTIONS * 30 / 100)) -z ${DURATION}s -q $((RPS * 30 / 100)) \
        -H "Host: $HOST" "$PROXY_URL/info" --no-tui &
    oha -c $((CONNECTIONS * 20 / 100)) -z ${DURATION}s -q $((RPS * 20 / 100)) \
        -H "Host: $HOST" "$PROXY_URL/ping" --no-tui &

    wait 2>/dev/null || true

elif [[ "$ERRORS" == true ]]; then
    # Errors without multi-route
    echo -e "${CYAN}Running workload with error distribution...${NC}"
    echo ""

    # Traffic distribution: 70% /health, 10% /error/400, 10% /error/500, 10% /error/503
    oha -c $((CONNECTIONS * 70 / 100)) -z ${DURATION}s -q $((RPS * 70 / 100)) \
        -H "Host: $HOST" "$PROXY_URL/health" --no-tui &
    oha -c $((CONNECTIONS * 10 / 100)) -z ${DURATION}s -q $((RPS * 10 / 100)) \
        -H "Host: $HOST" "$PROXY_URL/error/400" --no-tui &
    oha -c $((CONNECTIONS * 10 / 100)) -z ${DURATION}s -q $((RPS * 10 / 100)) \
        -H "Host: $HOST" "$PROXY_URL/error/500" --no-tui &
    oha -c $((CONNECTIONS * 10 / 100)) -z ${DURATION}s -q $((RPS * 10 / 100)) \
        -H "Host: $HOST" "$PROXY_URL/error/503" --no-tui &

    wait 2>/dev/null || true

else
    # Single endpoint test
    if [[ "$QUIET" == true ]]; then
        oha -c $CONNECTIONS -z ${DURATION}s -q $RPS \
            -H "Host: $HOST" \
            "$PROXY_URL$PATH_" --no-tui
    else
        oha -c $CONNECTIONS -z ${DURATION}s -q $RPS \
            -H "Host: $HOST" \
            "$PROXY_URL$PATH_"
    fi
fi

END_TIME=$(date +%s)
ACTUAL_DURATION=$((END_TIME - START_TIME))

echo ""
echo -e "${BLUE}======================================${NC}"
echo -e "${BLUE}  Test Complete${NC}"
echo -e "${BLUE}======================================${NC}"
echo ""

# Show Redis metrics
echo -e "${CYAN}Metrics from Redis:${NC}"
TOTAL=$(redis-cli GET fh:metrics:total:requests 2>/dev/null || echo "0")
STATUS_1XX=$(redis-cli GET fh:metrics:total:status:1xx 2>/dev/null || echo "0")
STATUS_2XX=$(redis-cli GET fh:metrics:total:status:2xx 2>/dev/null || echo "0")
STATUS_3XX=$(redis-cli GET fh:metrics:total:status:3xx 2>/dev/null || echo "0")
STATUS_4XX=$(redis-cli GET fh:metrics:total:status:4xx 2>/dev/null || echo "0")
STATUS_5XX=$(redis-cli GET fh:metrics:total:status:5xx 2>/dev/null || echo "0")
ERRORS_COUNT=$(redis-cli GET fh:metrics:total:errors 2>/dev/null || echo "0")

# Handle null values
[[ "$TOTAL" == "" ]] && TOTAL="0"
[[ "$STATUS_1XX" == "" ]] && STATUS_1XX="0"
[[ "$STATUS_2XX" == "" ]] && STATUS_2XX="0"
[[ "$STATUS_3XX" == "" ]] && STATUS_3XX="0"
[[ "$STATUS_4XX" == "" ]] && STATUS_4XX="0"
[[ "$STATUS_5XX" == "" ]] && STATUS_5XX="0"
[[ "$ERRORS_COUNT" == "" ]] && ERRORS_COUNT="0"

echo -e "  Total requests: ${GREEN}$TOTAL${NC}"
echo ""
echo -e "  Status codes:"
[[ "$STATUS_1XX" != "0" ]] && echo -e "    1xx:          ${CYAN}$STATUS_1XX${NC}"
echo -e "    2xx:          ${GREEN}$STATUS_2XX${NC}"
[[ "$STATUS_3XX" != "0" ]] && echo -e "    3xx:          ${CYAN}$STATUS_3XX${NC}"
echo -e "    4xx:          ${YELLOW}$STATUS_4XX${NC}"
echo -e "    5xx:          ${RED}$STATUS_5XX${NC}"
echo ""
echo -e "  Errors:         ${RED}$ERRORS_COUNT${NC}"

# Show WebSocket metrics if we ran WebSocket tests
if [[ "$WEBSOCKETS" -gt 0 ]]; then
    echo ""
    echo -e "${CYAN}WebSocket gauges (current):${NC}"
    # Aggregate WebSocket connections from all instances
    WS_TOTAL=0
    for key in $(redis-cli KEYS "fh:metrics:instance:*:websockets" 2>/dev/null); do
        val=$(redis-cli GET "$key" 2>/dev/null || echo "0")
        [[ "$val" == "" ]] && val="0"
        WS_TOTAL=$((WS_TOTAL + val))
    done
    echo -e "  Active WS:      ${CYAN}$WS_TOTAL${NC}"
fi

if [[ "$ACTUAL_DURATION" -gt 0 ]] && [[ "$TOTAL" != "0" ]]; then
    ACTUAL_RPS=$((TOTAL / ACTUAL_DURATION))
    echo ""
    echo -e "  Actual RPS:     ${CYAN}$ACTUAL_RPS${NC} (from Redis)"
fi
echo ""
