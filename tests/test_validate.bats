#!/usr/bin/env bats
#
# hookguard — tests/test_validate.bats
# Tests for commit message validation.

load helpers

setup() {
    export HG_TEST_DIR="$(cd "$(dirname "$BATS_TEST_FILENAME")/.." && pwd)"
}

# --- Validation: valid messages ---

@test "validate: valid minimal message (type: description)" {
    run "$HG_BIN" validate --message "feat: add login page"
    [ "$status" -eq 0 ]
}

@test "validate: valid message with scope" {
    run "$HG_BIN" validate --message "fix(auth): handle token expiry"
    [ "$status" -eq 0 ]
}

@test "validate: valid message with breaking change marker" {
    run "$HG_BIN" validate --message "feat(api)!: remove deprecated endpoints"
    [ "$status" -eq 0 ]
}

@test "validate: valid message with all allowed types" {
    for type in feat fix docs style refactor perf test build ci chore revert; do
        run "$HG_BIN" validate --message "${type}: test message for ${type}"
        [ "$status" -eq 0 ] || {
            echo "FAILED for type: ${type}"
            return 1
        }
    done
}

@test "validate: valid message with multi-word description" {
    run "$HG_BIN" validate --message "feat: add user authentication with OAuth2 and JWT tokens"
    [ "$status" -eq 0 ]
}

# --- Validation: invalid messages ---

@test "validate: empty message fails" {
    run "$HG_BIN" validate --message ""
    [ "$status" -eq 2 ] || [ "$status" -eq 1 ]
}

@test "validate: missing colon fails" {
    run "$HG_BIN" validate --message "feat add login page"
    [ "$status" -eq 2 ] || [ "$status" -eq 1 ]
}

@test "validate: invalid type fails" {
    run "$HG_BIN" validate --message "invalidtype: something"
    [ "$status" -eq 2 ]
}

@test "validate: no type before colon fails" {
    run "$HG_BIN" validate --message ": description without type"
    [ "$status" -eq 2 ] || [ "$status" -eq 1 ]
}

@test "validate: missing description fails" {
    run "$HG_BIN" validate --message "feat: "
    [ "$status" -eq 2 ] || [ "$status" -eq 1 ]
}

@test "validate: no subject line fails" {
    run "$HG_BIN" validate --message ""
    [ "$status" -eq 2 ] || [ "$status" -eq 1 ]
}

@test "validate: whitespace-only message fails" {
    run "$HG_BIN" validate --message "   "
    [ "$status" -eq 2 ] || [ "$status" -eq 1 ]
}

@test "validate: uppercase type fails (should be lowercase)" {
    run "$HG_BIN" validate --message "FEAT: add login"
    [ "$status" -eq 2 ] || [ "$status" -eq 1 ]
}

# --- Validation: via stdin ---

@test "validate: read from stdin" {
    result=$(printf "feat: add login" | "$HG_BIN" validate 2>&1)
    [ "$?" -eq 0 ]
}

@test "validate: read invalid message from stdin" {
    run bash -c "printf 'bad message' | \"$HG_BIN\" validate"
    [ "$status" -eq 2 ] || [ "$status" -eq 1 ]
}

# --- Validation: edge cases ---

@test "validate: message with scope and breaking change" {
    run "$HG_BIN" validate --message "refactor(core)!: restructure module system"
    [ "$status" -eq 0 ]
}

@test "validate: long subject line exceeds default max (72)" {
    # Create a message with a subject > 72 chars
    local long_subject="feat: this is an extremely long commit message that exceeds the maximum allowed length of seventy two characters"
    run "$HG_BIN" validate --message "$long_subject"
    [ "$status" -eq 2 ]
}

@test "validate: message with scope containing hyphens" {
    run "$HG_BIN" validate --message "fix(user-auth): handle edge case"
    [ "$status" -eq 0 ]
}

@test "validate: message with body (multi-line)" {
    run "$HG_BIN" validate --message "feat: add login page

This is the body of the commit message.
It can have multiple lines."
    [ "$status" -eq 0 ]
}

# --- list-types ---

@test "list-types: shows available types" {
    run "$HG_BIN" list-types
    [ "$status" -eq 0 ]
    [[ "$output" == *"feat"* ]]
    [[ "$output" == *"fix"* ]]
    [[ "$output" == *"docs"* ]]
}
