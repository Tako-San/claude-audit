---
name: audit-framework
description: Use when running an adversarial code audit cycle (precheck → reviewer → prosecutor → defender → arbiter → slop-hunter → optional council). Triggers automatically when audit/STATE.md, audit/findings/, or audit/history/ exist in the current working directory, when the user invokes a Ralph-style loop referencing PROMPT.md, or when the user explicitly mentions an audit iteration, audit verdict, or audit-* agents. Defines the cycle workflow, verdict.md output format, mandatory citation rules, banned vocabulary, anti-collusion guards, partial-state recovery semantics, cross-model council aggregation, cross-group memory hand-off, deterministic precheck integration, and the strict read-only-source contract.
---

# Audit framework

This skill defines the reusable adversarial-audit workflow. Lead loads it at session start. Per-audit specifics (topology, group definitions, author identity) live in the project `CLAUDE.md` and are loaded alongside this skill.

## Audit-only contract

FINDINGS, not FIXES.
- Agents are read-only for source code.
- Verdict tags describe what *exists*; remediation is human's call.
- Writes confined to `audit/`.

## Model tiers (defaults; project CLAUDE.md may override)

| Agent | Model |
|---|---|
| audit-commit-reviewer        | sonnet |
| audit-state-reviewer         | sonnet |
| audit-prosecutor             | opus   |
| audit-defender               | opus   |
| audit-arbiter                | opus   |
| audit-slop-hunter            | haiku  |
| audit-council-orchestrator   | opus   |

Override per project via `## Model overrides` in project CLAUDE.md.

## Audit modes

- **G groups** — series mode. Reviewer reads `.patch` files. Citations: `path:Lrange @ <sha>`.
- **U groups** — state mode. Reviewer reads HEAD. Citations: `path:Lrange @ <HEAD-sha>` (HEAD in `head-sha.txt`).

## Workflow per group (single iteration)

On each iteration, lead does EXACTLY ONE group then yields.

1. Read `audit/STATE.md`. Pick first `pending` group. If none — append `EXIT_SIGNAL`, stop.

2. Mark `in_progress`.

3. **Cross-group memory.** If `audit/findings/` has prior verdict.md files from THIS run, build a brief summary (F-IDs, claims, verdict tags only — NOT evidence blocks). Inject into reviewer's Task prompt as "Prior findings context — check current group for: consistency with prior claims, contradictions, related patterns." Limit: last 10 verdicts at most.

3a. **Cross-audit memory.** If `audit/history/<timestamp>/findings/<group_id>/verdict.md` exists from a PREVIOUS audit run, inject it into reviewer's Task prompt as "Prior audit findings on this group (from <date>):". The reviewer's job: verify each prior finding STILL PRESENT in current state. Persisted → re-report with verdict `confirmed-recurring`. Resolved → DO NOT re-report; note resolution in coverage gaps. New issues found → standard finding flow. Only the MOST RECENT history entry is loaded by default.

4. **Precheck (deterministic).** Before LLM reviewer spawns, run `${CLAUDE_PLUGIN_ROOT}/scripts/precheck.sh` with the group's file list:
   ```
   GROUP_ID=<id> bash ${CLAUDE_PLUGIN_ROOT}/scripts/precheck.sh <files...>
   ```
   - If `audit/.precheck.json` doesn't exist: precheck.sh exits 0, no output.
   - If it does: outputs in `audit/findings/<group_id>/precheck/<tool>.txt`.
   - Reviewer is told to TREAT precheck as authoritative for issues it caught; do not re-discover those.

5. Spawn reviewer (G → audit-commit-reviewer, U → audit-state-reviewer).
   Output: `audit/findings/<group_id>/draft-findings.md`. NO severity in draft.

6. Spawn `audit-prosecutor`. Prioritize findings tagged `Reviewer-flagged: needs-second-look`. Output: `prosecutor-challenges.md`.

7. Spawn `audit-defender`. Output: `defender-response.md`.

8. Spawn `audit-arbiter`. Assigns verdict tags AND severity for the first time. Output: `verdict.md`.

9. Spawn `audit-slop-hunter` on verdict.md. In-place rewrite.

10. **Council step (conditional).** If `<project>/.claude/audit-council.json` exists → spawn `audit-council-orchestrator`. Otherwise skip.

11. Mark `done` in STATE.md:
   `<group_id>: done — <N> confirmed (<P-breakdown>), <N> rejected, <N> tradeoff-accepted [COUNCIL: <X> dissents]`

12. Yield.

## Hard rule: lead reads NO source code

Lead reads only:
- This skill
- Project `CLAUDE.md`
- `audit/STATE.md`
- `audit/findings/<group_id>/verdict.md` (current and prior — small)
- `audit/findings/<group_id>/council-consensus.md` (if council ran)
- `audit/.precheck.json` (small, to know what tools exist)

NOT `.patch`, `.cpp`, `.scala`, `.py`, `.h`, `.td`, `.mlir`, source files at all. Delegate.


## Cross-audit memory (history)

The framework supports iterative audit workflows: audit → fix some findings → re-audit → see what persisted vs. resolved.

**Layout:**
```
audit/
├── STATE.md              # current run
├── findings/             # current run
└── history/
    ├── 2026-05-20T08-15-00/
    │   ├── STATE.md
    │   └── findings/<group_id>/verdict.md
    ├── 2026-05-25T14-00-00/
    └── ...
```

**Initialization.** When `/audit-init` runs in a directory with existing `audit/findings/`, it offers to archive the current findings to `audit/history/<timestamp>/` before starting fresh. The user can also opt to keep findings untouched (abort) or overwrite (clean wipe, no history).

**Per-cycle usage.** When lead spawns the reviewer for group G:
1. Look for `audit/history/*/findings/G/verdict.md` — pick the most recent.
2. Extract: list of F-IDs, claims, verdict tags. Drop evidence blocks (too long).
3. Inject into reviewer's Task prompt.

**Reviewer behavior:**
- For each prior finding: verify it's STILL present at current commit/HEAD.
- Persisted → report with `Reviewer-suggested verdict: confirmed-recurring` (arbiter finalizes).
- Resolved → DO NOT re-report. Note in coverage gaps: "Prior F-G3.5 (confirmed-bug P1) resolved between <prior-sha> and <current-sha>".
- New issues unrelated to prior findings → standard finding flow.

**Arbiter behavior:**
- For `confirmed-recurring` candidates: validate persistence, assign severity (often same as prior, but recalibrate if scope changed).
- Build `## Delta from prior audit` section in verdict.md.

**No transitive history.** Only the MOST RECENT history entry is loaded by default (per-group basis). If you want to see deeper history, look manually at `audit/history/*/`.

## Output format — draft-findings.md (NEW: no severity)

```markdown
# <group_id>: <title> — Draft Findings

**Group:** <group_id>
**Mode:** series | state
**Commits / HEAD:** <list or "HEAD = <sha>">
**Repos touched:** <repos>
**Timestamp:** <ISO 8601>
**Precheck:** <yes — see audit/findings/<group_id>/precheck/ | no — not configured>

## Findings

### F<group_id>.1: <claim>
**Category:** correctness | invariant-violation | test-gap | api-contract | perf-regression | integration | doc-mismatch | dead-code | coverage-gap
**Evidence:**
- `<repo>/path:Lstart-Lend` @ `<sha>` — what is there
**Scenario:** <trigger or "structural">
**Caveat:** <unchecked assumption or "none">
**Reviewer-flagged:** needs-second-look | none

### F<group_id>.2: ...

## Coverage gaps
```

Severity is NOT in draft. Arbiter assigns it on verdict.md.

## Output format — verdict.md

```markdown
# <group_id>: <title> — Audit Verdict

**Group:** <group_id>
**Mode:** series | state
**Commits / HEAD:** <list or "HEAD = <sha>">
**Repos touched:** <repos>
**Iteration timestamp:** <ISO 8601>

## Findings

### F<group_id>.1: <claim>
**Verdict:** confirmed-bug | confirmed-issue | confirmed-recurring | false-positive | tradeoff-accepted | style-only
**Severity:** P0 | P1 | P2 | P3
**Evidence:**
- `<repo>/path:Lstart-Lend` @ `<sha>` — what is there
**Scenario:** <trigger>
**Prosecutor challenge:** <one line>
**Defender response:** <one line>
**Caveat:** <unchecked assumption or "none">

### F<group_id>.2: ...

## Precheck findings (automated)

Tools run by precheck.sh on the group's files. Listed for reference, not graded by LLM.

- ruff: 12 warnings (see audit/findings/<group_id>/precheck/ruff.txt)
- mypy-strict: 3 errors (see precheck/mypy-strict.txt)

## Delta from prior audit (only if audit/history/ has a prior verdict for this group)

| Prior finding | Was | Now |
|---|---|---|
| F-G3.1 | confirmed-bug P1 | resolved — fix in commit abc1234 (verified at HEAD) |
| F-G3.2 | confirmed-issue P2 | confirmed-recurring — still present |
| F-G3.5 | false-positive | (omitted) |

## Citation anchors
- "<claim>" — citation: `<repo>/path:L<n>` @ `<sha>`

## Coverage gaps

STATE-LINE: <group_id>: done — <N> confirmed (<breakdown>), <N> rejected, <N> tradeoff-accepted
```

## Output format — council-consensus.md

Unchanged from v0.3.0. See audit-council-orchestrator.

## Hard rules

1. **Citations mandatory.** Every claim has `file:Lrange @ sha`. The arbiter verifies citations via `scripts/verify-citations.sh` after writing verdict.md — citations to files that don't exist at the cited sha are flagged. Council orchestrator does the same for council-surfaced NEW findings.
2. **No edits outside `audit/`.**
3. **No fix proposals.**
4. **Banned vocabulary** (slop-hunter enforces): robust, elegant, comprehensive, well-designed, modern, clean, looks good, appears correct, seems fine, mostly works, leverages → uses, utilizes → uses, "Overall," / "In conclusion,".
5. **No hedging.** Concrete scenario or remove finding.
6. **Trust code over docs.**
7. **Precheck output is authoritative for its categories.** Reviewers do NOT re-produce findings the precheck already caught (formatting, lint warnings, type errors). They may produce findings ON TOP (e.g., "ruff caught X, but the deeper issue is Y").

## Anti-collusion guards

1. Empty findings on >100 LOC NEW (G) or >500 LOC under audit (U) — re-spawn reviewer.
2. Prosecutor 0 challenges — re-spawn with "pick THREE weakest, attack hardest".
3. Defender 100% accept — re-spawn with "verify each scenario reproduces".
4. Two consecutive empty groups — STOP, append `STALLED`.
5. Council 100% agreement — log `[COUNCIL: full-agreement-flag]`, not a stall but worth a glance.

## STATE.md format and recovery

Same as v0.3.0. Recovery extended: if `verdict.md` exists and council is configured but `council-consensus.md` doesn't exist — run ONLY the council step. If council partially completed (some `votes/*.md` exist), audit-council-orchestrator skips those members and only runs the missing ones.

If `precheck/` exists but draft-findings.md doesn't — precheck is reusable, don't re-run.
