#!/bin/bash
# Build fh-client (Rust) on Ubuntu 24.04
# Requires: rustup, cargo

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPLOY_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$DEPLOY_DIR")"
DIST_DIR="$DEPLOY_DIR/dist"
FH_CLIENT_DIR="$PROJECT_ROOT/fh-client"

echo "Building fh-client..."
echo "  Source: $FH_CLIENT_DIR"
echo "  Output: $DIST_DIR/fh-client"

# Check for cargo
if ! command -v cargo &> /dev/null; then
    echo "ERROR: cargo not found. Install Rust via rustup:"
    echo "  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh"
    exit 1
fi

# Build release binary
cd "$FH_CLIENT_DIR"
cargo build --release

# Copy binary to dist
mkdir -p "$DIST_DIR"
cp "$FH_CLIENT_DIR/target/release/fh-client" "$DIST_DIR/fh-client"

echo "fh-client built successfully!"
ls -la "$DIST_DIR/fh-client"
