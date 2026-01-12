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
            # Add tool info
            local tool=$(jq -r '.tool // ""' "$json_file" 2>/dev/null)
            [[ -n "$tool" && "$tool" != "null" ]] && echo "  Tool:          $tool" >> "$output_file"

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
                    echo "  Pass Rate:     $rate%" >> "$output_file"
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

    # Extract key highlights from test results
    local highlight_rps="—"
    local highlight_rps_latency="—"
    local highlight_crs_rate="—"
    local highlight_crs_total="0"
    local highlight_bot_score="—"
    local highlight_bot_blocked="0"
    local highlight_bot_total="0"

    # Load test highlights
    local load_json="${TEST_RESULTS[load]:-}"
    if [[ -f "$load_json" ]] && command -v jq &>/dev/null; then
        local test_type=$(jq -r '.test_type // ""' "$load_json" 2>/dev/null)
        if [[ "$test_type" == "maxrps" ]]; then
            highlight_rps=$(jq -r '.summary.max_sustainable_rps // "—"' "$load_json" 2>/dev/null)
            highlight_rps_latency=$(jq -r '.summary.verification.p99_ms // "—"' "$load_json" 2>/dev/null)
        else
            highlight_rps=$(jq -r '.actual_rps // "—"' "$load_json" 2>/dev/null)
        fi
    fi

    # CRS test highlights
    local crs_json="${TEST_RESULTS[crs]:-}"
    if [[ -f "$crs_json" ]] && command -v jq &>/dev/null; then
        highlight_crs_rate=$(jq -r '.results.pass_rate // "—"' "$crs_json" 2>/dev/null)
        highlight_crs_total=$(jq -r '.results.total // 0' "$crs_json" 2>/dev/null)
    fi

    # Bot test highlights
    local bot_json="${TEST_RESULTS[bot]:-}"
    if [[ -f "$bot_json" ]] && command -v jq &>/dev/null; then
        highlight_bot_score=$(jq -r '.score // "—"' "$bot_json" 2>/dev/null)
        highlight_bot_blocked=$(jq -r '.summary.bot_ua_blocked // 0' "$bot_json" 2>/dev/null)
        highlight_bot_total=$(jq -r '.summary.bot_ua_total // 0' "$bot_json" 2>/dev/null)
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
        h2 { margin: 30px 0 20px; color: #667eea; }
        h3 { margin: 20px 0 15px; font-size: 1.1em; opacity: 0.9; }
        .meta { opacity: 0.9; font-size: 0.9em; }

        /* Key Highlights Section */
        .highlights {
            background: linear-gradient(135deg, #0f3460 0%, #16213e 100%);
            border-radius: 15px;
            padding: 30px;
            margin-bottom: 30px;
            border: 2px solid #667eea;
        }
        .highlights h2 {
            margin: 0 0 25px;
            text-align: center;
            color: #fff;
            font-size: 1.5em;
        }
        .highlight-grid {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(280px, 1fr));
            gap: 25px;
        }
        .highlight-card {
            background: rgba(255,255,255,0.05);
            border-radius: 12px;
            padding: 25px;
            text-align: center;
            border: 1px solid rgba(255,255,255,0.1);
        }
        .highlight-card .icon {
            font-size: 2.5em;
            margin-bottom: 10px;
        }
        .highlight-card .value {
            font-size: 3em;
            font-weight: bold;
            background: linear-gradient(135deg, #667eea, #764ba2);
            -webkit-background-clip: text;
            -webkit-text-fill-color: transparent;
            background-clip: text;
        }
        .highlight-card .label {
            font-size: 1.1em;
            margin-top: 5px;
            opacity: 0.8;
        }
        .highlight-card .sublabel {
            font-size: 0.85em;
            opacity: 0.6;
            margin-top: 5px;
        }

        /* Summary Grid */
        .summary-grid {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(150px, 1fr));
            gap: 15px;
            margin-bottom: 30px;
        }
        .summary-card {
            background: #16213e;
            border-radius: 10px;
            padding: 20px;
            text-align: center;
            border: 1px solid #0f3460;
        }
        .summary-card.pass { border-color: #27ae60; }
        .summary-card.fail { border-color: #e74c3c; }
        .summary-card .number { font-size: 2.5em; font-weight: bold; }
        .summary-card .label { opacity: 0.8; margin-top: 5px; font-size: 0.9em; }
        .summary-card.pass .number { color: #27ae60; }
        .summary-card.fail .number { color: #e74c3c; }

        /* Progress Bar */
        .progress-bar {
            height: 8px;
            background: #0f3460;
            border-radius: 4px;
            overflow: hidden;
            margin: 20px 0 30px;
        }
        .progress-fill {
            height: 100%;
            background: linear-gradient(90deg, #27ae60, #2ecc71);
            transition: width 0.5s;
        }

        /* Test Cards */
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

        /* Metrics Grid */
        .metric-grid {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(140px, 1fr));
            gap: 12px;
            margin-top: 15px;
        }
        .metric {
            background: rgba(255,255,255,0.05);
            padding: 15px;
            border-radius: 8px;
        }
        .metric-value { font-size: 1.4em; font-weight: bold; color: #667eea; }
        .metric-label { font-size: 0.8em; opacity: 0.7; }

        /* Technical Details */
        .tech-details {
            background: rgba(0,0,0,0.2);
            border-radius: 8px;
            padding: 15px;
            margin-top: 15px;
            font-size: 0.85em;
        }
        .tech-details h4 {
            color: #667eea;
            margin-bottom: 10px;
            font-size: 0.95em;
        }
        .tech-row {
            display: flex;
            justify-content: space-between;
            padding: 5px 0;
            border-bottom: 1px solid rgba(255,255,255,0.05);
        }
        .tech-row:last-child { border-bottom: none; }
        .tech-label { opacity: 0.6; }
        .tech-value { color: #2ecc71; font-family: monospace; }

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

    # Add metadata and highlights section
    cat >> "$output_file" << EOF
        <p class="meta">Endpoint: $REPORT_ENDPOINT</p>
        <p class="meta">Generated: $REPORT_TIMESTAMP</p>
    </header>

    <div class="container">
        <!-- Key Highlights -->
        <div class="highlights">
            <h2>Key Performance Highlights</h2>
            <div class="highlight-grid">
                <div class="highlight-card">
                    <div class="icon">&#9889;</div>
                    <div class="value">${highlight_rps}</div>
                    <div class="label">Max Requests/sec</div>
                    <div class="sublabel">p99 latency: ${highlight_rps_latency}ms</div>
                </div>
                <div class="highlight-card">
                    <div class="icon">&#128737;</div>
                    <div class="value">${highlight_crs_rate}%</div>
                    <div class="label">OWASP CRS Pass Rate</div>
                    <div class="sublabel">${highlight_crs_total} security rules tested</div>
                </div>
                <div class="highlight-card">
                    <div class="icon">&#129302;</div>
                    <div class="value">${highlight_bot_score}/100</div>
                    <div class="label">Bot Detection Score</div>
                    <div class="sublabel">${highlight_bot_blocked}/${highlight_bot_total} bot UAs blocked</div>
                </div>
            </div>
        </div>

        <!-- Test Summary -->
        <h2>Test Summary</h2>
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
            <h2>Detailed Results</h2>
EOF

    # Add each test result with technical details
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

        # Extract metrics and technical details based on test type
        if [[ -f "$json_file" ]] && command -v jq &>/dev/null; then
            case "$test_name" in
                load)
                    local test_type=$(jq -r '.test_type // ""' "$json_file" 2>/dev/null)
                    local tool=$(jq -r '.tool // "oha"' "$json_file" 2>/dev/null)
                    if [[ "$test_type" == "maxrps" ]]; then
                        local rps=$(jq -r '.summary.max_sustainable_rps // "N/A"' "$json_file" 2>/dev/null)
                        local p99_ms=$(jq -r '.summary.verification.p99_ms // "N/A"' "$json_file" 2>/dev/null)
                        local iterations=$(jq -r '.summary.search_iterations // "N/A"' "$json_file" 2>/dev/null)
                        local duration=$(jq -r '.config.test_duration // 10' "$json_file" 2>/dev/null)
                        local threshold=$(jq -r '.config.success_threshold // 99' "$json_file" 2>/dev/null)
                        local p99_limit=$(jq -r '.config.p99_limit_ms // 100' "$json_file" 2>/dev/null)
                        cat >> "$output_file" << EOF
                        <div class="metric"><div class="metric-value">$rps</div><div class="metric-label">Max RPS</div></div>
                        <div class="metric"><div class="metric-value">${p99_ms}ms</div><div class="metric-label">p99 Latency</div></div>
                        <div class="metric"><div class="metric-value">$iterations</div><div class="metric-label">Search Iterations</div></div>
                    </div>
                    <div class="tech-details">
                        <h4>Technical Details</h4>
                        <div class="tech-row"><span class="tech-label">Tool</span><span class="tech-value">$tool</span></div>
                        <div class="tech-row"><span class="tech-label">Algorithm</span><span class="tech-value">Binary Search</span></div>
                        <div class="tech-row"><span class="tech-label">Duration per test</span><span class="tech-value">${duration}s</span></div>
                        <div class="tech-row"><span class="tech-label">Success threshold</span><span class="tech-value">${threshold}%</span></div>
                        <div class="tech-row"><span class="tech-label">p99 limit</span><span class="tech-value">${p99_limit}ms</span></div>
                    </div>
EOF
                    else
                        local rps=$(jq -r '.actual_rps // "N/A"' "$json_file" 2>/dev/null)
                        local p50=$(jq -r '.latency.p50 // "N/A"' "$json_file" 2>/dev/null)
                        local p99=$(jq -r '.latency.p99 // "N/A"' "$json_file" 2>/dev/null)
                        local duration=$(jq -r '.duration // "N/A"' "$json_file" 2>/dev/null)
                        cat >> "$output_file" << EOF
                        <div class="metric"><div class="metric-value">$rps</div><div class="metric-label">Requests/sec</div></div>
                        <div class="metric"><div class="metric-value">$p50</div><div class="metric-label">p50 Latency</div></div>
                        <div class="metric"><div class="metric-value">$p99</div><div class="metric-label">p99 Latency</div></div>
                    </div>
                    <div class="tech-details">
                        <h4>Technical Details</h4>
                        <div class="tech-row"><span class="tech-label">Tool</span><span class="tech-value">$tool</span></div>
                        <div class="tech-row"><span class="tech-label">Duration</span><span class="tech-value">${duration}s</span></div>
                    </div>
EOF
                    fi
                    ;;
                crs)
                    local total_tests=$(jq -r '.results.total // 0' "$json_file" 2>/dev/null)
                    local passed_tests=$(jq -r '.results.passed // 0' "$json_file" 2>/dev/null)
                    local failed_tests=$(jq -r '.results.failed // 0' "$json_file" 2>/dev/null)
                    local rate=$(jq -r '.results.pass_rate // "N/A"' "$json_file" 2>/dev/null)
                    local duration=$(jq -r '.duration_seconds // "N/A"' "$json_file" 2>/dev/null)
                    local category=$(jq -r '.category // "all"' "$json_file" 2>/dev/null)
                    cat >> "$output_file" << EOF
                        <div class="metric"><div class="metric-value">$total_tests</div><div class="metric-label">Total Tests</div></div>
                        <div class="metric"><div class="metric-value">$passed_tests</div><div class="metric-label">Passed</div></div>
                        <div class="metric"><div class="metric-value">$failed_tests</div><div class="metric-label">Failed</div></div>
                        <div class="metric"><div class="metric-value">${rate}%</div><div class="metric-label">Pass Rate</div></div>
                    </div>
                    <div class="tech-details">
                        <h4>Technical Details</h4>
                        <div class="tech-row"><span class="tech-label">Tool</span><span class="tech-value">go-ftw (OWASP CRS Test Framework)</span></div>
                        <div class="tech-row"><span class="tech-label">Mode</span><span class="tech-value">Cloud (HTTP status validation)</span></div>
                        <div class="tech-row"><span class="tech-label">Category</span><span class="tech-value">$category</span></div>
                        <div class="tech-row"><span class="tech-label">Duration</span><span class="tech-value">${duration}s</span></div>
                    </div>
EOF
                    ;;
                websocket)
                    local max=$(jq -r '.scaling.max_tested // 0' "$json_file" 2>/dev/null)
                    local throughput=$(jq -r '.echo.throughput_msg_per_sec // "N/A"' "$json_file" 2>/dev/null)
                    local echo_latency=$(jq -r '.echo.avg_latency_ms // "N/A"' "$json_file" 2>/dev/null)
                    local duration=$(jq -r '.duration // "N/A"' "$json_file" 2>/dev/null)
                    cat >> "$output_file" << EOF
                        <div class="metric"><div class="metric-value">$max</div><div class="metric-label">Max Connections</div></div>
                        <div class="metric"><div class="metric-value">$throughput</div><div class="metric-label">Echo msg/s</div></div>
                        <div class="metric"><div class="metric-value">${echo_latency}ms</div><div class="metric-label">Avg Latency</div></div>
                    </div>
                    <div class="tech-details">
                        <h4>Technical Details</h4>
                        <div class="tech-row"><span class="tech-label">Tool</span><span class="tech-value">websocat</span></div>
                        <div class="tech-row"><span class="tech-label">Duration</span><span class="tech-value">${duration}s</span></div>
                    </div>
EOF
                    ;;
                bot)
                    local score=$(jq -r '.score // 0' "$json_file" 2>/dev/null)
                    local blocked=$(jq -r '.summary.bot_ua_blocked // 0' "$json_file" 2>/dev/null)
                    local bot_total=$(jq -r '.summary.bot_ua_total // 0' "$json_file" 2>/dev/null)
                    local browser_allowed=$(jq -r '.summary.browser_allowed // 0' "$json_file" 2>/dev/null)
                    local browser_total=$(jq -r '.summary.browser_total // 0' "$json_file" 2>/dev/null)
                    local path_blocked=$(jq -r '.summary.suspicious_paths_blocked // 0' "$json_file" 2>/dev/null)
                    local path_total=$(jq -r '.summary.suspicious_paths_total // 0' "$json_file" 2>/dev/null)
                    local ips=$(jq -r '.config.simulated_ips // "N/A"' "$json_file" 2>/dev/null)
                    cat >> "$output_file" << EOF
                        <div class="metric"><div class="metric-value">$score/100</div><div class="metric-label">Detection Score</div></div>
                        <div class="metric"><div class="metric-value">$blocked/$bot_total</div><div class="metric-label">Bot UAs Blocked</div></div>
                        <div class="metric"><div class="metric-value">$browser_allowed/$browser_total</div><div class="metric-label">Browsers Allowed</div></div>
                        <div class="metric"><div class="metric-value">$path_blocked/$path_total</div><div class="metric-label">Paths Blocked</div></div>
                    </div>
                    <div class="tech-details">
                        <h4>Technical Details</h4>
                        <div class="tech-row"><span class="tech-label">Tool</span><span class="tech-value">curl</span></div>
                        <div class="tech-row"><span class="tech-label">Simulated IPs</span><span class="tech-value">$ips</span></div>
                        <div class="tech-row"><span class="tech-label">Bot UA patterns</span><span class="tech-value">$bot_total</span></div>
                        <div class="tech-row"><span class="tech-label">Browser UA patterns</span><span class="tech-value">$browser_total</span></div>
                    </div>
EOF
                    ;;
                connection)
                    local max_conn=$(jq -r '.scaling.max_connections // "N/A"' "$json_file" 2>/dev/null)
                    local max_rps=$(jq -r '.scaling.max_rps // "N/A"' "$json_file" 2>/dev/null)
                    local p50=$(jq -r '.scaling.best_p50 // "N/A"' "$json_file" 2>/dev/null)
                    local p99=$(jq -r '.scaling.best_p99 // "N/A"' "$json_file" 2>/dev/null)
                    local tool=$(jq -r '.tool // "oha"' "$json_file" 2>/dev/null)
                    local duration=$(jq -r '.duration_per_level // "N/A"' "$json_file" 2>/dev/null)
                    local mode=$(jq -r '.mode // "scaling"' "$json_file" 2>/dev/null)
                    cat >> "$output_file" << EOF
                        <div class="metric"><div class="metric-value">$max_conn</div><div class="metric-label">Max Connections</div></div>
                        <div class="metric"><div class="metric-value">$max_rps</div><div class="metric-label">Max RPS</div></div>
                        <div class="metric"><div class="metric-value">$p50</div><div class="metric-label">Best p50</div></div>
                        <div class="metric"><div class="metric-value">$p99</div><div class="metric-label">Best p99</div></div>
                    </div>
                    <div class="tech-details">
                        <h4>Technical Details</h4>
                        <div class="tech-row"><span class="tech-label">Tool</span><span class="tech-value">$tool</span></div>
                        <div class="tech-row"><span class="tech-label">Mode</span><span class="tech-value">$mode</span></div>
                        <div class="tech-row"><span class="tech-label">Duration per level</span><span class="tech-value">${duration}s</span></div>
                    </div>
EOF
                    ;;
                *)
                    # Generic fallback - just close the metric-grid
                    echo "                    </div>" >> "$output_file"
                    ;;
            esac
        else
            echo "                    </div>" >> "$output_file"
        fi

        cat >> "$output_file" << EOF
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
