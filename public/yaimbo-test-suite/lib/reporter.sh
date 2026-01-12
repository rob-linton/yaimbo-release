#!/usr/bin/env bash
#
# lib/reporter.sh - Report Generation Library
#
# Functions for generating test reports in various formats:
# - JSON (machine-readable)
# - Text (human-readable summary)
# - HTML (dashboard-style presentation)

# Source common utilities if not already loaded
if [[ -z "$SUITE_DIR" ]]; then
    SUITE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fi
source "$SUITE_DIR/lib/common.sh"

# ============================================================================
# Report Configuration
# ============================================================================

REPORT_FORMAT="all"
REPORT_DIR=""
REPORT_ENDPOINT=""
REPORT_TIMESTAMP=""

# Test results storage
declare -A TEST_RESULTS
declare -A TEST_STATUS

# ============================================================================
# Report Initialization
# ============================================================================

# Initialize report generation
# Usage: init_report <output_dir> <endpoint>
init_report() {
    REPORT_DIR="$1"
    REPORT_ENDPOINT="$2"
    REPORT_TIMESTAMP=$(now_iso)

    mkdir -p "$REPORT_DIR"
}

# ============================================================================
# Result Collection
# ============================================================================

# Add test result to report
# Usage: add_test_result <test_name> <status> <summary_json_file>
add_test_result() {
    local test_name="$1"
    local status="$2"
    local json_file="$3"

    TEST_RESULTS["$test_name"]="$json_file"
    TEST_STATUS["$test_name"]="$status"
}

# ============================================================================
# JSON Report Generation
# ============================================================================

# Generate comprehensive JSON report
# Usage: generate_json_report <output_file>
generate_json_report() {
    local output_file="$1"

    cat > "$output_file" << EOF
{
  "report_type": "yaimbo_test_suite",
  "version": "1.0.0",
  "timestamp": "$REPORT_TIMESTAMP",
  "endpoint": "$REPORT_ENDPOINT",
  "summary": {
    "total_tests": ${#TEST_STATUS[@]},
    "passed": $(count_status "PASS"),
    "failed": $(count_status "FAIL"),
    "skipped": $(count_status "SKIP")
  },
  "tests": {
EOF

    local first=true
    for test_name in "${!TEST_RESULTS[@]}"; do
        if [[ "$first" == true ]]; then
            first=false
        else
            echo "," >> "$output_file"
        fi

        local json_file="${TEST_RESULTS[$test_name]}"
        local status="${TEST_STATUS[$test_name]}"

        echo -n "    \"$test_name\": {\"status\": \"$status\"" >> "$output_file"

        # Include test-specific data if available
        if [[ -f "$json_file" ]] && command -v jq &>/dev/null; then
            local data=$(jq -c '.' "$json_file" 2>/dev/null)
            if [[ -n "$data" ]] && [[ "$data" != "null" ]]; then
                echo -n ", \"data\": $data" >> "$output_file"
            fi
        fi

        echo -n "}" >> "$output_file"
    done

    cat >> "$output_file" << EOF

  }
}
EOF

    log_info "JSON report: $output_file"
}

# ============================================================================
# Text Report Generation
# ============================================================================

# Generate human-readable text summary
# Usage: generate_text_report <output_file>
generate_text_report() {
    local output_file="$1"

    cat > "$output_file" << EOF
================================================================================
                         YAIMBO TEST SUITE RESULTS
================================================================================
Endpoint:  $REPORT_ENDPOINT
Date:      $REPORT_TIMESTAMP
================================================================================

SUMMARY
-------
Total Tests: ${#TEST_STATUS[@]}
Passed:      $(count_status "PASS")
Failed:      $(count_status "FAIL")
Skipped:     $(count_status "SKIP")

================================================================================

EOF

    # Add each test result
    for test_name in "${!TEST_RESULTS[@]}"; do
        local status="${TEST_STATUS[$test_name]}"
        local json_file="${TEST_RESULTS[$test_name]}"
        local icon="[?]"

        case "$status" in
            PASS) icon="[PASS]" ;;
            FAIL) icon="[FAIL]" ;;
            SKIP) icon="[SKIP]" ;;
        esac

        echo "$icon $(echo "$test_name" | tr '[:lower:]' '[:upper:]') TEST" >> "$output_file"
        echo "$(printf '%.0s-' {1..40})" >> "$output_file"

        # Extract key metrics from JSON if available
        if [[ -f "$json_file" ]] && command -v jq &>/dev/null; then
            case "$test_name" in
                load)
                    # Handle both maxrps and single mode JSON formats
                    local test_type=$(jq -r '.test_type // ""' "$json_file" 2>/dev/null)
                    if [[ "$test_type" == "maxrps" ]]; then
                        local rps=$(jq -r '.summary.max_sustainable_rps // "N/A"' "$json_file" 2>/dev/null)
                        local p99_ms=$(jq -r '.summary.verification.p99_ms // "N/A"' "$json_file" 2>/dev/null)
                        echo "  Max RPS:       $rps" >> "$output_file"
                        echo "  p99 Latency:   ${p99_ms}ms" >> "$output_file"
                    else
                        local rps=$(jq -r '.actual_rps // "N/A"' "$json_file" 2>/dev/null)
                        local p50=$(jq -r '.latency.p50 // "N/A"' "$json_file" 2>/dev/null)
                        local p99=$(jq -r '.latency.p99 // "N/A"' "$json_file" 2>/dev/null)
                        echo "  Actual RPS:    $rps" >> "$output_file"
                        echo "  p50 Latency:   $p50" >> "$output_file"
                        echo "  p99 Latency:   $p99" >> "$output_file"
                    fi
                    ;;
                crs)
                    local total=$(jq -r '.results.total // 0' "$json_file" 2>/dev/null)
                    local passed=$(jq -r '.results.passed // 0' "$json_file" 2>/dev/null)
                    local rate=$(jq -r '.results.pass_rate // "N/A"' "$json_file" 2>/dev/null)
                    echo "  Total Tests:   $total" >> "$output_file"
                    echo "  Passed:        $passed" >> "$output_file"
                    echo "  Pass Rate:     $rate" >> "$output_file"
                    ;;
                websocket)
                    local max=$(jq -r '.scaling.max_tested // 0' "$json_file" 2>/dev/null)
                    local throughput=$(jq -r '.echo.throughput_msg_per_sec // "N/A"' "$json_file" 2>/dev/null)
                    echo "  Max Connections: $max" >> "$output_file"
                    echo "  Echo Throughput: $throughput msg/s" >> "$output_file"
                    ;;
                bot)
                    local score=$(jq -r '.score // 0' "$json_file" 2>/dev/null)
                    local blocked=$(jq -r '.summary.bot_ua_blocked // 0' "$json_file" 2>/dev/null)
                    local total=$(jq -r '.summary.bot_ua_total // 0' "$json_file" 2>/dev/null)
                    echo "  Detection Score: $score/100" >> "$output_file"
                    echo "  Bot UAs Blocked: $blocked / $total" >> "$output_file"
                    ;;
                connection)
                    local max_conn=$(jq -r '.scaling.max_connections // "N/A"' "$json_file" 2>/dev/null)
                    local max_rps=$(jq -r '.scaling.max_rps // "N/A"' "$json_file" 2>/dev/null)
                    local p50=$(jq -r '.scaling.best_p50 // "N/A"' "$json_file" 2>/dev/null)
                    local p99=$(jq -r '.scaling.best_p99 // "N/A"' "$json_file" 2>/dev/null)
                    echo "  Max Connections: $max_conn" >> "$output_file"
                    echo "  Max RPS:         $max_rps" >> "$output_file"
                    echo "  Best p50:        $p50" >> "$output_file"
                    echo "  Best p99:        $p99" >> "$output_file"
                    ;;
            esac
        fi

        echo "" >> "$output_file"
    done

    # Overall result
    local overall="PASS"
    if [[ $(count_status "FAIL") -gt 0 ]]; then
        overall="FAIL"
    fi

    cat >> "$output_file" << EOF
================================================================================
OVERALL RESULT: $overall
================================================================================
EOF

    log_info "Text report: $output_file"
}

# ============================================================================
# HTML Report Generation
# ============================================================================

# Generate HTML dashboard report
# Usage: generate_html_report <output_file>
generate_html_report() {
    local output_file="$1"

    local passed=$(count_status "PASS")
    local failed=$(count_status "FAIL")
    local skipped=$(count_status "SKIP")
    local total=${#TEST_STATUS[@]}

    # Calculate pass percentage
    local pass_pct=0
    if [[ $total -gt 0 ]]; then
        pass_pct=$((passed * 100 / total))
    fi

    cat > "$output_file" << 'HTMLHEAD'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Yaimbo Test Suite Report</title>
    <style>
        * { margin: 0; padding: 0; box-sizing: border-box; }
        body {
            font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, sans-serif;
            background: #1a1a2e;
            color: #eee;
            line-height: 1.6;
        }
        .container { max-width: 1200px; margin: 0 auto; padding: 20px; }
        header {
            background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);
            padding: 40px 20px;
            text-align: center;
            margin-bottom: 30px;
        }
        h1 { font-size: 2.5em; margin-bottom: 10px; }
        .meta { opacity: 0.9; font-size: 0.9em; }
        .summary-grid {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(200px, 1fr));
            gap: 20px;
            margin-bottom: 30px;
        }
        .summary-card {
            background: #16213e;
            border-radius: 10px;
            padding: 25px;
            text-align: center;
            border: 1px solid #0f3460;
        }
        .summary-card.pass { border-color: #27ae60; }
        .summary-card.fail { border-color: #e74c3c; }
        .summary-card .number { font-size: 3em; font-weight: bold; }
        .summary-card .label { opacity: 0.8; margin-top: 5px; }
        .summary-card.pass .number { color: #27ae60; }
        .summary-card.fail .number { color: #e74c3c; }
        .test-results { margin-top: 30px; }
        .test-card {
            background: #16213e;
            border-radius: 10px;
            margin-bottom: 20px;
            overflow: hidden;
            border: 1px solid #0f3460;
        }
        .test-header {
            padding: 20px;
            display: flex;
            justify-content: space-between;
            align-items: center;
            cursor: pointer;
        }
        .test-header:hover { background: rgba(255,255,255,0.05); }
        .test-name { font-size: 1.3em; font-weight: 600; }
        .test-status {
            padding: 5px 15px;
            border-radius: 20px;
            font-weight: bold;
            font-size: 0.9em;
        }
        .test-status.pass { background: #27ae60; }
        .test-status.fail { background: #e74c3c; }
        .test-status.skip { background: #f39c12; }
        .test-details {
            padding: 0 20px 20px;
            border-top: 1px solid #0f3460;
            display: none;
        }
        .test-card.expanded .test-details { display: block; }
        .metric-grid {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(150px, 1fr));
            gap: 15px;
            margin-top: 15px;
        }
        .metric {
            background: rgba(255,255,255,0.05);
            padding: 15px;
            border-radius: 8px;
        }
        .metric-value { font-size: 1.5em; font-weight: bold; color: #667eea; }
        .metric-label { font-size: 0.85em; opacity: 0.7; }
        .progress-bar {
            height: 10px;
            background: #0f3460;
            border-radius: 5px;
            overflow: hidden;
            margin: 20px 0;
        }
        .progress-fill {
            height: 100%;
            background: linear-gradient(90deg, #27ae60, #2ecc71);
            transition: width 0.5s;
        }
        footer {
            text-align: center;
            padding: 30px;
            opacity: 0.7;
            font-size: 0.9em;
        }
    </style>
</head>
<body>
    <header>
        <h1>Yaimbo Test Suite Report</h1>
HTMLHEAD

    # Add metadata
    cat >> "$output_file" << EOF
        <p class="meta">Endpoint: $REPORT_ENDPOINT</p>
        <p class="meta">Generated: $REPORT_TIMESTAMP</p>
    </header>

    <div class="container">
        <div class="summary-grid">
            <div class="summary-card">
                <div class="number">$total</div>
                <div class="label">Total Tests</div>
            </div>
            <div class="summary-card pass">
                <div class="number">$passed</div>
                <div class="label">Passed</div>
            </div>
            <div class="summary-card fail">
                <div class="number">$failed</div>
                <div class="label">Failed</div>
            </div>
            <div class="summary-card">
                <div class="number">${pass_pct}%</div>
                <div class="label">Pass Rate</div>
            </div>
        </div>

        <div class="progress-bar">
            <div class="progress-fill" style="width: ${pass_pct}%"></div>
        </div>

        <div class="test-results">
            <h2>Test Results</h2>
EOF

    # Add each test result
    for test_name in "${!TEST_RESULTS[@]}"; do
        local status="${TEST_STATUS[$test_name]}"
        local json_file="${TEST_RESULTS[$test_name]}"
        local status_class=$(echo "$status" | tr '[:upper:]' '[:lower:]')
        local display_name=$(echo "$test_name" | tr '[:lower:]' '[:upper:]')

        cat >> "$output_file" << EOF
            <div class="test-card" onclick="this.classList.toggle('expanded')">
                <div class="test-header">
                    <span class="test-name">$display_name</span>
                    <span class="test-status $status_class">$status</span>
                </div>
                <div class="test-details">
                    <div class="metric-grid">
EOF

        # Extract metrics based on test type
        if [[ -f "$json_file" ]] && command -v jq &>/dev/null; then
            case "$test_name" in
                load)
                    # Handle both maxrps and single mode JSON formats
                    local test_type=$(jq -r '.test_type // ""' "$json_file" 2>/dev/null)
                    if [[ "$test_type" == "maxrps" ]]; then
                        local rps=$(jq -r '.summary.max_sustainable_rps // "N/A"' "$json_file" 2>/dev/null)
                        local p99_ms=$(jq -r '.summary.verification.p99_ms // "N/A"' "$json_file" 2>/dev/null)
                        cat >> "$output_file" << EOF
                        <div class="metric"><div class="metric-value">$rps</div><div class="metric-label">Max RPS</div></div>
                        <div class="metric"><div class="metric-value">${p99_ms}ms</div><div class="metric-label">p99 Latency</div></div>
EOF
                    else
                        local rps=$(jq -r '.actual_rps // "N/A"' "$json_file" 2>/dev/null)
                        local p50=$(jq -r '.latency.p50 // "N/A"' "$json_file" 2>/dev/null)
                        local p99=$(jq -r '.latency.p99 // "N/A"' "$json_file" 2>/dev/null)
                        cat >> "$output_file" << EOF
                        <div class="metric"><div class="metric-value">$rps</div><div class="metric-label">Requests/sec</div></div>
                        <div class="metric"><div class="metric-value">$p50</div><div class="metric-label">p50 Latency</div></div>
                        <div class="metric"><div class="metric-value">$p99</div><div class="metric-label">p99 Latency</div></div>
EOF
                    fi
                    ;;
                crs)
                    local total=$(jq -r '.results.total // 0' "$json_file" 2>/dev/null)
                    local passed=$(jq -r '.results.passed // 0' "$json_file" 2>/dev/null)
                    local rate=$(jq -r '.results.pass_rate // "N/A"' "$json_file" 2>/dev/null)
                    cat >> "$output_file" << EOF
                        <div class="metric"><div class="metric-value">$total</div><div class="metric-label">Total Tests</div></div>
                        <div class="metric"><div class="metric-value">$passed</div><div class="metric-label">Passed</div></div>
                        <div class="metric"><div class="metric-value">$rate</div><div class="metric-label">Pass Rate</div></div>
EOF
                    ;;
                websocket)
                    local max=$(jq -r '.scaling.max_tested // 0' "$json_file" 2>/dev/null)
                    local throughput=$(jq -r '.echo.throughput_msg_per_sec // "N/A"' "$json_file" 2>/dev/null)
                    cat >> "$output_file" << EOF
                        <div class="metric"><div class="metric-value">$max</div><div class="metric-label">Max Connections</div></div>
                        <div class="metric"><div class="metric-value">$throughput</div><div class="metric-label">Echo msg/s</div></div>
EOF
                    ;;
                bot)
                    local score=$(jq -r '.score // 0' "$json_file" 2>/dev/null)
                    local blocked=$(jq -r '.summary.bot_ua_blocked // 0' "$json_file" 2>/dev/null)
                    local total=$(jq -r '.summary.bot_ua_total // 0' "$json_file" 2>/dev/null)
                    cat >> "$output_file" << EOF
                        <div class="metric"><div class="metric-value">$score</div><div class="metric-label">Detection Score</div></div>
                        <div class="metric"><div class="metric-value">$blocked/$total</div><div class="metric-label">Bot UAs Blocked</div></div>
EOF
                    ;;
                connection)
                    local max_conn=$(jq -r '.scaling.max_connections // "N/A"' "$json_file" 2>/dev/null)
                    local max_rps=$(jq -r '.scaling.max_rps // "N/A"' "$json_file" 2>/dev/null)
                    local p50=$(jq -r '.scaling.best_p50 // "N/A"' "$json_file" 2>/dev/null)
                    local p99=$(jq -r '.scaling.best_p99 // "N/A"' "$json_file" 2>/dev/null)
                    cat >> "$output_file" << EOF
                        <div class="metric"><div class="metric-value">$max_conn</div><div class="metric-label">Max Connections</div></div>
                        <div class="metric"><div class="metric-value">$max_rps</div><div class="metric-label">Max RPS</div></div>
                        <div class="metric"><div class="metric-value">$p50</div><div class="metric-label">Best p50</div></div>
                        <div class="metric"><div class="metric-value">$p99</div><div class="metric-label">Best p99</div></div>
EOF
                    ;;
            esac
        fi

        cat >> "$output_file" << EOF
                    </div>
                </div>
            </div>
EOF
    done

    cat >> "$output_file" << 'HTMLFOOT'
        </div>
    </div>

    <footer>
        <p>Generated by Yaimbo Test Suite</p>
    </footer>
</body>
</html>
HTMLFOOT

    log_info "HTML report: $output_file"
}

# ============================================================================
# Helper Functions
# ============================================================================

# Count tests with specific status
count_status() {
    local target_status="$1"
    local count=0

    for status in "${TEST_STATUS[@]}"; do
        if [[ "$status" == "$target_status" ]]; then
            count=$((count + 1))
        fi
    done

    echo "$count"
}

# ============================================================================
# Main Report Generation
# ============================================================================

# Generate all report formats
# Usage: generate_reports <format> (json|text|html|all)
generate_reports() {
    local format="${1:-all}"

    print_section "Generating Reports"

    case "$format" in
        json)
            generate_json_report "$REPORT_DIR/report.json"
            ;;
        text)
            generate_text_report "$REPORT_DIR/summary.txt"
            ;;
        html)
            generate_html_report "$REPORT_DIR/report.html"
            ;;
        all)
            generate_json_report "$REPORT_DIR/report.json"
            generate_text_report "$REPORT_DIR/summary.txt"
            generate_html_report "$REPORT_DIR/report.html"
            ;;
    esac

    echo ""
    echo "Reports saved to: $REPORT_DIR"
}

# Print final summary to console
print_final_summary() {
    local passed=$(count_status "PASS")
    local failed=$(count_status "FAIL")
    local total=${#TEST_STATUS[@]}

    echo ""
    echo "========================================"
    echo "  TEST SUITE SUMMARY"
    echo "========================================"
    echo ""
    echo "  Total:  $total"
    echo "  Passed: $passed"
    echo "  Failed: $failed"
    echo ""

    if [[ $failed -eq 0 ]]; then
        echo -e "  ${GREEN}ALL TESTS PASSED${NC}"
    else
        echo -e "  ${RED}$failed TEST(S) FAILED${NC}"
    fi

    echo ""
    echo "========================================"
}
