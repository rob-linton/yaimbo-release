# WAF Verification Testing

This document describes how to run the OWASP Core Rule Set (CRS) verification tests against fh-client's WAF implementation using the industry-standard go-ftw testing framework.

## Overview

The test suite validates fh-client's WAF against 4,100+ official CRS test cases, covering:

- SQL Injection (942xxx)
- Cross-Site Scripting (941xxx)
- Remote Code Execution (932xxx)
- Local/Remote File Inclusion (930xxx, 931xxx)
- PHP/Java Attacks (933xxx, 944xxx)
- Protocol Enforcement (920xxx)
- Scanner Detection (913xxx)
- Response Data Leakage (950xxx-956xxx)

## Prerequisites

### 1. Install go-ftw

go-ftw is the official OWASP CRS testing framework.

**macOS/Linux (with Go installed):**
```bash
go install github.com/coreruleset/go-ftw@latest
```

**Verify installation:**
```bash
go-ftw version
```

If `go-ftw` is not in your PATH, add Go's bin directory:
```bash
export PATH=$PATH:$(go env GOPATH)/bin
```

### 2. Install Docker

Docker is required for the containerized test environment.

**macOS:**
```bash
brew install --cask docker
# Start Docker Desktop
```

**Linux:**
```bash
curl -fsSL https://get.docker.com | sh
sudo systemctl enable --now docker
```

**Verify:**
```bash
docker --version
docker compose version
```

### 3. Clone CRS Test Suite

The official CRS test cases are needed:
```bash
cd fh-client/tests/crs
git clone --depth 1 https://github.com/coreruleset/coreruleset.git
```

## Quick Start

### Full Test Suite (Docker)

Run all 4,100+ tests in a containerized environment:
```bash
cd fh-client/tests/crs
./run-tests.sh all
```

This will:
1. Start Docker containers (fh-client, Redis, Albedo backend)
2. Load CRS rules into Redis
3. Run the complete go-ftw test suite
4. Generate test reports in `results/`
5. Clean up containers

### Running Against Local fh-client

If fh-client is already running locally with CRS enabled:

```bash
cd fh-client/tests/crs

# Clone CRS tests if not already done
git clone --depth 1 https://github.com/coreruleset/coreruleset.git

# Run tests
go-ftw run --config .ftw.yaml --dir coreruleset/tests/regression/tests
```

## Test Commands

### Run All Tests
```bash
./run-tests.sh all          # Full Docker environment
./run-tests.sh test         # Tests only (env must be running)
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

# With full trace
go-ftw run --config .ftw.yaml --dir coreruleset/tests/regression/tests \
    -i "942100-1$" --trace
```

### Environment Management
```bash
./run-tests.sh start    # Start Docker environment
./run-tests.sh stop     # Stop and clean up
./run-tests.sh report   # Generate report from latest results
```

## Configuration

### go-ftw Configuration (.ftw.yaml)

The test configuration uses cloud mode, which validates via HTTP status codes:

```yaml
mode: cloud

testoverride:
  input:
    dest_addr: "127.0.0.1"
    port: 8080
    protocol: "http"
    headers:
      Host: "localhost"
      User-Agent: "go-ftw/1.0"
```

### WAF Configuration Requirements

For accurate testing, the tenant must have:

1. **CRS enabled** with mode set to "block"
2. **Categories enabled** using short names:
   - `sqli`, `xss`, `rce`, `lfi`, `rfi`, `java`, `php`, `protocol`
3. **Phases 1 and 2** enabled (Phase 3/4 for response tests)

Example Redis configuration:
```bash
redis-cli HSET fh:tenant:default:crs enabled "true" mode "block" paranoia_level "1"
redis-cli SADD fh:tenant:default:crs:categories sqli xss rce lfi rfi java php protocol
redis-cli SADD fh:tenant:default:crs:enabled_phases 1 2
```

## Understanding Results

### Pass/Fail Criteria

| Test Type | Expected Response | Meaning |
|-----------|------------------|---------|
| Attack test (`expect_ids`) | 403 Forbidden | WAF correctly blocked attack |
| Benign test (`no_expect_ids`) | 200 OK | WAF correctly allowed request |
| Protocol test | 400 Bad Request | Server rejected malformed HTTP |

### Expected Results

| Metric | Target | Description |
|--------|--------|-------------|
| Pass Rate | >99% | Tests correctly detecting/allowing |
| False Positives | <1% | Legitimate requests incorrectly blocked |

### Known Limitations

Up to 12 tests may fail due to protocol edge cases:

| Test | Issue |
|------|-------|
| 920100-5, 920100-8 | CONNECT method edge cases |
| 920181-1 | Protocol enforcement |
| 920270-4, 920274-1 | Null byte/encoding (go-ftw limitation) |
| 920290-1 | Empty Host header |
| 920430-5 | HTTP/0.9 (documented go-ftw limitation) |
| 920610-2 | Raw URL fragment |

These tests expect HTTP 400 (server rejection) rather than 403 (WAF block).

**CI/CD Threshold:** The workflow fails if more than 15 tests fail, allowing room for edge cases while catching regressions.

## Test Results

Results are saved to `tests/crs/results/`:

- `ftw-results-YYYYMMDD_HHMMSS.json` - Machine-readable JSON
- `ftw-summary-YYYYMMDD_HHMMSS.txt` - Human-readable summary

### Sample Output
```
➕ run 4103 total tests in 1.08s
⏭ skipped 0 tests
👎 8 test(s) failed to run: ["920100-5" "920100-8" ...]
```

## Troubleshooting

### "Unknown domain" Errors

The WAF requires a valid Host header. Ensure:
1. Domain `localhost` is mapped to a tenant in Redis
2. The `.ftw.yaml` includes `Host: "localhost"` in headers

```bash
redis-cli SET fh:domain:localhost default
```

### Tests Pass But Attacks Not Blocked

Check category naming. Tenant config must use **short names**:
```bash
# Wrong
redis-cli SADD fh:tenant:default:crs:categories REQUEST-942-APPLICATION-ATTACK-SQLI

# Correct
redis-cli SADD fh:tenant:default:crs:categories sqli
```

### go-ftw Not Found

Add Go bin to PATH:
```bash
export PATH=$PATH:$(go env GOPATH)/bin
# Or use full path
~/go/bin/go-ftw run ...
```

### Docker Permission Errors

```bash
# Linux: add user to docker group
sudo usermod -aG docker $USER
# Log out and back in
```

## CI/CD Integration

The test suite runs automatically on every push via GitHub Actions. See `.github/workflows/waf-tests.yml`.

### Viewing Results in GitHub

**1. Actions Tab:**
- Go to repository → **Actions** → **WAF CRS Tests**
- Click on a workflow run to see the summary

**2. Job Summary:**
Each run produces a summary table with:
- Total tests run
- Passed/failed counts
- Pass rate percentage

**3. Artifacts:**
Test results are uploaded as artifacts (retained 30 days):
- Click **waf-test-results** under Artifacts
- Download contains `ftw-summary-*.txt` and detailed logs

**4. Command Line:**
```bash
# List recent runs
gh run list --workflow=waf-tests.yml

# View specific run details
gh run view <run-id>

# View full logs
gh run view <run-id> --log

# Download artifacts
gh run download <run-id> -n waf-test-results
```

**5. Annotations:**
Failed tests appear as annotations in the workflow summary and on the PR if applicable.

### Manual Trigger

To run tests without pushing:
```bash
gh workflow run waf-tests.yml
```

### To run locally before pushing:
```bash
cd fh-client/tests/crs
./run-tests.sh all
```

## References

- [go-ftw Documentation](https://github.com/coreruleset/go-ftw)
- [CRS Test Suite](https://github.com/coreruleset/coreruleset/tree/main/tests)
- [CRS Testing Guide](https://coreruleset.org/docs/6-development/6-5-testing-the-rule-set/)
- [fh-client CRS Documentation](./CRS.md)
