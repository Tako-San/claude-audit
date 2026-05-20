---
description: Run the full audit loop end-to-end. Drives iterations, handles session limits by sleeping until reset, resumes automatically. Detach with Ctrl+b d in tmux to leave it running. Logs to audit/ralph.log.
---

You're kicking off the audit loop via the embedded driver script.

## Pre-flight

Verify in cwd:
- `audit/STATE.md` exists with at least one `pending` group
- `PROMPT.md` exists
- `.claude/settings.json` exists

If any are missing:
- Tell user: "Run `/audit-init` first to scaffold the audit."
- STOP. Do not run the script.

Also check: is the user inside tmux? Run `[ -n "$TMUX" ] && echo yes || echo no` via Bash. If "no", warn:
- "You're not in tmux. The loop can take hours; without tmux you'll lose progress if your shell closes. Recommended: `Ctrl+C`, start `tmux new-session -s audit`, re-run `claude`, re-run `/audit-run`."
- Ask the user if they want to proceed anyway. If yes, continue. If no, stop.

## Execute

First, ensure the driver script is executable (some install methods strip perms):

```
chmod +x "${CLAUDE_PLUGIN_ROOT}/scripts/audit-run.sh"
```


Print to user (visible in terminal):
- "Starting audit loop. Logging to `audit/ralph.log`."
- "Session-limit handling: the script will sleep until reset and resume automatically."
- "Watch progress from another terminal: `tail -f audit/ralph.log`."
- "Stop early: `Ctrl+C` here, or `pkill -f audit-run.sh` from another terminal."

Then run via Bash (blocking — could take hours):

```
bash "${CLAUDE_PLUGIN_ROOT}/scripts/audit-run.sh"
```

## After the script returns

Read `audit/STATE.md`. Summarize ONLY (do not interpret findings):

- Total groups completed (count summary lines below `# ---`).
- Final marker: `EXIT_SIGNAL` (clean finish), `STALLED — manual review required` (anti-collusion triggered), or "max iters reached" (no marker).
- Council dissents flagged, if any (search summary lines for `[COUNCIL:`).
- Point user to: `audit/findings/<group_id>/verdict.md` for per-group verdicts, `audit/findings/<group_id>/council-consensus.md` if council ran.

Do NOT open verdict.md files yourself. Do NOT summarize findings. Stay out of the audit content — that's the user's job to review.

## On script failure

If the script exits non-zero:
- exit 1: too many consecutive failures (claude -p crashing repeatedly). Print last 30 lines of audit/ralph.log so the user can see what happened. Recommend checking PROMPT.md, agents, and network connectivity.
- exit 2: max iterations reached. Print STATE.md tail. The audit didn't complete — user should investigate which groups are stuck (likely `in_progress` or showing repeatedly-empty findings).
- exit 130: user pressed Ctrl+C. Acknowledge interruption; STATE.md preserves progress, user can re-run `/audit-run` to resume.

## Hard rules

- Do NOT modify STATE.md, verdict.md, or any audit artifact yourself. The script and the audit cycle handle those.
- Do NOT spawn audit-* role agents from this command. The script does that via claude -p subprocesses.
- Do NOT proceed if pre-flight checks fail.
