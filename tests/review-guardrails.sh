#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
repo="$tmp/repo"
mkdir "$repo"
cd "$repo"
git init -q
printf 'original\n' > tracked.txt
git add tracked.txt
git -c user.name=Fixture -c user.email=fixture@example.invalid commit -qm baseline
printf 'changed\n' > tracked.txt
printf 'untracked example\n' > 'not staged.txt'
unusual=$'two\nlines.txt'
printf 'multiline filename example\n' > "$unusual"
ln -s tracked.txt untracked-link

"$root/scripts/stage-packet.sh" HEAD > "$tmp/default.md"
grep -q 'changed' "$tmp/default.md"
if grep -q 'untracked example' "$tmp/default.md"; then
    echo "Unexpected untracked content in default packet" >&2
    exit 1
fi
"$root/scripts/stage-packet.sh" --include-untracked HEAD > "$tmp/opt-in.md"
grep -q 'untracked example' "$tmp/opt-in.md"
grep -q 'multiline filename example' "$tmp/opt-in.md"
if grep -q 'untracked-link' "$tmp/opt-in.md"; then
    echo "Unexpected untracked symlink in packet" >&2
    exit 1
fi
git add 'not staged.txt'
"$root/scripts/stage-packet.sh" HEAD > "$tmp/for-review.md"
grep -q 'untracked example' "$tmp/for-review.md"

# Synthetic marker only. Construct the assignment so review scanners never
# confuse the fixture source itself with a real credential.
marker='synthetic-fixture-only'
assignment="EXAMPLE_${TEST_LABEL:-API_KEY}=$marker"
assert_private_rejection() {
    local section="$1"
    shift
    if "$@" > "$tmp/blocked.out" 2> "$tmp/blocked.err"; then
        echo "Expected credential rejection for $section" >&2
        exit 1
    fi
    test ! -s "$tmp/blocked.out"
    grep -q "possible credential in $section" "$tmp/blocked.err"
    if grep -qF "$marker" "$tmp/blocked.err"; then
        echo "Credential value leaked to stderr" >&2
        exit 1
    fi
}

printf '%s\n' "$assignment" >> tracked.txt
assert_private_rejection diff "$root/scripts/stage-packet.sh" HEAD
printf 'changed\n' > tracked.txt
assert_private_rejection summary env SUMMARY="$assignment" "$root/scripts/stage-packet.sh" HEAD
assert_private_rejection 'focus questions' env QUESTIONS="$assignment" "$root/scripts/stage-packet.sh" HEAD
printf '%s\n' "$assignment" > "$tmp/previous.md"
assert_private_rejection 'previous review' env PREV_RESPONSE="$tmp/previous.md" "$root/scripts/stage-packet.sh" HEAD
printf '%s\n' "$assignment" > 'not staged again.txt'
"$root/scripts/stage-packet.sh" HEAD > /dev/null
assert_private_rejection diff "$root/scripts/stage-packet.sh" --include-untracked HEAD

cat > "$tmp/reviewer" <<'STUB'
#!/usr/bin/env bash
if [ "${1:-}" = "--version" ]; then
    echo "review-fixture 1.0"
    exit 0
fi
cat >/dev/null
printf '%s' "$REVIEW_FIXTURE"
STUB
chmod 700 "$tmp/reviewer"

assert_verdict() {
    local expected="$1" fixture="$2" actual=0
    REVIEW_FIXTURE="$fixture" AI_COLLAB_TIMEOUT=5 AI_COLLAB_CLAUDE_CMD="$tmp/reviewer" \
        "$root/scripts/request-review.sh" claude "$tmp/for-review.md" \
        > "$tmp/review.out" 2> "$tmp/review.err" || actual=$?
    if [ "$actual" -ne "$expected" ]; then
        printf 'Expected review exit %s, got %s\n' "$expected" "$actual" >&2
        return 1
    fi
    [ "$(cat "$tmp/review.out")" = "$fixture" ]
}

assert_verdict 0 $'## Verdict\nAPPROVE\n\n## Reason\nChecked the scope.'
assert_verdict 10 $'## Verdict\r\n\r\nCONCERNS\r\n\r\n## Reason\r\nOne concern.'
assert_verdict 20 $'## Verdict\nBLOCK\n\n## Reason\nChanges needed.'
assert_verdict 6 $'## Verdict\nUNCLEAR\n\n## Reason\nReview incomplete.'
assert_verdict 6 $'## Reason\nReview incomplete.'
assert_verdict 6 $'## Verdict\n\n## Reason\nReview incomplete.'
assert_verdict 6 $'## Verdict\nAPPROVE WITH CONDITIONS\n\n## Reason\nReview incomplete.'
assert_verdict 6 $'## Verdict\nAPPROVE\nBLOCK\n\n## Reason\nReview incomplete.'
assert_verdict 6 $'## Verdict\nAPPROVE\n\n## Verdict\nBLOCK'
echo 'Review guardrails: passed'
