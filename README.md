# AI Collab Bridge

![Two coding agents exchange a review packet and a verdict](assets/bridge-banner.svg)

[![Tests on macOS and Ubuntu](https://github.com/owgit/ai-collab-bridge/actions/workflows/review-guardrails.yml/badge.svg?branch=main)](https://github.com/owgit/ai-collab-bridge/actions/workflows/review-guardrails.yml)
[![MIT license](https://img.shields.io/badge/license-MIT-6f62d9)](LICENSE)

**One AI writes the code. Another reviews the diff. You decide what ships.**

AI Collab Bridge is a free, open-source CLI workflow for getting a second opinion from Claude Code, Codex, Gemini, or Hermes. It turns a Git diff and your question into a review packet, then returns a verdict, findings with file and line references, and a list of what the reviewer didn't check. Either model can write or review. No shared chat history required.

[Start with a prompt](#start-with-a-prompt) · [Use the terminal](#try-it-on-a-diff) · [See a real review](#what-a-review-looks-like) · [Install the skill](#install-the-skill)

## Start with a prompt

**Copy this into Claude Code, Codex, or your terminal-enabled coding assistant.** Try a tiny example first; you don’t need to give it access to a real project.

```text
Help me try AI Collab Bridge for the first time:
https://github.com/owgit/ai-collab-bridge

Read the README. Check which reviewer CLI I already have and propose
one other than yourself. Set up a tiny synthetic Git diff in a separate
temporary folder and prepare a review packet. Show me the packet and
which provider would receive it. Wait for my go-ahead before sending.

After the review, explain one finding and how I can verify it.
Use no private code, don't change my existing projects or global
settings, and don't install anything without asking.
If you can't run commands here, give me the steps instead.
```

Prefer to run the commands yourself? Start below. For advanced options, see the [CLI reference](references/cli-usage.md).

## Try it on a diff

You need Bash, Git, and an installed, signed-in reviewer CLI. Your provider’s normal usage limits or charges still apply. Clone the bridge on its own first. You can try it without modifying your assistant configuration.

```bash
git clone https://github.com/owgit/ai-collab-bridge "$HOME/ai-collab-bridge"
bash "$HOME/ai-collab-bridge/scripts/doctor.sh"
```

From **the project you want reviewed**, pick a small change. The example uses `main` as the base; replace it with the Git ref you actually want to compare against.

```bash
bridge="$HOME/ai-collab-bridge"
packet=$(mktemp) &&
SUMMARY="Change how the paginator counts the final page" \
QUESTIONS="What should happen when the last page is only partially filled?" \
  bash "$bridge/scripts/stage-packet.sh" main > "$packet" &&
  less "$packet"
```

Check the entire packet locally. If you're comfortable sending it to the selected provider, run this in the **same shell**:

```bash
test -s "$packet" && bash "$bridge/scripts/request-review.sh" claude "$packet"
```

Replace `claude` with `codex`, `gemini`, or `hermes` to choose another reviewer. Use `auto` for best-effort selection. When you're done, remove the temporary packet with `rm -f -- "$packet"`.

> [!IMPORTANT]
> Review packets are sent to the chosen provider. Only send code you are allowed to share. Untracked files are excluded unless you explicitly add them to the packet; staged files are included. The credential check catches common patterns, not every secret. A draft diff may also contain sensitive lines that were removed, not just lines that were added.

## What a review looks like

Here is an excerpt from an actual Claude review of a **synthetic two-line pagination example**:

```markdown
## Verdict
BLOCK

### Bugs
- pagination.py:2: total // page_size is floor division, which drops the remainder.
  - page_count(11, 10) returns 1; the correct answer is 2.

## What I did NOT check
- Did not run any code or tests.
```

The bridge returned exit status `20`. The useful result was a specific regression test to write, not just a red badge. The bridge doesn't fix, test, or merge the change for you.

| Exit status | What it means |
| --- | --- |
| `0` | `APPROVE`: the reviewer found no blocking issue in the scope it inspected. |
| `10` | `CONCERNS`: read the findings and decide what to verify or fix. |
| `20` | `BLOCK`: address or verify the reported blocker before proceeding. |
| `6` | Missing, ambiguous, or malformed verdict. Treat it as unverified. |

See the [handoff protocol](references/handoff-protocol.md) and [response template](templates/review-response.md). A valid verdict does not prove that the reviewer ran tests or fully reviewed the change.

## When to ask for a second reviewer

- **Before a merge:** Ask which behavior could change even if the build passes.
- **When a fix feels too easy:** Send the symptom and patch; ask for one regression test that would tell you whether it works.
- **When the environment differs:** Ask what a Mac-only check would miss on Linux, then verify it in CI.
- **After a disputed finding:** Run a fresh review with the prior review attached and ask whether the fix resolves the specific concern.

Start with one small public PR. Count findings you can verify, not comments. Skip the extra pass when it doesn't add evidence.

## Install the skill

For automatic discovery in Claude Code or Codex, use the canonical skill path. If you only want the terminal workflow above, you do not need to install the skill.

```bash
mkdir -p "$HOME/.claude/skills" &&
  git clone https://github.com/owgit/ai-collab-bridge "$HOME/.claude/skills/ai-collab-bridge" &&
  bash "$HOME/.claude/skills/ai-collab-bridge/install.sh"
```

If you already have the bridge at that path, skip the clone and run the installer from the existing checkout. It updates local agent configuration. Open a **new** Claude Code or Codex session afterward. Gemini and Hermes can be called from the terminal without installing the skill for them. See the [CLI reference](references/cli-usage.md) for what the installer changes and how to troubleshoot.

## More to explore

- [Skill entry point](SKILL.md) and [agent instructions](AGENTS.md)
- [Handoff contract](references/handoff-protocol.md) and [review request template](templates/review-request.md)
- [Role guides for Claude](references/role-claude.md), [Codex](references/role-codex.md), [Gemini](references/role-gemini.md), or [another reviewer](references/role-generic.md)
- [Hybrid AI code review in practice](https://uygarduzgun.com/blog/tech/hybrid-ai-code-review-claude) and [why I built the bridge](references/philosophy.md)

Tried it? If it saved you time, star the repo. If you hit a rough edge, [open an issue](https://github.com/owgit/ai-collab-bridge/issues/new) with a small public example. Never attach credentials or a private diff.

Made by [Uygar Duzgun](https://uygarduzgun.com) · [MIT](LICENSE)
