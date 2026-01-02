# fh-admin Dockerfile
# Slim container that copies pre-built Dart server + Flutter web assets
# Build first: ./deploy/scripts/build-fh-admin-ubuntu.sh

FROM debian:bookworm-slim

# Install CA certificates for Redis TLS (if needed)
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    && rm -rf /var/lib/apt/lists/*

# Create non-root user
RUN groupadd -r fh && useradd -r -g fh fh

# Create directories
RUN mkdir -p /app/web && chown -R fh:fh /app

WORKDIR /app

# Copy pre-built server binary
COPY dist/fh-admin/server /app/server
RUN chmod +x /app/server

# Copy Flutter web build
COPY dist/fh-admin/web /app/web

# Switch to non-root user
USER fh

# Internal port only (not exposed externally)
# fh-client proxies /_admin/* requests here
EXPOSE 8888

# Health check
HEALTHCHECK --interval=10s --timeout=3s --start-period=10s --retries=3 \
    CMD curl -sf http://localhost:8888/api/health || exit 1

# Environment variables (Redis URL passed at runtime)
ENV PORT=8888

ENTRYPOINT ["/app/server"]
