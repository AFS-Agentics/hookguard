#!/usr/bin/env bash
#
# hookguard — tests/helpers.bash
# Shared helper functions for BATS tests.
#
# Usage:
#   bats tests/test_*.bats

# Path to hookguard
HG_ROOT="${HG_TEST_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
HG_BIN="${HG_ROOT}/bin/hookguard"

# Create a temporary directory for test repos
setup_temp_repo() {
    local tmpdir
    tmpdir=$(mktemp -d /tmp/hookguard-test-XXXXXXXX)
    cd "$tmpdir" || return 1
    git init >/dev/null 2>&1
    git config user.email "test@hookguard.test"
    git config user.name "Hookguard Test"
    printf "%s" "$tmpdir"
}

# Create a minimal .hookguard.yml in the current directory
setup_default_config() {
    cat > .hookguard.yml << 'EOF'
version: 1
hooks:
  pre-commit:
    checks:
      - name: trailing-whitespace
        command: "grep -rnI '[[:space:]]$'"
        patterns: ["*.sh", "*.py", "*.md"]
      - name: merge-conflict-markers
        command: "grep -rnI -E '<<<<<<<|=======|>>>>>>>'"
        patterns: ["*"]
  commit-msg:
    allowed_types: [feat, fix, docs, style, refactor, perf, test, build, ci, chore, revert]
    require_scope: false
    max_subject_length: 72
EOF
}

# Clean up temp directory
teardown_temp_repo() {
    local dir="${1:-$(pwd)}"
    if [ -d "$dir" ] && printf "%s" "$dir" | grep -q '^/tmp/hookguard-test-'; then
        rm -rf "$dir"
    fi
}

# Run hookguard and capture output
run_hookguard() {
    "$HG_BIN" "$@" 2>&1
    return $?
}
