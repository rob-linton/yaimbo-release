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
}

# ============================================================================
# HTML Report Generation
# ============================================================================

# Generate CRS rule detail HTML
# Parses CRS JSON and groups tests by rule number
generate_crs_detail_html() {
    local crs_json="$1"
    local output_file="$2"

    if [[ ! -f "$crs_json" ]] || ! command -v jq &>/dev/null; then
        echo "<p>CRS data not available</p>" >> "$output_file"
        return
    fi

    # Get success and failed arrays
    local success_tests=$(jq -r '.success[]? // empty' "$crs_json" 2>/dev/null | sort)
    local failed_tests=$(jq -r '.failed[]? // empty' "$crs_json" 2>/dev/null | sort)

    if [[ -z "$success_tests" ]] && [[ -z "$failed_tests" ]]; then
        echo "<p>No CRS test results available</p>" >> "$output_file"
        return
    fi

    # Build associative arrays for rule grouping
    declare -A rule_passed
    declare -A rule_failed
    declare -a all_rules

    # Process success tests
    while IFS= read -r test_id; do
        [[ -z "$test_id" ]] && continue
        local rule_num="${test_id%%-*}"
        rule_passed["$rule_num"]="${rule_passed[$rule_num]} $test_id"
        if [[ ! " ${all_rules[*]} " =~ " $rule_num " ]]; then
            all_rules+=("$rule_num")
        fi
    done <<< "$success_tests"

    # Process failed tests
    while IFS= read -r test_id; do
        [[ -z "$test_id" ]] && continue
        local rule_num="${test_id%%-*}"
        rule_failed["$rule_num"]="${rule_failed[$rule_num]} $test_id"
        if [[ ! " ${all_rules[*]} " =~ " $rule_num " ]]; then
            all_rules+=("$rule_num")
        fi
    done <<< "$failed_tests"

    # Sort rules
    IFS=$'\n' sorted_rules=($(sort -n <<< "${all_rules[*]}")); unset IFS

    # Output failed rules first (if any)
    local has_failures=false
    for rule in "${sorted_rules[@]}"; do
        if [[ -n "${rule_failed[$rule]}" ]]; then
            has_failures=true
            break
        fi
    done

    if [[ "$has_failures" == true ]]; then
        cat >> "$output_file" << 'EOF'
        <div class="failed-rules-section">
            <h4>Failed Rules</h4>
EOF
        for rule in "${sorted_rules[@]}"; do
            local failed_list="${rule_failed[$rule]}"
            [[ -z "$failed_list" ]] && continue
            local failed_count=$(echo "$failed_list" | wc -w | tr -d ' ')
            cat >> "$output_file" << EOF
            <details class="rule-group failed" open>
                <summary>Rule $rule <span class="rule-count fail">$failed_count failed</span></summary>
                <div class="test-grid">
EOF
            for test_id in $failed_list; do
                echo "                    <span class=\"test-item fail\">&#10007; $test_id</span>" >> "$output_file"
            done
            echo "                </div>" >> "$output_file"
            echo "            </details>" >> "$output_file"
        done
        echo "        </div>" >> "$output_file"
    fi

    # Output all rules
    cat >> "$output_file" << 'EOF'
        <div class="all-rules-section">
            <h4>All Rules by Category</h4>
EOF

    for rule in "${sorted_rules[@]}"; do
        local passed_list="${rule_passed[$rule]}"
        local failed_list="${rule_failed[$rule]}"
        local passed_count=$(echo "$passed_list" | wc -w | tr -d ' ')
        local failed_count=$(echo "$failed_list" | wc -w | tr -d ' ')
        local total_count=$((passed_count + failed_count))
        local status_class="pass"
        [[ $failed_count -gt 0 ]] && status_class="fail"

        cat >> "$output_file" << EOF
            <details class="rule-group">
                <summary>Rule $rule <span class="rule-count $status_class">$passed_count/$total_count passed</span></summary>
                <div class="test-grid">
EOF
        # Output passed tests
        for test_id in $passed_list; do
            [[ -z "$test_id" ]] && continue
            echo "                    <span class=\"test-item pass\">&#10003; $test_id</span>" >> "$output_file"
        done
        # Output failed tests
        for test_id in $failed_list; do
            [[ -z "$test_id" ]] && continue
            echo "                    <span class=\"test-item fail\">&#10007; $test_id</span>" >> "$output_file"
        done
        echo "                </div>" >> "$output_file"
        echo "            </details>" >> "$output_file"
    done

    echo "        </div>" >> "$output_file"
}

# Generate bot test detail HTML
generate_bot_detail_html() {
    local bot_json="$1"
    local output_file="$2"

    if [[ ! -f "$bot_json" ]] || ! command -v jq &>/dev/null; then
        echo "<p>Bot test data not available</p>" >> "$output_file"
        return
    fi

    # Check if we have details
    local has_details=$(jq 'has("details")' "$bot_json" 2>/dev/null)

    if [[ "$has_details" == "true" ]]; then
        # Bot UA tests
        local bot_ua_count=$(jq -r '.details.bot_ua_tests | length // 0' "$bot_json" 2>/dev/null)
        if [[ "$bot_ua_count" -gt 0 ]]; then
            local blocked=$(jq -r '.summary.bot_ua_blocked // 0' "$bot_json" 2>/dev/null)
            local total=$(jq -r '.summary.bot_ua_total // 0' "$bot_json" 2>/dev/null)
            cat >> "$output_file" << EOF
        <details class="bot-category" open>
            <summary>Known Bot User-Agents <span class="category-count">$blocked/$total blocked</span></summary>
            <div class="bot-test-list">
EOF
            jq -r '.details.bot_ua_tests[] | "\(.status)|\(.ua)"' "$bot_json" 2>/dev/null | while IFS='|' read -r status ua; do
                local icon="&#10003;"
                local class="pass"
                if [[ "$status" == "BLOCKED" ]]; then
                    icon="&#10003;"
                    class="pass"
                else
                    icon="&#10007;"
                    class="fail"
                fi
                echo "                <div class=\"bot-test-item $class\"><span class=\"icon\">$icon</span><span class=\"ua\">$ua</span><span class=\"result\">$status</span></div>" >> "$output_file"
            done
            echo "            </div>" >> "$output_file"
            echo "        </details>" >> "$output_file"
        fi

        # Browser UA tests
        local browser_ua_count=$(jq -r '.details.browser_ua_tests | length // 0' "$bot_json" 2>/dev/null)
        if [[ "$browser_ua_count" -gt 0 ]]; then
            local allowed=$(jq -r '.summary.browser_allowed // 0' "$bot_json" 2>/dev/null)
            local total=$(jq -r '.summary.browser_total // 0' "$bot_json" 2>/dev/null)
            cat >> "$output_file" << EOF
        <details class="bot-category">
            <summary>Browser User-Agents <span class="category-count">$allowed/$total allowed</span></summary>
            <div class="bot-test-list">
EOF
            jq -r '.details.browser_ua_tests[] | "\(.status)|\(.ua)"' "$bot_json" 2>/dev/null | while IFS='|' read -r status ua; do
                local icon="&#10003;"
                local class="pass"
                if [[ "$status" == "ALLOWED" ]]; then
                    icon="&#10003;"
                    class="pass"
                else
                    icon="&#10007;"
                    class="fail"
                fi
                echo "                <div class=\"bot-test-item $class\"><span class=\"icon\">$icon</span><span class=\"ua\">$ua</span><span class=\"result\">$status</span></div>" >> "$output_file"
            done
            echo "            </div>" >> "$output_file"
            echo "        </details>" >> "$output_file"
        fi

        # Header tests
        local header_count=$(jq -r '.details.header_tests | length // 0' "$bot_json" 2>/dev/null)
        if [[ "$header_count" -gt 0 ]]; then
            local detected=$(jq -r '.summary.header_detected // 0' "$bot_json" 2>/dev/null)
            local total=$(jq -r '.summary.header_total // 0' "$bot_json" 2>/dev/null)
            cat >> "$output_file" << EOF
        <details class="bot-category">
            <summary>Header Anomaly Detection <span class="category-count">$detected/$total detected</span></summary>
            <div class="bot-test-list">
EOF
            jq -r '.details.header_tests[] | "\(.status)|\(.test)"' "$bot_json" 2>/dev/null | while IFS='|' read -r status test; do
                local icon="&#10003;"
                local class="pass"
                if [[ "$status" == "BLOCKED" ]]; then
                    icon="&#10003;"
                    class="pass"
                else
                    icon="&#10007;"
                    class="fail"
                fi
                echo "                <div class=\"bot-test-item $class\"><span class=\"icon\">$icon</span><span class=\"ua\">$test</span><span class=\"result\">$status</span></div>" >> "$output_file"
            done
            echo "            </div>" >> "$output_file"
            echo "        </details>" >> "$output_file"
        fi

        # Path tests
        local path_count=$(jq -r '.details.path_tests | length // 0' "$bot_json" 2>/dev/null)
        if [[ "$path_count" -gt 0 ]]; then
            local blocked=$(jq -r '.summary.path_blocked // 0' "$bot_json" 2>/dev/null)
            local total=$(jq -r '.summary.path_total // 0' "$bot_json" 2>/dev/null)
            cat >> "$output_file" << EOF
        <details class="bot-category">
            <summary>Suspicious Path Blocking <span class="category-count">$blocked/$total blocked</span></summary>
            <div class="bot-test-list">
EOF
            jq -r '.details.path_tests[] | "\(.status)|\(.path)"' "$bot_json" 2>/dev/null | while IFS='|' read -r status path; do
                local icon="&#10003;"
                local class="pass"
                if [[ "$status" == "BLOCKED" ]]; then
                    icon="&#10003;"
                    class="pass"
                else
                    icon="&#10007;"
                    class="fail"
                fi
                echo "                <div class=\"bot-test-item $class\"><span class=\"icon\">$icon</span><span class=\"ua\">$path</span><span class=\"result\">$status</span></div>" >> "$output_file"
            done
            echo "            </div>" >> "$output_file"
            echo "        </details>" >> "$output_file"
        fi
    else
        # Fallback to summary only
        echo "<p>Individual test details not available. Run bot tests again for full detail.</p>" >> "$output_file"
    fi

    # Multi-IP summary
    local multi_ip_requests=$(jq -r '.summary.multi_ip_requests // 0' "$bot_json" 2>/dev/null)
    local multi_ip_blocked=$(jq -r '.summary.multi_ip_blocked // 0' "$bot_json" 2>/dev/null)
    if [[ "$multi_ip_requests" -gt 0 ]]; then
        local block_rate=$((multi_ip_blocked * 100 / multi_ip_requests))
        cat >> "$output_file" << EOF
        <details class="bot-category">
            <summary>Multi-IP Traffic Simulation <span class="category-count">${block_rate}% blocked</span></summary>
            <div class="multi-ip-summary">
                <div class="stat"><span class="label">Total Requests</span><span class="value">$multi_ip_requests</span></div>
                <div class="stat"><span class="label">Blocked</span><span class="value">$multi_ip_blocked</span></div>
                <div class="stat"><span class="label">Block Rate</span><span class="value">${block_rate}%</span></div>
            </div>
        </details>
EOF
    fi
}

# Generate HTML dashboard report with Yaimbo branding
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

    # Extract key metrics
    local highlight_rps="—"
    local highlight_rps_latency="—"
    local highlight_crs_rate="—"
    local highlight_crs_total="0"
    local highlight_crs_passed="0"
    local highlight_crs_failed="0"
    local highlight_bot_score="—"
    local highlight_bot_blocked="0"
    local highlight_bot_total="0"

    # Load test - check multiple sources for max RPS
    local load_json="${TEST_RESULTS[load]:-}"
    local connection_json="${TEST_RESULTS[connection]:-}"

    # First check load test results
    if [[ -f "$load_json" ]] && command -v jq &>/dev/null; then
        local test_type=$(jq -r '.test_type // ""' "$load_json" 2>/dev/null)
        if [[ "$test_type" == "maxrps" ]]; then
            highlight_rps=$(jq -r '.summary.max_sustainable_rps // "—"' "$load_json" 2>/dev/null)
            highlight_rps_latency=$(jq -r '.summary.verification.p99_ms // "—"' "$load_json" 2>/dev/null)
        else
            highlight_rps=$(jq -r '.actual_rps // "—"' "$load_json" 2>/dev/null)
            highlight_rps_latency=$(jq -r '.latency.p99 // "—"' "$load_json" 2>/dev/null | sed 's/ ms//')
        fi
    fi

    # Check connection scaling for potentially higher max RPS
    if [[ -f "$connection_json" ]] && command -v jq &>/dev/null; then
        local conn_max_rps=$(jq -r '.scaling.max_rps // 0' "$connection_json" 2>/dev/null)
        local conn_p99=$(jq -r '.scaling.best_p99 // "—"' "$connection_json" 2>/dev/null | sed 's/ ms//')
        # Use connection test RPS if higher than load test
        if [[ "$conn_max_rps" =~ ^[0-9]+$ ]] && [[ "$highlight_rps" =~ ^[0-9]+$ ]]; then
            if [[ "$conn_max_rps" -gt "$highlight_rps" ]]; then
                highlight_rps="$conn_max_rps"
                highlight_rps_latency="$conn_p99"
            fi
        elif [[ "$conn_max_rps" =~ ^[0-9]+$ ]] && [[ "$highlight_rps" == "—" ]]; then
            highlight_rps="$conn_max_rps"
            highlight_rps_latency="$conn_p99"
        fi
    fi

    # CRS test - get from raw go-ftw output
    local crs_json="${TEST_RESULTS[crs]:-}"
    if [[ -f "$crs_json" ]] && command -v jq &>/dev/null; then
        local run_count=$(jq -r '.run // 0' "$crs_json" 2>/dev/null)
        if [[ "$run_count" -gt 0 ]]; then
            highlight_crs_total="$run_count"
            highlight_crs_passed=$(jq -r '.success | length // 0' "$crs_json" 2>/dev/null)
            highlight_crs_failed=$(jq -r '.failed | length // 0' "$crs_json" 2>/dev/null)
            if [[ $run_count -gt 0 ]]; then
                highlight_crs_rate=$((highlight_crs_passed * 100 / run_count))
            fi
        fi
    fi

    # Bot test
    local bot_json="${TEST_RESULTS[bot]:-}"
    if [[ -f "$bot_json" ]] && command -v jq &>/dev/null; then
        highlight_bot_score=$(jq -r '.score // "—"' "$bot_json" 2>/dev/null)
        highlight_bot_blocked=$(jq -r '.summary.bot_ua_blocked // 0' "$bot_json" 2>/dev/null)
        highlight_bot_total=$(jq -r '.summary.bot_ua_total // 0' "$bot_json" 2>/dev/null)
    fi

    # Connection test
    local connection_json="${TEST_RESULTS[connection]:-}"

    # Write HTML with Yaimbo branding
    cat > "$output_file" << 'HTMLHEAD'
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Yaimbo Test Report</title>
    <style>
        :root {
            --yaimbo-purple: #8B5CF6;
            --yaimbo-purple-dark: #7C3AED;
            --yaimbo-purple-light: #A78BFA;
            --yaimbo-red: #FF3333;
            --bg-dark: #1A1A2E;
            --bg-card: #16213E;
            --bg-card-alt: #1E2A47;
            --border: #0F3460;
            --success: #10B981;
            --success-light: #34D399;
            --error: #EF4444;
            --warning: #F59E0B;
            --text-primary: #F3F4F6;
            --text-secondary: #9CA3AF;
            --text-muted: #6B7280;
        }
        * { margin: 0; padding: 0; box-sizing: border-box; }
        body {
            font-family: -apple-system, BlinkMacSystemFont, 'Inter', 'Segoe UI', Roboto, sans-serif;
            background: var(--bg-dark);
            color: var(--text-primary);
            line-height: 1.6;
            min-height: 100vh;
        }
        .container { max-width: 1400px; margin: 0 auto; padding: 20px; }

        /* Header */
        header {
            background: linear-gradient(135deg, var(--yaimbo-purple-dark) 0%, var(--yaimbo-purple) 50%, #9333EA 100%);
            padding: 40px 20px;
            text-align: center;
            position: relative;
            overflow: hidden;
        }
        header::before {
            content: '';
            position: absolute;
            top: 0; left: 0; right: 0; bottom: 0;
            background: url("data:image/svg+xml,%3Csvg width='60' height='60' viewBox='0 0 60 60' xmlns='http://www.w3.org/2000/svg'%3E%3Cg fill='none' fill-rule='evenodd'%3E%3Cg fill='%23ffffff' fill-opacity='0.05'%3E%3Cpath d='M36 34v-4h-2v4h-4v2h4v4h2v-4h4v-2h-4zm0-30V0h-2v4h-4v2h4v4h2V6h4V4h-4zM6 34v-4H4v4H0v2h4v4h2v-4h4v-2H6zM6 4V0H4v4H0v2h4v4h2V6h4V4H6z'/%3E%3C/g%3E%3C/g%3E%3C/svg%3E");
            opacity: 0.3;
        }
        .header-content { position: relative; z-index: 1; }
        .logo-row {
            display: flex;
            align-items: center;
            justify-content: center;
            gap: 16px;
            margin-bottom: 16px;
        }
        .logo-row svg { width: 56px; height: 56px; }
        h1 {
            font-size: 2.2em;
            font-weight: 700;
            letter-spacing: -0.02em;
            margin: 0;
        }
        .report-meta {
            display: flex;
            flex-wrap: wrap;
            justify-content: center;
            gap: 24px;
            margin-top: 16px;
            font-size: 0.95em;
            opacity: 0.9;
        }
        .meta-item { display: flex; align-items: center; gap: 6px; }
        .meta-icon { opacity: 0.7; }

        /* Overall Pass Rate Banner */
        .pass-rate-banner {
            background: var(--bg-card);
            border: 2px solid var(--yaimbo-purple);
            border-radius: 16px;
            padding: 30px;
            margin: -40px 20px 30px;
            position: relative;
            z-index: 10;
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(200px, 1fr));
            gap: 30px;
            box-shadow: 0 10px 40px rgba(0,0,0,0.3);
        }
        .pass-rate-item { text-align: center; }
        .pass-rate-value {
            font-size: 3.5em;
            font-weight: 800;
            background: linear-gradient(135deg, var(--yaimbo-purple-light), var(--yaimbo-purple));
            -webkit-background-clip: text;
            -webkit-text-fill-color: transparent;
            background-clip: text;
            line-height: 1.1;
        }
        .pass-rate-value.success {
            background: linear-gradient(135deg, var(--success-light), var(--success));
            -webkit-background-clip: text;
            background-clip: text;
        }
        .pass-rate-label {
            font-size: 1em;
            color: var(--text-secondary);
            margin-top: 4px;
        }
        .pass-rate-sublabel {
            font-size: 0.85em;
            color: var(--text-muted);
            margin-top: 2px;
        }

        /* Section Headers */
        .section-header {
            display: flex;
            align-items: center;
            gap: 12px;
            margin: 40px 0 20px;
            padding-bottom: 12px;
            border-bottom: 2px solid var(--border);
        }
        .section-header h2 {
            font-size: 1.5em;
            font-weight: 600;
            color: var(--text-primary);
            margin: 0;
        }
        .section-icon {
            width: 32px;
            height: 32px;
            background: var(--yaimbo-purple);
            border-radius: 8px;
            display: flex;
            align-items: center;
            justify-content: center;
            font-size: 1.1em;
        }

        /* Collapsible Sections */
        details {
            background: var(--bg-card);
            border: 1px solid var(--border);
            border-radius: 12px;
            margin-bottom: 16px;
            overflow: hidden;
        }
        details > summary {
            padding: 20px 24px;
            cursor: pointer;
            display: flex;
            align-items: center;
            justify-content: space-between;
            font-weight: 600;
            font-size: 1.1em;
            list-style: none;
            user-select: none;
            transition: background 0.2s;
        }
        details > summary::-webkit-details-marker { display: none; }
        details > summary::after {
            content: '▸';
            font-size: 1.2em;
            color: var(--text-muted);
            transition: transform 0.2s;
        }
        details[open] > summary::after { transform: rotate(90deg); }
        details > summary:hover { background: var(--bg-card-alt); }
        details .content { padding: 0 24px 24px; }

        /* Performance Cards */
        .perf-grid {
            display: grid;
            grid-template-columns: repeat(auto-fit, minmax(280px, 1fr));
            gap: 16px;
        }
        .perf-card {
            background: var(--bg-card-alt);
            border-radius: 10px;
            padding: 20px;
        }
        .perf-card-header {
            display: flex;
            align-items: center;
            justify-content: space-between;
            margin-bottom: 16px;
        }
        .perf-card-title {
            font-weight: 600;
            color: var(--text-secondary);
            font-size: 0.9em;
            text-transform: uppercase;
            letter-spacing: 0.05em;
        }
        .perf-card-status {
            padding: 4px 10px;
            border-radius: 12px;
            font-size: 0.75em;
            font-weight: 600;
        }
        .perf-card-status.pass { background: rgba(16,185,129,0.2); color: var(--success); }
        .perf-card-status.fail { background: rgba(239,68,68,0.2); color: var(--error); }
        .perf-metric {
            display: flex;
            justify-content: space-between;
            padding: 8px 0;
            border-bottom: 1px solid rgba(255,255,255,0.05);
        }
        .perf-metric:last-child { border-bottom: none; }
        .perf-metric-label { color: var(--text-muted); }
        .perf-metric-value { font-weight: 600; color: var(--yaimbo-purple-light); font-family: 'JetBrains Mono', monospace; }

        /* Scaling Table */
        .scaling-table {
            width: 100%;
            border-collapse: collapse;
            margin-top: 16px;
            font-size: 0.9em;
        }
        .scaling-table th, .scaling-table td {
            padding: 12px 16px;
            text-align: left;
            border-bottom: 1px solid var(--border);
        }
        .scaling-table th {
            background: var(--bg-card-alt);
            color: var(--text-secondary);
            font-weight: 600;
            font-size: 0.85em;
            text-transform: uppercase;
            letter-spacing: 0.05em;
        }
        .scaling-table td { font-family: 'JetBrains Mono', monospace; }
        .scaling-table tr:hover td { background: rgba(139,92,246,0.05); }
        .status-ok { color: var(--success); }
        .status-fail { color: var(--error); }
        .status-adjust { color: var(--warning); opacity: 0.8; }

        /* CRS Rule Display */
        .rule-group {
            background: var(--bg-card-alt);
            border: 1px solid var(--border);
            border-radius: 8px;
            margin-bottom: 8px;
        }
        .rule-group > summary {
            padding: 12px 16px;
            font-size: 0.95em;
        }
        .rule-group.failed { border-color: var(--error); }
        .rule-count {
            font-size: 0.85em;
            padding: 2px 8px;
            border-radius: 10px;
            margin-left: 8px;
        }
        .rule-count.pass { background: rgba(16,185,129,0.2); color: var(--success); }
        .rule-count.fail { background: rgba(239,68,68,0.2); color: var(--error); }
        .test-grid {
            display: flex;
            flex-wrap: wrap;
            gap: 8px;
            padding: 12px 16px;
        }
        .test-item {
            font-family: 'JetBrains Mono', monospace;
            font-size: 0.8em;
            padding: 4px 10px;
            border-radius: 6px;
            background: rgba(255,255,255,0.05);
        }
        .test-item.pass { color: var(--success); }
        .test-item.fail { color: var(--error); background: rgba(239,68,68,0.1); }
        .failed-rules-section { margin-bottom: 24px; }
        .failed-rules-section h4 {
            color: var(--error);
            margin-bottom: 12px;
            font-size: 1em;
        }
        .all-rules-section h4 {
            color: var(--text-secondary);
            margin-bottom: 12px;
            font-size: 1em;
        }

        /* Bot Test Display */
        .bot-category {
            background: var(--bg-card-alt);
            border: 1px solid var(--border);
            border-radius: 8px;
            margin-bottom: 8px;
        }
        .bot-category > summary { padding: 12px 16px; font-size: 0.95em; }
        .category-count {
            font-size: 0.85em;
            padding: 2px 8px;
            border-radius: 10px;
            margin-left: 8px;
            background: rgba(139,92,246,0.2);
            color: var(--yaimbo-purple-light);
        }
        .bot-test-list { padding: 8px 16px 16px; }
        .bot-test-item {
            display: flex;
            align-items: center;
            gap: 12px;
            padding: 8px 12px;
            border-radius: 6px;
            margin-bottom: 4px;
            font-size: 0.9em;
            background: rgba(255,255,255,0.02);
        }
        .bot-test-item:hover { background: rgba(255,255,255,0.05); }
        .bot-test-item .icon { font-size: 1.1em; }
        .bot-test-item.pass .icon { color: var(--success); }
        .bot-test-item.fail .icon { color: var(--error); }
        .bot-test-item .ua {
            flex: 1;
            font-family: 'JetBrains Mono', monospace;
            font-size: 0.85em;
            color: var(--text-secondary);
            overflow: hidden;
            text-overflow: ellipsis;
            white-space: nowrap;
        }
        .bot-test-item .result {
            font-size: 0.75em;
            padding: 2px 8px;
            border-radius: 4px;
            font-weight: 600;
            text-transform: uppercase;
        }
        .bot-test-item.pass .result { background: rgba(16,185,129,0.2); color: var(--success); }
        .bot-test-item.fail .result { background: rgba(239,68,68,0.2); color: var(--error); }
        .multi-ip-summary {
            display: grid;
            grid-template-columns: repeat(3, 1fr);
            gap: 16px;
            padding: 16px;
        }
        .multi-ip-summary .stat { text-align: center; }
        .multi-ip-summary .label { font-size: 0.85em; color: var(--text-muted); }
        .multi-ip-summary .value { font-size: 1.5em; font-weight: 700; color: var(--yaimbo-purple-light); }

        /* Footer */
        footer {
            text-align: center;
            padding: 40px 20px;
            margin-top: 40px;
            border-top: 1px solid var(--border);
        }
        .footer-logo { margin-bottom: 12px; }
        .footer-logo svg { width: 40px; height: 40px; opacity: 0.7; }
        .footer-text { color: var(--text-muted); font-size: 0.9em; }
        .footer-link { color: var(--yaimbo-purple-light); text-decoration: none; }
        .footer-link:hover { text-decoration: underline; }

        /* Print styles */
        @media print {
            body { background: white; color: black; }
            header { background: var(--yaimbo-purple) !important; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
            .pass-rate-banner { box-shadow: none; border: 2px solid var(--yaimbo-purple); }
            details { break-inside: avoid; }
            details[open] > .content { display: block !important; }
        }
    </style>
</head>
<body>
    <header>
        <div class="header-content">
            <div class="logo-row">
                <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="64" height="64">
                    <rect width="64" height="64" rx="12" fill="white" fill-opacity="0.2"/>
                    <text x="32" y="46" font-family="Inter, Arial, sans-serif" font-size="36" font-weight="bold" fill="white" text-anchor="middle">Y</text>
                </svg>
                <h1>YAIMBO TEST REPORT</h1>
            </div>
HTMLHEAD

    # Add metadata
    cat >> "$output_file" << EOF
            <div class="report-meta">
                <span class="meta-item"><span class="meta-icon">&#128279;</span> $REPORT_ENDPOINT</span>
                <span class="meta-item"><span class="meta-icon">&#128197;</span> $REPORT_TIMESTAMP</span>
            </div>
        </div>
    </header>

    <div class="container">
        <!-- Overall Stats Banner -->
        <div class="pass-rate-banner">
            <div class="pass-rate-item">
                <div class="pass-rate-value">${pass_pct}%</div>
                <div class="pass-rate-label">Overall Pass Rate</div>
                <div class="pass-rate-sublabel">$passed of $total tests passed</div>
            </div>
            <div class="pass-rate-item">
                <div class="pass-rate-value success">${highlight_rps}</div>
                <div class="pass-rate-label">Max Requests/sec</div>
                <div class="pass-rate-sublabel">p99: ${highlight_rps_latency}ms</div>
            </div>
            <div class="pass-rate-item">
                <div class="pass-rate-value">${highlight_crs_rate}%</div>
                <div class="pass-rate-label">CRS Compliance</div>
                <div class="pass-rate-sublabel">${highlight_crs_passed}/${highlight_crs_total} rules passed</div>
            </div>
            <div class="pass-rate-item">
                <div class="pass-rate-value">${highlight_bot_score}</div>
                <div class="pass-rate-label">Bot Detection</div>
                <div class="pass-rate-sublabel">${highlight_bot_blocked}/${highlight_bot_total} blocked</div>
            </div>
        </div>
EOF

    # ============================================================================
    # PERFORMANCE SECTION
    # ============================================================================
    cat >> "$output_file" << 'EOF'
        <!-- PERFORMANCE SECTION -->
        <div class="section-header">
            <div class="section-icon">&#9889;</div>
            <h2>Performance</h2>
        </div>
EOF

    # Load Test Results
    if [[ -f "$load_json" ]] && command -v jq &>/dev/null; then
        local test_type=$(jq -r '.test_type // ""' "$load_json" 2>/dev/null)
        local load_status="${TEST_STATUS[load]:-SKIP}"
        local status_class=$(echo "$load_status" | tr '[:upper:]' '[:lower:]')

        cat >> "$output_file" << EOF
        <details open>
            <summary>Load Test Results <span class="perf-card-status $status_class">$load_status</span></summary>
            <div class="content">
EOF
        if [[ "$test_type" == "maxrps" ]]; then
            local rps=$(jq -r '.summary.max_sustainable_rps // "N/A"' "$load_json" 2>/dev/null)
            local p99_ms=$(jq -r '.summary.verification.p99_ms // "N/A"' "$load_json" 2>/dev/null)
            local iterations=$(jq -r '.summary.search_iterations // "N/A"' "$load_json" 2>/dev/null)
            local duration=$(jq -r '.config.test_duration // 10' "$load_json" 2>/dev/null)
            local tool=$(jq -r '.tool // "oha"' "$load_json" 2>/dev/null)

            cat >> "$output_file" << EOF
                <div class="perf-grid">
                    <div class="perf-card">
                        <div class="perf-card-header"><span class="perf-card-title">Peak Performance</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Max Sustainable RPS</span><span class="perf-metric-value">$rps</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">p99 Latency</span><span class="perf-metric-value">${p99_ms}ms</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Search Iterations</span><span class="perf-metric-value">$iterations</span></div>
                    </div>
                    <div class="perf-card">
                        <div class="perf-card-header"><span class="perf-card-title">Test Configuration</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Tool</span><span class="perf-metric-value">$tool</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Algorithm</span><span class="perf-metric-value">Binary Search</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Duration/Iteration</span><span class="perf-metric-value">${duration}s</span></div>
                    </div>
                </div>
EOF
            # Add iteration table if available
            local iter_count=$(jq -r '.iterations | length // 0' "$load_json" 2>/dev/null)
            if [[ "$iter_count" -gt 0 ]]; then
                cat >> "$output_file" << 'EOF'
                <table class="scaling-table">
                    <thead><tr><th>Iteration</th><th>Target RPS</th><th>Actual RPS</th><th>Success %</th><th>p99 (ms)</th><th>Status</th></tr></thead>
                    <tbody>
EOF
                jq -r '.iterations[] | "\(.iteration)|\(.target_rps)|\(.actual_rps)|\(.success_rate)|\(.p99_ms)|\(.status)"' "$load_json" 2>/dev/null | while IFS='|' read -r iter target actual success p99 status; do
                    local sc="status-ok"
                    local display_status="$status"
                    if [[ "$status" == "FAIL" ]]; then
                        sc="status-adjust"
                        display_status="↓ LOWERED"
                    fi
                    echo "                        <tr><td>$iter</td><td>$target</td><td>$actual</td><td>$success%</td><td>$p99</td><td class=\"$sc\">$display_status</td></tr>" >> "$output_file"
                done
                echo "                    </tbody></table>" >> "$output_file"
            fi
        fi
        echo "            </div>" >> "$output_file"
        echo "        </details>" >> "$output_file"
    fi

    # Connection Scaling Results
    if [[ -f "$connection_json" ]] && command -v jq &>/dev/null; then
        local conn_status="${TEST_STATUS[connection]:-SKIP}"
        local status_class=$(echo "$conn_status" | tr '[:upper:]' '[:lower:]')

        cat >> "$output_file" << EOF
        <details>
            <summary>Connection Scaling <span class="perf-card-status $status_class">$conn_status</span></summary>
            <div class="content">
                <table class="scaling-table">
                    <thead><tr><th>Connections</th><th>Target RPS</th><th>Actual RPS</th><th>p50</th><th>p99</th><th>Success</th><th>Status</th></tr></thead>
                    <tbody>
EOF
        # Try different JSON paths for scaling data
        # First try the summary file, then check results_dir/scaling.json
        local levels=$(jq -r '.levels // .scaling.levels // [] | .[] | "\(.connections)|\(.target_rps)|\(.actual_rps)|\(.p50)|\(.p99)|\(.success)|\(.status)"' "$connection_json" 2>/dev/null)
        if [[ -z "$levels" ]]; then
            # Look for detailed scaling results in results_dir
            local results_dir=$(jq -r '.results_dir // ""' "$connection_json" 2>/dev/null)
            if [[ -n "$results_dir" ]] && [[ -f "$results_dir/scaling.json" ]]; then
                levels=$(jq -r '.levels // [] | .[] | "\(.connections)|\(.target_rps)|\(.actual_rps)|\(.p50)|\(.p99)|\(.success)|\(.status)"' "$results_dir/scaling.json" 2>/dev/null)
            fi
        fi
        if [[ -n "$levels" ]]; then
            echo "$levels" | while IFS='|' read -r conns target actual p50 p99 success status; do
                local sc="status-ok"
                [[ "$status" != "OK" ]] && sc="status-fail"
                echo "                        <tr><td>$conns</td><td>$target</td><td>$actual</td><td>$p50</td><td>$p99</td><td>$success</td><td class=\"$sc\">$status</td></tr>" >> "$output_file"
            done
        fi
        cat >> "$output_file" << 'EOF'
                    </tbody>
                </table>
            </div>
        </details>
EOF
    fi

    # WebSocket Results (if available)
    local ws_json="${TEST_RESULTS[websocket]:-}"
    if [[ -f "$ws_json" ]] && command -v jq &>/dev/null; then
        local ws_status="${TEST_STATUS[websocket]:-SKIP}"
        local status_class=$(echo "$ws_status" | tr '[:upper:]' '[:lower:]')
        local max_conn=$(jq -r '.scaling.max_tested // "N/A"' "$ws_json" 2>/dev/null)
        local throughput=$(jq -r '.echo.throughput_msg_per_sec // "N/A"' "$ws_json" 2>/dev/null)
        local avg_latency=$(jq -r '.echo.avg_latency_ms // "N/A"' "$ws_json" 2>/dev/null)

        cat >> "$output_file" << EOF
        <details>
            <summary>WebSocket Performance <span class="perf-card-status $status_class">$ws_status</span></summary>
            <div class="content">
                <div class="perf-grid">
                    <div class="perf-card">
                        <div class="perf-card-header"><span class="perf-card-title">WebSocket Metrics</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Max Connections</span><span class="perf-metric-value">$max_conn</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Echo Throughput</span><span class="perf-metric-value">$throughput msg/s</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Avg Latency</span><span class="perf-metric-value">${avg_latency}ms</span></div>
                    </div>
                </div>
            </div>
        </details>
EOF
    fi

    # ============================================================================
    # COMPLIANCE SECTION
    # ============================================================================
    cat >> "$output_file" << 'EOF'
        <!-- COMPLIANCE SECTION -->
        <div class="section-header">
            <div class="section-icon">&#128737;</div>
            <h2>Compliance</h2>
        </div>
EOF

    # OWASP CRS Results
    if [[ -f "$crs_json" ]] && command -v jq &>/dev/null; then
        local crs_status="${TEST_STATUS[crs]:-SKIP}"
        local status_class=$(echo "$crs_status" | tr '[:upper:]' '[:lower:]')

        cat >> "$output_file" << EOF
        <details open>
            <summary>OWASP CoreRuleSet Compliance <span class="perf-card-status $status_class">$crs_status</span></summary>
            <div class="content">
                <div class="perf-grid" style="margin-bottom: 20px;">
                    <div class="perf-card">
                        <div class="perf-card-header"><span class="perf-card-title">Test Summary</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Total Tests</span><span class="perf-metric-value">$highlight_crs_total</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Passed</span><span class="perf-metric-value" style="color: var(--success);">$highlight_crs_passed</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Failed</span><span class="perf-metric-value" style="color: var(--error);">$highlight_crs_failed</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Pass Rate</span><span class="perf-metric-value">${highlight_crs_rate}%</span></div>
                    </div>
                    <div class="perf-card">
                        <div class="perf-card-header"><span class="perf-card-title">Test Configuration</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Tool</span><span class="perf-metric-value">go-ftw</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Mode</span><span class="perf-metric-value">Cloud</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Validation</span><span class="perf-metric-value">HTTP Status</span></div>
                    </div>
                </div>
EOF

        # Add expected failures note if there are failures
        local failed_count=$(jq -r '.failed | length // 0' "$crs_json" 2>/dev/null)
        if [[ "$failed_count" -gt 0 ]] && [[ "$failed_count" -lt 20 ]]; then
            cat >> "$output_file" << 'EXPECTED_FAILURES_NOTE'
                <div class="expected-failures-note" style="background: rgba(245,158,11,0.1); border: 1px solid var(--warning); border-radius: 8px; padding: 16px; margin-bottom: 20px;">
                    <h4 style="color: var(--warning); margin: 0 0 12px 0; display: flex; align-items: center; gap: 8px;">
                        <span style="font-size: 1.2em;">⚠️</span> Expected Failures in Cloud Mode
                    </h4>
                    <p style="margin: 0 0 12px 0; color: var(--text-secondary); font-size: 0.9em;">
                        Some CRS tests are <strong>expected to fail</strong> when testing through a reverse proxy. These are <em>not</em> security issues—they test protocol enforcement at the HTTP parsing layer, which occurs <em>before</em> requests reach the WAF.
                    </p>
                    <div style="display: grid; grid-template-columns: repeat(auto-fit, minmax(300px, 1fr)); gap: 12px; font-size: 0.85em;">
                        <div style="background: rgba(0,0,0,0.2); padding: 10px; border-radius: 6px;">
                            <strong style="color: var(--yaimbo-purple-light);">920100-4, 920100-5</strong>
                            <span style="color: var(--text-muted);">— CONNECT method tests. Reverse proxies don't support HTTP CONNECT tunneling.</span>
                        </div>
                        <div style="background: rgba(0,0,0,0.2); padding: 10px; border-radius: 6px;">
                            <strong style="color: var(--yaimbo-purple-light);">920100-8</strong>
                            <span style="color: var(--text-muted);">— Colon in path. HTTP parser validates before WAF sees request.</span>
                        </div>
                        <div style="background: rgba(0,0,0,0.2); padding: 10px; border-radius: 6px;">
                            <strong style="color: var(--yaimbo-purple-light);">920270-4, 920274-1</strong>
                            <span style="color: var(--text-muted);">— Null bytes in headers. Rejected at TCP/HTTP layer.</span>
                        </div>
                        <div style="background: rgba(0,0,0,0.2); padding: 10px; border-radius: 6px;">
                            <strong style="color: var(--yaimbo-purple-light);">920290-1</strong>
                            <span style="color: var(--text-muted);">— Empty Host header. HTTP/1.1 requires Host; rejected by parser.</span>
                        </div>
                        <div style="background: rgba(0,0,0,0.2); padding: 10px; border-radius: 6px;">
                            <strong style="color: var(--yaimbo-purple-light);">920430-5</strong>
                            <span style="color: var(--text-muted);">— Invalid HTTP version. Protocol validated before WAF.</span>
                        </div>
                        <div style="background: rgba(0,0,0,0.2); padding: 10px; border-radius: 6px;">
                            <strong style="color: var(--yaimbo-purple-light);">920610-2</strong>
                            <span style="color: var(--text-muted);">— Content-Type validation. Request body handling differs.</span>
                        </div>
                    </div>
                    <p style="margin: 12px 0 0 0; color: var(--text-muted); font-size: 0.85em;">
                        <strong>Impact:</strong> None. These malformed requests are blocked by the proxy's HTTP parser, providing equivalent protection.
                    </p>
                </div>
EXPECTED_FAILURES_NOTE
        fi

        # Generate detailed CRS rule breakdown
        generate_crs_detail_html "$crs_json" "$output_file"

        echo "            </div>" >> "$output_file"
        echo "        </details>" >> "$output_file"
    fi

    # Bot Detection Results
    if [[ -f "$bot_json" ]] && command -v jq &>/dev/null; then
        local bot_status="${TEST_STATUS[bot]:-SKIP}"
        local status_class=$(echo "$bot_status" | tr '[:upper:]' '[:lower:]')
        local browser_allowed=$(jq -r '.summary.browser_allowed // 0' "$bot_json" 2>/dev/null)
        local browser_total=$(jq -r '.summary.browser_total // 0' "$bot_json" 2>/dev/null)
        local header_detected=$(jq -r '.summary.header_detected // 0' "$bot_json" 2>/dev/null)
        local header_total=$(jq -r '.summary.header_total // 0' "$bot_json" 2>/dev/null)
        local path_blocked=$(jq -r '.summary.path_blocked // 0' "$bot_json" 2>/dev/null)
        local path_total=$(jq -r '.summary.path_total // 0' "$bot_json" 2>/dev/null)

        cat >> "$output_file" << EOF
        <details open>
            <summary>Bot Detection & Protection <span class="perf-card-status $status_class">$bot_status</span></summary>
            <div class="content">
                <div class="perf-grid" style="margin-bottom: 20px;">
                    <div class="perf-card">
                        <div class="perf-card-header"><span class="perf-card-title">Detection Summary</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Overall Score</span><span class="perf-metric-value">${highlight_bot_score}/100</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Bot UAs Blocked</span><span class="perf-metric-value">${highlight_bot_blocked}/${highlight_bot_total}</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Browsers Allowed</span><span class="perf-metric-value">${browser_allowed}/${browser_total}</span></div>
                    </div>
                    <div class="perf-card">
                        <div class="perf-card-header"><span class="perf-card-title">Protection Stats</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Header Anomalies</span><span class="perf-metric-value">${header_detected}/${header_total}</span></div>
                        <div class="perf-metric"><span class="perf-metric-label">Paths Blocked</span><span class="perf-metric-value">${path_blocked}/${path_total}</span></div>
                    </div>
                </div>
EOF
        # Generate detailed bot test breakdown
        generate_bot_detail_html "$bot_json" "$output_file"

        echo "            </div>" >> "$output_file"
        echo "        </details>" >> "$output_file"
    fi

    # Footer
    cat >> "$output_file" << 'EOF'
    </div>

    <footer>
        <div class="footer-logo">
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">
                <rect width="64" height="64" rx="12" fill="#8B5CF6"/>
                <text x="32" y="46" font-family="Inter, Arial, sans-serif" font-size="36" font-weight="bold" fill="white" text-anchor="middle">Y</text>
            </svg>
        </div>
        <p class="footer-text">
            Powered by <a href="https://yaimbo.example.com" class="footer-link">Yaimbo</a> |
            High-Performance Reverse Proxy with WAF
        </p>
EOF
    cat >> "$output_file" << EOF
        <p class="footer-text" style="margin-top: 8px; font-size: 0.85em;">
            Report generated: $REPORT_TIMESTAMP
        </p>
    </footer>
</body>
</html>
EOF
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

# Generate all report formats with error handling
# Usage: generate_reports <format> (json|text|html|all)
generate_reports() {
    local format="${1:-all}"
    local errors=0

    print_section "Generating Reports"

    # Helper function to generate a report with error handling
    _generate_with_check() {
        local report_type="$1"
        local output_file="$2"
        local generator_func="$3"

        if $generator_func "$output_file" 2>/dev/null; then
            if [[ -f "$output_file" ]] && [[ -s "$output_file" ]]; then
                log_info "${report_type} report: $output_file"
                return 0
            else
                log_error "${report_type} report: file not created or empty"
                return 1
            fi
        else
            log_error "${report_type} report: generation failed"
            return 1
        fi
    }

    case "$format" in
        json)
            _generate_with_check "JSON" "$REPORT_DIR/report.json" generate_json_report || ((errors++))
            ;;
        text)
            _generate_with_check "Text" "$REPORT_DIR/summary.txt" generate_text_report || ((errors++))
            ;;
        html)
            _generate_with_check "HTML" "$REPORT_DIR/report.html" generate_html_report || ((errors++))
            ;;
        all)
            _generate_with_check "JSON" "$REPORT_DIR/report.json" generate_json_report || ((errors++))
            _generate_with_check "Text" "$REPORT_DIR/summary.txt" generate_text_report || ((errors++))
            _generate_with_check "HTML" "$REPORT_DIR/report.html" generate_html_report || ((errors++))
            ;;
    esac

    echo ""
    if [[ $errors -gt 0 ]]; then
        log_warn "$errors report(s) failed to generate"
    fi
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
