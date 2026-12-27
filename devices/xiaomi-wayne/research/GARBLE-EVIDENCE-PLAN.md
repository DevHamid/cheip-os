# Garbled-page image evidence — plan for card `t_96e7c6a7`

**Board:** `linux-wayne-mainline` · **Card:** `t_96e7c6a7` ("Capture framebuffer/
screenshot evidence of the garbled pages") · **Parent:** `t_aeb81065` ·
**Status:** offline plan, **not executed** — no handset was attached to the
bridge PC in this session. The tool below is written and dry-run offline; the
frames are produced by the runbook in §4 when the phone is up.

The card asks for image evidence, not a description. This plan produces three
kinds of frame for the same page, because on this device only one of them is
what the panel actually scanned out:

| frame | what it is | role |
|---|---|---|
| `<label>-kmsgrab.png` | DRM scanout via `ffmpeg -f kmsgrab` | **primary evidence** |
| `<label>-shell.png` | the shell's own `take_snapshot()` re-render | control (render vs scanout) |
| `<label>-fb0.png` | `/dev/fb0` fbdev emulation | negative control, **not the UI** |

---

## 1. Why `/dev/fb0` cannot be the evidence (source-audited)

The card's step 1 suggests `cat /dev/fb0 > /tmp/fb0.raw`. On this port that
dump is a trap, and the plan keeps it only as a documented control:

- `fb0` is a 1080x2160 XRGB8888 emulation inside a 1080x**4320** virtual buffer,
  `stride` 4352 (two pages; `virtual_size` 1080,4320). The geometry is real but
  the content is not reliable: on the GPU path most of it is stale (content in
  one corner, black elsewhere), and after a software-backend restart the whole
  dump read black while the panel showed a full UI
  (`wayne-live-debug` → `references/live-ui-capture.md`, "Cautions").
- `take_screenshot()` is **not** a scanout grab either: it calls
  `ui.window().take_snapshot()` (`shell/src/controller.rs:788-850`), i.e. the
  renderer draws the window again offscreen. It is a valid control for "is the
  render clean?" — not for "what is on the panel".
- The only path on this phone that reads the actual scanout is `kmsgrab`; it was
  proven on the device on 2026-12-22 (dbg-ui, board `linux-wayne-mainline`,
  comment on `t_aeb81065`: `ffmpeg -f kmsgrab -device /dev/dri/card1 …` works,
  ffmpeg 9.1, `CONFIG_BPF_SYSCALL=y`; the first frame is black while the panel
  is DPMS-off).

So the card's "framebuffer" requirement is met by the DRM scanout. The fb0 dump
is still captured, with its exact geometry written down, so the record shows why
it was not used as evidence.

## 2. What is already known about the defect (so the frames are read correctly)

- Owner sees garbled glyphs on the shell's own Slint pages (Settings, Store),
  with `Using Skia OpenGL renderer` + `backend linuxkms-skia-opengl, renderer
  GPU` (`GFX-TRIAGE.md`; `PROGRESS.md:2979-2993`).
- Root cause identified 2026-12-26 as the Adreno 512 2D blitter dropping
  `CP_BLIT(BLIT_OP_COPY)`; the fix (Mesa MR 45483) ships as mesa 26.3.x-r100
  (`research/SKIA-GLYPH-ROOTCAUSE.md`). **The fix is not re-verified on the
  panel** — this card is exactly that missing visual proof, so the frames must
  be read against the current build, not against the 2026-12-24 photos.
- Do not merge the two faults: `linuxkms-software` shows correct text but tears
  while scrolling (`swdisplay/dumbbuffer.rs` present path). A garble frame and a
  tearing frame are different findings.

## 3. The tool

`devices/xiaomi-wayne/tools/capture-garble-evidence.sh` (runs on the phone as
root; writes only under `/tmp`) and its converter
`devices/xiaomi-wayne/tools/fb0_to_png.py` (stdlib only).

```
capture-garble-evidence.sh init
capture-garble-evidence.sh grab <label> [navigation note]
capture-garble-evidence.sh scale 2|3|off
capture-garble-evidence.sh stats
```

`grab` refuses to capture with the panel off (`fb0/blank != 0` or
`bl_power != 0`) — a black frame is not evidence — and refuses a kmsgrab that
failed or came out black (`YAVG < 3`). Every frame appends a README block with
the exact command, the PNG geometry from `ffprobe`, the fb0 geometry, the
renderer lines of the running process and its live `SLINT_SCALE_FACTOR`.

`scale` edits `/var/lib/cheip/shell.env` (backup
`shell.env.bak-t_96e7c6a7`), touches `gpu-ui-planned` so the restart is not
counted as a crash, restarts the shell, and `scale off` restores the backup.
`SLINT_SCALE_FACTOR` in `shell.env` is used verbatim: `system/cheip-session:111`
only computes 1080/360 when the variable is unset, and
`controller::display_size_env()` (`shell/src/controller.rs:3021-3028`) only
rewrites it when `~/.config/cheip/display-size` is not the default `1`.

## 4. Runbook — exact commands

From the cheip-os checkout on the dev box. `$S` is the sanctioned access path
(`AGENTS.md`); it gates serial `884402d` + product `wayne` and the 7.x kernel.

```sh
S=/opt/data/skills/infrastructure/wayne-live-debug/scripts/wayne-connect.sh

# 0. hop and identity — a timeout on `status` after its lines is a known
#    two-hop quirk; judge from `ssh 'uname -r'` (must be 7.x) instead.
$S status
$S ssh 'uname -r; uname -v; cat /proc/uptime'

# 1. stage both tools (base64 survives every quoting layer of the two hops)
B64S=$(base64 -w0 devices/xiaomi-wayne/tools/capture-garble-evidence.sh)
B64P=$(base64 -w0 devices/xiaomi-wayne/tools/fb0_to_png.py)
$S ssh "mkdir -p /tmp/cheip-tools; echo $B64S | base64 -d > /tmp/cheip-tools/capture-garble-evidence.sh; echo $B64P | base64 -d > /tmp/cheip-tools/fb0_to_png.py; chmod 755 /tmp/cheip-tools/capture-garble-evidence.sh /tmp/cheip-tools/fb0_to_png.py; ls -l /tmp/cheip-tools"

# 2. environment record (renderer, scale, panel, DRM mode + plane formats)
$S ssh 'sh /tmp/cheip-tools/capture-garble-evidence.sh init'

# 3. the three frames. Navigate first, then run the grab:
#    known-good = home screen; settings = Settings list (gear in quick
#    settings at panel 984,156, shell/ui/screens.slint:2331); store = Store.
$S ssh 'sh /tmp/cheip-tools/capture-garble-evidence.sh grab known-good "home screen, same session"'
$S ssh 'sh /tmp/cheip-tools/capture-garble-evidence.sh grab settings "Settings list, gear at 984,156"'
$S ssh 'sh /tmp/cheip-tools/capture-garble-evidence.sh grab store "Store page, tapped by hand"'

# 4. SLINT_SCALE_FACTOR A/B on the same page (card step 4). Each `scale`
#    restarts the shell to the lock screen: unlock and reopen the page before
#    the matching `grab`. `scale off` restores shell.env byte for byte.
$S ssh 'sh /tmp/cheip-tools/capture-garble-evidence.sh scale 2'
$S ssh 'sh /tmp/cheip-tools/capture-garble-evidence.sh grab settings-scale2 "Settings, SLINT_SCALE_FACTOR=2"'
$S ssh 'sh /tmp/cheip-tools/capture-garble-evidence.sh scale off'
$S ssh 'sh /tmp/cheip-tools/capture-garble-evidence.sh grab settings-scale3 "Settings, back to the session 3.0"'

# 5. the table (label, png, bytes, dims, YAVG, fb0 mean, screenshot)
$S ssh 'sh /tmp/cheip-tools/capture-garble-evidence.sh stats'

# 6. pull only the small artifacts (raws stay on the phone; ~1 MB total)
$S ssh 'cd /tmp/cheip-garble-evidence && tar -czf - *.png README.md frames.tsv' > /tmp/garble-evidence.tgz
gzip -t /tmp/garble-evidence.tgz && tar -xzf /tmp/garble-evidence.tgz -C /tmp
md5sum /tmp/garble-evidence.tgz

# 7. downscale on the dev box, never over the two-hop link
for f in /tmp/cheip-garble-evidence/*-kmsgrab.png; do
  ffmpeg -v error -y -i "$f" -vf scale=540:-1 -q:v 4 "${f%.png}.jpg"
done
```

If touch injection is not wanted, skip `scale` and let the owner navigate and
press Power+Volume-Down; `grab` records whichever screenshot is fresh, and the
README says how the frame was reached.

## 5. Pass criteria

Machine-checkable on the pulled directory, plus two reads that need eyes:

| # | criterion |
|---|---|
| P1 | `init` and at least one `grab` exit 0 on the current boot; `ffmpeg -f kmsgrab` succeeded (no fallback to a photo). |
| P2 | Frames exist for `known-good`, `settings`, `store` (and both scale labels if §4.4 ran): each `*-kmsgrab.png` is a valid PNG, **1080x2160, pix_fmt rgb24**, ≥ 8 KB, `3 ≤ YAVG ≤ 250` (not black, not blank white). |
| P3 | `README.md` names, per frame, the exact ffmpeg command, the PNG geometry, the fb0 geometry (`virtual_size`, `stride`, `bpp`), the renderer line containing `backend linuxkms-skia-opengl, renderer GPU`, and the live `SLINT_SCALE_FACTOR` read from `/proc/<pid>/environ`. |
| P4 | Each frame has its `*-fb0.png` and a recorded fb0 line; the README marks it "not the UI". The fb0 frame differs from the kmsgrab frame (mean difference ≥ 10 grey levels, or fb0 `nonzero_rows` < 50 % of the height) — that difference is the proof fb0 is stale, not a second copy of the evidence. |
| P5 | For at least one garbled page, a `*-shell.png` from the same minute exists, so render vs scanout can be compared (clean render + garbled scanout localises the fault to the present path; both garbled points at the renderer/atlas). |
| P6 | On a 1:1 crop of the `settings` and `store` kmsgrab frames, **at least 3 words are corrupted** against the intended strings from `shell/ui/settings.slint` / `shell/ui/store.slint`, and the same crop of `known-good` has none. Two independent reads (human or two VL models, intended text never from the model) must agree; a single model's guess is not a pass. |
| P7 | If the scale A/B ran: `settings-scale2` and `settings-scale3` both exist, their README rows show `SLINT_SCALE_FACTOR=2` vs `3.000` from the live process, and after `scale off` `md5sum /var/lib/cheip/shell.env` equals the backup's. |
| P8 | The tarball md5 matches on both ends, every PNG opens, and no frame is all-black. |

**Fail, not pass:** kmsgrab unavailable (no `ffmpeg`, BPF denied, no
`/dev/dri/card*`), panel that cannot be kept awake, or a grab that only produced
the fb0/photo path. In those cases the card is **blocked with the exact stderr**
(`<label>-kmsgrab.png.err`), because a photo or an fb0 dump cannot support the
sentence "this is what the panel scanned out".

## 6. Offline verification already done

- `sh -n` clean; the script was exercised against a fake sysfs/DRM tree
  (`ROOT=` test hook) for `init`, `grab`, `stats`, `scale 2` / `scale off`
  (shell.env restored byte-identical) and the panel-off gate (exit 3).
- `fb0_to_png.py` converts a synthetic 1080x2160 BGRX buffer in ~0.4 s,
  produces a valid RGB PNG (checked with PIL), rejects 24 bpp and a short
  read; `ffprobe`/`signalstats` read the result back as `1080,2160,rgb24`.
- Not verifiable offline: that `kmsgrab` still works on the current boot (it
  depends on the running kernel's BPF settings), and the panel's current mode.
  `init` records both before any claim is made.

## 7. Sources

- `devices/xiaomi-wayne/GFX-TRIAGE.md` (renderer, owner report, glyph status).
- `devices/xiaomi-wayne/research/SKIA-GLYPH-ROOTCAUSE.md` (root cause, the
  unverified-on-panel gap this card fills).
- `devices/xiaomi-wayne/PROGRESS.md:2979-2993` (owner screenshots, overlay).
- `shell/src/controller.rs:788-850` (`take_screenshot` → `take_snapshot`),
  `:2422` (`/tmp/cheip-shot.ppm`), `:3021-3028` (scale rewrite).
- `system/cheip-session:111-120` (session-derived `SLINT_SCALE_FACTOR`).
- `wayne-live-debug` → `references/live-ui-capture.md` (fb0 is not the UI;
  screenshot via injected keys; pull small).
- Board comment `t_aeb81065`, 2026-12-22 15:56 (kmsgrab proven on the phone).
