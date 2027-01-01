<p align="center">
  <img src="assets/logo/yaimbo-logo.svg" alt="Yaimbo" width="120" height="120">
</p>

# Yaimbo

A high-performance, multi-tenant Web Application Firewall (WAF) and reverse proxy with a modern admin dashboard.

## Quick Start

Get Yaimbo running in 3 commands:

```bash
# 1. Clone this repository
git clone https://github.com/rob-linton/yaimbo-release.git
cd yaimbo-release/public

# 2. Configure your environment
cp .env.example .env
# Edit .env to set REDIS_PASSWORD

# 3. Start Yaimbo
docker compose up -d
```

Open http://localhost to access the setup wizard.

## Prerequisites

- Docker 20.10+ with Compose V2
- 1GB RAM minimum (2GB recommended)
- Ports 80 and 443 available

### Installing Docker

<details>
<summary><strong>Ubuntu / Debian</strong></summary>

```bash
# Install Docker using the convenience script
curl -fsSL https://get.docker.com | sh

# Install Docker Compose plugin (for 'docker compose' command)
sudo apt-get update
sudo apt-get install -y docker-compose-plugin

# Enable and start Docker
sudo systemctl enable --now docker

# (Optional) Run Docker without sudo
sudo usermod -aG docker $USER
# Log out and back in for group change to take effect
```

</details>

<details>
<summary><strong>Fedora</strong></summary>

```bash
# Install Docker
sudo dnf install -y dnf-plugins-core
sudo dnf config-manager --add-repo https://download.docker.com/linux/fedora/docker-ce.repo
sudo dnf install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin

# Enable and start Docker
sudo systemctl enable --now docker
```

</details>

<details>
<summary><strong>CentOS / RHEL / Rocky / Alma</strong></summary>

```bash
# Install Docker
sudo dnf install -y yum-utils
sudo dnf config-manager --add-repo https://download.docker.com/linux/centos/docker-ce.repo
sudo dnf install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin

# Enable and start Docker
sudo systemctl enable --now docker
```

</details>

<details>
<summary><strong>Arch Linux</strong></summary>

```bash
# Install Docker
sudo pacman -S docker docker-compose

# Enable and start Docker
sudo systemctl enable --now docker
```

</details>

<details>
<summary><strong>Raspberry Pi</strong></summary>

Yaimbo runs on **Raspberry Pi 4 and 5** with a 64-bit OS.

**Requirements:**
- Raspberry Pi 4 (4GB+ recommended) or Pi 5
- 64-bit OS (Raspberry Pi OS 64-bit or Ubuntu Server 64-bit)

**Not supported:** Raspberry Pi 3 and older (32-bit ARM)

```bash
# Verify you're running 64-bit
uname -m    # Should show: aarch64

# Install Docker and Compose
curl -fsSL https://get.docker.com | sh
sudo apt-get update
sudo apt-get install -y docker-compose-plugin
sudo systemctl enable --now docker
sudo usermod -aG docker $USER
```

</details>

**Verify installation:**

```bash
docker --version          # Should show 20.10+
docker compose version    # Should show v2.x
```

> **Note:** Use `docker compose` (with a space), not the old `docker-compose` command.

## What's Included

The all-in-one container includes:

| Service | Description |
|---------|-------------|
| **Yaimbo Proxy** | High-performance Rust reverse proxy with WAF |
| **Admin Dashboard** | Flutter web UI for configuration |
| **Redis** | Configuration and metrics store |
| **Test Backends** | Two Go backends for testing load balancing |

## Deployment Options

### Option 1: All-in-One Container (Recommended for Getting Started)

Single container with all services. Best for:
- Getting started quickly
- Small to medium deployments
- Development and testing

```bash
docker compose up -d
```

### Option 2: Multi-Container Setup (Recommended for Production)

Separate containers for each service. Best for:
- Production deployments
- Horizontal scaling
- Custom infrastructure
- Using external Redis

```bash
docker compose -f docker-compose.multi.yml up -d
```

**Multi-Container Services:**

| Container | Image | Purpose |
|-----------|-------|---------|
| `yaimbo-redis` | redis:7-alpine | Configuration store |
| `yaimbo-proxy` | yaimbo/proxy | Reverse proxy + WAF |
| `yaimbo-admin` | yaimbo/admin | Dashboard + API |
| `yaimbo-backend-1` | yaimbo/backend | Test backend |
| `yaimbo-backend-2` | yaimbo/backend | Test backend |

**Using External Redis:**

To use your own Redis instance, modify `docker-compose.multi.yml`:

```yaml
services:
  yaimbo-proxy:
    environment:
      - REDIS_URL=redis://:yourpassword@your-redis-host:6379
```

**Accessing Admin Dashboard (Multi-Container):**

The admin dashboard is available at `http://localhost:8888/_admin/` or through the proxy at `http://localhost/_admin/`.

## Configuration

### Environment Variables

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `REDIS_PASSWORD` | Yes | - | Redis authentication password (16+ chars recommended) |
| `REDIS_URL` | No | Auto-generated | Full Redis connection string (overrides REDIS_PASSWORD) |
| `RUST_LOG` | No | `info` | Log level: `trace`, `debug`, `info`, `warn`, `error` |

**Password Recommendations:**
- Use at least 16 characters for production
- Include letters, numbers, and symbols
- Generate with: `openssl rand -base64 24`

### Volumes

| Volume | Container Path | Description |
|--------|----------------|-------------|
| `data` | `/data` | Redis persistence (RDB + AOF files) |
| `certs` | `/certs` | TLS certificates (Let's Encrypt + custom) |

**Important:** Back up these volumes regularly. See [Backup & Recovery](#backup--recovery).

## First-Time Setup

### Setup Wizard Walkthrough

1. **Open the Setup Wizard**
   - Navigate to http://localhost in your browser
   - The setup wizard appears automatically on first run

2. **Set Super-Admin Password**
   - Minimum 12 characters required
   - This is the master password for the admin dashboard
   - Store it securely - it cannot be recovered

3. **Create Default Tenant**
   - The default tenant handles traffic that doesn't match any domain
   - You can configure additional tenants later

4. **Initial Configuration**
   - The wizard seeds default plans, bot signatures, and configuration
   - This happens automatically when you complete setup

5. **Access the Dashboard**
   - After setup, go to http://localhost/_admin/
   - Login with username `admin` and your super-admin password

### If Setup Fails

```bash
# Check container logs for errors
docker logs yaimbo

# Restart and try again
docker compose restart

# Reset completely (removes all data)
docker compose down -v
docker compose up -d
```

## DNS & Domain Configuration

### Adding a Domain

1. In the admin dashboard, go to **Domains** > **Add Domain**
2. Enter your domain name (e.g., `api.example.com`)
3. Yaimbo generates a verification token

### DNS Verification

Create a CNAME record to verify domain ownership:

| Type | Name | Value |
|------|------|-------|
| CNAME | `_yaimbo-verify.api.example.com` | `verify.yaimbo.{token}.example.com` |

**DNS Propagation:**
- Changes typically take 5-30 minutes
- Can take up to 48 hours in some cases
- Use `dig` to check: `dig CNAME _yaimbo-verify.api.example.com`

### Pointing Traffic to Yaimbo

After verification, point your domain to Yaimbo:

| Type | Name | Value |
|------|------|-------|
| A | `api.example.com` | `{your-server-ip}` |

Or if using Cloudflare (proxied):

| Type | Name | Value | Proxy |
|------|------|-------|-------|
| A | `api.example.com` | `{your-server-ip}` | Orange cloud |

### Cloudflare Integration

When running behind Cloudflare:
- Yaimbo automatically detects Cloudflare headers (`CF-Connecting-IP`, `CF-RAY`)
- Client IPs are correctly identified for rate limiting and blocking
- Set Cloudflare SSL mode to **Full** or **Full (Strict)**

## Backup & Recovery

### What to Back Up

| Data | Location | Contains |
|------|----------|----------|
| Redis data | `data` volume | All configuration, tenants, routes, metrics |
| TLS certificates | `certs` volume | Let's Encrypt and custom certificates |

### Backup Procedure

```bash
# Stop the container (recommended for consistency)
docker compose stop

# Backup Redis data
docker run --rm -v yaimbo_data:/data -v $(pwd):/backup alpine \
  tar czf /backup/yaimbo-data-$(date +%Y%m%d).tar.gz -C /data .

# Backup certificates
docker run --rm -v yaimbo_certs:/certs -v $(pwd):/backup alpine \
  tar czf /backup/yaimbo-certs-$(date +%Y%m%d).tar.gz -C /certs .

# Restart
docker compose start
```

### Restore Procedure

```bash
# Stop the container
docker compose down

# Restore Redis data
docker run --rm -v yaimbo_data:/data -v $(pwd):/backup alpine \
  sh -c "rm -rf /data/* && tar xzf /backup/yaimbo-data-YYYYMMDD.tar.gz -C /data"

# Restore certificates
docker run --rm -v yaimbo_certs:/certs -v $(pwd):/backup alpine \
  sh -c "rm -rf /certs/* && tar xzf /backup/yaimbo-certs-YYYYMMDD.tar.gz -C /certs"

# Start
docker compose up -d
```

### Automated Backups

Add to crontab for daily backups:

```bash
0 2 * * * cd /path/to/yaimbo && ./backup.sh >> /var/log/yaimbo-backup.log 2>&1
```

## Upgrading

### Standard Upgrade

```bash
# Pull latest images
docker compose pull

# Restart with new images
docker compose up -d
```

### Before Upgrading

1. **Check the changelog**: https://github.com/rob-linton/yaimbo-release/releases
2. **Back up your data** (see [Backup & Recovery](#backup--recovery))
3. **Review breaking changes** in release notes

### Rollback Procedure

If an upgrade causes issues:

```bash
# Stop current version
docker compose down

# Pull specific version
docker compose pull yaimbo/all-in-one:1.0.0  # Replace with previous version

# Or edit docker-compose.yml to pin version:
# image: yaimbo/all-in-one:1.0.0

# Restore backup if needed
# (see Restore Procedure above)

# Start previous version
docker compose up -d
```

## Security Hardening

### Password Security

```bash
# Generate a strong Redis password
openssl rand -base64 24

# Example output: K8x2mN9pQ4rS7vW1yZ3aB6cD
```

### Network Security

**Firewall Rules (UFW example):**

```bash
# Allow only HTTP/HTTPS
sudo ufw allow 80/tcp
sudo ufw allow 443/tcp

# Block direct Redis access from outside
sudo ufw deny 6379/tcp
```

**Never expose these ports externally:**
- 6379 (Redis)
- 8888 (Admin API - access via proxy at `/_admin/`)
- 8001, 8002 (Test backends)

### Running Behind a Load Balancer

If running behind HAProxy, nginx, or a cloud load balancer:

1. Configure health checks to hit `/health` on port 80
2. Preserve client IP via `X-Forwarded-For` header
3. Terminate TLS at the load balancer or pass through to Yaimbo

### Recommended Production Setup

```
Internet → Cloudflare → Load Balancer → Yaimbo
                              ↓
                        Health checks
```

## Monitoring & Health Checks

### Health Check Endpoints

| Endpoint | Port | Description |
|----------|------|-------------|
| `/health` | 80 | Proxy health (returns 200 if healthy) |
| `/api/status` | 8888 | Admin API status with Redis connectivity |

### Container Health Check

```bash
# Check all services are healthy
docker exec yaimbo /app/healthz

# Expected output:
# Redis: OK
# fh-admin: OK
# fh-client: OK
# backend-1: OK
# backend-2: OK
```

### Viewing Logs

```bash
# All logs
docker logs yaimbo

# Follow logs in real-time
docker logs -f yaimbo

# Last 100 lines
docker logs --tail 100 yaimbo

# Filter by service (s6-overlay logs include service name)
docker logs yaimbo 2>&1 | grep fh-client
```

### Log Levels

Set `RUST_LOG` in your `.env` file:

| Level | Description |
|-------|-------------|
| `error` | Only errors |
| `warn` | Errors and warnings |
| `info` | Normal operation (default) |
| `debug` | Detailed debugging |
| `trace` | Very verbose (performance impact) |

## Common Operations

### Restart Services

```bash
# Restart entire container
docker compose restart

# Restart with fresh state (keeps data)
docker compose down && docker compose up -d
```

### Check Service Status

```bash
# Container status
docker compose ps

# Resource usage
docker stats yaimbo
```

### Access Container Shell

```bash
# Interactive shell
docker exec -it yaimbo /bin/bash

# Check Redis directly
docker exec -it yaimbo redis-cli -a $REDIS_PASSWORD
```

### View Real-Time Metrics

Access the admin dashboard at `/_admin/` to view:
- Request rates and latency
- Active connections
- WAF blocks and scores
- Per-tenant metrics

## Ports

| Port | Protocol | Description |
|------|----------|-------------|
| 80 | HTTP | Proxy traffic + admin dashboard |
| 443 | HTTPS | Secure proxy traffic |

## Architecture

```
                    ┌─────────────────────────────────────┐
                    │         Yaimbo All-in-One           │
Internet ──────────►│                                     │
                    │  ┌─────────────┐  ┌─────────────┐   │
              :80 ──┼──► Yaimbo      │  │   Admin     │   │
             :443   │  │ Proxy       ├──► Dashboard   │   │
                    │  └──────┬──────┘  └─────────────┘   │
                    │         │                           │
                    │         ▼                           │
                    │  ┌─────────────┐  ┌─────────────┐   │
                    │  │   Redis     │  │  Backends   │   │
                    │  │  (config)   │  │  (test)     │   │
                    │  └─────────────┘  └─────────────┘   │
                    └─────────────────────────────────────┘
```

## Documentation

- [API Reference](docs/API.md) - REST API documentation
- [Redis Schema](docs/REDIS.md) - Data model reference
- [Configuration Guide](docs/CONFIGURATION.md) - Advanced configuration
- [Troubleshooting](docs/TROUBLESHOOTING.md) - Common issues and solutions

## Security Features

- **OWASP CRS**: Core Rule Set for web application protection
- **Bot Protection**: Signature-based bot detection and blocking
- **DoS Protection**: Rate limiting and automatic IP blocking
- **IP Whitelist/Blocklist**: Per-tenant access control
- **TLS Management**: Automatic certificate provisioning via ACME

## Support

- **Issues**: https://github.com/rob-linton/yaimbo-release/issues
- **Documentation**: https://yaimbo.example.com/docs

## License

MIT License - see LICENSE file for details.
