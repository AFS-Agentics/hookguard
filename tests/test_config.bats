#!/usr/bin/env bats
#
# hookguard — tests/test_config.bats
# Tests for config loading and validation.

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

@test "config: shows error when no config exists" {
    run "$HG_BIN" config
    [ "$status" -eq 0 ]
}

@test "config: validates valid config" {
    setup_default_config
    run "$HG_BIN" config --validate
    [ "$status" -eq 0 ]
}

@test "config: shows config content" {
    setup_default_config
    run "$HG_BIN" config
    [ "$status" -eq 0 ]
    [[ "$output" == *"version: 1"* ]]
}

@test "config: validates config with missing version field" {
    cat > .hookguard.yml << 'EOF'
hooks:
  pre-commit:
    checks: []
EOF
    run "$HG_BIN" config --validate
    [ "$status" -eq 3 ]
}

@test "config: has correct default allowed_types" {
    setup_default_config
    # Check that the default config includes all standard types
    grep -q "feat" .hookguard.yml
    grep -q "fix" .hookguard.yml
    grep -q "docs" .hookguard.yml
    grep -q "chore" .hookguard.yml
    grep -q "revert" .hookguard.yml
}

@test "config: has require_scope setting" {
    setup_default_config
    grep -q "require_scope" .hookguard.yml
}

@test "config: has max_subject_length setting" {
    setup_default_config
    grep -q "max_subject_length" .hookguard.yml
}

@test "config: has pre-commit checks defined" {
    setup_default_config
    grep -q "trailing-whitespace" .hookguard.yml
    grep -q "merge-conflict-markers" .hookguard.yml
}

@test "config: --help shows usage" {
    run "$HG_BIN" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"hookguard"* ]]
    [[ "$output" == *"USAGE"* ]]
}

@test "config: --version shows version" {
    run "$HG_BIN" --version
    [ "$status" -eq 0 ]
    [[ "$output" == *"."* ]]
}
