#!/bin/bash
#
# ramp-test.sh - Run load tests at increasing RPS levels
#
# Usage: ./ramp-test.sh [host]
#
# Supports: oha (preferred), wrk2, or wrk (fallback)
#   - oha:  Constant arrival rate, modern Rust tool (brew install oha)
#   - wrk2: Constant arrival rate (doesn't work on Apple Silicon)
#   - wrk:  Open-loop testing (sends as fast as possible)

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

# Configuration
HOST="${1:-api.test.local}"
PROXY_URL="http://localhost:8080"
DURATION="30s"
CONNECTIONS=400
COOLDOWN=10

# Create results directory
RESULTS_DIR="./results/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$RESULTS_DIR"

echo -e "${BLUE}======================================${NC}"
echo -e "${BLUE}  FrontHouse Ramp-Up Load Test${NC}"
echo -e "${BLUE}======================================${NC}"
echo ""
echo -e "  Host:        ${CYAN}$HOST${NC}"
echo -e "  Proxy:       ${CYAN}$PROXY_URL${NC}"
echo -e "  Duration:    ${CYAN}$DURATION${NC} per level"
echo -e "  Connections: ${CYAN}$CONNECTIONS${NC}"
echo -e "  Results:     ${CYAN}$RESULTS_DIR${NC}"
echo ""

# Check for load testing tool (prefer oha, then wrk2, fallback to wrk)
TOOL=""
USE_RATE_LIMIT=false
if command -v oha &>/dev/null; then
    TOOL="oha"
    USE_RATE_LIMIT=true
    echo -e "  ${GREEN}Using oha (constant arrival rate)${NC}"
elif command -v wrk2 &>/dev/null; then
    TOOL="wrk2"
    USE_RATE_LIMIT=true
    echo -e "  ${GREEN}Using wrk2 (constant arrival rate)${NC}"
elif command -v wrk &>/dev/null; then
    TOOL="wrk"
    echo -e "  ${YELLOW}Using wrk (open-loop - install oha for rate limiting)${NC}"
else
    echo -e "${RED}Error: No load testing tool found${NC}"
    echo "Install with: brew install oha"
    exit 1
fi

# Verify proxy is running
echo -e "${YELLOW}Checking proxy connectivity...${NC}"
if ! curl -s -o /dev/null -w "%{http_code}" -H "Host: $HOST" "$PROXY_URL/health" | grep -q "200"; then
    echo -e "${RED}Warning: Proxy may not be running or not returning 200${NC}"
    echo "Make sure fh-client and backends are running"
fi
echo ""

# RPS levels to test
RPS_LEVELS=(1000 2000 3000 5000 7500 10000 12000 15000)

echo -e "${GREEN}Starting ramp-up test...${NC}"
echo ""

for rps in "${RPS_LEVELS[@]}"; do
    echo -e "${BLUE}=== Testing ${CYAN}$rps RPS${BLUE} ===${NC}"

    OUTPUT_FILE="$RESULTS_DIR/${rps}rps.txt"

    if [[ "$TOOL" == "oha" ]]; then
        # oha with constant arrival rate
        oha -c $CONNECTIONS -z $DURATION -q $rps \
            -H "Host: $HOST" \
            "$PROXY_URL/health" --no-tui > "$OUTPUT_FILE" 2>&1
    elif [[ "$TOOL" == "wrk2" ]]; then
        # wrk2 with constant arrival rate
        wrk2 -t8 -c$CONNECTIONS -d$DURATION -R$rps --latency \
            -H "Host: $HOST" \
            "$PROXY_URL/health" > "$OUTPUT_FILE" 2>&1
    else
        # wrk open-loop (adjust connections to approximate RPS)
        CONNS=$((rps / 50))
        [[ $CONNS -lt 10 ]] && CONNS=10
        [[ $CONNS -gt 1000 ]] && CONNS=1000
        wrk -t8 -c$CONNS -d$DURATION --latency \
            -H "Host: $HOST" \
            "$PROXY_URL/health" > "$OUTPUT_FILE" 2>&1
    fi

    # Extract key metrics from output (tool-specific parsing)
    if [[ "$TOOL" == "oha" ]]; then
        ACTUAL_RPS=$(grep "Requests/sec:" "$OUTPUT_FILE" | awk '{print $2}' || echo "N/A")
        P50=$(grep "50.00%" "$OUTPUT_FILE" | awk '{print $2}' || echo "N/A")
        P99=$(grep "99.00%" "$OUTPUT_FILE" | awk '{print $2}' || echo "N/A")
        ERRORS=$(grep -E "Error distribution|Status code distribution" "$OUTPUT_FILE" | head -1 || echo "")
    else
        ACTUAL_RPS=$(grep "Requests/sec:" "$OUTPUT_FILE" | awk '{print $2}' || echo "N/A")
        P50=$(grep "50.000%" "$OUTPUT_FILE" | awk '{print $2}' || echo "N/A")
        P99=$(grep "99.000%" "$OUTPUT_FILE" | awk '{print $2}' || echo "N/A")
        ERRORS=$(grep -E "Socket errors|Non-2xx" "$OUTPUT_FILE" || echo "")
    fi

    echo -e "  Actual RPS: ${CYAN}$ACTUAL_RPS${NC}"
    echo -e "  p50:        ${CYAN}$P50${NC}"
    echo -e "  p99:        ${CYAN}$P99${NC}"
    if [[ -n "$ERRORS" ]]; then
        echo -e "  ${RED}Errors:     $ERRORS${NC}"
    fi
    echo ""

    # Cooldown between tests
    if [[ "$rps" != "${RPS_LEVELS[-1]}" ]]; then
        echo -e "${YELLOW}Cooling down for ${COOLDOWN}s...${NC}"
        sleep $COOLDOWN
    fi
done

echo -e "${BLUE}======================================${NC}"
echo -e "${GREEN}Ramp-up test complete!${NC}"
echo -e "${BLUE}======================================${NC}"
echo ""
echo -e "Results saved to: ${CYAN}$RESULTS_DIR${NC}"
echo ""
echo "Summary of all levels:"
echo ""
printf "%-8s %-12s %-10s %-10s\n" "Target" "Actual" "p50" "p99"
printf "%-8s %-12s %-10s %-10s\n" "------" "------" "---" "---"

for rps in "${RPS_LEVELS[@]}"; do
    FILE="$RESULTS_DIR/${rps}rps.txt"
    if [[ -f "$FILE" ]]; then
        if [[ "$TOOL" == "oha" ]]; then
            ACTUAL=$(grep "Requests/sec:" "$FILE" | awk '{print $2}' || echo "N/A")
            P50=$(grep "50.00%" "$FILE" | awk '{print $2}' || echo "N/A")
            P99=$(grep "99.00%" "$FILE" | awk '{print $2}' || echo "N/A")
        else
            ACTUAL=$(grep "Requests/sec:" "$FILE" | awk '{print $2}' || echo "N/A")
            P50=$(grep "50.000%" "$FILE" | awk '{print $2}' || echo "N/A")
            P99=$(grep "99.000%" "$FILE" | awk '{print $2}' || echo "N/A")
        fi
        printf "%-8s %-12s %-10s %-10s\n" "$rps" "$ACTUAL" "$P50" "$P99"
    fi
done
echo ""
