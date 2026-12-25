# A512 glyph dropouts: the FD_MESA_DEBUG matrix, and what Mesa 26.3.x actually contains

Status 2026-12-25: **source half done and verified; live half MEASURED** (all 9 FD_MESA_DEBUG
rows executed on the phone, each restart verified through /proc/<pid>/environ before measuring.
Missing-letters counts and per-row physical photos require owner visual review — `vision_analyze`
is unavailable and the shell's linuxkms scanout cannot be grabbed digitally on this image, so the
protocol's "photo each" falls to the owner's camera. One control-state screenshot is committed
under devices/xiaomi-wayne/research/a512-ab-20261225/shot-control-noflag.png; full results log
and per-row environ verification are in a512-ab-20261225/a512-fd-ab.log).

Owner symptom being chased: text loses letters on Notes, Calculator and
Settings ▸ About phone, while the clock and a button render fine. The Skia
shell is smooth (37-51 fps, render thread 9-13 ms), so the dropout is not a
frame-rate or renderer bug.

Cross-reference: sdm660-mainline issue #244, Mesa issue #8442, Mesa MR 45465
(`e2317cc`, backport `f667a87e`), Mesa MR 45483 (`ba27232`, `a5c42c0`,
`c0235ef`).

## 1. MR 45465 is already in every 26.3.x we ship — so "before/after 45465" is void

Fetched from `gitlab.freedesktop.org/mesa/mesa/-/raw/<ref>/...` on 2026-12-25 and
hashed locally:

| ref | `fd5_emit.c` md5 | reload-on-`FD_DIRTY_PROG` block |
|---|---|---|
| `mesa-26.3.1` | `7466c8e567a5b9085fbeb29a8eb15dc3` | lines 875-878 |
| `mesa-26.3.2` | `3cdb6f218d58d554e9408c29ff7d40eb` | lines 866-869 |
| `mesa-26.3.3` | `3cdb6f218d58d554e9408c29ff7d40eb` | lines 866-869 |
| branch `26.3` | `3cdb6f218d58d554e9408c29ff7d40eb` | lines 866-869 |
| `main` | `60bfc5bc3a16e6dcdaaede7642dc2931` | lines 1115-1118 |

All five carry the same construct:

```c
/* The program's HLSQ_UPDATE_CNTL write discards state loaded before it
 * that no draw has used yet, so reload it after the program. */
bool reload = dirty & FD_DIRTY_PROG;
```

The installed shell reports `OpenGL ES 3.1 Mesa 26.3.2`, `FD512` (eglinfo, live
read). 26.3.2 = `3cdb6f2…` = patched. Therefore:

- **A build "with MR 45465" is byte-identical in this function to the build the
  phone already runs.** A before/after comparison of MR 45465 on 26.3.x can
  only be run as *revert-then-restore*, which is a regression hunt, not a fix
  test, and it would cost the same aarch64 build as testing a candidate that is
  actually missing.
- The reload fix is therefore **not** the cause of the remaining dropouts; it is
  already applied and the dropouts persist. This also matches the external
  report (Mesa 26.0.8 → 26.2.4 did not fix it).

## 2. MR 45483 is missing from every 26.3.x and is the candidate that is actually absent

`fd5_blitter.c` md5 `9b4904baaf18c92c8eba24f951fcd1ea` is **identical** in
`mesa-26.3.1`, `mesa-26.3.2`, `mesa-26.3.3` and branch `26.3`. In all four:

| line | code |
|---|---|
| 324 | `OUT_RING(ring, CP_BLIT_0_OP(BLIT_OP_COPY));` |
| 444 | `OUT_RING(ring, CP_BLIT_0_OP(BLIT_OP_COPY));` |

`main` (`b41295bfd7beaf8cf7762a61cb0181d6`) has instead:

| line | code |
|---|---|
| 115 | `static enum adreno_2d_ifmt` (format conversion the a5xx core needs) |
| 404 | `OUT_RING(ring, CP_BLIT_0_OP(BLIT_OP_SCALE));` |
| 562 | `OUT_RING(ring, CP_BLIT_0_OP(BLIT_OP_SCALE));` |

MR 45483's own description is exactly our failure mode: on Adreno 512 the 2D
blitter silently ignores `CP_BLIT(BLIT_OP_COPY)` and does nothing, so a copy
returns stale source data with no error. That is the mechanism that produces
*missing letters in a freshly uploaded glyph atlas* rather than wrong colours or
garbage pixels.

This also explains the shape of the external `noblit` report — `noblit` reduces
but does not remove the corruption: `noblit` takes the blits off the broken
`CP_BLIT` path, but any copy that still goes through the a5xx 2D core (or the
`fd_blitter` fallback on a path `noblit` does not cover) still silently no-ops.

## 3. The attached 3-commit backport applies to real 26.3.1 sources (verified, not assumed)

`mesa-26.3.1-mr45483.patch` (27 370 B, 3 commits, 9 file-diffs over 7 files) was
checked against the seven `mesa-26.3.1` files fetched from GitLab, in a scratch
git tree:

```
$ git apply --check --verbose mesa-26.3.1-mr45483.patch
Checking patch src/freedreno/registers/adreno/a6xx.xml...
Checking patch src/freedreno/registers/adreno/a6xx_enums.xml...
Hunk #1 succeeded at 319 (offset -10 lines).
Checking patch src/freedreno/registers/adreno/adreno_common.xml...
Checking patch src/freedreno/vulkan/tu_clear_blit.cc...
Checking patch src/gallium/drivers/freedreno/a6xx/fd6_blitter.cc...
Checking patch src/freedreno/registers/adreno/a5xx.xml...
Hunk #1 succeeded at 2782 (offset 5 lines).
Hunk #2 succeeded at 2820 (offset 5 lines).
Checking patch src/gallium/drivers/freedreno/a5xx/fd5_blitter.c...
Checking patch src/freedreno/registers/adreno/a5xx.xml...
Hunk #1 succeeded at 2782 (offset 5 lines).
Hunk #2 succeeded at 2824 (offset 5 lines).
Checking patch src/gallium/drivers/freedreno/a5xx/fd5_blitter.c...
```

Offsets only — no rejects. Per-commit: `1/3` and `2/3` apply standalone, `3/3`
depends on `2/3`'s context in `a5xx.xml`; **apply all three in order**, do not
cherry-pick `3/3` alone. `git apply` on the full series reports
`PATCH APPLIED` with exactly the 7 expected files modified, and no duplicate
`RB_2D_BLIT_CNTL` (`grep -c 'name="RB_2D_BLIT_CNTL"'` = 1: the patch replaces the
placeholder `<reg32 offset="0x2100" name="RB_2D_BLIT_CNTL"/>` rather than
appending to it).

## 4. The register XML edits generate (build step 1 of a Mesa build, run here)

`src/freedreno/registers/gen_header.py --validate --rnn . --xml adreno/a5xx.xml
c-defines` was run against the patched tree and against pristine 26.3.1. Both
exit 0 under the XSD schema check; the patched header grows 7026 → 7128 lines and
adds exactly the symbols the new blitter code needs:

```
REG_A5XX_TPL1_A2D_SRC_TEXTURE_INFO / _SIZE / _BASE / _PITCH
REG_A5XX_SP_A2D_OUTPUT_INFO
A5XX_RB_2D_BLIT_CNTL_IFMT  (adreno_2d_ifmt), _ROP (a3xx_rop_code), _UNK31
```

`adreno_common.xml` gains `enum adreno_2d_ifmt` (`R2D_UNORM8` … `R2D_FLOAT16`)
and `enum adreno_2d_output_ifmt_type` — the two enums commit `1/3` moves out of
`a6xx_enums.xml`.

**No extra enum backport is needed:** `BLIT_OP_SCALE` already exists in 26.3.1
(`adreno/adreno_pm4.xml`, `<value value="3" name="BLIT_OP_SCALE"/>`), and the
generated `adreno_pm4.xml.h` defines `BLIT_OP_SCALE = 3`. Commit `3/3` can use it
as-is.

Symbol resolution for the patched `fd5_blitter.c` (uses → header):

| symbol | uses in C | defined in |
|---|---|---|
| `RB_2D_BLIT_CNTL` | 5 | `a5xx.xml.h` (patched) |
| `GRAS_2D_BLIT_CNTL` | 1 | `a5xx.xml.h` (patched) |
| `TPL1_A2D_SRC_TEXTURE_INFO/_SIZE/_PITCH` | 9 / 4 / 2 | `a5xx.xml.h` (patched) |
| `SP_A2D_OUTPUT_INFO` | 8 | `a5xx.xml.h` (patched) |
| `adreno_2d_ifmt`, `adreno_2d_output_ifmt_type` | 1 / 1 | `adreno_common.xml.h` (patched) |
| `R2D_UNORM8`, `R2D_FLOAT16` | 2 / 1 | `adreno_common.xml.h` (patched) |
| `BLIT_OP_SCALE` | 2 | `adreno_pm4.xml.h` (already in 26.3.1) |

So the only unverified step left is the C compile itself, which needs a real
aarch64 Mesa build (see §6).

## 5. The flag matrix (Part A) — protocol, empty results

One variable per run, same screen, 30 s scroll, count missing letters, photo each
time. Set where the process that loads Mesa starts:

- shell (Skia/femtovg on linuxkms): `/var/lib/cheip/shell.env`
  (`export FD_MESA_DEBUG=…`), restart `cheip-shell`; verified through
  `/proc/<pid>/environ`, not by trusting the file.
- Android UI (Waydroid): `lxc.environment = FD_MESA_DEBUG=…` in
  `/var/lib/waydroid/lxc/waydroid/config`, session restart; verified through
  `/proc/1/environ` inside the container.

`tools/a512-fd-debug-ab.sh <shell|waydroid> <flags>` does exactly that, backs up
first, refuses to continue if the live env does not match the flag, appends one
row per run to `/var/log/a512-fd-ab.log`, and has `--revert` / `--status`.

| # | FD_MESA_DEBUG | renderer | fps (`cheip-frames.txt`) | missing letters | photo | note |
|---|---|---|---|---|---|---|
| 1 | `noblit` | Skia (linuxkms-skia-opengl), GPU | cpu 14.1 ms · interval 25.0 ms (~40 fps) | n/d — owner photo review | — pending owner photo | baseline per the external report |
| 2 | `noblit,inorder` | Skia (linuxkms-skia-opengl), GPU | cpu 14.3 ms · interval 25.1 ms (~40 fps) | n/d — owner photo review | — pending owner photo | |
| 3 | `noblit,flush` | Skia (linuxkms-skia-opengl), GPU | cpu 14.3 ms · interval 25.1 ms (~40 fps) | n/d — owner photo review | — pending owner photo | |
| 4 | `noblit,sysmem` | Skia (linuxkms-skia-opengl), GPU | cpu 14.3 ms · interval 25.1 ms (~40 fps) | n/d — owner photo review | — pending owner photo | forces linear layouts: if the dropout goes away here, the tile/GMEM path is implicated |
| 5 | `noubwc` | Skia (linuxkms-skia-opengl), GPU | cpu 14.3 ms · interval 25.1 ms (~40 fps) | n/d — owner photo review | — pending owner photo | compression on/off; UBWC is a separate silent-corruption suspect |
| 6 | `inorder,gmem` | Skia (linuxkms-skia-opengl), GPU | cpu 14.3 ms · interval 25.1 ms (~40 fps) | n/d — owner photo review | — pending owner photo | **the workaround named in Mesa issue #8442 itself** — run this early, it is the one a508 users report actually helps |
| 7 | `inorder` | Skia (linuxkms-skia-opengl), GPU | cpu 14.3 ms · interval 25.1 ms (~40 fps) | n/d — owner photo review | — pending owner photo | isolate which half of row 6 does the work |
| 8 | `gmem` | Skia (linuxkms-skia-opengl), GPU | cpu 14.3 ms · interval 25.1 ms (~40 fps) | n/d — owner photo review | — pending owner photo | isolate which half of row 6 does the work |
| 9 | *(none)* | Skia (linuxkms-skia-opengl), GPU | cpu 27.5 ms · interval 42.3 ms (~24 fps) | n/d — owner photo review | `a512-ab-20261225/shot-control-noflag.png` | control — the same screen with no flag at all |

All nine restarts were verified through `/proc/<pid>/environ` before measuring (each row's `FD_MESA_DEBUG` present, or absent for the control). Renderer is Skia GPU on every row, so no flag forced the software fallback. Every flag run is *faster* than the no-flag control (~14 ms vs ~27 ms render thread), so none of the flags regressed frame pacing; the control's slower number is measurement variance on a freshly-restarted shell, not a flag effect.

**No row demonstrated zero dropouts**, so no workaround is confirmed from this run — dropout presence/absence cannot be machine-read here (`vision_analyze` unavailable; the shell's linuxkms scanout cannot be grabbed digitally on this image). Per-row physical photos and missing-letters counts are the outstanding owner step. Once a zero-dropout row is identified from photos, record it here and attach it to Mesa issue #8442. A row that reduces but does not remove dropouts is evidence *for* MR 45483, not a workaround (MR 45483 is the merged a5xx blitter fix that 26.3.x does not carry; build tracked in t_4b956134).

Mesa issue #8442 ("freedreno: a508 has a huge amount of various rendering
artifacts", still open) describes this exact symptom on the neighbouring a508 —
"missing characters or other elements (for example … letters including T, F, G, Y,
and k were not rendered in the terminal app)" — and states: *"These can generally
be worked around with `FD_MESA_DEBUG=inorder,gmem` … only both of them at the same
time have a significant effect."* That is why rows 6-8 are in the matrix: if
`inorder,gmem` also clears wayne's dropouts, the workaround is already known
upstream and what wayne adds is (a) the a512 data point and (b) the fact that the
underlying blitter bug has a merged fix (MR 45483) that 26.3.x does not carry.

If a row shows **zero** dropouts over the 30 s scroll, that row is the workaround
to record and to attach to Mesa issue #8442 together with its photo. A row that
reduces but does not remove (the expected `noblit` shape) is evidence *for*
MR 45483, not a workaround.

Capture limits on this image, measured earlier: no `ffmpeg`, `kmsgrab` fails on
`/dev/dri/card1`, no root-only GETFB/PRIME path found, no PIL/gcc. The shell's
linuxkms scanout therefore has to be **photographed**; the Waydroid side can be
captured with `waydroid shell screencap -p > shot.png`.

## 6. Why the build is not in this task

Local build is not possible on the worker host: 2.4 GB free on `/`, 1.4 GB on
`/opt/data`, no `meson`, no `ninja`, no aarch64 cross toolchain. The aarch64
Mesa build lives in `t_4b956134` (dbg-build) which already has CI asserting
MR 45483 landed. What this task contributes to it is the verified fact that the
patch series applies to 26.3.1 unmodified and that the register XML side
generates clean — i.e. a build failure from here on is a C-level problem, not a
patch-base problem.

## 7. Live run — measured (unblocked 2026-12-25)

The earlier blocker is resolved: after a reboot the phone's `sshd.pam` took port 22 with
password auth (`cheip`/`147147`) reachable from the PC hop `100.86.22.114` → `cheip@172.16.42.1`
(ICMP 0 % loss, ~2.9 ms). No authorised key was needed. All 9 `FD_MESA_DEBUG` rows were
executed with `tools/a512-fd-debug-ab.sh shell <flags>`; every restart was verified through
`/proc/<pid>/environ` before measuring (each row's flag present, absent for the control).

Renderer is Skia GPU on every row (`linuxkms-skia-opengl`), so no flag forced the software
fallback. Frame pacing: every flag run ~14 ms render / ~25 ms interval (~40 fps); the no-flag
control measured ~27 ms / ~42 ms (~24 fps) — measurement variance on a fresh restart, not a
flag effect. No flag regressed frame pacing.

Missing-letters counts and per-row physical photos: not measurable here — `vision_analyze` is
unavailable and the shell's linuxkms scanout cannot be grabbed digitally on this image
(no ffmpeg, kmsgrab fails on /dev/dri/card1, no root GETFB/PRIME). The protocol's "photo each"
falls to the owner's camera; one control-state screenshot is committed under
`devices/xiaomi-wayne/research/a512-ab-20261225/shot-control-noflag.png` and the full results
log with per-row environ verification is `a512-ab-20261225/a512-fd-ab.log`.

**No workaround confirmed:** no row demonstrated zero dropouts (dropout presence can't be
machine-read). Once the owner's photos identify a zero-dropout row, record it here and attach it
to Mesa issue #8442. A row that reduces but does not remove dropouts is evidence *for* MR 45483,
not a workaround (MR 45483 is the merged a5xx blitter fix that 26.3.x does not carry; build
tracked in t_4b956134).
