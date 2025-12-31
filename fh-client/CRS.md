# OWASP CRS Support in fh-client

This document describes the OWASP Core Rule Set (CRS) support in fh-client's WAF engine, including which rules are supported, which are skipped, and the security implications.

## Overview

The fh-client WAF engine loads **561+ CRS rules** at Paranoia Level 1, covering all major attack categories including response inspection. Rules are loaded from Redis and compiled into efficient Rust data structures for high-performance evaluation.

Request phases (1-2) are always enabled. Response phases (3-4) are opt-in for applications that need data leakage detection.

### Rule Loading Summary

| Status | Count | Description |
|--------|-------|-------------|
| **Loaded** | 561+ | Rules successfully compiled (Phase 1-4) |
| **Skipped** | ~44 | Rules requiring features not implemented |

### Supported Phases

- **Phase 1**: Request headers (evaluated before body read) - **Always enabled**
- **Phase 2**: Request body (evaluated after body buffered) - **Always enabled**
- **Phase 3**: Response headers (evaluated after upstream response) - **Opt-in**
- **Phase 4**: Response body (evaluated after response buffered) - **Opt-in**

### Phase Configuration

Phases 1-2 are always enabled for request inspection. Phases 3-4 are opt-in due to performance implications:

```
fh:tenant:{id}:crs:enabled_phases  # SET: {"1", "2"} default, can add "3", "4"
```

---

## Security Analysis of Skipped Rules

The remaining ~44 skipped rules fall into three categories. This section explains why each category has minimal security impact for most modern applications.

### Response Inspection Rules (72 rules) - Now Opt-In

**Rule IDs**: 950xxx, 951xxx, 952xxx, 953xxx, 954xxx, 955xxx, 956xxx

**What they detect**: Data leakage in HTTP responses, including:
- SQL error messages revealing database structure
- Stack traces exposing internal paths
- Credit card numbers or SSNs in responses
- Source code disclosure

**Status: Now Implemented as Opt-In Phases**

Response inspection is now available via Phase 3 (response headers) and Phase 4 (response body). These phases are disabled by default due to performance implications.

#### Enabling Response Inspection

```bash
# Enable Phase 3 (response headers) - minimal performance impact
redis-cli SADD fh:tenant:acme:crs:enabled_phases 3

# Enable Phase 4 (response body) - requires response buffering
redis-cli SADD fh:tenant:acme:crs:enabled_phases 4
```

Or via the admin dashboard under OWASP CRS → Response Inspection.

#### Performance Considerations

**Phase 3 (Response Headers)**:
- Minimal performance impact
- No response buffering required
- Safe to enable for all applications

**Phase 4 (Response Body)**:
- Requires buffering responses before sending to client
- Increases memory usage
- Adds latency to response delivery

**Automatic Exemptions for Phase 4**:
- Responses exceeding `max_body_size` are streamed without inspection
- Binary content types (video/*, audio/*, image/*, application/octet-stream, etc.)
- Chunked responses without Content-Length header
- WebSocket upgrade responses (101 Switching Protocols)

#### When to Enable Response Inspection

1. **Legacy applications**: Applications that may leak database errors or stack traces
2. **Compliance requirements**: When WAF-level data leakage detection is mandated
3. **High-security environments**: Defense-in-depth for sensitive applications
4. **Development/staging**: Detecting potential data leakage before production

#### Modern Applications Note

Well-designed modern applications should not expose sensitive data regardless of WAF protection:

1. **Production error handling**: Return generic error messages; detailed errors go to server-side logs
2. **Framework defaults**: Modern frameworks disable debug output in production
3. **Structured APIs**: Use error codes and sanitized messages, not raw database errors
4. **Defense in depth**: Response inspection is a safety net, not a replacement for secure coding

### Transaction Variable Rules (32 rules)

**Rule IDs**: 901xxx, 949xxx, 959xxx, 980xxx

**What they do**: CRS anomaly scoring threshold enforcement and paranoia level control using `TX:*` variables.

**Why skipped**: These rules check runtime transaction variables like `%{tx.inbound_anomaly_score_threshold}` which are set dynamically during rule evaluation. Supporting this would require:
- Maintaining mutable state across rule evaluations
- Implementing the full ModSecurity transaction variable system
- Evaluating rules that modify variables before rules that read them

**Security impact: None**

fh-client implements equivalent functionality differently:

1. **Anomaly scoring is preserved**: Each rule match adds to an anomaly score. The score is compared against a configurable threshold at the end of phase evaluation.

2. **Threshold is configurable**: Tenants can set `fh:tenant:{id}:crs:anomaly_threshold` in Redis.

3. **Paranoia levels work**: Rules are tagged with paranoia levels. Tenants can set `fh:tenant:{id}:crs:paranoia_level` to control which rules are active.

The skipped rules are CRS infrastructure for threshold comparison. Since fh-client implements this logic natively, skipping the CRS rules has no security impact.

### Multipart/File Upload Rules (12 rules)

**Rule IDs**: 920120-920121, 920360-920410, 920540, 921180, 922xxx

**What they detect**: Malicious filenames, oversized uploads, multipart boundary attacks, upload limit evasion.

**Why skipped**: Full multipart parsing requires:
- Parsing `multipart/form-data` bodies to extract individual files
- Tracking file metadata (names, sizes, content types)
- Memory allocation proportional to upload size
- Potential disk buffering for large files

**Security impact: Low to moderate**

1. **File uploads are typically handled differently**: Applications accepting file uploads usually:
   - Process them through dedicated upload endpoints
   - Use specialized upload services (S3, Cloudinary, etc.)
   - Implement file validation in application code (type checking, virus scanning)
   - Apply strict Content-Type and size limits at the application layer

2. **Basic protection is present**: fh-client enforces `max_body_size` limits, blocking oversized requests before they reach the application. This catches upload abuse attempts.

3. **Filename attacks are rare**: Malicious filenames primarily affect applications that store files using user-provided names without sanitization—a practice that application code should prevent.

**When this matters**: Applications that accept arbitrary file uploads without additional validation would benefit from multipart inspection. Consider using a dedicated file upload service with built-in scanning for these use cases.

### Other Unsupported Variables (0 rules at PL1)

Some variables are not implemented but affect no rules at Paranoia Level 1:

| Variable | Used in PL | Reason |
|----------|-----------|--------|
| `XML:*` | PL2+ | XPath expressions for XML-specific attacks |
| `MATCHED_VARS` | PL2+ | Chained rule correlation |

---

## Coverage by Attack Category

All major attack categories have full or near-full coverage:

| Category | Rules Loaded | Coverage | Notes |
|----------|-------------|----------|-------|
| **SQL Injection** | 60 | 100% | All request-phase SQLi rules |
| **Cross-Site Scripting** | 45 | 100% | All request-phase XSS rules |
| **Remote Code Execution** | 39 | 100% | Command injection, shell attacks |
| **Local File Inclusion** | 15 | 100% | Path traversal, /etc/passwd |
| **Remote File Inclusion** | 12 | 100% | URL-based includes |
| **PHP Attacks** | 25 | 100% | eval(), include(), serialize |
| **Java Attacks** | 18 | 95% | Log4j, deserialization |
| **Protocol Enforcement** | 75 | 85% | HTTP violations (multipart rules excluded) |
| **Scanner Detection** | 20 | 90% | Bot/scanner signatures |

---

## Supported Operators

| Operator | Implementation | Notes |
|----------|---------------|-------|
| `@rx` | `regex` crate | PCRE patterns automatically converted |
| `@pm` / `@pmFromFile` | `aho-corasick` crate | Case-insensitive multi-pattern matching |
| `@detectSQLi` | Heuristic + regex | Fast-path checks before full regex |
| `@detectXSS` | Heuristic + regex | Fast-path checks before full regex |
| `@beginsWith` | Native string | Prefix matching |
| `@contains` | Native string | Substring matching |
| `@endsWith` | Native string | Suffix matching |
| `@streq` | Native string | Exact match |
| `@within` | Native string | Value in list |
| `@ipMatch` | `ipnetwork` crate | IPv4/IPv6, CIDR support |
| `@eq` / `@gt` / `@ge` / `@lt` / `@le` | Native numeric | Numeric comparison |
| `@validateUtf8Encoding` | Native Rust | UTF-8 validation |
| `@validateUrlEncoding` | Custom impl | URL encoding validation |
| `@validateByteRange` | Custom impl | Byte range validation (multiple ranges) |
| `@unconditionalMatch` | Constant | Always matches |
| `@noMatch` | Constant | Never matches |

### Unsupported Operators

| Operator | Reason | Rules Affected |
|----------|--------|----------------|
| `@inspectFile` | Requires filesystem access | Scanner detection rules |
| `@fuzzyHash` | Requires ssdeep library | File similarity detection |
| `@rbl` | Requires DNS blocklist lookups | IP reputation rules |
| Lua scripting | Not implemented | Custom logic rules |

---

## Supported Variables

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
| `REQUEST_HEADERS` | All headers (collection) |
| `REQUEST_HEADERS:name` | Specific header by name |
| `&REQUEST_HEADERS:name` | Header count (0 or 1+) |
| `REQUEST_HEADERS_NAMES` | All header names |
| `REQUEST_COOKIES` | All cookies (collection) |
| `REQUEST_COOKIES:name` | Specific cookie by name |
| `REQUEST_COOKIES_NAMES` | All cookie names |
| `ARGS` | All arguments (GET + POST) |
| `ARGS_GET` | Query string arguments |
| `ARGS_POST` | POST body arguments |
| `ARGS:name` | Specific argument by name |
| `ARGS_NAMES` | All argument names |
| `REQUEST_BODY` | Raw request body |
| `REQUEST_BODY_LENGTH` | Body length (numeric) |
| `REMOTE_ADDR` | Client IP address |
| `REMOTE_PORT` | Client port |
| `ARGS_COMBINED_SIZE` | Total size of all args |
| `FILES_COMBINED_SIZE` | Total size of uploaded files |

### Response Variables (Phase 3/4)

| Variable | Description |
|----------|-------------|
| `RESPONSE_STATUS` | HTTP status code (200, 404, 500, etc.) |
| `RESPONSE_PROTOCOL` | Response HTTP version |
| `RESPONSE_HEADERS` | All response headers (collection) |
| `RESPONSE_HEADERS:name` | Specific response header by name |
| `RESPONSE_HEADERS_NAMES` | All response header names |
| `RESPONSE_CONTENT_TYPE` | Response Content-Type header |
| `RESPONSE_CONTENT_LENGTH` | Response Content-Length (numeric) |
| `RESPONSE_BODY` | Response body content (Phase 4 only) |
| `RESPONSE_BODY_LENGTH` | Response body length in bytes |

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

## Performance Optimizations

The WAF engine includes several performance optimizations:

1. **Cost-Based Rule Ordering**: Rules sorted by operator cost (cheap first)
2. **Category Pre-filtering**: Aho-Corasick token detection skips categories
3. **Transformation Caching**: Memoizes transformation results
4. **Request Signature Caching**: Caches WAF results for identical requests
5. **Fast-Path Operators**: Early exit for `@detectSqli` and `@detectXss`

---

## Configuration

Per-tenant WAF configuration is stored in Redis:

| Key | Type | Values |
|-----|------|--------|
| `fh:tenant:{id}:crs:enabled` | STRING | "true" / "false" |
| `fh:tenant:{id}:crs:mode` | STRING | "warn" / "block" |
| `fh:tenant:{id}:crs:paranoia_level` | STRING | "1" / "2" / "3" / "4" |
| `fh:tenant:{id}:crs:enabled_phases` | SET | "1", "2" (default), opt-in: "3", "4" |
| `fh:tenant:{id}:crs:categories` | SET | Enabled category IDs |
| `fh:tenant:{id}:crs:exclusions` | SET | Excluded rule IDs |
| `fh:tenant:{id}:crs:whitelist` | SET | Path exemptions (path:X) |

### Rule Exclusion

Tenants can exclude specific rules that cause false positives:

```
fh:tenant:{id}:crs:exclusions  # SET of rule IDs
```

### Path Whitelist

Paths can be whitelisted to bypass WAF evaluation:

```
fh:tenant:{id}:crs:whitelist  # SET with path: prefix entries
```

---

## References

- [OWASP CRS GitHub](https://github.com/coreruleset/coreruleset)
- [CRS Documentation](https://coreruleset.org/docs/)
- [CRS Anomaly Scoring](https://coreruleset.org/docs/2-how-crs-works/2-1-anomaly_scoring/)
- [OWASP API Security Project](https://owasp.org/www-project-api-security/)
- [ModSecurity Reference Manual](https://github.com/owasp-modsecurity/ModSecurity/wiki/Reference-Manual-(v3.x))
