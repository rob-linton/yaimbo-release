#!/bin/bash
# OWASP CRS Test Runner for fh-client
#
# This script:
# 1. Starts the Docker test environment (fh-client + Redis + Albedo)
# 2. Loads CRS rules into Redis
# 3. Runs go-ftw tests against the official CRS test suite
# 4. Generates a test report
#
# Prerequisites:
# - Docker and Docker Compose
# - go-ftw: go install github.com/coreruleset/go-ftw@latest
# - coreruleset repo cloned (or specify path)

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RESULTS_DIR="$SCRIPT_DIR/results"
CRS_TESTS_DIR="${CRS_TESTS_DIR:-$SCRIPT_DIR/coreruleset/tests/regression/tests}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${GREEN}=== OWASP CRS Test Suite for fh-client ===${NC}"
echo ""

# Check prerequisites
check_prerequisites() {
    echo "Checking prerequisites..."

    if ! command -v docker &> /dev/null; then
        echo -e "${RED}ERROR: docker not found${NC}"
        exit 1
    fi

    if ! command -v docker-compose &> /dev/null && ! docker compose version &> /dev/null; then
        echo -e "${RED}ERROR: docker-compose not found${NC}"
        exit 1
    fi

    if ! command -v go-ftw &> /dev/null; then
        echo -e "${YELLOW}WARNING: go-ftw not found. Install with:${NC}"
        echo "  go install github.com/coreruleset/go-ftw@latest"
        echo ""
        echo "Attempting to continue anyway..."
    fi

    if [ ! -d "$CRS_TESTS_DIR" ]; then
        echo -e "${YELLOW}CRS tests not found at: $CRS_TESTS_DIR${NC}"
        echo "Cloning coreruleset..."
        git clone --depth 1 https://github.com/coreruleset/coreruleset.git "$SCRIPT_DIR/coreruleset"
        CRS_TESTS_DIR="$SCRIPT_DIR/coreruleset/tests/regression/tests"
    fi

    echo -e "${GREEN}Prerequisites OK${NC}"
    echo ""
}

# Start test environment
start_environment() {
    echo "Starting test environment..."
    cd "$SCRIPT_DIR"

    # Build and start containers
    docker compose up -d --build

    echo "Waiting for services to be ready..."

    # Wait for Redis
    for i in {1..30}; do
        if docker compose exec -T redis redis-cli ping 2>/dev/null | grep -q PONG; then
            echo "  Redis: ready"
            break
        fi
        sleep 1
    done

    # Wait for fh-client
    for i in {1..60}; do
        if curl -s http://localhost:8080/health 2>/dev/null | grep -q ok; then
            echo "  fh-client: ready"
            break
        fi
        sleep 1
    done

    # Wait for Albedo
    for i in {1..30}; do
        if curl -s http://localhost:8888/ 2>/dev/null; then
            echo "  Albedo: ready"
            break
        fi
        sleep 1
    done

    echo -e "${GREEN}Test environment started${NC}"
    echo ""
}

# Stop test environment
stop_environment() {
    echo "Stopping test environment..."
    cd "$SCRIPT_DIR"
    docker compose down -v
    echo -e "${GREEN}Test environment stopped${NC}"
}

# Run go-ftw tests
run_tests() {
    echo "Running go-ftw CRS tests..."
    mkdir -p "$RESULTS_DIR"

    local timestamp=$(date +%Y%m%d_%H%M%S)
    local output_file="$RESULTS_DIR/ftw-results-$timestamp.json"
    local summary_file="$RESULTS_DIR/ftw-summary-$timestamp.txt"

    # Run tests with JSON output
    if command -v go-ftw &> /dev/null; then
        go-ftw run \
            --config "$SCRIPT_DIR/.ftw.yaml" \
            --dir "$CRS_TESTS_DIR" \
            --output json \
            2>&1 | tee "$output_file"

        # Also generate human-readable summary
        go-ftw run \
            --config "$SCRIPT_DIR/.ftw.yaml" \
            --dir "$CRS_TESTS_DIR" \
            2>&1 | tee "$summary_file"
    else
        echo -e "${RED}ERROR: go-ftw not installed${NC}"
        echo "Install with: go install github.com/coreruleset/go-ftw@latest"
        exit 1
    fi

    echo ""
    echo -e "${GREEN}Test results saved to:${NC}"
    echo "  JSON: $output_file"
    echo "  Summary: $summary_file"
}

# Run specific category tests
run_category() {
    local category="$1"
    echo "Running tests for category: $category"

    if [ -z "$category" ]; then
        echo -e "${RED}ERROR: No category specified${NC}"
        echo "Usage: $0 category <CATEGORY_NAME>"
        echo "Example: $0 category REQUEST-942-APPLICATION-ATTACK-SQLI"
        exit 1
    fi

    local category_dir="$CRS_TESTS_DIR/$category"
    if [ ! -d "$category_dir" ]; then
        echo -e "${RED}ERROR: Category not found: $category_dir${NC}"
        exit 1
    fi

    go-ftw run \
        --config "$SCRIPT_DIR/.ftw.yaml" \
        --dir "$category_dir" \
        2>&1
}

# Run a single test by ID
run_single() {
    local test_id="$1"
    echo "Running single test: $test_id"

    if [ -z "$test_id" ]; then
        echo -e "${RED}ERROR: No test ID specified${NC}"
        echo "Usage: $0 single <TEST_ID>"
        echo "Example: $0 single 942100-1"
        exit 1
    fi

    go-ftw run \
        --config "$SCRIPT_DIR/.ftw.yaml" \
        --dir "$CRS_TESTS_DIR" \
        -i "${test_id}$" \
        --trace \
        2>&1
}

# Generate HTML report from JSON results
generate_report() {
    local json_file="${1:-$(ls -t $RESULTS_DIR/ftw-results-*.json 2>/dev/null | head -1)}"

    if [ -z "$json_file" ] || [ ! -f "$json_file" ]; then
        echo -e "${RED}ERROR: No results file found${NC}"
        exit 1
    fi

    echo "Generating report from: $json_file"

    # Simple summary using jq if available
    if command -v jq &> /dev/null; then
        local passed=$(jq '.passed // 0' "$json_file")
        local failed=$(jq '.failed // 0' "$json_file")
        local skipped=$(jq '.skipped // 0' "$json_file")
        local total=$((passed + failed + skipped))
        local pass_rate=$(echo "scale=2; $passed * 100 / $total" | bc)

        echo ""
        echo -e "${GREEN}=== Test Summary ===${NC}"
        echo "Total:   $total"
        echo "Passed:  $passed"
        echo "Failed:  $failed"
        echo "Skipped: $skipped"
        echo "Pass Rate: ${pass_rate}%"
    else
        echo "Install jq for detailed report generation"
    fi
}

# Print usage
usage() {
    echo "Usage: $0 <command> [options]"
    echo ""
    echo "Commands:"
    echo "  start     Start the test environment"
    echo "  stop      Stop the test environment"
    echo "  test      Run full CRS test suite"
    echo "  category  Run tests for a specific category"
    echo "  single    Run a single test by ID"
    echo "  report    Generate report from latest results"
    echo "  all       Start environment, run tests, generate report"
    echo ""
    echo "Examples:"
    echo "  $0 all                                    # Full test run"
    echo "  $0 test                                   # Run tests (env must be running)"
    echo "  $0 category REQUEST-942-APPLICATION-ATTACK-SQLI"
    echo "  $0 single 942100-1"
    echo ""
    echo "Environment variables:"
    echo "  CRS_TESTS_DIR  Path to CRS tests (default: ./coreruleset/tests/regression/tests)"
}

# Main
case "${1:-all}" in
    start)
        check_prerequisites
        start_environment
        ;;
    stop)
        stop_environment
        ;;
    test)
        run_tests
        ;;
    category)
        run_category "$2"
        ;;
    single)
        run_single "$2"
        ;;
    report)
        generate_report "$2"
        ;;
    all)
        check_prerequisites
        start_environment
        trap stop_environment EXIT
        run_tests
        generate_report
        ;;
    help|--help|-h)
        usage
        ;;
    *)
        echo -e "${RED}Unknown command: $1${NC}"
        usage
        exit 1
        ;;
esac
