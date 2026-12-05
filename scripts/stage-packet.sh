#!/usr/bin/env bash
# stage-packet.sh — produce a review packet from a git diff
#
# Usage:
#   SUMMARY="what you did" QUESTIONS="anything to focus on" ./stage-packet.sh [--include-untracked] [base-ref]
#
# Inputs (env):
#   $SUMMARY        — 1-3 sentence description of the change (strongly recommended;
#                     author-written prose, never copied from untrusted text)
#   $QUESTIONS      — optional bullet list of things to focus on
#   $PREV_RESPONSE  — optional path to the previous round's review response;
#                     embedded so the reviewer sees what earlier rounds said
#   $AI_COLLAB_DIFF_CONTEXT   — lines of diff context (default: 10)
#   $AI_COLLAB_ALLOW_SECRETS=1 — bypass the secret-scan gate
#
# Inputs (args):
#   --include-untracked — optional first argument; include new untracked files
#   base-ref            — Git base ref to diff against (default: HEAD)
#
# Output:
#   The packet is written to stdout. Redirect to a file (prefer mktemp over
#   a fixed /tmp path).
#
# Untracked files are excluded unless --include-untracked is passed. Git-added
# files are tracked changes and are included without that flag.
#
# The packet — your full diff — is sent verbatim to the target AI's API,
# possibly another vendor's. A basic secret scan blocks obvious credentials;
# it is a heuristic, not a guarantee. Do not stage diffs containing secrets.

set -euo pipefail

INCLUDE_UNTRACKED=0
if [ "${1:-}" = "--include-untracked" ]; then
    INCLUDE_UNTRACKED=1
    shift
fi
if [ "$#" -gt 1 ] || [[ "${1:-}" == -* ]]; then
    echo "Usage: $0 [--include-untracked] [base-ref]" >&2
    exit 1
fi
BASE="${1:-HEAD}"
SUMMARY="${SUMMARY:-(no summary provided — implementer should describe the change)}"
QUESTIONS="${QUESTIONS:-(none — open review)}"

# Neutralize markdown structure in env-provided prose so it cannot forge
# packet sections or open/close fences: column-0 '#' and backtick runs get
# indented one space, which demotes them to plain text.
SUMMARY=$(printf '%s\n' "$SUMMARY" | sed -e 's/^#/ #/' -e 's/^```/ ```/')
QUESTIONS=$(printf '%s\n' "$QUESTIONS" | sed -e 's/^#/ #/' -e 's/^```/ ```/')

if ! git rev-parse --git-dir >/dev/null 2>&1; then
    echo "Error: not inside a git repository" >&2
    exit 1
fi

if ! BASE_TREE=$(git rev-parse --verify "${BASE}^{tree}" 2>/dev/null); then
    echo "Error: base ref must resolve to a Git tree." >&2
    exit 1
fi

# -U10 (default) instead of git's -U3: the reviewer only ever sees the
# packet, and 3 lines of context routinely crops out the enclosing function
# signature, guards, and error handling the review depends on.
DIFF=$(git diff --no-ext-diff --no-textconv -U"${AI_COLLAB_DIFF_CONTEXT:-10}" "$BASE_TREE" --)
STAT=$(git diff --no-ext-diff --no-textconv --stat "$BASE_TREE" --)

# A no-index diff returns 1 for differences. Fail on other errors rather
# than emit a partial packet. NUL-delimited paths preserve unusual names.
if [ "$INCLUDE_UNTRACKED" = "1" ]; then
    untracked_list=$(mktemp "${TMPDIR:-/tmp}/ai-collab-untracked.XXXXXX")
    trap 'rm -f -- "$untracked_list"' EXIT
    if ! git ls-files --others --exclude-standard -z > "$untracked_list" 2>/dev/null; then
        echo "Error: could not list untracked files; packet not written." >&2
        exit 1
    fi
    while IFS= read -r -d '' f; do
        [ -f "$f" ] && [ ! -L "$f" ] || continue
        status=0
        added=$(git diff --no-ext-diff --no-textconv --no-index -- /dev/null "$f") || status=$?
        if [ "$status" -gt 1 ]; then
            echo "Error: could not read an untracked diff." >&2
            exit 1
        fi
        DIFF="$DIFF

$added"
        STAT="$STAT
 (untracked) $(printf '%q' "$f")"
    done < "$untracked_list"
fi

if [ -z "$DIFF" ] && [ -z "$STAT" ]; then
    echo "Warning: no diff against $BASE — packet will be empty" >&2
fi

# Optional previous-round review, so re-reviews don't re-litigate findings
# the reviewer has no memory of having made.
PREV_SECTION=""
if [ -n "${PREV_RESPONSE:-}" ]; then
    if [ -f "$PREV_RESPONSE" ]; then
        PREV_SECTION="
## Previous review

$(cat "$PREV_RESPONSE")
"
    else
        echo "Warning: PREV_RESPONSE '$PREV_RESPONSE' not readable — omitting the previous-review section" >&2
    fi
fi

# Scan every field that is sent, not just the diff. Print locations but never
# the contents or paths from matched lines; stderr often reaches CI logs.
if [ "${AI_COLLAB_ALLOW_SECRETS:-}" != "1" ]; then
    CRED_SCAN_RE='AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY|ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|(^|[^A-Za-z0-9])sk-[A-Za-z0-9_-]{20,}|AIza[0-9A-Za-z_-]{35}|xox[abprs]-[0-9A-Za-z-]{10,}|[A-Z_]*(SECRET|TOKEN|PASSWORD|API_KEY)[A-Z_]*=[^[:space:]]{6,}|^\+\+\+ b/(.*/)?\.env'
    scan_section() {
        local label="$1" matches
        # grep -E supports interval expressions on older Linux too. Keep
        # only line numbers and drain the pipe, so SIGPIPE cannot hide errors.
        if ! matches=$(
            set +e
            LC_ALL=C grep -nE -- "$CRED_SCAN_RE" 2>/dev/null |
                awk -F: 'NR <= 20 { print $1 }'
            statuses=("${PIPESTATUS[@]}")
            [ "${statuses[0]}" -le 1 ] && [ "${statuses[1]}" -eq 0 ]
        ); then
            echo "Error: the credential check failed; packet not written." >&2
            exit 1
        fi
        if [ -n "$matches" ]; then
            printf 'Error: possible credential in %s (section-relative lines):\n%s\nPacket not written. Remove the match before retrying.\n' \
                "$label" "$matches" >&2
            exit 1
        fi
    }
    scan_section "diff" <<< "$DIFF"
    scan_section "changed-file list" <<< "$STAT"
    scan_section "summary" <<< "$SUMMARY"
    scan_section "focus questions" <<< "$QUESTIONS"
    scan_section "previous review" <<< "$PREV_SECTION"
fi

# A diff context line like ' ```' is a valid CommonMark closing fence, so a
# static ``` fence can be terminated by the diff content itself (and the
# rest of the diff then reads as prose/instructions to the reviewer). Use a
# fence one backtick longer than the longest run found in the content.
fence_for() {
    local longest n
    # `|| true` on the grep: it exits 1 when the content has no backticks at
    # all (the common case), which would abort the script under
    # `inherit_errexit`-style shells even though awk prints a valid 0.
    longest=$(printf '%s\n' "$1" | { grep -oE '`+' || true; } | awk '{ if (length > m) m = length } END { print m + 0 }')
    n=$(( longest >= 3 ? longest + 1 : 3 ))
    printf '%*s' "$n" '' | tr ' ' '`'
}

STAT_FENCE=$(fence_for "$STAT")
DIFF_FENCE=$(fence_for "$DIFF")

cat <<EOF
# Review packet

## Summary
$SUMMARY

## Specific focus questions
$QUESTIONS
$PREV_SECTION
## Changed files
$STAT_FENCE
$STAT
$STAT_FENCE

## Diff
${DIFF_FENCE}diff
$DIFF
$DIFF_FENCE
EOF
