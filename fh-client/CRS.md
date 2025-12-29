# OWASP CRS Support in fh-client

This document describes the OWASP Core Rule Set (CRS) support in fh-client's WAF engine, including which rules are supported, which are skipped, and why.

## Overview

The fh-client WAF engine supports approximately **93% of CRS rules** at Paranoia Level 1. Rules are loaded from Redis and compiled into efficient Rust data structures for high-performance evaluation.

### Supported Phases
- **Phase 1**: Request headers only (evaluated before body read)
- **Phase 2**: Request headers + body (evaluated after body buffered)

### Unsupported Phases
- **Phase 3**: Response headers - deferred (memory overhead)
- **Phase 4**: Response body - deferred (memory overhead)

## Rule Loading Summary

| Status | Count | Description |
|--------|-------|-------------|
| **Loaded** | ~478 | Rules successfully compiled (215 phase1, 263 phase2) |
| **Skipped - TX macros** | ~10 | Use runtime variables like `%{tx.inbound_anomaly_score}` |
| **Skipped - Unsupported vars** | ~100 | Use variables not available in request context |
| **Skipped - Complex regex** | 1 | Patterns that can't be converted from PCRE to Rust |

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

## Supported Variables

| Variable | Implementation |
|----------|---------------|
| `REQUEST_METHOD` | HTTP method (GET, POST, etc.) |
| `REQUEST_URI` | Full URI with query string |
| `REQUEST_URI_RAW` | Raw URI before normalization |
| `QUERY_STRING` | Query string only |
| `REQUEST_FILENAME` | URI path component |
| `REQUEST_BASENAME` | Last path segment |
| `REQUEST_PROTOCOL` | HTTP/1.1, HTTP/2 |
| `REQUEST_HEADERS` | All headers (collection) |
| `REQUEST_HEADERS:name` | Specific header by name |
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

### Unsupported Variables

These variables are skipped because they require features not available in the request context:

| Variable | Reason | Rules Affected |
|----------|--------|----------------|
| `TX:*` with regex selector | Dynamic state variables | Anomaly scoring rules |
| `&ARGS` (count prefix) | Argument count collection | Size limit rules |
| `&REQUEST_HEADERS` | Header count collection | Size limit rules |
| `FILES:*` | File upload metadata | Upload scanning rules |
| `FILES_NAMES` | Uploaded filenames | Upload scanning rules |
| `FILES_SIZES` | Uploaded file sizes | Upload limit rules |
| `MULTIPART_*` | Multipart parsing metadata | Multipart attack rules |
| `RESPONSE_BODY` | Response content | Phase 3/4 rules |
| `RESPONSE_HEADERS` | Response headers | Phase 3/4 rules |
| `RESPONSE_STATUS` | Response code | Phase 3/4 rules |
| `MATCHED_VARS` | Previously matched values | Chaining logic |
| `MATCHED_VAR` | Single matched value | Chaining logic |
| `XML:*` | XML document XPath | XML attack rules |

## PCRE to Rust Regex Conversion

The loader automatically converts PCRE regex patterns to Rust-compatible format:

### Automatic Conversions

1. **Literal Braces**: `{{.*?}}` → `\{\{.*?\}\}`
   - Braces that aren't valid quantifiers (like `{2,3}`) are escaped

2. **Unicode Escapes**: `\x{e2}` → `\u{00e2}`
   - PCRE uses `\x{XX}` format, Rust uses `\u{XXXX}` format

3. **Character Class Escapes**: `[^:\(\)\&\|]` → `[^:()|&]`
   - PCRE allows escaping chars like `\&` inside `[]`, Rust doesn't

### Complex Patterns That Can't Be Converted

| Rule ID | Pattern Issue | Category |
|---------|---------------|----------|
| 934120 | Mixed hex escapes with ranges like `[\xf0-\xf4][\x80-\xbf]` | Java attacks |

This rule uses PCRE byte-range patterns in character classes that combine hex escapes with ranges. The pattern is checking for multi-byte UTF-8 sequences and can't be easily converted to Rust regex syntax. The rule is for detecting Java deserialization attacks in UTF-8 boundary patterns.

## TX Macro Rules (Skipped)

Rules using `%{tx.*}` macros are skipped because these are runtime transaction variables that would require maintaining state across rule evaluations. The CRS uses these for anomaly scoring thresholds.

### Common TX Macros

| Macro | Purpose |
|-------|---------|
| `%{tx.inbound_anomaly_score_threshold}` | Threshold for blocking |
| `%{tx.blocking_paranoia_level}` | Current paranoia level |
| `%{tx.sql_injection_score}` | Accumulated SQLi score |
| `%{tx.xss_score}` | Accumulated XSS score |
| `%{tx.rce_score}` | Accumulated RCE score |

### Affected Rules

Rules like these are skipped:

```
SecRule TX:ANOMALY_SCORE "@ge %{tx.inbound_anomaly_score_threshold}" ...
SecRule TX:BLOCKING_PARANOIA_LEVEL "@le %{tx.blocking_paranoia_level}" ...
```

Our implementation uses a simplified anomaly scoring model where each rule match adds to the score, and the final score is compared against a threshold at the end of phase evaluation.

## Categories Supported

| Category ID | Name | Rule Range | Support |
|-------------|------|------------|---------|
| sqli | SQL Injection | 942xxx | Full |
| xss | Cross-Site Scripting | 941xxx | Full |
| rce | Remote Code Execution | 932xxx | Full |
| lfi | Local File Inclusion | 930xxx | Full |
| rfi | Remote File Inclusion | 931xxx | Full |
| php | PHP Attacks | 933xxx | Full |
| java | Java Attacks | 944xxx | Partial (934120 skipped) |
| protocol | Protocol Enforcement | 920xxx, 921xxx | Full |
| multipart | Multipart Attacks | 922xxx | Partial (no FILES) |
| scanner | Scanner Detection | 913xxx | Partial (no @inspectFile) |

## Performance Optimizations

The WAF engine includes several performance optimizations:

1. **Cost-Based Rule Ordering**: Rules sorted by operator cost (cheap first)
2. **Category Pre-filtering**: Aho-Corasick token detection skips categories
3. **Transformation Caching**: Memoizes transformation results
4. **Request Signature Caching**: Caches WAF results for identical requests
5. **Fast-Path Operators**: Early exit for `@detectSqli` and `@detectXss`

## Rule Exclusion

Tenants can exclude specific rules that cause false positives:

```
fh:tenant:{id}:crs:exclusions  # SET of rule IDs
```

Excluded rules are not evaluated for that tenant.

## Path Whitelist

Paths can be whitelisted to bypass WAF evaluation:

```
fh:tenant:{id}:crs:whitelist  # SET with path: prefix entries
```

Requests to whitelisted paths skip WAF processing entirely.

## Configuration

Per-tenant WAF configuration is stored in Redis:

| Key | Type | Values |
|-----|------|--------|
| `fh:tenant:{id}:crs:enabled` | STRING | "true" / "false" |
| `fh:tenant:{id}:crs:mode` | STRING | "warn" / "block" |
| `fh:tenant:{id}:crs:paranoia_level` | STRING | "1" / "2" / "3" / "4" |
| `fh:tenant:{id}:crs:categories` | SET | Enabled category IDs |
| `fh:tenant:{id}:crs:exclusions` | SET | Excluded rule IDs |
| `fh:tenant:{id}:crs:whitelist` | SET | Path exemptions (path:X) |

## References

- [OWASP CRS GitHub](https://github.com/coreruleset/coreruleset)
- [ModSecurity Reference Manual](https://github.com/owasp-modsecurity/ModSecurity/wiki/Reference-Manual-(v3.x))
- [CRS Documentation](https://coreruleset.org/docs/)
