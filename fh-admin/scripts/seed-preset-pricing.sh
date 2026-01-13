#!/bin/bash
# seed-preset-pricing.sh
# Add/update quota presets with pricing for agency billing
#
# This script updates existing preset definitions to include pricing fields.
# It can safely be run multiple times - it will overwrite existing presets.
#
# Usage: ./seed-preset-pricing.sh [redis-url]
#   redis-url: Optional Redis URL (default: redis://127.0.0.1:6379)

set -e

REDIS_URL="${1:-redis://127.0.0.1:6379}"

# Parse Redis URL for redis-cli
if [[ "$REDIS_URL" =~ redis://([^:]+):([0-9]+) ]]; then
    REDIS_HOST="${BASH_REMATCH[1]}"
    REDIS_PORT="${BASH_REMATCH[2]}"
elif [[ "$REDIS_URL" =~ redis://([^:]+) ]]; then
    REDIS_HOST="${BASH_REMATCH[1]}"
    REDIS_PORT="6379"
else
    REDIS_HOST="127.0.0.1"
    REDIS_PORT="6379"
fi

echo "Seeding quota presets with pricing to Redis at $REDIS_HOST:$REDIS_PORT..."

# Level 1: Starter (Free tier)
redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" HSET fh:quota:presets 1 \
    '{"name":"Starter","max_domains":1,"max_rps":100,"max_bandwidth":10737418240,"price_monthly":0,"price_yearly":0}'

# Level 2: Growth ($25/mo, $250/yr)
redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" HSET fh:quota:presets 2 \
    '{"name":"Growth","max_domains":5,"max_rps":500,"max_bandwidth":107374182400,"price_monthly":2500,"price_yearly":25000}'

# Level 3: Business ($75/mo, $750/yr)
redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" HSET fh:quota:presets 3 \
    '{"name":"Business","max_domains":25,"max_rps":2000,"max_bandwidth":536870912000,"price_monthly":7500,"price_yearly":75000}'

# Level 4: Unlimited ($150/mo, $1500/yr)
redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" HSET fh:quota:presets 4 \
    '{"name":"Unlimited","max_domains":0,"max_rps":0,"max_bandwidth":0,"price_monthly":15000,"price_yearly":150000}'

echo ""
echo "Quota presets seeded successfully!"
echo ""
echo "Presets configured:"
echo "  L1 Starter:   1 domain,   100 RPS,  10 GB - Free"
echo "  L2 Growth:    5 domains,  500 RPS, 100 GB - \$25/mo or \$250/yr"
echo "  L3 Business: 25 domains, 2000 RPS, 500 GB - \$75/mo or \$750/yr"
echo "  L4 Unlimited: Unlimited                   - \$150/mo or \$1500/yr"
echo ""
echo "Note: Prices are stored in cents (e.g., 2500 = \$25.00)"
