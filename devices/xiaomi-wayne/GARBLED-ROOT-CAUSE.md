# Garbled-text root cause (wayne, Xiaomi Mi 6X / Adreno 512)

## Root cause
The Adreno 512 2D blitter silently drops `CP_BLIT_0_OP(BLIT_OP_COPY)` at `fd5_blitter.c:324` and `:444`. Skia's glyph-atlas upload copies that path reach stale data → missing letters in Notes, Calculator, Settings. Fix: Mesa MR 45483 changes both emit sites to `BLIT_OP_SCALE`.

## Evidence chain (origin/main repo)
- `PROGRESS.md:3427` — glyph root cause narrowed to Mesa MR 45483 on 24 Dec.
- `SKIA-GLYPH-ROOTCAUSE.md` (origin/main) traces six upload steps → `fd5_blitter_blit` → `fd5_blitter.c` `CP_BLIT_0_OP(BLIT_OP_COPY)` → A512 silently drops copy → missing letters in atlas.
- `dbg-mesa/t_4b956134` commit 3d8ce59b (25 Dec) live phone verification: `eglinfo` Mesa 26.3.3, `a512-blit-probe.py` RESULT:PASS without noblit after `rc-service cheip-shell restart`.

## Installed vs running Mesa
Mesa 26.3.3-r100 **IS** the version loaded by the running shell (eglinfo shows Mesa 26.3.3 on phone after install; blit probe passes). Without a `cheip-shell` restart after install, old 26.3.2-r0 libs remain mapped → half-fixed.

## One next experiment
`python3 /tmp/a512-blit-probe.py` — expect RESULT:PASS, exit 0. If still FAIL, remaining bug is in the a5xx clear path (`fd_blitter_clear`) and the next step is the `FD_MESA_DEBUG=inorder,gmem` flag matrix.
