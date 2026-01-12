#!/bin/bash
#
# run-loadtest.sh - Full load testing automation for FrontHouse
#
# Usage: ./run-loadtest.sh [--skip-build] [--rps <target>] [--duration <seconds>]
#
# This script:
#   1. Builds the Go test backends
#   2. Rebuilds fh-client in release mode
#   3. Sets up Redis test data
#   4. Starts backends and proxy
#   5. Runs load tests with oha/wrk
#   6. Cleans up all processes
#
# Prerequisites:
#   - Redis running on localhost:6379
#   - oha installed (brew install oha) - preferred
#   - Go installed
#   - Rust toolchain installed

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
PID_FILE="$SCRIPT_DIR/.loadtest-pids"

# Defaults
SKIP_BUILD=false
TARGET_RPS=10000
DURATION=60
MODE="single"  # single, ramp, mixed, stress

# Parse arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        --skip-build)
            SKIP_BUILD=true
            shift
            ;;
        --rps)
            TARGET_RPS="$2"
            shift 2
            ;;
        --duration)
            DURATION="$2"
            shift 2
            ;;
        --ramp)
            MODE="ramp"
            shift
            ;;
        --mixed)
            MODE="mixed"
            shift
            ;;
        --stress)
            MODE="stress"
            shift
            ;;
        -h|--help)
            echo "Usage: $0 [options]"
            echo ""
            echo "Options:"
            echo "  --skip-build      Skip building backends and proxy"
            echo "  --rps <n>         Target requests per second (default: 10000)"
            echo "  --duration <s>    Test duration in seconds (default: 60)"
            echo "  --ramp            Run ramp-up test (1K to 15K RPS)"
            echo "  --mixed           Run mixed workload test"
            echo "  --stress          Run stress test (20K RPS)"
            echo ""
            exit 0
            ;;
        *)
            echo -e "${RED}Unknown option: $1${NC}"
            exit 1
            ;;
    esac
done

# Cleanup function
cleanup() {
    echo ""
    echo -e "${YELLOW}Cleaning up...${NC}"

    if [[ -f "$PID_FILE" ]]; then
        while read -r pid; do
            if kill -0 "$pid" 2>/dev/null; then
                echo -e "  Stopping PID $pid..."
                kill "$pid" 2>/dev/null || true
            fi
        done < "$PID_FILE"
        rm -f "$PID_FILE"
    fi

    # Kill by name as backup
    pkill -f "backend-go.*--port 800[12]" 2>/dev/null || true
    pkill -f "fh-client" 2>/dev/null || true

    echo -e "${GREEN}Cleanup complete.${NC}"
}

trap cleanup EXIT

# Print header
echo -e "${BLUE}======================================${NC}"
echo -e "${BLUE}  FrontHouse Load Test Runner${NC}"
echo -e "${BLUE}======================================${NC}"
echo ""

# Check dependencies
echo -e "${YELLOW}Checking dependencies...${NC}"

for cmd in redis-cli go cargo; do
    if ! command -v $cmd &>/dev/null; then
        echo -e "${RED}Error: $cmd not found${NC}"
        exit 1
    fi
    echo -e "  ${GREEN}$cmd${NC} - OK"
done

# Check for load testing tool (prefer oha, then wrk2, fallback to wrk)
TOOL=""
USE_RATE_LIMIT=false
if command -v oha &>/dev/null; then
    TOOL="oha"
    USE_RATE_LIMIT=true
    echo -e "  ${GREEN}oha${NC} - OK (constant arrival rate)"
elif command -v wrk2 &>/dev/null; then
    TOOL="wrk2"
    USE_RATE_LIMIT=true
    echo -e "  ${GREEN}wrk2${NC} - OK (constant arrival rate)"
elif command -v wrk &>/dev/null; then
    TOOL="wrk"
    echo -e "  ${YELLOW}wrk${NC} - OK (open-loop, install oha for rate limiting)"
else
    echo -e "${RED}Error: No load testing tool found${NC}"
    echo "Install with: brew install oha"
    exit 1
fi
echo ""

# Check Redis
echo -e "${YELLOW}Checking Redis...${NC}"
if ! redis-cli ping &>/dev/null; then
    echo -e "${RED}Error: Redis is not running${NC}"
    exit 1
fi
echo -e "  ${GREEN}Redis is running${NC}"
echo ""

# Set file descriptor limit
echo -e "${YELLOW}Setting file descriptor limit...${NC}"
ulimit -n 65536 2>/dev/null || echo -e "  ${YELLOW}Warning: Could not set ulimit (may need sudo)${NC}"
echo -e "  Current limit: $(ulimit -n)"
echo ""

# Initialize PID file
> "$PID_FILE"

# Build Go backends
if [[ "$SKIP_BUILD" == false ]]; then
    echo -e "${YELLOW}Building Go test backends...${NC}"
    cd "$SCRIPT_DIR/backend-go"
    go build -o backend-go
    echo -e "  ${GREEN}Build complete${NC}"
    cd "$SCRIPT_DIR"
    echo ""
fi

# Build fh-client
if [[ "$SKIP_BUILD" == false ]]; then
    echo -e "${YELLOW}Building fh-client (release mode)...${NC}"
    cd "$PROJECT_DIR/fh-client"
    cargo build --release 2>&1 | tail -3
    echo -e "  ${GREEN}Build complete${NC}"
    cd "$SCRIPT_DIR"
    echo ""
fi

# Setup Redis test data
echo -e "${YELLOW}Setting up Redis test data...${NC}"
cd "$PROJECT_DIR/fh-test-backend"
if [[ -x "./setup-redis.sh" ]]; then
    ./setup-redis.sh --clean 2>/dev/null || true
    ./setup-redis.sh
    echo -e "  ${GREEN}Test data loaded${NC}"
fi
cd "$SCRIPT_DIR"
echo ""

# Start Go backends
echo -e "${YELLOW}Starting Go backends...${NC}"

"$SCRIPT_DIR/backend-go/backend-go" --port 8081 --name backend-1 &
BACKEND1_PID=$!
echo "$BACKEND1_PID" >> "$PID_FILE"
echo -e "  ${GREEN}backend-1 started (PID: $BACKEND1_PID)${NC}"

"$SCRIPT_DIR/backend-go/backend-go" --port 8082 --name backend-2 &
BACKEND2_PID=$!
echo "$BACKEND2_PID" >> "$PID_FILE"
echo -e "  ${GREEN}backend-2 started (PID: $BACKEND2_PID)${NC}"

sleep 1
echo ""

# Start fh-client
echo -e "${YELLOW}Starting fh-client proxy...${NC}"
cd "$PROJECT_DIR/fh-client"
RUST_LOG=warn ./target/release/fh-client &
PROXY_PID=$!
echo "$PROXY_PID" >> "$PID_FILE"
echo -e "  ${GREEN}fh-client started (PID: $PROXY_PID)${NC}"
cd "$SCRIPT_DIR"

# Wait for proxy to be ready
sleep 2

# Verify everything is working
echo ""
echo -e "${YELLOW}Verifying setup...${NC}"
HEALTH=$(curl -s -o /dev/null -w "%{http_code}" -H "Host: api.test.local" http://localhost:8080/health)
if [[ "$HEALTH" == "200" ]]; then
    echo -e "  ${GREEN}Proxy is healthy${NC}"
else
    echo -e "${RED}Error: Proxy health check failed (HTTP $HEALTH)${NC}"
    exit 1
fi
echo ""

# Create results directory
RESULTS_DIR="$SCRIPT_DIR/results/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$RESULTS_DIR"

# Run load test based on mode
echo -e "${BLUE}======================================${NC}"
echo -e "${GREEN}Starting load test (mode: $MODE)${NC}"
echo -e "${BLUE}======================================${NC}"
echo ""

case "$MODE" in
    single)
        echo -e "  Target:   ${CYAN}$TARGET_RPS RPS${NC}"
        echo -e "  Duration: ${CYAN}${DURATION}s${NC}"
        echo ""

        if [[ "$TOOL" == "oha" ]]; then
            oha -c 400 -z ${DURATION}s -q $TARGET_RPS \
                -H "Host: api.test.local" \
                http://localhost:8080/health --no-tui | tee "$RESULTS_DIR/single_${TARGET_RPS}rps.txt"
        elif [[ "$TOOL" == "wrk2" ]]; then
            wrk2 -t8 -c400 -d${DURATION}s -R$TARGET_RPS --latency \
                -H "Host: api.test.local" \
                http://localhost:8080/health | tee "$RESULTS_DIR/single_${TARGET_RPS}rps.txt"
        else
            CONNS=$((TARGET_RPS / 50))
            [[ $CONNS -lt 10 ]] && CONNS=10
            [[ $CONNS -gt 1000 ]] && CONNS=1000
            wrk -t8 -c$CONNS -d${DURATION}s --latency \
                -H "Host: api.test.local" \
                http://localhost:8080/health | tee "$RESULTS_DIR/single_${TARGET_RPS}rps.txt"
        fi
        ;;

    ramp)
        echo "Running ramp-up test..."
        echo ""
        "$SCRIPT_DIR/ramp-test.sh" api.test.local
        ;;

    mixed)
        echo -e "  Target:   ${CYAN}$TARGET_RPS RPS${NC}"
        echo -e "  Duration: ${CYAN}${DURATION}s${NC}"
        echo -e "  Workload: ${CYAN}Mixed (health, ping, API endpoints)${NC}"
        echo ""

        # Note: oha doesn't support Lua scripts, so for mixed mode we use wrk
        if [[ "$TOOL" == "oha" ]]; then
            echo -e "${YELLOW}Note: Mixed workload using single endpoint (oha doesn't support Lua)${NC}"
            oha -c 400 -z ${DURATION}s -q $TARGET_RPS \
                -H "Host: api.test.local" \
                http://localhost:8080/health --no-tui | tee "$RESULTS_DIR/mixed_${TARGET_RPS}rps.txt"
        elif [[ "$TOOL" == "wrk2" ]]; then
            wrk2 -t8 -c400 -d${DURATION}s -R$TARGET_RPS --latency \
                -s "$SCRIPT_DIR/mixed.lua" \
                http://localhost:8080 | tee "$RESULTS_DIR/mixed_${TARGET_RPS}rps.txt"
        else
            CONNS=$((TARGET_RPS / 50))
            [[ $CONNS -lt 10 ]] && CONNS=10
            [[ $CONNS -gt 1000 ]] && CONNS=1000
            wrk -t8 -c$CONNS -d${DURATION}s --latency \
                -s "$SCRIPT_DIR/mixed.lua" \
                http://localhost:8080 | tee "$RESULTS_DIR/mixed_${TARGET_RPS}rps.txt"
        fi
        ;;

    stress)
        echo -e "  Target:   ${CYAN}20000 RPS (stress test)${NC}"
        echo -e "  Duration: ${CYAN}${DURATION}s${NC}"
        echo ""

        if [[ "$TOOL" == "oha" ]]; then
            oha -c 600 -z ${DURATION}s -q 20000 \
                -H "Host: api.test.local" \
                http://localhost:8080/health --no-tui | tee "$RESULTS_DIR/stress_20000rps.txt"
        elif [[ "$TOOL" == "wrk2" ]]; then
            wrk2 -t12 -c600 -d${DURATION}s -R20000 --latency \
                -H "Host: api.test.local" \
                http://localhost:8080/health | tee "$RESULTS_DIR/stress_20000rps.txt"
        else
            wrk -t12 -c600 -d${DURATION}s --latency \
                -H "Host: api.test.local" \
                http://localhost:8080/health | tee "$RESULTS_DIR/stress_20000rps.txt"
        fi
        ;;
esac

echo ""
echo -e "${BLUE}======================================${NC}"
echo -e "${GREEN}Load test complete!${NC}"
echo -e "${BLUE}======================================${NC}"
echo ""
echo -e "Results saved to: ${CYAN}$RESULTS_DIR${NC}"
echo ""

# Show quick stats
echo "Quick stats from Redis:"
echo -e "  Total requests: ${CYAN}$(redis-cli GET fh:metrics:total:requests 2>/dev/null || echo 'N/A')${NC}"
echo -e "  2xx responses:  ${CYAN}$(redis-cli GET fh:metrics:total:status:2xx 2>/dev/null || echo 'N/A')${NC}"
echo -e "  5xx responses:  ${CYAN}$(redis-cli GET fh:metrics:total:status:5xx 2>/dev/null || echo 'N/A')${NC}"
echo ""
