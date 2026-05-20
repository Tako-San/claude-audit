# Usage scenarios

Concrete command sequences for the common cases. Assumes the plugin is installed (`/plugin install claude-audit` or `--plugin-dir`).

## 1. Install the plugin

### Option A — local dev (no marketplace)

```bash
tar xzf claude-audit.tar.gz
# Either launch with --plugin-dir each time:
claude --plugin-dir $(pwd)/claude-audit

# Or symlink permanently into your plugins dir:
mkdir -p ~/.claude/plugins
ln -s $(pwd)/claude-audit ~/.claude/plugins/claude-audit
```

### Option B — via marketplace (after pushing to GitHub)

```
/plugin marketplace add https://github.com/<you>/claude-audit
/plugin install claude-audit
```

Verify:
```
/plugins                  # claude-audit should appear
/audit-init               # should be tab-completable
```

## 2. First audit on a new project

```bash
# cd to the directory that CONTAINS the repos to audit (not into one of them)
cd ~/path/to/project-root
ls
# circt/  chisel/  uhdi/  (subdirs that ARE git repos)
# README  scripts/        (other stuff is fine, just ignored)

tmux new-session -s audit  # so you can detach overnight
claude
```

Inside Claude:
```
> /audit-init
```

Interactive flow (one question at a time, answer with the obvious thing):

1. **Inventory** — Claude lists detected repos, reports your default `user.email`, counts your commits per repo. Confirms.

2. **Scope** — per repo: audit? mode? (series for "review my contributions", state for "review the codebase as-is").

3. **Chunking** — for series-mode repos, Claude shows your commits, proposes groupings by commit-subject tags or touched dirs. Confirm or edit (`edit G2` to rebucket, or `manual` to leave placeholders for you to fill later).

4. **Precheck tool detection** — Claude lists detected linters/formatters per repo, distinguishing:
   - Tools with project config (uses it as-is, no flag)
   - Tools without config (offers to ship audit-tuned defaults to `audit/configs/`)
   - Tools needing a build (e.g. clang-tidy → `enabled: false` until build is ready)

   For each "no config found" tool, Claude asks: `y` (ship default), `show` (print the default for review), or `n` (skip). Shipped defaults live in `audit/configs/<file>` — NOT in the audited repo. Review them before depending.

5. **Patch pre-extraction** — for series mode, accepts to run `git format-patch` per group.

6. **Council** — copies `audit-council.example.json` if you say yes. You edit it later (or now) to pick members.

7. **Report** — Claude lists generated files and prints next command.

Now kick off the actual audit:
```
> /audit-run
```

Claude:
- Verifies preconditions, warns if not in tmux.
- Prints log location and how to monitor.
- Runs the script. Blocks until done.

Detach: `Ctrl+b d`. From another terminal:
```bash
tail -f ~/path/to/project-root/audit/ralph.log
```

When done (STATE.md shows `EXIT_SIGNAL`), generate the aggregate report:

```bash
tmux attach -t audit
claude
> /audit-summary
# This re-verifies citations, runs dedup, writes audit/SUMMARY.md.
```

Then read:
```bash
cat audit/SUMMARY.md              # high-level aggregate, severity totals, dedup clusters
cat audit/STATE.md                # raw per-group counts
ls audit/findings/                # G1, G2, ..., U1, ...
cat audit/findings/G1/verdict.md  # individual group verdicts
cat audit/findings/dedup-report.md  # canonical IDs for findings spread across groups
```

## 3. Resume after interruption

Maybe your laptop slept, your session limit ran out and the loop gave up, or you Ctrl+C'd to do something else. Nothing is lost — `audit/STATE.md` and `audit/findings/<group_id>/` persist between runs.

```bash
tmux attach -t audit
# OR if tmux session is gone:
cd ~/path/to/project-root
tmux new-session -s audit
claude

> /audit-run
```

The script reads STATE.md, finds the first `pending` (or `in_progress`) group, and continues. Recovery logic per group:

- `in_progress` + verdict.md exists + no council file → finalize and mark done.
- `in_progress` + draft-findings.md exists, no verdict.md → resume from prosecutor.
- `in_progress` + only precheck/ → resume from reviewer.
- `pending` everywhere → start the next group.

The `EXIT_SIGNAL` / `STALLED` markers prevent re-running a completed audit.

## 4. Add a council retrospectively

You ran without council, want to add cross-model review for specific groups (e.g., G3 had a finding you don't trust).

```bash
# Create the council config
cp ~/.claude/plugins/claude-audit/templates/audit-council.example.json \
   .claude/audit-council.json
$EDITOR .claude/audit-council.json   # pick your members, adjust threshold
```

Mark the groups you want re-judged as `in_progress` so recovery kicks in:

```bash
# Edit audit/STATE.md
# Change `G3: done — ...` (above the ---) back to `G3: in_progress`
# Optionally delete the corresponding done-summary line below ---
```

Re-run:
```
claude
> /audit-run
```

Lead detects G3 `in_progress`, sees `verdict.md` exists but no `council-consensus.md` exists, runs ONLY the council step (per recovery rule) — no re-spawning reviewer/prosecutor/defender/arbiter. Cheap.

For a fresh run with council on everything, just keep the config and start a new audit from scratch (see Scenario 5).

## 5. Re-audit after code changes (delta audit)

You fixed some bugs found by the audit. Now want to know what persisted vs. resolved. This is the cross-audit memory workflow.

### A. Auto-archive via /audit-init

```bash
cd ~/path/to/project-root
claude
> /audit-init
# /audit-init detects existing audit/findings/. Asks:
# (a) abort  (b) archive previous to audit/history/<timestamp>/  (c) overwrite
# Pick (b). Now audit/findings/ is fresh, audit/history/<ts>/ has the prior run.

> /audit-run
```

Each reviewer now reads `audit/history/<latest>/findings/<group_id>/verdict.md` and verifies each prior finding against current code:
- Persisted → tag `confirmed-recurring` (was a bug, still is).
- Resolved → noted in coverage gaps, NOT re-reported.
- Ambiguous → flagged `needs-second-look`.

Verdict.md gets a `## Delta from prior audit` section with per-finding fate.

### B. Manual archive (if you want a different name or path)

```bash
mkdir -p audit/history/manual-archive-$(date +%Y-%m-%dT%H-%M-%S)
mv audit/findings audit/history/manual-archive-*/findings
cp audit/STATE.md audit/history/manual-archive-*/STATE.md
# Now reset STATE.md groups to pending and run /audit-run
sed -i 's/^\(G\|U\)\([0-9]\+\): done.*/\1\2: pending/' audit/STATE.md
# Also delete summary lines below ---
> /audit-run
```

### C. Reading the delta

```bash
cat audit/findings/G3/verdict.md  # has "## Delta from prior audit" section
# Or compare across two history entries:
diff audit/history/<old>/findings/G3/verdict.md \
     audit/history/<newer>/findings/G3/verdict.md
```

## 6. Debug when something looks wrong

### "The audit gave 0 findings on a code-heavy group"

```bash
cat audit/findings/G3/draft-findings.md
# Look for `## Coverage gaps` — does the reviewer say what they skipped?
# Look at precheck output:
cat audit/findings/G3/precheck/_summary.txt
ls audit/findings/G3/precheck/
# Maybe precheck caught a ton, reviewer deferred too aggressively
```

If yes, two options:
- Loosen precheck: in `audit/.precheck.json`, disable noisy tools or tune their args.
- Re-run the group: reset to `in_progress`, delete `audit/findings/G3/draft-findings.md` and everything that follows in that group, `/audit-run` again. Reviewer starts fresh and won't have precheck context if you also delete `precheck/`.

### "The script keeps sleeping on session limit but never resumes"

```bash
tail -100 audit/ralph.log
# Find the "Sleeping Xs until ..." messages
# Check if the parsed reset time looks sane
# Check actual session-limit message format
```

If the regex misparses the limit message, sleep_secs goes wrong. Sanity check now discards values <60s or >MAX_SLEEP, but if the format is something new you'll see "Falling back to 3600s" every iteration. Send me the limit message line.

### "Council member returns garbage"

```bash
cat audit/findings/G3/votes/<member-name>.md
cat audit/findings/G3/votes/<member-name>.stderr
# Check if the CLI is actually producing useful output
# Try it manually:
echo "test prompt" | <member.command>
```

If the CLI expects args differently than stdin, edit the `command` in `audit-council.json` to wrap properly. Example: some CLIs need `<command> --stdin` or `<command> -`.

### "STATE.md got corrupted"

It's just a text file. Open in editor, fix manually. The structure is documented in `~/.claude/plugins/claude-audit/skills/audit-framework/SKILL.md` (section "STATE.md format").

## 7. Tuning across runs

You'll learn what works on your projects. Per-project overrides go in `CLAUDE.md`:

```markdown
## Model overrides
- audit-commit-reviewer: opus   # the FIRRTL code is too complex for sonnet
- audit-slop-hunter: sonnet     # I care about prose quality for the thesis
```

Council member set goes in `.claude/audit-council.json` — adjust members per project.

Precheck tools and their strictness go in `audit/.precheck.json` — adjust per language/codebase.

The framework itself stays the same across all your audits.

## Command quick-reference

| Command | When |
|---|---|
| `/audit-init` | Once per new project. Scaffolds CLAUDE.md, settings.json, STATE.md, PROMPT.md, audit/, optionally .precheck.json and audit-council.json. |
| `/audit-summary` | After audit completes: dedup, citation re-check, aggregate report (writes audit/SUMMARY.md). |
| `/audit-status` | Print compact audit state — queue, history, configs, per-group counts. Read-only, fast. |
| `/audit-run` | Drives the loop. Handles session limits. Run after /audit-init, after interruption, or after manually editing STATE.md to re-run groups. |

Everything else (verdicts, findings, precheck output) is artifacts in `audit/findings/` — you read them, you decide what to fix.

## Files that exist after a typical run

```
~/path/to/project-root/
├── CLAUDE.md                          # scope (filled by /audit-init)
├── PROMPT.md                          # one-iteration kickoff (verbatim from template)
├── .claude/
│   ├── settings.json                  # permissions (filled by /audit-init)
│   └── audit-council.json             # optional, council members
├── audit/
│   ├── STATE.md                       # queue (lead-maintained)
│   ├── .precheck.json                 # optional, precheck config
│   ├── ralph.log                      # full transcript of every iteration
│   ├── series-circt/                  # patches for circt G-groups
│   │   ├── 0001-foo.patch
│   │   └── ...
│   ├── series-chisel/                 # patches for chisel G-groups
│   └── findings/
│       ├── G1/
│       │   ├── precheck/              # tool outputs (if .precheck.json exists)
│       │   │   ├── _summary.txt
│       │   │   ├── ruff.txt
│       │   │   └── mypy-strict.txt
│       │   ├── draft-findings.md      # reviewer output
│       │   ├── prosecutor-challenges.md
│       │   ├── defender-response.md
│       │   ├── verdict.md             # FINAL deliverable
│       │   ├── votes/                 # only if council ran
│       │   │   ├── claude-sonnet-fresh.md
│       │   │   └── deepseek-r1.md
│       │   └── council-consensus.md   # only if council ran
│       ├── G2/...
│       └── U1/
│           ├── head-sha.txt           # state-mode only
│           └── ...
└── circt/, chisel/, uhdi/, ...        # the audited repos — untouched
```

All findings persist. Nothing in audited repos is modified. Re-running is idempotent on the verdict (recovery picks up where it stopped); destructive only if you manually delete or reset state.
