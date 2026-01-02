#!/bin/bash
# Clear the dev Redis database (FLUSHALL)
# WARNING: This deletes ALL data in Redis

REDIS_URL="${1:-redis://127.0.0.1:6379}"

echo "Clearing Redis at: $REDIS_URL"
echo "WARNING: This will delete ALL data!"
echo ""

# Parse Redis URL for host/port/password
if [[ "$REDIS_URL" =~ redis://(:([^@]+)@)?([^:]+):([0-9]+) ]]; then
    REDIS_PASS="${BASH_REMATCH[2]}"
    REDIS_HOST="${BASH_REMATCH[3]}"
    REDIS_PORT="${BASH_REMATCH[4]}"
else
    REDIS_HOST="127.0.0.1"
    REDIS_PORT="6379"
    REDIS_PASS=""
fi

# Build redis-cli command
if [ -n "$REDIS_PASS" ]; then
    REDIS_CMD="redis-cli -h $REDIS_HOST -p $REDIS_PORT -a $REDIS_PASS"
else
    REDIS_CMD="redis-cli -h $REDIS_HOST -p $REDIS_PORT"
fi

# Check connection
if ! $REDIS_CMD PING >/dev/null 2>&1; then
    echo "Error: Cannot connect to Redis"
    exit 1
fi

# Show current key count
KEY_COUNT=$($REDIS_CMD DBSIZE 2>/dev/null | grep -oE '[0-9]+')
echo "Current keys: $KEY_COUNT"

# Flush
$REDIS_CMD FLUSHALL >/dev/null

echo "Redis cleared"
