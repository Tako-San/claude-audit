#!/usr/bin/env bash
# Drives the audit loop. Resilient to session/usage limits — parses reset time
# from claude -p output, sleeps until the quota resets (+60s margin), resumes.
#
# Invoked by the /audit-run slash command. Can also be run by hand from the
# project root: `bash $CLAUDE_PLUGIN_ROOT/scripts/audit-run.sh`.
#
# Env vars (all optional):
#   AUDIT_MAX_ITERS         hard cap on iterations (default 50)
#   AUDIT_MAX_SLEEP         max single sleep in seconds (default 9h = 32400)
#   AUDIT_FALLBACK_SLEEP    sleep when can't parse reset time (default 1h = 3600)
#   AUDIT_LOG               log file (default audit/ralph.log)
#   AUDIT_PROMPT_FILE       prompt file (default PROMPT.md)
#   AUDIT_STATE_FILE        state file (default audit/STATE.md)

set -u

MAX_ITERS=${AUDIT_MAX_ITERS:-50}
MAX_SLEEP=${AUDIT_MAX_SLEEP:-32400}
FALLBACK_SLEEP=${AUDIT_FALLBACK_SLEEP:-3600}
LOG=${AUDIT_LOG:-audit/ralph.log}
PROMPT=${AUDIT_PROMPT_FILE:-PROMPT.md}
STATE=${AUDIT_STATE_FILE:-audit/STATE.md}

log() {
  echo "$(date -Iseconds) $*" | tee -a "$LOG" >&2
}

die() {
  log "ERROR: $*"
  exit 1
}

# Pre-flight
[[ -f "$PROMPT" ]] || die "no $PROMPT in $(pwd); run /audit-init first"
[[ -f "$STATE" ]] || die "no $STATE in $(pwd); run /audit-init first"
command -v claude >/dev/null 2>&1 || die "claude CLI not in PATH"
mkdir -p "$(dirname "$LOG")"
touch "$LOG"

is_done() {
  grep -qE '^EXIT_SIGNAL|^STALLED' "$STATE"
}

# Parse reset time from a limit-message line. Echo seconds to sleep, or empty if unparseable.
# Handles patterns like:
#   "resets 7:20am (Europe/Moscow)"
#   "resets at 7:20 AM"
#   "available again at 14:30"
#   "resets in 2h 15m"
#   "resets in 90 minutes"
parse_reset_seconds() {
  local line="$1"
  local tz when reset_epoch now_epoch delta_secs

  # Try "in N hours / in N minutes / in NhNm" patterns
  if [[ "$line" =~ in[[:space:]]+([0-9]+)[[:space:]]*h(ours?)?([[:space:]]+([0-9]+)[[:space:]]*m(in(utes?)?)?)? ]]; then
    local h="${BASH_REMATCH[1]}"
    local m="${BASH_REMATCH[4]:-0}"
    echo $(( h * 3600 + m * 60 + 60 ))
    return
  fi
  if [[ "$line" =~ in[[:space:]]+([0-9]+)[[:space:]]*m(in(utes?)?)? ]]; then
    echo $(( ${BASH_REMATCH[1]} * 60 + 60 ))
    return
  fi

  # Try "<time> (timezone)" — extract bracketed tz if present
  tz=$(echo "$line" | grep -oE '\([A-Za-z_]+/[A-Za-z_]+\)' | tr -d '()' | head -1)
  tz=${tz:-$(date +%Z)}

  # Extract a clock-time substring like "7:20am" or "14:30" or "7am"
  when=$(echo "$line" | grep -oiE '[0-9]{1,2}(:[0-9]{2})?[[:space:]]*(am|pm)?' | head -1)
  [[ -z "$when" ]] && return

  # date -d "today 7:20am" → epoch
  reset_epoch=$(TZ="$tz" date -d "today $when" +%s 2>/dev/null || true)
  [[ -z "$reset_epoch" ]] && return

  now_epoch=$(date +%s)
  if (( reset_epoch <= now_epoch )); then
    reset_epoch=$(TZ="$tz" date -d "tomorrow $when" +%s 2>/dev/null || true)
    [[ -z "$reset_epoch" ]] && return
  fi

  delta_secs=$(( reset_epoch - now_epoch + 60 ))
  (( delta_secs > MAX_SLEEP )) && delta_secs=$MAX_SLEEP
  (( delta_secs < 60 )) && delta_secs=60
  echo "$delta_secs"
}

# Trap Ctrl+C cleanly
trap 'log "Interrupted by user"; exit 130' INT TERM

log "=== audit-run.sh starting ==="
log "cwd: $(pwd)"
log "max iters: $MAX_ITERS, max sleep: ${MAX_SLEEP}s"

if is_done; then
  log "STATE.md already shows completion. Nothing to do."
  exit 0
fi

consecutive_failures=0
iter=0

while (( iter < MAX_ITERS )); do
  iter=$((iter+1))
  log "=== iteration $iter ==="

  # Capture output from claude -p. Tee to log AND keep in variable for parsing.
  output_file=$(mktemp)
  if cat "$PROMPT" | claude -p 2>&1 | tee -a "$LOG" > "$output_file"; then
    claude_exit=0
  else
    claude_exit=$?
  fi
  output=$(<"$output_file")
  rm -f "$output_file"

  # Check completion first (lead might have written EXIT_SIGNAL this turn)
  if is_done; then
    final_marker=$(grep -E '^EXIT_SIGNAL|^STALLED' "$STATE" | head -1)
    log "Loop ended at iter $iter: $final_marker"
    break
  fi

  # Check for session/usage/rate limit
  if echo "$output" | grep -qiE 'session limit|usage limit|rate limit|quota exceeded|limit reached|too many requests'; then
    limit_line=$(echo "$output" | grep -iE 'session limit|usage limit|rate limit|quota|limit reached|too many requests|resets' | head -3 | tr '\n' ' ')
    log "Limit hit: $limit_line"

    sleep_secs=$(parse_reset_seconds "$limit_line")
    # Sanity check: discard implausible values to avoid burning iterations on bad parses
    if [[ -n "$sleep_secs" ]]; then
      if (( sleep_secs < 60 )) || (( sleep_secs > MAX_SLEEP )); then
        log "Parsed reset time gave implausible sleep=${sleep_secs}s, discarding"
        sleep_secs=""
      fi
    fi
    if [[ -z "$sleep_secs" ]]; then
      log "Falling back to ${FALLBACK_SLEEP}s"
      sleep_secs=$FALLBACK_SLEEP
    fi

    wake_at=$(date -d "+${sleep_secs} seconds" '+%Y-%m-%d %H:%M:%S %Z' 2>/dev/null || echo "+${sleep_secs}s")
    log "Sleeping ${sleep_secs}s until ~${wake_at}"
    sleep "$sleep_secs"

    # This iter doesn't count
    iter=$((iter-1))
    consecutive_failures=0
    continue
  fi

  # Non-limit failure
  if (( claude_exit != 0 )); then
    consecutive_failures=$((consecutive_failures+1))
    log "claude -p exited with code $claude_exit (consecutive failures: $consecutive_failures)"
    if (( consecutive_failures >= 3 )); then
      log "Too many consecutive failures, aborting. Investigate audit/ralph.log."
      exit 1
    fi
    log "Brief backoff (60s) then retry"
    sleep 60
    iter=$((iter-1))
    continue
  fi

  consecutive_failures=0
done

if (( iter >= MAX_ITERS )) && ! is_done; then
  log "Max iterations ($MAX_ITERS) reached without EXIT_SIGNAL. STATE.md tail:"
  tail -20 "$STATE" | tee -a "$LOG" >&2
  exit 2
fi

log "Run complete. Verdicts in audit/findings/*/verdict.md"
