# fh-client Dockerfile
# Slim container that copies pre-built binary from deploy/dist/
# Build binary first: ./deploy/scripts/build-fh-client-ubuntu.sh

FROM debian:bookworm-slim

# Install CA certificates for HTTPS backends and ACME
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Create non-root user
RUN groupadd -r fh && useradd -r -g fh fh

# Create directories
RUN mkdir -p /app /certs && chown -R fh:fh /app /certs

WORKDIR /app

# Copy pre-built binary from dist/
COPY dist/fh-client /app/fh-client
RUN chmod +x /app/fh-client

# Copy default config (will be overridden by volume mount)
COPY fh-client.config /app/fh-client.config

# Switch to non-root user
USER fh

# Expose ports:
# 80   - HTTP (ACME challenges + redirect to HTTPS)
# 443  - HTTPS (TLS termination)
# 8080 - HTTP (health checks, internal)
EXPOSE 80 443 8080

# Health check on internal HTTP port
HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 \
    CMD curl -sf http://localhost:8080/health || exit 1

# Environment variables
ENV RUST_LOG=info

ENTRYPOINT ["/app/fh-client"]
