<p align="center">
  <img src="assets/logo/yaimbo-logo-dark.svg" alt="Yaimbo" width="120" height="120">
</p>

# Yaimbo

A high-performance, multi-tenant Web Application Firewall (WAF) and reverse proxy with a modern admin dashboard.

## Quick Start

Get Yaimbo running in 3 commands:

```bash
# 1. Clone this repository
git clone https://github.com/rob-linton/yaimbo-release.git
cd yaimbo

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

## What's Included

The all-in-one container includes:

| Service | Description |
|---------|-------------|
| **Yaimbo Proxy** | High-performance Rust reverse proxy with WAF |
| **Admin Dashboard** | Flutter web UI for configuration |
| **Redis** | Configuration and metrics store |
| **Test Backends** | Two Go backends for testing load balancing |

## Deployment Options

### Option 1: All-in-One Container (Recommended)

Single container with all services. Best for:
- Getting started quickly
- Small to medium deployments
- Development and testing

```bash
docker compose up -d
```

### Option 2: Multi-Container Setup

Separate containers for each service. Best for:
- Production deployments
- Horizontal scaling
- Custom infrastructure

```bash
docker compose -f docker-compose.multi.yml up -d
```

## Configuration

### Environment Variables

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `REDIS_PASSWORD` | Yes | - | Redis authentication password |
| `RUST_LOG` | No | `info` | Log level (trace, debug, info, warn, error) |

### Volumes

| Volume | Path | Description |
|--------|------|-------------|
| `data` | `/data` | Redis persistence |
| `certs` | `/certs` | TLS certificates |

## First-Time Setup

1. Open http://localhost in your browser
2. Complete the setup wizard:
   - Set super-admin password (12+ characters)
   - Create default tenant
   - Configure DNS settings (optional)
3. Access the admin dashboard

## Accessing the Dashboard

- **Local**: http://localhost/_admin/
- **Via domain**: https://yourdomain.com/_admin/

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

## Health Check

```bash
# Check if all services are healthy
docker exec yaimbo /app/healthz

# View logs
docker logs yaimbo
```

## Upgrading

```bash
docker compose pull
docker compose up -d
```

## Support

- **Issues**: https://github.com/rob-linton/yaimbo-release/issues
- **Documentation**: https://yaimbo.example.com/docs

## License

MIT License - see LICENSE file for details.
