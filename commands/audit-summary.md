---
description: Generate a project-wide summary report after the audit completes. Tally findings across all groups by severity and category, identify duplicates (via audit-dedup agent), check citation health, produce audit/SUMMARY.md. Useful as the morning-after artifact.
---

You are generating the post-audit summary report. This runs once, after the audit loop has produced an `EXIT_SIGNAL` (or `STALLED`) marker.

## Pre-flight

1. Verify `audit/STATE.md` exists and contains `EXIT_SIGNAL` or `STALLED`.
   - If neither — abort: "Audit is not complete. Wait for /audit-run to finish (or until STATE.md has EXIT_SIGNAL/STALLED)."
   - If STALLED — proceed with a clear warning at top of SUMMARY.md.

2. Verify `audit/findings/` has at least one `<group_id>/verdict.md`.

## Phase 1 — Citation health pass

For each `audit/findings/<group_id>/verdict.md`, run:
```
bash "${CLAUDE_PLUGIN_ROOT}/scripts/verify-citations.sh" audit/findings/<group_id>/verdict.md
```

Collect per-group: pass/fail and the count of bad citations if any. (Arbiter already ran this once during its cycle, but recheck — code may have shifted since.)

## Phase 2 — Dedup pass

Spawn `audit-dedup` subagent. It reads all verdict.md files, identifies duplicates by strong/likely/conceptual matching, writes `audit/findings/dedup-report.md`.

## Phase 3 — Aggregate

Read every verdict.md and the dedup-report.md. Build totals:

- **Per severity:** P0/P1/P2/P3 counts (deduplicated, using canonical IDs from dedup-report)
- **Per category:** correctness, invariant-violation, test-gap, etc.
- **Per verdict tag:** confirmed-bug, confirmed-issue, confirmed-recurring, false-positive, tradeoff-accepted, style-only
- **Per group:** breakdown (this matches STATE.md summary lines but presented in a table)
- **Council dissent stats:** if `council-consensus.md` files exist, total dissents flagged
- **Citation health:** % of citations that pass verification, list of groups with unverified citations
- **Cross-audit comparison:** if `audit/history/<latest>/findings/` exists, count: resolved since prior, persisted (confirmed-recurring), new

## Phase 4 — Write audit/SUMMARY.md

```markdown
# Audit Summary

**Generated:** <ISO 8601>
**Audit completed:** <EXIT_SIGNAL | STALLED — manual review required>
**Total groups:** <N>
**Total findings (raw):** <N>
**Total findings (deduplicated):** <K>

## Severity distribution (deduplicated)

| Severity | Count | What it means (per project rubric, or default) |
|---|---|---|
| P0 | <n> | <one-line definition from CLAUDE.md or default> |
| P1 | <n> | <...> |
| P2 | <n> | <...> |
| P3 | <n> | <...> |

## Category distribution

| Category | Count |
|---|---|
| correctness | <n> |
| invariant-violation | <n> |
| test-gap | <n> |
| ... |

## Per-group breakdown

| Group | Confirmed | False-pos | Tradeoff | Council dissents | Citations |
|---|---|---|---|---|---|
| G1 | 6 (1 P1, 3 P2, 2 P3) | 1 | 1 | — | 17/17 ok |
| G2 | 4 (1 P2, 3 P3) | 5 | 1 | 2 | 12/12 ok |
| ... |

## Duplicate clusters (see audit/findings/dedup-report.md)

<N> duplicate sets identified. Canonical IDs for external reference:
- F-G1.3 (covers F-G3.7, F-U2.4): "<canonical claim>"
- ...

## Citation health

<X>/<Y> citations resolve cleanly across all groups. Failed citations:
- audit/findings/G3/verdict.md: 2 bad citations (see file)
- ...

## Cross-audit delta (if audit/history/ exists)

Compared to audit/history/<latest>/:
- Resolved: <n> findings (P1: <a>, P2: <b>, P3: <c>)
- Persisted (confirmed-recurring): <n>
- New: <n>
- Cite-vanished: <n>

(see audit/findings/<group>/verdict.md "Delta from prior audit" sections for details)

## Recommended priorities

Listed by severity, deduplicated, with canonical IDs:

### P0
- (none) OR list each with one-line claim and link

### P1
- F-G1.3 — <claim> — `repo/path:Lstart-Lend @ sha`
- ...

### P2
...

## Read next

- Per-group verdicts: `audit/findings/<group>/verdict.md`
- Duplicates: `audit/findings/dedup-report.md`
- Cross-model dissent: `audit/findings/<group>/council-consensus.md` (where present)
- Raw council votes: `audit/findings/<group>/votes/`
```

## Phase 5 — Print to user

After writing SUMMARY.md, print:
- One paragraph of high-level stats (total confirmed, dedup ratio, P0/P1 count)
- Path to SUMMARY.md
- Reminder: "I have not interpreted findings or recommended fixes. The audit is done; remediation is your call."

## Hard rules

- Do NOT modify verdict.md files. Read-only.
- Do NOT interpret findings or suggest fixes. Just aggregate and report.
- If the audit STALLED, lead with a warning at top of SUMMARY.md explaining what stalled means (anti-collusion trigger) and that human review is needed before trusting the partial results.
- Use the project's severity rubric (from CLAUDE.md if present) for the P-definitions table — same source arbiter used.
