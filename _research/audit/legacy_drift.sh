#!/usr/bin/env bash
# Lists legacy commits made after the baseline in checklists/legacy-baseline.md.
# Usage (from asset-flow-system/): bash _research/audit/legacy_drift.sh [--files]
# Reads local git refs only; refresh them first with `git -C <repo> fetch origin` (done by the human).
# Exit code: 0 = no drift, 1 = commits after the baseline exist, 2 = a repo or baseline commit is missing.
set -uo pipefail
HERE="$(cd "$(dirname "$0")/../.." && pwd)"      # asset-flow-system/
ROOT="$(cd "$HERE/.." && pwd)"                    # develop/
BASELINE="$HERE/checklists/legacy-baseline.md"
SHOW_FILES=0
[[ "${1:-}" == "--files" ]] && SHOW_FILES=1

drift=0
missing=0
# table rows: | `repo` | ref | `commit` | date | note |
while IFS='|' read -r _ repo ref commit _date _note _; do
  repo="$(echo "$repo" | tr -d '` ' )"
  ref="$(echo "$ref" | tr -d ' ')"
  commit="$(echo "$commit" | tr -d '` ')"
  [[ -z "$repo" || "$commit" == "—" || "$ref" == "(nogit)" ]] && continue
  dir="$ROOT/$repo"
  if ! git -C "$dir" rev-parse -q --verify "$ref" >/dev/null 2>&1; then
    echo "!! $repo: reference $ref not found"; missing=1; continue
  fi
  if ! git -C "$dir" cat-file -e "$commit^{commit}" 2>/dev/null; then
    echo "!! $repo: baseline commit $commit not found"; missing=1; continue
  fi
  if ! git -C "$dir" merge-base --is-ancestor "$commit" "$ref"; then
    echo "!! $repo: baseline $commit is not an ancestor of $ref (history rewritten?)"; missing=1; continue
  fi
  n=$(git -C "$dir" rev-list --count --no-merges "$commit..$ref")
  last=$(git -C "$dir" log -1 --format=%cs "$ref")
  fetched=$(stat -c %y "$dir/.git/FETCH_HEAD" 2>/dev/null | cut -c1-16)
  printf '%-44s %-15s baseline %s  new commits: %-3s (ref date %s, last fetch %s)\n' "$repo" "$ref" "$commit" "$n" "$last" "${fetched:-never}"
  if (( n > 0 )); then
    drift=1
    git -C "$dir" log --no-merges --format='    %h %cs %an: %s' "$commit..$ref"
    if (( SHOW_FILES )); then
      git -C "$dir" diff --stat=120 "$commit..$ref" -- . ':(exclude)*_test.go' ':(exclude)*.md' ':(exclude)bruno/**' | sed 's/^/      /'
    fi
  fi
done < <(sed -n '/^## 1\. Baseline/,/^## 2\./p' "$BASELINE" | grep '^| `')

(( missing )) && exit 2
(( drift )) && { echo "DRIFT: review the commits above (checklists/legacy-baseline.md §2)"; exit 1; }
echo "OK: no legacy commits after the baseline"
exit 0
