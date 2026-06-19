#!/usr/bin/env bash
#
# hookguard — lib/checks.sh
# Pre-commit checks (linting, formatting, validation).
# Compatible with bash 3.2+ on macOS.

# shellcheck source=lib/utils.sh
source "$(dirname "${BASH_SOURCE[0]}")/utils.sh"

# --- Run pre-commit checks ---
# If --staged is passed, runs on files from git diff --cached --name-only
# Otherwise, runs on all files matching patterns in the repo
hg_run_checks() {
    local staged_only=0
    local config_file=""

    # Parse arguments
    while [ $# -gt 0 ]; do
        case "$1" in
            --staged) staged_only=1 ;;
            -c|--config) config_file="$2"; shift ;;
            *) hg_log_warn "Unknown option for check: $1" ;;
        esac
        shift
    done

    hg_require_git_repo

    # Find config
    if [ -z "$config_file" ]; then
        config_file="$(hg_find_root)/.hookguard.yml"
    fi

    if [ ! -f "$config_file" ]; then
        hg_log_error "No .hookguard.yml found at ${config_file}"
        return $HG_EXIT_CONFIG
    fi

    # Get list of changed files
    local files=""
    if [ "$staged_only" -eq 1 ]; then
        files=$(git diff --cached --name-only --diff-filter=ACM 2>/dev/null)
        if [ -z "$files" ]; then
            hg_log_info "No staged files to check."
            return $HG_EXIT_OK
        fi
    else
        # Check all tracked files
        files=$(git ls-files 2>/dev/null)
        if [ -z "$files" ]; then
            hg_log_info "No tracked files to check."
            return $HG_EXIT_OK
        fi
    fi

    local total_checks=0
    local passed=0
    local failed=0

    # Parse check definitions from YAML using awk
    # The awk outputs a structured format:
    #   ITEM_START
    #   NAME: check-name
    #   CMD: command
    #   PATTERN: pattern
    #   ITEM_END
    local parsed
    parsed=$(awk '
    BEGIN {
        in_checks = 0
        in_item = 0
        in_patterns = 0
        name = ""
        cmd = ""
    }

    # Start of checks section
    /^    checks:/ { in_checks = 1; next }

    # End of checks section (indent level < 6 spaces)
    in_checks == 1 && ($0 ~ /^[^ ]/ || $0 ~ /^  [a-z]/) {
        if (in_item) { print "ITEM_END"; in_item = 0 }
        in_checks = 0
        next
    }

    # New check item
    in_checks == 1 && $0 ~ /^      - name:/ {
        if (in_item) { print "ITEM_END" }
        in_item = 1
        in_patterns = 0
        name = $0
        sub(/^[ \t]*- name:[ \t]*/, "", name)
        sub(/[ \t]*$/, "", name)
        gsub(/^"/, "", name)
        gsub(/"$/, "", name)
        cmd = ""
        print "ITEM_START"
        print "NAME: " name
        next
    }

    # Command property
    in_checks == 1 && in_item == 1 && $0 ~ /^        command:/ {
        cmd = $0
        sub(/^[ \t]*command:[ \t]*/, "", cmd)
        sub(/[ \t]*$/, "", cmd)
        gsub(/^"/, "", cmd)
        gsub(/"$/, "", cmd)
        print "CMD: " cmd
        next
    }

    # Patterns (inline list or block list start)
    in_checks == 1 && in_item == 1 && $0 ~ /^        patterns:/ {
        in_patterns = 1
        rest = $0
        sub(/^[ \t]*patterns:[ \t]*\[/, "", rest)
        if (rest != $0) {
            # Inline list: patterns: ["*.sh", "*.py"]
            gsub(/\]/, "", rest)
            split(rest, pats, ",")
            for (i in pats) {
                p = pats[i]
                gsub(/^[ \t]*"/, "", p)
                gsub(/"[ \t]*$/, "", p)
                gsub(/^[ \t]+/, "", p)
                gsub(/[ \t]+$/, "", p)
                if (p != "") print "PATTERN: " p
            }
            in_patterns = 0
        }
        next
    }

    # Pattern list items (block list format)
    in_checks == 1 && in_item == 1 && $0 ~ /^          - / {
        if (in_patterns) {
            p = $0
            sub(/^[ \t]*- /, "", p)
            gsub(/^"/, "", p)
            gsub(/"$/, "", p)
            gsub(/^[ \t]+/, "", p)
            gsub(/[ \t]+$/, "", p)
            if (p != "") print "PATTERN: " p
        }
        next
    }

    # End of patterns (another property at same level)
    in_checks == 1 && in_item == 1 && $0 ~ /^        [a-z]/ {
        if ($0 !~ /^        patterns:/ && $0 !~ /^        command:/) {
            in_patterns = 0
        }
    }

    END {
        if (in_item) { print "ITEM_END" }
    }
    ' "$config_file" 2>/dev/null)

    # Process the structured awk output
    local current_name=""
    local current_cmd=""
    local current_patterns=""
    local in_item=0

    local IFS_SAVE="$IFS"
    IFS='
'
    for line in $parsed; do
        [ -z "$line" ] && continue
        case "$line" in
            ITEM_START)
                in_item=1
                current_name=""
                current_cmd=""
                current_patterns=""
                ;;
            ITEM_END)
                if [ "$in_item" -eq 1 ] && [ -n "$current_name" ] && [ -n "$current_cmd" ]; then
                    _hg_run_single_check "$current_name" "$current_cmd" "$current_patterns" "$files"
                    local rc=$?
                    total_checks=$((total_checks + 1))
                    if [ "$rc" -eq 0 ]; then
                        passed=$((passed + 1))
                    else
                        failed=$((failed + 1))
                    fi
                fi
                in_item=0
                ;;
            NAME:\ *)
                current_name="${line#NAME: }"
                ;;
            CMD:\ *)
                current_cmd="${line#CMD: }"
                ;;
            PATTERN:\ *)
                local p="${line#PATTERN: }"
                if [ -z "$current_patterns" ]; then
                    current_patterns="$p"
                else
                    current_patterns="$current_patterns
$p"
                fi
                ;;
        esac
    done
    IFS="$IFS_SAVE"

    # Summary
    printf "\n${HG_COLOR_BOLD}=== Pre-commit check summary ===${HG_COLOR_RESET}\n"
    printf "  Total checks: %d\n" "$total_checks"
    printf "  ${HG_COLOR_GREEN}Passed:${HG_COLOR_RESET}       %d\n" "$passed"
    if [ "$failed" -gt 0 ]; then
        printf "  ${HG_COLOR_RED}Failed:${HG_COLOR_RESET}       %d\n" "$failed"
    fi

    if [ "$failed" -gt 0 ]; then
        return $HG_EXIT_VALIDATION
    fi

    return $HG_EXIT_OK
}

# --- Run a single check against a set of files ---
# Arguments:
#   $1: check name
#   $2: command template (e.g., "grep -rnI '[[:space:]]$'")
#   $3: newline-separated list of patterns (e.g., "*.sh\n*.py")
#   $4: newline-separated list of files to check
_hg_run_single_check() {
    local name="$1"
    local cmd_template="$2"
    local patterns="$3"
    local all_files="$4"

    printf "\n${HG_COLOR_BOLD}[%s]${HG_COLOR_RESET} " "$name"

    # Filter files by patterns
    local matched_files=""
    local IFS_SAVE="$IFS"
    IFS='
'
    for file in $all_files; do
        [ -z "$file" ] && continue
        # Skip deleted files
        [ ! -f "$file" ] && continue

        local matched=0
        local IFS_PAT="$IFS"
        IFS='
'
        for pattern in $patterns; do
            [ -z "$pattern" ] && continue
            # Convert glob pattern to case pattern
            if _hg_glob_match "$file" "$pattern"; then
                matched=1
                break
            fi
        done
        IFS="$IFS_PAT"

        if [ "$matched" -eq 1 ]; then
            if [ -z "$matched_files" ]; then
                matched_files="$file"
            else
                matched_files="$matched_files
$file"
            fi
        fi
    done
    IFS="$IFS_SAVE"

    if [ -z "$matched_files" ]; then
        printf "${HG_COLOR_GREEN}SKIP${HG_COLOR_RESET} (no matching files)\n"
        return 0
    fi

    # Build and run the check command
    # The command template receives the matched files as arguments
    local cmd="$cmd_template"

    # Add file arguments
    local IFS_SAVE2="$IFS"
    IFS='
'
    for file in $matched_files; do
        cmd="$cmd '$file'"
    done
    IFS="$IFS_SAVE2"

    # Debug output
    [ -n "$HG_DEBUG" ] && echo "[DEBUG] Running: ${cmd}" >&2

    # Dry-run
    if [ -n "$HG_DRY_RUN" ]; then
        hg_log_info "[DRY-RUN] Would run: ${cmd}"
        printf "${HG_COLOR_GREEN}PASS${HG_COLOR_RESET} (dry-run)\n"
        return 0
    fi

    # Run the check
    local output
    output=$(eval "$cmd" 2>&1)
    local rc=$?

    # For commands like grep which do "detection" (output = findings):
    #   exit 0 + output     = issues found   = FAIL
    #   exit 1 + no output  = clean          = PASS
    # For commands that format/lint (output = errors):
    #   exit 0              = clean          = PASS
    #   exit non-zero       = issues found   = FAIL (with output)
    #
    # We handle detection checks specially

    case "$name" in
        trailing-whitespace|merge-conflict-markers)
            if [ "$rc" -eq 0 ] && [ -n "$output" ]; then
                # Detection check found issues
                printf "${HG_COLOR_RED}FAIL${HG_COLOR_RESET}\n"
                printf "    Findings:\n"
                local IFS_SAVE3="$IFS"
                IFS='
'
                for out_line in $output; do
                    printf "      %s\n" "$out_line"
                done
                IFS="$IFS_SAVE3"
                return 1
            else
                # No findings — clean
                printf "${HG_COLOR_GREEN}PASS${HG_COLOR_RESET}\n"
                return 0
            fi
            ;;
        *)
            # Standard checks: exit code 0 = pass, non-zero = fail
            if [ "$rc" -eq 0 ]; then
                printf "${HG_COLOR_GREEN}PASS${HG_COLOR_RESET}\n"
                return 0
            else
                if [ -n "$output" ]; then
                    printf "${HG_COLOR_RED}FAIL${HG_COLOR_RESET}\n"
                    printf "    Output:\n"
                    local IFS_SAVE4="$IFS"
                    IFS='
'
                    for out_line in $output; do
                        printf "      %s\n" "$out_line"
                    done
                    IFS="$IFS_SAVE4"
                else
                    printf "${HG_COLOR_RED}FAIL${HG_COLOR_RESET} (exit code ${rc})\n"
                fi
                return 1
            fi
            ;;
    esac
}

# --- Simple glob matching (bash 3.2 compatible) ---
# Matches a filename against a glob pattern like "*.sh"
_hg_glob_match() {
    local filename="$1"
    local pattern="$2"

    # Strip leading directory components for simple patterns like "*.sh"
    local basename_only
    basename_only=$(basename "$filename")

    case "$basename_only" in
        $pattern) return 0 ;;
    esac

    # Also check the full path
    case "$filename" in
        $pattern) return 0 ;;
        */$pattern) return 0 ;;
    esac

    return 1
}
