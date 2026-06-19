#!/usr/bin/env bats
#
# hookguard — tests/test_check.bats
# Tests for pre-commit checks.

load helpers

setup() {
    export HG_TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
    TEST_REPO=$(setup_temp_repo)
    cd "$TEST_REPO"
    setup_default_config
}

teardown() {
    if [ -n "$TEST_REPO" ]; then
        teardown_temp_repo "$TEST_REPO"
    fi
}

@test "check: passes with clean files" {
    # Create a clean file
    echo "#!/bin/bash" > test.sh
    echo "echo hello" >> test.sh
    git add test.sh
    git commit -m "feat: add test script" --allow-empty >/dev/null 2>&1 || true

    run "$HG_BIN" check --staged
    [ "$status" -eq 0 ]
}

@test "check: fails with trailing whitespace" {
    # Create a file with trailing whitespace
    printf "echo hello   \n" > test.sh
    git add test.sh

    run "$HG_BIN" check --staged
    # The trailing whitespace check should find issues
    [ "$status" -eq 2 ] || [ "$status" -eq 1 ]
}

@test "check: fails with merge conflict markers" {
    printf "#!/bin/bash\n<<<<<<< HEAD\necho old\n=======\necho new\n>>>>>>> branch\n" > test.sh
    git add test.sh

    run "$HG_BIN" check --staged
    [ "$status" -eq 2 ] || [ "$status" -eq 1 ]
}

@test "check: passes with no staged files" {
    run "$HG_BIN" check --staged
    [ "$status" -eq 0 ]
}

@test "check: skips files not matching patterns" {
    echo "with trailing    " > readme.txt
    git add readme.txt

    run "$HG_BIN" check --staged
    # readme.txt is not in the patterns (no *.txt), so should skip
    [ "$status" -eq 0 ]
}

@test "check: fails on non-staged mode with issues" {
    # Full repo check
    printf "bad trailing   \n" > test.sh
    git add test.sh
    git commit -m "feat: add bad file" >/dev/null 2>&1 || true

    run "$HG_BIN" check
    [ "$status" -eq 2 ] || [ "$status" -eq 1 ]
}

@test "check: errors without config file" {
    rm -f .hookguard.yml
    run "$HG_BIN" check --staged
    [ "$status" -eq 3 ]
}

@test "check: dry-run mode" {
    echo "bad file" > test.sh
    git add test.sh

    run "$HG_BIN" --dry-run check --staged
    [ "$status" -eq 0 ]
}
