# Yaimbo Test Suite Docker Image
#
# Multi-stage build for cross-platform support (amd64/arm64)
#
# Build:
#   docker build -t yaimbo/test-suite .
#
# Run:
#   docker run -v $(pwd)/results:/results \
#     -e YAIMBO_ENDPOINT=https://your-proxy.example.com \
#     yaimbo/test-suite

# ============================================================================
# Stage 1: Build oha (Rust HTTP load tester)
# ============================================================================
FROM rust:1.80-slim-bookworm AS oha-builder

RUN apt-get update && apt-get install -y --no-install-recommends \
    pkg-config \
    libssl-dev \
    && rm -rf /var/lib/apt/lists/*

RUN cargo install oha --version 1.4.0 --locked

# ============================================================================
# Stage 2: Build websocat (Rust WebSocket client)
# ============================================================================
FROM rust:1.80-slim-bookworm AS websocat-builder

RUN apt-get update && apt-get install -y --no-install-recommends \
    pkg-config \
    libssl-dev \
    && rm -rf /var/lib/apt/lists/*

RUN cargo install websocat --version 1.13.0 --locked

# ============================================================================
# Stage 3: Build go-ftw (Go CRS test framework)
# ============================================================================
FROM golang:1.22-bookworm AS go-builder

RUN go install github.com/coreruleset/go-ftw@latest

# ============================================================================
# Stage 4: Runtime image
# ============================================================================
FROM debian:bookworm-slim

LABEL org.opencontainers.image.title="Yaimbo Test Suite"
LABEL org.opencontainers.image.description="Comprehensive test suite for Yaimbo reverse proxy"
LABEL org.opencontainers.image.vendor="Yaimbo"
LABEL org.opencontainers.image.source="https://github.com/rob-linton/yaimbo-release"

# Install runtime dependencies
RUN apt-get update && apt-get install -y --no-install-recommends \
    bash \
    ca-certificates \
    curl \
    git \
    jq \
    bc \
    procps \
    && rm -rf /var/lib/apt/lists/* \
    && update-ca-certificates

# Copy built binaries
COPY --from=oha-builder /usr/local/cargo/bin/oha /usr/local/bin/oha
COPY --from=websocat-builder /usr/local/cargo/bin/websocat /usr/local/bin/websocat
COPY --from=go-builder /go/bin/go-ftw /usr/local/bin/go-ftw

# Verify installations
RUN oha --version && websocat --version && go-ftw version

# Create non-root user
RUN useradd -m -s /bin/bash tester

# Copy test suite
COPY --chown=tester:tester . /yaimbo-test-suite

# Make scripts executable
RUN chmod +x /yaimbo-test-suite/*.sh \
    /yaimbo-test-suite/setup/*.sh \
    /yaimbo-test-suite/tests/*/*.sh \
    /yaimbo-test-suite/lib/*.sh \
    /yaimbo-test-suite/docker/*.sh

# Create results directory
RUN mkdir -p /results && chown tester:tester /results

# Switch to non-root user
USER tester
WORKDIR /yaimbo-test-suite

# Environment variables
ENV YAIMBO_ENDPOINT=""
ENV YAIMBO_HOST=""
ENV YAIMBO_TESTS="all"
ENV YAIMBO_QUICK="false"
ENV YAIMBO_SKIP_TLS="false"

# Results volume
VOLUME /results

# Entry point
ENTRYPOINT ["/yaimbo-test-suite/docker/entrypoint.sh"]
