#!/bin/bash
#
# start-test.sh - Generate HTTP traffic to fh-client for testing metrics
#
# Usage: ./start-test.sh [requests_per_second]
#
# Examples:
#   ./start-test.sh        # 1 request per second (default)
#   ./start-test.sh 10     # 10 requests per second
#   ./start-test.sh 100    # 100 requests per second
#
# Press Ctrl+C to stop and show summary.

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Configuration
PROXY_URL="http://localhost:8080"
RPS="${1:-1}"  # Requests per second, default 1

# Validate RPS
if ! [[ "$RPS" =~ ^[0-9]+$ ]] || [[ "$RPS" -lt 1 ]]; then
    echo -e "${RED}Error: Invalid requests per second: $RPS${NC}"
    echo "Usage: $0 [requests_per_second]"
    exit 1
fi

# Calculate sleep interval (in seconds, with decimals)
if [[ "$RPS" -ge 1 ]]; then
    INTERVAL=$(echo "scale=6; 1 / $RPS" | bc)
else
    INTERVAL=1
fi

# Hosts to test (weighted)
HOSTS=(
    "test.local" "test.local" "test.local" "test.local"
    "api.test.local" "api.test.local" "api.test.local"
    "unknown.local"           # Non-existent domain -> 404
    "bad-backend.test.local"  # Routes to dead backend -> 502/504
)

# Paths to test (weighted - more common paths appear multiple times)
PATHS=(
    "/health" "/health" "/health"
    "/ping" "/ping"
    "/" "/"
    "/api/test"
    "/api/v1/users"
    "/api/v1/data"
    "/api/v1/metrics"
    "/static/style.css"
    "/static/script.js"
    "/unknown/path"           # 404 - path not found
    "/error/400"              # 400 Bad Request
    "/error/401"              # 401 Unauthorized
    "/error/403"              # 403 Forbidden
    "/error/404"              # 404 Not Found
    "/error/500"              # 500 Internal Server Error
    "/error/502"              # 502 Bad Gateway
    "/error/503"              # 503 Service Unavailable
    "/redirect"               # 301/302 Redirect
)

# Methods (weighted - mostly GET)
METHODS=(
    "GET" "GET" "GET" "GET" "GET" "GET" "GET" "GET"
    "POST" "POST"
    "PUT"
    "DELETE"
)

# Counters
REQUEST_COUNT=0
SUCCESS_COUNT=0
ERROR_COUNT=0
STATUS_2XX=0
STATUS_3XX=0
STATUS_4XX=0
STATUS_5XX=0
START_TIME=$(date +%s)

# Cleanup function
cleanup() {
    local END_TIME=$(date +%s)
    local DURATION=$((END_TIME - START_TIME))

    echo ""
    echo -e "${BLUE}======================================${NC}"
    echo -e "${BLUE}  Traffic Generation Summary${NC}"
    echo -e "${BLUE}======================================${NC}"
    echo ""
    echo -e "  Duration:     ${CYAN}${DURATION}s${NC}"
    echo -e "  Total:        ${CYAN}${REQUEST_COUNT}${NC} requests"
    echo -e "  Target rate:  ${CYAN}${RPS}${NC} req/s"
    if [[ "$DURATION" -gt 0 ]]; then
        local ACTUAL_RPS=$((REQUEST_COUNT / DURATION))
        echo -e "  Actual rate:  ${CYAN}${ACTUAL_RPS}${NC} req/s"
    fi
    echo ""
    echo -e "  ${GREEN}2xx:${NC} $STATUS_2XX"
    echo -e "  ${YELLOW}3xx:${NC} $STATUS_3XX"
    echo -e "  ${YELLOW}4xx:${NC} $STATUS_4XX"
    echo -e "  ${RED}5xx:${NC} $STATUS_5XX"
    echo -e "  ${RED}Errors:${NC} $ERROR_COUNT (connection failures)"
    echo ""

    exit 0
}

trap cleanup SIGINT SIGTERM

# Print header
echo -e "${BLUE}======================================${NC}"
echo -e "${BLUE}  FrontHouse Traffic Generator${NC}"
echo -e "${BLUE}======================================${NC}"
echo ""
echo -e "  Target:     ${CYAN}$PROXY_URL${NC}"
echo -e "  Rate:       ${CYAN}$RPS${NC} requests/second"
echo -e "  Interval:   ${CYAN}${INTERVAL}s${NC}"
echo ""

# Check if proxy is reachable
echo -e "${YELLOW}Checking proxy connectivity...${NC}"
if ! curl -s -o /dev/null -w "%{http_code}" -H "Host: api.test.local" "$PROXY_URL/health" &>/dev/null; then
    echo -e "${RED}Warning: Cannot reach proxy at $PROXY_URL${NC}"
    echo -e "Make sure fh-client is running (./start-test-servers.sh)"
    echo ""
fi

echo -e "${GREEN}Starting traffic generation...${NC}"
echo -e "${YELLOW}Press Ctrl+C to stop${NC}"
echo ""

# Progress update interval (every N requests)
PROGRESS_INTERVAL=10
if [[ "$RPS" -ge 50 ]]; then
    PROGRESS_INTERVAL=100
elif [[ "$RPS" -ge 10 ]]; then
    PROGRESS_INTERVAL=50
fi

# Main loop
while true; do
    # Random host
    HOST=${HOSTS[$RANDOM % ${#HOSTS[@]}]}

    # Random path
    PATH_=${PATHS[$RANDOM % ${#PATHS[@]}]}

    # Random method
    METHOD=${METHODS[$RANDOM % ${#METHODS[@]}]}

    # Make request
    HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" \
        -X "$METHOD" \
        -H "Host: $HOST" \
        -H "User-Agent: fh-test-traffic/1.0" \
        --max-time 5 \
        "$PROXY_URL$PATH_" 2>/dev/null) || HTTP_CODE="000"

    REQUEST_COUNT=$((REQUEST_COUNT + 1))

    # Categorize response
    case "$HTTP_CODE" in
        2*)
            STATUS_2XX=$((STATUS_2XX + 1))
            SUCCESS_COUNT=$((SUCCESS_COUNT + 1))
            ;;
        3*)
            STATUS_3XX=$((STATUS_3XX + 1))
            SUCCESS_COUNT=$((SUCCESS_COUNT + 1))
            ;;
        4*)
            STATUS_4XX=$((STATUS_4XX + 1))
            SUCCESS_COUNT=$((SUCCESS_COUNT + 1))
            ;;
        5*)
            STATUS_5XX=$((STATUS_5XX + 1))
            ;;
        000)
            ERROR_COUNT=$((ERROR_COUNT + 1))
            ;;
    esac

    # Progress update
    if [[ $((REQUEST_COUNT % PROGRESS_INTERVAL)) -eq 0 ]]; then
        ELAPSED=$(($(date +%s) - START_TIME))
        if [[ "$ELAPSED" -gt 0 ]]; then
            CURRENT_RPS=$((REQUEST_COUNT / ELAPSED))
            echo -e "${CYAN}[$REQUEST_COUNT]${NC} ${GREEN}2xx:$STATUS_2XX${NC} ${YELLOW}4xx:$STATUS_4XX${NC} ${RED}5xx:$STATUS_5XX err:$ERROR_COUNT${NC} (${CURRENT_RPS} req/s)"
        else
            echo -e "${CYAN}[$REQUEST_COUNT]${NC} ${GREEN}2xx:$STATUS_2XX${NC} ${YELLOW}4xx:$STATUS_4XX${NC} ${RED}5xx:$STATUS_5XX err:$ERROR_COUNT${NC}"
        fi
    fi

    # Sleep for rate limiting
    sleep "$INTERVAL"
done
