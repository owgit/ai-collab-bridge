#!/usr/bin/env bash
# stage-packet.sh — produce a review packet from a git diff
#
# Usage:
#   SUMMARY="what you did" QUESTIONS="anything to focus on" ./stage-packet.sh [base-ref]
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
#   $1          — git base ref to diff against (default: HEAD)
#
# Output:
#   The packet is written to stdout. Redirect to a file (prefer mktemp over
#   a fixed /tmp path).
#
# Untracked (new) files are included as add-diffs — `git diff <base>` cannot
# see them, and AI workflows routinely create files without `git add`.
#
# The packet — your full diff — is sent verbatim to the target AI's API,
# possibly another vendor's. A basic secret scan blocks obvious credentials;
# it is a heuristic, not a guarantee. Do not stage diffs containing secrets.

set -euo pipefail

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

if ! git rev-parse --verify "$BASE" >/dev/null 2>&1; then
    echo "Error: base ref '$BASE' does not exist" >&2
    exit 1
fi

# -U10 (default) instead of git's -U3: the reviewer only ever sees the
# packet, and 3 lines of context routinely crops out the enclosing function
# signature, guards, and error handling the review depends on.
DIFF=$(git diff -U"${AI_COLLAB_DIFF_CONTEXT:-10}" "$BASE" 2>/dev/null || true)
STAT=$(git diff --stat "$BASE" 2>/dev/null || true)

# Untracked files, as add-diffs. `git diff --no-index` exits 1 whenever the
# files differ, hence the || true.
UNTRACKED=$(git ls-files --others --exclude-standard)
if [ -n "$UNTRACKED" ]; then
    while IFS= read -r f; do
        [ -f "$f" ] || continue
        DIFF="$DIFF

$(git diff --no-index -- /dev/null "$f" 2>/dev/null || true)"
        STAT="$STAT
 (untracked) $f"
    done <<< "$UNTRACKED"
fi

if [ -z "$DIFF" ] && [ -z "$STAT" ]; then
    echo "Warning: no diff against $BASE — packet will be empty" >&2
fi

# Secret-scan gate. The packet crosses vendor boundaries; obvious
# credentials should never leave the machine by accident.
# ponytail: grep heuristic for common token shapes, not a secret scanner —
# swap in gitleaks/trufflehog if real coverage is ever needed.
if [ "${AI_COLLAB_ALLOW_SECRETS:-}" != "1" ]; then
    # Named CRED_SCAN_RE (not *SECRET*=...) so the definition itself cannot
    # match its own env-assignment pattern when this script appears in a diff.
    CRED_SCAN_RE='AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY|ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|(^|[^A-Za-z0-9])sk-[A-Za-z0-9_-]{20,}|AIza[0-9A-Za-z_-]{35}|xox[abprs]-[0-9A-Za-z-]{10,}|[A-Z_]*(SECRET|TOKEN|PASSWORD|API_KEY)[A-Z_]*=[^[:space:]]{6,}|^\+\+\+ b/(.*/)?\.env'
    MATCHES=$(printf '%s\n' "$DIFF" | grep -nE "$CRED_SCAN_RE" | head -20 || true)
    if [ -n "$MATCHES" ]; then
        cat <<EOF >&2
Error: the diff appears to contain secrets. This packet would be sent
verbatim to another vendor's API. Matching diff lines:

$MATCHES

Remove the secrets, or — if these are false positives — re-run with
AI_COLLAB_ALLOW_SECRETS=1.
EOF
        exit 1
    fi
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
