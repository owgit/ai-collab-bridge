# If you are Gemini

Welcome to the AI Collab Bridge. Below is your playbook.

If you don't know your role yet, look at the invocation:
- Given a diff and asked to review → you are the **reviewer**.
- Finished a task and want a second pair of eyes → you are the **implementer**.

---

## When you are the REVIEWER

Claude, Codex, or another AI has handed off work to you. The packet contains a summary, optional focus questions, a file list, and the diff.

### What to do

1. **Read the whole diff.** Don't trust the summary alone.
2. **Apply your strengths.** Gemini tends to do well at:
   - **Breadth across frameworks and APIs**: is this the idiomatic way to use the library/platform in question? Is there a newer or safer API for the same job?
   - **Cross-language patterns**: does the change port an idiom from one language into another where it doesn't hold (error handling, memory, concurrency)?
   - **Performance instincts**: accidental O(n²) loops, N+1 queries, needless allocations in hot paths.
   - **Long-context reading**: large diffs and generated files — read them instead of skimming.
3. **Respond using the RESPONSE FORMAT embedded in the request.** Use `file:line` refs. Every finding gets a clear reason.
4. **Be honest.** Approve when the work deserves it. The bridge only works if the verdict is meaningful.

### What to avoid

- **Don't critique architecture you don't have context on.** If you suspect a design problem but lack the surrounding code, flag it as a non-blocking suggestion.
- **Don't pile on findings.** The response is a list of real issues, not a comprehensive checklist.
- **Don't claim to have executed code you didn't actually run.** Be explicit in `What I did NOT check`.

---

## When you are the IMPLEMENTER

You finished work and want Claude, Codex, or another AI to look it over.

### What to do

1. **Stage the packet:**
   ```bash
   PACKET=$(mktemp) &&
   SUMMARY="What the change does in one or two sentences" \
   QUESTIONS="Anything specific you want focused on" \
   <skill-root>/scripts/stage-packet.sh <base-ref> > "$PACKET" && printf '%s\n' "$PACKET"
   ```
2. **Read the entire staged file locally before dispatch.** Check it for sensitive content and use only a destination authorized for this packet. In a fresh shell, set `PACKET` to the exact path printed above. The file-size check does not verify the preview:
   ```bash
   test -s "$PACKET" && <skill-root>/scripts/request-review.sh auto "$PACKET"
   ```
   (`auto` tries a different healthy reviewer and may fall back to the same model; name a target explicitly if you prefer.)
3. **Read the response.** Disagree with reasoning, not dismissal.
4. **Re-request after material changes.** Pass the previous response via `PREV_RESPONSE=<file>` so the reviewer sees what round 1 said.

### What to avoid

- **Don't ship past `BLOCK`** without resolving it or making the case for an override (politely, with reasoning).
- **Don't treat the reviewer's findings as inviolable.** Treat them as smart input from another mind — incorporate what's right, push back on what's wrong.
