# OWASP CRS Support in fh-client

This document describes the OWASP Core Rule Set (CRS) implementation in fh-client's native Rust WAF engine. The engine provides comprehensive protection against web application attacks while maintaining high performance through intelligent optimizations.

## Overview

The fh-client WAF engine implements the OWASP Core Rule Set natively in Rust, providing:

- **4 evaluation phases** covering both request and response inspection
- **20 operators** including libinjection-based SQL injection and XSS detection
- **22 transformations** for data normalization before pattern matching
- **45+ variables** for inspecting all aspects of HTTP traffic
- **3 performance tiers** allowing you to balance protection level with throughput

### Rule Loading Summary

| Tier | Rule Count | Expected RPS | Use Case |
|------|------------|--------------|----------|
| **Essential** | ~100 | 50,000+ | High-traffic APIs, static sites, CDN |
| **Balanced** | ~300 | 25,000+ | Most web applications, e-commerce |
| **Comprehensive** | ~500 | 10,000+ | Banking, healthcare, PCI compliance |

Rules are loaded from Redis and compiled into efficient Rust data structures. Each rule is automatically classified into a performance tier based on operator cost, variable count, and paranoia level.

### Evaluation Phases

| Phase | Scope | Status | Notes |
|-------|-------|--------|-------|
| **Phase 1** | Request headers | Always enabled | Evaluated before body read |
| **Phase 2** | Request headers + body | Always enabled | Evaluated after body buffered |
| **Phase 3** | Response headers | Opt-in | Evaluated after upstream response |
| **Phase 4** | Response body | Opt-in | Evaluated after response buffered |

Request phases (1-2) are always enabled. Response phases (3-4) are opt-in for applications that need data leakage detection or response-based attack signatures.

---

## Performance Tiers

The WAF engine classifies rules into three performance tiers, allowing operators to choose the right balance between protection and throughput.

### Essential Tier

**~100 rules | 50,000+ RPS**

The Essential tier includes only the highest-impact, lowest-cost rules:
- Paranoia Level 1 only
- CRITICAL and ERROR severity only
- Operator cost ≤70 (excludes regex-heavy and libinjection rules)
- Maximum 5 variables per rule
- No chained rules

Best for: Static sites, CDN edge nodes, high-RPS APIs where every microsecond matters.

### Balanced Tier (Default)

**~300 rules | 25,000+ RPS**

The Balanced tier provides comprehensive protection for most applications:
- Paranoia Level 1-2
- All severity levels
- Includes most regex patterns
- Excludes libinjection operators (@detectSQLi, @detectXSS)
- Up to 8 variables per rule

Best for: E-commerce sites, SaaS applications, content management systems.

### Comprehensive Tier

**~500 rules | 10,000+ RPS**

The Comprehensive tier enables maximum protection:
- All Paranoia Levels (1-4)
- All operators including libinjection
- Character anomaly detection (rules 942420, 942430, etc.)
- Full rule chaining support

Best for: Financial services, healthcare applications, PCI-DSS compliance, high-security environments.

### Selecting a Tier

```bash
# Set via Redis (per-tenant)
redis-cli SET fh:tenant:acme:crs:performance_tier "balanced"
```

Or via the admin dashboard under OWASP CRS → Performance Settings.

---

## Response Inspection (Phase 3/4)

Response inspection detects data leakage in HTTP responses:
- SQL error messages revealing database structure
- Stack traces exposing internal paths
- Credit card numbers or SSNs in responses
- Source code disclosure

### Enabling Response Inspection

```bash
# Enable Phase 3 (response headers) - minimal performance impact
redis-cli SADD fh:tenant:acme:crs:enabled_phases 3

# Enable Phase 4 (response body) - requires response buffering
redis-cli SADD fh:tenant:acme:crs:enabled_phases 4
```

Or via the admin dashboard under OWASP CRS → Response Inspection.

### Performance Considerations

**Phase 3 (Response Headers):**
- Minimal performance impact
- No response buffering required
- Safe to enable for all applications

**Phase 4 (Response Body):**
- Requires buffering responses before sending to client
- Increases memory usage proportional to response size
- Adds latency to response delivery

**Automatic Exemptions for Phase 4:**
- Responses exceeding `max_body_size` are streamed without inspection
- Binary content types (video/*, audio/*, image/*, application/octet-stream)
- Chunked responses without Content-Length header
- WebSocket upgrade responses (101 Switching Protocols)

---

## Supported Operators

The WAF engine implements 20 operators for pattern matching:

| Operator | Implementation | Cost | Description |
|----------|----------------|------|-------------|
| `@rx` | `regex` crate | 100-200+ | PCRE patterns (automatically converted) |
| `@pm` / `@pmFromFile` | `aho-corasick` crate | 50 | Multi-pattern matching, case-insensitive |
| `@detectSQLi` | `libinjectionrs` | 200 | SQL injection detection with fingerprint |
| `@detectXSS` | `libinjectionrs` | 200 | Cross-site scripting detection |
| `@beginsWith` | Native string | 12 | Prefix matching |
| `@contains` | Native string | 15 | Substring matching |
| `@endsWith` | Native string | 12 | Suffix matching |
| `@streq` | Native string | 10 | Exact match |
| `@within` | Native string | 15+ | Value in list |
| `@ipMatch` | `ipnetwork` crate | 60+ | IPv4/IPv6, CIDR support |
| `@eq` / `@gt` / `@ge` / `@lt` / `@le` | Native numeric | 5 | Numeric comparison |
| `@validateUtf8Encoding` | Native Rust | 20 | UTF-8 validation |
| `@validateUrlEncoding` | Custom impl | 25 | URL encoding validation |
| `@validateByteRange` | Custom impl | 20+ | Byte range validation (multiple ranges) |
| `@unconditionalMatch` | Constant | 1 | Always matches |
| `@noMatch` | Constant | 1 | Never matches |

### Operator Negation

All operators support negation via the `!` prefix. When negated, the operator triggers when it does NOT match.

### SQL Injection Detection

The `@detectSQLi` operator uses libinjection, the same library used by ModSecurity. On detection, it returns the SQL fingerprint for attack attribution and logging.

### XSS Detection

The `@detectXSS` operator uses libinjection's XSS detection algorithm, providing heuristic-based detection that catches obfuscated payloads.

---

## Supported Transformations

The WAF engine implements 22 transformation functions for data normalization:

### Decoding Functions

| Transformation | Description |
|----------------|-------------|
| `urlDecode` | Standard percent-encoding (%XX) |
| `urlDecodeUni` | Percent encoding + Unicode (%uXXXX) |
| `base64Decode` | Base64 decoding |
| `hexDecode` | Hex string to bytes (AABBCC → \xAA\xBB\xCC) |
| `htmlEntityDecode` | HTML entities (&lt;, &#60;, &#x3c;) |
| `jsDecode` | JavaScript escapes (\x41, \u0041, \n, \t) |
| `cssDecode` | CSS escapes (\41, \000041) |
| `utf8ToUnicode` | UTF-8 to Unicode escapes (\uXXXX) |

### Normalization Functions

| Transformation | Description |
|----------------|-------------|
| `lowercase` | Convert to lowercase |
| `uppercase` | Convert to uppercase |
| `trim` | Remove leading/trailing whitespace |
| `trimLeft` | Remove leading whitespace |
| `trimRight` | Remove trailing whitespace |
| `removeWhitespace` | Strip all whitespace |
| `compressWhitespace` | Multiple spaces to single space |
| `removeNulls` | Strip null bytes |
| `normalizePath` | Resolve .., ../, // sequences |
| `normalizePathWin` | Windows path normalization (backslashes) |

### Special Functions

| Transformation | Description |
|----------------|-------------|
| `cmdLine` | Command-line normalization (lowercase, compress, strip quotes) |
| `removeComments` | Strip SQL/C-style comments |
| `replaceComments` | Replace comments with spaces |
| `length` | Return string length |
| `none` | Clear all inherited transformations |

### Transformation Chaining

Transformations are applied in order. For example, `t:urlDecode,t:lowercase` first decodes URL encoding, then lowercases the result. The `t:none` transformation clears all inherited transformations.

---

## Supported Variables

### Request Line Variables

| Variable | Description |
|----------|-------------|
| `REQUEST_METHOD` | HTTP method (GET, POST, etc.) |
| `REQUEST_URI` | Full URI with query string |
| `REQUEST_URI_RAW` | Raw URI before normalization |
| `REQUEST_LINE` | Full request line (METHOD URI PROTOCOL) |
| `QUERY_STRING` | Query string only |
| `REQUEST_FILENAME` | URI path component |
| `REQUEST_BASENAME` | Last path segment |
| `REQUEST_PROTOCOL` | HTTP/1.1, HTTP/2 |

### Header Variables

| Variable | Description |
|----------|-------------|
| `REQUEST_HEADERS` | All headers (collection) |
| `REQUEST_HEADERS:name` | Specific header by name |
| `&REQUEST_HEADERS:name` | Header count (0 or 1+) |
| `REQUEST_HEADERS_NAMES` | All header names |

### Cookie Variables

| Variable | Description |
|----------|-------------|
| `REQUEST_COOKIES` | All cookies (collection) |
| `REQUEST_COOKIES:name` | Specific cookie by name |
| `REQUEST_COOKIES_NAMES` | All cookie names |

### Argument Variables

| Variable | Description |
|----------|-------------|
| `ARGS` | All arguments (GET + POST) |
| `ARGS_GET` | Query string arguments |
| `ARGS_POST` | POST body arguments |
| `ARGS:name` | Specific argument by name |
| `ARGS_NAMES` | All argument names |
| `ARGS_GET_NAMES` | GET parameter names |
| `ARGS_POST_NAMES` | POST parameter names |
| `ARGS_COMBINED_SIZE` | Total size of all arguments |

### Body Variables

| Variable | Description |
|----------|-------------|
| `REQUEST_BODY` | Raw request body |
| `REQUEST_BODY_LENGTH` | Body length (bytes) |

### Connection Variables

| Variable | Description |
|----------|-------------|
| `REMOTE_ADDR` | Client IP address |
| `REMOTE_PORT` | Client port |

### File Upload Variables

| Variable | Description |
|----------|-------------|
| `FILES_NAMES` | Uploaded filenames |
| `FILES_SIZES` | Uploaded file sizes (bytes) |
| `FILES_CONTENT_TYPES` | MIME types from multipart |
| `FILES_COMBINED_SIZE` | Total size of uploaded files |

### Transaction Variables

| Variable | Description |
|----------|-------------|
| `TX:variable` | Key-value storage for scoring/chaining |

### XML Variables

| Variable | Description |
|----------|-------------|
| `XML:element` | Extract from XML element by name |
| `XML:/path/to/element` | XPath-style element extraction |

### Response Variables (Phase 3/4)

| Variable | Phase | Description |
|----------|-------|-------------|
| `RESPONSE_STATUS` | 3+ | HTTP status code (200, 404, 500, etc.) |
| `RESPONSE_PROTOCOL` | 3+ | Response HTTP version |
| `RESPONSE_HEADERS` | 3+ | All response headers (collection) |
| `RESPONSE_HEADERS:name` | 3+ | Specific response header |
| `RESPONSE_HEADERS_NAMES` | 3+ | All response header names |
| `&RESPONSE_HEADERS:name` | 3+ | Response header count |
| `RESPONSE_CONTENT_TYPE` | 3+ | Content-Type header |
| `RESPONSE_CONTENT_LENGTH` | 3+ | Content-Length header |
| `RESPONSE_BODY` | 4 | Response body content |
| `RESPONSE_BODY_LENGTH` | 4 | Response body length (bytes) |

---

## Performance Optimizations

The WAF engine includes several optimizations to minimize latency impact:

### 1. Category Prefiltering

Uses Aho-Corasick automata to detect attack tokens in request data. If no tokens are found for a category (e.g., no SQL keywords), all rules in that category are skipped entirely.

The scan covers everything a request rule can inspect: URI (raw and decoded), headers, arguments, cookies and the whole body. Protocol rules are never skipped, because they also fire on what is missing.

### 2. Request Signature Caching

Caches WAF results by request signature (tenant, method, path, query, headers, client IP and effective threshold). Identical requests return cached results without re-evaluating rules. A per-tenant generation counter invalidates every entry when the configuration changes.

### 3. Transformation Memoization

Caches transformation results using xxh3 hashing. When the same value needs the same transformations, the cached result is returned.

**Result:** Significant reduction in redundant computation, especially for rules sharing transformations.

### 4. Cost-Based Rule Ordering

Rules are sorted by operator cost so cheap checks run first. If a cheap rule triggers (e.g., string match), expensive rules (e.g., regex, libinjection) may be skipped.

**Result:** Early detection reduces average evaluation time.

---

## PCRE to Rust Regex Conversion

The loader automatically converts PCRE regex patterns to Rust-compatible format:

### Automatic Conversions

1. **Literal Braces**: `{{.*?}}` → `\{\{.*?\}\}`
   - Braces that aren't valid quantifiers (like `{2,3}`) are escaped

2. **Unicode Escapes**: `\x{e2}` → `\u{00e2}`
   - PCRE uses `\x{XX}` format, Rust uses `\u{XXXX}` format

3. **Hex Escapes**: `\xa0` → `\x{a0}`
   - PCRE two-digit hex for non-ASCII bytes converted to braced format

4. **Character Class Escapes**: `[^:\(\)\&\|]` → `[^:()|&]`
   - PCRE allows escaping chars like `\&` inside `[]`, Rust doesn't

---

## Rule Chaining

The WAF engine supports rule chaining, where a parent rule and one or more child rules must all match for the action to trigger. This enables complex multi-condition detection:

```
Parent rule: Check if ARGS contains "eval("
  └─ Child rule: AND REQUEST_URI contains ".php"
```

Both conditions must match for the rule to trigger. Only the parent rule's action is executed.

---

## Anomaly Scoring

Rules can contribute to an anomaly score rather than blocking immediately. When the accumulated score exceeds a configurable threshold, the request is blocked.

- **Default threshold:** 5
- **Configurable per-tenant** via `fh:tenant:{id}:crs:anomaly_threshold`
- **Score carries across phases** (Phase 1 → Phase 2 → Phase 3 → Phase 4)

A CRS rule marked `block` adds its severity to the score. A rule marked `deny` refuses the request at once.

Rules that depend on ModSecurity runtime state (`%{tx...}` macros, captures in `TX:1`) are not supported. They are left out at load time, together with the whole chain they belong to.

This reduces false positives by requiring multiple suspicious indicators before blocking.

---

## Coverage by Attack Category

All major attack categories have full coverage:

| Category | Description | Coverage |
|----------|-------------|----------|
| **SQL Injection** | SQLi patterns + libinjection detection | Full |
| **Cross-Site Scripting** | XSS patterns + libinjection detection | Full |
| **Remote Code Execution** | Command injection, shell attacks | Full |
| **Local File Inclusion** | Path traversal, /etc/passwd | Full |
| **Remote File Inclusion** | URL-based includes | Full |
| **PHP Attacks** | eval(), include(), serialize | Full |
| **Java Attacks** | Log4j, deserialization | Full |
| **Protocol Enforcement** | HTTP violations, method restrictions | Full |
| **Scanner Detection** | Bot/scanner signatures | Full |
| **Data Leakage** | SQL errors, stack traces (Phase 3/4) | Full |

---

## Unsupported Features

The following ModSecurity features are not implemented:

| Feature | Reason | Impact |
|---------|--------|--------|
| TX Macros (`%{tx.score}`) | Requires runtime variable expansion | Anomaly scoring implemented natively |
| `@inspectFile` | Requires filesystem access | Affects scanner detection rules |
| `@fuzzyHash` | Requires ssdeep library | Affects file similarity detection |
| `@rbl` | Requires DNS blocklist lookups | IP reputation handled separately |
| Lua scripting | Not implemented | Affects custom logic rules |
| SecMarker/SkipAfter | Flow control not implemented | Rules evaluated linearly |
| Phase 5 (logging) | Not applicable | Logging handled by fh-client |

### Anomaly Scoring Note

CRS uses TX variable rules (901xxx, 949xxx, 959xxx, 980xxx) for anomaly threshold enforcement. These are not loaded because fh-client implements equivalent functionality natively:

1. Each rule match adds to an anomaly score
2. The score is compared against a configurable threshold
3. When exceeded, the request is blocked (or logged in warn mode)

This native implementation is functionally equivalent to the CRS TX variable approach.

---

## Configuration

Per-tenant WAF configuration is stored in Redis:

| Key | Type | Values |
|-----|------|--------|
| `fh:tenant:{id}:crs:enabled` | STRING | "true" / "false" |
| `fh:tenant:{id}:crs:mode` | STRING | "warn" / "block" |
| `fh:tenant:{id}:crs:paranoia_level` | STRING | "1" / "2" / "3" / "4" |
| `fh:tenant:{id}:crs:performance_tier` | STRING | "essential" / "balanced" / "comprehensive" |
| `fh:tenant:{id}:crs:anomaly_threshold` | STRING | Score threshold (default: "5") |
| `fh:tenant:{id}:crs:enabled_phases` | SET | "1", "2" (default), opt-in: "3", "4" |
| `fh:tenant:{id}:crs:categories` | SET | Enabled category IDs |
| `fh:tenant:{id}:crs:exclusions` | SET | Excluded rule IDs |
| `fh:tenant:{id}:crs:inclusions` | SET | Explicitly enabled rule IDs (override tier) |
| `fh:tenant:{id}:crs:whitelist` | SET | Path exemptions (prefix matching) |

### Rule Exclusion

Exclude specific rules that cause false positives:

```bash
redis-cli SADD fh:tenant:acme:crs:exclusions 942100
```

### Rule Inclusion

Force-enable specific rules even if they're above the performance tier:

```bash
redis-cli SADD fh:tenant:acme:crs:inclusions 942100
```

### Path Whitelist

Paths can be whitelisted to bypass WAF evaluation:

```bash
redis-cli SADD fh:tenant:acme:crs:whitelist "path:/api/webhook"
```

---

## CRS Test Compatibility

The fh-client WAF is tested against 4,100+ official OWASP CRS test cases using the go-ftw testing framework. Some tests are expected to fail due to architectural differences between fh-client (Rust/Hyper) and the reference implementation (Apache/ModSecurity).

### Expected Test Failures

| Test | Issue | Category | Reason |
|------|-------|----------|--------|
| **920100-4** | CONNECT method tunneling | Not Applicable | CONNECT for tunneling is not applicable to reverse proxies |
| **920100-5** | CONNECT without port | HTTP Parser | Hyper accepts CONNECT without validating port syntax |
| **920100-8** | Colon in URL path | HTTP Parser | Hyper accepts colons in paths; test expects HTTP 400 |
| **920160-4** | Valid Content-Length test | Apache-Specific | Negative test expects 200; Apache-specific backend behavior |
| **920181-1** | Content-Length + Transfer-Encoding | Apache-Specific | Apache unsets Content-Length when Transfer-Encoding present; Hyper doesn't |
| **920270-4** | Null byte in Host header | HTTP Parser | Hyper doesn't reject null bytes in headers |
| **920272-5** | Invalid UTF-8 in path | Paranoia Level | Requires Paranoia Level 3; tests run at PL1 |
| **920274-1** | Control char in Host header | HTTP Parser | Hyper doesn't reject control characters in headers |
| **920290-1** | Empty Host header | HTTP Parser | Hyper accepts requests with empty Host header |
| **920430-5** | HTTP/0.9 | go-ftw Limitation | Documented limitation of go-ftw testing framework |
| **920610-2** | Raw URL fragment | HTTP Parser | Fragment handling differs from Apache |
| **920620-1** | Multiple Content-Type headers | Apache-Specific | Tests Apache's header concatenation behavior |

### Why These Tests Fail

**HTTP Parser Differences:**
Tests 920100-5, 920100-8, 920270-4, 920274-1, 920290-1, and 920610-2 expect the HTTP server to reject malformed requests with HTTP 400 before the WAF evaluates them. The Hyper HTTP library in fh-client is more lenient than Apache's httpd, accepting these edge-case requests and passing them to the WAF for evaluation.

This is not a security issue because:
1. The WAF still evaluates these requests against all enabled rules
2. Malicious payloads in these headers/paths would trigger relevant CRS rules
3. The tests are checking HTTP protocol enforcement, not attack detection

**Apache-Specific Behavior:**
Tests 920160-4, 920181-1, and 920620-1 rely on Apache httpd behavior:
- **920160-4**: Negative test expecting valid Content-Length to pass through
- **920181-1**: Apache removes the Content-Length header when Transfer-Encoding is present (per RFC 7230 Section 3.3.3). Hyper preserves both headers, causing rule 920181 to trigger
- **920620-1**: Apache concatenates multiple headers with the same name; Hyper preserves them as separate entries

**Paranoia Level:**
Test 920272-5 requires Paranoia Level 3 to trigger rule 920272 (UTF-8 byte validation). The test suite runs at Paranoia Level 1 by default for production-realistic testing.

**go-ftw Limitations:**
Test 920430-5 requires HTTP/0.9, which the go-ftw testing framework cannot properly send. This is a documented limitation in the go-ftw project.

**CONNECT Method:**
Test 920100-4 tests CONNECT method behavior for HTTP tunneling. This is not applicable to reverse proxies like fh-client, which forward requests to backend servers rather than establishing tunnels.

### CI/CD Threshold

The GitHub Actions workflow allows up to 15 test failures before failing the build. This accounts for the known incompatibilities above while still catching regressions in WAF functionality.

---

## References

- [OWASP CRS GitHub](https://github.com/coreruleset/coreruleset)
- [CRS Documentation](https://coreruleset.org/docs/)
- [CRS Anomaly Scoring](https://coreruleset.org/docs/2-how-crs-works/2-1-anomaly_scoring/)
- [libinjection](https://github.com/client9/libinjection) - SQL/XSS detection library
- [ModSecurity Reference Manual](https://github.com/owasp-modsecurity/ModSecurity/wiki/Reference-Manual-(v3.x))
