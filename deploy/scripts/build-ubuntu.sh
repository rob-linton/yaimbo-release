#!/bin/bash
# FrontHouse - Master Build Script for Ubuntu 24.04 LTS
# Builds all components and outputs to deploy/dist/

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPLOY_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$DEPLOY_DIR")"
DIST_DIR="$DEPLOY_DIR/dist"

echo "========================================"
echo "FrontHouse Build Script (Ubuntu 24.04)"
echo "========================================"
echo ""
echo "Project root: $PROJECT_ROOT"
echo "Output dir:   $DIST_DIR"
echo ""

# Create dist directory
mkdir -p "$DIST_DIR"

# Build components
echo "Building fh-client (Rust)..."
"$SCRIPT_DIR/build-fh-client-ubuntu.sh"
echo ""

echo "Building fh-admin (Flutter + Dart)..."
"$SCRIPT_DIR/build-fh-admin-ubuntu.sh"
echo ""

echo "Building backend-go (Go)..."
"$SCRIPT_DIR/build-backend-go-ubuntu.sh"
echo ""

echo "========================================"
echo "Build Complete!"
echo "========================================"
echo ""
echo "Output files:"
ls -la "$DIST_DIR"
echo ""
echo "Next steps:"
echo "  cd $DEPLOY_DIR"
echo "  docker compose build"
echo "  docker compose up"
