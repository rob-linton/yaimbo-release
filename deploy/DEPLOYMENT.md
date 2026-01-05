# Deployment & Release Guide

This guide is for **developers** releasing new versions to Docker Hub. For end-user installation instructions, see [yaimbo-install/README.md](yaimbo-install/README.md).

## Creating a Release

```bash
# 1. Run the release script with new version
./deploy/scripts/release.sh 1.2.3

# 2. Push to trigger CI/CD
git push origin main --tags
```

That's it. CI/CD handles the rest automatically.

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

## CI/CD Pipeline

Triggered automatically when you push a `v*` tag.

### Job 1: Validate
- Extracts version from git tag
- Validates tag matches `VERSION` file
- Builds all-in-one image (linux/amd64)
- Runs smoke test (health checks all services)

### Job 2: Release (runs after validate passes)
- Builds 4 Docker images (multi-arch: amd64 + arm64)
- Pushes to Docker Hub with `:latest` and `:X.Y.Z` tags
- Creates GitHub Release with auto-generated changelog

### Images Published

| Image | Description |
|-------|-------------|
| `yaimbo/all-in-one` | Complete system (Redis + proxy + admin + backends) |
| `yaimbo/proxy` | Rust reverse proxy only |
| `yaimbo/admin` | Flutter dashboard + Dart backend |
| `yaimbo/backend` | Go test backend |

## Prerequisites

Before your first release:

1. **Docker Hub access** - Push access to `yaimbo/` namespace
2. **GitHub secrets** configured in repo settings:
   - `DOCKERHUB_USERNAME`
   - `DOCKERHUB_TOKEN`
3. **Git push access** to main branch

## Manual Build & Push

If CI/CD fails or you need to build manually:

```bash
# Build all images and push (multi-arch)
./deploy/scripts/build.sh --platform=all --push

# Build only all-in-one
./deploy/scripts/build.sh --all-in-one --platform=all --push

# Build with specific version
./deploy/scripts/build.sh --version=1.2.3 --platform=all --push
```

### Build Script Options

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

## Troubleshooting

### CI/CD build failed
Check GitHub Actions logs. Common issues:
- Rust compilation errors
- Flutter build failures
- Docker buildx issues

### Version mismatch error
The CI validates that the git tag matches the `VERSION` file. If you get this error:
```bash
# Fix by re-running release script
./deploy/scripts/release.sh X.Y.Z
git push origin main --tags --force
```

### Docker Hub authentication failed
1. Verify secrets are set in GitHub repo settings
2. Ensure Docker Hub token has write access
3. Check token hasn't expired

### Multi-arch build fails locally
```bash
# Ensure buildx is set up
docker buildx create --name yaimbo-builder --use
docker buildx inspect --bootstrap
```

## File Reference

| File | Purpose |
|------|---------|
| `VERSION` | Single source of truth for version |
| `deploy/scripts/release.sh` | Release automation script |
| `deploy/scripts/build.sh` | Build orchestration |
| `.github/workflows/release.yml` | CI/CD pipeline |
