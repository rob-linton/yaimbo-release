#!/bin/bash
# Minimal CRS initialization using redis-cli directly
# For CI/CD testing - loads pre-configured test tenant and enables WAF

set -e

REDIS_HOST="${REDIS_HOST:-redis}"
REDIS_PORT="${REDIS_PORT:-6379}"

echo "[CRS Init] Waiting for Redis..."
for i in {1..30}; do
    if redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" ping 2>/dev/null | grep -q PONG; then
        echo "[CRS Init] Redis is ready"
        break
    fi
    sleep 1
done

# Helper function
redis() {
    redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" "$@"
}

echo "[CRS Init] Creating default tenant..."
# Create default tenant (matches fh-client.config)
redis SADD fh:tenants "default"
redis SET fh:tenant:default:enabled "true"
redis SET fh:tenant:default:status "active"

# Add localhost domain mapping
redis SET fh:domain:localhost "default"
redis SADD fh:tenant:default:domains "localhost"

# Create default route
redis HSET fh:tenant:default:routes "default" '{
  "host": "*",
  "path_prefix": "/",
  "upstreams": [{"url": "http://albedo:8888", "weight": 1}],
  "priority": 0,
  "enabled": true
}'

echo "[CRS Init] Configuring WAF/CRS for testing..."
# Enable CRS with blocking mode
redis SET fh:tenant:default:crs:enabled "true"
redis SET fh:tenant:default:crs:mode "block"
redis SET fh:tenant:default:crs:paranoia_level "1"
redis SET fh:tenant:default:crs:anomaly_threshold "5"
redis SET fh:tenant:default:crs:performance_tier "comprehensive"

# Enable all attack detection categories
redis SADD fh:tenant:default:crs:categories \
    "sqli" \
    "xss" \
    "rce" \
    "lfi" \
    "rfi" \
    "protocol" \
    "scanner" \
    "session" \
    "php" \
    "java" \
    "multipart"

# Download and load CRS rules from GitHub
echo "[CRS Init] Downloading OWASP CRS rules..."
CRS_VERSION="v4.7.0"
CRS_URL="https://github.com/coreruleset/coreruleset/archive/refs/tags/${CRS_VERSION}.tar.gz"

mkdir -p /tmp/crs
cd /tmp/crs
curl -sL "$CRS_URL" | tar xz --strip-components=1

echo "[CRS Init] Parsing and loading CRS rules..."

# Count rules to load
RULE_COUNT=0

# Process each .conf file in the rules directory
for rulefile in rules/*.conf; do
    [ -f "$rulefile" ] || continue

    # Extract category from filename (e.g., REQUEST-941-APPLICATION-ATTACK-XSS.conf -> xss)
    basename=$(basename "$rulefile" .conf)

    # Map to category ID (simplified mapping)
    case "$basename" in
        *SQLI*) category="sqli" ;;
        *XSS*) category="xss" ;;
        *RCE*|*COMMAND*) category="rce" ;;
        *LFI*) category="lfi" ;;
        *RFI*) category="rfi" ;;
        *PROTOCOL*) category="protocol" ;;
        *SCANNER*) category="scanner" ;;
        *SESSION*) category="session" ;;
        *PHP*) category="php" ;;
        *JAVA*) category="java" ;;
        *MULTIPART*) category="multipart" ;;
        *) category="other" ;;
    esac

    # Extract SecRule directives and load into Redis
    # This is a simplified parser - full parsing is done by fh-admin
    while IFS= read -r line; do
        # Look for SecRule lines with rule IDs
        if [[ "$line" =~ ^[[:space:]]*SecRule.*id:([0-9]+) ]]; then
            rule_id="${BASH_REMATCH[1]}"

            # Store rule (simplified - just the raw rule text for testing)
            redis HSET "fh:crs:rules:$category" "$rule_id" "$line" >/dev/null 2>&1
            ((RULE_COUNT++)) || true
        fi
    done < "$rulefile"
done

# Register categories
redis SADD fh:crs:categories sqli xss rce lfi rfi protocol scanner session php java multipart

# Set CRS status
redis HSET fh:crs:settings \
    version "$CRS_VERSION" \
    loaded_at "$(date +%s)" \
    rule_count "$RULE_COUNT"

redis SET fh:crs:status "ready"

echo "[CRS Init] Loaded $RULE_COUNT rules from OWASP CRS $CRS_VERSION"

# Final verification
echo "[CRS Init] Verifying configuration..."
echo "  - Tenants: $(redis SMEMBERS fh:tenants)"
echo "  - Domains: $(redis GET fh:domain:localhost)"
echo "  - CRS Status: $(redis GET fh:crs:status)"
echo "  - CRS Categories: $(redis SMEMBERS fh:tenant:default:crs:categories)"

echo "[CRS Init] Done!"
