#!/usr/bin/env bash
#
# hookguard — lib/validate.sh
# Conventional commit message validation.
# Compatible with bash 3.2+ on macOS.
#
# Conventional Commits format:
#   type(scope)!: description
#   type(scope): description
#   type: description
#
# Allowed types: feat, fix, docs, style, refactor, perf, test, build, ci, chore, revert

# shellcheck source=lib/utils.sh
source "$(dirname "${BASH_SOURCE[0]}")/utils.sh"

# --- Default allowed types ---
HG_DEFAULT_TYPES="feat fix docs style refactor perf test build ci chore revert"

# --- Get allowed types from config ---
hg_get_allowed_types() {
    local config_file="${1:-$(hg_find_root)/.hookguard.yml}"
    local types

    if [ -f "$config_file" ]; then
        types=$(hg_yaml_get_nested "hooks.commit-msg.allowed_types" "$config_file")
    fi

    if [ -z "$types" ]; then
        printf "%s" "$HG_DEFAULT_TYPES"
    else
        printf "%s" "$types"
    fi
}

# --- Get require_scope from config ---
hg_get_require_scope() {
    local config_file="${1:-$(hg_find_root)/.hookguard.yml}"
    local val

    if [ -f "$config_file" ]; then
        val=$(hg_yaml_get_nested "hooks.commit-msg.require_scope" "$config_file")
    fi

    if [ "$val" = "true" ]; then
        printf "true"
    else
        printf "false"
    fi
}

# --- Get max_subject_length from config ---
hg_get_max_subject_length() {
    local config_file="${1:-$(hg_find_root)/.hookguard.yml}"
    local val

    if [ -f "$config_file" ]; then
        val=$(hg_yaml_get_nested "hooks.commit-msg.max_subject_length" "$config_file")
    fi

    case "$val" in
        ''|*[!0-9]*) printf "72" ;;  # non-numeric or empty → default to 72
        *) printf "%s" "$val" ;;
    esac
}

# --- Validate a single commit message ---
# Reads from stdin if no argument given, otherwise uses the argument(s).
# Returns:
#   0 = valid
#   1 = invalid (prints error to stderr)
hg_validate_message() {
    local message=""

    if [ $# -ge 1 ]; then
        message="$*"
    elif [ ! -t 0 ]; then
        # Read from stdin (pipe/heredoc)
        message=$(cat)
    elif [ -f ".git/COMMIT_EDITMSG" ]; then
        message=$(head -1 ".git/COMMIT_EDITMSG")
    else
        hg_log_error "No commit message provided. Use --message, pipe input, or run from a git repo."
        return $HG_EXIT_ERROR
    fi

    # Strip leading/trailing whitespace
    # shellcheck disable=SC2001
    message=$(printf "%s" "$message" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')

    # Check for empty message
    if [ -z "$message" ]; then
        hg_log_error "Commit message is empty."
        return $HG_EXIT_VALIDATION
    fi

    # Get config values
    local config_file
    config_file=$(hg_find_root)/.hookguard.yml
    local allowed_types
    allowed_types=$(hg_get_allowed_types "$config_file")
    local require_scope
    require_scope=$(hg_get_require_scope "$config_file")
    local max_length
    max_length=$(hg_get_max_subject_length "$config_file")

    # Check subject line length (first line)
    local first_line
    first_line=$(printf "%s" "$message" | head -1)
    local line_length
    line_length=${#first_line}

    if [ "$line_length" -gt "$max_length" ]; then
        hg_log_error "Subject line exceeds ${max_length} characters (${line_length})."
        return $HG_EXIT_VALIDATION
    fi

    # Parse the conventional commit pattern:
    #   type(scope)!: description
    #   type(scope): description
    #   type!: description
    #   type: description
    #
    # Regex breakdown (BSD sed-friendly):
    #   ^([a-zA-Z]+)     — capture type
    #   (\([^)]+\))?     — optional (scope)
    #   (!)?             — optional breaking change marker
    #   :\               — colon + space
    #   (.*)             — description

    local type=""
    local scope=""
    local breaking=""
    local description=""

    # Use a case statement for parsing (more portable than regex in bash 3.2)
    # We'll use awk for reliable regex matching

    local parsed
    parsed=$(printf "%s" "$first_line" | awk '
    {
        if (match($0, /^([a-zA-Z]+)(\([^)]*\))?(!)?: (.*)/, arr)) {
            print "TYPE=" arr[1]
            print "SCOPE=" arr[2]
            print "BREAKING=" arr[3]
            print "DESC=" arr[4]
        }
    }' 2>/dev/null)

    if [ -z "$parsed" ]; then
        # awk might not support regex capture groups on macOS (old awk).
        # Fallback: use bash string matching
        # Try pattern: type(scope)!: desc or type(scope): desc or type!: desc or type: desc
        local line="$first_line"

        # Check for colon-space separator
        case "$line" in
            *": "*)
                # Extract type part (everything before ": ")
                local type_part="${line%%: *}"
                local desc="${line#*: }"
                description="$desc"

                # Check for breaking change marker (! after type/scope)
                case "$type_part" in
                    *!*)
                        breaking="!"
                        type_part="${type_part%!}"
                        ;;
                esac

                # Check for scope
                case "$type_part" in
                    *\(*\)*)
                        scope=$(printf "%s" "$type_part" | sed 's/^[a-zA-Z]*//' | sed 's/^!//')
                        type="${type_part%%(*}"
                        ;;
                    *)
                        type="$type_part"
                        scope=""
                        ;;
                esac
                ;;
            *)
                # No colon-space separator found
                type=""
                description=""
                ;;
        esac
    else
        # Parse awk output
        local IFS_SAVE="$IFS"
        IFS='
'
        for line in $parsed; do
            case "$line" in
                TYPE=*) type="${line#TYPE=}" ;;
                SCOPE=*) scope="${line#SCOPE=}" ;;
                BREAKING=*) breaking="${line#BREAKING=}" ;;
                DESC=*) description="${line#DESC=}" ;;
            esac
        done
        IFS="$IFS_SAVE"
    fi

    # Validate type
    if [ -z "$type" ]; then
        hg_log_error "Invalid commit message format."
        hg_log_error "Expected: type(scope): description"
        hg_log_error "Got:      ${first_line}"
        return $HG_EXIT_VALIDATION
    fi

    # Check type is allowed
    local type_found=0
    for t in $allowed_types; do
        if [ "$t" = "$type" ]; then
            type_found=1
            break
        fi
    done

    if [ "$type_found" -eq 0 ]; then
        hg_log_error "Invalid commit type: '${type}'."
        hg_log_error "Allowed types: $(printf "%s" "$allowed_types" | tr '\n' ' ')"
        return $HG_EXIT_VALIDATION
    fi

    # Check scope requirement
    if [ "$require_scope" = "true" ] && [ -z "$scope" ]; then
        hg_log_error "Commit scope is required but missing."
        hg_log_error "Use: ${type}(scope): ${description}"
        return $HG_EXIT_VALIDATION
    fi

    # Validate description is not empty
    if [ -z "$description" ]; then
        hg_log_error "Commit description is empty."
        hg_log_error "Expected: ${type}${scope}${breaking}: <description>"
        return $HG_EXIT_VALIDATION
    fi

    # Check that description starts with a capital letter (conventional commits style)
    local first_char
    first_char=$(printf "%s" "$description" | cut -c1)
    case "$first_char" in
        [a-z])
            hg_log_warn "Description should start with a capital letter."
            # Not a hard error, just a warning
            ;;
    esac

    return $HG_EXIT_OK
}

# --- List available types ---
hg_list_types() {
    local config_file="${1:-$(hg_find_root)/.hookguard.yml}"
    local types
    types=$(hg_get_allowed_types "$config_file")

    printf "${HG_COLOR_BOLD}Available conventional commit types:${HG_COLOR_RESET}\n"
    for t in $types; do
        case "$t" in
            feat)  printf "  ${HG_COLOR_GREEN}%-10s${HG_COLOR_RESET} A new feature\n" "feat" ;;
            fix)   printf "  ${HG_COLOR_GREEN}%-10s${HG_COLOR_RESET} A bug fix\n" "fix" ;;
            docs)  printf "  ${HG_COLOR_CYAN}%-10s${HG_COLOR_RESET} Documentation changes\n" "docs" ;;
            style) printf "  ${HG_COLOR_YELLOW}%-10s${HG_COLOR_RESET} Code style (formatting, missing semicolons)\n" "style" ;;
            refactor) printf "  ${HG_COLOR_YELLOW}%-10s${HG_COLOR_RESET} Code refactoring\n" "refactor" ;;
            perf)  printf "  ${HG_COLOR_YELLOW}%-10s${HG_COLOR_RESET} Performance improvements\n" "perf" ;;
            test)  printf "  ${HG_COLOR_GREEN}%-10s${HG_COLOR_RESET} Adding or updating tests\n" "test" ;;
            build) printf "  ${HG_COLOR_CYAN}%-10s${HG_COLOR_RESET} Build system or dependencies\n" "build" ;;
            ci)    printf "  ${HG_COLOR_CYAN}%-10s${HG_COLOR_RESET} CI configuration changes\n" "ci" ;;
            chore) printf "  ${HG_COLOR_MAGENTA}%-10s${HG_COLOR_RESET} Maintenance tasks\n" "chore" ;;
            revert) printf "  ${HG_COLOR_RED}%-10s${HG_COLOR_RESET} Revert a previous commit\n" "revert" ;;
            *)     printf "  %-10s\n" "$t" ;;
        esac
    done

    printf "\n${HG_COLOR_BOLD}Format:${HG_COLOR_RESET}\n"
    printf "  type(scope)!: description    (breaking change)\n"
    printf "  type(scope): description     (with scope)\n"
    printf "  type: description            (minimal)\n"
    printf "\n${HG_COLOR_BOLD}Examples:${HG_COLOR_RESET}\n"
    printf "  feat(auth): add OAuth2 login flow\n"
    printf "  fix(api)!: remove deprecated v1 endpoint\n"
    printf "  docs: update API references\n"
}
