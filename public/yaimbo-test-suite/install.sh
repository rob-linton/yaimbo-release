#!/usr/bin/env bash
#
# install.sh - Dependency installer for Yaimbo Test Suite
#
# Usage:
#   ./install.sh             # Install missing dependencies (default)
#   ./install.sh --check     # Check which dependencies are installed
#   ./install.sh --install   # Install missing dependencies
#   ./install.sh --help      # Show help
#
# Supports:
#   - macOS (ARM64 and AMD64) via Homebrew
#   - Ubuntu/Debian (AMD64) via apt + cargo

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/common.sh"

# ============================================================================
# Configuration
# ============================================================================

MODE="install"  # check, install (default: install)

# ============================================================================
# Argument Parsing
# ============================================================================

while [[ $# -gt 0 ]]; do
    case "$1" in
        --check|-c)
            MODE="check"
            shift
            ;;
        --install|-i)
            MODE="install"
            shift
            ;;
        --help|-h)
            echo "Yaimbo Test Suite - Dependency Installer"
            echo ""
            echo "Usage:"
            echo "  $0             Install missing dependencies (default)"
            echo "  $0 --check     Check which dependencies are installed"
            echo "  $0 --install   Install missing dependencies"
            echo ""
            echo "Required dependencies:"
            echo "  - curl         HTTP client"
            echo "  - jq           JSON processor"
            echo "  - git          Version control"
            echo "  - oha          Load testing tool (preferred)"
            echo "  - websocat     WebSocket client"
            echo "  - go-ftw       OWASP CRS test framework"
            echo ""
            echo "Optional dependencies:"
            echo "  - docker       For setup helpers"
            echo ""
            exit 0
            ;;
        *)
            log_error "Unknown option: $1"
            echo "Use --help for usage information"
            exit 1
            ;;
    esac
done

# ============================================================================
# Platform Detection
# ============================================================================

PLATFORM=$(detect_platform)

print_header "Yaimbo Test Suite - Dependency Installer"

log_info "Platform: $PLATFORM"
echo ""

# ============================================================================
# PATH Augmentation
# ============================================================================

# Add common installation directories to PATH for tools like go-ftw, cargo, etc.
[[ -d "$HOME/go/bin" ]] && export PATH="$HOME/go/bin:$PATH"
[[ -d "$HOME/.cargo/bin" ]] && export PATH="$HOME/.cargo/bin:$PATH"
[[ -d "/usr/local/go/bin" ]] && export PATH="/usr/local/go/bin:$PATH"

# ============================================================================
# Dependency Status
# ============================================================================

declare -A DEP_STATUS
declare -A DEP_VERSION

check_dep() {
    local name="$1"
    local cmd="$2"
    local version_cmd="$3"

    if command -v "$cmd" &>/dev/null; then
        DEP_STATUS[$name]="installed"
        DEP_VERSION[$name]=$(eval "$version_cmd" 2>/dev/null | head -1 || echo "unknown")
    else
        DEP_STATUS[$name]="missing"
        DEP_VERSION[$name]=""
    fi
}

print_section "Checking Dependencies"

# Check all dependencies
check_dep "curl" "curl" "curl --version | head -1 | awk '{print \$2}'"
check_dep "jq" "jq" "jq --version | sed 's/jq-//'"
check_dep "git" "git" "git --version | awk '{print \$3}'"
check_dep "oha" "oha" "oha --version | awk '{print \$2}'"
check_dep "wrk2" "wrk2" "wrk2 --version 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1"
check_dep "wrk" "wrk" "wrk --version 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1"
check_dep "websocat" "websocat" "websocat --version | awk '{print \$2}'"
check_dep "go-ftw" "go-ftw" "go-ftw version 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1"
check_dep "docker" "docker" "docker --version | grep -oE '[0-9]+\.[0-9]+\.[0-9]+'"
check_dep "go" "go" "go version | awk '{print \$3}' | sed 's/go//'"
check_dep "cargo" "cargo" "cargo --version | awk '{print \$2}'"

# Print status
MISSING=0
REQUIRED_MISSING=0

print_dep_status() {
    local name="$1"
    local required="$2"
    local status="${DEP_STATUS[$name]}"
    local version="${DEP_VERSION[$name]}"

    if [[ "$status" == "installed" ]]; then
        echo -e "  ${GREEN}[OK]${NC} $name ${CYAN}$version${NC}"
    else
        if [[ "$required" == "required" ]]; then
            echo -e "  ${RED}[MISSING]${NC} $name ${RED}(required)${NC}"
            REQUIRED_MISSING=$((REQUIRED_MISSING + 1))
        else
            echo -e "  ${YELLOW}[MISSING]${NC} $name ${YELLOW}(optional)${NC}"
        fi
        MISSING=$((MISSING + 1))
    fi
}

echo "Required:"
print_dep_status "curl" "required"
print_dep_status "jq" "required"
print_dep_status "git" "required"
print_dep_status "websocat" "required"
print_dep_status "go-ftw" "required"

echo ""
echo "Load Testing (at least one required):"
if [[ "${DEP_STATUS[oha]}" == "installed" ]]; then
    print_dep_status "oha" "optional"
elif [[ "${DEP_STATUS[wrk2]}" == "installed" ]]; then
    print_dep_status "wrk2" "optional"
elif [[ "${DEP_STATUS[wrk]}" == "installed" ]]; then
    print_dep_status "wrk" "optional"
else
    echo -e "  ${RED}[MISSING]${NC} oha/wrk2/wrk ${RED}(at least one required)${NC}"
    REQUIRED_MISSING=$((REQUIRED_MISSING + 1))
fi

echo ""
echo "Optional:"
print_dep_status "docker" "optional"

echo ""
echo "Build Tools (for installing from source):"
print_dep_status "go" "optional"
print_dep_status "cargo" "optional"

echo ""

# ============================================================================
# Summary
# ============================================================================

if [[ $REQUIRED_MISSING -eq 0 ]]; then
    log_success "All required dependencies are installed"
    if [[ "$MODE" == "check" ]]; then
        exit 0
    fi
else
    log_error "$REQUIRED_MISSING required dependencies missing"
fi

if [[ "$MODE" == "check" ]]; then
    echo ""
    log_info "Run '$0 --install' to install missing dependencies"
    exit 1
fi

# ============================================================================
# Installation
# ============================================================================

print_section "Installing Dependencies"

install_homebrew_deps() {
    log_info "Installing via Homebrew..."

    # Check if Homebrew is available
    if ! command -v brew &>/dev/null; then
        log_error "Homebrew not found. Please install it first:"
        echo "  /bin/bash -c \"\$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\""
        return 1
    fi

    local packages=()

    [[ "${DEP_STATUS[jq]}" == "missing" ]] && packages+=("jq")
    [[ "${DEP_STATUS[oha]}" == "missing" ]] && packages+=("oha")
    [[ "${DEP_STATUS[websocat]}" == "missing" ]] && packages+=("websocat")

    if [[ ${#packages[@]} -gt 0 ]]; then
        log_info "Installing: ${packages[*]}"
        brew install "${packages[@]}"
    fi

    # go-ftw needs Go (install from main branch for TLS skip verification support)
    if [[ "${DEP_STATUS[go-ftw]}" == "missing" ]]; then
        if ! command -v go &>/dev/null; then
            log_info "Installing Go..."
            brew install go
        fi
        log_info "Installing go-ftw (from main branch for TLS skip support)..."
        go install github.com/coreruleset/go-ftw@main
    fi

    return 0
}

install_apt_deps() {
    log_info "Installing via apt..."

    local packages=()

    [[ "${DEP_STATUS[curl]}" == "missing" ]] && packages+=("curl")
    [[ "${DEP_STATUS[jq]}" == "missing" ]] && packages+=("jq")
    [[ "${DEP_STATUS[git]}" == "missing" ]] && packages+=("git")

    if [[ ${#packages[@]} -gt 0 ]]; then
        log_info "Installing: ${packages[*]}"
        sudo apt-get update
        sudo apt-get install -y "${packages[@]}"
    fi

    return 0
}

install_cargo_deps() {
    log_info "Installing via Cargo..."

    # Check if Cargo is available
    if ! command -v cargo &>/dev/null; then
        log_info "Installing Rust toolchain..."
        curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
        source "$HOME/.cargo/env"
    fi

    if [[ "${DEP_STATUS[oha]}" == "missing" ]]; then
        log_info "Installing oha..."
        cargo install oha
    fi

    if [[ "${DEP_STATUS[websocat]}" == "missing" ]]; then
        log_info "Installing websocat..."
        cargo install websocat
    fi

    return 0
}

install_go_deps() {
    log_info "Installing Go tools..."

    # Check if Go is available
    if ! command -v go &>/dev/null; then
        log_error "Go is not installed. Please install Go first."
        return 1
    fi

    # Install from main branch for TLS skip verification support (--skip-tls-verification flag)
    if [[ "${DEP_STATUS[go-ftw]}" == "missing" ]]; then
        log_info "Installing go-ftw (from main branch for TLS skip support)..."
        go install github.com/coreruleset/go-ftw@main
    fi

    return 0
}

# Install based on platform
case "$PLATFORM" in
    macos_*)
        install_homebrew_deps
        ;;
    linux_*)
        install_apt_deps
        install_cargo_deps
        install_go_deps
        ;;
    *)
        log_error "Unsupported platform: $PLATFORM"
        log_info "Please install dependencies manually:"
        echo "  - curl"
        echo "  - jq"
        echo "  - git"
        echo "  - oha (or wrk2/wrk)"
        echo "  - websocat"
        echo "  - go-ftw"
        exit 1
        ;;
esac

# ============================================================================
# Verify Installation
# ============================================================================

print_section "Verifying Installation"

# Re-check dependencies
check_dep "curl" "curl" "curl --version | head -1 | awk '{print \$2}'"
check_dep "jq" "jq" "jq --version | sed 's/jq-//'"
check_dep "git" "git" "git --version | awk '{print \$3}'"
check_dep "oha" "oha" "oha --version | awk '{print \$2}'"
check_dep "websocat" "websocat" "websocat --version | awk '{print \$2}'"
check_dep "go-ftw" "go-ftw" "go-ftw version 2>&1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -1"

STILL_MISSING=0

for dep in curl jq git websocat go-ftw; do
    if [[ "${DEP_STATUS[$dep]}" == "missing" ]]; then
        log_error "$dep is still not installed"
        STILL_MISSING=$((STILL_MISSING + 1))
    fi
done

# Check load testing tool
if [[ "${DEP_STATUS[oha]}" == "missing" ]] && \
   [[ "${DEP_STATUS[wrk2]}" == "missing" ]] && \
   [[ "${DEP_STATUS[wrk]}" == "missing" ]]; then
    log_error "No load testing tool installed"
    STILL_MISSING=$((STILL_MISSING + 1))
fi

echo ""

if [[ $STILL_MISSING -eq 0 ]]; then
    log_success "All required dependencies installed successfully!"
    echo ""
    log_info "You can now run tests with:"
    echo "  ./run-tests.sh --endpoint https://your-yaimbo.example.com"
    exit 0
else
    log_error "$STILL_MISSING dependencies could not be installed"
    log_info "Please install them manually and try again"
    exit 1
fi
