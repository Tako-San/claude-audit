#!/usr/bin/env bash
# precheck.sh — run deterministic tools (linters, type-checkers, formatters) on a file list.
# Output goes to audit/findings/<group_id>/precheck/<tool>.txt for reviewer consumption.
#
# Usage: GROUP_ID=G3 precheck.sh <file1> <file2> ...
# Env:
#   GROUP_ID         required — destination subdir under audit/findings/
#   PRECHECK_CONFIG  default audit/.precheck.json
#   PRECHECK_MAX_LINES  truncate any tool output above this (default 500)

set -u

GROUP_ID=${GROUP_ID:?required, e.g. GROUP_ID=G3}
CONFIG=${PRECHECK_CONFIG:-audit/.precheck.json}
MAX_LINES=${PRECHECK_MAX_LINES:-500}
OUT_DIR="audit/findings/${GROUP_ID}/precheck"

# No config = no precheck. Reviewer will see absent directory and skip.
if [[ ! -f "$CONFIG" ]]; then
  exit 0
fi
command -v jq >/dev/null 2>&1 || { echo "precheck: jq not in PATH, skipping" >&2; exit 0; }

mkdir -p "$OUT_DIR"

# Build associative array of extensions → file list
declare -A FILES_BY_EXT
declare -a ALL_FILES
for f in "$@"; do
  [[ -f "$f" ]] || continue
  ALL_FILES+=("$f")
  ext="${f##*.}"
  FILES_BY_EXT[$ext]+="$f "
done

[[ ${#ALL_FILES[@]} -eq 0 ]] && { echo "precheck: empty file list for $GROUP_ID" >&2; exit 0; }

# Iterate tools in config
n_tools=$(jq '.tools | length' "$CONFIG")
echo "precheck $GROUP_ID: $n_tools tool(s), ${#ALL_FILES[@]} file(s)" > "$OUT_DIR/_summary.txt"

for i in $(seq 0 $((n_tools - 1))); do
  name=$(jq -r ".tools[$i].name" "$CONFIG")
  command_tmpl=$(jq -r ".tools[$i].command" "$CONFIG")
  extensions=$(jq -r ".tools[$i].extensions[]?" "$CONFIG" 2>/dev/null | tr '\n' ' ')
  timeout_s=$(jq -r ".tools[$i].timeout_seconds // 300" "$CONFIG")
  enabled=$(jq -r ".tools[$i].enabled // true" "$CONFIG")

  if [[ "$enabled" != "true" ]]; then
    echo "  [$name] disabled, skipping" >> "$OUT_DIR/_summary.txt"
    continue
  fi

  # Filter file list by extensions
  matched_files=""
  if [[ -z "$extensions" ]]; then
    matched_files="${ALL_FILES[*]}"
  else
    for ext in $extensions; do
      matched_files+=" ${FILES_BY_EXT[$ext]:-}"
    done
    matched_files=$(echo "$matched_files" | xargs -n1 | sort -u | xargs)
  fi

  if [[ -z "$matched_files" ]]; then
    echo "  [$name] no matching files, skipping" >> "$OUT_DIR/_summary.txt"
    continue
  fi

  # Substitute {files} placeholder in command template
  cmd="${command_tmpl/\{files\}/$matched_files}"

  echo "  [$name] running: $cmd" >> "$OUT_DIR/_summary.txt"
  out_file="$OUT_DIR/${name}.txt"
  err_file="$OUT_DIR/${name}.stderr"

  # Run with timeout; capture exit code; truncate large output
  if timeout "$timeout_s" bash -c "$cmd" > "$out_file.raw" 2> "$err_file"; then
    rc=0
  else
    rc=$?
  fi
  total_lines=$(wc -l < "$out_file.raw")
  if (( total_lines > MAX_LINES )); then
    head -n "$MAX_LINES" "$out_file.raw" > "$out_file"
    echo "" >> "$out_file"
    echo "[precheck: truncated — original was $total_lines lines, limit $MAX_LINES]" >> "$out_file"
  else
    mv "$out_file.raw" "$out_file"
  fi
  rm -f "$out_file.raw"
  echo "    exit=$rc, lines=$total_lines" >> "$OUT_DIR/_summary.txt"
done

echo "precheck $GROUP_ID complete" >> "$OUT_DIR/_summary.txt"
