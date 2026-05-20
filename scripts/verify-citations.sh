#!/usr/bin/env bash
# verify-citations.sh — check that every `path:Lrange` @ `sha` citation in a
# findings file actually points to an existing file at that sha.
#
# Defends against LLM hallucination: arbiter / reviewer fabricating a citation
# to a file that doesn't exist, or to a sha that doesn't have that file.
#
# Usage: verify-citations.sh <findings-file>
#        verify-citations.sh audit/findings/G3/verdict.md
#
# Exit codes:
#   0 — all citations resolve
#   1 — at least one bad citation (printed to stdout)
#   2 — usage error or file not found

set -u

FILE="${1:-}"
[[ -z "$FILE" ]] && { echo "usage: verify-citations.sh <file>" >&2; exit 2; }
[[ -f "$FILE" ]] || { echo "verify-citations: $FILE not found" >&2; exit 2; }

bad_count=0
checked_count=0
declare -A seen_pairs  # avoid re-checking same path@sha repeatedly

# Citation format: `<repo>/path/to/file.ext:L<start>(-L<end>)?` @ `<sha-or-HEAD>`
# Both backtick-wrapped. Path includes the repo name as first component.

while IFS= read -r line; do
  # Extract path token and sha token
  path_token=$(echo "$line" | grep -oE '`[^`]+:L[0-9]+(-L[0-9]+)?`' | head -1 | tr -d '`')
  sha_token=$(echo "$line" | grep -oE '@[[:space:]]+`[^`]+`' | head -1 | sed -E 's/^@[[:space:]]*//' | tr -d '`')

  [[ -z "$path_token" || -z "$sha_token" ]] && continue

  # Strip :L<n>(-L<m>)? suffix to get just the path
  path_only="${path_token%%:L*}"
  repo="${path_only%%/*}"
  rel_path="${path_only#*/}"

  # If path doesn't have a slash, it's just a filename (no repo prefix) — skip with warning
  if [[ "$repo" == "$path_only" ]]; then
    echo "WARN: citation has no repo prefix: $path_only — $line"
    continue
  fi

  # Repo dir must exist
  if [[ ! -d "$repo" ]]; then
    echo "BAD: repo dir '$repo' not in cwd ($(pwd)) — $line"
    bad_count=$((bad_count + 1))
    continue
  fi

  # Resolve HEAD if needed
  sha="$sha_token"
  if [[ "$sha" == "HEAD" ]]; then
    sha=$(git -C "$repo" rev-parse HEAD 2>/dev/null || true)
    if [[ -z "$sha" ]]; then
      echo "BAD: HEAD couldn't be resolved for repo '$repo' — $line"
      bad_count=$((bad_count + 1))
      continue
    fi
  fi

  # Dedup repeated checks
  key="${repo}|${sha}|${rel_path}"
  if [[ -n "${seen_pairs[$key]:-}" ]]; then
    continue
  fi
  seen_pairs[$key]=1

  checked_count=$((checked_count + 1))

  # The critical check: does the file exist at this sha?
  if ! git -C "$repo" cat-file -e "${sha}:${rel_path}" 2>/dev/null; then
    echo "BAD: $repo at $sha doesn't have '$rel_path' — $line"
    bad_count=$((bad_count + 1))
  fi
done < "$FILE"

if [[ $bad_count -gt 0 ]]; then
  echo ""
  echo "verify-citations: $bad_count bad citation(s) out of $checked_count unique checked"
  exit 1
fi

echo "verify-citations: all $checked_count unique citations resolve cleanly"
exit 0
