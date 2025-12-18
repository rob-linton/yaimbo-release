#!/bin/bash
#
# start-test-servers.sh - Start the complete FrontHouse test environment
#
# Usage: ./start-test-servers.sh
#
# This script starts:
#   - backend-1 (Dart test server on port 8001)
#   - backend-2 (Dart test server on port 8002)
#   - fh-client (Rust proxy on port 8080)
#
# Press Ctrl+C to stop all processes.

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PID_FILE="$SCRIPT_DIR/.test-pids"

# Cleanup function
cleanup() {
    echo ""
    echo -e "${YELLOW}Shutting down test environment...${NC}"

    if [[ -f "$PID_FILE" ]]; then
        while read -r pid; do
            if kill -0 "$pid" 2>/dev/null; then
                echo -e "  Stopping PID $pid..."
                kill "$pid" 2>/dev/null || true
            fi
        done < "$PID_FILE"
        rm -f "$PID_FILE"
    fi

    # Also kill any lingering processes by name
    pkill -f "server.dart.*--port 800[12]" 2>/dev/null || true
    pkill -f "fh-client" 2>/dev/null || true

    echo -e "${GREEN}Test environment stopped.${NC}"
    exit 0
}

trap cleanup SIGINT SIGTERM EXIT

# Print header
echo -e "${BLUE}======================================${NC}"
echo -e "${BLUE}  FrontHouse Test Environment${NC}"
echo -e "${BLUE}======================================${NC}"
echo ""

# Check dependencies
echo -e "${YELLOW}Checking dependencies...${NC}"

if ! command -v redis-cli &>/dev/null; then
    echo -e "${RED}Error: redis-cli not found. Please install Redis.${NC}"
    exit 1
fi

if ! command -v dart &>/dev/null; then
    echo -e "${RED}Error: dart not found. Please install Dart SDK.${NC}"
    exit 1
fi

if ! command -v cargo &>/dev/null; then
    echo -e "${RED}Error: cargo not found. Please install Rust toolchain.${NC}"
    exit 1
fi

echo -e "  ${GREEN}redis-cli${NC} - OK"
echo -e "  ${GREEN}dart${NC} - OK"
echo -e "  ${GREEN}cargo${NC} - OK"
echo ""

# Check Redis is running
echo -e "${YELLOW}Checking Redis...${NC}"
if ! redis-cli ping &>/dev/null; then
    echo -e "${RED}Error: Redis is not running. Please start Redis first.${NC}"
    echo -e "  Try: ${BLUE}redis-server${NC}"
    exit 1
fi
echo -e "  ${GREEN}Redis is running${NC}"
echo ""

# Initialize PID file
> "$PID_FILE"

# Setup Redis test data
echo -e "${YELLOW}Setting up Redis test data...${NC}"
cd "$SCRIPT_DIR/fh-test-backend"
if [[ -x "./setup-redis.sh" ]]; then
    ./setup-redis.sh --clean
    ./setup-redis.sh
    echo -e "  ${GREEN}Test data loaded${NC}"
else
    echo -e "${RED}Error: setup-redis.sh not found or not executable${NC}"
    exit 1
fi
echo ""

# Install Dart dependencies if needed
echo -e "${YELLOW}Checking Dart dependencies...${NC}"
if [[ ! -d ".dart_tool" ]]; then
    echo -e "  Running dart pub get..."
    dart pub get
fi
echo -e "  ${GREEN}Dart dependencies OK${NC}"
echo ""

# Start backend-1
echo -e "${YELLOW}Starting backend-1 on port 8001...${NC}"
dart run bin/server.dart --port 8001 --name backend-1 &
BACKEND1_PID=$!
echo "$BACKEND1_PID" >> "$PID_FILE"
echo -e "  ${GREEN}backend-1 started (PID: $BACKEND1_PID)${NC}"

# Start backend-2
echo -e "${YELLOW}Starting backend-2 on port 8002...${NC}"
dart run bin/server.dart --port 8002 --name backend-2 &
BACKEND2_PID=$!
echo "$BACKEND2_PID" >> "$PID_FILE"
echo -e "  ${GREEN}backend-2 started (PID: $BACKEND2_PID)${NC}"

# Wait for backends to start
sleep 2

# Build fh-client
echo ""
echo -e "${YELLOW}Building fh-client (release mode)...${NC}"
cd "$SCRIPT_DIR/fh-client"
cargo build --release 2>&1 | tail -1
echo -e "  ${GREEN}Build complete${NC}"

# Start fh-client
echo ""
echo -e "${YELLOW}Starting fh-client proxy on port 8080...${NC}"
RUST_LOG=info ./target/release/fh-client &
PROXY_PID=$!
echo "$PROXY_PID" >> "$PID_FILE"
echo -e "  ${GREEN}fh-client started (PID: $PROXY_PID)${NC}"

# Wait for proxy to start
sleep 2

# Print summary
echo ""
echo -e "${BLUE}======================================${NC}"
echo -e "${GREEN}Test environment is running!${NC}"
echo -e "${BLUE}======================================${NC}"
echo ""
echo -e "  ${GREEN}backend-1${NC}  http://localhost:8001"
echo -e "  ${GREEN}backend-2${NC}  http://localhost:8002"
echo -e "  ${GREEN}fh-client${NC}  http://localhost:8080"
echo ""
echo -e "Test domains:"
echo -e "  ${BLUE}test.local${NC}      -> backend-1 (single)"
echo -e "  ${BLUE}api.test.local${NC}  -> backend-1 + backend-2 (load balanced)"
echo ""
echo -e "Test credentials:"
echo -e "  Tenant: ${BLUE}test${NC}"
echo -e "  Password: ${BLUE}changeme${NC}"
echo ""
echo -e "${YELLOW}Press Ctrl+C to stop all processes${NC}"
echo ""

# Wait for any process to exit
wait
