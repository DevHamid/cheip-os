#!/usr/bin/env bash
# Apply the GmsCompat patch series to a Waydroid/LineageOS source tree.
#
# Strict by design: a patch that does not apply stops that repository (later
# patches depend on it) and is reported, never skipped silently. The exit code
# tells you whether the series is clean, so CI can gate on it.
#
# Usage:
#   apply-series.sh --tree DIR [--series series.yaml] [--port DIR]
#                   [--include-only | --all] [--repo PATH]...
#                   [--report FILE]
#
#   --tree DIR       source tree (each repo is a git checkout at DIR/<repo>)
#   --series FILE    inventory from gen-series.py (default: series.yaml here)
#   --port DIR       reference-port clone holding the patches (default below)
#   --include-only   only entries marked include=true (default)
#   --all            every entry
#   --repo PATH      restrict to these repos (repeatable)
#   --report FILE    write a TSV (repo, index, status, gos_commit, subject)
#
# Exit: 0 all applied, 1 conflicts, 2 missing trees / bad input.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
tree=""; series="$here/series.yaml"; port=/opt/data/cache/scratch/gmscompat-port
mode=include; report=""; declare -a only=()

while [ $# -gt 0 ]; do
  case "$1" in
    --tree) tree=${2:?}; shift 2 ;;
    --series) series=${2:?}; shift 2 ;;
    --port) port=${2:?}; shift 2 ;;
    --include-only) mode=include; shift ;;
    --all) mode=all; shift ;;
    --repo) only+=("${2:?}"); shift 2 ;;
    --report) report=${2:?}; shift 2 ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

[ -n "$tree" ] || { echo "--tree DIR is required" >&2; exit 2; }
[ -d "$tree" ] || { echo "no such tree: $tree" >&2; exit 2; }
[ -f "$series" ] || { echo "no series file: $series" >&2; exit 2; }
[ -d "$port" ] || { echo "no reference port: $port" >&2; exit 2; }

# Parse the series into TSV rows: repo, patch, gos_commit, subject, include.
rows=$(python3 - "$series" "$mode" <<'PY'
import sys
series, mode = sys.argv[1], sys.argv[2]

def print_row(e, mode):
    if mode == "include" and e.get("include") != "true":
        return
    print("\t".join([e["repo"], e.get("patch", ""), e.get("gos_commit", ""),
                     e.get("subject", "")]))

cur = {}
for line in open(series, encoding="utf-8"):
    line = line.rstrip("\n")
    if line.startswith("- repo:"):
        if cur:
            print_row(cur, mode)
        cur = {"repo": line.split(":", 1)[1].strip()}
    elif line.startswith("  ") and ":" in line:
        k, v = line.strip().split(":", 1)
        cur[k] = v.strip()
if cur:
    print_row(cur, mode)
PY
)

# Helper so the function is defined before the loop uses it (bash parses first).
: > "${report:-/dev/null}"
if [ -n "$report" ]; then
  printf 'repo\tindex\tstatus\tgos_commit\tsubject\n' > "$report"
fi

declare -A seen=()
conflicts=0 missing=0 applied=0
while IFS=$'\t' read -r repo patch gos subject; do
  [ -n "$repo" ] || continue
  if [ ${#only[@]} -gt 0 ]; then
    keep=0
    for r in "${only[@]}"; do [ "$r" = "$repo" ] && keep=1; done
    [ $keep = 1 ] || continue
  fi
  if [ -n "${seen[$repo]:-}" ]; then
    if [ "${seen[$repo]}" = blocked ]; then
      [ -n "$report" ] && printf '%s\t%s\t%s\t%s\t%s\n' "$repo" "-" BLOCKED "$gos" "$subject" >> "$report"
      continue
    fi
  fi
  if [ ! -d "$tree/$repo/.git" ]; then
    seen[$repo]=missing
    missing=$((missing+1))
    echo "MISSING TREE $repo"
    [ -n "$report" ] && printf '%s\t%s\t%s\t%s\t%s\n' "$repo" "-" MISSING "$gos" "$subject" >> "$report"
    continue
  fi
  p="$port/$patch"
  if [ ! -f "$p" ]; then
    echo "MISSING PATCH $patch" >&2
    conflicts=$((conflicts+1))
    continue
  fi
  if git -C "$tree/$repo" -c user.name=gate -c user.email=gate@localhost \
       am -3 --keep-cr --empty=drop -q "$p" 2>/tmp/am.err; then
    applied=$((applied+1))
    seen[$repo]=ok
    [ -n "$report" ] && printf '%s\t%s\t%s\t%s\t%s\n' "$repo" "$(basename "$patch")" APPLIED "$gos" "$subject" >> "$report"
  else
    files=$(sed -n 's/^error: patch failed: //p; s/^Applying: .*//p' /tmp/am.err | head -3 | tr '\n' ' ')
    why=$(grep -v '^$' /tmp/am.err | tail -2 | tr '\n' ' ')
    git -C "$tree/$repo" am --abort 2>/dev/null || true
    conflicts=$((conflicts+1))
    seen[$repo]=blocked
    echo "CONFLICT $repo $patch $files :: $why"
    [ -n "$report" ] && printf '%s\t%s\t%s\t%s\t%s\n' "$repo" "$(basename "$patch")" CONFLICT "$gos" "$subject" >> "$report"
  fi
done <<< "$rows"

echo "----"
echo "applied=$applied conflicts=$conflicts missing_trees=$missing"
if [ $conflicts -gt 0 ]; then exit 1; fi
if [ $missing -gt 0 ]; then exit 2; fi
exit 0
