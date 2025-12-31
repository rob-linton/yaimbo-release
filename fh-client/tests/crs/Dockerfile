# fh-client WAF proxy for CRS testing
FROM rust:1.82-slim-bookworm AS builder

WORKDIR /build

# Install build dependencies
RUN apt-get update && apt-get install -y \
    pkg-config \
    libssl-dev \
    && rm -rf /var/lib/apt/lists/*

# Copy source
COPY fh-client/Cargo.toml fh-client/Cargo.lock ./
COPY fh-client/src ./src
COPY fh-client/benches ./benches

# Build release binary
RUN cargo build --release

# Runtime image
FROM debian:bookworm-slim

WORKDIR /app

# Install runtime dependencies
RUN apt-get update && apt-get install -y \
    ca-certificates \
    curl \
    && rm -rf /var/lib/apt/lists/*

# Copy binary from builder
COPY --from=builder /build/target/release/fh-client /app/fh-client

# Default config location
COPY fh-client/tests/crs/fh-client.config /app/fh-client.config

EXPOSE 8080

CMD ["/app/fh-client"]
