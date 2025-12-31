# OWASP CRS Testing Infrastructure

This directory contains the testing infrastructure for validating fh-client's OWASP Core Rule Set (CRS) implementation using industry-standard testing frameworks.

## Overview

The test suite uses [go-ftw](https://github.com/coreruleset/go-ftw), the official OWASP CRS testing framework, to validate our WAF implementation against 1,500+ official CRS test cases.

### Test Architecture

```
┌─────────────┐      HTTP       ┌─────────────┐      HTTP      ┌─────────────┐
│   go-ftw    │ ──────────────► │  fh-client  │ ─────────────► │   Albedo    │
│  (tester)   │                 │    (WAF)    │                │  (backend)  │
└─────────────┘                 └──────┬──────┘                └─────────────┘
                                       │
                                       ▼
                                ┌─────────────┐
                                │    Redis    │
                                │ (CRS rules) │
                                └─────────────┘
```

- **go-ftw**: Sends attack payloads and validates responses
- **fh-client**: WAF proxy under test
- **Albedo**: Backend server for response rule testing (Phase 3/4)
- **Redis**: Stores CRS rules and configuration

## Prerequisites

### Required Tools

```bash
# Install go-ftw (official CRS test framework)
go install github.com/coreruleset/go-ftw@latest

# Docker and Docker Compose
docker --version
docker compose version
```

### Optional Tools

```bash
# jq for JSON processing (report generation)
brew install jq  # macOS
apt-get install jq  # Linux

# waf-bypass for additional testing
pip install waf-bypass
```

## Quick Start

```bash
# Run the full test suite
./run-tests.sh all

# Or step by step:
./run-tests.sh start    # Start Docker environment
./run-tests.sh test     # Run tests
./run-tests.sh report   # Generate report
./run-tests.sh stop     # Clean up
```

## Test Commands

### Full Test Suite

```bash
# Run all 1,500+ CRS tests
./run-tests.sh all
```

### Run by Category

```bash
# SQL Injection tests
./run-tests.sh category REQUEST-942-APPLICATION-ATTACK-SQLI

# XSS tests
./run-tests.sh category REQUEST-941-APPLICATION-ATTACK-XSS

# Response leakage tests
./run-tests.sh category RESPONSE-951-DATA-LEAKAGES-SQL
```

### Run Single Test

```bash
# Run specific test with debug output
./run-tests.sh single 942100-1
```

## Test Categories

| Category | Description | Tests |
|----------|-------------|-------|
| REQUEST-911-METHOD-ENFORCEMENT | HTTP method validation | ~10 |
| REQUEST-913-SCANNER-DETECTION | Bot/scanner signatures | ~50 |
| REQUEST-920-PROTOCOL-ENFORCEMENT | HTTP protocol violations | ~100 |
| REQUEST-930-APPLICATION-ATTACK-LFI | Local file inclusion | ~30 |
| REQUEST-931-APPLICATION-ATTACK-RFI | Remote file inclusion | ~20 |
| REQUEST-932-APPLICATION-ATTACK-RCE | Remote code execution | ~100 |
| REQUEST-933-APPLICATION-ATTACK-PHP | PHP-specific attacks | ~50 |
| REQUEST-941-APPLICATION-ATTACK-XSS | Cross-site scripting | ~200 |
| REQUEST-942-APPLICATION-ATTACK-SQLI | SQL injection | ~300 |
| REQUEST-944-APPLICATION-ATTACK-JAVA | Java attacks (Log4j) | ~50 |
| RESPONSE-950-DATA-LEAKAGES | General data leakage | ~30 |
| RESPONSE-951-DATA-LEAKAGES-SQL | SQL error messages | ~50 |

## Configuration

### go-ftw Configuration (.ftw.yaml)

```yaml
# Cloud mode: validate via HTTP status codes
mode: cloud

testoverride:
  input:
    dest_addr: "127.0.0.1"
    port: 8080
    protocol: "http"
  output:
    # Expect 403 for blocked requests
    status: [403]
```

### WAF Configuration

The test tenant is configured for comprehensive testing:

- **Mode**: Block (403 response)
- **Paranoia Level**: 1
- **Performance Tier**: Comprehensive (all rules)
- **Phases**: 1, 2, 3, 4 (all enabled)

## Test Results

Results are saved to `results/`:

- `ftw-results-YYYYMMDD_HHMMSS.json` - Machine-readable JSON
- `ftw-summary-YYYYMMDD_HHMMSS.txt` - Human-readable summary

### Success Criteria

| Metric | Target | Description |
|--------|--------|-------------|
| Pass Rate | >90% | Tests that correctly block attacks |
| False Positive Rate | <1% | Legitimate requests incorrectly blocked |

## Troubleshooting

### Test Failures

1. **Check fh-client logs**:
   ```bash
   docker compose logs fh-client
   ```

2. **Run single test with trace**:
   ```bash
   go-ftw run --config .ftw.yaml -d coreruleset/tests -i "942100-1$" --trace
   ```

3. **Verify CRS rules loaded**:
   ```bash
   docker compose exec redis redis-cli HLEN fh:crs:rules:sqli
   ```

### Environment Issues

```bash
# Reset environment
./run-tests.sh stop
docker compose down -v
./run-tests.sh start
```

## Additional Testing

### waf-bypass (False Negative Detection)

```bash
# Install
pip install waf-bypass

# Run against fh-client
waf-bypass -u http://localhost:8080/ --json results/bypass.json
```

### Custom Payloads

Add custom payload files to `payloads/`:

```
payloads/
├── sqli.txt      # SQL injection payloads
├── xss.txt       # XSS payloads
├── rce.txt       # Command injection
└── benign.txt    # False positive testing
```

## CI/CD Integration

See `.github/workflows/waf-tests.yml` for GitHub Actions integration.

```yaml
- name: Run CRS Tests
  run: |
    cd fh-client/tests/crs
    ./run-tests.sh all
```

## References

- [go-ftw Documentation](https://github.com/coreruleset/go-ftw)
- [CRS Test Suite](https://github.com/coreruleset/coreruleset/tree/main/tests)
- [CRS Testing Guide](https://coreruleset.org/docs/6-development/6-5-testing-the-rule-set/)
- [WAF Efficacy Framework](https://www.fastly.com/blog/the-waf-efficacy-framework-measuring-the-effectiveness-of-your-waf)
