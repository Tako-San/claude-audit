Follow the audit-framework skill workflow and the project CLAUDE.md scope. Execute ONE audit iteration:

1. Read `audit/STATE.md`, pick first group with status `pending`.
2. If no pending groups remain — append `EXIT_SIGNAL` to STATE.md and stop.
3. If two consecutive previously-completed groups had 0 confirmed findings — append `STALLED` to STATE.md and stop.
4. Otherwise, run the per-group cycle:
   - Cross-group memory: if prior verdicts exist, summarize them for reviewer context.
   - Precheck: GROUP_ID=<id> bash ${CLAUDE_PLUGIN_ROOT}/scripts/precheck.sh <files>  (no-op if audit/.precheck.json missing)
   - reviewer (audit-commit-reviewer for G, audit-state-reviewer for U)
   - audit-prosecutor → audit-defender → audit-arbiter → audit-slop-hunter
   - (if .claude/audit-council.json exists) audit-council-orchestrator
5. Mark group `done` with summary line in STATE.md.
6. Exit.

One group per invocation. Lead reads no source code — delegate everything.
