# Deployment & Release Guide

This guide is for **developers** releasing new versions to Docker Hub. For end-user installation instructions, see [yaimbo-install/README.md](yaimbo-install/README.md).

## Creating a Release

### Step 1: Update Version Files

```bash
# Run the release script to update all version files and create a git tag
./deploy/scripts/release.sh 1.2.3

# Push the commit and tag
git push origin main --tags
```

### Step 2: Build and Push Docker Images

```bash
# Build all images (multi-arch) and push to Docker Hub
./deploy/scripts/build.sh --platform=all --push
```

This builds and pushes all 4 images with `:latest` and `:X.Y.Z` tags.

### Step 3: Create GitHub Release (Optional)

Create a release manually at https://github.com/rob-linton/yaimbo-release/releases with the auto-generated changelog.

## What the Release Script Does

`deploy/scripts/release.sh X.Y.Z` performs these steps:

1. Validates semver format (X.Y.Z)
2. Updates version in 4 files:
   - `VERSION` (source of truth)
   - `fh-client/Cargo.toml`
   - `fh-admin/pubspec.yaml`
   - `fh-admin/lib/version.dart` (auto-generated)
3. Runs `cargo check` to update `Cargo.lock`
4. Creates commit: "Release vX.Y.Z"
5. Creates annotated git tag: `vX.Y.Z`

## Build Script Options

| Option | Description |
|--------|-------------|
| `--docker` | Build individual images (default) |
| `--all-in-one` | Build single all-in-one container |
| `--local` | Build native binaries to `deploy/dist/` |
| `--platform=arm64` | ARM64 only (default) |
| `--platform=amd64` | x86_64 only |
| `--platform=all` | Multi-arch (requires `--push`) |
| `--push` | Push to Docker Hub |
| `--registry=NAME` | Custom registry (default: `yaimbo`) |
| `--version=X.Y.Z` | Override version (default: reads `VERSION` file) |

### Build Examples

```bash
# Build all images and push (multi-arch)
./deploy/scripts/build.sh --platform=all --push

# Build only all-in-one
./deploy/scripts/build.sh --all-in-one --platform=all --push

# Build with specific version
./deploy/scripts/build.sh --version=1.2.3 --platform=all --push

# Build for local testing (single arch, no push)
./deploy/scripts/build.sh --platform=arm64
```

## Images Published

| Image | Description |
|-------|-------------|
| `yaimbo/all-in-one` | Complete system (Redis + proxy + admin + backends) |
| `yaimbo/proxy` | Rust reverse proxy only |
| `yaimbo/admin` | Flutter dashboard + Dart backend |
| `yaimbo/backend` | Go test backend |

## Prerequisites

Before your first release:

1. **Docker Hub access** - Push access to `yaimbo/` namespace
2. **Docker buildx** - For multi-arch builds
3. **Git push access** to main branch

### Setting Up Docker Buildx

```bash
# Create a new builder for multi-arch
docker buildx create --name yaimbo-builder --use
docker buildx inspect --bootstrap
```

## Troubleshooting

### Multi-arch build fails

```bash
# Ensure buildx is set up correctly
docker buildx create --name yaimbo-builder --use
docker buildx inspect --bootstrap

# Check available platforms
docker buildx ls
```

### Docker Hub authentication failed

```bash
# Login to Docker Hub
docker login
```

### Build takes too long

The multi-arch build compiles Rust for both amd64 and arm64, which takes ~30-45 minutes. For faster iteration:

```bash
# Build single arch for testing
./deploy/scripts/build.sh --platform=arm64

# Only build multi-arch when ready to release
./deploy/scripts/build.sh --platform=all --push
```

## CI/CD (Disabled)

The GitHub Actions workflow (`.github/workflows/release.yml`) is currently disabled due to long build times (~1 hour). It can be triggered manually from the Actions tab if needed, or re-enabled by uncommenting the tag trigger.

## File Reference

| File | Purpose |
|------|---------|
| `VERSION` | Single source of truth for version |
| `deploy/scripts/release.sh` | Version bump and git tag automation |
| `deploy/scripts/build.sh` | Docker build orchestration |
| `.github/workflows/release.yml` | CI/CD pipeline (disabled) |
