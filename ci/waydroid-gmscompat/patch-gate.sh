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
manifest="$here/manifest.xml"; independent=0

while [ $# -gt 0 ]; do
  case "$1" in
    --work) work=${2:?}; shift 2 ;;
    --base) base=${2:?}; shift 2 ;;
    --series) series=${2:?}; shift 2 ;;
    --port) port=${2:?}; shift 2 ;;
    --repos) repos=${2:?}; shift 2 ;;
    --min-free-gb) min_free=${2:?}; shift 2 ;;
    --manifest) manifest=${2:?}; shift 2 ;;
    --independent) independent=1; shift ;;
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

declare -A outcome=() indep=()
rc=0
# Projects that are GrapheneOS-only (not on LineageOS) come from manifest.xml
# at the pinned revision; everything else is a LineageOS repo at $base.
declare -A gos_rev=()
if [ -f "$manifest" ]; then
  while IFS=$'\t' read -r p r; do gos_rev[$p]=$r; done < <(python3 - "$manifest" <<'PY'
import re, sys
x = open(sys.argv[1], encoding="utf-8").read()
for m in re.finditer(r'<project\s+([^>]*)/>', x, re.S):
    a = dict(re.findall(r'(\w+)="([^"]*)"', m.group(1)))
    if "path" in a and "revision" in a:
        print(a["path"] + "\t" + a["revision"])
PY
)
fi

for repo in "${wanted[@]}"; do
  free=$(df -Pk "$work" | awk 'NR==2{printf "%d", $4/1024/1024}')
  if [ "$free" -lt "$min_free" ]; then
    echo "SKIP $repo: only ${free}G free (< ${min_free}G)"
    outcome[$repo]=skipped
    continue
  fi
  dir="$work/$repo"
  if [ ! -d "$dir/.git" ]; then
    if [ -n "${gos_rev[$repo]:-}" ]; then
      # GrapheneOS project: the repo name is the path with the platform_ prefix
      name=platform_${repo//\//_}
      url="https://github.com/GrapheneOS/$name.git"
      rev=${gos_rev[$repo]}
      echo "== clone $repo (GrapheneOS/$name @ ${rev:0:12}), ${free}G free"
      clone=(git clone -q --depth 1 --single-branch --no-tags "$url" "$dir")
    else
      name=android_${repo//\//_}
      rev=$base
      echo "== clone $repo (LineageOS/$name @ $base), ${free}G free"
      clone=(git clone -q --depth 1 --single-branch -b "$base" "https://github.com/LineageOS/$name.git" "$dir")
    fi
    if ! "${clone[@]}" 2>&1 | tail -2; then
      echo "CLONE FAILED $repo"
      outcome[$repo]=clone-failed
      rc=1
      continue
    fi
    if [ -n "${gos_rev[$repo]:-}" ] && [ "$(git -C "$dir" rev-parse HEAD)" != "$rev" ]; then
      # depth 1 of a branch may differ from the pin: fetch the exact commit
      git -C "$dir" fetch -q --depth 1 origin "$rev" && git -C "$dir" checkout -q "$rev"
    fi
  fi
  # Independent applicability first, on the pristine tree: how many of the
  # repo's patches apply at all, without dependency chains stopping the count.
  if [ "$independent" = 1 ]; then
    n=0; ok=0
    while IFS=$'\t' read -r p; do
      n=$((n+1))
      if git -C "$dir" apply --check "$port/$p" 2>/dev/null; then ok=$((ok+1)); fi
    done < <(python3 - "$series" "$repo" <<'PY'
import sys
series, repo = sys.argv[1], sys.argv[2]
cur = None
for line in open(series, encoding="utf-8"):
    s = line.strip()
    if s.startswith("- repo:"):
        cur = s.split(":", 1)[1].strip()
    elif cur == repo and s.startswith("patch:"):
        print(s.split(":", 1)[1].strip())
PY
)
    indep[$repo]="$ok/$n"
    echo "   $repo: independent apply check $ok/$n"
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
for repo in "${wanted[@]}"; do
  printf '%-40s %s %s\n' "$repo" "${outcome[$repo]:-not-run}" "${indep[$repo]:+independent=${indep[$repo]}}"
done
{
  echo "# GmsCompat patch gate - $base"
  echo
  echo "| repo | result | independent |"
  echo "|---|---|---|"
  for repo in "${wanted[@]}"; do
    echo "| $repo | ${outcome[$repo]:-not-run} | ${indep[$repo]:--} |"
  done
} > "$work/summary.md"
exit $rc
