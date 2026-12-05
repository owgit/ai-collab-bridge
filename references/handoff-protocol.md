# Handoff protocol — formal spec

This file is the canonical reference for what a handoff looks like. If you're building tooling around the bridge, this is the contract you implement against.

## Packet format

A packet is a markdown document with these sections, in order:

````markdown
# Review packet

## Summary
<1-3 sentences describing the change>

## Specific focus questions
<bullet list or "(none — open review)">

## Changed files
```
<output of `git diff --stat <base>`>
```

## Diff
```diff
<output of `git diff <base>`>
```
````

The `scripts/stage-packet.sh` script produces exactly this format. Tooling that produces packets differently should still match this shape.

Three notes on the packet body:

- **Untracked files are excluded by default.** Use `git add` to include specific new files or pass `--include-untracked` before the base ref to include all non-ignored untracked regular files. Preview the packet before dispatch.
- **Fences may be longer than three backticks.** The fence around the stat and diff blocks grows to exceed the longest backtick run inside the content, so diff lines like `` ``` `` cannot terminate the block early. Consumers should treat the fence length as variable.
- **An optional `## Previous review` section** may appear after `Specific focus questions` on re-review rounds (see Re-requests below).

## Response format

A response is a markdown document with these sections:

```markdown
# Review response

## Verdict
APPROVE | CONCERNS | BLOCK

## Reason
<1-2 sentences>

## Findings

### Bugs
- `<path/to/file>:<line>` — Description.

### Security
- `<path/to/file>:<line>` — Description.

### Quality / style
- `<path/to/file>:<line>` — Description.

### Suggestions (non-blocking)
- Description.

## What I checked
- <list>

## What I did NOT check
- <list>
```

Sections with no items may be omitted.

## Verdicts

| Verdict | Meaning | Implementer action |
|---------|---------|--------------------|
| `APPROVE` | Work is good as-is | Ship |
| `CONCERNS` | There are issues but none are blocking | Triage; ship if you want, after considering each finding |
| `BLOCK` | At least one finding is a hard stop | Fix and re-request review |

There are no other valid verdicts. Start with `## Verdict` (optionally preceded by `# Review response`) and exactly one plain, unindented verdict value. Never wrap the verdict in a Markdown fence. Use prose rather than another verdict heading in examples. The parser checks raw lines, not rendered Markdown: the body may not contain a standalone `## Verdict` line (spaces or tabs around the heading and closing hashes are allowed), or a standalone `Verdict` line immediately underlined with hyphens. These lines are rejected even inside fenced examples. After the verdict value, the next nonblank line, if any, must start a Markdown heading (at most three leading spaces). Keep explanations in their own sections. The exit code validates the verdict only; it does not certify that the reason, findings, or scope disclosures are complete. Read the report for that evidence. A missing, ambiguous or malformed verdict is not approval.

## Re-requests

After material changes, stage a new packet and call the reviewer again. Each round is independent — the reviewer does not assume context from prior rounds unless the packet includes it.

The tooling supports this directly: save round 1's response to a file and pass it via `PREV_RESPONSE=<file>` when staging round 2. The packet then carries a `## Previous review` section, so the reviewer sees what was already found and fixed instead of re-litigating it.

You can also give shorter prior-round context in the `Summary` or `Specific focus questions` section. For example:

```
## Summary
Round 2 — addressed the SQL injection and the empty-array check from round 1.
Still using non-parameterized query for the audit log; question below.

## Specific focus questions
- Is it OK that the audit-log insert uses string interpolation? The values come from a server-controlled enum.
```

## CLI conventions

| Script | Behavior |
|--------|----------|
| `scripts/stage-packet.sh [--include-untracked] [base-ref]` | Produces a packet on stdout. Reads `SUMMARY`, `QUESTIONS`, and optional `PREV_RESPONSE` from env. Excludes untracked files unless opted in. Refuses packets that look like they contain credentials and reports locations without values. |
| `scripts/request-review.sh <target> <packet-path>` | Invokes the target AI's CLI with the packet wrapped in `templates/review-request.md` (plus the embedded response format). The prompt is delivered on the CLI's stdin. Returns the response on stdout; the exit code encodes the verdict (table below). Target `auto` picks the first healthy CLI that differs from your own role. |
| `scripts/detect-role.sh` | Returns `claude`, `codex`, `gemini`, or `unknown`. Best-effort. |
| `scripts/doctor.sh` | Environment diagnosis. Exit code = number of failed checks. |

### request-review.sh exit codes

| Exit | Meaning |
|------|---------|
| `0` | Dispatched — verdict `APPROVE` |
| `10` | Dispatched — verdict `CONCERNS` |
| `20` | Dispatched — verdict `BLOCK` |
| `6` | Dispatched, but the response contains no recognizable verdict — treat with suspicion |
| `7` | Reviewer CLI timed out (`AI_COLLAB_TIMEOUT`) |
| `8` | Reviewer CLI exited non-zero (its own exit code is on stderr) |
| `1`–`5` | Usage, packet, template, or CLI-install errors |

## Environment variables

| Variable | Purpose |
|----------|---------|
| `AI_COLLAB_ROLE` | Force a role for `detect-role.sh` (`claude` / `codex` / etc.) |
| `AI_COLLAB_CLAUDE_CMD` | Override the Claude invocation (default: `claude -p --tools "" --strict-mcp-config`) |
| `AI_COLLAB_CODEX_CMD` | Override the Codex invocation (default: `codex exec --ignore-user-config --ephemeral --skip-git-repo-check -o <tmp>`) |
| `AI_COLLAB_GEMINI_CMD` | Override the Gemini invocation (default: `gemini --approval-mode plan -p "<pointer to stdin>"`) |
| `AI_COLLAB_TIMEOUT` | Seconds before a dispatch is killed (default `600`, `0` disables) |
| `AI_COLLAB_HEARTBEAT` | Seconds between watchdog heartbeats on stderr while the reviewer runs (default `30`, `0` silences) |
| `AI_COLLAB_DIFF_CONTEXT` | Diff context lines in the packet (default `10`) |
| `AI_COLLAB_ALLOW_SELF=1` | Silence the self-review (same-model) warning |
| `AI_COLLAB_ALLOW_EMPTY=1` | Dispatch a packet that contains no diff |
| `AI_COLLAB_ALLOW_SECRETS=1` | Bypass the packet secret-scan gate |
| `AI_COLLAB_LOG_DIR` | If set, save timestamped packet+response copies there |
| `AI_COLLAB_SKIP_PROBE=1` | Skip the pre-flight `--version` probe |
| `PREV_RESPONSE` | Path to the previous round's response, embedded on re-review |

Override commands are whitespace-split (paths with spaces are unsupported) and receive the prompt on **stdin** — make sure an override reads from stdin rather than expecting an argv prompt. Exception: the Hermes target passes the prompt as an argv argument (`-q`), because the Hermes CLI has no stdin mode — on the Hermes host the packet is visible in process listings, so keep Hermes reviews to non-sensitive diffs.

## Honesty contract

The protocol does not — cannot — enforce honesty. It assumes both sides participate in good faith:

- The implementer accurately describes the change in the summary.
- The reviewer truthfully reports verdict and findings.
- Both sides honestly disclose what was and was not checked.

If any side is dishonest, the protocol degrades to noise. But in good-faith use, it's enough.
