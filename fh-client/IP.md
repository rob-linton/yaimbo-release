# IP Blocking System - External Integrations

This document describes the external integrations required for advanced IP blocking features in fh-client.

## Overview

The fh-client block rules system supports multiple rule types:

| Rule Type | Status | External Dependency |
|-----------|--------|---------------------|
| **Exact IP** | ✅ Implemented | None |
| **CIDR Range** | ✅ Implemented | None |
| **User-Agent Pattern** | ✅ Implemented | None |
| **Header Pattern** | ✅ Implemented | None |
| **Country Block** | ⚠️ Placeholder | MaxMind GeoLite2 Country |
| **ASN Block** | ⚠️ Placeholder | MaxMind GeoLite2 ASN |

Country and ASN blocking require external GeoIP databases to map IP addresses to geographic and network information.

## GeoIP Integration (Country/ASN Blocking)

### Required Databases

To enable geographic and ASN-based blocking, you need MaxMind GeoLite2 databases:

1. **GeoLite2-Country.mmdb** (~6 MB)
   - Maps IP addresses to ISO 3166-1 country codes (e.g., US, CN, RU)
   - Updated monthly by MaxMind

2. **GeoLite2-ASN.mmdb** (~8 MB)
   - Maps IP addresses to Autonomous System Numbers (e.g., AS14061 = DigitalOcean)
   - Updated monthly by MaxMind

### Obtaining the Databases

1. **Create a free MaxMind account**: https://www.maxmind.com/en/geolite2/signup

2. **Generate a license key**: Account → Manage License Keys → Generate New License Key

3. **Download databases**:
   ```bash
   # Direct download (replace YOUR_LICENSE_KEY)
   curl -o GeoLite2-Country.mmdb.gz \
     "https://download.maxmind.com/app/geoip_download?edition_id=GeoLite2-Country&license_key=YOUR_LICENSE_KEY&suffix=tar.gz"

   curl -o GeoLite2-ASN.mmdb.gz \
     "https://download.maxmind.com/app/geoip_download?edition_id=GeoLite2-ASN&license_key=YOUR_LICENSE_KEY&suffix=tar.gz"
   ```

4. **Or use geoipupdate tool** (recommended for automatic updates):
   ```bash
   # Install geoipupdate
   # macOS: brew install geoipupdate
   # Ubuntu: apt install geoipupdate

   # Configure /etc/GeoIP.conf
   AccountID YOUR_ACCOUNT_ID
   LicenseKey YOUR_LICENSE_KEY
   EditionIDs GeoLite2-Country GeoLite2-ASN

   # Run update
   geoipupdate
   ```

### Configuration

Add to `fh-client.config`:

```toml
[geo]
enabled = true
country_db = "/etc/fh-client/GeoLite2-Country.mmdb"
asn_db = "/etc/fh-client/GeoLite2-ASN.mmdb"
```

### Implementation Status

The current implementation includes:

1. **Placeholder in blockrules.rs**: Country and ASN rule types are defined and stored, but lookups return `None`
2. **Data structures ready**: `country_codes` and `asns` vectors in `BlockRuleSet`
3. **UI support**: Block Rules screen has country/ASN selectors with common values

### To Fully Implement GeoIP

Add the following to fh-client:

1. **Add dependency** to `Cargo.toml`:
   ```toml
   maxminddb = "0.24"
   ```

2. **Create geo.rs module**:
   ```rust
   use maxminddb::{geoip2, Reader};
   use std::net::IpAddr;
   use std::sync::Arc;

   pub struct GeoLookup {
       country_reader: Option<Arc<Reader<Vec<u8>>>>,
       asn_reader: Option<Arc<Reader<Vec<u8>>>>,
   }

   impl GeoLookup {
       pub fn new(country_path: Option<&str>, asn_path: Option<&str>) -> Self {
           let country_reader = country_path.and_then(|p| {
               Reader::open_readfile(p).ok().map(Arc::new)
           });
           let asn_reader = asn_path.and_then(|p| {
               Reader::open_readfile(p).ok().map(Arc::new)
           });
           Self { country_reader, asn_reader }
       }

       pub fn lookup_country(&self, ip: IpAddr) -> Option<String> {
           self.country_reader.as_ref().and_then(|r| {
               r.lookup::<geoip2::Country>(ip).ok()
                   .and_then(|c| c.country)
                   .and_then(|c| c.iso_code)
                   .map(String::from)
           })
       }

       pub fn lookup_asn(&self, ip: IpAddr) -> Option<u32> {
           self.asn_reader.as_ref().and_then(|r| {
               r.lookup::<geoip2::Asn>(ip).ok()
                   .and_then(|a| a.autonomous_system_number)
           })
       }
   }
   ```

3. **Integrate with blocking logic**:
   - Cache geo info in connection profiles (lookup once per IP)
   - Check against blocked countries/ASNs in `check_all_blocks()`

### Performance Considerations

- **Lookup speed**: ~1-5μs per IP lookup with mmdb
- **Memory**: Databases are memory-mapped, ~15 MB total
- **Caching**: Cache geo info per IP in connection profiles to avoid repeated lookups

## Alternative GeoIP Providers

If MaxMind is not suitable, alternatives include:

| Provider | Free Tier | Accuracy | Notes |
|----------|-----------|----------|-------|
| **MaxMind GeoLite2** | Yes | Good | Recommended, monthly updates |
| **IP2Location LITE** | Yes | Good | Similar to MaxMind |
| **DB-IP Lite** | Yes | Moderate | Monthly updates |
| **ipinfo.io** | 50K/month | Excellent | API-based, rate-limited |
| **ip-api.com** | 45/min | Good | API-based, rate-limited |

For high-volume production use, local database files (MaxMind/IP2Location) are strongly recommended over API-based solutions.

## Redis Storage for Geo Rules

Country and ASN rules are stored the same way as other permanent blocks:

```
fh:tenant:{id}:blocks:permanent           # SET containing patterns
fh:tenant:{id}:blocks:permanent:meta:{pattern}  # HASH with metadata
```

Example:
```redis
SADD fh:tenant:acme:blocks:permanent "CN"
HMSET fh:tenant:acme:blocks:permanent:meta:CN \
  reason "[Country] Block traffic from China" \
  blocked_at 1703260800 \
  blocked_by super-admin \
  requests_blocked 0

SADD fh:tenant:acme:blocks:permanent "AS14061"
HMSET fh:tenant:acme:blocks:permanent:meta:AS14061 \
  reason "[ASN] Block DigitalOcean datacenter traffic" \
  blocked_at 1703260800 \
  blocked_by super-admin \
  requests_blocked 0
```

## Rule Type Detection

fh-client detects rule types from the reason field prefix:

| Prefix | Rule Type | Matching Logic |
|--------|-----------|----------------|
| (none) | Exact IP | DashSet O(1) lookup |
| `[CIDR]` | CIDR Range | ipnetwork contains() |
| `[Country]` | Country Code | GeoIP lookup + set match |
| `[ASN]` | ASN | GeoIP lookup + set match |
| `[User-Agent]` | UA Pattern | Glob pattern matching |
| `[Header]` | Header Rule | Header condition matching |

## Common Use Cases

### Block High-Risk Countries

```
Pattern: CN
Reason: [Country] Block traffic from China - high fraud rate
```

### Block Datacenter/VPN Traffic

```
Pattern: AS14061
Reason: [ASN] Block DigitalOcean - datacenter traffic not expected

Pattern: AS16509
Reason: [ASN] Block Amazon AWS - block automated traffic
```

### Block Known Bot Hosting

Common ASNs for VPN/proxy/bot hosting:
- AS9009 (M247 Ltd) - VPN provider
- AS60068 (Datacamp Limited) - Datacenter
- AS51167 (Contabo) - Budget hosting, often abused
- AS20473 (Vultr/Constant) - Cloud hosting

## Monitoring and Metrics

When GeoIP is enabled, the following metrics should be tracked:

- Requests blocked by country (per country code)
- Requests blocked by ASN (per ASN)
- GeoIP lookup cache hit rate
- GeoIP lookup latency

These can be added to the existing metrics pipeline in `metrics.rs`.

## Legal Considerations

When implementing geographic blocking:

1. **Privacy regulations**: GDPR and other laws may affect how you use location data
2. **Discrimination laws**: Some jurisdictions prohibit service denial based on nationality
3. **Terms of service**: Document your blocking policies in your ToS

Always consult legal counsel before implementing country-level blocks.
