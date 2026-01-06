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
# Build ALL 4 images (proxy, admin, backend, all-in-one) - multi-arch
./deploy/scripts/build.sh --all --platform=all --push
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

### Build Modes (mutually exclusive)

| Option | Images Built | Description |
|--------|--------------|-------------|
| `--all-in-one` | all-in-one | Build all-in-one container (default) |
| `--all` | proxy, admin, backend, all-in-one | Build ALL 4 images |
| `--docker` | proxy, admin, backend | Build individual images only |
| `--local` | (binaries) | Build native binaries to `deploy/dist/` |

### Platform & Push Options

| Option | Description |
|--------|-------------|
| `--platform=arm64` | ARM64 only (default) |
| `--platform=amd64` | x86_64 only |
| `--platform=all` | Multi-arch (requires `--push`) |
| `--push` | Push to Docker Hub |
| `--registry=NAME` | Custom registry (default: `yaimbo`) |
| `--version=X.Y.Z` | Override version (default: reads `VERSION` file) |

### Build Examples

```bash
# Build all-in-one for local testing (default)
./deploy/scripts/build.sh

# Build and push all-in-one (multi-arch)
./deploy/scripts/build.sh --platform=all --push

# Full release: Build and push ALL 4 images (multi-arch)
./deploy/scripts/build.sh --all --platform=all --push

# Build only individual images (proxy, admin, backend)
./deploy/scripts/build.sh --docker
./deploy/scripts/build.sh --docker --platform=all --push

# Build with specific version override
./deploy/scripts/build.sh --all --version=1.2.3 --platform=all --push
```

## Images Published

| Image | Build Mode | Description |
|-------|------------|-------------|
| `yaimbo/proxy` | `--all`, `--docker` | Rust reverse proxy only |
| `yaimbo/admin` | `--all`, `--docker` | Flutter dashboard + Dart backend |
| `yaimbo/backend` | `--all`, `--docker` | Go test backend |
| `yaimbo/all-in-one` | `--all`, `--all-in-one` | Complete system (Redis + proxy + admin + backends) |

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
