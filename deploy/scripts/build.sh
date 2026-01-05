#!/bin/bash
# FrontHouse / Yaimbo Build Script
# Supports local builds and Docker multi-arch builds with optional push
#
# Examples:
#   ./build.sh                          # Build Docker for arm64 (default)
#   ./build.sh --platform=amd64         # Build Docker for amd64
#   ./build.sh --platform=all --push    # Build multi-arch and push
#   ./build.sh --local                  # Build native binaries
#   ./build.sh --all-in-one             # Build all-in-one container
#   ./build.sh --all-in-one --push      # Build and push all-in-one

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPLOY_DIR="$(dirname "$SCRIPT_DIR")"
PROJECT_ROOT="$(dirname "$DEPLOY_DIR")"
DIST_DIR="$DEPLOY_DIR/dist"

# Defaults
MODE="docker"
PLATFORM="arm64"
PUSH=false
REGISTRY="yaimbo"
ALL_IN_ONE=false

usage() {
    echo "Usage: $0 [OPTIONS]"
    echo ""
    echo "Options:"
    echo "  --local              Build native binaries for local dev"
    echo "  --docker             Build individual Docker images (default)"
    echo "  --all-in-one         Build all-in-one container with all services"
    echo "  --platform=ARCH      Target platform: arm64 (default), amd64, or all"
    echo "  --push               Push images to Docker Hub"
    echo "  --registry=NAME      Docker Hub org/user (default: yaimbo)"
    echo "  -h, --help           Show this help"
    echo ""
    echo "Examples:"
    echo "  $0                                # Build Docker for arm64 (default)"
    echo "  $0 --platform=amd64               # Build Docker for amd64"
    echo "  $0 --platform=all --push          # Build multi-arch and push"
    echo "  $0 --local                        # Build native binaries"
    echo "  $0 --all-in-one                   # Build all-in-one container"
    echo "  $0 --all-in-one --platform=all --push  # Build and push multi-arch all-in-one"
}

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --local) MODE="local"; shift ;;
        --docker) MODE="docker"; shift ;;
        --all-in-one) ALL_IN_ONE=true; MODE="docker"; shift ;;
        --platform=*) PLATFORM="${1#*=}"; shift ;;
        --push) PUSH=true; shift ;;
        --registry=*) REGISTRY="${1#*=}"; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $1"; usage; exit 1 ;;
    esac
done

echo "========================================"
echo "Yaimbo Build"
echo "========================================"
echo "Mode: $MODE"
$ALL_IN_ONE && echo "Target: all-in-one container"
[[ -n "$PLATFORM" ]] && echo "Platform: $PLATFORM"
$PUSH && echo "Push: enabled"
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

    if $ALL_IN_ONE; then
        # Build all-in-one container
        echo "Building all-in-one container..."
        $BUILD_CMD $PLATFORM_FLAG \
            -f deploy/docker/all-in-one/Dockerfile \
            -t ${REGISTRY}/all-in-one:latest \
            .

        echo ""
        echo "All-in-one container build complete!"
        $PUSH && echo "Image pushed to Docker Hub: ${REGISTRY}/all-in-one:latest"
    else
        # Build individual containers
        echo "Building fh-client..."
        $BUILD_CMD $PLATFORM_FLAG \
            -f deploy/docker/fh-client/Dockerfile \
            -t ${REGISTRY}/proxy:latest \
            .

        echo ""
        echo "Building fh-admin..."
        $BUILD_CMD $PLATFORM_FLAG \
            -f deploy/docker/fh-admin/Dockerfile \
            -t ${REGISTRY}/admin:latest \
            .

        echo ""
        echo "Building backend-go..."
        $BUILD_CMD $PLATFORM_FLAG \
            -f deploy/docker/backend-go/Dockerfile \
            -t ${REGISTRY}/backend:latest \
            .

        echo ""
        echo "Docker build complete!"
        $PUSH && echo "Images pushed to Docker Hub: ${REGISTRY}/*"
    fi
fi

echo ""
echo "========================================"
echo "Done!"
echo "========================================"
