<p align="center">
  <img src="../assets/logo/yaimbo-logo-dark.svg" alt="Yaimbo" width="80" height="80">
</p>

# Yaimbo Troubleshooting Guide

Common issues and solutions for Yaimbo deployments.

## Table of Contents

- [Container Won't Start](#container-wont-start)
- [Health Check Failing](#health-check-failing)
- [Connection Refused](#connection-refused)
- [WAF Blocking Legitimate Traffic](#waf-blocking-legitimate-traffic)
- [High Latency](#high-latency)
- [Redis Issues](#redis-issues)
- [TLS/Certificate Problems](#tlscertificate-problems)
- [Dashboard Access Issues](#dashboard-access-issues)

---

## Container Won't Start

### Symptom
Container exits immediately or keeps restarting.

### Check Logs
```bash
docker logs yaimbo
```

### Common Causes

**Missing REDIS_PASSWORD**
```
Error: REDIS_PASSWORD environment variable required
```
Solution: Set `REDIS_PASSWORD` in your `.env` file.

**Port Already in Use**
```
Error: bind: address already in use
```
Solution: Check what's using ports 80/443:
```bash
sudo lsof -i :80
sudo lsof -i :443
```

**Insufficient Memory**
```
SIGKILL: out of memory
```
Solution: Increase container memory limit to at least 1GB.

---

## Health Check Failing

### Symptom
Container shows "unhealthy" status.

### Diagnose
```bash
# Check internal health
docker exec yaimbo /app/healthz

# Check individual services
docker exec yaimbo redis-cli ping
docker exec yaimbo curl -s http://127.0.0.1:8888/api/status
docker exec yaimbo curl -s http://127.0.0.1:8001/health
```

### Common Causes

**Services Still Starting**
Wait 60 seconds for all services to initialize. The container has a 60-second start period.

**Redis Not Running**
```bash
docker exec yaimbo ps aux | grep redis
```
Check Redis logs for errors.

---

## Connection Refused

### Symptom
`curl: (7) Failed to connect to localhost port 80: Connection refused`

### Check
```bash
# Verify container is running
docker ps

# Check port bindings
docker port yaimbo

# Test from inside container
docker exec yaimbo curl -s http://127.0.0.1:80/health
```

### Solutions

**Container not running**
```bash
docker compose up -d
```

**Firewall blocking**
```bash
# Check iptables
sudo iptables -L -n

# Allow Docker
sudo ufw allow from 172.16.0.0/12
```

---

## WAF Blocking Legitimate Traffic

### Symptom
Valid requests returning 403 Forbidden.

### Diagnose
```bash
# Check recent blocks
curl http://localhost/_admin/api/tenants/default/crs/recent-blocks \
  -H "Authorization: Bearer $TOKEN"
```

### Solutions

**Add Path to Whitelist**
```bash
curl -X POST http://localhost/_admin/api/tenants/default/crs/whitelist \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"path": "/api/webhook"}'
```

**Exclude Specific Rule**
```bash
curl -X POST http://localhost/_admin/api/tenants/default/crs/exclusions \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"rule_id": "942100"}'
```

**Lower Paranoia Level**
Reduce from 2 to 1 if seeing many false positives.

**Apply Application Preset**
Use WordPress, Node.js, or other presets for common applications.

---

## High Latency

### Symptom
Requests taking longer than expected.

### Diagnose
```bash
# Check metrics
curl http://localhost/_admin/api/tenants/default/metrics/summary \
  -H "Authorization: Bearer $TOKEN"
```

### Common Causes

**Backend Slow**
Check upstream server health and response times.

**WAF Processing**
- Switch to `essential` performance tier
- Reduce paranoia level
- Exclude high-cost rules

**Redis Latency**
```bash
docker exec yaimbo redis-cli -a $REDIS_PASSWORD --latency
```

**Network Issues**
```bash
# Check backend connectivity
docker exec yaimbo curl -w "@-" -o /dev/null -s http://backend:8001/health <<'EOF'
time_connect: %{time_connect}
time_total: %{time_total}
EOF
```

---

## Redis Issues

### Symptom
Configuration changes not persisting or metrics not updating.

### Check Redis
```bash
# Test connectivity
docker exec yaimbo redis-cli -a $REDIS_PASSWORD ping

# Check memory
docker exec yaimbo redis-cli -a $REDIS_PASSWORD info memory

# Check persistence
docker exec yaimbo redis-cli -a $REDIS_PASSWORD info persistence
```

### Common Issues

**Authentication Failed**
Ensure `REDIS_PASSWORD` matches in all services.

**Out of Memory**
```bash
# Check used memory
docker exec yaimbo redis-cli -a $REDIS_PASSWORD info memory | grep used_memory_human
```
Increase container memory or reduce retention.

**Persistence Failing**
Check disk space:
```bash
docker exec yaimbo df -h /data
```

---

## TLS/Certificate Problems

### Symptom
HTTPS not working or certificate errors.

### Diagnose
```bash
# Check certificate status
curl http://localhost/_admin/api/domains/example.com/tls \
  -H "Authorization: Bearer $TOKEN"

# Test HTTPS
curl -vk https://localhost/
```

### Common Issues

**ACME Challenge Failing**
1. Ensure DNS points to your server
2. Port 80 must be accessible from internet
3. Check domain verification status

**Certificate Expired**
```bash
# Force renewal
curl -X POST http://localhost/_admin/api/domains/example.com/tls/renew \
  -H "Authorization: Bearer $TOKEN"
```

**Wrong Certificate**
Re-upload correct certificate matching the domain.

---

## Dashboard Access Issues

### Symptom
Cannot access `/_admin/` dashboard.

### Check
```bash
# Test admin endpoint directly
docker exec yaimbo curl -s http://127.0.0.1:8888/api/status

# Test via proxy
curl -s http://localhost/_admin/api/status
```

### Common Issues

**Route Not Configured**
Ensure the admin route exists for the /_admin/ path.

**Authentication Required**
Login via `/api/auth/login` first.

**CORS Issues (Development)**
Enable CORS if accessing from different origin:
```bash
--cors-origin=http://localhost:3000
```

---

## Logs and Debugging

### View All Logs
```bash
docker logs yaimbo -f
```

### Enable Debug Logging
```yaml
environment:
  - RUST_LOG=debug
```

### Service-Specific Logs
```bash
# s6 service logs are in container stdout
docker logs yaimbo 2>&1 | grep "fh-client"
docker logs yaimbo 2>&1 | grep "redis"
```

---

## Getting Help

If these solutions don't resolve your issue:

1. **Check GitHub Issues**: https://github.com/rob-linton/yaimbo-release/issues
2. **Collect Debug Info**:
   ```bash
   docker logs yaimbo > yaimbo.log 2>&1
   docker exec yaimbo /app/healthz > health.log 2>&1
   docker inspect yaimbo > inspect.json
   ```
3. **Open an Issue** with logs and environment details
