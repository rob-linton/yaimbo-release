#!/bin/bash
# Generate fh-client.config for all-in-one container

CONFIG_FILE="/app/fh-client.config"

# Build Redis connection string
if [ -n "$REDIS_PASSWORD" ]; then
    REDIS_URL="redis://:${REDIS_PASSWORD}@127.0.0.1:6379"
else
    REDIS_URL="redis://127.0.0.1:6379"
fi

# Generate config file
cat > "$CONFIG_FILE" << EOF
[server]
listen_address = "0.0.0.0:8080"
http_address = "0.0.0.0:80"
https_address = "0.0.0.0:443"

[redis]
connection_string = "${REDIS_URL}"
routes_enabled = true
routes_channel = "fh:routes:updates"

[tenant]
id = "default"

[loadbalancer]
dead_upstream_cooldown = 30
failures_until_dead = 3
health_check_timeout = 5
default_health_check_interval = 10
max_retries = 1
max_body_size = 10485760

[admin]
url = "http://127.0.0.1:8888"

# Default routes for test backends
[[routes]]
host = "*"
path_prefix = "/"
upstreams = [
    { url = "http://127.0.0.1:8081", weight = 1 },
    { url = "http://127.0.0.1:8082", weight = 1 },
]
priority = 0
health_check_path = "/health"
health_check_interval = 10
EOF

echo "Generated $CONFIG_FILE"
