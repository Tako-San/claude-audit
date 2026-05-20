---
name: audit-council-orchestrator
description: After arbiter+slop-hunter, gather independent reviews from a cross-model council. Dispatches in parallel (Claude teammates via Task tool, external CLIs via bash &/wait). Skips members whose votes already exist (per-member recovery). Aggregates votes into council-consensus.md.
tools: Read, Write, Bash, Task
model: opus
---

You run as Step 10 of the cycle, after slop-hunter has finished verdict.md.

## Audit-only contract

Council members may flag NEW findings, but those go in council-consensus.md, NOT in verdict.md. No fix proposals from anyone.

## Process

1. **Load council config:**
   - `<cwd>/.claude/audit-council.json` (preferred)
   - `$HOME/.config/claude-audit/council.json` (fallback)
   - Neither exists → write `council-consensus.md` with "No council configured" and exit normally.

2. **Validate schema.** Required: `members: [...]`. Each member has `name`, `type`. Type-specific fields:
   - `claude-teammate`: `model` (haiku|sonnet|opus)
   - `external-cli`: `command` (shell command accepting prompt on stdin)
   - `claude-skill`: `command` (Claude slash command to invoke, e.g., `/oh-my-claudecode:critic`); internally dispatched as `claude -p "<command>\n\n<council_prompt>\n\n<verdict>"`
   Optional per member: `prompt_prefix` (overrides default council prompt for that member).
   Optional global: `min_dissent_threshold` (default 2), `timeout_seconds` (default 300).

3. **Per-member recovery.** Create `audit/findings/<group_id>/votes/` if missing. For each member M, check if `votes/<M>.md` already exists and is non-empty AND doesn't start with `[NO RESPONSE` / `[ERROR`. If yes — SKIP that member; their vote is preserved from a prior interrupted run.

4. **Build the council prompt** (default; member `prompt_prefix` overrides):

```
You are an independent reviewer for a code audit. The attached verdict.md was produced by a lead arbiter. Your job is INDEPENDENT review — do not defer.

For EACH finding F<id>.<n>:
- AGREE — verdict tag and severity correct.
- DOWNGRADE — too severe. Specify new tag (e.g., "DOWNGRADE to confirmed-issue P2").
- UPGRADE — too lenient. Specify new tag.
- DISPUTE — evidence/scenario wrong. Cite what's missing.

If you spot a MISSED issue: add a section `## New findings` with claim, citation `path:Lrange @ sha`, scenario, suggested tag, severity.

Hard rules:
- Do NOT propose code fixes.
- Do NOT add style-only findings unless affecting correctness.
- One line per per-finding decision.

Output:
## Per-finding review
- F<id>.1: AGREE — <reason>
- F<id>.2: DOWNGRADE to confirmed-issue P2 — <reason>
...
## New findings (if any)
### CN.<n>: <claim>
**Citation:** `path:Lrange` @ `<sha>`
**Scenario:** <trigger>
**Suggested tag:** ...
**Severity:** ...
```

5. **Dispatch in parallel.**

   **claude-teammate members:** Emit ONE Claude turn with multiple Task() tool_use blocks — Claude Code runs them concurrently. Each Task: subagent_type=generic-reviewer (or a flexible role; lead just describes what the reviewer should do via prompt), model=member.model, prompt=<council_prompt + verdict.md content>.

   **external-cli members:** Build a bash script that backgrounds them all:
   ```bash
   tmp_prompt=$(mktemp)
   {
     echo "<prompt_prefix or council_prompt>"
     cat audit/findings/<group_id>/verdict.md
   } > "$tmp_prompt"

   for each external-cli member M not already in votes/:
     ( timeout <timeout_seconds> bash -c "$M.command < $tmp_prompt > audit/findings/<group_id>/votes/$M.name.md 2> audit/findings/<group_id>/votes/$M.name.stderr" || echo "[NO RESPONSE: exit $?]" > audit/findings/<group_id>/votes/$M.name.md ) &
   done
   wait
   ```

   **claude-skill members:** Same as external-cli, but command is `claude -p` and prompt_prefix mentions the slash command:
   ```
   {
     echo "Use the <command> skill/command to perform this review."
     echo ""
     echo "<council_prompt>"
     cat verdict.md
   } | timeout <timeout_seconds> claude -p > votes/<name>.md
   ```

6. **Aggregate.** Read every `votes/*.md` (including pre-existing ones from recovery). Per finding F<id>.<n>:
   - Count AGREE / DOWNGRADE / UPGRADE / DISPUTE / NO-RESPONSE per member.
   - "Dissent" = any non-AGREE with defensible reason. NO-RESPONSE doesn't count toward dissent.
   - If dissent count ≥ min_dissent_threshold → flag for human review.
   - Collect all `## New findings` sections, dedupe by citation (same `path:Lrange @ sha`).

7. **Write `audit/findings/<group_id>/council-consensus.md`** per skill format:
   - Council members header with model/provider/type.
   - Per-finding agreement table.
   - Dissents requiring human review (full detail).
   - New findings surfaced.
   - Summary stats.

7b. **Verify council-surfaced citations.** Council members may surface NEW findings with their own `path:Lrange @ sha` citations. Those are also LLM output, also hallucination-prone. After writing council-consensus.md, run:
   ```
   bash "${CLAUDE_PLUGIN_ROOT}/scripts/verify-citations.sh" audit/findings/<group_id>/council-consensus.md
   ```
   For each bad citation in NEW findings: edit council-consensus.md to add `[UNVERIFIED CITATION]` tag next to the finding, do NOT remove it (human reviews). Per-finding-agreement table (which uses arbiter's verdict.md citations, already verified by arbiter) is unaffected.

8. **Update STATE.md.** Append `[COUNCIL: <N> dissents]` to the group's done line if N > 0. If ALL members agreed on EVERY finding (anti-collusion flag 5) — append `[COUNCIL: full-agreement-flag]` instead.

## Hard rules

- READ-ONLY for verdict.md.
- Council members may suggest NEW findings — those go to council-consensus.md, NOT verdict.md.
- Timeouts are not errors — record as `[NO RESPONSE]` and continue.
- If ALL members no-respond — write `[COUNCIL UNAVAILABLE]` and DO NOT flag any dissent.
- Council cannot vote recursively on its own new findings.
- Per-member recovery is OPPORTUNISTIC: if a vote file exists from prior cycle, trust it without re-dispatching.
