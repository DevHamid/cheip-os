# Garbled text on wayne: single-variable experiment matrix (t_8eb5e841)

Status 2026-12-27: **matrix + runner prepared offline; nothing in the result table
was run.** The PC hop was unreachable from this box for the whole session
(`wayne-connect.sh status` -> `PC hop : DOWN (100.86.22.114)`, exit 124 after 20 s).
Do not read any row below as a measurement; the two prior-device facts in §5 are
quoted from `PROGRESS.md` and keep their original dates.

## 1. What the card's six runs can and cannot decide

The card's premise (the defect is backend-independent, so test the shared text
stack) is already falsified on the device and in the audit
(`attachments/t_b15dfdec/AUDIT-renderer-independent-glyph-garble.md` §2): the CPU
renderer runs the same shaping, the same `SLINT_SCALE_FACTOR=3`, the same
embedded fonts and draws text correctly, so parley/shaping/scale/fonts cannot be
the shared cause. Three mechanisms are still open, and the runs below separate
them, but note which column decides:

| mechanism | where | what garble looks like | which run moves it |
|---|---|---|---|
| **P (present/scanout)**: Skia GL on GBM, `page_flip(..., None)` with no in-fence; panel scans a frame the GPU is still writing | `shell/vendor/i-slint-backend-linuxkms-1.19.1/drmoutput.rs`, Skia `opengl_surface.rs` | tiny broken rows, **panel photo garbled while `take_snapshot()` is clean**; survives a reboot and is worst while text moves | none of 1-6; control **R-C** toggles the fence wait that now sits in `origin/main` (`opengl_surface.rs:155-190`, `CHEIP_SKIA_NO_GLFINISH=1` skips it) |
| **A (atlas upload)**: Adreno 512 2D blitter drops `CP_BLIT(BLIT_OP_COPY)`, Skia's glyph-atlas staging upload never lands | Mesa `fd5_blitter.c`; fixed by MR 45483 in `pmaports/mesa` `26.3.x-r100` (`research/SKIA-GLYPH-ROOTCAUSE.md`) | fragmented strokes, "rotated" labels, garbled **in the screenshot too** | SF changes the glyph size/atlas packing (runs 1-3); `FD_MESA_DEBUG=noblit` (R-D) is the same test from the driver side; only on Skia |
| **F (femtovg atlas)**: stock femtovg 0.28.0 atlas is process-lifetime, append-only; a glyph that failed placement is cached as `None` forever | crates.io femtovg 0.28.0; cap+reset tested 2026-12-20 and still dropped letters | missing letters that **grow over uptime** (fresh process clean) | run 5 (femtovg, stock) vs run 6 (LRU build) |

The first output of every run is therefore two booleans: **shell screenshot
clean?** and **panel photo clean?** — screenshot garbled means A/F; screenshot
clean + panel garbled means P, and no scale/font value will change it.

## 2. Facts the matrix is built on (checked in this tree, offline)

1. **"unset" and "=3" are the same run on wayne.** `cheip-session` derives the
   factor from the DSI mode width: `SLINT_SCALE_FACTOR=$(awk "%.4f", w/360)`
   (`system/cheip-session:127-136`) -> `3.0000` at 1080 px. So run 2 (SF=3,
   explicit) is a **control that must match run 0 pixel for pixel**; the only
   informative values are 2 (540x1080 logical) and a fractional one.
2. **The display-size preference rewrites the factor before the window
   exists.** `display_size_env()` (`shell/src/controller.rs:3021-3027`) sets
   `SLINT_SCALE_FACTOR = base * [0.875, 1.0, 1.08][i]` when
   `~/.config/cheip/display-size` is not 1 — i.e. **2.625 or 3.24** on a 3.0
   base. A stale display-size file is a confound for every scale run: the
   runner backs the file up and forces it to 1 (and logs the old value).
3. **`SLINT_DEFAULT_FONT` cannot change the face of Settings/Store text.**
   It is a real Slint 1.19 variable (a path to one `.ttf`; it becomes the
   default font and the generic sans-serif/system-ui families), but every
   label in the shell names its family explicitly: `Theme.body` =
   "Google Sans Flex", `Theme.display` = "Google Sans Rounded"
   (`shell/ui/theme.slint:59-60`; 683 `font-family: Theme.*` uses) and the
   root window sets `default-font-family: "Google Sans Flex"`
   (`shell/ui/main.slint:128`). The variable can only add a **fallback** face.
4. **That fallback has a concrete target.** A cmap read of all seven
   `shell/fonts/*.ttf` (309 codepoints each) shows five codepoints used by the
   UI are absent from every embedded face: `→` U+2192, `⌫` U+232B, `⏰` U+23F0,
   `●` U+25CF, `♪` U+266A. Three are drawn as `Text`:
   `●` camera rec dot (`shell/ui/apps.slint:757`), `⌫` Calculator delete key
   (`shell/ui/calculator.slint:67`), `⏰` next-alarm line
   (`shell/ui/detox.slint:500`). `packaging/cheip-shell/APKBUILD` installs no
   font package, so on the image these have **no fallback face at all** unless
   one is staged. Run 4's observable is therefore those three glyphs (blank
   today vs correct after staging a `.ttf` that has them), not Settings/Store
   legibility.
5. **The vendored femtovg atlas patch is not on main.** `shell/vendor/` on
   `origin/main` has only `i-slint-backend-linuxkms`, `i-slint-renderer-skia`,
   `smithay`; `shell/Cargo.toml` patches only those three. The LRU work is
   unmerged on `ui-femtovg-atlas` (`9ae785e8`). Candidate branch
   `orch/t_8eb5e841-femtovg-atlas-lru` re-lands that crate on current
   `origin/main` so run 6 can be built without touching the old branch.
6. On a shell built from `origin/main` the fence wait is **on**; run R-C
   (`CHEIP_SKIA_NO_GLFINISH=1`) is the no-wait control. On an older binary the
   variable is inert — the runner records the binary md5 so the two cannot be
   confused.

## 3. The runs (one variable each; everything else at baseline)

Runner: `devices/xiaomi-wayne/tools/glyph-variable-ab.sh` (on the phone, root).
It backs up and rewrites only the one variable in `/var/lib/cheip/shell.env`,
restarts `cheip-shell`, proves the value through `/proc/<pid>/environ`, and
appends one row to `/var/log/glyph-matrix.log`.

| run | variable | exact command | what a change would mean |
|---|---|---|---|
| **0** | baseline (nothing set) | `glyph-variable-ab.sh clear` | reference: SF computed 3.0000, display-size 1, does the screenshot garble? does the panel? |
| **1** | `SLINT_SCALE_FACTOR=2` | `glyph-variable-ab.sh scale 2` | A: different glyph pixel sizes / atlas packing; if garble follows the size, atlas/upload path |
| **2** | `SLINT_SCALE_FACTOR=3` (explicit) | `glyph-variable-ab.sh scale 3` | control: must equal run 0. Any difference = the env plumbing or the display-size file, not the glyphs |
| **3** | `SLINT_SCALE_FACTOR=2.625` (fractional) | `glyph-variable-ab.sh scale 2.625` | the display-size "small" factor; exercises femtovg's 0.1 px size key + 21 subpixel buckets (audit H3/H4) |
| **4** | `SLINT_DEFAULT_FONT=<one .ttf>` | stage a font with `⌫ ⏰ ●` (e.g. DejaVuSans.ttf) to `/tmp/glyph-font.ttf`, then `glyph-variable-ab.sh font /tmp/glyph-font.ttf` | fallback face: do `⌫` (Calculator), `⏰` (clock alarm line), `●` (camera rec) appear? Settings/Store text is expected unchanged (§2.3) |
| **5** | renderer = femtovg, stock crate | `glyph-variable-ab.sh renderer femtovg` | F: fresh process should be clean, dropouts grow over uptime; text shapes identical to Skia |
| **6** | femtovg + LRU atlas build | needs CI shell build from `orch/t_8eb5e841-femtovg-atlas-lru` staged as `/var/lib/cheip/cheip-shell.new.md5` then `glyph-variable-ab.sh binary <path>` + `renderer femtovg` | F fix: dropouts bounded over the same uptime as run 5 |
| **R-A** | Mesa version | `glyph-variable-ab.sh --status` reports `apk info -v 'mesa*'` | A: `26.3.2-r0` = the buggy blitter, `26.3.x-r100` = MR 45483 |
| **R-B** | `FD_MESA_DEBUG=noblit` | `tools/a512-fd-debug-ab.sh shell noblit` (separate existing matrix) | A: noblit routes around the dropped copy; must be run on `26.3.2-r0` to mean anything |
| **R-C** | fence wait off | `glyph-variable-ab.sh nowait 1` | P: on `origin/main`, panel garble must return while the screenshot stays clean; if it is identical, the fence wait is not what fixed/changed it |
| **R-D** | screenshot vs photo, same frame | after each run: `ls -t ~/Pictures/Screenshots/Screenshot_*.png | head -1` and a photo of the panel on the same page | the discriminator between P and A/F |

## 4. Result table (to be filled on the phone; empty on purpose)

| run | date UTC | shell md5 | mesa pkg | live env (SF / font / renderer / nowait) | display-size | screenshot | panel photo | strings affected | verdict |
|---|---|---|---|---|---|---|---|---|---|
| 0 | | | | | | | | | |
| 1 | | | | | | | | | |
| 2 | | | | | | | | | |
| 3 | | | | | | | | | |
| 4 | | | | | | | | | |
| 5 | | | | | | | | | |
| 6 | | | | | | | | | |
| R-B | | | | | | | | | |
| R-C | | | | | | | | | |

## 5. Prior on-device observations that constrain the table (from PROGRESS.md, not re-run)

- **2026-12-20** vendored femtovg cap+reset installed (md5 6d4eb35a): glyphs still
  dropped (`Ac e ibil t`), so the cap alone is not the fix — run 5 is the right
  femtovg baseline, run 6 the policy change.
- **2026-12-24** Skia, Mesa 26.3.2-r0: Notes / Calculator / About phone garbled
  in the *screenshots* (fragmented strokes, rotated keypad labels) with the
  overlay at 37-51 fps — the shape of A.
- **2026-12-25** owner: after a clean reboot the garble is "really tiny" but
  present while a shell `take_snapshot()` screenshot is clean; `modetest -M msm
  -p` shows no `IN_FENCE_FD` on any plane — the shape of P. The image now also
  ships Mesa 26.3.3-r100 and `origin/main` carries the 50 ms fence wait, so the
  next observation is the first one that has **both** fixes in it.

## 6. Run order

1. **0** -> screenshot + photo. Clean photo ends the matrix: P is fixed, nothing
   below is needed.
2. Photo garbled, screenshot clean -> **R-C** (nowait 1) to confirm P is the
   live mechanism; 1-6 cannot move it.
3. Screenshot garbled -> check R-A; if mesa is `r100` or newer, run **1, 2, 3**
   (scale) then **4** (fallback glyphs), then **R-B** on an `r0` shell to
   confirm A on the driver side.
4. Only if dropouts appear over uptime on Skia -> **5** then **6**.
