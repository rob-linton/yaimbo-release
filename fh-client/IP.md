# IP Blocking System - GeoIP Integration

This document describes the GeoIP integration for advanced IP blocking features in fh-client.

## Overview

The fh-client block rules system supports multiple rule types:

| Rule Type | Status | External Dependency |
|-----------|--------|---------------------|
| **Exact IP** | ✅ Implemented | None |
| **CIDR Range** | ✅ Implemented | None |
| **User-Agent Pattern** | ✅ Implemented | None |
| **Header Pattern** | ✅ Implemented | None |
| **Country Block** | ✅ Implemented | MaxMind GeoLite2 Country (via Redis) |
| **ASN Block** | ✅ Implemented | MaxMind GeoLite2 ASN (via Redis) |

Country and ASN blocking use MaxMind GeoLite2 databases **stored in Redis**, loaded and managed by fh-admin.

## Architecture: Redis-Based GeoIP Storage

Unlike traditional approaches that use local `.mmdb` files, FrontHouse stores GeoIP data in Redis:

```
┌─────────────┐    Download & Parse    ┌─────────────┐
│   MaxMind   │──────────────────────►│  fh-admin   │
│   Servers   │     (.mmdb files)      │  (backend)  │
└─────────────┘                        └──────┬──────┘
                                              │
                                       Load into Redis
                                              │
                                              ▼
                                       ┌─────────────┐
                                       │    Redis    │◄───── fh-client
                                       │  (GeoIP in  │       (lookups)
                                       │  sorted sets)│
                                       └─────────────┘
```

### Benefits of Redis Storage

- **Multi-instance deployment**: No file synchronization needed across proxy nodes
- **Centralized updates**: Update once in fh-admin, all instances pick up changes
- **Simplified operations**: No file distribution required
- **Consistent data**: All instances use the same GeoIP data version

## Redis Key Schema

GeoIP data is stored under the `fh:geo:` prefix:

```
fh:geo:
├── settings                    # HASH: MaxMind credentials and settings
│   ├── account_id              # MaxMind account ID
│   ├── license_key             # MaxMind license key (stored securely)
│   ├── last_updated            # Unix timestamp of last database update
│   ├── country_version         # Version string of Country database
│   └── asn_version             # Version string of ASN database
│
├── country:v4                  # ZSET: IPv4 country ranges
├── country:v6                  # ZSET: IPv6 country ranges
├── asn:v4                      # ZSET: IPv4 ASN ranges
├── asn:v6                      # ZSET: IPv6 ASN ranges
│
├── status                      # STRING: "ready" | "loading" | "error" | "not_configured"
└── error                       # STRING: Last error message (if any)
```

### IP Range Storage Format

IP ranges are stored in sorted sets using this format:

```
Member: "start_ip_int:end_ip_int:code"
Score: end_ip_int (enables ZRANGEBYSCORE lookup)
```

Example for 192.168.0.0/24 -> US:
```redis
ZADD fh:geo:country:v4 3232235775 "3232235520:3232235775:US"
```

### Lookup Algorithm

1. Convert IP address to integer
2. `ZRANGEBYSCORE fh:geo:country:v4 ip_int +inf LIMIT 0 1`
3. Parse the member, check if `ip_int >= start_ip_int`
4. If yes, return the code; if no, IP is not in database

## Setup Instructions

### 1. Obtain MaxMind Credentials

1. **Create a free MaxMind account**: https://www.maxmind.com/en/geolite2/signup
2. **Generate a license key**: Account → Manage License Keys → Generate New License Key

### 2. Install Python Dependencies on Server

The fh-admin backend uses a Python script to parse MaxMind `.mmdb` files:

```bash
# Install Python 3 and the maxminddb package
pip3 install maxminddb
```

The script is located at `fh-admin/scripts/parse_mmdb.py`.

### 3. Configure via fh-admin UI

1. Log in to fh-admin as **super-admin**
2. Go to **Settings** → **Global Settings**
3. In the **GeoIP Database** card:
   - Enter your MaxMind **Account ID**
   - Enter your MaxMind **License Key**
   - Click **Save**
4. Click **Download from MaxMind** to download the databases
5. Click **Load into Redis** to parse and load the data

### 4. Verify Setup

After loading, you should see:
- **Status**: "GeoIP Ready"
- **Country Entries**: ~500,000+ for IPv4, ~100,000+ for IPv6
- **ASN Entries**: ~80,000+ for IPv4, ~50,000+ for IPv6

Use the **Test Lookup** feature to verify lookups are working.

## Automatic Updates

MaxMind updates GeoLite2 databases every Tuesday. To keep your data current, set up a cron job:

### Option 1: Cron Job with API Calls

```bash
# Weekly GeoIP update (Wednesdays at 3am - MaxMind updates on Tuesdays)
0 3 * * 3 curl -X POST -H "Authorization: Bearer YOUR_ADMIN_TOKEN" \
    http://localhost:8888/api/geoip/download && \
    curl -X POST -H "Authorization: Bearer YOUR_ADMIN_TOKEN" \
    http://localhost:8888/api/geoip/load
```

### Option 2: Script-Based Update

```bash
#!/bin/bash
# /opt/fh/update-geoip.sh

# Download
curl -X POST -H "Authorization: Bearer $ADMIN_TOKEN" \
    http://localhost:8888/api/geoip/download

# Wait for download to complete
sleep 30

# Load into Redis
curl -X POST -H "Authorization: Bearer $ADMIN_TOKEN" \
    http://localhost:8888/api/geoip/load
```

## Block Rules Configuration

Country and ASN rules are stored with other permanent blocks:

```
fh:tenant:{id}:blocks:permanent           # SET containing patterns
fh:tenant:{id}:blocks:permanent:meta:{pattern}  # HASH with metadata
```

### Example Redis Data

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

## Performance Considerations

### GeoIP Lookups

- **Lookup speed**: ~0.1-1ms per IP lookup via Redis
- **Memory**: ~50-100 MB in Redis for all databases
- **Caching**: Results are cached in connection profiles (once per IP per session)
- **Lazy loading**: Lookups only performed if tenant has geo-based rules

### fh-client Implementation

GeoIP lookups in fh-client:

1. Check if tenant has any country/ASN block rules
2. If yes, perform Redis lookup (ZRANGEBYSCORE)
3. Cache result in connection profile for subsequent requests
4. Check geo info against tenant's block rules

## Common Use Cases

### Block High-Risk Countries

```
Pattern: CN
Reason: [Country] Block traffic from China - high fraud rate

Pattern: RU
Reason: [Country] Block traffic from Russia

Pattern: KP
Reason: [Country] Block traffic from North Korea
```

### Block Datacenter/VPN Traffic

```
Pattern: AS14061
Reason: [ASN] Block DigitalOcean - datacenter traffic not expected

Pattern: AS16509
Reason: [ASN] Block Amazon AWS - block automated traffic

Pattern: AS15169
Reason: [ASN] Block Google Cloud - datacenter traffic
```

### Block Known Bot Hosting

Common ASNs for VPN/proxy/bot hosting:

| ASN | Provider | Notes |
|-----|----------|-------|
| AS9009 | M247 Ltd | VPN provider |
| AS60068 | Datacamp Limited | Datacenter |
| AS51167 | Contabo | Budget hosting, often abused |
| AS20473 | Vultr/Constant | Cloud hosting |
| AS24940 | Hetzner | Hosting |
| AS16276 | OVH | Hosting |

## Troubleshooting

### GeoIP Not Working

1. **Check status**: Settings → Global Settings → GeoIP Database card
2. **Verify credentials**: Ensure MaxMind account ID and license key are correct
3. **Check Redis**: `redis-cli GET fh:geo:status` should return "ready"
4. **Check entry counts**: `redis-cli ZCARD fh:geo:country:v4` should be >400,000

### Lookups Returning No Results

1. **Test in UI**: Use the Test Lookup feature in Settings
2. **Check IP format**: Ensure IP is valid IPv4 or IPv6
3. **Check Redis data**: `redis-cli ZRANGEBYSCORE fh:geo:country:v4 0 +inf LIMIT 0 1`

### Download/Load Failing

1. **Check Python**: Ensure `python3` and `maxminddb` package are installed
2. **Check credentials**: Verify MaxMind license key is valid
3. **Check disk space**: Download needs ~50 MB temporary space
4. **Check logs**: `redis-cli GET fh:geo:error` for error messages

## Legal Considerations

When implementing geographic blocking:

1. **Privacy regulations**: GDPR and other laws may affect how you use location data
2. **Discrimination laws**: Some jurisdictions prohibit service denial based on nationality
3. **Terms of service**: Document your blocking policies in your ToS

Always consult legal counsel before implementing country-level blocks.

## API Reference

### GeoIP Endpoints (Super-Admin Only)

| Method | Endpoint | Description |
|--------|----------|-------------|
| GET | `/api/geoip/settings` | Get settings (license key masked) |
| PUT | `/api/geoip/settings` | Update MaxMind credentials |
| GET | `/api/geoip/status` | Get database status and entry counts |
| POST | `/api/geoip/download` | Download databases from MaxMind |
| POST | `/api/geoip/load` | Parse and load databases into Redis |
| GET | `/api/geoip/lookup/:ip` | Test lookup for debugging |
