# Graphics triage: lost letters and <30 fps (wayne, Adreno 512, Mesa 26.3.2)

Owner symptoms (2026-12-24): text on the shell's Settings pages drops letters
inconsistently; UI runs below 30 fps; touch feels laggy.
Cross-reference: sdm660-mainline/linux issue #244 (Mi 8 Lite, same A5xx class),
Mesa issue #8442, Mesa MR 45465 (`f667a87e`).

## What the phone actually is (live read, 2026-12-24 03:39 UTC)

Identity: serial 884402d, `uname -r` = `7.2.15-sdm660`, `uname -v` =
`#3-xiaomi-wayne SMP PREEMPT Tue Dec 22 18:07:39 UTC 2026`.

- Installed shell: `cheip-shell-0.6.42-r0`. `grep -qa 'Using Skia OpenGL
  renderer' /usr/bin/cheip-shell` -> rc=1 (no Skia renderer compiled in).
- Renderer in use: `/var/log/cheip-shell.log` = `Using FemtoVG OpenGL
  renderer`, `cheip-shell: backend linuxkms-femtovg, renderer GPU`
  (this boot: 0 Skia lines, 6 FemtoVG lines).
- Renderer overrides absent: no `/var/lib/cheip/renderer`, no
  `/var/lib/cheip/gpu-ui-off`, no `/run/user/1000/gpu-ui-fails`.
- Input lag: 27 `libinput error: event3 - nt36672a-ts: client bug: event
  processing lagging behind` lines, worst 154 ms, also 85/51/26/25 ms.
- GPU: `eglinfo -B` -> EGL 1.5, `OpenGL ES profile renderer: FD512`,
  `OpenGL ES 3.1 Mesa 26.3.2`; `/dev/dri` has card1 + renderD128.
- Mesa packages: `mesa 26.3.2-r0`, `mesa-dri-gallium 26.3.2-r0`,
  `mesa-egl/gles/gbm 26.3.2-r0`.
- CPU DVFS: `cpufreq-dt` + `schedutil`; policy0 300000..1824000 (cur
  1248000), policy1 300000..2342400 (cur 902400).
- GPU devfreq: `5000000.gpu` `simple_ondemand`, cur 19200000, table
  `19200000 160000000 266000000 370000000 465000000 588000000`.
- Waydroid: `waydroid_base.prop` already has `ro.hardware.egl=mesa`,
  `ro.hardware.gralloc=gbm`, `gralloc.gbm.device=/dev/dri/renderD128`;
  `waydroid status` -> `Session: STOPPED`. So the garbled Settings page is
  the shell's own UI, not Android.

## Diagnosis

1. **Letters/fps: the shell build, not the GPU driver or clocks.**
   The phone runs a 0.6.42 shell built with FemtoVG only. `port-images.yml`
   has built `CHEIP_FEATURES: device-skia` since `9889d69` (2026-12-20), so
   a current image gets `linuxkms-skia-opengl` (Ganesh on freedreno) and
   `shell.env` selects it when the binary carries the marker.
2. **Mesa a5xx text-dropout fix is already installed.**
   `f667a87e` ("freedreno/a5xx: Reload textures, SSBOs and images after the
   program", MR 45465, merged 2026-10-26) is in Mesa `staging/26.3`
   (`fd5_emit.c` has `bool reload = dirty & FD_DIRTY_PROG;`), which is the
   branch 26.3.2 is built from. The `45465.diff` / `f667a87e...diff` in
   `sdm660-mainline-research2.zip` are therefore informational, not a patch
   to apply.
3. **Frequency scaling works** (pinned-cap test still a separate check):
   both clusters scale and reach their top rates; the GPU devfreq table
   reaches 588 MHz. Do not blame clocks for <30 fps.

## Next change

**Correction (2026-12-24 07:13 UTC): the shell deploy happened and Skia is active.**
`/usr/bin/cheip-shell` was replaced (md5 `55ea1a7b1e6ee32dfd1b196c0cae7c34`,
68942640 bytes, installed 07:13:12 UTC, backup
`/usr/bin/cheip-shell.bak-0.6.42` kept); the process started 07:13:13 UTC.
`/var/log/cheip-shell.log` line 131 = `Using Skia OpenGL renderer`, line 133 =
`cheip-shell: backend linuxkms-skia-opengl, renderer GPU`, line 137 =
`fps: fixed 60 (panel 60 Hz)`.

- **Residual lag:** the earlier 0-lagging claim was too optimistic. After the
  Skia marker there are **5 `lagging behind` libinput lines** (21, 26, 27, 40,
  114 ms). Not zero.
- **Glyphs:** still **unverified by the owner**; no owner check of missing
  letters with Skia active has been recorded yet.

Remaining steps:

- Read the actual fps with the Developer options frame-rate overlay (`6a733e4`,
  frame_stats in FemtoVG/Skia/software renderers); the log only shows the
  60 Hz target.
- Only if glyphs still drop with Skia active, A/B family from the Mesa brief
  one variable per run on the same screen: `FD_MESA_DEBUG` =
  `noblit` / `noblit,inorder` / `noblit,flush` / `noblit,sysmem` / `noubwc`
  (set in `shell.env` `export FD_MESA_DEBUG=...`), counting missing letters.
- Android layer (Waydroid, when started): `dumpsys SurfaceFlinger | grep -m1
  GLES:` must read `freedreno, FD512, Mesa`; `dumpsys gfxinfo <pkg>` for
  frame timing.

## Frame pacing under Skia: what is measured, and the experiments that decide it

Owner report 2026-12-24 (after the Skia deploy): animation is smooth in general,
but the home screen still drops an occasional frame when navigating or opening an
app. Target: a steady 60 fps on a 60 Hz panel (16.7 ms per frame).

### Live reads (serial 884402d, `7.2.15-sdm660`, `#3-xiaomi-wayne`, boot of 22 Dec)

| read | value |
|---|---|
| renderer | `Using Skia OpenGL renderer`, `backend linuxkms-skia-opengl, renderer GPU` |
| `/var/lib/cheip/shell.env` md5 | `dbd0090f1b2e5a446d9ec7f5124a8212` (the Skia branch of the if-chain, `SLINT_SCALE_FACTOR=3`) |
| `/run/user/10000/cheip-frames.txt`, wake + unlock + swipe | `skia frames: cpu 21.9 ms, interval 28.2 ms` |
| same file, previous shell process (17:12 UTC) | `skia frames: cpu 14.8 ms, interval 25.1 ms` |
| GPU devfreq `5000000.gpu` | `simple_ondemand`, 19.2 MHz idle, table 19.2 / 160 / 266 / 370 / 465 / 588 MHz |
| CPU | `cpufreq-dt` + `schedutil`, policy0 300M-1.82G, policy1 300M-2.34G (cluster 1 reading 1.88 GHz while otherwise idle) |
| input stalls | `libinput error: ... client bug: event processing lagging behind by 270ms` (worst of the run) |
| home pages | `pages = 1` (4 apps + 4 dock icons) — a page-turn swipe has no animation to measure on this unit |

`cheip-frames.txt` is the file the "Skia - N fps - cpu N ms" overlay parses
(`shell/src/controller.rs:4523-4545`); it is written every 120 frames by
`shell/vendor/i-slint-backend-linuxkms-1.19.1/renderer/frame_stats.rs` and holds
**averages only** — no percentiles, no max, no count over budget. `cpu` is the
render thread's own CPU time (`CLOCK_THREAD_CPUTIME_ID`); `interval` is wall time
between frame starts, gaps of 250 ms or more dropped.

Reading those numbers: 21.9 ms of *thread CPU* per frame is already 1.3x the
16.7 ms panel period before any GPU time is counted, so raising GPU clocks cannot
fix the average on its own. The wall interval (28.2 ms, about 35 fps) also
includes the vsync wait that `SkiaRendererAdapter::new_opengl` installs as its
pre-present callback (`display.drm_output.wait_for_page_flip()`,
`renderer/skia.rs:175-182`) — which is why a frame that overruns by a few ms
lands on the *next* vblank instead of slightly late.

### Already ruled out by reading the code (no device time needed)

- **Blurred shadows are already off on the GPU path.** `shell/src/main.rs:53` sets
  `Theme.flat = true` whenever the backend name contains `skia` or `femtovg`, and
  every `drop-shadow-blur` in `shell/ui/` is `(Theme.lite || Theme.flat) ? 0px :
  Npx`. What is left is the folder card and sheet edges, not the home grid.
- **The wallpaper is not blurred per frame.** `Style.wp-blur` is computed once per
  wallpaper (`shell/src/style.rs:362-380`, `FULL_BLUR` cache) and drawn as a
  full-screen `Image` with `image-fit: fill; image-rendering: smooth`
  (`shell/ui/screens.slint:297`) — a scaled GPU draw, not a runtime blur.
- **Clocks do scale.** Both CPU clusters reach their top rates and the GPU table
  reaches 588 MHz (previous triage), so "stuck clocks" does not explain a
  CPU-side 21.9 ms.

### A full-window redraw every frame, and the software path does not do this

`use_partial_rendering()` is a `Surface` trait method that defaults to `false`
(`shell/vendor/i-slint-renderer-skia-1.19.1/lib.rs:1204`) and only `SoftwareSurface`
overrides it to `true` (`software_surface.rs:232`). The OpenGL surface used by
`linuxkms-skia-opengl` does not override it, so **every frame on the Skia path
redraws the whole 1080x2160 window** — a full-screen fill plus every element,
including the full-screen wallpaper image — while the CPU/software path renders
only dirty regions. That makes per-frame cost scale with the *screen*, not with
what changed, which is why a 120-frame transition window averages 21.9 ms of
render-thread CPU even though only a sheet is moving.

Two experiments follow from that, and they are cheap because neither needs a
rebuild: measure the same animation on screens with very different element
counts (lock screen, home, quick settings, an app page) — if every screen costs
about the same per frame, the full-screen fill dominates and hiding elements
will not help; if the cost tracks element count, draw batching does. The
structural fix, if the fill dominates, is either partial rendering on the GL
surface (the upstream `PartialRenderingState` path the backend currently
declines) or a cheaper full-screen background.

### Ranked hypotheses, one run each

| # | hypothesis | experiment | what changes if true |
|---|---|---|---|
| 1 | the render thread is CPU-bound in the Skia/freedreno command path (draw count per frame), so no frame fits 16.7 ms | baseline `perf-frames.sh`, then the same run with one element group of the animating screen hidden | per-frame `cpu` falls and `interval` approaches 16.7 ms |
| 2 | GPU ramp lag: `simple_ondemand` sits at 19.2 MHz and the flip-wait eats the ramp | same run with `min_freq` 370 MHz, then `performance` | `interval`/p95 fall while `cpu` is unchanged |
| 3 | the little cluster stays low during transitions (schedutil), so input and render wake late | same run with policy0 on `performance` | p99/max and the libinput lag lines fall |
| 4 | the 270 ms stall belongs to one path (screenshot, unlock, app launch) rather than to steady cost | one animation per run | one animation shows the stall, the others do not |

Instrument: `tools/perf-frames.sh` — run as root through `wayne-connect.sh`. It
wakes the panel (a screen-off shell ignores touches and draws almost nothing: one clock tick every few seconds),
unlocks, drives the quick-settings sheet open and closed, prints the shell's own
stats, computes p50/p95/p99/max/mean and the missed-vblank count from the
`drm:drm_vblank_event_delivered` tracepoint, and samples GPU/CPU clocks every
100 ms so a ramp can be lined up against the frames.

### State: blocked on the handset

The phone dropped off the PC's USB at 18:58:43 UTC in the middle of the run
(`usb 4-1.2.1: USB disconnect` immediately after `SerialNumber: cheip-735`; no
re-enumeration, no adb entry, no 172.16.42.x interface on the PC — only the
owner's ImmortalWrt unit, `deadbeef001155`, is attached). A boot that hangs
before the gadget comes up looks identical from here, and there is no remote way
in without USB. Runs 2-4 are **not measured**; nothing in this section claims a
fix, and the 21.9 ms above is an average from one 120-frame window, not a
distribution.

## Glyph dropouts: the missing Mesa fix is MR 45483, not MR 45465 (2026-12-25)

Source audit against `gitlab.freedesktop.org` (full evidence, hashes, patch
application log and generated headers:
`devices/xiaomi-wayne/research/A512-MESA-FLAG-MATRIX.md`):

- `fd5_emit.c` is md5 `3cdb6f2…` in `mesa-26.3.2`, `mesa-26.3.3` and branch
  `26.3`, and all three carry `bool reload = dirty & FD_DIRTY_PROG;` — i.e.
  **MR 45465 is already in the build the phone runs** (26.3.2, FD512). A
  "before/after MR 45465" test on 26.3.x can only be run as a revert; it is not
  a fix test, and the dropouts persist with the fix present.
- `fd5_blitter.c` is **identical** (`9b4904b…`) in 26.3.1/26.3.2/26.3.3 and
  branch `26.3`, and still emits `CP_BLIT_0_OP(BLIT_OP_COPY)` at lines 324 and
  444. `main` uses `BLIT_OP_SCALE` (lines 404, 562) plus a real `adreno_2d_ifmt`
  conversion. That is **MR 45483**: on Adreno 512 the 2D blitter silently
  ignores `BLIT_OP_COPY`, so a copy returns stale source data with no error —
  the exact shape of "a few letters missing from a freshly uploaded glyph
  atlas", and the reason `FD_MESA_DEBUG=noblit` reduces but does not remove it.
- The 3-commit 26.3.1 backport (`mesa-26.3.1-mr45483.patch`) applies to real
  26.3.1 sources with offsets only, the register XML regenerates clean under
  `gen_header.py --validate`, and `BLIT_OP_SCALE` already exists in 26.3.1 —
  the build (t_4b956134) is the only remaining step.
- The `FD_MESA_DEBUG` matrix is scripted in `tools/a512-fd-debug-ab.sh`
  (`shell` and `waydroid` targets, verified through `/proc/<pid>/environ`,
  `--revert` / `--status`). Not yet executed: the phone answers ping and
  completes SSH KEX but offers `publickey` only, and no key on the bridge is
  authorised for `cheip`. No flag result is claimed anywhere.

---

## Skia steady-60 polish: offline analysis + ranked experiments (live half parked)

### What is known from measured reads (all live, serial 884402d)

| read | value |
|---|---|
| renderer | `Using Skia OpenGL renderer`, `backend linuxkms-skia-opengl, renderer GPU` |
| `/var/lib/cheip/shell.env` md5 | `dbd0090f1b2e5a446d9ec7f5124a8212` (Skia branch, `SLINT_SCALE_FACTOR=3`) |
| cheip-frames.txt, wake+unlock+swipe | `skia frames: cpu 21.9 ms, interval 28.2 ms` (120-frame average) |
| same file, previous shell process (17:12) | `skia frames: cpu 14.8 ms, interval 25.1 ms` |
| GPU devfreq `5000000.gpu` | `simple_ondemand`, idle 19.2 MHz, table 19.2/160/266/370/465/588 MHz |
| CPU | `cpufreq-dt` + `schedutil`, policy0 300M-1.82G, policy1 300M-2.34G |
| input stalls | libinput `event processing lagging behind`, worst 270 ms in the run; 5 lines (21-114 ms) after the Skia marker |

Reading those numbers: 21.9 ms of *render-thread CPU* per frame is already 1.3x
the 16.7 ms panel period before any GPU or vsync time is counted, so raising
GPU clocks cannot fix the average on its own. The wall interval (28.2 ms ≈ 35 fps)
includes the vsync wait installed as the pre-present callback
(`SkiaRendererAdapter::new_opengl` →
`display.drm_output.wait_for_page_flip()`, `renderer/skia.rs:175-182`), so a
frame overrunning by a few ms lands on the *next* vblank: occasional overruns
become dropped frames.

### Structural finding (code read, no device time)

`SkiaRendererAdapter::render_and_present` (`skia.rs:264-278`) calls
`render_transformed()` for the full `size` (1080x2160) every frame, then
`presenter.present()`. The OpenGL surface never overrides `use_partial_rendering()`
(that defaults to `false`; only `SoftwareSurface` overrides it to `true`), so
**every Skia frame redraws the whole window** — full-screen fill, wallpaper
image, every element — while the software path copies only dirty rows.
Per-frame cost scales with the *screen*, not with what changed: a moving sheet
costs the same as a static home screen.

The shell has no continuous redraw timer (`start_timers` clock = 1 s; screen-off
tick every 20 s) — idle cost is not the issue. The cost is per animation frame.

### The overlay blind spot

`frame_stats.rs` writes 120-frame *averages* only: no p95, no max, no count of
frames over 16.7 ms. The occasional stutter the owner sees never appears in the
line the overlay parses (`shell/src/controller.rs:4523-4545` reads `cpu N ms`
and `interval N ms` tokens). Offline fix committed: `frame_stats.rs` now also
emits `cpu_p95 N ms, ivl_p95 N ms, max N ms, over16 N` per window (tokens stay
in place, parser unchanged) — see `shell/vendor/i-slint-renderer-skia-1.19.1/CHEIP-PATCH.md`.
Ships unbuilt (no rust toolchain / no aarch64-musl rust-skia); CI verifies on
build.

### Ranked experiments, one run each (phone required)

All runs with `tools/perf-frames.sh <label>` as root via `wayne-connect.sh ssh`,
sheet down/up × 3 cycles, tracefs vblank timestamps + GPU/CPU clocks sampled
every 100 ms. Snapshot `shell.env` md5, shell pid, renderer line, loadavg with
every run so a contaminated run is identifiable.

| # | hypothesis | change (temporary, reverted after the run) | pass signal |
|---|---|---|---|
| 1 | full-screen fill dominates; cost flat across screens | same animation on lock screen vs home vs quick settings (different element counts) | if per-frame `cpu` is flat across screens, the fill dominates → fix = partial rendering on the GL surface or a cheaper background |
| 2 | GPU ramp lag | `echo 370000000 > /sys/class/devfreq/5000000.gpu/min_freq`, then `performance` governor | `interval`/p95 fall while `cpu` is unchanged |
| 3 | little cluster stays low (schedutil) | `echo performance > policy0/scaling_governor` | p99/max interval and libinput lag lines fall |
| 4 | one animation path stalls | one animation per run (unlock swipe only / sheet only / app open only) | one animation shows the stall, the others do not |

### Before/after record (template for the live session)

```
before:  cpu 21.9 ms, interval 28.2 ms (avg, n=120)  p95/max/over16: not recorded (averages only)
after:   cpu N ms, interval N ms, cpu_p95 N ms, ivl_p95 N ms, max N ms, over16 N
```

Goal: steady 60 fps → mean interval ≤ 16.7 ms, p95 ≤ 16.7 ms, over16 = 0 on the
home-screen animations. A workaround (shell.env `FD_MESA_DEBUG`, governor pin)
is recorded only if a run measures it to help.

### Blocked: no accepted phone credential right now

The phone re-enumerated (USB-NC at 172.16.42.1, dropbear_2026.95) but SSH
offers `publickey` only, and none of the three keys on this box (`id_ed25519`,
`id_ed25519_openwrt`, the shifu profile key) is accepted for `cheip`/`root`/`user`.
The key-only gate `system/cheip-remote` authorises `keys/claude-dev.pub` for
`dev` only when `/var/lib/cheip/remote-on` exists (Settings >
Developer options > USB repair access); no private key for that entry is held.
`adb devices` is empty, port 5555 closed. Live runs 1-4 are parked until the
owner restores an accepted credential; nothing on the phone was written in this
session, and nothing will be until SSH works.
