#!/usr/bin/env bash
# Regenerate HTML report from existing results
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/common.sh"
source "$SCRIPT_DIR/lib/reporter.sh"

RESULTS_DIR="${1:-$(ls -td results/*/ 2>/dev/null | head -1)}"
if [[ -z "$RESULTS_DIR" ]] || [[ ! -d "$RESULTS_DIR" ]]; then
    echo "Usage: $0 <results_dir>"
    echo "Example: $0 results/20260113_113954"
    exit 1
fi

echo "Regenerating report from: $RESULTS_DIR"

# Get endpoint from existing report.json
ENDPOINT=$(jq -r '.endpoint // "unknown"' "$RESULTS_DIR/report.json" 2>/dev/null)
init_report "$RESULTS_DIR" "$ENDPOINT"

# Re-register test results
for test in crs bot connection websocket load; do
    case "$test" in
        crs)
            FILE=$(ls -t "$RESULTS_DIR/crs/crs_results_"*.json 2>/dev/null | head -1)
            ;;
        bot)
            FILE=$(ls -t "$RESULTS_DIR/bot/bot_summary_"*.json 2>/dev/null | head -1)
            ;;
        connection)
            FILE=$(ls -t "$RESULTS_DIR/connection/connection_summary_"*.json 2>/dev/null | head -1)
            ;;
        websocket)
            FILE=$(ls -t "$RESULTS_DIR/websocket/websocket_summary_"*.json 2>/dev/null | head -1)
            ;;
        load)
            FILE=$(ls -t "$RESULTS_DIR/load/maxrps_"*.json "$RESULTS_DIR/load/load_single_"*.json 2>/dev/null | head -1)
            ;;
    esac
    if [[ -f "$FILE" ]]; then
        add_test_result "$test" "PASS" "$FILE"
        echo "  ✓ $test: $FILE"
    fi
done

generate_reports "html"
echo ""
echo "Report regenerated: $RESULTS_DIR/report.html"
