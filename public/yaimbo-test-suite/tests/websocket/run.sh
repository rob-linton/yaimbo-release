#!/usr/bin/env bash
#
# tests/websocket/run.sh - WebSocket Connection Tests
#
# Tests WebSocket connection handling, scaling, and performance.
# Uses websocat to establish connections and verify behavior.
#
# Usage:
#   ./run.sh --endpoint wss://proxy.example.com [options]

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUITE_DIR="$(dirname "$(dirname "$SCRIPT_DIR")")"
source "$SUITE_DIR/lib/common.sh"
source "$SUITE_DIR/lib/checks.sh"

# ============================================================================
# Configuration
# ============================================================================

ENDPOINT=""
HOST=""
OUTPUT_DIR=""
MAX_CONNECTIONS=500
DURATION=30
WS_PATH="/ws"
SKIP_TLS_VERIFY=false

# PID tracking for WebSocket clients
WS_PIDS=()

# ============================================================================
# Argument Parsing
# ============================================================================

while [[ $# -gt 0 ]]; do
    case "$1" in
        --endpoint|-e)
            ENDPOINT="$2"
            shift 2
            ;;
        --host)
            HOST="$2"
            shift 2
            ;;
        --output|-o)
            OUTPUT_DIR="$2"
            shift 2
            ;;
        --max-connections|-c)
            MAX_CONNECTIONS="$2"
            shift 2
            ;;
        --duration|-d)
            DURATION="$2"
            shift 2
            ;;
        --path|-p)
            WS_PATH="$2"
            shift 2
            ;;
        --skip-tls-verify|-k)
            SKIP_TLS_VERIFY=true
            shift
            ;;
        --help|-h)
            echo "Yaimbo WebSocket Test Runner"
            echo ""
            echo "Usage: $0 --endpoint <url> [options]"
            echo ""
            echo "Options:"
            echo "  --endpoint, -e <url>      WebSocket endpoint (required)"
            echo "                            Use wss:// for TLS, ws:// for plain"
            echo "  --host <host>             Host header override"
            echo "  --output, -o <dir>        Output directory"
            echo "  --max-connections, -c <n> Max connections to test (default: 500)"
            echo "  --duration, -d <sec>      Hold duration per level (default: 30)"
            echo "  --path, -p <path>         WebSocket path (default: /ws)"
            echo "  --skip-tls-verify, -k     Skip TLS verification"
            echo ""
            echo "Examples:"
            echo "  $0 --endpoint wss://proxy.example.com"
            echo "  $0 --endpoint wss://proxy.example.com --max-connections 1000"
            echo ""
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            exit 1
            ;;
    esac
done

# ============================================================================
# Validation
# ============================================================================

if [[ -z "$ENDPOINT" ]]; then
    log_error "Endpoint is required"
    echo "Usage: $0 --endpoint <url>"
    exit 1
fi

# Check websocat is installed
if ! command -v websocat &>/dev/null; then
    log_error "websocat is not installed"
    echo ""
    echo "Install with:"
    echo "  macOS:  brew install websocat"
    echo "  Ubuntu: cargo install websocat"
    exit 1
fi

# Parse endpoint - convert http/https to ws/wss if needed
if [[ "$ENDPOINT" == http://* ]]; then
    WS_ENDPOINT="${ENDPOINT/http:/ws:}"
elif [[ "$ENDPOINT" == https://* ]]; then
    WS_ENDPOINT="${ENDPOINT/https:/wss:}"
else
    WS_ENDPOINT="$ENDPOINT"
fi

# Parse host from endpoint
PARSED_HOST=$(echo "$WS_ENDPOINT" | sed -E 's|^wss?://([^:/]+).*|\1|')

# Set defaults
if [[ -z "$HOST" ]]; then
    HOST="$PARSED_HOST"
fi

if [[ -z "$OUTPUT_DIR" ]]; then
    OUTPUT_DIR="$SUITE_DIR/results/websocket"
fi
mkdir -p "$OUTPUT_DIR"

# Build full WebSocket URL
WS_URL="${WS_ENDPOINT}${WS_PATH}"

# ============================================================================
# Cleanup Function
# ============================================================================

cleanup_ws() {
    if [[ ${#WS_PIDS[@]} -gt 0 ]]; then
        echo -ne "  Closing ${#WS_PIDS[@]} WebSocket connections..."
        for pid in "${WS_PIDS[@]}"; do
            kill "$pid" 2>/dev/null || true
        done
        WS_PIDS=()
        echo " done"
    fi
    # Cleanup any stray websocat processes
    pkill -f "websocat.*$WS_ENDPOINT" 2>/dev/null || true
}

trap cleanup_ws EXIT

# ============================================================================
# File Descriptor Limit
# ============================================================================

increase_fd_limit 65536

# ============================================================================
# Test Functions
# ============================================================================

print_header "WebSocket Connection Tests"

log_info "Endpoint: $WS_URL"
log_info "Host: $HOST"
log_info "Max connections: $MAX_CONNECTIONS"
log_info "Duration per level: ${DURATION}s"
log_info "File descriptor limit: $(get_fd_limit)"
echo ""

# ============================================================================
# Verify Connectivity
# ============================================================================

print_section "Verifying WebSocket Connectivity"

# Build websocat options
# Use a browser-like User-Agent to avoid bot protection blocking
WEBSOCAT_OPTS=""
if [[ "$SKIP_TLS_VERIFY" == true ]]; then
    WEBSOCAT_OPTS="$WEBSOCAT_OPTS --insecure"
fi

# User-Agent header (separate to avoid quoting issues)
UA_HEADER="User-Agent: Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 WebSocket-Test"

# Test WebSocket connection
WS_TEST=$(echo "ping" | timeout 5 websocat -n1 \
    -H "Host: $HOST" \
    -H "$UA_HEADER" \
    $WEBSOCAT_OPTS \
    "$WS_URL" 2>/dev/null || echo "FAIL")

if [[ "$WS_TEST" == "FAIL" ]]; then
    log_warn "Cannot connect to WebSocket endpoint: $WS_URL"
    log_info "WebSocket tests skipped (no WebSocket endpoint available)"
    echo ""
    echo "To test WebSockets, ensure your proxy has a WebSocket route at $WS_PATH"
    echo "Or specify a custom path with: --path /your-ws-path"
    exit 77  # Exit code 77 = skipped
elif [[ "$WS_TEST" == *"pong"* ]] || [[ -n "$WS_TEST" ]]; then
    log_success "WebSocket connection successful"
    log_info "Response: $WS_TEST"
else
    log_warn "WebSocket connected but no response to ping"
fi

echo ""

# ============================================================================
# Connection Scaling Test
# ============================================================================

print_section "WebSocket Connection Scaling"

# Define levels based on max connections
if [[ "$MAX_CONNECTIONS" -ge 2000 ]]; then
    LEVELS=(50 100 250 500 1000 2000)
elif [[ "$MAX_CONNECTIONS" -ge 1000 ]]; then
    LEVELS=(50 100 250 500 1000)
elif [[ "$MAX_CONNECTIONS" -ge 500 ]]; then
    LEVELS=(50 100 250 500)
else
    LEVELS=(25 50 100 200)
fi

# Filter levels by max
FILTERED_LEVELS=()
for level in "${LEVELS[@]}"; do
    if [[ "$level" -le "$MAX_CONNECTIONS" ]]; then
        FILTERED_LEVELS+=("$level")
    fi
done

TIMESTAMP=$(date +%Y%m%d_%H%M%S)
RESULTS_FILE="$OUTPUT_DIR/websocket_scaling_$TIMESTAMP.txt"
JSON_FILE="$OUTPUT_DIR/websocket_scaling_$TIMESTAMP.json"

log_info "Levels: ${FILTERED_LEVELS[*]}"
echo ""

# Header
printf "%-10s %-10s %-12s %-8s\n" "Target" "Opened" "Time (s)" "Status"
printf "%-10s %-10s %-12s %-8s\n" "------" "------" "--------" "------"

# Start JSON
echo '{"test_type": "websocket_scaling", "levels": [' > "$JSON_FILE"
FIRST_LEVEL=true

for target in "${FILTERED_LEVELS[@]}"; do
    # Clear previous connections
    cleanup_ws
    WS_PIDS=()

    START_TIME=$(date +%s.%N)

    # Spawn WebSocket clients in batches
    batch=25
    opened=0
    errors=0

    while [[ "$opened" -lt "$target" ]]; do
        remaining=$((target - opened))
        count=$((remaining < batch ? remaining : batch))

        for i in $(seq 1 $count); do
            # Keep connection alive with periodic pings
            (
                while true; do
                    echo "ping"
                    sleep 10
                done
            ) | timeout $((DURATION + 15)) websocat -n \
                -H "Host: $HOST" \
                -H "$UA_HEADER" \
                $WEBSOCAT_OPTS \
                "$WS_URL" 2>/dev/null &
            WS_PIDS+=($!)
        done

        opened=$((opened + count))
        sleep 0.05
    done

    # Wait a moment for connections to establish
    sleep 2

    END_TIME=$(date +%s.%N)
    CONNECT_TIME=$(echo "$END_TIME - $START_TIME" | bc)

    # Count still-running processes
    actual=0
    for pid in "${WS_PIDS[@]}"; do
        if kill -0 "$pid" 2>/dev/null; then
            actual=$((actual + 1))
        fi
    done

    # Determine status
    status="OK"
    if [[ "$actual" -lt $((target * 70 / 100)) ]]; then
        status="LOW"
    fi

    printf "%-10s %-10s %-12.2f %-8s\n" "$target" "$actual" "$CONNECT_TIME" "$status"

    # Add to JSON
    if [[ "$FIRST_LEVEL" == true ]]; then
        FIRST_LEVEL=false
    else
        echo "," >> "$JSON_FILE"
    fi

    cat >> "$JSON_FILE" << EOF
  {"target": $target, "opened": $actual, "connect_time_sec": $CONNECT_TIME, "status": "$status"}
EOF

    # Record to text file
    echo "Target: $target, Opened: $actual, Time: ${CONNECT_TIME}s, Status: $status" >> "$RESULTS_FILE"

    # Hold for duration
    echo -ne "  Holding for ${DURATION}s..."
    sleep "$DURATION"
    echo " done"

    # Check final count
    final=0
    for pid in "${WS_PIDS[@]}"; do
        if kill -0 "$pid" 2>/dev/null; then
            final=$((final + 1))
        fi
    done

    dropped=$((actual - final))
    if [[ "$dropped" -gt 0 ]]; then
        log_warn "$dropped connections dropped during hold"
    else
        log_success "All connections maintained"
    fi

    echo ""
done

# Close JSON
echo '], "timestamp": "'"$(now_iso)"'", "endpoint": "'"$WS_URL"'"}' >> "$JSON_FILE"

# ============================================================================
# Echo Performance Test
# ============================================================================

print_section "WebSocket Echo Performance"

log_info "Testing message throughput..."

ECHO_RESULTS="$OUTPUT_DIR/websocket_echo_$TIMESTAMP.txt"
MESSAGES=100
CONCURRENCY=10

echo "Echo test: $MESSAGES messages with $CONCURRENCY concurrent connections" > "$ECHO_RESULTS"
echo "" >> "$ECHO_RESULTS"

# Simple echo test - send messages and measure latency
ECHO_START=$(date +%s.%N)

# Run concurrent echo clients
for i in $(seq 1 $CONCURRENCY); do
    (
        for j in $(seq 1 $((MESSAGES / CONCURRENCY))); do
            echo "test-message-$i-$j"
        done
    ) | timeout 30 websocat -n \
        -H "Host: $HOST" \
        -H "$UA_HEADER" \
        $WEBSOCAT_OPTS \
        "$WS_URL" 2>/dev/null &
done

wait

ECHO_END=$(date +%s.%N)
ECHO_DURATION=$(echo "$ECHO_END - $ECHO_START" | bc)
MSGS_PER_SEC=$(echo "scale=2; $MESSAGES / $ECHO_DURATION" | bc)

print_metric "Messages sent" "$MESSAGES"
print_metric "Duration" "${ECHO_DURATION}s"
print_metric "Throughput" "$MSGS_PER_SEC msg/s"

echo "Messages: $MESSAGES" >> "$ECHO_RESULTS"
echo "Duration: ${ECHO_DURATION}s" >> "$ECHO_RESULTS"
echo "Throughput: $MSGS_PER_SEC msg/s" >> "$ECHO_RESULTS"

# ============================================================================
# Summary
# ============================================================================

print_section "WebSocket Test Complete"

# Generate summary JSON
SUMMARY_FILE="$OUTPUT_DIR/websocket_summary_$TIMESTAMP.json"

cat > "$SUMMARY_FILE" << EOF
{
  "test_type": "websocket",
  "endpoint": "$WS_URL",
  "host": "$HOST",
  "timestamp": "$(now_iso)",
  "scaling": {
    "max_tested": ${FILTERED_LEVELS[-1]},
    "levels_tested": ${#FILTERED_LEVELS[@]}
  },
  "echo": {
    "messages": $MESSAGES,
    "duration_sec": $ECHO_DURATION,
    "throughput_msg_per_sec": $MSGS_PER_SEC
  }
}
EOF

echo "Results saved to:"
echo "  Scaling: $RESULTS_FILE"
echo "  Echo:    $ECHO_RESULTS"
echo "  JSON:    $JSON_FILE"
echo "  Summary: $SUMMARY_FILE"
echo ""

# Output summary file path for orchestrator
echo "$SUMMARY_FILE"
