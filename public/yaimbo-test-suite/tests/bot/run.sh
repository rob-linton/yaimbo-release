#!/usr/bin/env bash
#
# tests/bot/run.sh - Bot Detection Test Runner
#
# Tests Yaimbo's bot detection capabilities using various User-Agent patterns,
# header variations, and request behaviors.
#
# Usage:
#   ./run.sh --endpoint https://proxy.example.com [options]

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
SIMULATED_IPS=20
DURATION=30
RPS=50
SKIP_TLS_VERIFY=false

# ============================================================================
# Test Data
# ============================================================================

# Known bot User-Agents (should be detected)
BOT_USER_AGENTS=(
    "Googlebot/2.1 (+http://www.google.com/bot.html)"
    "Mozilla/5.0 (compatible; bingbot/2.0; +http://www.bing.com/bingbot.htm)"
    "Mozilla/5.0 (compatible; Yahoo! Slurp; http://help.yahoo.com/help/us/ysearch/slurp)"
    "curl/8.4.0"
    "python-requests/2.31.0"
    "Go-http-client/1.1"
    "Apache-HttpClient/4.5.14"
    "Wget/1.21"
    "PostmanRuntime/7.35.0"
    "axios/1.6.0"
    "node-fetch/2.6.0"
    "Java/11.0.2"
    "Ruby"
    "libwww-perl/6.67"
    "PHP/8.2.0"
    "scrapy/2.11.0"
    "Puppeteer"
    "HeadlessChrome"
    "PhantomJS/2.1.1"
    "Selenium"
)

# Legitimate browser User-Agents (should be allowed)
BROWSER_USER_AGENTS=(
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.1 Safari/605.1.15"
    "Mozilla/5.0 (X11; Linux x86_64; rv:121.0) Gecko/20100101 Firefox/121.0"
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36 Edg/120.0.0.0"
    "Mozilla/5.0 (iPhone; CPU iPhone OS 17_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.1 Mobile/15E148 Safari/604.1"
    "Mozilla/5.0 (iPad; CPU OS 17_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.1 Mobile/15E148 Safari/604.1"
    "Mozilla/5.0 (Linux; Android 14; SM-S918B) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.6099.43 Mobile Safari/537.36"
)

# Test paths
TEST_PATHS=(
    "/ping"
    "/info"
    "/ping"
    "/api/users?page=1"
    "/api/products?category=all"
    "/robots.txt"
    "/sitemap.xml"
    "/.env"
    "/wp-admin/"
    "/admin/"
)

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
        --simulated-ips|-i)
            SIMULATED_IPS="$2"
            shift 2
            ;;
        --duration|-d)
            DURATION="$2"
            shift 2
            ;;
        --rps|-r)
            RPS="$2"
            shift 2
            ;;
        --skip-tls-verify|-k)
            SKIP_TLS_VERIFY=true
            shift
            ;;
        --help|-h)
            echo "Yaimbo Bot Detection Test Runner"
            echo ""
            echo "Usage: $0 --endpoint <url> [options]"
            echo ""
            echo "Options:"
            echo "  --endpoint, -e <url>      Target endpoint (required)"
            echo "  --host <host>             Host header override"
            echo "  --output, -o <dir>        Output directory"
            echo "  --simulated-ips, -i <n>   Number of simulated IPs (default: 20)"
            echo "  --duration, -d <sec>      Test duration (default: 30)"
            echo "  --rps, -r <n>             Requests per second (default: 50)"
            echo "  --skip-tls-verify, -k     Skip TLS verification"
            echo ""
            echo "Test Modes:"
            echo "  1. Known Bot UA Test - Tests detection of known bot User-Agents"
            echo "  2. Browser UA Test - Verifies legitimate browsers are allowed"
            echo "  3. Header Variation Test - Tests detection via missing/unusual headers"
            echo "  4. Path Pattern Test - Tests detection of suspicious path access"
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

# Set defaults
PARSED_HOST=$(url_host "$ENDPOINT")

if [[ -z "$HOST" ]]; then
    HOST="$PARSED_HOST"
fi

if [[ -z "$OUTPUT_DIR" ]]; then
    OUTPUT_DIR="$SUITE_DIR/results/bot"
fi
mkdir -p "$OUTPUT_DIR"

# Build curl options
CURL_OPTS="-s --connect-timeout 10 --max-time 30"
if [[ "$SKIP_TLS_VERIFY" == true ]]; then
    CURL_OPTS="$CURL_OPTS -k"
fi

# ============================================================================
# Test Functions
# ============================================================================

print_header "Bot Detection Tests"

log_info "Endpoint: $ENDPOINT"
log_info "Host: $HOST"
log_info "Simulated IPs: $SIMULATED_IPS"
log_info "Duration: ${DURATION}s"
log_info "Target RPS: $RPS"
echo ""

# ============================================================================
# Verify Connectivity
# ============================================================================

print_section "Verifying Connectivity"

HTTP_CODE=$(curl $CURL_OPTS -o /dev/null -w "%{http_code}" \
    -H "Host: $HOST" \
    "$ENDPOINT/health" 2>/dev/null || echo "000")

if [[ "$HTTP_CODE" == "000" ]]; then
    log_error "Cannot connect to $ENDPOINT"
    exit 1
elif [[ "$HTTP_CODE" == "200" ]]; then
    log_success "Endpoint reachable (HTTP $HTTP_CODE)"
else
    log_warn "Endpoint returned HTTP $HTTP_CODE"
fi

echo ""

# ============================================================================
# Test Results Tracking
# ============================================================================

TIMESTAMP=$(date +%Y%m%d_%H%M%S)
RESULTS_FILE="$OUTPUT_DIR/bot_results_$TIMESTAMP.txt"
JSON_FILE="$OUTPUT_DIR/bot_results_$TIMESTAMP.json"

TOTAL_TESTS=0
TOTAL_PASS=0
TOTAL_FAIL=0

declare -A BOT_BLOCKED
declare -A BROWSER_ALLOWED

# Initialize detail arrays for individual test results
BOT_UA_DETAILS=""
BROWSER_UA_DETAILS=""
HEADER_TEST_DETAILS=""
PATH_TEST_DETAILS=""

# Initialize JSON
cat > "$JSON_FILE" << EOF
{
  "test_type": "bot_detection",
  "endpoint": "$ENDPOINT",
  "host": "$HOST",
  "timestamp": "$(now_iso)",
  "tests": {
EOF

# ============================================================================
# Test 1: Known Bot User-Agents
# ============================================================================

print_section "Test 1: Known Bot User-Agents"

log_info "Testing ${#BOT_USER_AGENTS[@]} known bot User-Agents..."
echo ""

printf "%-40s %-8s %-10s\n" "User-Agent" "Status" "Result"
printf "%-40s %-8s %-10s\n" "----------" "------" "------"

bot_blocked=0
bot_allowed=0
test_ip_counter=1

for ua in "${BOT_USER_AGENTS[@]}"; do
    # Truncate UA for display
    display_ua="${ua:0:38}"
    [[ ${#ua} -gt 38 ]] && display_ua="${display_ua}.."

    # Use X-Forwarded-For with unique test IPs to avoid rate limiting
    test_ip="203.0.113.$((test_ip_counter % 256))"
    test_ip_counter=$((test_ip_counter + 1))

    status=$(curl $CURL_OPTS -o /dev/null -w "%{http_code}" \
        -H "Host: $HOST" \
        -H "User-Agent: $ua" \
        -H "X-Forwarded-For: $test_ip" \
        "$ENDPOINT/ping" 2>/dev/null || echo "000")

    # 403 = blocked (good), 200 = allowed (may be expected for some bots)
    if [[ "$status" == "403" ]]; then
        result="BLOCKED"
        bot_blocked=$((bot_blocked + 1))
    else
        result="ALLOWED"
        bot_allowed=$((bot_allowed + 1))
    fi

    printf "%-40s %-8s %-10s\n" "$display_ua" "$status" "$result"
    TOTAL_TESTS=$((TOTAL_TESTS + 1))

    # Capture individual result (escape quotes in UA)
    escaped_ua=$(echo "$ua" | sed 's/"/\\"/g')
    [[ -n "$BOT_UA_DETAILS" ]] && BOT_UA_DETAILS="$BOT_UA_DETAILS,"
    BOT_UA_DETAILS="$BOT_UA_DETAILS{\"ua\":\"$escaped_ua\",\"status\":\"$result\",\"http_code\":\"$status\"}"
done

echo ""
log_info "Bot UAs blocked: $bot_blocked / ${#BOT_USER_AGENTS[@]}"

# Record to JSON
cat >> "$JSON_FILE" << EOF
    "bot_ua_test": {
      "total": ${#BOT_USER_AGENTS[@]},
      "blocked": $bot_blocked,
      "allowed": $bot_allowed
    },
EOF

# ============================================================================
# Test 2: Legitimate Browser User-Agents
# ============================================================================

print_section "Test 2: Browser User-Agents"

log_info "Testing ${#BROWSER_USER_AGENTS[@]} browser User-Agents..."
echo ""

printf "%-60s %-8s %-10s\n" "User-Agent" "Status" "Result"
printf "%-60s %-8s %-10s\n" "----------" "------" "------"

browser_allowed=0
browser_blocked=0
browser_ip_counter=100

for ua in "${BROWSER_USER_AGENTS[@]}"; do
    # Truncate UA for display
    display_ua="${ua:0:58}"
    [[ ${#ua} -gt 58 ]] && display_ua="${display_ua}.."

    # Use X-Forwarded-For with unique test IPs to avoid rate limiting
    test_ip="203.0.113.$((browser_ip_counter % 256))"
    browser_ip_counter=$((browser_ip_counter + 1))

    status=$(curl $CURL_OPTS -o /dev/null -w "%{http_code}" \
        -H "Host: $HOST" \
        -H "User-Agent: $ua" \
        -H "Accept: text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8" \
        -H "Accept-Language: en-US,en;q=0.9" \
        -H "Accept-Encoding: gzip, deflate, br" \
        -H "X-Forwarded-For: $test_ip" \
        "$ENDPOINT/ping" 2>/dev/null || echo "000")

    if [[ "$status" == "200" ]]; then
        result="ALLOWED"
        browser_allowed=$((browser_allowed + 1))
    elif [[ "$status" == "403" ]]; then
        result="BLOCKED"
        browser_blocked=$((browser_blocked + 1))
    else
        result="OTHER"
    fi

    printf "%-60s %-8s %-10s\n" "$display_ua" "$status" "$result"
    TOTAL_TESTS=$((TOTAL_TESTS + 1))

    # Capture individual result (escape quotes in UA)
    escaped_ua=$(echo "$ua" | sed 's/"/\\"/g')
    [[ -n "$BROWSER_UA_DETAILS" ]] && BROWSER_UA_DETAILS="$BROWSER_UA_DETAILS,"
    BROWSER_UA_DETAILS="$BROWSER_UA_DETAILS{\"ua\":\"$escaped_ua\",\"status\":\"$result\",\"http_code\":\"$status\"}"
done

echo ""
log_info "Browser UAs allowed: $browser_allowed / ${#BROWSER_USER_AGENTS[@]}"

# Browsers should generally be allowed
if [[ $browser_blocked -gt 0 ]]; then
    log_warn "$browser_blocked browser UAs were blocked (false positives)"
fi

# Record to JSON
cat >> "$JSON_FILE" << EOF
    "browser_ua_test": {
      "total": ${#BROWSER_USER_AGENTS[@]},
      "allowed": $browser_allowed,
      "blocked": $browser_blocked
    },
EOF

# ============================================================================
# Test 3: Header Variation Test
# ============================================================================

print_section "Test 3: Header Variation Test"

log_info "Testing detection via missing/unusual headers..."
echo ""

printf "%-40s %-8s %-10s\n" "Test Case" "Status" "Result"
printf "%-40s %-8s %-10s\n" "---------" "------" "------"

header_tests=0
header_detected=0
header_ip_counter=150

# Helper function to run header test and capture result
run_header_test() {
    local test_name="$1"
    local test_ip="$2"
    shift 2
    local curl_args=("$@")

    local status
    status=$(curl $CURL_OPTS -o /dev/null -w "%{http_code}" \
        -H "Host: $HOST" \
        "${curl_args[@]}" \
        "$ENDPOINT/ping" 2>/dev/null || echo "000")

    local result
    if [[ "$status" == "403" ]]; then
        result="BLOCKED"
        header_detected=$((header_detected + 1))
    else
        result="ALLOWED"
    fi

    printf "%-40s %-8s %-10s\n" "$test_name" "$status" "$result"
    header_tests=$((header_tests + 1))

    # Capture individual result
    [[ -n "$HEADER_TEST_DETAILS" ]] && HEADER_TEST_DETAILS="$HEADER_TEST_DETAILS,"
    HEADER_TEST_DETAILS="$HEADER_TEST_DETAILS{\"test\":\"$test_name\",\"status\":\"$result\",\"http_code\":\"$status\"}"
}

# Test: No User-Agent
test_ip="203.0.113.$((header_ip_counter++ % 256))"
run_header_test "No User-Agent" "$test_ip" -H "X-Forwarded-For: $test_ip" -A ""

# Test: No Accept header
test_ip="203.0.113.$((header_ip_counter++ % 256))"
run_header_test "No Accept header" "$test_ip" -H "X-Forwarded-For: $test_ip" -H "Accept:"

# Test: Missing common browser headers
test_ip="203.0.113.$((header_ip_counter++ % 256))"
run_header_test "Browser UA, no Accept-Language" "$test_ip" -H "X-Forwarded-For: $test_ip" -H "User-Agent: Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/120.0"

# Test: Suspicious header combination (double X-Forwarded-For)
test_ip="203.0.113.$((header_ip_counter++ % 256))"
run_header_test "Spoofed X-Forwarded-For chain" "$test_ip" -H "User-Agent: Mozilla/5.0 Chrome/120.0" -H "Accept: */*" -H "X-Forwarded-For: $test_ip, 127.0.0.1"

# Test: Via header (proxy indicator)
test_ip="203.0.113.$((header_ip_counter++ % 256))"
run_header_test "Via header (proxy)" "$test_ip" -H "X-Forwarded-For: $test_ip" -H "User-Agent: Mozilla/5.0 Chrome/120.0" -H "Via: 1.1 proxy.attacker.com"

echo ""
log_info "Detected via headers: $header_detected / $header_tests"

TOTAL_TESTS=$((TOTAL_TESTS + header_tests))

# Record to JSON
cat >> "$JSON_FILE" << EOF
    "header_variation_test": {
      "total": $header_tests,
      "detected": $header_detected
    },
EOF

# ============================================================================
# Test 4: Path Pattern Test
# ============================================================================

print_section "Test 4: Suspicious Path Access"

log_info "Testing access to suspicious paths..."
echo ""

printf "%-30s %-8s %-10s\n" "Path" "Status" "Result"
printf "%-30s %-8s %-10s\n" "----" "------" "------"

path_tests=0
path_blocked=0
path_ip_counter=200

# Suspicious paths that bots often probe
SUSPICIOUS_PATHS=(
    "/.env"
    "/.git/config"
    "/wp-admin/"
    "/wp-login.php"
    "/admin/"
    "/phpmyadmin/"
    "/config.php"
    "/.aws/credentials"
    "/backup.sql"
    "/.htaccess"
)

for path in "${SUSPICIOUS_PATHS[@]}"; do
    # Use X-Forwarded-For with unique test IPs to avoid rate limiting
    test_ip="203.0.113.$((path_ip_counter++ % 256))"

    status=$(curl $CURL_OPTS -o /dev/null -w "%{http_code}" \
        -H "Host: $HOST" \
        -H "X-Forwarded-For: $test_ip" \
        -H "User-Agent: Mozilla/5.0 Chrome/120.0" \
        "$ENDPOINT$path" 2>/dev/null || echo "000")

    if [[ "$status" == "403" ]] || [[ "$status" == "404" ]]; then
        result="BLOCKED"
        path_blocked=$((path_blocked + 1))
    else
        result="ALLOWED"
    fi

    printf "%-30s %-8s %-10s\n" "$path" "$status" "$result"
    path_tests=$((path_tests + 1))

    # Capture individual result
    [[ -n "$PATH_TEST_DETAILS" ]] && PATH_TEST_DETAILS="$PATH_TEST_DETAILS,"
    PATH_TEST_DETAILS="$PATH_TEST_DETAILS{\"path\":\"$path\",\"status\":\"$result\",\"http_code\":\"$status\"}"
done

echo ""
log_info "Suspicious paths blocked/404: $path_blocked / $path_tests"

TOTAL_TESTS=$((TOTAL_TESTS + path_tests))

# Record to JSON
cat >> "$JSON_FILE" << EOF
    "path_pattern_test": {
      "total": $path_tests,
      "blocked_or_404": $path_blocked
    },
EOF

# ============================================================================
# Test 5: Multi-IP Traffic Simulation
# ============================================================================

print_section "Test 5: Multi-IP Traffic Simulation"

log_info "Simulating traffic from $SIMULATED_IPS different IPs..."
log_info "Duration: ${DURATION}s, Target RPS: $RPS"
echo ""

# Generate simulated IPs
declare -a TEST_IPS
for i in $(seq 1 $SIMULATED_IPS); do
    TEST_IPS+=("203.0.113.$((i % 256))")
done

# Run multi-IP test
request_count=0
blocked_count=0
start_time=$(date +%s)
end_time=$((start_time + DURATION))

log_info "Sending requests (this will take ${DURATION}s)..."

while [[ $(date +%s) -lt $end_time ]]; do
    for ip in "${TEST_IPS[@]}"; do
        [[ $(date +%s) -ge $end_time ]] && break

        # Pick random UA and path
        if [[ $((RANDOM % 2)) -eq 0 ]]; then
            ua="${BOT_USER_AGENTS[$((RANDOM % ${#BOT_USER_AGENTS[@]}))]}"
        else
            ua="${BROWSER_USER_AGENTS[$((RANDOM % ${#BROWSER_USER_AGENTS[@]}))]}"
        fi
        path="${TEST_PATHS[$((RANDOM % ${#TEST_PATHS[@]}))]}"

        # Vary headers randomly
        extra_headers=()
        [[ $((RANDOM % 10)) -lt 7 ]] && extra_headers+=(-H "Accept-Language: en-US,en;q=0.9")
        [[ $((RANDOM % 10)) -lt 8 ]] && extra_headers+=(-H "Referer: https://example.com/")

        # Send request
        status=$(curl $CURL_OPTS -o /dev/null -w "%{http_code}" \
            -H "Host: $HOST" \
            -H "X-Forwarded-For: $ip" \
            -H "User-Agent: $ua" \
            "${extra_headers[@]}" \
            "$ENDPOINT$path" 2>/dev/null || echo "000")

        request_count=$((request_count + 1))
        [[ "$status" == "403" ]] && blocked_count=$((blocked_count + 1))

        # Rate limiting
        if [[ $((request_count % 10)) -eq 0 ]]; then
            sleep 0.2
        fi
    done

    # Progress indicator
    elapsed=$(($(date +%s) - start_time))
    echo -ne "\r  Progress: ${elapsed}s / ${DURATION}s, Requests: $request_count, Blocked: $blocked_count"
done

echo ""
echo ""

block_rate=0
if [[ $request_count -gt 0 ]]; then
    block_rate=$((blocked_count * 100 / request_count))
fi

print_metric "Total requests" "$request_count"
print_metric "Blocked" "$blocked_count"
print_metric "Block rate" "${block_rate}%"

# Complete JSON
cat >> "$JSON_FILE" << EOF
    "multi_ip_test": {
      "simulated_ips": $SIMULATED_IPS,
      "duration_sec": $DURATION,
      "total_requests": $request_count,
      "blocked": $blocked_count,
      "block_rate_percent": $block_rate
    }
  }
}
EOF

# ============================================================================
# Summary
# ============================================================================

print_section "Bot Detection Test Summary"

# Calculate overall score
detection_score=0
max_score=100

# Score bot UA detection (40 points max)
if [[ ${#BOT_USER_AGENTS[@]} -gt 0 ]]; then
    detection_score=$((detection_score + (bot_blocked * 40 / ${#BOT_USER_AGENTS[@]})))
fi

# Score browser allowance (30 points max)
if [[ ${#BROWSER_USER_AGENTS[@]} -gt 0 ]]; then
    detection_score=$((detection_score + (browser_allowed * 30 / ${#BROWSER_USER_AGENTS[@]})))
fi

# Score header detection (15 points max)
if [[ $header_tests -gt 0 ]]; then
    detection_score=$((detection_score + (header_detected * 15 / header_tests)))
fi

# Score path blocking (15 points max)
if [[ $path_tests -gt 0 ]]; then
    detection_score=$((detection_score + (path_blocked * 15 / path_tests)))
fi

print_metric "Detection Score" "${detection_score}/100"
print_metric "Bot UAs Blocked" "$bot_blocked / ${#BOT_USER_AGENTS[@]}"
print_metric "Browsers Allowed" "$browser_allowed / ${#BROWSER_USER_AGENTS[@]}"
print_metric "Header Detection" "$header_detected / $header_tests"
print_metric "Path Blocking" "$path_blocked / $path_tests"

# Generate summary file with individual test details
SUMMARY_FILE="$OUTPUT_DIR/bot_summary_$TIMESTAMP.json"

cat > "$SUMMARY_FILE" << EOF
{
  "test_type": "bot_detection",
  "endpoint": "$ENDPOINT",
  "host": "$HOST",
  "timestamp": "$(now_iso)",
  "score": $detection_score,
  "max_score": $max_score,
  "summary": {
    "bot_ua_blocked": $bot_blocked,
    "bot_ua_total": ${#BOT_USER_AGENTS[@]},
    "browser_allowed": $browser_allowed,
    "browser_total": ${#BROWSER_USER_AGENTS[@]},
    "header_detected": $header_detected,
    "header_total": $header_tests,
    "path_blocked": $path_blocked,
    "path_total": $path_tests,
    "multi_ip_requests": $request_count,
    "multi_ip_blocked": $blocked_count
  },
  "details": {
    "bot_ua_tests": [$BOT_UA_DETAILS],
    "browser_ua_tests": [$BROWSER_UA_DETAILS],
    "header_tests": [$HEADER_TEST_DETAILS],
    "path_tests": [$PATH_TEST_DETAILS]
  }
}
EOF

echo ""
echo "Results saved to:"
echo "  Full results: $JSON_FILE"
echo "  Summary:      $SUMMARY_FILE"
echo ""

# Determine overall pass/fail
if [[ $detection_score -ge 70 ]]; then
    log_success "Bot detection tests PASSED (score: $detection_score)"
    echo "$SUMMARY_FILE"
    exit 0
elif [[ $detection_score -ge 50 ]]; then
    log_warn "Bot detection tests MARGINAL (score: $detection_score)"
    echo "$SUMMARY_FILE"
    exit 0
else
    log_warn "Bot detection tests need improvement (score: $detection_score)"
    echo "$SUMMARY_FILE"
    exit 1
fi
