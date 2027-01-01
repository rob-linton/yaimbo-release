# Yaimbo Test Suite

A comprehensive test suite for validating Yaimbo reverse proxy installations. This standalone package allows third parties to test their Yaimbo deployments for performance, security, and functionality.

## Features

- **Load Testing**: RPS, latency, and throughput benchmarks
- **OWASP CRS Testing**: 4,100+ WAF rule validation tests
- **WebSocket Testing**: Connection scaling and echo performance
- **Bot Detection Testing**: User-Agent and header-based detection
- **Connection Scaling**: HTTP connection handling tests
- **Multi-Format Reports**: JSON, text, and HTML dashboards

## Quick Start

```bash
# 1. Clone the test suite
git clone https://github.com/rob-linton/yaimbo-release.git
cd yaimbo-release/public/yaimbo-test-suite

# 2. Install dependencies
./install.sh --install

# 3. Run tests against your Yaimbo instance
./run-tests.sh --endpoint https://your-proxy.example.com
```

## Prerequisites

### Required

- **bash** 4.0+ (macOS users: install via `brew install bash`)
- **curl**
- **jq** (for report generation)
- **git** (for CRS test suite)

### Test-Specific

| Test Suite | Tool | Installation |
|------------|------|--------------|
| Load Testing | oha (preferred), wrk2, or wrk | `brew install oha` / `cargo install oha` |
| CRS Testing | go-ftw | `go install github.com/coreruleset/go-ftw@latest` |
| WebSocket Testing | websocat | `brew install websocat` / `cargo install websocat` |

### Platform Support

- **macOS** (ARM64/Apple Silicon) - Primary development platform
- **Ubuntu** (AMD64) - Tested and supported
- **Docker** - Cross-platform container support

## Installation

### Automatic Installation

```bash
# Check what's missing
./install.sh --check

# Install missing dependencies
./install.sh --install
```

### Manual Installation (macOS)

```bash
brew install oha websocat jq
go install github.com/coreruleset/go-ftw@latest
```

### Manual Installation (Ubuntu)

```bash
# oha
cargo install oha

# websocat
cargo install websocat

# go-ftw
go install github.com/coreruleset/go-ftw@latest

# jq
sudo apt-get install -y jq
```

## Usage

### Full Test Suite

```bash
./run-tests.sh --endpoint https://your-proxy.example.com
```

### Quick Tests (Reduced Scope)

```bash
./run-tests.sh --endpoint https://your-proxy.example.com --quick
```

### Specific Test Suites

```bash
# Load testing only
./run-tests.sh --endpoint https://your-proxy.example.com --tests load

# WAF/CRS testing only
./run-tests.sh --endpoint https://your-proxy.example.com --tests crs

# Multiple specific tests
./run-tests.sh --endpoint https://your-proxy.example.com --tests load,websocket,bot
```

### Options

| Option | Description |
|--------|-------------|
| `--endpoint, -e <url>` | Target Yaimbo endpoint (required) |
| `--host <host>` | Host header override |
| `--output, -o <dir>` | Output directory |
| `--tests, -t <tests>` | Comma-separated test suites |
| `--duration, -d <sec>` | Test duration per suite (default: 60) |
| `--report, -r <format>` | Report format: text, json, html, all |
| `--quick, -q` | Run quick tests (reduced duration) |
| `--skip-tls-verify, -k` | Skip TLS certificate verification |
| `--password, -p <pass>` | Admin password (for metrics/status) |

## Test Suites

### Load Testing (`load`)

Tests HTTP performance and throughput:
- **Single Mode**: Constant RPS for specified duration
- **Ramp Mode**: Progressive load from 1K to 15K RPS
- **Stress Mode**: High-load stress test (20K RPS)

```bash
# Run load tests
./tests/load/run.sh --endpoint https://your-proxy.example.com

# Ramp test
./tests/load/ramp.sh --endpoint https://your-proxy.example.com
```

### OWASP CRS Testing (`crs`)

Runs the complete OWASP CoreRuleSet test suite (4,100+ tests) using go-ftw:

```bash
# Full CRS test suite
./tests/crs/run.sh --endpoint https://your-proxy.example.com

# Specific category
./tests/crs/run.sh --endpoint https://your-proxy.example.com \
  --category REQUEST-942-APPLICATION-ATTACK-SQLI
```

### WebSocket Testing (`websocket`)

Tests WebSocket connection handling:
- Connection scaling (50 to 5000 concurrent connections)
- Echo performance testing
- Connection hold tests

```bash
./tests/websocket/run.sh --endpoint wss://your-proxy.example.com
```

### Bot Detection Testing (`bot`)

Tests bot detection capabilities:
- Known bot User-Agent detection
- Browser User-Agent validation
- Header variation detection
- Suspicious path access testing

```bash
./tests/bot/run.sh --endpoint https://your-proxy.example.com
```

### Connection Scaling (`connection`)

Tests HTTP connection handling:
- Connection scaling (100 to 5000 concurrent)
- Connection churn (rapid connect/disconnect)

```bash
./tests/connection/run.sh --endpoint https://your-proxy.example.com
```

## Docker Usage

### Build the Container

```bash
cd docker
docker build -t yaimbo/test-suite .
```

### Run Tests in Container

```bash
docker run -v $(pwd)/results:/results \
  -e YAIMBO_ENDPOINT=https://your-proxy.example.com \
  yaimbo/test-suite
```

### Docker Environment Variables

| Variable | Description |
|----------|-------------|
| `YAIMBO_ENDPOINT` | Target endpoint (required) |
| `YAIMBO_HOST` | Host header override |
| `YAIMBO_TESTS` | Test suites (default: all) |
| `YAIMBO_QUICK` | Quick mode: true/false |
| `YAIMBO_SKIP_TLS` | Skip TLS verification: true/false |

## Setup Helpers

### Installing Yaimbo

```bash
# Install Yaimbo via Docker
./setup/install-yaimbo.sh --dir /opt/yaimbo

# With specific version
./setup/install-yaimbo.sh --dir /opt/yaimbo --version 1.2.3
```

### Initializing Yaimbo

```bash
# Run first-time setup
./setup/init-yaimbo.sh \
  --endpoint https://localhost \
  --password YourSecurePassword123
```

### Configuring for Testing

```bash
# Enable CRS and bot protection
./setup/configure-test-routes.sh \
  --endpoint https://localhost \
  --password YourSecurePassword123
```

## Results and Reports

### Output Directory Structure

```
results/
├── 20250112_143022/           # Timestamped run
│   ├── report.json            # Machine-readable results
│   ├── summary.txt            # Human-readable summary
│   ├── report.html            # Dashboard report
│   ├── load/                  # Load test results
│   ├── crs/                   # CRS test results
│   ├── websocket/             # WebSocket test results
│   ├── bot/                   # Bot detection results
│   └── connection/            # Connection test results
```

### Exit Codes

| Code | Meaning |
|------|---------|
| 0 | All tests passed |
| 1 | Some tests failed |
| 2 | Configuration error |
| 3 | Missing dependencies |
| 4 | Endpoint unreachable |

### Sample JSON Report

```json
{
  "report_type": "yaimbo_test_suite",
  "timestamp": "2025-01-12T14:30:22Z",
  "endpoint": "https://proxy.example.com",
  "summary": {
    "total_tests": 5,
    "passed": 5,
    "failed": 0
  },
  "tests": {
    "load": {"status": "PASS", "data": {...}},
    "crs": {"status": "PASS", "data": {...}},
    "websocket": {"status": "PASS", "data": {...}},
    "bot": {"status": "PASS", "data": {...}},
    "connection": {"status": "PASS", "data": {...}}
  }
}
```

## Configuration

### Environment Configuration

Copy and customize the example configuration:

```bash
cp config.env.example config.env
# Edit config.env with your settings
source config.env
```

### config.env Options

```bash
# Target endpoint
YAIMBO_ENDPOINT="https://your-proxy.example.com"
YAIMBO_HOST=""  # Override Host header

# Test settings
TEST_DURATION=60
LOAD_TEST_RPS=1000
MAX_CONNECTIONS=2000

# Credentials (optional)
ADMIN_PASSWORD=""

# Output
OUTPUT_DIR="./results"
REPORT_FORMAT="all"  # json, text, html, all
```

## Troubleshooting

### Cannot connect to endpoint

```
ERROR: Cannot connect to https://your-proxy.example.com
```

- Verify the endpoint URL is correct
- Check that Yaimbo is running
- Test with curl: `curl -I https://your-proxy.example.com/health`

### TLS Certificate Errors

```bash
# Skip TLS verification for self-signed certs
./run-tests.sh --endpoint https://localhost --skip-tls-verify
```

### Missing Dependencies

```bash
# Check what's missing
./install.sh --check

# Install everything
./install.sh --install
```

### CRS Tests Failing

- Ensure WAF/CRS is enabled on your Yaimbo instance
- Check that the CRS rules are loaded
- Run a single category to debug:
  ```bash
  ./tests/crs/run.sh --endpoint https://your-proxy.example.com \
    --category REQUEST-942-APPLICATION-ATTACK-SQLI --trace
  ```

### Load Test Tool Issues

The suite supports multiple load testing tools in order of preference:
1. **oha** (recommended) - Rust-based, accurate RPS control
2. **wrk2** - Lua-scriptable, precise latency measurement
3. **wrk** - Fallback, no rate limiting

If you experience issues with one tool, try installing another.

## Contributing

Contributions are welcome. Please follow these guidelines:

1. Fork the repository
2. Create a feature branch
3. Add tests for new functionality
4. Submit a pull request

## License

Apache 2.0 - See [LICENSE](../../LICENSE) for details.

## Support

- GitHub Issues: https://github.com/rob-linton/yaimbo-release/issues
- Documentation: https://yaimbo.example.com/docs
