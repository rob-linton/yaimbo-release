# fh-client Dockerfile (multi-stage build)
# Works on any host OS with Docker (macOS, Linux, etc.)

ARG VERSION=dev

# Stage 1: Build
FROM rust:1.85-slim-bookworm AS builder
WORKDIR /build
COPY fh-client/ .
RUN cargo build --release

# Stage 2: Runtime
FROM debian:bookworm-slim

# Install CA certificates for HTTPS backends and ACME, curl for healthcheck,
# and gettext-base for envsubst (env var expansion in config)
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    gettext-base \
    && rm -rf /var/lib/apt/lists/*

# Create non-root user
RUN groupadd -r fh && useradd -r -g fh fh

# Create directories
RUN mkdir -p /app /certs && chown -R fh:fh /app /certs

WORKDIR /app

# Copy binary from builder
COPY --from=builder /build/target/release/fh-client /app/fh-client

# Create config TEMPLATE - env vars will be substituted at runtime
RUN printf '%s\n' \
    '[server]' \
    'listen_address = "0.0.0.0:8080"' \
    'https_address = "0.0.0.0:443"' \
    'http_address = "0.0.0.0:80"' \
    '' \
    '[redis]' \
    'connection_string = "${REDIS_URL}"' \
    'routes_enabled = true' \
    '' \
    '[tenant]' \
    'id = "default"' \
    '' \
    '[admin]' \
    'url = "${FH_ADMIN_URL}"' \
    > /app/fh-client.config.template

# Create entrypoint script that substitutes env vars then starts fh-client
RUN printf '%s\n' \
    '#!/bin/sh' \
    'envsubst < /app/fh-client.config.template > /app/fh-client.config' \
    'exec /app/fh-client "$@"' \
    > /app/entrypoint.sh && chmod +x /app/entrypoint.sh

# Switch to non-root user
USER fh

# Re-declare VERSION arg for this stage
ARG VERSION=dev

# OCI standard labels
LABEL org.opencontainers.image.title="Yaimbo Proxy" \
      org.opencontainers.image.description="High-performance reverse proxy with load balancing and WAF" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.source="https://github.com/rob-linton/yaimbo-release" \
      org.opencontainers.image.vendor="Yaimbo"

# Expose ports:
# 80   - HTTP (ACME challenges + redirect to HTTPS)
# 443  - HTTPS (TLS termination)
# 8080 - HTTP (health checks, internal)
EXPOSE 80 443 8080

# Environment variables
ENV RUST_LOG=info

# Health check on internal HTTP port
HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 \
    CMD curl -sf http://localhost:8080/health || exit 1

ENTRYPOINT ["/app/entrypoint.sh"]
