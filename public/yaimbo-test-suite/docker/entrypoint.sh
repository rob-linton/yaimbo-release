#!/usr/bin/env bash
#
# docker/entrypoint.sh - Container entrypoint for Yaimbo Test Suite
#
# Environment Variables:
#   YAIMBO_ENDPOINT  - Target Yaimbo endpoint (required)
#   YAIMBO_HOST      - Host header override (optional)
#   YAIMBO_TESTS     - Comma-separated test suites (default: all)
#   YAIMBO_QUICK     - Run in quick mode (default: false)
#   YAIMBO_SKIP_TLS  - Skip TLS verification (default: false)
#   YAIMBO_PASSWORD  - Admin password for status/metrics (optional)

set -e

SUITE_DIR="/yaimbo-test-suite"
RESULTS_DIR="/results"

# ============================================================================
# Validation
# ============================================================================

if [[ -z "$YAIMBO_ENDPOINT" ]]; then
    echo "ERROR: YAIMBO_ENDPOINT environment variable is required"
    echo ""
    echo "Usage:"
    echo "  docker run -e YAIMBO_ENDPOINT=https://your-proxy.example.com yaimbo/test-suite"
    echo ""
    echo "Environment Variables:"
    echo "  YAIMBO_ENDPOINT  - Target endpoint (required)"
    echo "  YAIMBO_HOST      - Host header override"
    echo "  YAIMBO_TESTS     - Test suites: load,crs,websocket,bot,connection (default: all)"
    echo "  YAIMBO_QUICK     - Quick mode: true/false (default: false)"
    echo "  YAIMBO_SKIP_TLS  - Skip TLS verify: true/false (default: false)"
    exit 1
fi

# ============================================================================
# Build Command
# ============================================================================

CMD="$SUITE_DIR/run-tests.sh --endpoint $YAIMBO_ENDPOINT --output $RESULTS_DIR"

# Add optional arguments
if [[ -n "$YAIMBO_HOST" ]]; then
    CMD="$CMD --host $YAIMBO_HOST"
fi

if [[ -n "$YAIMBO_TESTS" ]] && [[ "$YAIMBO_TESTS" != "all" ]]; then
    CMD="$CMD --tests $YAIMBO_TESTS"
fi

if [[ "$YAIMBO_QUICK" == "true" ]] || [[ "$YAIMBO_QUICK" == "1" ]]; then
    CMD="$CMD --quick"
fi

if [[ "$YAIMBO_SKIP_TLS" == "true" ]] || [[ "$YAIMBO_SKIP_TLS" == "1" ]]; then
    CMD="$CMD --skip-tls-verify"
fi

if [[ -n "$YAIMBO_PASSWORD" ]]; then
    CMD="$CMD --password $YAIMBO_PASSWORD"
fi

# ============================================================================
# Print Configuration
# ============================================================================

echo ""
echo "=========================================="
echo "  Yaimbo Test Suite (Docker)"
echo "=========================================="
echo ""
echo "Endpoint:    $YAIMBO_ENDPOINT"
echo "Host:        ${YAIMBO_HOST:-<auto>}"
echo "Tests:       ${YAIMBO_TESTS:-all}"
echo "Quick mode:  ${YAIMBO_QUICK:-false}"
echo "Skip TLS:    ${YAIMBO_SKIP_TLS:-false}"
echo "Output:      $RESULTS_DIR"
echo ""
echo "=========================================="
echo ""

# ============================================================================
# Run Tests
# ============================================================================

exec $CMD
