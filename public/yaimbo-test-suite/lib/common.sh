#!/usr/bin/env bash
#
# common.sh - Shared utilities for Yaimbo Test Suite
#
# This file is sourced by other scripts and provides:
# - Color definitions
# - Logging functions
# - Platform detection
# - Cleanup handlers
# - File descriptor management

# Prevent multiple sourcing
[[ -n "$_YAIMBO_COMMON_LOADED" ]] && return 0
_YAIMBO_COMMON_LOADED=1

# ============================================================================
# PATH Augmentation
# ============================================================================

# Add common installation directories to PATH for tools like go-ftw, cargo, etc.
[[ -d "$HOME/go/bin" ]] && export PATH="$HOME/go/bin:$PATH"
[[ -d "$HOME/.cargo/bin" ]] && export PATH="$HOME/.cargo/bin:$PATH"
[[ -d "/usr/local/go/bin" ]] && export PATH="/usr/local/go/bin:$PATH"

# ============================================================================
# Timeout Command (macOS compatibility)
# ============================================================================

# macOS doesn't have 'timeout' by default. Use gtimeout if available, otherwise
# fall back to a perl-based implementation.
if ! command -v timeout &>/dev/null; then
    if command -v gtimeout &>/dev/null; then
        timeout() { gtimeout "$@"; }
    else
        # Perl-based timeout for macOS
        timeout() {
            local duration="$1"
            shift
            perl -e '
                use strict;
                use warnings;
                my $timeout = shift @ARGV;
                my $pid = fork();
                if ($pid == 0) {
                    exec @ARGV or die "exec failed: $!";
                }
                local $SIG{ALRM} = sub { kill 9, $pid; exit 124; };
                alarm($timeout);
                waitpid($pid, 0);
                alarm(0);
                exit($? >> 8);
            ' "$duration" "$@"
        }
    fi
fi

# ============================================================================
# Color Definitions
# ============================================================================

# Only use colors if stdout is a terminal
if [[ -t 1 ]]; then
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[1;33m'
    BLUE='\033[0;34m'
    CYAN='\033[0;36m'
    MAGENTA='\033[0;35m'
    BOLD='\033[1m'
    NC='\033[0m'  # No Color
else
    RED=''
    GREEN=''
    YELLOW=''
    BLUE=''
    CYAN=''
    MAGENTA=''
    BOLD=''
    NC=''
fi

# ============================================================================
# Logging Functions
# ============================================================================

log_info() {
    echo -e "${BLUE}[INFO]${NC} $*"
}

log_success() {
    echo -e "${GREEN}[OK]${NC} $*"
}

log_warn() {
    echo -e "${YELLOW}[WARN]${NC} $*" >&2
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $*" >&2
}

log_debug() {
    if [[ "${YAIMBO_DEBUG:-0}" == "1" ]]; then
        echo -e "${MAGENTA}[DEBUG]${NC} $*" >&2
    fi
}

# Print a section header
print_header() {
    local title="$1"
    echo ""
    echo -e "${BLUE}======================================${NC}"
    echo -e "${BOLD}  $title${NC}"
    echo -e "${BLUE}======================================${NC}"
    echo ""
}

# Print a sub-section header
print_section() {
    local title="$1"
    echo ""
    echo -e "${CYAN}--- $title ---${NC}"
    echo ""
}

# ============================================================================
# Platform Detection
# ============================================================================

# Detect the current platform
# Returns: macos_arm64, macos_amd64, linux_arm64, linux_amd64, or unknown
detect_platform() {
    local os arch

    os="$(uname -s | tr '[:upper:]' '[:lower:]')"
    arch="$(uname -m)"

    # Normalize architecture names
    case "$arch" in
        x86_64|amd64)
            arch="amd64"
            ;;
        aarch64|arm64)
            arch="arm64"
            ;;
        *)
            arch="unknown"
            ;;
    esac

    # Normalize OS names
    case "$os" in
        darwin)
            os="macos"
            ;;
        linux)
            os="linux"
            ;;
        *)
            os="unknown"
            ;;
    esac

    echo "${os}_${arch}"
}

# Check if running on macOS
is_macos() {
    [[ "$(uname -s)" == "Darwin" ]]
}

# Check if running on Linux
is_linux() {
    [[ "$(uname -s)" == "Linux" ]]
}

# ============================================================================
# File Descriptor Management
# ============================================================================

# Increase file descriptor limit for load testing
increase_fd_limit() {
    local target="${1:-65536}"
    local current

    current=$(ulimit -n 2>/dev/null || echo "1024")

    if [[ "$current" -lt "$target" ]]; then
        if ulimit -n "$target" 2>/dev/null; then
            log_debug "Increased file descriptor limit to $target"
            return 0
        else
            log_warn "Could not increase file descriptor limit to $target (current: $current)"
            log_warn "You may need to run as root or adjust system limits"
            return 1
        fi
    fi

    return 0
}

# Get current file descriptor limit
get_fd_limit() {
    ulimit -n 2>/dev/null || echo "1024"
}

# ============================================================================
# PID File Management
# ============================================================================

# Global array to track PIDs
declare -a _MANAGED_PIDS=()

# Register a PID for cleanup
register_pid() {
    local pid="$1"
    _MANAGED_PIDS+=("$pid")
}

# Cleanup all registered PIDs
cleanup_pids() {
    local pid
    for pid in "${_MANAGED_PIDS[@]}"; do
        if kill -0 "$pid" 2>/dev/null; then
            log_debug "Stopping process $pid"
            kill "$pid" 2>/dev/null || true
        fi
    done
    _MANAGED_PIDS=()
}

# ============================================================================
# URL Parsing
# ============================================================================

# Extract host from URL
# Usage: url_host "https://example.com:8443/path" -> example.com
url_host() {
    local url="$1"
    echo "$url" | sed -E 's|^[a-z]+://||' | sed -E 's|:[0-9]+.*||' | sed -E 's|/.*||'
}

# Extract port from URL (returns default if not specified)
# Usage: url_port "https://example.com:8443/path" -> 8443
#        url_port "https://example.com/path" -> 443
url_port() {
    local url="$1"
    local port

    port=$(echo "$url" | sed -nE 's|^[a-z]+://[^:/]+:([0-9]+).*|\1|p')

    if [[ -z "$port" ]]; then
        # Return default port based on scheme
        if [[ "$url" == https://* ]]; then
            echo "443"
        else
            echo "80"
        fi
    else
        echo "$port"
    fi
}

# Extract scheme from URL
# Usage: url_scheme "https://example.com" -> https
url_scheme() {
    local url="$1"
    echo "$url" | sed -E 's|^([a-z]+)://.*|\1|'
}

# Convert HTTP URL to WebSocket URL
# Usage: http_to_ws "https://example.com" -> wss://example.com
http_to_ws() {
    local url="$1"
    url="${url/https:/wss:}"
    url="${url/http:/ws:}"
    echo "$url"
}

# ============================================================================
# JSON Helpers
# ============================================================================

# Extract a value from JSON using jq
# Falls back to grep/sed if jq is not available
json_get() {
    local json="$1"
    local key="$2"

    if command -v jq &>/dev/null; then
        echo "$json" | jq -r ".$key // empty" 2>/dev/null
    else
        # Fallback: simple extraction (won't work for nested keys)
        echo "$json" | grep -oE "\"$key\"[[:space:]]*:[[:space:]]*\"[^\"]+\"" | sed -E 's/.*"([^"]+)"$/\1/' | head -1
    fi
}

# Check if a JSON value is truthy
json_is_true() {
    local json="$1"
    local key="$2"
    local value

    value=$(json_get "$json" "$key")
    [[ "$value" == "true" || "$value" == "1" ]]
}

# ============================================================================
# Timing Helpers
# ============================================================================

# Get current timestamp in seconds with milliseconds
now_ms() {
    if is_macos; then
        python3 -c 'import time; print(int(time.time() * 1000))' 2>/dev/null || date +%s000
    else
        date +%s%3N 2>/dev/null || date +%s000
    fi
}

# Get ISO 8601 timestamp
now_iso() {
    date -u +"%Y-%m-%dT%H:%M:%SZ"
}

# Format duration in seconds to human readable
format_duration() {
    local seconds="$1"
    local hours=$((seconds / 3600))
    local minutes=$(((seconds % 3600) / 60))
    local secs=$((seconds % 60))

    if [[ $hours -gt 0 ]]; then
        printf "%dh %dm %ds" "$hours" "$minutes" "$secs"
    elif [[ $minutes -gt 0 ]]; then
        printf "%dm %ds" "$minutes" "$secs"
    else
        printf "%ds" "$secs"
    fi
}

# ============================================================================
# Result Helpers
# ============================================================================

# Print a pass/fail result
print_result() {
    local name="$1"
    local passed="$2"
    local details="${3:-}"

    if [[ "$passed" == "true" || "$passed" == "1" ]]; then
        echo -e "  ${GREEN}[PASS]${NC} $name"
    else
        echo -e "  ${RED}[FAIL]${NC} $name"
    fi

    if [[ -n "$details" ]]; then
        echo -e "         ${CYAN}$details${NC}"
    fi
}

# Print a metric value
print_metric() {
    local name="$1"
    local value="$2"
    local unit="${3:-}"

    printf "  %-20s ${CYAN}%s${NC}" "$name:" "$value"
    [[ -n "$unit" ]] && printf " %s" "$unit"
    echo ""
}

# ============================================================================
# Script Directory
# ============================================================================

# Get the directory containing the test suite
get_suite_dir() {
    local script_dir
    script_dir="$(cd "$(dirname "${BASH_SOURCE[1]:-$0}")" && pwd)"

    # Navigate up to suite root if we're in a subdirectory
    while [[ ! -f "$script_dir/run-tests.sh" ]] && [[ "$script_dir" != "/" ]]; do
        script_dir="$(dirname "$script_dir")"
    done

    echo "$script_dir"
}

# ============================================================================
# Error Handling
# ============================================================================

# Die with error message
die() {
    log_error "$@"
    exit 1
}

# Die if a command fails
die_if_fails() {
    local cmd="$1"
    local msg="${2:-Command failed: $cmd}"

    if ! eval "$cmd"; then
        die "$msg"
    fi
}
