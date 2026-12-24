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
