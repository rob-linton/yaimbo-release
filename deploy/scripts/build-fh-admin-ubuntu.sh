#!/bin/bash
# Build fh-admin (Flutter web + Dart server) on Ubuntu 24.04
# Requires: flutter, dart

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPLOY_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$DEPLOY_DIR")"
DIST_DIR="$DEPLOY_DIR/dist"
FH_ADMIN_DIR="$PROJECT_ROOT/fh-admin"

echo "Building fh-admin..."
echo "  Source: $FH_ADMIN_DIR"
echo "  Output: $DIST_DIR/fh-admin/"

# Check for flutter
if ! command -v flutter &> /dev/null; then
    echo "ERROR: flutter not found. Install Flutter SDK:"
    echo "  https://docs.flutter.dev/get-started/install/linux"
    exit 1
fi

# Check for dart
if ! command -v dart &> /dev/null; then
    echo "ERROR: dart not found. Should be included with Flutter."
    exit 1
fi

cd "$FH_ADMIN_DIR"

# Get dependencies
echo "Getting dependencies..."
flutter pub get

# Build Flutter web
echo "Building Flutter web..."
flutter build web --release

# Compile Dart server to native executable
echo "Compiling Dart server..."
dart compile exe bin/server.dart -o server

# Create output directory
mkdir -p "$DIST_DIR/fh-admin"

# Copy server binary
cp server "$DIST_DIR/fh-admin/server"

# Copy web assets
cp -r build/web "$DIST_DIR/fh-admin/web"

# Copy server directory (handlers, etc.)
cp -r server "$DIST_DIR/fh-admin/server_lib" 2>/dev/null || true

# Cleanup
rm -f server

echo "fh-admin built successfully!"
ls -la "$DIST_DIR/fh-admin/"
