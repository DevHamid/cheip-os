#!/usr/bin/env bash
# Overlay the GmsCompat layer tree onto a synced Android checkout.
#
# The layer is not a patch series: it is a per-repo file tree derived from
# GrapheneOS's own Android 16 source (see extract-a16-layer.py), already merged
# per file against the LineageOS base. Applying it is therefore a copy, and the
# only failure modes worth failing on are a missing repo directory (the local
# manifest did not sync it) and a manifest mismatch.
#
#   apply-layer.sh --layer <dir> --tree <android-checkout> [--dry-run]
#
# The layer dir holds <repo>/<path> for every repo it touches (repo names carry
# slashes, e.g. packages/apps/Settings) plus layer-manifest.tsv with
# "repo<TAB>path<TAB>status" for every file. The manifest - not a directory
# scan - decides what is applied, because a directory scan cannot tell
# "packages/apps/Settings" from three nested directories.
set -euo pipefail

layer=""; tree=""; dry=0
while [ $# -gt 0 ]; do
  case "$1" in
    --layer) layer=$2; shift 2 ;;
    --tree) tree=$2; shift 2 ;;
    --dry-run) dry=1; shift ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
[ -n "$layer" ] && [ -n "$tree" ] || { echo "usage: apply-layer.sh --layer DIR --tree DIR" >&2; exit 2; }
[ -d "$layer" ] || { echo "no layer dir: $layer" >&2; exit 2; }
[ -d "$tree" ]  || { echo "no tree dir: $tree" >&2; exit 2; }
manifest="$layer/layer-manifest.tsv"
[ -f "$manifest" ] || { echo "no layer-manifest.tsv in $layer" >&2; exit 2; }

copied=0; unchanged=0; created=0; absent=0
declare -A seen_repo=()
while IFS=$'\t' read -r repo path status; do
  [ "$repo" = "repo" ] && continue          # header
  [ -n "$repo" ] && [ -n "$path" ] || continue
  src="$layer/$repo/$path"
  dst="$tree/$repo/$path"
  if [ ! -f "$src" ]; then
    echo "MISSING LAYER FILE: $repo/$path (manifest says $status)" >&2
    absent=$((absent+1)); continue
  fi
  if [ ! -d "$tree/$repo" ]; then
    if [ -z "${seen_repo[$repo]:-}" ]; then
      echo "MISSING REPO in tree: $repo" >&2
      seen_repo[$repo]=1
    fi
    absent=$((absent+1)); continue
  fi
  if [ -f "$dst" ] && cmp -s "$src" "$dst"; then
    unchanged=$((unchanged+1)); continue
  fi
  [ -f "$dst" ] || created=$((created+1))
  if [ "$dry" = 1 ]; then
    echo "would write $repo/$path"
  else
    mkdir -p "$(dirname "$dst")"
    cp -f "$src" "$dst"
  fi
  copied=$((copied+1))
done < "$manifest"

echo "layer applied: $copied written ($created new), $unchanged already identical, $absent unresolved"
[ "$absent" = 0 ] || exit 1
