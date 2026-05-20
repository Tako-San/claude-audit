---
description: Interactively scaffold a new audit in the current directory. Detects repos, asks about scope and chunking, generates CLAUDE.md / settings.json / STATE.md / PROMPT.md / audit dirs.
argument-hint: "(no args needed; pass --auto to use defaults without prompts)"
---

You are scaffolding a new audit in the current working directory. The audit framework, agents, and templates ship with this plugin — your job is project-specific configuration.

Templates live at `${CLAUDE_PLUGIN_ROOT}/templates/`. Use them as the source for project files; do not generate file content from scratch.

## Phase 1 — Inventory

Inspect cwd:
- `ls -la` for top-level entries.
- For each subdirectory, test if it's a git repo: `git -C <dir> rev-parse --git-dir 2>/dev/null`.
- For each detected git repo, gather: HEAD sha (first 7), the default-config user email (`git -C <dir> config user.email`), and a quick count of commits by that email.
- Note any non-repo dirs as "sibling" (relevant for permissions deny list).

Present a structured summary to the user:

```
Detected in <cwd>:
- foo/ (git repo, HEAD abc1234, default email user@x, 14 commits by that author)
- bar/ (git repo, HEAD def5678, default email user@x, 0 commits)
- baz/ (not a git repo — will be added to deny list as sibling)
- audit/ (EXISTS — see safety check below)
```

**Safety check.** Inspect what already exists in cwd. Handle each case:

**Case A: `audit/findings/` exists from a prior run (cross-audit memory candidate).**
Ask user: "Found previous audit findings. Pick one:
- (a) abort — keep everything as-is, don't start a new audit
- (b) archive previous to `audit/history/<timestamp>/` — start fresh but enable cross-audit memory for re-discovery checks
- (c) overwrite — wipe previous findings entirely (loses ability to do delta against this run)
Default: (b)."

If (b): create `audit/history/<ISO-timestamp-with-dashes>/`, `mv audit/findings audit/history/<ts>/findings`, `cp audit/STATE.md audit/history/<ts>/STATE.md`, then start clean. The reviewer agents will pick up the most recent history entry per group automatically.

If (c): `rm -rf audit/findings audit/STATE.md`. Confirm with user once more before destructive op.

**Case B: `CLAUDE.md`, `.claude/settings.json`, or `PROMPT.md` exist but no findings/.**
Standard backup flow:
- (a) abort
- (b) move to `<name>.bak-<unix-ts>`
- (c) overwrite

Default (a). Confirm before any destructive op.

## Phase 2 — Scope

For each detected git repo, ask the user one repo at a time (not all at once):

> "Audit `foo`? (y/n, default y)"
> If yes: "Mode for `foo`? (s)eries / (S)tate / (b)oth"
> If series: "Author email? (default: <from git config>)"

Build an internal plan. After all repos answered, show summary:

```
Audit plan:
- foo: series (email=user@x, 14 commits)
- bar: state (HEAD def5678)
- baz: skipped
Sibling dirs to deny: docs, scripts, README.md (file, not dir, will be allowed)
```

Ask for confirmation. If user says "edit", let them name a repo and adjust.

## Phase 3 — Chunking

This is the hardest step. The user is the chunker; you propose, they confirm or edit.

**For each series-mode repo:**

1. Pull the commit list filtered by the chosen email:
   `git -C <repo> log --author=<email> --reverse --pretty=format:'%h|%ad|%s' --date=short --name-only`
2. Cluster commits by signals:
   - Subject prefix (`[Debug]`, `[FIRRTL]`, `[test]`, `feat:`, `fix:`)
   - Touched directories (look at `--name-only`)
   - Date contiguity
3. Propose initial chunking, e.g.:

```
Proposed groups for foo:
  G1 (4 commits) — Debug dialect foundation
    e9c9b73a [Debug] add EnumDefOp...
    23f8cc58 [Analysis] sequential IDs...
    ce426c69 [Debug] UHDI statement-tree ops...
    c6eec2a0 [Analysis] TestPasses surface...
  G2 (4 commits) — Intrinsic boundary
    ...
```

4. Ask user: approve, edit one group, or fully manual?
   - "edit": ask for group number, then for new commit list.
   - "manual": leave STATE.md with `G1: pending` placeholders, no commit assignments. User edits CLAUDE.md after.

**For each state-mode repo:**

1. Show top-level subsystem dirs:
   `ls -d <repo>/*/ | head -30`
2. Propose chunking by subsystem, e.g.:

```
Proposed groups for bar:
  U1 — schemas + validation (paths: schemas/**, validate/**)
  U2 — converter core (paths: converter/**, common/**)
  U3 — tooling + CI (paths: tools/**, .github/**)
```

3. Same approve/edit/manual flow.

**Hard limit:** if user proposes >12 groups for a single repo, push back — that's too granular for one audit run. Suggest merging.

## Phase 4 — Generate files

Read the four template files from `${CLAUDE_PLUGIN_ROOT}/templates/`:
- `project-CLAUDE.md` → `<cwd>/CLAUDE.md`
- `settings.json`     → `<cwd>/.claude/settings.json`
- `STATE.md`          → `<cwd>/audit/STATE.md`
- `PROMPT.md`         → `<cwd>/PROMPT.md`

Substitute placeholders:

**project-CLAUDE.md** placeholders:
- `<PROJECT NAME>` → directory basename or user-provided name
- `<TOPOLOGY>` → bullet list of audited repos with modes
- `<AUTHOR_IDENTITY>` → list of emails (only series-mode repos)
- `<SERIES_GROUPS>` → fully expanded G groups with sha lists (or `(no series groups in this audit)` if none)
- `<STATE_GROUPS>` → fully expanded U groups with path globs (or `(no state groups)`)
- `<OUT_OF_SCOPE>` → list including: foreign repos (siblings), formatting unless affecting correctness, refactor suggestions

**settings.json** placeholders:
- Inject `Bash(git -C <repo> log:*)` and similar allow rules for each AUDITED repo.
- Inject `Edit(<repo>/**)` and `Write(<repo>/**)` deny rules for each audited and each sibling repo.
- Keep the standard sections (rm, mv, push, etc., WebSearch/WebFetch) verbatim.

**STATE.md**:
- One `<group_id>: pending` line per group from the chunking phase.
- Series block first (G1, G2, ...), state block second (U1, U2, ...).

**PROMPT.md**: copy verbatim.

Create directories: `mkdir -p <cwd>/audit/findings <cwd>/.claude`.

## Phase 4b — Detect precheck tools and configs

Two-step detection: which tools are usable, and whether they have configs.

### Step 1: tool availability

For each AUDITED repo, check three things per candidate tool:
1. Tool binary is in PATH (`command -v <tool>`)
2. Files with the relevant extension exist in the repo
3. A project config for the tool exists in the audited repo (do NOT modify it — read-only)

Tool inventory:

| Tool | Binary check | Extensions | Looks for config in audited repo |
|---|---|---|---|
| ruff | `command -v ruff` | `.py` | `pyproject.toml` (with `[tool.ruff]`), `ruff.toml`, `.ruff.toml` |
| mypy | `command -v mypy` | `.py` | `pyproject.toml` (`[tool.mypy]`), `mypy.ini`, `setup.cfg` (`[mypy]`) |
| bandit | `command -v bandit` | `.py` | `.bandit`, `pyproject.toml` (`[tool.bandit]`) |
| clang-tidy | `command -v clang-tidy` | `.cpp`, `.cc`, `.h`, `.hpp` | `.clang-tidy` in repo; also needs `compile_commands.json` |
| clang-format | `command -v clang-format` | `.cpp`, `.cc`, `.h`, `.hpp` | `.clang-format` |
| scalafmt | `command -v scalafmt` | `.scala`, `.sbt` | `.scalafmt.conf` |
| shellcheck | `command -v shellcheck` | `.sh`, `.bash` | `.shellcheckrc` (project root or `~`) |
| cargo clippy | `command -v cargo` + has `Cargo.toml` | `.rs` | clippy uses Cargo.toml + `.clippy.toml` |
| eslint | `command -v eslint` or local in `node_modules` | `.js`, `.ts`, `.jsx`, `.tsx` | `.eslintrc*`, `eslint.config.*`, `package.json` field |

For each tool, classify into one of:
- **`available + has-config`** — tool installed, project config present. Use the project's config (just call the tool, it'll auto-pick up the config).
- **`available + no-config`** — tool installed, project has no config. Eligible for default-config generation.
- **`available + needs-build`** — like clang-tidy without `compile_commands.json`. Set `enabled: false` with note.
- **`unavailable`** — tool not in PATH. Skip silently (or note for user if they want to install).

Present to user:

```
Precheck tool inventory:

  foo/  (Python):
    ✓ ruff        — installed, project config in pyproject.toml      → use project config
    ✗ mypy        — installed, NO project config                     → can ship audit-default config
    ✗ bandit      — installed, NO project config                     → can ship audit-default config

  bar/  (C++):
    ✓ clang-tidy  — installed, project config in .clang-tidy         → use project config
                  ! WARNING: no compile_commands.json found — will be enabled: false
    ✗ clang-format — not installed                                   → skip

Enable precheck? (y/n, default y)
```

If user says yes — continue. If no — skip Phase 4b entirely.

### Step 2: ship default configs for `available + no-config` tools

For each tool in `available + no-config`:

Ask the user: "Ship audit-default config for <tool>? (y/n/show)"
- `show` — print the contents of `${CLAUDE_PLUGIN_ROOT}/templates/configs/<tool-config-file>` so user can review.
- `y` — copy the default config to `audit/configs/<tool-config-file>`. Set the precheck command to use it via `--config audit/configs/<...>` or whatever flag the tool uses.
- `n` — skip the tool entirely (don't add to .precheck.json), OR add but with the tool's built-in defaults (ask which).

Config file mapping:

| Tool | Default file in plugin | Destination | Command flag |
|---|---|---|---|
| ruff   | `templates/configs/ruff.toml`     | `audit/configs/ruff.toml`        | `--config audit/configs/ruff.toml` |
| mypy   | `templates/configs/mypy.ini`      | `audit/configs/mypy.ini`         | `--config-file audit/configs/mypy.ini` |
| bandit | `templates/configs/bandit.yaml`   | `audit/configs/bandit.yaml`      | `-c audit/configs/bandit.yaml` |
| clang-tidy | `templates/configs/.clang-tidy` | `audit/configs/clang-tidy.yaml` | `--config-file=audit/configs/clang-tidy.yaml` |
| scalafmt | `templates/configs/scalafmt.conf` | `audit/configs/scalafmt.conf`  | `--config audit/configs/scalafmt.conf` |
| shellcheck | `templates/configs/shellcheckrc` | `audit/configs/.shellcheckrc`  | `--rcfile=audit/configs/.shellcheckrc` |

Note: configs go in `audit/configs/`, NOT in the audited repo. The audit framework's read-only contract forbids modifying audited code.

### Step 3: write `audit/.precheck.json`

Copy `${CLAUDE_PLUGIN_ROOT}/templates/precheck.example.json` as a starting point. Modify per the above:
- Remove tools the user didn't enable.
- For tools using audit-default config: command includes the right `--config` flag.
- For tools using project config: command is plain (tool auto-detects project config).
- For tools needing a build: set `enabled: false` with `"_note": "Enable after configuring compile_commands.json"`.

### Honest caveats to print to user

- "The defaults I shipped are AUDIT-TUNED: catch real bugs, skip style nits. They are opinionated. Review `audit/configs/*` and edit before you depend on them."
- "I cannot generate clang-tidy's `compile_commands.json` — that requires running your build with `CMAKE_EXPORT_COMPILE_COMMANDS=ON` or using `bear` / `intercept-build`."
- "If a tool produces too many warnings, edit the config to tighten select/ignore lists. Re-running precheck doesn't re-run the audit cycle, it's cheap."
- "If you'd rather not have any default configs, delete `audit/configs/<tool>.*` and remove the `--config` flag from `audit/.precheck.json`. The tool will use its own defaults."


## Phase 5 — Patch pre-extraction (series mode only)

For each series-mode repo, ask user:
> "Pre-extract patches for foo? (y/n, default y — needed before audit starts)"

If yes, for each group:
- Determine the SHA range: `<first-sha>^..<last-sha>` (or list specific shas if non-contiguous)
- Run `git -C <repo> format-patch -o audit/series-<repo>/ <range>`
- Sanity-check: number of `.patch` files should match number of commits in the group. If mismatch, warn user — foreign commits may be in range.

If user says no, note it: the audit will fail until they run format-patch manually.

## Phase 5b — Council config (optional)

Ask: "Enable cross-model council? (y/n, default n)"

If yes:
1. Copy `${CLAUDE_PLUGIN_ROOT}/templates/audit-council.example.json` to `<cwd>/.claude/audit-council.json`.
2. Tell user: "Edit `.claude/audit-council.json` to configure council members. Default has placeholders for one Claude sonnet teammate and one DeepSeek CLI member. Remove members you don't want. Adjust `min_dissent_threshold` (default 2)."
3. Validate the resulting JSON is parseable. If not, warn user.

If no: skip. Audit runs single-source. User can enable council later by creating the file manually.

The audit-council-orchestrator agent only activates if this file exists; otherwise step 8 of the cycle is skipped.

## Phase 6 — Report

After all files are written:

1. `ls -R audit .claude PROMPT.md CLAUDE.md` to confirm structure.
2. Print kickoff:

```
Scaffolding complete. To run the audit:

  Option 1 (recommended): use the plugin's embedded driver
    tmux new-session -s audit
    cd <cwd>
    claude
    > /audit-run

  Option 2 (manual): plain bash loop
    cd <cwd>
    i=0
    while [ $i -lt 30 ]; do
      i=$((i+1))
      echo "=== iter $i $(date -Iseconds) ===" | tee -a audit/ralph.log
      cat PROMPT.md | claude -p 2>&1 | tee -a audit/ralph.log
      grep -qE "^EXIT_SIGNAL|^STALLED" audit/STATE.md && break
    done

The embedded driver handles session-limit waits automatically;
the plain loop will fail/retry tightly if you hit a quota cap.

Detach with Ctrl+b d. In the morning:
  cat audit/STATE.md
  ls audit/findings
  cat audit/findings/G1/verdict.md
```

3. Print caveats:
   - Sibling dirs added to deny list — user may want to add more.
   - State-mode group paths if auto-chunked — user should review.
   - Council config: scaffolded? Where to edit if so.
   - Anything ambiguous from chunking.

## Hard rules

- Use templates from `${CLAUDE_PLUGIN_ROOT}/templates/` — do not generate file content from scratch.
- Do NOT call audit-* role agents (reviewer/prosecutor/defender/arbiter/slop-hunter). This is init only.
- Do NOT make scope decisions for the user. You propose, they confirm.
- Do NOT pre-extract patches without explicit yes.
- If anything is ambiguous, ASK ONE QUESTION and wait for response. Do not assume.
- Always show a confirmation summary before writing files.
- After writing files, do NOT start the audit loop yourself. User runs the loop manually.
