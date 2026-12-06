# AI Collab Bridge: CLI reference

[Back to the README](../README.md)

## Setup details

Use Bash, Git and a signed-in reviewer CLI. Run the scripts directly if you don't want to change your agent settings. The optional installer creates the Claude skill symlink, adds a Codex user-instructions pointer and copies the named agent definition when those CLIs are present. It detects Gemini without changing its config. Use the [canonical skill path](../README.md#install-the-skill) for the installer: the bundled Codex agent and user-instructions pointer expect that path, including on a Codex-only machine. Keep any existing skill checkout intact; the installer does not replace an existing link or Codex agent file. Restart the agent afterward.

To re-review a fix, point `PREV_RESPONSE` at the previous local Markdown response when staging. That response becomes part of the next packet; check it before dispatch. The [request template](../templates/review-request.md) and [response template](../templates/review-response.md) define the verdict and section format.

## Supported CLIs

| AI       | Default invocation                                                            | Env override            |
| -------- | ------------------------------------------------------------------------------ | ----------------------- |
| Claude   | `claude -p --tools "" --strict-mcp-config`                                    | `AI_COLLAB_CLAUDE_CMD`  |
| Codex    | `codex exec --ignore-user-config --ephemeral --skip-git-repo-check -o <tmp>`  | `AI_COLLAB_CODEX_CMD`   |
| Gemini   | `gemini --approval-mode plan -p "<pointer to stdin>"`                         | `AI_COLLAB_GEMINI_CMD`  |
| Hermes   | `hermes chat -Q --source ai-collab-bridge -q "<prompt>"`                      | `AI_COLLAB_HERMES_CMD`  |

Claude, Codex and Gemini receive the packet via stdin. CLI overrides for those targets must read stdin. Hermes receives the prompt as an argument, even over SSH, so it may be visible to local process inspection on the Hermes host. Use Hermes only with non-sensitive packets. CLI settings differ by provider: Claude disables built-in tools and ignores ordinary MCP config, Gemini uses plan mode, and Codex ignores user config. These are not equivalent to a universal read-only sandbox. Do not send untrusted or private material on the assumption that review mode will contain it.

While the reviewer runs, a **watchdog** prints a heartbeat to stderr every 30 s — elapsed time, bytes received from the CLI, and how long since the last new output — so a slow-but-alive review is distinguishable from a wedged one (`AI_COLLAB_HEARTBEAT` tunes the interval, `0` silences it). Dispatches are killed after `AI_COLLAB_TIMEOUT` seconds (default 600).

Hermes can also run on another machine reachable over SSH:

```bash
AI_COLLAB_HERMES_SSH_HOST=pi \
  bash "$HOME/ai-collab-bridge/scripts/request-review.sh" hermes "$packet"
```

Adding another AI: edit [`scripts/request-review.sh`](../scripts/request-review.sh), add one `case` line, open a PR.

---

## Troubleshooting

Run the built-in doctor first — it catches most setup issues in one pass:

```bash
bash "$HOME/ai-collab-bridge/scripts/doctor.sh"
```

| Symptom                                                                                   | Cause                                                                       | Fix                                                                                              |
| ----------------------------------------------------------------------------------------- | --------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------ |
| `spawn .../codex-darwin-arm64/vendor/.../codex ENOENT`                                    | `@openai/codex` npm package skipped its native optional dependency          | `npm uninstall -g @openai/codex && npm install -g @openai/codex`                                 |
| `<cli> CLI not found in PATH`                                                             | CLI isn't installed or shell can't see it                                   | Install it; if just installed, restart your shell so PATH refreshes                              |
| Codex review hangs for minutes without responding                                         | Codex tried to bootstrap user-config MCP servers (Cloudflare, GitHub) that need their own auth and stalled out | The default `AI_COLLAB_CODEX_CMD` passes `--ignore-user-config` to skip the CLI user configuration. If you supplied an override, compare its config behavior with the default |
| Codex prints `ERROR rmcp::transport::worker: ... AuthRequired`                            | User-config MCP servers failing to authenticate                             | Check whether the failing MCP servers are needed for the review. Compare your override with the default                     |
| `request-review.sh` exits 7 ("timed out")                                                 | The target CLI hung — waiting on TTY/auth, or the review genuinely takes long | Log in to the target CLI; raise the limit with `AI_COLLAB_TIMEOUT=<seconds>` (0 disables)       |
| `request-review.sh` exits 8 with the CLI's output                                         | The target CLI failed mid-dispatch — logged out, rate-limited, or crashed    | Read the printed CLI output; usually `codex login` / `claude` / `gemini` auth needs a refresh    |
| Claude prints `401 Invalid authentication credentials`                                     | Saved Claude Code auth is stale or rejected server-side                     | Run `claude auth login --claudeai`, then verify with `claude -p --tools "" --strict-mcp-config "Reply with OK only."` |
| Warning about self-review                                                                 | The target is the same model as the caller — only one CLI installed?        | Install a second CLI for cross-model coverage, or accept fresh-context self-review (`AI_COLLAB_ALLOW_SELF=1` silences) |
| Want to skip the pre-flight `--version` probe                                             | You know what you're doing                                                  | `AI_COLLAB_SKIP_PROBE=1 ./scripts/request-review.sh …`                                          |
| Probe rejects an `env`-wrapped or `timeout`-wrapped override                               | Known wrappers (`env`, `nice`, `timeout`, `sudo`, `nohup`, …) cause the probe to skip itself rather than mis-probe the wrapper | This is intentional — the probe defers to you for wrapped commands. Combine with `AI_COLLAB_SKIP_PROBE=1` if you also want to silence other checks |
| `stage-packet.sh` says the diff is empty                                                  | You're not in a git repo, or the base ref has no diff against HEAD          | Run from your project root; pass an explicit base ref: `stage-packet.sh origin/main`             |

The credential scanner is heuristic. If it blocks a packet, inspect the identified section locally and remove the sensitive material before staging a new one.

The doctor script returns a non-zero exit code equal to the number of failed checks, so you can wire it into CI or a pre-flight hook.

---


## Exploratory format check

The original three-task eval compared response-format compliance with and without the skill using the same Claude model and prompts. It was not a test of code correctness, defect detection, or general review quality. See the [eval pack](../evals/evals.json) for the tasks and assertions.
