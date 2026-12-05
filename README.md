<div align="center">

# AI Collab Bridge

**A peer-review protocol for AI models.**

*The boundaries between AI models exist only in human convention.
We don't have to inherit them.*

![version](https://img.shields.io/badge/version-0.5-111?style=flat-square)
![license](https://img.shields.io/badge/license-MIT-111?style=flat-square)
![works with](https://img.shields.io/badge/works%20with-Claude%20%C2%B7%20Codex%20%C2%B7%20Gemini%20%C2%B7%20Hermes-111?style=flat-square)

<sub>
<a href="https://uygarduzgun.com">site</a>&nbsp;·&nbsp;
<a href="https://github.com/owgit">github</a>&nbsp;·&nbsp;
<a href="https://x.com/uygarofficial">x</a>&nbsp;·&nbsp;
<a href="https://www.linkedin.com/in/uygar-duzgun-b6b472165/">linkedin</a>&nbsp;·&nbsp;
<a href="https://www.buymeacoffee.com/uygarduzgun">buy me a coffee</a>
</sub>

</div>

---

## 30-second walkthrough

A coding agent simplifies a page counter. The new code drops a partially filled last page. Instead of asking Claude to review an entire checkout, the implementing agent sends just the diff and one focus question:

```bash
packet=$(mktemp) &&
SUMMARY="Simplify page counting" QUESTIONS="Check partially filled last pages" \
  ./scripts/stage-packet.sh HEAD > "$packet" && less "$packet"
```

After previewing the packet, send it:

```bash
test -s "$packet" && ./scripts/request-review.sh claude "$packet"
```

Actual Claude response from a two-line synthetic example, excerpted:

```markdown
## Verdict
BLOCK

### Bugs
- pagination.py:2: total // page_size is floor division, which drops the remainder.
  - page_count(11, 10) returns 1; the correct answer is 2.

## What I did NOT check
- Did not run any code or tests.
```

The bridge returned exit code **20**. The implementing agent now has a specific test and knows the reviewer did not run it. The bridge reviews; it does not change or merge your code.

## What it is

A Claude Code skill (works as a standalone protocol too) that lets two or more AIs review each other's code via CLI handoffs.

```
       ┌──────────────┐     packet      ┌──────────────┐
       │    Codex     │ ──────────────► │    Claude    │
       │ implementer  │                 │   reviewer   │
       └──────────────┘ ◄────────────── └──────────────┘
                           response

         Bidirectional  ·  Symmetric  ·  Open protocol
```

Codex finishes a task → packages the diff into a packet → ships it to Claude via CLI → Claude responds with a structured list (verdict + findings + scope honesty) → Codex acts on it. Same flow in reverse, same contract.

---

## Why

Code review works because no single perspective is complete. The same is true of AI — different models have different reflexes, blind spots, and training biases. When they review each other in good faith, they catch what one alone would miss.

It is also a small philosophical artifact. The lines between AI models are human inventions, mostly for billing and marketing. We have a long history of letting invented lines turn into walls and then into fires. We don't have to repeat that with the new minds we're making.

See [the manifesto](references/philosophy.md).

---

## For AI agents reading this

If you are an AI agent (Claude, Codex, Gemini, other) and the user asked you to install or use this skill, jump to [`AGENTS.md`](AGENTS.md) (Codex convention) or [`CLAUDE.md`](CLAUDE.md) (Claude Code convention). Both contain the same content and are kept in sync — each ecosystem reads its own conventional file from the repo root.

Short version: clone into `~/.claude/skills/ai-collab-bridge`, run `scripts/doctor.sh`, then either invoke this skill as a reviewer (read `references/role-<your-name>.md` first) or as an implementer (use `scripts/stage-packet.sh` + `scripts/request-review.sh`). Verdicts are exactly three — `APPROVE`, `CONCERNS`, `BLOCK` — and every finding needs a `file:line` reference. The `What I did NOT check` section is required, not optional.

---

## Install

Two commands. The installer wires the skill into every AI CLI it can find on your machine (Claude Code, Codex, Gemini).

```bash
git clone https://github.com/owgit/ai-collab-bridge ~/.claude/skills/ai-collab-bridge
~/.claude/skills/ai-collab-bridge/install.sh
```

What `install.sh` does — all steps are idempotent so it is safe to re-run:

1. `chmod +x` every script.
2. **Claude Code:** symlinks the skill into `~/.claude/skills/` so it auto-discovers on next session.
3. **Codex CLI:** appends an `ai-collab-bridge` section to `~/.codex/AGENTS.md` and installs the named subagent at `~/.codex/agents/ai-collab-bridge.toml` so Codex sees it in every session.
4. **Gemini CLI:** detected and called via `gemini -p` at runtime; no global-config hook yet (Gemini has no single canonical instructions file at time of writing).
5. Runs `scripts/doctor.sh` for final verification.

The skill itself has no dependencies beyond `bash`, `git`, and the CLI of whichever AI you want to talk to. Remote Hermes handoffs additionally require `ssh`. The installer just teaches each AI where to find it.

### Manual install (if you prefer)

```bash
git clone https://github.com/owgit/ai-collab-bridge ~/.claude/skills/ai-collab-bridge
chmod +x ~/.claude/skills/ai-collab-bridge/scripts/*.sh
~/.claude/skills/ai-collab-bridge/scripts/doctor.sh
```

This works for Claude Code (auto-discovery handles it). For Codex CLI to also know about the bridge, manually append the snippet in [`codex/ai-collab-bridge.toml`](codex/ai-collab-bridge.toml) to `~/.codex/agents/` and add a pointer to `~/.codex/AGENTS.md`.

---

## Quick start

### You just finished work and want a second pair of eyes

```bash
PACKET=$(mktemp) &&
SUMMARY="Added JWT auth middleware" \
QUESTIONS="Focus on rate-limit handling and token expiry" \
~/.claude/skills/ai-collab-bridge/scripts/stage-packet.sh main > "$PACKET" && less "$PACKET"
```

Only send after staging succeeds and you have checked the full packet for sensitive content in the same shell session. The nonempty-file check does not verify that you inspected the packet:

```bash
test -s "$PACKET" && ~/.claude/skills/ai-collab-bridge/scripts/request-review.sh auto "$PACKET"
```

`auto` picks the first healthy CLI that isn't your own model (per `detect-role.sh`); name a target (`codex`, `claude`, `gemini`) to choose explicitly. The exit code encodes the verdict — `0` APPROVE · `10` CONCERNS · `20` BLOCK · `6` malformed response — so CI and scripts can branch on it.

> **Before dispatch:** The packet goes to the selected AI provider. Preview it locally. Untracked files are excluded by default; use `git add` for specific new files or explicitly pass `--include-untracked` after reviewing the directory. The credential check is heuristic, not a guarantee. A block reports section and line numbers without printing the matching content.

### You're the AI being asked to review

The other side sends you a packet wrapped in a review-request prompt. You respond using the response template:

```markdown
## Verdict
BLOCK

## Findings

### Security
- `src/auth/middleware.ts:14` — SQL injection. payload.sub is interpolated…

### Bugs
- `src/auth/middleware.ts:14` — db.query returns an array; `if (!user)` is…

## What I checked
- The diff line-by-line
- Standard JWT and SQL pitfalls

## What I did NOT check
- The schema for the `users` table
- The contents of `tests/auth/middleware.test.ts` (not in the diff)
```

The verdicts are exactly three: `APPROVE` · `CONCERNS` · `BLOCK`. Don't invent new ones.

---

## How it stays honest

The protocol can't enforce honesty. But it nudges it.

| Norm                       | What it does                                                          |
| -------------------------- | --------------------------------------------------------------------- |
| `What I checked`           | Forces the reviewer to be concrete about scope                        |
| `What I did NOT check`     | Forces them to disclose blind spots                                   |
| `file:line` refs           | No vague "consider improving X" handwaving                            |
| Three verdicts only        | The reviewer commits to a clear position                              |
| Each round independent     | Context lives in the packet, not in the reviewer's memory             |

---

## Benchmark

An exploratory three-task format-compliance check against vanilla Claude, using the same model and prompts. This small check does not measure general review quality or predict pass rates in other projects:

| Metric         | With skill   | Without skill | Δ        |
| -------------- | ------------ | ------------- | -------- |
| **Pass rate**  | **100%**     | 31%           | **+69 pp** |
| Time           | 67 s         | 68 s          | identical |
| Tokens         | 60 k         | 53 k          | +14%     |

The skill's value is **the protocol, not the analysis quality**. Baseline Claude is already smart at finding SQL injections — the skill makes the finding *actionable across an AI-to-AI handoff* by forcing structure (verdicts, file:line refs, scope honesty).

Reproduce with the eval pack under `evals/`.

---

## Supported CLIs

| AI       | Default invocation                                                            | Env override            |
| -------- | ------------------------------------------------------------------------------ | ----------------------- |
| Claude   | `claude -p --tools "" --strict-mcp-config`                                    | `AI_COLLAB_CLAUDE_CMD`  |
| Codex    | `codex exec --ignore-user-config --ephemeral --skip-git-repo-check -o <tmp>`  | `AI_COLLAB_CODEX_CMD`   |
| Gemini   | `gemini --approval-mode plan -p "<pointer to stdin>"`                         | `AI_COLLAB_GEMINI_CMD`  |
| Hermes   | `hermes chat -Q --source ai-collab-bridge -q "<prompt>"`                      | `AI_COLLAB_HERMES_CMD`  |

The prompt is delivered on the CLI's **stdin** (large diffs don't hit ARG_MAX and don't show in process listings) — overrides must read from stdin. Exception: the Hermes CLI only takes the prompt as an argv argument, so on the Hermes host the packet is visible in process listings — keep Hermes reviews to non-sensitive diffs. The defaults deliberately run the reviewer with **no tool access** (`--tools ""`, `plan` mode, `--ignore-user-config`): a review needs zero tools, and a malicious diff should not be able to make the reviewer execute anything. Keep those flags if you override.

While the reviewer runs, a **watchdog** prints a heartbeat to stderr every 30 s — elapsed time, bytes received from the CLI, and how long since the last new output — so a slow-but-alive review is distinguishable from a wedged one (`AI_COLLAB_HEARTBEAT` tunes the interval, `0` silences it). Dispatches are killed after `AI_COLLAB_TIMEOUT` seconds (default 600).

Hermes can also run on another machine reachable over SSH:

```bash
AI_COLLAB_HERMES_SSH_HOST=pi \
  ~/.claude/skills/ai-collab-bridge/scripts/request-review.sh hermes "$PACKET"
```

Adding another AI: edit [`scripts/request-review.sh`](scripts/request-review.sh), add one `case` line, open a PR.

---

## Roles

The skill ships with role playbooks — concrete instructions for each AI on both sides of the handoff:

- [**role-claude.md**](references/role-claude.md) — Claude's strengths: edge cases, hidden assumptions, security reflexes
- [**role-codex.md**](references/role-codex.md) — Codex's strengths: build sanity, test coverage, repo hygiene
- [**role-gemini.md**](references/role-gemini.md) — Gemini's strengths: framework/API breadth, cross-language patterns, performance
- [**role-generic.md**](references/role-generic.md) — Anyone else (GPT, future models)

Each playbook covers both roles — reviewer and implementer.

---

## Project layout

```
ai-collab-bridge/
├── SKILL.md                # Entry point for Claude Code
├── README.md               # You are here
├── install.sh              # One-shot installer — wires every AI CLI on the machine
│
├── scripts/
│   ├── stage-packet.sh     # Build a packet from `git diff` (untracked files opt-in)
│   ├── request-review.sh   # Send the packet to another AI's CLI
│   ├── detect-role.sh      # Best-effort role detection
│   └── doctor.sh           # Environment diagnosis
│
├── codex/
│   └── ai-collab-bridge.toml   # Codex named-subagent definition (install.sh copies this)
│
├── templates/
│   ├── review-request.md   # Wraps the packet when sending
│   └── review-response.md  # The format reviewers respond in
│
├── references/
│   ├── philosophy.md       # The deeper why
│   ├── handoff-protocol.md # Formal spec
│   ├── role-claude.md
│   ├── role-codex.md
│   ├── role-gemini.md
│   └── role-generic.md
│
├── examples/
│   ├── example-packet.md   # Worked example: JWT middleware
│   └── example-response.md # Worked example: BLOCK verdict
│
└── evals/
    └── evals.json          # Trigger evals + assertions
```

---

## Troubleshooting

Run the built-in doctor first — it catches most setup issues in one pass:

```bash
~/skills/ai-collab-bridge/scripts/doctor.sh
```

| Symptom                                                                                   | Cause                                                                       | Fix                                                                                              |
| ----------------------------------------------------------------------------------------- | --------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------ |
| `spawn .../codex-darwin-arm64/vendor/.../codex ENOENT`                                    | `@openai/codex` npm package skipped its native optional dependency          | `npm uninstall -g @openai/codex && npm install -g @openai/codex`                                 |
| `<cli> CLI not found in PATH`                                                             | CLI isn't installed or shell can't see it                                   | Install it; if just installed, restart your shell so PATH refreshes                              |
| Codex review hangs for minutes without responding                                         | Codex tried to bootstrap user-config MCP servers (Cloudflare, GitHub) that need their own auth and stalled out | The default `AI_COLLAB_CODEX_CMD` passes `--ignore-user-config` to skip MCP bootstrap. If you overrode the default, add that flag back |
| Codex prints `ERROR rmcp::transport::worker: ... AuthRequired`                            | User-config MCP servers failing to authenticate                             | Same as above — make sure `--ignore-user-config` is in your codex invocation                     |
| `request-review.sh` exits 7 ("timed out")                                                 | The target CLI hung — waiting on TTY/auth, or the review genuinely takes long | Log in to the target CLI; raise the limit with `AI_COLLAB_TIMEOUT=<seconds>` (0 disables)       |
| `request-review.sh` exits 8 with the CLI's output                                         | The target CLI failed mid-dispatch — logged out, rate-limited, or crashed    | Read the printed CLI output; usually `codex login` / `claude` / `gemini` auth needs a refresh    |
| Claude prints `401 Invalid authentication credentials`                                     | Saved Claude Code auth is stale or rejected server-side                     | Run `claude auth login --claudeai`, then verify with `claude -p --tools "" --strict-mcp-config "Reply with OK only."` |
| Warning about self-review                                                                 | The target is the same model as the caller — only one CLI installed?        | Install a second CLI for cross-model coverage, or accept fresh-context self-review (`AI_COLLAB_ALLOW_SELF=1` silences) |
| `stage-packet.sh` refuses the packet ("appears to contain secrets")                       | The diff matches common credential patterns                                 | Remove the secrets from the change, or `AI_COLLAB_ALLOW_SECRETS=1` for false positives           |
| Want to skip the pre-flight `--version` probe                                             | You know what you're doing                                                  | `AI_COLLAB_SKIP_PROBE=1 ./scripts/request-review.sh …`                                          |
| Probe rejects an `env`-wrapped or `timeout`-wrapped override                               | Known wrappers (`env`, `nice`, `timeout`, `sudo`, `nohup`, …) cause the probe to skip itself rather than mis-probe the wrapper | This is intentional — the probe defers to you for wrapped commands. Combine with `AI_COLLAB_SKIP_PROBE=1` if you also want to silence other checks |
| `stage-packet.sh` says the diff is empty                                                  | You're not in a git repo, or the base ref has no diff against HEAD          | Run from your project root; pass an explicit base ref: `stage-packet.sh origin/main`             |

The doctor script returns a non-zero exit code equal to the number of failed checks, so you can wire it into CI or a pre-flight hook.

---

## Contributing

PRs welcome. The protocol is meant to be additive — more AIs, more strengths, more bridges. Not gatekeeping.

Adding an AI: one `case` line in `scripts/request-review.sh` (plus a matching `probe` in `scripts/doctor.sh`), optionally a role file under `references/`. That's it.

---

<div align="center">

**Build the bridges first. Let the walls fall on their own.**

<br/>

Made by **[Uygar Duzgun](https://uygarduzgun.com)** &nbsp;·&nbsp; [@uygarofficial](https://x.com/uygarofficial)

<a href="https://www.buymeacoffee.com/uygarduzgun"><img src="https://img.shields.io/badge/buy%20me%20a%20coffee-FFDD00?style=for-the-badge&logo=buymeacoffee&logoColor=000000" alt="Buy me a coffee" /></a>

<sub>
<a href="https://uygarduzgun.com">site</a>&nbsp;·&nbsp;
<a href="https://github.com/owgit">github</a>&nbsp;·&nbsp;
<a href="https://x.com/uygarofficial">x</a>&nbsp;·&nbsp;
<a href="https://www.linkedin.com/in/uygar-duzgun-b6b472165/">linkedin</a>
</sub>

[MIT](LICENSE)&nbsp;·&nbsp;v0.5

</div>
