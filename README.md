# claude-audit (v0.6.0)

Project-agnostic adversarial audit framework for Claude Code. Spawns a five-role pipeline per group (reviewer → prosecutor → defender → arbiter → slop-hunter), then an optional cross-model council. Produces defendable findings with mandatory `file:line` citations.

**Audit-only.** This plugin produces findings, not fixes. Agents are read-only for source code. Permissions and per-agent contracts both enforce this.

## What's new in 0.6.0

- **Cross-audit memory (delta audits).** New `audit/history/<timestamp>/` archive of prior runs. When you run a second audit on the same project (post-fix), reviewers see prior findings per group and verify each: persisted → tag `confirmed-recurring`; resolved → noted in coverage gaps, NOT re-reported; ambiguous → flagged for second-look. Verdict.md gets a `## Delta from prior audit` section summarizing what was fixed, what persisted, what's new. This is the workflow for "audit → fix some → re-audit until P1-clean".
- **Custom severity rubric per project.** Project CLAUDE.md can include a `## Severity rubric` section overriding the framework defaults. Useful when "P0" means different things in different contexts (thesis-defense vs. shipping-product vs. hobby).
- **`/audit-status` slash command.** Compact summary of queue state, terminal markers, history, configured precheck/council, per-group counts. Doesn't read findings content — just structural status. Useful for "where are we" without grep-ing STATE.md.
- **New verdict tag: `confirmed-recurring`.** Distinct from `confirmed-bug` for findings that persisted from a prior audit. Helps track "old bug, still not fixed" vs "new bug just found".

### Also in 0.6.0 (variant b additions)

- **Citation verification (anti-hallucination).** `scripts/verify-citations.sh` parses every `path:Lrange @ sha` citation in a findings file and checks `git cat-file -e` resolution. Run automatically by arbiter after writing verdict.md and by council orchestrator after writing council-consensus.md. Bad citations flagged with `[CITATIONS: <N> unverified]` in STATE.md summary line.
- **`/audit-summary` slash command.** Run after `EXIT_SIGNAL`. Re-verifies all citations, spawns `audit-dedup` agent to identify same-root-cause findings across groups, aggregates severity/category/verdict distributions, generates `audit/SUMMARY.md`. The morning-after artifact.
- **`audit-dedup` agent.** Reads all verdict.md files, identifies strong/likely/conceptual duplicates, picks canonical IDs, writes `audit/findings/dedup-report.md`. Read-only; doesn't modify verdicts. Called by `/audit-summary`.

## What's new in 0.5.0

- **Default config bootstrapping.** If `/audit-init` detects a linter/formatter/type-checker installed but the audited repo has no config for it, it offers to ship audit-tuned defaults from the plugin into `audit/configs/`. Plugin ships: `ruff.toml`, `mypy.ini`, `.clang-tidy`, `scalafmt.conf`, `bandit.yaml`, `shellcheckrc`. Configs are opinionated for audit context (catch real bugs, skip style nits) — user reviews before committing.
- **Honors existing project configs.** If the audited repo HAS a config (`pyproject.toml`, `.scalafmt.conf`, etc.), `/audit-init` uses it as-is — no modification, no override. Audit-only contract preserved.
- **Tool-vs-config matrix in inventory.** /audit-init shows a clearer summary per repo: tool availability, config presence, build prerequisites (e.g., clang-tidy's `compile_commands.json`).

## What's new in 0.4.0

- **Deterministic precheck.** `/audit-init` detects linters/formatters/type-checkers in your project (ruff, mypy, clang-tidy, scalafmt, shellcheck, bandit, eslint, clippy, ...) and writes `audit/.precheck.json`. At cycle start, `scripts/precheck.sh` runs configured tools on the group's files. Reviewer sees their output and is told to defer to it — no token spend re-discovering what `ruff` already caught. Listed in verdict.md as a separate non-LLM-judged section.
- **Cross-group memory.** Lead reads prior verdict.md files and passes a brief summary (F-IDs, claims, tags — no evidence) to subsequent reviewers. Catches contradictions between groups (the kind of cross-cutting issue that bit you in v0.3.0: G1 said "counter guarantees uniqueness", G3 caught the same code failing multi-instance).
- **Severity-only-in-arbiter.** Reviewers and prosecutor no longer assign severity. Arbiter is the sole authority. Eliminates anchoring from draft to final.
- **Reviewer flag mechanism.** Reviewers can mark findings `Reviewer-flagged: needs-second-look` for constructs they couldn't fully analyze. Prosecutor prioritizes those for deeper investigation.
- **Council parallelization.** External-CLI council members dispatch in parallel via bash `&`/`wait`. Claude teammates dispatch via parallel Task tool calls in one turn. Cuts council step time from ~N×5min to ~5min.
- **Council per-member recovery.** Restarting mid-council no longer redoes finished votes. Each member's vote file is checked individually.
- **Council skill members.** New `claude-skill` member type invokes a Claude command/slash-command (e.g. `/oh-my-claudecode:critic`, `/audit-from-other-plugin`) as a council voter. Reuse existing review skills.
- **Sleep sanity check.** audit-run.sh now discards parsed reset-times under 60s or above MAX_SLEEP — protects against regex misparses that would cause tight retry loops.

## What's new in 0.3.0

- **Embedded loop driver.** New `/audit-run` slash command drives the full audit end-to-end. No more hand-rolled bash loops.
- **Session-limit resilience.** When `claude -p` hits a usage/rate/session limit, the driver parses the reset time from the message, sleeps until the quota refills (+60s margin), and resumes. Tested patterns: `resets 7:20am (Europe/Moscow)`, `resets at 14:30`, `resets in 2h 15m`. Unknown patterns fall back to a configurable sleep (default 1h).
- **Pre-flight checks.** `/audit-run` verifies scaffolding exists, warns if not in tmux, and refuses to start with broken setup.
- **Graceful failure modes.** Distinguishes session-limit (sleep), consecutive crashes (abort with log tail), max-iters (state report), and user Ctrl+C (resumable).

## What's new in 0.2.0

- **Mixed model tiers.** Sonnet for bulk-reading reviewers, opus for adversarial council (prosecutor/defender/arbiter), haiku for the rules-based slop-hunter, opus for council orchestrator. Roughly 50% cheaper than v0.1.0 (everything-opus), no quality drop on the adversarial reasoning where it matters.
- **Cross-model council.** New `audit-council-orchestrator` agent runs after slop-hunter. Reads `<project>/.claude/audit-council.json`, dispatches independent reviews to:
  - **Claude teammates** at different model tiers (uses Agent Teams).
  - **External CLI providers** via bash subprocess — any CLI that accepts a prompt on stdin and prints a response on stdout. DeepSeek/Qwen/Ollama/curl-to-OpenAI-compatible/etc.
  Aggregates votes into `council-consensus.md`, flags dissent for human review, surfaces NEW findings council spotted that audit missed.
- **Explicit "audit-only" contract.** Every agent's prompt forbids proposing patches. Severity tags describe defect urgency, not what to do.
- **Per-project model overrides.** Project CLAUDE.md can bump specific agents up to opus (or down to haiku) for hard or easy groups.

## What's in the box

```
claude-audit/
├── .claude-plugin/plugin.json
├── commands/
│   ├── audit-init.md                   # /audit-init slash command — scaffolding
│   ├── audit-run.md                    # /audit-run — loop driver
│   ├── audit-status.md                 # /audit-status — structural state report
│   └── audit-summary.md                # /audit-summary — post-audit dedup + aggregate
├── scripts/
│   ├── audit-run.sh                    # loop driver, session-limit resilient
│   ├── precheck.sh                     # configured linters/formatters/type-checkers
│   └── verify-citations.sh             # anti-hallucination: checks path:Lrange @ sha resolves via git cat-file                    # bash driver invoked by /audit-run; session-limit resilient
├── skills/audit-framework/SKILL.md     # workflow, format, rules
├── agents/
│   ├── audit-commit-reviewer.md        # sonnet — series-mode reviewer (G groups)
│   ├── audit-state-reviewer.md         # sonnet — state-mode reviewer (U groups)
│   ├── audit-prosecutor.md             # opus   — adversarial challenger
│   ├── audit-defender.md               # opus   — steel-mans against challenges
│   ├── audit-arbiter.md                # opus   — final verdict.md
│   ├── audit-slop-hunter.md            # haiku  — post-verdict language cleanup
│   └── audit-council-orchestrator.md   # opus   — cross-model council aggregation
├── templates/
│   ├── project-CLAUDE.md
│   ├── settings.json
│   ├── STATE.md
│   ├── PROMPT.md
│   ├── audit-council.example.json      # copy to <project>/.claude/audit-council.json
│   ├── precheck.example.json           # copy to <project>/audit/.precheck.json
│   └── configs/                        # audit-tuned default tool configs
│       ├── ruff.toml
│       ├── mypy.ini
│       ├── .clang-tidy
│       ├── scalafmt.conf
│       ├── bandit.yaml
│       └── shellcheckrc
│
├── commands/audit-status.md            # /audit-status slash command (NEW in 0.6.0)
└── README.md
```

## Install

### Local development install

```bash
# Either:
claude --plugin-dir /path/to/claude-audit

# Or symlink into plugins dir:
ln -s /path/to/claude-audit ~/.claude/plugins/claude-audit
```

### Marketplace install (recommended once stable)

Push to a (private) GitHub repo, then:

```
/plugin marketplace add https://github.com/<you>/claude-audit
/plugin install claude-audit
```

## Usage

```bash
cd /path/to/project-root        # dir containing the repos to audit
claude
> /audit-init
```

The slash command runs interactively:

1. **Inventory** — detects git repos, identifies your author email.
2. **Scope** — for each repo: audit? series/state/both?
3. **Chunking** — proposes groupings from commit-subject tags / dir clusters / dates; you confirm or edit.
4. **Generate** — writes `CLAUDE.md`, `.claude/settings.json`, `audit/STATE.md`, `PROMPT.md`, creates `audit/findings/`.
5. **Patches** — for series-mode, optionally pre-extracts `.patch` files.
6. **Council** — optionally scaffolds `.claude/audit-council.json` (you fill in members).
7. **Report** — prints kickoff command.

Run the audit loop:

```bash
# In tmux (so you can detach overnight):
tmux new-session -s audit
cd /path/to/project-root
claude
> /audit-run
```

`/audit-run` handles iterations, session-limit waits, and clean shutdown. Detach with Ctrl+b d. Watch from another terminal with `tail -f audit/ralph.log`.

If you prefer the manual bash loop (no session-limit handling), it still works:

```bash
i=0
while [ $i -lt 30 ]; do
  i=$((i+1))
  cat PROMPT.md | claude -p 2>&1 | tee -a audit/ralph.log
  grep -qE "^EXIT_SIGNAL|^STALLED" audit/STATE.md && break
done
```

## Configuring the council

Edit `<project>/.claude/audit-council.json` (created from the template by `/audit-init`, or copy manually from `templates/audit-council.example.json`):

```json
{
  "min_dissent_threshold": 2,
  "timeout_seconds": 300,
  "members": [
    {
      "name": "claude-sonnet-fresh",
      "type": "claude-teammate",
      "model": "sonnet"
    },
    {
      "name": "deepseek-r1",
      "type": "external-cli",
      "command": "aichat -m openai-compatible:deepseek-reasoner"
    },
    {
      "name": "qwen3-local",
      "type": "external-cli",
      "command": "ollama run qwen2.5:32b"
    }
  ]
}
```

Member types:
- `claude-teammate` — spawned as Claude teammate via Agent Teams. Different model = independent perspective.
- `external-cli` — any shell command. Receives the council prompt + verdict.md on stdin, returns vote on stdout.

The orchestrator handles timeouts (no-response counts neither agree nor dissent), invalid JSON config (error report, single-source verdict stands), and total council unavailability (logged, verdict stands).

`min_dissent_threshold` is the count of non-AGREE votes that flags a finding for human review. With 3 members and threshold 2, you need 2 of 3 to dissent.

## Model tiers

| Agent | Default | Why |
|---|---|---|
| audit-commit-reviewer       | sonnet | Bulk reading, sonnet handles long-context synthesis fine |
| audit-state-reviewer        | sonnet | Same |
| audit-prosecutor            | opus   | Adversarial reasoning is where opus pays off |
| audit-defender              | opus   | Steel-manning needs careful re-reading |
| audit-arbiter               | opus   | Final judgment, severity calibration |
| audit-slop-hunter           | haiku  | Rules-based pattern matching, cheapest tier is enough |
| audit-council-orchestrator  | opus   | Aggregating heterogeneous votes |

To override for a specific audit, add to project CLAUDE.md:

```markdown
## Model overrides
- audit-commit-reviewer: opus  # this audit is structurally hard
- audit-slop-hunter: sonnet     # we care about prose polish for the thesis
```


## Precheck (deterministic prefilter)

Many "findings" are things deterministic tools catch for free — lint, format, type errors, common security smells. The framework runs these BEFORE the LLM reviewer so the reviewer doesn't waste tokens re-discovering them.

`/audit-init` detects which tools are configured in your project (looking for `pyproject.toml`, `.scalafmt.conf`, `.clang-tidy`, etc.) and asks which to enable. Result is written to `<project>/audit/.precheck.json`:

```json
{
  "tools": [
    {"name": "ruff",        "command": "ruff check {files}",      "extensions": ["py"],         "enabled": true},
    {"name": "mypy-strict", "command": "mypy --strict {files}",   "extensions": ["py"],         "enabled": true},
    {"name": "clang-tidy",  "command": "clang-tidy {files} -p build/", "extensions": ["cpp","h"], "enabled": false}
  ]
}
```

At cycle start, `precheck.sh` runs the enabled tools on the group's file list. Their output lands in `audit/findings/<group_id>/precheck/<tool>.txt`. The reviewer reads this and is instructed:

> Precheck output is authoritative for its categories. Do NOT produce findings on issues already caught (formatting, type errors, lint warnings). Focus on what tools cannot detect: logic, design, invariants, missing tests.

Arbiter's verdict.md includes a `## Precheck findings (automated)` section listing tool counts and file pointers. These are not LLM-judged — they're listed for human visibility.

If `audit/.precheck.json` is missing, precheck is a no-op. The cycle works exactly as in v0.3.0.

### Tradeoffs
- Tools must work locally. clang-tidy needs `compile_commands.json`; if the build isn't configured, that tool stays `enabled: false`.
- Tools that produce thousands of warnings (legacy unconfigured ruff) are truncated to 500 lines by default; review the config to tune the strictness flags.
- Reviewer might miss issues the LLM would have caught BUT tool ALSO would have caught — net: precheck wins because it's authoritative for its categories. If a tool produces a noisy false positive, the reviewer is still allowed to "use the noise as evidence of a deeper issue" rather than passively accepting it.


### Default config bootstrapping

If you don't have a tool config in your audited repo, `/audit-init` offers to ship one from the plugin into `audit/configs/`. The shipped configs are opinionated for audit context:

- **ruff** — catches real bugs (F/E/B/SIM/RUF/PIE/UP/ARG/PTH), skips style-only nits.
- **mypy** — strict mode, all warnings enabled, ignore-missing-imports for third-party.
- **clang-tidy** — bugprone + modernize + perf + cppcoreguidelines, skips noisy categories like magic-numbers and identifier-length.
- **scalafmt** — version-pinned, check-only mode.
- **bandit** — security-focused; skips B101 (asserts in tests) and B311 (non-crypto random).
- **shellcheck** — defaults plus a few useful optional checks.

Configs live in `audit/configs/` (NOT in the audited repo — that would violate read-only). Commands in `audit/.precheck.json` reference them via `--config audit/configs/<file>`.

If you HAVE a project config (e.g., `pyproject.toml` with `[tool.ruff]`), `/audit-init` uses it directly — no override, no overlay. You can switch between project and audit-default by editing the command in `audit/.precheck.json` to add or remove the `--config` flag.

Honest limitations:
- Configs are opinionated; review `audit/configs/*` before depending on them.
- The plugin doesn't install tools (can't `pip install ruff` for you). It only configures what's already installed.
- clang-tidy needs `compile_commands.json` from your build system; the plugin can't generate that.

## What the plugin does NOT decide for you

- **Group chunking.** `/audit-init` proposes, you confirm. Grouping defines what you defend — too important to fully automate.
- **Severity calibration.** Adjust if P1/P2 thresholds don't match your context.
- **What to fix.** The plugin produces findings; remediation is human-decided.
- **Council member selection.** You pick providers, tiers, and dissent threshold.

## Migrating from v0.1.0

If you've already installed v0.1.0 in a project:

1. Reinstall the plugin (overwrites with v0.2.0).
2. In existing project CLAUDE.md and PROMPT.md, look for any model references — they're now defaults from the framework, so unless you want overrides, remove them.
3. Optionally create `.claude/audit-council.json` from the template to enable the council step. If you don't, behavior is identical to v0.1.0 (single-source verdict).
4. Resume audits — recovery from partial state works as before, with one addition: if a group has verdict.md but no council-consensus.md and council is now configured, the framework re-runs only the council step.

## Extending

- **New audit modes.** Add a reviewer agent (e.g. `audit-delta-reviewer.md`) with `model: sonnet`. Define the mode prefix in project CLAUDE.md.
- **Custom severity rubric.** Override in project CLAUDE.md ("P0 = thesis defense fails without this fix").
- **Custom council prompt.** The orchestrator's council prompt is in its agent file. Fork the plugin and adjust if your domain needs different voting categories.
