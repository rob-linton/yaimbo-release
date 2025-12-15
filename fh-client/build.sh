#!/bin/bash
set -e

echo "Building fh-client..."

# Build in release mode for production
cargo build --release

echo "Build complete!"
echo "Binary location: target/release/fh-client"

# Optionally copy to current directory
if [ "$1" == "--install" ]; then
    cp target/release/fh-client .
    echo "Binary copied to current directory"
fi
