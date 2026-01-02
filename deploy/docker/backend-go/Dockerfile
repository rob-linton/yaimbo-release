# backend-go Dockerfile (multi-stage build)
# Note: Named "backend-go" for docker-compose compatibility, but builds Dart
# Works on any host OS with Docker (macOS, Linux, etc.)

# Stage 1: Build
FROM dart:stable AS builder

WORKDIR /build
COPY fh-test-backend/ .
RUN dart pub get && dart compile exe bin/server.dart -o backend-server

# Stage 2: Runtime
FROM debian:bookworm-slim

# Install CA certificates for HTTPS and curl for healthcheck
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    && rm -rf /var/lib/apt/lists/*

# Create non-root user
RUN groupadd -r fh && useradd -r -g fh fh

WORKDIR /app

# Copy binary from builder
COPY --from=builder /build/backend-server /app/backend-server

# Switch to non-root user
USER fh

EXPOSE 8001

ENTRYPOINT ["/app/backend-server"]
