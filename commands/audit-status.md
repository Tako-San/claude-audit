---
description: Print a concise status summary of the current (or in-progress) audit. Doesn't read findings content — just structural state.
---

You're reporting audit status. No actions, only reads.

## What to do

1. Verify `audit/STATE.md` exists. If not — print "No audit in this directory. Run /audit-init first." and stop.

2. Read `audit/STATE.md`:
   - Count groups by status: `pending`, `in_progress`, `done`.
   - Look for terminal markers: `EXIT_SIGNAL` or `STALLED`.

3. For each completed group (look at summary lines below `# ---`), extract:
   - Confirmed counts (with P-breakdown if shown)
   - Rejected counts
   - Tradeoff-accepted counts
   - Council dissents flag (`[COUNCIL: N dissents]` or `[COUNCIL: full-agreement-flag]`)

4. Check for cross-audit history: list `audit/history/*/` if any exist, with timestamps.

5. Check for active configurations:
   - `audit/.precheck.json` — is it present? How many tools enabled?
   - `.claude/audit-council.json` — present? How many members?

6. Print a compact summary like:

```
Audit status (audit/ in <cwd>)
================================
Queue:       3 done, 1 in_progress, 6 pending
Terminal:    (none — audit not finished)
History:     2 prior runs (2026-05-20T08-15-00, 2026-05-25T14-00-00)
Precheck:    audit/.precheck.json — 4 tools enabled (ruff, mypy-strict, scalafmt, shellcheck)
Council:     .claude/audit-council.json — 3 members (claude-sonnet-fresh, omc-critic, deepseek-r1)

Per-group findings:
  G1: 6 confirmed (1 P1, 3 P2, 2 P3), 1 false-positive, 1 tradeoff
  G2: 4 confirmed (1 P2, 3 P3), 5 rejected [COUNCIL: 2 dissents]
  G3: in_progress (started 2026-05-26T01:12 — see audit/ralph.log tail)
  G4..G5: pending
  U1..U5: pending

Next:
  G3 currently runs. After it completes, the loop will proceed to G4.
  Run `/audit-run` if the loop isn't running. Watch with `tail -f audit/ralph.log`.
```

7. Do NOT open verdict.md files or summarize findings content. This is structural status only — to see findings, the user reads them directly.

## Hard rules

- Read-only. Never modify STATE.md, verdict.md, or any audit artifact.
- Keep output compact — under 30 lines if possible.
- If the loop appears stuck (in_progress group with stale `audit/ralph.log` timestamp), call it out: "G3 has been in_progress for 2+ hours with no log activity — may be stuck."
