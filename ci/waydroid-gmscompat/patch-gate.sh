#!/usr/bin/env bash
# Patch gate: clone the needed LineageOS repos at one branch and try to apply
# the GmsCompat series. This is the cheap experiment that measures how far an
# A17 patch set is from an A16 tree before anyone spends hours on a build.
#
# Usage:
#   patch-gate.sh --work DIR [--base lineage-23.2] [--series series.yaml]
#                 [--port DIR] [--repos a,b] [--min-free-gb 6]
#
# Clone strategy: --depth 1 --single-branch. Repos are cloned one at a time and
# the free disk is checked before each; a repo that would not fit is skipped
# and reported, never allowed to fill the disk.
#
# Exit: 0 if every cloned repo applied cleanly, 1 if any conflict, 2 on setup.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
work=""; base=lineage-23.2; series="$here/series.yaml"
port=/opt/data/cache/scratch/gmscompat-port; repos=""; min_free=6

while [ $# -gt 0 ]; do
  case "$1" in
    --work) work=${2:?}; shift 2 ;;
    --base) base=${2:?}; shift 2 ;;
    --series) series=${2:?}; shift 2 ;;
    --port) port=${2:?}; shift 2 ;;
    --repos) repos=${2:?}; shift 2 ;;
    --min-free-gb) min_free=${2:?}; shift 2 ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
[ -n "$work" ] || { echo "--work DIR is required" >&2; exit 2; }
mkdir -p "$work"

# Repos in series order, filtered.
mapfile -t wanted < <(python3 - "$series" "$repos" <<'PY'
import sys
series, only = sys.argv[1], [r for r in sys.argv[2].split(",") if r]
seen, cur, inc = [], None, True
for line in open(series, encoding="utf-8"):
    s = line.strip()
    if s.startswith("- repo:"):
        if cur and inc and cur not in seen: seen.append(cur)
        cur = s.split(":", 1)[1].strip(); inc = True
    elif s.startswith("include:"):
        inc = s.split(":", 1)[1].strip() == "true" or bool(only)
if cur and inc and cur not in seen: seen.append(cur)
for r in seen:
    if not only or r in only: print(r)
PY
)
[ ${#wanted[@]} -gt 0 ] || { echo "no repos selected" >&2; exit 2; }
echo "repos: ${wanted[*]}"

declare -A outcome=()
rc=0
for repo in "${wanted[@]}"; do
  free=$(df -Pk "$work" | awk 'NR==2{printf "%d", $4/1024/1024}')
  if [ "$free" -lt "$min_free" ]; then
    echo "SKIP $repo: only ${free}G free (< ${min_free}G)"
    outcome[$repo]=skipped
    continue
  fi
  dir="$work/$repo"
  if [ ! -d "$dir/.git" ]; then
    name=android_${repo//\//_}
    echo "== clone $repo (LineageOS/$name @ $base), ${free}G free"
    if ! git clone -q --depth 1 --single-branch -b "$base" \
         "https://github.com/LineageOS/$name.git" "$dir" 2>&1 | tail -2; then
      echo "CLONE FAILED $repo"
      outcome[$repo]=clone-failed
      rc=1
      continue
    fi
  fi
  set +e
  "$here/apply-series.sh" --tree "$work" --series "$series" --port "$port" \
      --all --repo "$repo" --report "$work/$repo.tsv" > "$work/$repo.log" 2>&1
  got=$?
  set -e
  tail -3 "$work/$repo.log" | sed "s|^|   $repo: |"
  case $got in
    0) outcome[$repo]=clean ;;
    1) outcome[$repo]=conflict; rc=1 ;;
    *) outcome[$repo]=error; rc=1 ;;
  esac
done

echo "---- summary ----"
for repo in "${wanted[@]}"; do printf '%-40s %s\n' "$repo" "${outcome[$repo]:-not-run}"; done
{
  echo "# GmsCompat patch gate - $base"
  echo
  echo "| repo | result |"
  echo "|---|---|"
  for repo in "${wanted[@]}"; do echo "| $repo | ${outcome[$repo]:-not-run} |"; done
} > "$work/summary.md"
exit $rc
