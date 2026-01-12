# backend-go Dockerfile (multi-stage build)
# Go test backend server for Yaimbo deployments
# Works on any host OS with Docker (macOS, Linux, etc.)

ARG VERSION=dev

# Stage 1: Build
FROM golang:1.22-bookworm AS builder

WORKDIR /build
COPY loadtest/backend-go/ .

RUN go mod download && \
    CGO_ENABLED=0 go build -ldflags="-s -w" -o backend-go .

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
COPY --from=builder /build/backend-go /app/backend-go

# Make binary executable
RUN chmod +x /app/backend-go

# Switch to non-root user
USER fh

# Re-declare VERSION arg for this stage
ARG VERSION=dev

# OCI standard labels
LABEL org.opencontainers.image.title="Yaimbo Backend" \
      org.opencontainers.image.description="Test backend server for Yaimbo deployments" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.source="https://github.com/rob-linton/yaimbo-release" \
      org.opencontainers.image.vendor="Yaimbo"

EXPOSE 8081

# Health check
HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 \
    CMD curl -sf http://localhost:8081/health || exit 1

ENTRYPOINT ["/app/backend-go"]
