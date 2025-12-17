#!/bin/bash
set -e

# Check if binary exists
if [ ! -f "target/release/fh-client" ]; then
    echo "Binary not found. Building first..."
    ./build.sh
fi

echo "Starting fh-client..."

# Set environment variables if needed
export RUST_LOG=${RUST_LOG:-info}

# Run the proxy
exec ./target/release/fh-client
