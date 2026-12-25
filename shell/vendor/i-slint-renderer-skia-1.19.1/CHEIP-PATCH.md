# CHEIP patch: frame_stats — p95/max/over-16.7 in the frame-rate overlay

## Why

The "Skia · N fps · cpu N ms" overlay prints 120-frame averages (render-thread
cpu ms and wall interval ms). An occasional dropped frame shows up in neither:
with a 21.9 ms cpu average on a 16.7 ms panel period, the spikes that cross
the budget are invisible until they are felt. This patch appends the tail of
the same window so the phone's own overlay shows p95, max and the count of
frames over budget — no root, no tracefs, no extra harness needed.

## What changes

File: `shell/vendor/i-slint-renderer-skia-1.19.1/renderer/frame_stats.rs`
(vendored copy of `i-slint-renderer-skia 1.19.1`, patched in place per the
vendoring recipe — see skill `cheip-shell-crate-vendoring`).

- Keeps per-frame cpu ms and wall-interval ms for the current 120-frame window
  in two fixed `[f64; 120]` arrays — no allocation, ~2 KiB per thread.
- When the window closes it sorts a copy and appends to the same
  `cheip-frames.txt` line:

  `skia frames: cpu 21.9 ms, interval 28.2 ms, cpu_p95 31.0 ms, ivl_p95 34.0 ms, max 48.0 ms, over16 23`

- The existing `cpu N ms, interval N ms` tokens keep their position, so the
  overlay parser in `shell/src/controller.rs` (splits on "cpu " and "interval ")
  is unchanged: `renderer`, fps and cpu read exactly as before.
- Percentile: nearest-rank, `round(n * p)`, 1-based — same convention as
  `tools/perf-frames.sh`.

## Cost

One extra `sort_unstable_by` of 120 f64s per 120 frames. On a Cortex-A53 that
is at worst ~1 ms once every 2 s, amortised well under 10 µs/frame. The fixed
arrays add ~2 KiB of thread-local state. No change to the draw path, no GPU
state touched.

## Drop back

Remove this patch: restore `frame_stats.rs` from the crates.io tarball pinned
by `shell/Cargo.lock` (`i-slint-renderer-skia 1.19.1`, checksum in
`Cargo.lock`) and delete this file. The tree is otherwise untouched — verify
with `diff -r --exclude=CHEIP-PATCH.md --exclude=Cargo.lock <tarball>
shell/vendor/i-slint-renderer-skia-1.19.1/`.

## Verification

No rust toolchain on this host; the patch ships unbuilt and says so.
CI gates: `shell.yml` (`--features screens`) on push to main; `shell-dev.yml`
(workflow_dispatch) builds `femtovg` — the skia feature is parked upstream
(no aarch64-musl rust-skia binaries), so this code path is compiled by CI
only after that lands. Reviewer: re-read the `Drop` logic against the
original 46-line file before merge; the `n == FRAME_WINDOW` reset and the
pause branch keep the averages identical to before this patch for every
window that completes normally.
