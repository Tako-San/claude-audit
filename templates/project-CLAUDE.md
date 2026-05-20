# <PROJECT NAME> Audit

The `audit-framework` skill (shipped with the `claude-audit` plugin) defines the
workflow, output format, hard rules, and anti-collusion guards. It auto-loads
when this file is in scope alongside `audit/STATE.md`. This file contains only
project-specific scope.

## Topology

Working directory: `<absolute path to project root>`.
Audited repos:

<TOPOLOGY>

All audited repos are read-only. Writes only to `audit/`.

Audit artifacts:
- `audit/STATE.md`              — group queue.
- `audit/series-<repo>/*.patch` — pre-extracted patches (series-mode only).
- `audit/findings/<group_id>/`  — per-group findings dir.

## Author identity

<AUTHOR_IDENTITY>

(Only relevant for series-mode groups. State-mode groups audit HEAD regardless of author.)

## Audit scope — series groups

<SERIES_GROUPS>

## Audit scope — state groups

<STATE_GROUPS>

## Out of scope

<OUT_OF_SCOPE>


## Severity rubric (optional override)

If present, this section overrides the default P0–P3 definitions in the audit-framework skill. Tune to your project's stakes. Example:

<!-- Uncomment and edit if you want a project-specific rubric:
- P0: <what counts as P0 for this project>
- P1: <what counts as P1>
- P2: <what counts as P2>
- P3: <what counts as P3>
-->

If you don't include this section, arbiter uses the framework's defaults:
- P0: shipping/merging without this fix clearly breaks users, spec, or contract.
- P1: bug or contract violation; should fix before next release.
- P2: real issue; track but not release-blocking.
- P3: minor / tradeoff / style.

## Model overrides (optional)

Bump or step down specific agents per this project. Example:

<!-- Uncomment as needed:
- audit-commit-reviewer: opus  # complex domain, sonnet may miss
- audit-slop-hunter: sonnet     # care about prose
-->
