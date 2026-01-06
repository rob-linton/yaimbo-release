#!/bin/bash
# FrontHouse / Yaimbo Build Script
# Supports local builds and Docker multi-arch builds with optional push
#
# Examples:
#   ./build.sh                          # Build all-in-one for arm64 (default)
#   ./build.sh --platform=all --push    # Build and push all-in-one multi-arch
#   ./build.sh --all --platform=all --push  # Full release: all 4 images, multi-arch
#   ./build.sh --docker                 # Build individual images for arm64
#   ./build.sh --local                  # Build native binaries

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPLOY_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$DEPLOY_DIR")"
DIST_DIR="$DEPLOY_DIR/dist"

# Defaults
MODE="docker"
PLATFORM="arm64"
PUSH=false
NO_CACHE=false
REGISTRY="yaimbo"
ALL_IN_ONE=true   # Default to all-in-one build
BUILD_ALL=false
BUILD_PORTAL=false
VERSION=""

usage() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Build Modes (mutually exclusive):"
    echo "  --all-in-one         Build all-in-one container (default)"
    echo "  --docker             Build individual images: proxy, admin, backend"
    echo "  --all                Build ALL 4 images (proxy, admin, backend, all-in-one)"
    echo "  --portal             Build Yaimbo License Portal image"
    echo "  --local              Build native binaries for local dev"
    echo ""
    echo "Options:"
    echo "  --platform=ARCH      Target platform: arm64 (default), amd64, or all"
    echo "  --version=X.Y.Z      Version tag for images (default: from VERSION file)"
    echo "  --push               Push images to Docker Hub"
    echo "  --no-cache           Build without using Docker layer cache"
    echo "  --registry=NAME      Docker Hub org/user (default: yaimbo)"
    echo "  -h, --help           Show this help"
    echo ""
    echo "Examples:"
    echo "  $0                                     # Build all-in-one for arm64 (default)"
    echo "  $0 --all --platform=all --push        # Full release: all 4 images, multi-arch"
    echo "  $0 --platform=all --push              # Build and push all-in-one multi-arch"
    echo "  $0 --docker                           # Build individual images for arm64"
    echo "  $0 --docker --platform=all --push     # Build and push individual images"
    echo "  $0 --portal --platform=all --push     # Build and push portal image"
    echo "  $0 --local                            # Build native binaries"
}

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --local) MODE="local"; ALL_IN_ONE=false; shift ;;
        --docker) MODE="docker"; ALL_IN_ONE=false; shift ;;
        --all-in-one) ALL_IN_ONE=true; MODE="docker"; shift ;;
        --all) BUILD_ALL=true; ALL_IN_ONE=false; MODE="docker"; shift ;;
        --portal) BUILD_PORTAL=true; ALL_IN_ONE=false; MODE="docker"; shift ;;
        --platform=*) PLATFORM="${1#*=}"; shift ;;
        --version=*) VERSION="${1#*=}"; shift ;;
        --push) PUSH=true; shift ;;
        --no-cache) NO_CACHE=true; shift ;;
        --registry=*) REGISTRY="${1#*=}"; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $1"; usage; exit 1 ;;
    esac
done

# Read version from VERSION file if not specified
if [[ -z "$VERSION" ]]; then
    if [[ -f "$PROJECT_ROOT/VERSION" ]]; then
        VERSION=$(cat "$PROJECT_ROOT/VERSION" | tr -d '[:space:]')
    else
        VERSION="dev"
    fi
fi

echo "========================================"
echo "Yaimbo Build"
echo "========================================"
echo "Mode: $MODE"
echo "Version: $VERSION"
if $BUILD_ALL; then
    echo "Target: ALL images (proxy, admin, backend, all-in-one)"
elif $BUILD_PORTAL; then
    echo "Target: portal (license portal)"
elif $ALL_IN_ONE; then
    echo "Target: all-in-one container"
else
    echo "Target: individual images (proxy, admin, backend)"
fi
[[ -n "$PLATFORM" ]] && echo "Platform: $PLATFORM"
$PUSH && echo "Push: enabled"
$NO_CACHE && echo "No-cache: enabled"
echo ""

cd "$PROJECT_ROOT"

if [[ "$MODE" == "local" ]]; then
    # Local native build
    mkdir -p "$DIST_DIR"

    echo "Building fh-client (Rust)..."
    cd "$PROJECT_ROOT/fh-client"
    cargo build --release
    cp target/release/fh-client "$DIST_DIR/"

    echo ""
    echo "Building fh-admin (Flutter + Dart)..."
    cd "$PROJECT_ROOT/fh-admin"
    flutter pub get
    flutter build web --release
    dart compile exe bin/server.dart -o "$DIST_DIR/fh-admin-server"
    rm -rf "$DIST_DIR/fh-admin-web"
    cp -r build/web "$DIST_DIR/fh-admin-web"

    echo ""
    echo "Building backend-go (Go)..."
    cd "$PROJECT_ROOT/loadtest/backend-go"
    go build -o "$DIST_DIR/backend-go" .

    echo ""
    echo "Build complete! Output in: $DIST_DIR"
    ls -la "$DIST_DIR"

elif [[ "$MODE" == "docker" ]]; then
    # Docker build
    cd "$PROJECT_ROOT"

    # Determine platform flags
    PLATFORM_FLAG=""
    if [[ "$PLATFORM" == "all" ]]; then
        PLATFORM_FLAG="--platform=linux/amd64,linux/arm64"
    elif [[ "$PLATFORM" == "amd64" ]]; then
        PLATFORM_FLAG="--platform=linux/amd64"
    elif [[ "$PLATFORM" == "arm64" ]]; then
        PLATFORM_FLAG="--platform=linux/arm64"
    fi

    # For multi-arch or push, need buildx
    if [[ "$PLATFORM" == "all" ]] || $PUSH; then
        # Ensure buildx builder exists
        docker buildx inspect yaimbo-builder >/dev/null 2>&1 || \
            docker buildx create --name yaimbo-builder --use
        docker buildx use yaimbo-builder

        BUILD_CMD="docker buildx build"
        if $PUSH; then
            BUILD_CMD="$BUILD_CMD --push"
        else
            BUILD_CMD="$BUILD_CMD --load"
        fi
    else
        BUILD_CMD="docker build"
    fi

    # Build args for version
    BUILD_ARGS="--build-arg VERSION=$VERSION"
    $NO_CACHE && BUILD_ARGS="$BUILD_ARGS --no-cache"

    # Function to build individual images
    build_individual() {
        echo "Building fh-client..."
        $BUILD_CMD $PLATFORM_FLAG $BUILD_ARGS \
            -f deploy/docker/fh-client/Dockerfile \
            -t ${REGISTRY}/proxy:latest \
            -t ${REGISTRY}/proxy:${VERSION} \
            .

        echo ""
        echo "Building fh-admin..."
        $BUILD_CMD $PLATFORM_FLAG $BUILD_ARGS \
            -f deploy/docker/fh-admin/Dockerfile \
            -t ${REGISTRY}/admin:latest \
            -t ${REGISTRY}/admin:${VERSION} \
            .

        echo ""
        echo "Building backend-go..."
        $BUILD_CMD $PLATFORM_FLAG $BUILD_ARGS \
            -f deploy/docker/backend-go/Dockerfile \
            -t ${REGISTRY}/backend:latest \
            -t ${REGISTRY}/backend:${VERSION} \
            .
    }

    # Function to build all-in-one
    build_all_in_one() {
        echo "Building all-in-one container..."
        $BUILD_CMD $PLATFORM_FLAG $BUILD_ARGS \
            -f deploy/docker/all-in-one/Dockerfile \
            -t ${REGISTRY}/all-in-one:latest \
            -t ${REGISTRY}/all-in-one:${VERSION} \
            .
    }

    # Function to build license portal
    build_portal() {
        echo "Building Yaimbo License Portal..."
        $BUILD_CMD $PLATFORM_FLAG $BUILD_ARGS \
            -f deploy/docker/yaimbo-web/Dockerfile \
            -t ${REGISTRY}/portal:latest \
            -t ${REGISTRY}/portal:${VERSION} \
            .
    }

    if $BUILD_ALL; then
        # Build ALL images
        build_individual
        echo ""
        build_all_in_one
        echo ""
        echo "All 4 images built!"
        echo "Tagged: ${REGISTRY}/{proxy,admin,backend,all-in-one}:latest, :${VERSION}"
        $PUSH && echo "All images pushed to Docker Hub"
    elif $BUILD_PORTAL; then
        # Build portal only
        build_portal
        echo ""
        echo "Portal build complete!"
        echo "Tagged: ${REGISTRY}/portal:latest, ${REGISTRY}/portal:${VERSION}"
        $PUSH && echo "Image pushed to Docker Hub"
    elif $ALL_IN_ONE; then
        # Build only all-in-one
        build_all_in_one
        echo ""
        echo "All-in-one container build complete!"
        echo "Tagged: ${REGISTRY}/all-in-one:latest, ${REGISTRY}/all-in-one:${VERSION}"
        $PUSH && echo "Image pushed to Docker Hub"
    else
        # Build individual containers only
        build_individual
        echo ""
        echo "Individual images build complete!"
        echo "Tagged: ${REGISTRY}/{proxy,admin,backend}:latest, :${VERSION}"
        $PUSH && echo "Images pushed to Docker Hub"
    fi
fi

echo ""
echo "========================================"
echo "Done!"
echo "========================================"
