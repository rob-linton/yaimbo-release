# Yaimbo All-in-One Container
# Multi-stage build for 5 services: Redis, fh-admin, fh-client, backend-1, backend-2
# Uses s6-overlay for process management

ARG VERSION=dev
ARG TARGETARCH

# =============================================================================
# Stage 1: Build fh-client (Rust)
# =============================================================================
FROM rust:1.85-bookworm AS rust-builder

WORKDIR /build
COPY fh-client/ .

RUN cargo build --release && \
    strip target/release/fh-client

# =============================================================================
# Stage 2: Build fh-admin (Flutter web + Dart server)
# =============================================================================
FROM dart:stable AS dart-builder

# Install Flutter
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl git unzip xz-utils \
    && rm -rf /var/lib/apt/lists/*

ENV FLUTTER_VERSION=3.38.5
RUN git clone --depth 1 --branch ${FLUTTER_VERSION} https://github.com/flutter/flutter.git /flutter
ENV PATH="/flutter/bin:${PATH}"
RUN flutter precache --web && flutter config --no-analytics

WORKDIR /build
COPY fh-admin/ .

# Build Flutter web (served from /_admin/ path)
RUN flutter pub get && flutter build web --release --base-href=/_admin/

# Build Dart server binary
RUN dart build cli --target=bin/server.dart -o /build/output && \
    cp /build/output/bundle/bin/server /build/fh-admin-server && \
    (cp -r /build/output/bundle/lib /build/server-libs 2>/dev/null || mkdir -p /build/server-libs)

# Build CRS seeder binary (for pre-populating WAF rules during build)
RUN dart build cli --target=bin/seed_crs.dart -o /build/output-seed && \
    cp /build/output-seed/bundle/bin/seed_crs /build/seed-crs && \
    (cp -r /build/output-seed/bundle/lib /build/seed-crs-libs 2>/dev/null || mkdir -p /build/seed-crs-libs)

# =============================================================================
# Stage 3: Build backend-go (Go)
# =============================================================================
FROM golang:1.22-bookworm AS go-builder

WORKDIR /build
COPY loadtest/backend-go/ .

RUN go mod download && \
    CGO_ENABLED=0 go build -ldflags="-s -w" -o backend-go .

# =============================================================================
# Stage 4: Runtime with s6-overlay
# =============================================================================
FROM debian:bookworm-slim

# s6-overlay version
ARG S6_OVERLAY_VERSION=3.1.6.2
ARG TARGETARCH

# Install runtime dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    redis-server \
    xz-utils \
    && rm -rf /var/lib/apt/lists/*

# Install s6-overlay (map Docker arch names to s6 arch names)
ADD https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/s6-overlay-noarch.tar.xz /tmp
RUN tar -C / -Jxpf /tmp/s6-overlay-noarch.tar.xz && rm /tmp/s6-overlay-noarch.tar.xz

# Map TARGETARCH to s6-overlay naming: arm64->aarch64, amd64->x86_64
RUN S6_ARCH=$(case ${TARGETARCH} in arm64) echo "aarch64";; amd64) echo "x86_64";; *) echo ${TARGETARCH};; esac) && \
    curl -fsSL https://github.com/just-containers/s6-overlay/releases/download/v${S6_OVERLAY_VERSION}/s6-overlay-${S6_ARCH}.tar.xz -o /tmp/s6-overlay-arch.tar.xz && \
    tar -C / -Jxpf /tmp/s6-overlay-arch.tar.xz && rm /tmp/s6-overlay-arch.tar.xz

# Create non-root user for services
RUN groupadd -r yaimbo && useradd -r -g yaimbo yaimbo

# Create directories
RUN mkdir -p /app /data /certs && \
    chown -R yaimbo:yaimbo /app /data /certs

WORKDIR /app

# Copy binaries from build stages
COPY --from=rust-builder /build/target/release/fh-client /app/fh-client
COPY --from=dart-builder /build/fh-admin-server /app/fh-admin-server
COPY --from=dart-builder /build/server-libs /app/server-libs
COPY --from=dart-builder /build/seed-crs /app/seed-crs
COPY --from=dart-builder /build/seed-crs-libs /app/seed-crs-libs
COPY --from=dart-builder /build/build/web /app/web
COPY --from=go-builder /build/backend-go /app/backend-go

# Make binaries executable
RUN chmod +x /app/fh-client /app/fh-admin-server /app/backend-go /app/seed-crs

# Copy s6 service definitions
COPY deploy/docker/all-in-one/etc/s6-overlay /etc/s6-overlay

# Copy scripts
COPY deploy/docker/all-in-one/scripts/healthz /app/healthz
COPY deploy/docker/all-in-one/scripts/generate-config.sh /app/generate-config.sh
RUN chmod +x /app/healthz /app/generate-config.sh

# =============================================================================
# Pre-seed CRS (OWASP WAF rules) during build
# This eliminates the need for users to download CRS after first run
# =============================================================================
ARG CRS_VERSION=v4.7.0
RUN echo "Pre-seeding CRS rules (version: ${CRS_VERSION})..." && \
    mkdir -p /data && \
    redis-server --daemonize yes --dir /data && \
    sleep 2 && \
    /app/seed-crs --version=${CRS_VERSION} --quiet && \
    redis-cli BGSAVE && \
    sleep 3 && \
    redis-cli SHUTDOWN SAVE && \
    echo "CRS pre-seed complete"

# Re-declare VERSION arg for this stage (ARGs don't persist across stages)
ARG VERSION=dev

# Environment variables
ENV S6_KEEP_ENV=1
ENV S6_BEHAVIOUR_IF_STAGE2_FAILS=2
ENV REDIS_PASSWORD=""
ENV RUST_LOG=info
ENV FH_VERSION=${VERSION}

# OCI standard labels
LABEL org.opencontainers.image.title="Yaimbo All-in-One" \
      org.opencontainers.image.description="Complete Yaimbo reverse proxy with admin dashboard, Redis, and test backends" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.source="https://github.com/rob-linton/yaimbo-release" \
      org.opencontainers.image.vendor="Yaimbo"

# Exposed ports
# 80/443: fh-client (HTTP/HTTPS proxy)
# 8080: fh-client health endpoint (internal)
# 8888: fh-admin server (internal, proxied via /_admin/)
# 8081/8082: test backends (internal)
# 6379: Redis (internal)
EXPOSE 80 443

# Volumes
VOLUME ["/data", "/certs"]

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=60s --retries=3 \
    CMD /app/healthz

# s6-overlay entrypoint
ENTRYPOINT ["/init"]
