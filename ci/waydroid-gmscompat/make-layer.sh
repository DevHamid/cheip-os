#!/usr/bin/env bash
# Assemble the publishable GmsCompat layer from an extract-a16-layer.py run.
#
#   make-layer.sh --report a16-layer/report.tsv --tree a16-tree --out layer \
#                 [--fixes ci/waydroid-gmscompat/fixes] [--meta key=value ...]
#
# Every file the extractor resolved is copied out of the materialised tree into
# a per-repo overlay (out/<repo>/<path>), together with layer-manifest.tsv that
# apply-layer.sh consumes. Files with status SAME (identical on both sides) and
# A17_ONLY (the A17 patch series still owns them) are not part of the overlay.
#
# --fixes is the hand-reviewed overlay for files the 3-way merge could not
# settle; it is applied last and is the only place a human decision lives.
set -euo pipefail

report=""; tree=""; out=""; fixes=""; meta=()
while [ $# -gt 0 ]; do
  case "$1" in
    --report) report=$2; shift 2 ;;
    --tree) tree=$2; shift 2 ;;
    --out) out=$2; shift 2 ;;
    --fixes) fixes=$2; shift 2 ;;
    --meta) meta+=("$2"); shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
[ -n "$report" ] && [ -n "$tree" ] && [ -n "$out" ] || { echo "usage: make-layer.sh --report F --tree D --out D" >&2; exit 2; }
[ -f "$report" ] || { echo "no report: $report" >&2; exit 2; }
[ -d "$tree" ]   || { echo "no tree: $tree" >&2; exit 2; }

rm -rf "$out"; mkdir -p "$out"
printf 'repo\tpath\tstatus\n' > "$out/layer-manifest.tsv"

copied=0; skipped=0; missing=0; conflicts=0
while IFS=$'\t' read -r repo path status _rest; do
  [ "$repo" = "repo" ] && continue
  case "$status" in
    SAME|A17_ONLY) skipped=$((skipped+1)); continue ;;
  esac
  case "$status" in
    *CONFLICT*) conflicts=$((conflicts+1)) ;;
  esac
  src="$tree/$repo/$path"
  if [ ! -f "$src" ]; then
    echo "MISSING from the materialised tree: $repo/$path ($status)" >&2
    missing=$((missing+1)); continue
  fi
  mkdir -p "$out/$repo/$(dirname "$path")"
  cp -f "$src" "$out/$repo/$path"
  printf '%s\t%s\t%s\n' "$repo" "$path" "$status" >> "$out/layer-manifest.tsv"
  copied=$((copied+1))
done < "$report"

if [ -n "$fixes" ] && [ -d "$fixes" ]; then
  n=0
  while IFS= read -r f; do
    rel=${f#"$fixes"/}
    mkdir -p "$out/$(dirname "$rel")"
    cp -f "$f" "$out/$rel"
    n=$((n+1))
  done < <(find "$fixes" -type f ! -name 'README*' ! -name '*.md' | sort)
  echo "fixes overlay: $n hand-reviewed files"
fi

{
  echo "generated: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "files: $copied"
  echo "skipped_same_or_a17_only: $skipped"
  echo "conflicts_at_generation: $conflicts"
  echo "missing: $missing"
  for m in "${meta[@]}"; do echo "$m"; done
} > "$out/layer-meta.txt"

# A published layer must never ship merge markers.
if grep -rlE '^(<<<<<<< |>>>>>>> )' "$out" >/dev/null 2>&1; then
  echo "::error::the layer contains merge conflict markers:" >&2
  grep -rlE '^(<<<<<<< |>>>>>>> )' "$out" >&2
  exit 1
fi
if [ "$missing" != 0 ]; then
  echo "::error::$missing resolved files are absent from the tree" >&2
  exit 1
fi

echo "layer: $copied files, $skipped skipped, $conflicts were conflicts, $missing missing"
cat "$out/layer-meta.txt"
