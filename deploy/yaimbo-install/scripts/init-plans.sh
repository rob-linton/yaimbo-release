#!/bin/bash
#
# FrontHouse Plans Initialization Script
#
# This script initializes subscription plans and global config defaults
# for running FrontHouse (fh-client + fh-admin).
#
# Usage:
#   ./init-plans.sh [REDIS_URL]
#
# Arguments:
#   REDIS_URL - Optional Redis connection string (default: redis://127.0.0.1:6379)
#
# Example:
#   ./init-plans.sh                              # Uses localhost
#   ./init-plans.sh redis://redis.example.com:6379
#

set -e

REDIS_URL="${1:-redis://127.0.0.1:6379}"

# Parse Redis URL to extract host, port, and optional password
# Supports: redis://host:port, redis://:password@host:port, redis://host
REDIS_HOST="127.0.0.1"
REDIS_PORT="6379"
REDIS_AUTH=""

if [[ "$REDIS_URL" =~ redis://:([^@]+)@([^:]+):([0-9]+) ]]; then
    # redis://:password@host:port
    REDIS_AUTH="${BASH_REMATCH[1]}"
    REDIS_HOST="${BASH_REMATCH[2]}"
    REDIS_PORT="${BASH_REMATCH[3]}"
elif [[ "$REDIS_URL" =~ redis://:([^@]+)@([^:]+) ]]; then
    # redis://:password@host
    REDIS_AUTH="${BASH_REMATCH[1]}"
    REDIS_HOST="${BASH_REMATCH[2]}"
elif [[ "$REDIS_URL" =~ redis://([^:]+):([0-9]+) ]]; then
    # redis://host:port
    REDIS_HOST="${BASH_REMATCH[1]}"
    REDIS_PORT="${BASH_REMATCH[2]}"
elif [[ "$REDIS_URL" =~ redis://([^:]+) ]]; then
    # redis://host
    REDIS_HOST="${BASH_REMATCH[1]}"
fi

echo "=============================================="
echo "FrontHouse Redis Initialization"
echo "=============================================="
echo "Redis: $REDIS_HOST:$REDIS_PORT"
if [ -n "$REDIS_AUTH" ]; then
    echo "Auth: (password provided)"
fi
echo ""

# Helper function to run redis-cli commands
redis_cmd() {
    if [ -n "$REDIS_AUTH" ]; then
        redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" -a "$REDIS_AUTH" --no-auth-warning "$@"
    else
        redis-cli -h "$REDIS_HOST" -p "$REDIS_PORT" "$@"
    fi
}

# Check Redis connection
echo "Checking Redis connection..."
if ! redis_cmd PING > /dev/null 2>&1; then
    echo "ERROR: Cannot connect to Redis at $REDIS_HOST:$REDIS_PORT"
    exit 1
fi
echo "Connected to Redis."
echo ""

# Get current timestamp
NOW=$(date +%s)

# ============================================
# 1. SUBSCRIPTION PLANS
# ============================================
echo "Setting up subscription plans..."

# Check if plans already exist
EXISTING_PLANS=$(redis_cmd SCARD fh:plans)
if [ "$EXISTING_PLANS" -gt 0 ]; then
    echo "  Plans already exist ($EXISTING_PLANS plans). Skipping..."
else
    # Add plan IDs to set
    redis_cmd SADD fh:plans free starter pro business enterprise custom > /dev/null

    # Free Plan
    redis_cmd HSET fh:plan:free \
        name "Free" \
        description "Perfect for getting started and small projects" \
        quotas '{"max_routes":3,"max_domains":1,"max_rps":100,"max_apikeys":2,"max_bandwidth":10}' \
        price_monthly "0" \
        features '["Basic routing","SSL/TLS termination","Community support"]' \
        selectable "true" \
        display_order "1" \
        created_at "$NOW" \
        updated_at "$NOW" > /dev/null
    echo "  Created: Free"

    # Starter Plan
    redis_cmd HSET fh:plan:starter \
        name "Starter" \
        description "For small teams getting started with production workloads" \
        quotas '{"max_routes":10,"max_domains":3,"max_rps":500,"max_apikeys":5,"max_bandwidth":100}' \
        price_monthly "2900" \
        price_yearly "29000" \
        features '["Everything in Free","Priority routing","Email support","Basic analytics"]' \
        selectable "true" \
        display_order "2" \
        created_at "$NOW" \
        updated_at "$NOW" > /dev/null
    echo "  Created: Starter ($29/mo)"

    # Pro Plan
    redis_cmd HSET fh:plan:pro \
        name "Pro" \
        description "For growing teams and production workloads" \
        quotas '{"max_routes":50,"max_domains":15,"max_rps":2000,"max_apikeys":20,"max_bandwidth":500}' \
        price_monthly "9900" \
        price_yearly "99000" \
        features '["Everything in Starter","Advanced load balancing","Real-time metrics","Webhook notifications","Priority support"]' \
        selectable "true" \
        display_order "3" \
        badge "Popular" \
        created_at "$NOW" \
        updated_at "$NOW" > /dev/null
    echo "  Created: Pro ($99/mo) [Popular]"

    # Business Plan
    redis_cmd HSET fh:plan:business \
        name "Business" \
        description "For larger teams with advanced requirements" \
        quotas '{"max_routes":200,"max_domains":50,"max_rps":10000,"max_apikeys":100,"max_bandwidth":2000}' \
        price_monthly "29900" \
        price_yearly "299000" \
        features '["Everything in Pro","Custom health checks","Advanced analytics","Dedicated support","SLA guarantee"]' \
        selectable "true" \
        display_order "4" \
        created_at "$NOW" \
        updated_at "$NOW" > /dev/null
    echo "  Created: Business ($299/mo)"

    # Enterprise Plan
    redis_cmd HSET fh:plan:enterprise \
        name "Enterprise" \
        description "For large organizations with custom requirements" \
        quotas '{"max_routes":1000,"max_domains":200,"max_rps":100000,"max_apikeys":500,"max_bandwidth":0}' \
        price_monthly "-1" \
        features '["Everything in Business","Unlimited bandwidth","Custom integrations","Dedicated account manager","On-premise deployment option","Custom SLA"]' \
        selectable "true" \
        display_order "5" \
        created_at "$NOW" \
        updated_at "$NOW" > /dev/null
    echo "  Created: Enterprise (Custom pricing)"

    # Custom Plan (internal use, not selectable)
    redis_cmd HSET fh:plan:custom \
        name "Custom" \
        description "Custom quota configuration set by administrator" \
        quotas '{}' \
        price_monthly "-1" \
        features '[]' \
        selectable "false" \
        display_order "99" \
        created_at "$NOW" \
        updated_at "$NOW" > /dev/null
    echo "  Created: Custom (internal)"
fi
echo ""

# ============================================
# 2. GLOBAL CONFIG DEFAULTS
# ============================================
echo "Setting up global config defaults..."

# Check if config defaults already exist
EXISTING_CONFIG=$(redis_cmd HLEN fh:config:defaults)
if [ "$EXISTING_CONFIG" -gt 0 ]; then
    echo "  Config defaults already exist. Skipping..."
else
    redis_cmd HSET fh:config:defaults \
        dead_upstream_cooldown "30" \
        failures_until_dead "3" \
        health_check_timeout "5" \
        default_health_check_interval "10" \
        max_retries "1" \
        max_body_size "10485760" > /dev/null
    echo "  Set load balancer defaults:"
    echo "    - dead_upstream_cooldown: 30s"
    echo "    - failures_until_dead: 3"
    echo "    - health_check_timeout: 5s"
    echo "    - default_health_check_interval: 10s"
    echo "    - max_retries: 1"
    echo "    - max_body_size: 10MB"
fi
echo ""

# ============================================
# 3. DOS PROTECTION DEFAULTS
# ============================================
echo "Setting up DoS protection defaults..."

# Check if DoS defaults already exist
EXISTING_DOS=$(redis_cmd HLEN fh:config:dos:defaults)
if [ "$EXISTING_DOS" -gt 0 ]; then
    echo "  DoS defaults already exist. Skipping..."
else
    redis_cmd HSET fh:config:dos:defaults \
        enabled "true" \
        mode "block" \
        ip_burst_limit "100" \
        ip_sustained_limit "1000" \
        tenant_limit "10000" \
        adaptive_enabled "true" \
        slowloris_enabled "true" \
        slowloris_threshold "5" \
        ddos_detection_enabled "true" \
        auto_block_threshold "5" \
        auto_block_duration_secs "3600" > /dev/null
    echo "  Set DoS protection defaults:"
    echo "    - mode: block"
    echo "    - ip_burst_limit: 100 req/s"
    echo "    - ip_sustained_limit: 1000 req/min"
    echo "    - tenant_limit: 10000 req/s"
    echo "    - adaptive_enabled: true"
    echo "    - slowloris_enabled: true"
    echo "    - auto_block_threshold: 5 violations"
    echo "    - auto_block_duration: 3600s (1 hour)"
fi
echo ""

# ============================================
# 4. VERIFY SETUP
# ============================================
echo "Verifying setup..."
PLAN_COUNT=$(redis_cmd SCARD fh:plans)
CONFIG_COUNT=$(redis_cmd HLEN fh:config:defaults)
DOS_COUNT=$(redis_cmd HLEN fh:config:dos:defaults)

echo "  Plans: $PLAN_COUNT"
echo "  Config defaults: $CONFIG_COUNT fields"
echo "  DoS defaults: $DOS_COUNT fields"
echo ""

# ============================================
# SUMMARY
# ============================================
echo "=============================================="
echo "Initialization Complete!"
echo "=============================================="
echo ""
echo "Next steps:"
echo "  1. Start fh-admin with a super-admin password:"
echo "     dart run bin/server.dart --super-password=YOUR_SECURE_PASSWORD"
echo ""
echo "  2. Start fh-client pointed at Redis:"
echo "     RUST_LOG=info ./fh-client"
echo ""
echo "  3. Login to fh-admin as super-admin to create tenants"
echo ""
