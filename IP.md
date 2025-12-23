# GeoIP Database Integration

FrontHouse supports country and ASN-based blocking using MaxMind GeoLite2 databases. This document covers setup, operation, and automation.

## Architecture Overview

```
                                   ┌─────────────┐
                                   │   MaxMind   │
                                   │   Servers   │
                                   └──────┬──────┘
                                          │ HTTPS (download)
                                          ▼
┌─────────────────────────────────────────────────────────────────┐
│                         fh-admin                                │
│  ┌────────────────┐    ┌────────────────┐    ┌──────────────┐  │
│  │   Settings UI  │───►│  MMDB Parser   │───►│    Redis     │  │
│  │  (Web or CLI)  │    │  (Pure Dart)   │    │  (Geo Data)  │  │
│  └────────────────┘    └────────────────┘    └──────┬───────┘  │
└─────────────────────────────────────────────────────┼──────────┘
                                                      │
                                    ┌─────────────────┴─────────────────┐
                                    │                                   │
                              ┌─────▼─────┐                       ┌─────▼─────┐
                              │ fh-client │                       │ fh-client │
                              │ instance 1│                       │ instance N│
                              └───────────┘                       └───────────┘
```

**Key Features:**
- **Redis-based storage** - No .mmdb files to distribute; all fh-client instances read from Redis
- **Pure Dart parsing** - No Python or external dependencies required
- **Atomic updates** - Zero-downtime reload using Redis RENAME
- **~6 million entries** - Country (~3.1M) + ASN (~2.8M) IP ranges

## Redis Key Schema

```
fh:geo:
├── settings                    # HASH: MaxMind credentials and settings
│   ├── account_id              # MaxMind account ID
│   ├── license_key             # MaxMind license key (encrypted)
│   ├── last_updated            # Unix timestamp of last update
│   ├── country_version         # Version string
│   ├── asn_version             # Version string
│   ├── country_db_path         # Temp file path (for reload)
│   └── asn_db_path             # Temp file path (for reload)
│
├── status                      # STRING: "ready" | "loading" | "error" | "not_configured"
├── error                       # STRING: Last error message (if any)
├── progress                    # STRING (JSON): Loading progress for UI
│
├── country:v4                  # ZSET: IPv4 country ranges
├── country:v6                  # ZSET: IPv6 country ranges
├── asn:v4                      # ZSET: IPv4 ASN ranges
└── asn:v6                      # ZSET: IPv6 ASN ranges
```

### IP Range Storage Format

Each entry is stored as a Redis sorted set member:
- **Score**: End IP address (as integer)
- **Member**: `"start_ip:end_ip:code"` (e.g., `"3232235520:3232235775:US"`)

**Lookup Algorithm** (O(log n)):
1. Convert IP to integer
2. `ZRANGEBYSCORE key ip_int +inf LIMIT 0 1`
3. Parse member, verify `ip_int >= start_ip`
4. Return code (country ISO or ASN number)

## Initial Setup

### 1. Get MaxMind Credentials

1. Sign up for a free account at [maxmind.com/en/geolite2/signup](https://www.maxmind.com/en/geolite2/signup)
2. Go to **Account → Manage License Keys → Generate new license key**
3. Copy your **Account ID** and **License Key**

### 2. Configure via Web UI

1. Log in to fh-admin as super-admin
2. Go to **Settings → Global Settings → GeoIP Database**
3. Enter Account ID and License Key, click **Save**
4. Click **Download from MaxMind** (downloads ~50MB)
5. Click **Load into Redis** (takes 4-5 minutes)
6. Status should show **Ready** when complete

### 3. Enable Geo-Based Blocking

Once GeoIP is ready:
- Go to **Block Rules** screen
- Country and ASN rule types are now enabled
- Add rules like "Block CN" or "Block AS14061"

## CLI Usage (for Automation)

The `geoip_update.dart` CLI script allows updating GeoIP databases without the web UI.

### Basic Commands

```bash
cd /path/to/fh-admin

# Full update (download + load)
dart run bin/geoip_update.dart

# Check current status
dart run bin/geoip_update.dart --status

# Download only (useful for testing credentials)
dart run bin/geoip_update.dart --download

# Load only (re-parse previously downloaded files)
dart run bin/geoip_update.dart --load

# Quiet mode (for cron jobs)
dart run bin/geoip_update.dart -q
```

### CLI Options

| Option | Short | Description |
|--------|-------|-------------|
| `--redis` | `-r` | Redis connection string (default: `redis://127.0.0.1:6379`) |
| `--download` | `-d` | Download databases from MaxMind |
| `--load` | `-l` | Load databases into Redis |
| `--all` | `-a` | Download and load (default if no flags) |
| `--status` | `-s` | Show current status and exit |
| `--quiet` | `-q` | Quiet mode (less output) |
| `--help` | `-h` | Show help |

### Example Output

```
$ dart run bin/geoip_update.dart --status

=== GeoIP Database Status ===
Status: ready
Account ID: 123456
License Key: (set)
Last Updated: 1703289600
Country Version: GeoLite2-Country (loaded 1703289600)
ASN Version: GeoLite2-ASN (loaded 1703289600)

Entry Counts:
  Country IPv4: 493762
  Country IPv6: 2641850
  ASN IPv4: 546987
  ASN IPv6: 2219723
  Total: 5902322
```

## Cron Job Setup

MaxMind updates GeoLite2 databases every Tuesday. Set up a weekly cron job to keep your data current.

### Option 1: Simple Cron Entry

```bash
# Edit crontab
crontab -e

# Add this line (Wednesdays at 3am, after MaxMind's Tuesday release)
0 3 * * 3 cd /path/to/fh-admin && dart run bin/geoip_update.dart -q >> /var/log/geoip_update.log 2>&1
```

### Option 2: Systemd Timer (Recommended for Production)

**Create service file:** `/etc/systemd/system/geoip-update.service`
```ini
[Unit]
Description=FrontHouse GeoIP Database Update
After=network.target redis.service

[Service]
Type=oneshot
WorkingDirectory=/path/to/fh-admin
ExecStart=/usr/bin/dart run bin/geoip_update.dart -q
User=fh-admin
Environment=REDIS_URL=redis://127.0.0.1:6379

[Install]
WantedBy=multi-user.target
```

**Create timer file:** `/etc/systemd/system/geoip-update.timer`
```ini
[Unit]
Description=Weekly GeoIP Database Update

[Timer]
OnCalendar=Wed 03:00
Persistent=true

[Install]
WantedBy=timers.target
```

**Enable the timer:**
```bash
sudo systemctl daemon-reload
sudo systemctl enable geoip-update.timer
sudo systemctl start geoip-update.timer

# Check status
sudo systemctl list-timers | grep geoip
```

### Option 3: Docker/Kubernetes CronJob

```yaml
apiVersion: batch/v1
kind: CronJob
metadata:
  name: geoip-update
spec:
  schedule: "0 3 * * 3"  # Wednesdays at 3am
  jobTemplate:
    spec:
      template:
        spec:
          containers:
          - name: geoip-update
            image: your-fh-admin-image
            command: ["dart", "run", "bin/geoip_update.dart", "-q"]
            env:
            - name: REDIS_URL
              value: "redis://redis:6379"
          restartPolicy: OnFailure
```

## Troubleshooting

### Status: "not_configured"
- Credentials not set. Configure via Settings → Global Settings → GeoIP Database

### Status: "error"
- Check `fh:geo:error` key in Redis for error message
- Common issues:
  - Invalid MaxMind credentials
  - Network connectivity to download.maxmind.com
  - Downloaded files deleted before load

### Load takes too long
- Normal load time is 4-5 minutes for ~6M entries
- Progress updates every 50,000 entries
- Use web UI to see live progress, or check `fh:geo:progress` key

### Country/ASN blocking not working
- Verify status is "ready": `dart run bin/geoip_update.dart --status`
- Check fh-client logs for geo lookup errors
- Test lookup via Settings → GeoIP Database → Test Lookup

### Redis memory usage
- GeoIP data uses ~100-150MB of Redis memory
- Monitor with `redis-cli INFO memory`

## API Endpoints

All endpoints require super-admin authentication.

| Method | Endpoint | Description |
|--------|----------|-------------|
| GET | `/api/geoip/settings` | Get settings (license key masked) |
| PUT | `/api/geoip/settings` | Update credentials |
| GET | `/api/geoip/status` | Get status and entry counts |
| GET | `/api/geoip/progress` | Get loading progress (for UI polling) |
| POST | `/api/geoip/download` | Download from MaxMind |
| POST | `/api/geoip/load` | Parse and load into Redis |
| GET | `/api/geoip/lookup/:ip` | Test lookup for an IP |

## Performance Considerations

1. **fh-client caching**: GeoIP lookups are cached per-IP in ConnectionProfile
2. **Lazy evaluation**: Lookups only performed if tenant has geo-based block rules
3. **Parallel lookups**: Country and ASN lookups run concurrently
4. **Zero-downtime reload**: Atomic swap via Redis RENAME

## IPv6 Precision Note

Redis sorted sets use IEEE 754 doubles (52-bit mantissa). IPv4 addresses (32-bit) are handled with full precision. IPv6 addresses (128-bit) may have precision loss for very large addresses, affecting a small portion of the IPv6 space. For production deployments with extensive IPv6 traffic, consider the lexicographic storage alternative documented in the codebase.
