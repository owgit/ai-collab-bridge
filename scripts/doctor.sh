#!/usr/bin/env bash
# doctor.sh — diagnose the AI Collab Bridge environment
#
# Runs a series of checks and prints a status report. Use this when the
# bridge isn't working and you want to know why, or when onboarding to a
# new machine.
#
# Exit code is the number of failed checks (0 = all green).

set -uo pipefail

PASS=0
FAIL=0
WARN=0

green()  { printf "\033[32m%s\033[0m" "$1"; }
red()    { printf "\033[31m%s\033[0m" "$1"; }
yellow() { printf "\033[33m%s\033[0m" "$1"; }
dim()    { printf "\033[2m%s\033[0m" "$1"; }

ok()      { printf "  %s  %s\n" "$(green '✓')" "$1"; PASS=$((PASS+1)); }
fail()    { printf "  %s  %s\n" "$(red '✗')" "$1"; FAIL=$((FAIL+1)); }
warn()    { printf "  %s  %s\n" "$(yellow '!')" "$1"; WARN=$((WARN+1)); }
hint()    { printf "       %s\n" "$(dim "$1")"; }

# run_bounded <seconds> <cmd...> — same helper as request-review.sh, so one
# wedged CLI cannot hang the whole diagnostic run.
run_bounded() {
    local t="$1"; shift
    if command -v timeout >/dev/null 2>&1; then
        timeout "$t" "$@"
    elif command -v gtimeout >/dev/null 2>&1; then
        gtimeout "$t" "$@"
    elif command -v perl >/dev/null 2>&1; then
        perl -e 'alarm shift; exec @ARGV' "$t" "$@"
    else
        "$@"
    fi
}

echo
echo "AI Collab Bridge — environment doctor"
echo "======================================"
echo

# Skill layout check
SKILL_DIR=$(cd "$(dirname "$0")/.." && pwd)
echo "Skill directory: $SKILL_DIR"
echo

for f in SKILL.md templates/review-request.md templates/review-response.md \
         references/role-claude.md references/role-codex.md \
         references/role-gemini.md references/role-generic.md \
         references/handoff-protocol.md \
         scripts/stage-packet.sh scripts/request-review.sh scripts/detect-role.sh; do
    if [ -e "$SKILL_DIR/$f" ]; then
        ok "$f"
    else
        fail "$f missing"
    fi
done
echo

# Tooling
echo "Required tools:"
for tool in bash git; do
    if command -v "$tool" >/dev/null 2>&1; then
        ok "$tool: $(command -v "$tool")"
    else
        fail "$tool not found"
    fi
done
echo

# AI CLIs — only one is strictly required. Missing CLIs become warnings
# unless *all* are missing; broken installs (installed-but-failing) stay as
# real fails because the user clearly intended that CLI to work.
echo "AI CLIs (at least one must work):"
AI_HEALTHY=0
# probe_optional <full-cmd> <install-hint>
# Probes the first word of <full-cmd>, so AI_COLLAB_*_CMD overrides are
# diagnosed the same way request-review.sh dispatches them — a user who
# pointed a target at a different binary gets that binary checked, not the
# hardcoded name. Prints warn (yellow) for missing CLIs and fail (red) for
# installed-but-broken ones, so the color matches the classification.
probe_optional() {
    local full_cmd="$1"
    local hint="$2"
    local name="${full_cmd%% *}"

    # Same wrapper-word skip as request-review.sh's probe_cli: probing
    # `env`/`timeout`/... would mis-probe the wrapper, and a wrapped
    # override means the user knows what they're doing.
    case "$name" in
        env|nice|nohup|timeout|gtimeout|sudo|stdbuf|ionice|chrt|setsid)
            ok "wrapped override '$full_cmd' — probe skipped, assumed intentional"
            AI_HEALTHY=$((AI_HEALTHY+1))
            return 0
            ;;
    esac

    if ! command -v "$name" >/dev/null 2>&1; then
        warn "$name CLI not found in PATH (optional)"
        hint "install: $hint"
        return 1
    fi

    local out
    out=$(run_bounded 15 "$name" --version 2>&1) || {
        # Broken install — keep this as a hard fail. The user clearly meant
        # to have this CLI work, and a broken install is a problem to fix.
        if echo "$out" | grep -qE "ENOENT.*codex.*vendor|spawn.*codex.*ENOENT"; then
            fail "$name CLI installed but vendor binary missing"
            hint "fix: npm uninstall -g @openai/codex && npm install -g @openai/codex"
        else
            fail "$name --version failed: $(echo "$out" | head -1)"
            hint "try reinstalling, or override AI_COLLAB_$(echo "$name" | tr '[:lower:]' '[:upper:]')_CMD"
        fi
        return 1
    }

    local version
    version=$(echo "$out" | head -1)
    ok "$name CLI works: $version"
    AI_HEALTHY=$((AI_HEALTHY+1))
    return 0
}

probe_optional "${AI_COLLAB_CLAUDE_CMD:-claude}" "https://docs.claude.com/claude-code"
probe_optional "${AI_COLLAB_CODEX_CMD:-codex}"   "npm install -g @openai/codex"
probe_optional "${AI_COLLAB_GEMINI_CMD:-gemini}" "npm install -g @google/gemini-cli"

# Hermes is a niche target and may run remotely over SSH — only diagnose it
# when the user has opted in (SSH host set, or a hermes binary/override present).
if [ -n "${AI_COLLAB_HERMES_SSH_HOST:-}" ]; then
    ok "hermes configured over SSH host '$AI_COLLAB_HERMES_SSH_HOST' (remote — not probed)"
    AI_HEALTHY=$((AI_HEALTHY+1))
elif [ -n "${AI_COLLAB_HERMES_CMD:-}" ] || command -v hermes >/dev/null 2>&1; then
    probe_optional "${AI_COLLAB_HERMES_CMD:-hermes}" "Install Hermes Agent and ensure 'hermes' is on PATH"
fi

if [ "$AI_HEALTHY" -eq 0 ]; then
    fail "no working AI CLI found — at least one of claude/codex/gemini is required"
elif [ "$AI_HEALTHY" -eq 1 ]; then
    warn "only one AI CLI works — reviews fall back to same-model (self-review) mode"
    hint "cross-model review needs a second CLI; 'request-review.sh auto' handles either case"
fi
echo

# Git context (informational, not a fail condition)
echo "Git context (informational):"
if git rev-parse --git-dir >/dev/null 2>&1; then
    ok "currently inside a git repo: $(git rev-parse --show-toplevel)"
    if git diff --quiet 2>/dev/null && git diff --staged --quiet 2>/dev/null \
       && [ -z "$(git ls-files --others --exclude-standard 2>/dev/null)" ]; then
        warn "no working-tree changes — stage-packet.sh against HEAD would be empty"
    fi
else
    warn "not inside a git repo — stage-packet.sh will fail unless run from one"
fi
echo

# Summary
echo "Summary:"
printf "  %s pass · %s warn · %s fail\n" \
    "$(green "$PASS")" "$(yellow "$WARN")" "$(red "$FAIL")"
echo

exit "$FAIL"
