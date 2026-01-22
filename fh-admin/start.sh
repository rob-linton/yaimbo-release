#!/bin/bash

# FrontHouse Admin Dashboard Startup Script
# Starts the Dart backend server and Flutter web app

set -e

cd "$(dirname "$0")"

# Load environment variables from .env file if it exists
if [ -f .env ]; then
    set -a  # automatically export all variables
    source .env
    set +a
fi

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Default values
REDIS_URL="${REDIS_URL:-redis://127.0.0.1:6379}"
PORT="${PORT:-8888}"
DEV_MODE="${DEV_MODE:-true}"

# Parse arguments
while [[ $# -gt 0 ]]; do
  case $1 in
    --redis=*)
      REDIS_URL="${1#*=}"
      shift
      ;;
    --port=*)
      PORT="${1#*=}"
      shift
      ;;
    --dev)
      DEV_MODE="true"
      shift
      ;;
    --help|-h)
      echo "Usage: ./start.sh [options]"
      echo ""
      echo "Options:"
      echo "  --redis=URL           Redis connection string (default: redis://127.0.0.1:6379)"
      echo "  --port=PORT           Server port (default: 8888)"
      echo "  --dev                 Development mode (hot reload Flutter, separate backend)"
      echo "  -h, --help            Show this help"
      echo ""
      echo "Environment variables:"
      echo "  REDIS_URL             Redis connection string"
      echo "  PORT                  Server port"
      echo "  DEV_MODE              Set to 'true' for development mode"
      echo "  LICENSE_PORTAL_URL    License portal URL (default: http://localhost:8090 in dev)"
      echo "  VERSION_CHECK_URL     Version check URL (default: http://localhost:8090/api/version in dev)"
      echo ""
      echo "You can also set variables in a .env file in this directory."
      echo ""
      echo "Note: The Claude API key for AI Assistant is configured via the admin UI,"
      echo "      not environment variables. Navigate to AI Assistant as super-admin."
      exit 0
      ;;
    *)
      echo -e "${RED}Unknown option: $1${NC}"
      exit 1
      ;;
  esac
done

echo -e "${GREEN}Yaimbo Admin Dashboard${NC}"
echo "================================"

# Check dependencies
echo -e "${YELLOW}Checking dependencies...${NC}"

if ! command -v flutter &> /dev/null; then
    echo -e "${RED}Flutter is not installed. Please install Flutter first.${NC}"
    exit 1
fi

if ! command -v dart &> /dev/null; then
    echo -e "${RED}Dart is not installed. Please install Dart first.${NC}"
    exit 1
fi

# Check if Redis is running
if ! command -v redis-cli &> /dev/null; then
    echo -e "${YELLOW}Warning: redis-cli not found. Cannot verify Redis connection.${NC}"
else
    REDIS_HOST=$(echo $REDIS_URL | sed -E 's|redis://([^:]+):.*|\1|')
    REDIS_PORT=$(echo $REDIS_URL | sed -E 's|redis://[^:]+:([0-9]+).*|\1|')
    if ! redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" ping &> /dev/null; then
        echo -e "${RED}Cannot connect to Redis at $REDIS_URL${NC}"
        echo -e "${YELLOW}Please ensure Redis is running.${NC}"
        exit 1
    fi
    echo -e "${GREEN}✓ Redis connected${NC}"

    # In dev mode, set the license portal URL to localhost
    if [ "$DEV_MODE" = "true" ]; then
        LICENSE_PORTAL_URL="${LICENSE_PORTAL_URL:-http://localhost:8090}"
        redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" SET fh:license:portal_url "$LICENSE_PORTAL_URL" &> /dev/null
        echo -e "${GREEN}✓ License portal URL set to $LICENSE_PORTAL_URL${NC}"

        # Set version check URL to local portal for dev
        export VERSION_CHECK_URL="${VERSION_CHECK_URL:-http://localhost:8090/api/version}"
        echo -e "${GREEN}✓ Version check URL set to $VERSION_CHECK_URL${NC}"
    fi
fi

# Get dependencies if needed
if [ ! -d ".dart_tool" ]; then
    echo -e "${YELLOW}Installing dependencies...${NC}"
    flutter pub get
fi

# Kill any existing server on the port
kill_existing_server() {
    local port=$1
    local pid=$(lsof -ti tcp:$port 2>/dev/null)
    if [ -n "$pid" ]; then
        echo -e "${YELLOW}Killing existing server on port $port (PID: $pid)...${NC}"
        kill $pid 2>/dev/null || true
        sleep 1
    fi
}

kill_existing_server $PORT

if [ "$DEV_MODE" = "true" ]; then
    # Development mode: run Flutter with hot reload and backend separately
    echo -e "${YELLOW}Starting in DEVELOPMENT mode...${NC}"
    echo ""
    echo -e "Starting backend server on port $PORT..."
    echo -e "Starting Flutter dev server on port 3000..."
    echo ""
    echo -e "${GREEN}Access the app at: http://localhost:3000${NC}"
    echo -e "${YELLOW}Press Ctrl+C to stop both servers${NC}"
    echo ""

    # Start backend in background
    dart run bin/server.dart \
        --redis="$REDIS_URL" \
        --port="$PORT" \
        --dev \
        --cors-origin=http://localhost:3000 &
    BACKEND_PID=$!

    # Cleanup on exit
    trap "kill $BACKEND_PID 2>/dev/null; exit" INT TERM

    # Start Flutter dev server
    flutter run -d chrome --web-port=3000

    # If Flutter exits, kill backend
    kill $BACKEND_PID 2>/dev/null
else
    # Production mode: build Flutter and serve from backend
    echo -e "${YELLOW}Building Flutter web app...${NC}"
    flutter build web --release

    echo ""
    echo -e "${GREEN}Starting server...${NC}"
    echo -e "  Redis: $REDIS_URL"
    echo -e "  Port:  $PORT"
    echo ""
    echo -e "${GREEN}Access the app at: http://localhost:$PORT${NC}"
    echo -e "${YELLOW}Press Ctrl+C to stop${NC}"
    echo ""

    dart run bin/server.dart \
        --redis="$REDIS_URL" \
        --port="$PORT" \
        --open
fi
