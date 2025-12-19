#!/bin/bash
#
# start-test.sh - Generate HTTP traffic to fh-client using oha
#
# Usage: ./start-test.sh [options] [requests_per_second]
#
# Options:
#   -d, --duration <s>   Test duration in seconds (default: 30)
#   -c, --connections <n> Number of connections (default: auto)
#   --host <host>        Host header to use (default: api.test.local)
#   --path <path>        Path to request (default: /health)
#   --errors             Include error simulation paths
#   -q, --quiet          Minimal output (no TUI)
#
# Examples:
#   ./start-test.sh           # 100 req/s for 30s (default)
#   ./start-test.sh 1000      # 1000 req/s for 30s
#   ./start-test.sh 5000 -d 60  # 5000 req/s for 60s
#   ./start-test.sh --errors 500  # 500 req/s with error paths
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
        -q|--quiet)
            QUIET=true
            shift
            ;;
        -h|--help)
            head -20 "$0" | tail -19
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
redis-cli DEL fh:metrics:total:requests fh:metrics:total:status:2xx fh:metrics:total:status:4xx fh:metrics:total:status:5xx fh:metrics:total:errors > /dev/null 2>&1 || true
echo ""

# Build oha command
OHA_CMD="oha -c $CONNECTIONS -z ${DURATION}s -q $RPS -H \"Host: $HOST\" \"$PROXY_URL$PATH_\""

if [[ "$QUIET" == true ]]; then
    OHA_CMD="$OHA_CMD --no-tui"
fi

echo -e "${GREEN}Starting load test...${NC}"
echo -e "${YELLOW}Press Ctrl+C to stop${NC}"
echo ""

# Run oha
START_TIME=$(date +%s)

if [[ "$ERRORS" == true ]]; then
    # Run multiple oha instances for different endpoints
    echo -e "${CYAN}Running mixed workload with error paths...${NC}"
    echo ""

    # Main traffic (80%)
    MAIN_RPS=$((RPS * 80 / 100))
    ERROR_RPS=$((RPS * 20 / 100))

    # Run main traffic
    oha -c $((CONNECTIONS * 80 / 100)) -z ${DURATION}s -q $MAIN_RPS \
        -H "Host: $HOST" \
        "$PROXY_URL/health" --no-tui &
    MAIN_PID=$!

    # Run error traffic (various error endpoints)
    oha -c $((CONNECTIONS * 20 / 100)) -z ${DURATION}s -q $ERROR_RPS \
        -H "Host: $HOST" \
        "$PROXY_URL/error/500" --no-tui &
    ERROR_PID=$!

    # Wait for both
    wait $MAIN_PID $ERROR_PID 2>/dev/null || true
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
STATUS_2XX=$(redis-cli GET fh:metrics:total:status:2xx 2>/dev/null || echo "0")
STATUS_4XX=$(redis-cli GET fh:metrics:total:status:4xx 2>/dev/null || echo "0")
STATUS_5XX=$(redis-cli GET fh:metrics:total:status:5xx 2>/dev/null || echo "0")
ERRORS_COUNT=$(redis-cli GET fh:metrics:total:errors 2>/dev/null || echo "0")

# Handle null values
[[ "$TOTAL" == "" ]] && TOTAL="0"
[[ "$STATUS_2XX" == "" ]] && STATUS_2XX="0"
[[ "$STATUS_4XX" == "" ]] && STATUS_4XX="0"
[[ "$STATUS_5XX" == "" ]] && STATUS_5XX="0"
[[ "$ERRORS_COUNT" == "" ]] && ERRORS_COUNT="0"

echo -e "  Total requests: ${GREEN}$TOTAL${NC}"
echo -e "  2xx responses:  ${GREEN}$STATUS_2XX${NC}"
echo -e "  4xx responses:  ${YELLOW}$STATUS_4XX${NC}"
echo -e "  5xx responses:  ${RED}$STATUS_5XX${NC}"
echo -e "  Errors:         ${RED}$ERRORS_COUNT${NC}"

if [[ "$ACTUAL_DURATION" -gt 0 ]] && [[ "$TOTAL" != "0" ]]; then
    ACTUAL_RPS=$((TOTAL / ACTUAL_DURATION))
    echo ""
    echo -e "  Actual RPS:     ${CYAN}$ACTUAL_RPS${NC} (from Redis)"
fi
echo ""
