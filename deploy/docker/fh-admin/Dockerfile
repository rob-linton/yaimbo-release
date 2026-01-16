# fh-admin Dockerfile (multi-stage build)
# Works on any host OS with Docker (macOS, Linux, etc.)

ARG VERSION=dev

# Stage 1: Flutter web build + Dart server compile
FROM debian:bookworm-slim AS builder

RUN apt-get update && apt-get install -y \
    curl \
    git \
    unzip \
    xz-utils \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /flutter
RUN git clone https://github.com/flutter/flutter.git -b stable --depth 1
ENV PATH="/flutter/flutter/bin:$PATH"
RUN flutter precache --web

WORKDIR /build
COPY fh-admin/ .
RUN flutter pub get && flutter build web --release --base-href=/_admin/
RUN dart build cli --target=bin/server.dart -o /build/output && \
    cp /build/output/bundle/bin/server /build/fh-admin-server && \
    (cp -r /build/output/bundle/lib /build/server-libs 2>/dev/null || mkdir -p /build/server-libs)

# Stage 2: Runtime
FROM debian:bookworm-slim

# Install CA certificates for Redis TLS (if needed) and curl for healthcheck
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    && rm -rf /var/lib/apt/lists/*

# Create non-root user
RUN groupadd -r fh && useradd -r -g fh fh

# Create directories
RUN mkdir -p /app/web && chown -R fh:fh /app

WORKDIR /app

# Copy server binary and Flutter web build from builder
COPY --from=builder /build/fh-admin-server /app/server
COPY --from=builder /build/server-libs /app/lib
COPY --from=builder /build/build/web /app/web

# Switch to non-root user
USER fh

# Re-declare VERSION arg for this stage
ARG VERSION=dev

# OCI standard labels
LABEL org.opencontainers.image.title="Yaimbo Admin" \
      org.opencontainers.image.description="Admin dashboard for managing Yaimbo reverse proxy" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.source="https://github.com/rob-linton/yaimbo-release" \
      org.opencontainers.image.vendor="Yaimbo"

# Internal port only (not exposed externally)
# fh-client proxies /_admin/* requests here
EXPOSE 8888

# Environment variables (Redis URL passed at runtime)
ENV PORT=8888
ENV FH_VERSION=${VERSION}

# Health check
HEALTHCHECK --interval=10s --timeout=3s --start-period=10s --retries=3 \
    CMD curl -sf http://localhost:8888/api/health || exit 1

ENTRYPOINT ["/app/server"]
