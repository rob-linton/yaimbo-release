# Yaimbo License Portal Docker Image
# Multi-stage build: Flutter web + Dart server

# =============================================================================
# Stage 1: Build Flutter web app
# =============================================================================
FROM debian:bookworm-slim AS flutter-build

# Install dependencies
RUN apt-get update && apt-get install -y \
    curl \
    git \
    unzip \
    xz-utils \
    && rm -rf /var/lib/apt/lists/*

# Install Flutter
ENV FLUTTER_HOME=/flutter
ENV PATH=$PATH:$FLUTTER_HOME/bin
RUN git clone --depth 1 --branch stable https://github.com/flutter/flutter.git $FLUTTER_HOME
RUN flutter doctor -v
RUN flutter precache --web

# Build args for Flutter
ARG API_URL=
ENV API_URL=$API_URL

# Copy Flutter web source
WORKDIR /build
COPY yaimbo-web/ /build

# Get dependencies and build
RUN flutter pub get
RUN flutter build web --release --base-href=/

# =============================================================================
# Stage 2: Build Dart server
# =============================================================================
FROM dart:stable AS dart-build

WORKDIR /build
COPY yaimbo-web/server /build

# Get dependencies
RUN dart pub get

# Compile server to native executable
RUN mkdir -p /app && dart compile exe bin/server.dart -o /app/server

# =============================================================================
# Stage 3: Runtime image
# =============================================================================
FROM debian:bookworm-slim

# Install runtime dependencies
RUN apt-get update && apt-get install -y \
    ca-certificates \
    curl \
    && rm -rf /var/lib/apt/lists/*

# Create non-root user
RUN groupadd -r yaimbo && useradd -r -g yaimbo yaimbo

# Create directories
RUN mkdir -p /app/web && chown -R yaimbo:yaimbo /app

# Copy built artifacts
COPY --from=dart-build /app/server /app/server
COPY --from=flutter-build /build/build/web /app/web

# Set permissions
RUN chown -R yaimbo:yaimbo /app && chmod +x /app/server

# Switch to non-root user
USER yaimbo
WORKDIR /app

# Environment
ENV WEB_ROOT=/app/web
ENV PORT=8080

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=5s --retries=3 \
    CMD curl -f http://localhost:${PORT}/health || exit 1

# Expose port
EXPOSE 8080

# Run server
CMD ["/app/server", "--port", "8080", "--host", "0.0.0.0"]
