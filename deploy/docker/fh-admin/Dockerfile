# fh-admin Dockerfile (multi-stage build)
# Works on any host OS with Docker (macOS, Linux, etc.)

# Stage 1: Flutter web build
FROM debian:bookworm-slim AS flutter-builder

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
RUN flutter pub get && flutter build web --release

# Stage 2: Dart server compile
FROM dart:stable AS dart-builder

WORKDIR /build
COPY fh-admin/ .
RUN dart pub get && dart compile exe bin/server.dart -o server

# Stage 3: Runtime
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

# Copy server binary from dart builder
COPY --from=dart-builder /build/server /app/server

# Copy Flutter web build
COPY --from=flutter-builder /build/build/web /app/web

# Switch to non-root user
USER fh

# Internal port only (not exposed externally)
# fh-client proxies /_admin/* requests here
EXPOSE 8888

# Environment variables (Redis URL passed at runtime)
ENV PORT=8888

# Health check
HEALTHCHECK --interval=10s --timeout=3s --start-period=10s --retries=3 \
    CMD curl -sf http://localhost:8888/api/health || exit 1

ENTRYPOINT ["/app/server"]
