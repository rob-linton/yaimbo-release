#!/bin/bash
# Release script for Yaimbo
# Usage: ./deploy/scripts/release.sh 1.2.3
#
# This script:
# 1. Validates semver format
# 2. Updates VERSION file
# 3. Updates fh-client/Cargo.toml version
# 4. Updates fh-admin/pubspec.yaml version
# 5. Updates fh-admin/lib/version.dart
# 6. Updates yaimbo-web/pubspec.yaml version
# 7. Updates yaimbo-web/server/VERSION file
# 8. Commits changes and creates annotated git tag
#
# After running, push with: git push origin main --tags

set -e

VERSION=$1
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$(dirname "$SCRIPT_DIR")")"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

print_error() {
    echo -e "${RED}ERROR: $1${NC}" >&2
}

print_success() {
    echo -e "${GREEN}$1${NC}"
}

print_warning() {
    echo -e "${YELLOW}$1${NC}"
}

# Show usage and current version if no argument provided
if [ -z "$VERSION" ]; then
    # Read current version from VERSION file
    if [ -f "$ROOT_DIR/VERSION" ]; then
        CURRENT_VERSION=$(cat "$ROOT_DIR/VERSION")
        echo "Current version: $CURRENT_VERSION"
        echo ""
    fi

    echo "Usage: $0 <version>"
    echo ""
    echo "Examples:"
    echo "  $0 1.0.0     # Release version 1.0.0"
    echo "  $0 1.2.3     # Release version 1.2.3"
    echo ""
    echo "The version must be in semver format: MAJOR.MINOR.PATCH"
    exit 1
fi

# Validate semver format (X.Y.Z)
if [[ ! $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    print_error "Version must be in semver format (e.g., 1.2.3)"
    print_error "Got: $VERSION"
    exit 1
fi

# Ensure we're in the repo root
cd "$ROOT_DIR"

# Check for uncommitted changes
if ! git diff --quiet HEAD 2>/dev/null; then
    print_error "You have uncommitted changes. Please commit or stash them first."
    exit 1
fi

# Check if tag already exists
if git rev-parse "v$VERSION" >/dev/null 2>&1; then
    print_error "Tag v$VERSION already exists"
    exit 1
fi

echo "Releasing version $VERSION..."
echo ""

# 1. Update VERSION file
echo "Updating VERSION file..."
echo "$VERSION" > VERSION
print_success "  Updated VERSION"

# 2. Update fh-client/Cargo.toml
echo "Updating fh-client/Cargo.toml..."
if [ -f "fh-client/Cargo.toml" ]; then
    # Use perl for cross-platform compatibility (macOS sed is different from GNU sed)
    perl -i -pe 's/^version = ".*"/version = "'"$VERSION"'"/' fh-client/Cargo.toml
    print_success "  Updated fh-client/Cargo.toml"
else
    print_warning "  fh-client/Cargo.toml not found, skipping"
fi

# 3. Update fh-admin/pubspec.yaml
echo "Updating fh-admin/pubspec.yaml..."
if [ -f "fh-admin/pubspec.yaml" ]; then
    # Replace version line (handles both "1.0.0" and "1.0.0+1" formats)
    perl -i -pe 's/^version: .*/version: '"$VERSION"'/' fh-admin/pubspec.yaml
    print_success "  Updated fh-admin/pubspec.yaml"
else
    print_warning "  fh-admin/pubspec.yaml not found, skipping"
fi

# 4. Update fh-admin/lib/version.dart
echo "Updating fh-admin/lib/version.dart..."
if [ -d "fh-admin/lib" ]; then
    cat > fh-admin/lib/version.dart << EOF
// Auto-generated version file. Do not edit manually.
// Updated by deploy/scripts/release.sh

const String appVersion = '$VERSION';
EOF
    print_success "  Updated fh-admin/lib/version.dart"
else
    print_warning "  fh-admin/lib directory not found, skipping"
fi

# 5. Update yaimbo-web/pubspec.yaml
echo "Updating yaimbo-web/pubspec.yaml..."
if [ -f "yaimbo-web/pubspec.yaml" ]; then
    perl -i -pe 's/^version: .*/version: '"$VERSION"'/' yaimbo-web/pubspec.yaml
    print_success "  Updated yaimbo-web/pubspec.yaml"
else
    print_warning "  yaimbo-web/pubspec.yaml not found, skipping"
fi

# 6. Update yaimbo-web/server/VERSION
echo "Updating yaimbo-web/server/VERSION..."
if [ -d "yaimbo-web/server" ]; then
    echo "$VERSION" > yaimbo-web/server/VERSION
    print_success "  Updated yaimbo-web/server/VERSION"
else
    print_warning "  yaimbo-web/server directory not found, skipping"
fi

# 7. Update Cargo.lock (run cargo check to update it)
echo "Updating Cargo.lock..."
if [ -f "fh-client/Cargo.toml" ]; then
    (cd fh-client && cargo check --quiet 2>/dev/null) || true
    print_success "  Updated Cargo.lock"
fi

echo ""
echo "Committing changes..."

# Stage all version files
git add VERSION
git add fh-client/Cargo.toml 2>/dev/null || true
git add fh-client/Cargo.lock 2>/dev/null || true
git add fh-admin/pubspec.yaml 2>/dev/null || true
git add fh-admin/lib/version.dart 2>/dev/null || true
git add yaimbo-web/pubspec.yaml 2>/dev/null || true
git add yaimbo-web/server/VERSION 2>/dev/null || true

# Commit
git commit -m "Release v$VERSION"

# Create annotated tag
git tag -a "v$VERSION" -m "Release v$VERSION"

echo ""
print_success "=========================================="
print_success "  Release v$VERSION prepared successfully!"
print_success "=========================================="
echo ""
echo "Next steps:"
echo "  1. Review the changes: git show HEAD"
echo "  2. Push: git push origin main --tags"
echo "  3. Build and push Docker images:"
echo "     ./deploy/scripts/build.sh --all --platform=all --push"
echo ""
echo "See deploy/DEPLOYMENT.md for full instructions."
