#!/bin/bash

# Yaimbo License Portal Startup Script
# Starts the Dart backend server and Flutter web app

set -e

cd "$(dirname "$0")"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Default values
PORT="${PORT:-8080}"
HOST="${HOST:-0.0.0.0}"
DEV_MODE="${DEV_MODE:-true}"
DATABASE_URL="${DATABASE_URL:-}"

# Parse arguments
while [[ $# -gt 0 ]]; do
  case $1 in
    --port=*)
      PORT="${1#*=}"
      shift
      ;;
    --host=*)
      HOST="${1#*=}"
      shift
      ;;
    --db-url=*)
      DATABASE_URL="${1#*=}"
      shift
      ;;
    --dev)
      DEV_MODE="true"
      shift
      ;;
    --prod)
      DEV_MODE="false"
      shift
      ;;
    --help|-h)
      echo "Usage: ./start.sh [options]"
      echo ""
      echo "Options:"
      echo "  --port=PORT           Server port (default: 8080)"
      echo "  --host=HOST           Host to bind (default: 0.0.0.0)"
      echo "  --db-url=URL          PostgreSQL connection URL"
      echo "  --dev                 Development mode (hot reload Flutter, CORS enabled)"
      echo "  --prod                Production mode (build Flutter, no CORS)"
      echo "  -h, --help            Show this help"
      echo ""
      echo "Required environment variables:"
      echo "  YAIMBO_LICENSE_PRIVATE_KEY  Ed25519 private key for signing licenses"
      echo "  YAIMBO_LICENSE_PUBLIC_KEY   Ed25519 public key for verification"
      echo ""
      echo "Optional environment variables:"
      echo "  DATABASE_URL          PostgreSQL connection URL"
      echo "  JWT_SECRET            Secret for JWT token signing"
      echo "  STRIPE_SECRET_KEY     Stripe API secret key"
      echo "  STRIPE_PUBLISHABLE_KEY Stripe publishable key"
      echo "  STRIPE_WEBHOOK_SECRET Stripe webhook secret"
      echo "  PORT                  Server port"
      echo "  DEV_MODE              Set to 'true' for development mode"
      echo ""
      echo "Generate keys with: dart run server/bin/generate_keypair.dart"
      exit 0
      ;;
    *)
      echo -e "${RED}Unknown option: $1${NC}"
      exit 1
      ;;
  esac
done

echo -e "${GREEN}Yaimbo License Portal${NC}"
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

# Check required environment variables
if [ -z "$YAIMBO_LICENSE_PRIVATE_KEY" ] || [ -z "$YAIMBO_LICENSE_PUBLIC_KEY" ]; then
    echo -e "${YELLOW}Warning: License signing keys not set.${NC}"
    echo -e "${YELLOW}Generate keys with: dart run server/bin/generate_keypair.dart${NC}"
    echo ""
    # In dev mode, continue without keys (server will exit with helpful error)
fi

# Check PostgreSQL (optional warning)
if [ -z "$DATABASE_URL" ] && [ -z "$1" ]; then
    echo -e "${YELLOW}Warning: DATABASE_URL not set. Running without database support.${NC}"
fi

# Get dependencies if needed
if [ ! -d ".dart_tool" ]; then
    echo -e "${YELLOW}Installing dependencies...${NC}"
    flutter pub get
fi

# Also get server dependencies
if [ ! -d "server/.dart_tool" ]; then
    echo -e "${YELLOW}Installing server dependencies...${NC}"
    (cd server && dart pub get)
fi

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
    (cd server && dart run bin/server.dart \
        --port="$PORT" \
        --host="$HOST" \
        ${DATABASE_URL:+--db-url="$DATABASE_URL"} \
        --dev) &
    BACKEND_PID=$!

    # Cleanup on exit
    trap "kill $BACKEND_PID 2>/dev/null; exit" INT TERM

    # Wait for backend to start
    sleep 2

    # Start Flutter dev server
    flutter run -d chrome --web-port=3000

    # If Flutter exits, kill backend
    kill $BACKEND_PID 2>/dev/null
else
    # Production mode: build Flutter and serve from backend
    echo -e "${YELLOW}Building Flutter web app...${NC}"
    flutter build web --release

    # Set WEB_ROOT for the server to find built assets
    export WEB_ROOT="$(pwd)/build/web"

    echo ""
    echo -e "${GREEN}Starting server...${NC}"
    echo -e "  Host: $HOST"
    echo -e "  Port: $PORT"
    [ -n "$DATABASE_URL" ] && echo -e "  Database: connected"
    echo ""
    echo -e "${GREEN}Access the app at: http://localhost:$PORT${NC}"
    echo -e "${YELLOW}Press Ctrl+C to stop${NC}"
    echo ""

    (cd server && dart run bin/server.dart \
        --port="$PORT" \
        --host="$HOST" \
        ${DATABASE_URL:+--db-url="$DATABASE_URL"})
fi
