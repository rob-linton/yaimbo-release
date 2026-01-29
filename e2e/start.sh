#!/bin/bash
# E2E Test Runner
# Loads .env and runs Playwright tests

set -e

# Change to e2e directory
cd "$(dirname "$0")"

# Load environment variables from .env file
if [ -f .env ]; then
    set -a
    source .env
    set +a
    echo "Loaded .env file"
else
    echo "Warning: .env file not found"
fi

# Run tests with any passed arguments
# Examples:
#   ./start.sh                              # Run all tests
#   ./start.sh --project=fh-admin-ui        # Run only fh-admin UI tests
#   ./start.sh --grep "login"               # Run tests matching "login"
#   ./start.sh --headed                     # Run with visible browser

npm test -- "$@"
