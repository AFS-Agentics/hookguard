#!/usr/bin/env bats
#
# hookguard — tests/test_init.bats
# Tests for hook installation.

load helpers

setup() {
    export HG_TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
    TEST_REPO=$(setup_temp_repo)
    cd "$TEST_REPO"
}

teardown() {
    if [ -n "$TEST_REPO" ]; then
        teardown_temp_repo "$TEST_REPO"
    fi
}

@test "init: installs hooks in a git repo" {
    run "$HG_BIN" init
    [ "$status" -eq 0 ]
    [ -f ".git/hooks/pre-commit" ]
    [ -f ".git/hooks/commit-msg" ]
}

@test "init: generates default config" {
    run "$HG_BIN" init
    [ "$status" -eq 0 ]
    [ -f ".hookguard.yml" ]
}

@test "init: created hooks are executable" {
    run "$HG_BIN" init
    [ -x ".git/hooks/pre-commit" ]
    [ -x ".git/hooks/commit-msg" ]
}

@test "init: created hooks call hookguard" {
    run "$HG_BIN" init
    grep -q "hookguard" ".git/hooks/pre-commit"
    grep -q "hookguard" ".git/hooks/commit-msg"
}

@test "init: fails outside git repo" {
    cd /tmp
    run "$HG_BIN" init
    [ "$status" -eq 1 ]
}

@test "init: --force overwrites existing hooks" {
    run "$HG_BIN" init
    [ "$status" -eq 0 ]

    # Run again without --force should fail
    run "$HG_BIN" init
    [ "$status" -eq 1 ]

    # Run with --force should succeed
    run "$HG_BIN" init --force
    [ "$status" -eq 0 ]
}

@test "init: --force overwrites existing config" {
    # Create a custom config first
    echo "# custom config" > .hookguard.yml
    run "$HG_BIN" init --force
    [ "$status" -eq 0 ]
    # Config should now have the default content
    grep -q "version: 1" .hookguard.yml
}

@test "init: dry-run does not create files" {
    run "$HG_BIN" --dry-run init
    [ "$status" -eq 0 ]
    [ ! -f ".git/hooks/pre-commit" ]
    [ ! -f ".git/hooks/commit-msg" ]
}

@test "init: existing hooks backed up with --force" {
    # Create a dummy pre-commit hook
    echo "#!/bin/sh" > ".git/hooks/pre-commit"
    chmod +x ".git/hooks/pre-commit"

    run "$HG_BIN" init --force
    [ "$status" -eq 0 ]

    # Should have a backup file
    ls .git/hooks/pre-commit.hookguard.backup.* >/dev/null 2>&1
}
