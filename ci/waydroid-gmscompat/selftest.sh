#!/usr/bin/env bash
# Offline self-test for apply-series.sh - no Android tree, no network.
#
# Builds a throwaway git "origin", exports three patches with format-patch,
# arranges a target tree where the middle patch must conflict, and asserts:
#   1. the full series exits 1, reporting APPLIED, CONFLICT and BLOCKED rows;
#   2. the conflicting repository is left clean (no am session, no dirt);
#   3. a series without the conflicting patch exits 0 and applies everything;
#   4. a missing repository tree exits 2.
set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

fail() { echo "SELFTEST FAIL: $*" >&2; exit 1; }

# --- origin: base + three commits ------------------------------------------
mkdir -p "$TMP/origin" && cd "$TMP/origin"
git init -q
git config user.email t@t; git config user.name t
printf 'alpha\nbeta\ngamma\n' > shared.txt
git add shared.txt && git commit -qm base
base=$(git rev-parse HEAD)

printf 'one\ntwo\n' > other.txt && git add other.txt && git commit -qm "p1: add other"
printf 'alpha\nBETA-CHANGED\ngamma\n' > shared.txt
git commit -qam "p2: change beta"
printf 'three\n' > third.txt && git add third.txt && git commit -qm "p3: add third"

mkdir -p "$TMP/port/patches/frameworks_base"
git format-patch -q "$base" --no-signature -o "$TMP/port/raw"
i=0
for p in "$TMP/port/raw"/*.patch; do
  i=$((i+1))
  cp "$p" "$TMP/port/patches/frameworks_base/$(printf '%04d' $i)-$(basename "$p" | sed 's/^[0-9]*-//')"
done

# --- target tree: base, then beta pre-modified so p2 conflicts -------------
mkdir -p "$TMP/tree/frameworks/base" && cd "$TMP/tree/frameworks/base"
git init -q
git config user.email t@t; git config user.name t
printf 'alpha\nbeta\ngamma\n' > shared.txt
git add shared.txt && git commit -qm base
printf 'alpha\nBETA-BY-LINEAGE\n' > shared.txt
git commit -qam "lineage changed beta"

# --- series files ----------------------------------------------------------
entries=$(for p in "$TMP"/port/patches/frameworks_base/*.patch; do
  printf -- '- repo: frameworks/base\n  gos: platform_frameworks_base\n  patch: %s\n  commit: x\n  gos_commit: y\n  subject: %s\n  include: true\n' \
    "${p#$TMP/port/}" "$(basename "$p")"
done)

printf 'series:\n%s\n' "$entries" > "$TMP/full.yaml"
# p1 + p3 only: drop the second entry (the conflicting one)
printf 'series:\n%s\n' "$entries" | awk 'BEGIN{n=0;skip=0} /^- repo:/{n++} {if(n==2){next} print}' > "$TMP/clean.yaml"

run() { # run <series> <expect-exit> <report>
  set +e
  "$here/apply-series.sh" --tree "$TMP/tree" --series "$1" --port "$TMP/port" \
      --all --report "$3" > "$TMP/out.log" 2>&1
  got=$?
  set -e
  [ "$got" = "$2" ] || { cat "$TMP/out.log"; fail "expected exit $2, got $got for $1"; }
}

# 1 + 2: full series conflicts, tree stays clean
run "$TMP/full.yaml" 1 "$TMP/full.tsv"
grep -q 'APPLIED' "$TMP/full.tsv" || fail "no APPLIED row in full report"
grep -q 'CONFLICT' "$TMP/full.tsv" || fail "no CONFLICT row in full report"
grep -q 'BLOCKED' "$TMP/full.tsv" || fail "no BLOCKED row after the conflict"
[ -d "$TMP/tree/frameworks/base/.git/rebase-apply" ] && fail "am session left behind"
[ -z "$(git -C "$TMP/tree/frameworks/base" status --porcelain)" ] || fail "tree dirty after abort"

# 3: series without the conflicting patch is clean
run "$TMP/clean.yaml" 0 "$TMP/clean.tsv"
[ "$(grep -c APPLIED "$TMP/clean.tsv")" = 2 ] || fail "expected 2 APPLIED rows"
[ ! -e "$TMP/tree/frameworks/base/third.txt" ] && fail "p3 did not land"

# 4: missing tree exits 2
rm -rf "$TMP/tree/frameworks"
run "$TMP/clean.yaml" 2 "$TMP/missing.tsv"

echo "selftest: OK (conflict reported + aborted clean, clean series applies, missing tree detected)"
