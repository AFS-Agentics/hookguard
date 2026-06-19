#!/usr/bin/env bash
#
# hookguard — lib/utils.sh
# Shared utility functions.
# Compatible with bash 3.2+ on macOS.

# --- Constants ---
HG_VERSION="$(cat "$(dirname "${BASH_SOURCE[0]}")/../VERSION" 2>/dev/null || echo "unknown")"
HG_EXIT_OK=0
HG_EXIT_ERROR=1
HG_EXIT_VALIDATION=2
HG_EXIT_CONFIG=3

# --- Color output (auto-disable when piped) ---
if [ -t 1 ]; then
    HG_COLOR_RED='\033[0;31m'
    HG_COLOR_GREEN='\033[0;32m'
    HG_COLOR_YELLOW='\033[0;33m'
    HG_COLOR_MAGENTA='\033[0;35m'
    HG_COLOR_CYAN='\033[0;36m'
    HG_COLOR_BOLD='\033[1m'
    HG_COLOR_RESET='\033[0m'
else
    HG_COLOR_RED=''
    HG_COLOR_GREEN=''
    HG_COLOR_YELLOW=''
    HG_COLOR_MAGENTA=''
    HG_COLOR_CYAN=''
    HG_COLOR_BOLD=''
    HG_COLOR_RESET=''
fi

# --- Logging ---
hg_log_info()   { printf "${HG_COLOR_GREEN}[INFO]${HG_COLOR_RESET}  %s\n" "$*"; }
hg_log_warn()   { printf "${HG_COLOR_YELLOW}[WARN]${HG_COLOR_RESET}  %s\n" "$*" >&2; }
hg_log_error()  { printf "${HG_COLOR_RED}[ERROR]${HG_COLOR_RESET} %s\n" "$*" >&2; }
hg_log_debug()  { [ -n "$HG_DEBUG" ] && printf "${HG_COLOR_CYAN}[DEBUG]${HG_COLOR_RESET} %s\n" "$*" >&2; }
hg_log_fatal()  { hg_log_error "$@"; exit $HG_EXIT_ERROR; }

# --- Die with error ---
hg_die() {
    hg_log_error "$@"
    exit $HG_EXIT_ERROR
}

# --- Check dependencies ---
hg_require() {
    for cmd in "$@"; do
        if ! command -v "$cmd" >/dev/null 2>&1; then
            hg_die "Required command not found: $cmd"
        fi
    done
}

# --- Check we're in a git repo ---
hg_require_git_repo() {
    git rev-parse --git-dir >/dev/null 2>&1 || hg_die "Not inside a git repository"
}

# --- Dry-run guard ---
hg_dry_run() {
    if [ -n "$HG_DRY_RUN" ]; then
        hg_log_info "[DRY-RUN] would execute: $*"
        return 0
    fi
    "$@"
    return $?
}

# --- Read a config value from .hookguard.yml using simple grep/sed ---
# This is a minimal YAML parser for simple key-value lookups.
# Returns the value or empty string.
# Supports:
#   - top-level keys: version
#   - scalar values
#   - list items under a key (returns all items)
hg_yaml_get() {
    local key="$1"
    local file="${2:-.hookguard.yml}"
    [ -f "$file" ] || return 1

    # Try to extract value for a given key
    # Matches "key: value" on the same line
    local val
    val=$(sed -n "s/^${key}: *//p" "$file" 2>/dev/null | sed 's/^"//;s/"$//' | sed "s/^'//;s/'$//")
    printf "%s" "$val"
}

# --- Get a nested config path using dot notation ---
# e.g. hg_yaml_get_nested "hooks.commit-msg.allowed_types" .hookguard.yml
hg_yaml_get_nested() {
    local dotted_key="$1"
    local file="${2:-.hookguard.yml}"
    [ -f "$file" ] || return 1

    # Split on dots and walk through indented blocks
    local current_indent=0
    local key_parts
    local IFS='.'
    # shellcheck disable=2206
    key_parts=($dotted_key)
    unset IFS
    local target_depth=${#key_parts[@]}
    local depth=0
    local found=0
    local result=""

    # Simple approach: search for lines matching indented pattern
    # We'll use a more reliable grep approach
    # For nested keys like "hooks.commit-msg.allowed_types", find the value
    local suffix
    suffix=$(printf "%s" "$dotted_key" | sed 's/\./:/g')
    # This produces "hooks:commit-msg:allowed_types" — but YAML uses indentation, not colons
    # Let's use a simpler approach: find the leaf key with appropriate indentation

    # Alternative: grep for the pattern "key:" and return the value
    # We'll walk through each key in sequence
    local search_key=""
    local indent=0
    for ((i=0; i<target_depth; i++)); do
        local part="${key_parts[$i]}"
        # Calculate expected indentation (2 spaces per level)
        local expected_indent=$((i * 2))
        # Search for key at this level
        local line_val
        line_val=$(grep -E "^[[:space:]]{${expected_indent}}${part}:" "$file" 2>/dev/null | head -1 | sed "s/^[[:space:]]*${part}://" | sed 's/^ *//')
        if [ "$i" -eq $((target_depth - 1)) ]; then
            if printf "%s" "$line_val" | grep -q '^\['; then
                # List value like [feat, fix, docs]
                result=$(printf "%s" "$line_val" | sed 's/^\[//;s/\]$//;s/,//g')
            else
                result="$line_val"
            fi
            found=1
        fi
    done

    printf "%s" "$result"
    [ "$found" = "1" ] && return 0 || return 1
}

# --- Find the project root (containing .hookguard.yml or nearest git dir) ---
hg_find_root() {
    local dir
    dir=$(pwd)
    while [ "$dir" != "/" ]; do
        if [ -f "$dir/.hookguard.yml" ]; then
            printf "%s" "$dir"
            return 0
        fi
        dir=$(dirname "$dir")
    done
    # Fall back to git root
    git rev-parse --show-toplevel 2>/dev/null || printf "%s" "$(pwd)"
    return 0
}

# --- Run a command and capture stdout/stderr ---
hg_run_captured() {
    local output
    output=$("$@" 2>&1)
    local rc=$?
    printf "%s" "$output"
    return $rc
}
