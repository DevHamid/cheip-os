# Camera quality on wayne (2026-12-30)

Offline analysis on `camqual/quality`, one read-only probe of the live 0.6.49
phone log. No flash, no restart, no write to the phone. Companion to commits
33f484a6 (180-deg flip) and 26c56e0c (libcamerasrc + CMA), which are already
in this branch's base.

## (a) Orientation math — verified from code + DT + live log

OBSERVATION (files and phone log, not inference):

- Kernel patch `kernel/0009-arm64-dts-qcom-jasmine-add-camera-sensors.patch`
  sets `orientation = <1> <1> <0>` (rear-aux, rear-main, front) and
  `rotation = <270>` on **all three sensors** (lines 206-207, 258-259, 288-289).
- `shell/src/camera.rs` `list()` reads that raw DT `rotation` (270) and
  `turn()` applies it **clockwise**; `turn` is verified against the `image`
  crate (`turn_matches_the_image_crate` test: `rotate90`/`rotate180`/`rotate270`
  are clockwise).
- Live log 2026-12-30 (`/var/log/cheip-shell.log`):

  ```
  camera: .../i2c-bus@0/camera@1a imx376 rear rot 270 max (5184, 3880)
  camera: .../i2c-bus@1/camera@10 imx486 rear rot 270 max (4032, 3016)
  camera: .../i2c-bus@1/camera@1a imx376 front rot 270 max (5184, 3880)
  ```

  `rot 270` is the pre-fix state: the phone still runs a shell older than
  33f484a6 / the `CHEIP_CAMERA_TURN=180` shell.env. This is exactly the
  owner's 0.6.47 report ("flipped 180").

INFERENCE (math, no new build needed):

- libcamera's `Rotation` is the CCW degrees to upright. To undo 270 CCW you
  turn 270 CCW = 90 CW. The pre-fix shell turned 270 CW — 180 deg wrong.
- With `CHEIP_CAMERA_TURN=180`: `turned(270, 180) = 90`, the shell turns 90 CW
  = 270 CCW → upright. Applies to **both** rear sensors and the front sensor
  (all carry 270), and to preview (`Preview::start`), stills (`save_jpeg`,
  `image::imageops::rotate*` — same clockwise convention) and video
  (`flip_method(rot, false)`).
- Front mirror order: preview gets `mirror = cam.front` (ctl_camera.rs:119);
  `turn()` rotates clockwise first, then mirrors left-right. Stills and video
  are saved **unmirrored** (save_jpeg has no mirror; the Rec branch forces
  `mirror = false`) — standard selfie behavior, preview mirrored, files not.
- Landscape: `total_rot` subtracts the screen rotation; the camera timer
  restarts the preview when `ctl_rotate::current()` changes (ctl_camera.rs:341).

Edge cases checked (no defect found):

- `turned()` precedence (`by % 360 / 90 * 90`) is fine for multiples of 90;
  all inputs are multiples of 90.
- `flip_method(deg, mirror=true)` variants are never used in the recording
  path (always `false`); if they ever are, they need the same rotate-then-
  mirror order audit as `turn()`.
- `rec.rot` is captured at record start; rotating the phone mid-recording
  keeps the file's orientation consistent (preview rot is also frozen then).

## (b) Why "quality is bad" — the rear main has no color correction

OBSERVATION (live log, libcamera v0.8.0, softisp IPA):

```
WARN IPAProxy ipa_proxy.cpp:196 Configuration file 'imx486.yaml' not found
     for IPA module 'softisp', falling back to
     '/usr/share/libcamera/ipa/softisp/uncalibrated.yaml'
INFO  Awb awb.cpp:213 No AWB algorithm specified, using grey world
```

The image's temp/libcamera 99990.8.0-r1 ships per-sensor softisp tunings
(`/usr/share/libcamera/ipa/softisp/`: hi846, imx355, imx363, imx371,
**imx376**, imx519, imx800, imx858, s5k3l6xx, s5kjn1) — **imx486 is missing**.
`uncalibrated.yaml` has `BlackLevel/Awb/Adjust/Agc` only (its own comment:
Ccm "should only be enabled if tuned"), i.e. **no CCM**.

Consequence, per log: the two 20 MP sensors (rear aux + front, imx376) use the
shipped `imx376.yaml` (imx363-derived CCM, `Ccm ccm.cpp:82` lines prove Ccm
parses), while the **rear main 12 MP imx486 — the default lens the owner
shoots with — is the only camera without Ccm**. Grey-world AWB without CCM is
the classic washed-out / green-pink-cast look; that matches "quality is bad".

Ruled out as the primary cause:

- **JPEG quality** — `save_jpeg` encodes at quality 92 (camera.rs:353). Not it.
- **Stills clamped to a small size** — `Still::grab` asks the sensor's full
  subdev size minus the 4-px SW-ISP border (`(4032-4)x3016` for imx486,
  `5180x3880` for imx376), with binned fallbacks only if a frame does not come
  within 4 s. Driver native sizes confirmed: IMX486 4032x3016, IMX376
  5184x3880 (`0008-...-imx376-and-imx486-drivers.patch`). CMA was raised to
  256 MiB by 26c56e0c precisely so the 48.5 MiB full-res buffer fits. Stills
  are not obviously resolution-limited (unverified on-device, see below).
- **Preview resolution** — 1280x960 request, SW ISP input 2016x1508 (log);
  preview is meant to be small. It is not the photo path.
- **Sensor mode selection** — the simple pipeline picked a sane 2016x1508
  binned mode for the 1280x960 stream (log `SoftwareIsp: Input 2016x1508-RGGB-10-CSI2P`).

Remaining quality limits that are NOT device-scoped (reported, not patched):

- `WARN IPASoftIsp softisp.cpp:108 Failed to create camera sensor helper for
  imx486/imx376` + `CameraSensorProperties: No static properties available`
  — the soft IPA has no exposure-delay/gain properties for either sensor. The
  fix is a `CameraSensorProperties` entry (and ideally sensor delays) in the
  shared temp/libcamera package, e.g. a `000?-camera-sensor-properties-imx486-imx376.patch`
  on that APKBUILD. NOT done here (shared package, upstream rule).
- No LSC (lens shading) anywhere in the softisp set: corner vignetting stays
  on all lenses; needs per-sensor tables.
- `Debayer debayer_egl.cpp:552 Importing input DMABuf failed, falling back to
  upload` — the GPU debayer copies frames instead of importing them; a
  performance note for the shared DebayerEGL/libcamera, not quality.
- One transient `recording did not start: Element failed to change its state`
  (camera busy during a fast start/stop); retried fine by the shell.

## (c) Device-scoped fix shipped (this branch)

- `pmaports/device-xiaomi-wayne/imx486.yaml` — new softisp tuning for the
  rear main, structured exactly like the shipped imx376.yaml (BlackLevel 4096,
  Awb, Ccm with the imx363-derived nominal matrices, Adjust, Agc). The CCM is
  **nominal, not measured** — same caveat as the shipped imx376.yaml itself —
  but it puts the main lens on the same color path as the other two cameras.
- `pmaports/device-xiaomi-wayne/APKBUILD` — source entry + sha512 and
  `install -Dm644` into `/usr/share/libcamera/ipa/softisp/imx486.yaml`, with a
  comment to drop the file when temp/libcamera starts shipping its own
  (else an apk file conflict on upgrade).

Observation vs inference for the fix: the missing file and the fallback are
OBSERVED (log). That colors improve is INFERENCE until a flash; if the nominal
CCM overcorrects, the owner should compare front (CCM'd imx376, current look)
vs rear main after the flash — they should move toward each other.

## What the owner should test by eye after the next flash

1. **Rear, upright?** preview and photo — with `CHEIP_CAMERA_TURN=180` the
   log should print `rot 90` and the picture must not be flipped 180.
2. **Front, upright and mirrored in preview** (photo file must be the
   unmirrored selfie).
3. **Rear-main color** after this commit: same indoor scene, compare front vs
   rear shots — casts should be comparable now; if the main lens turns
   noticeably cooler/warmer than before, say so (that is the nominal CCM being
   wrong, and the fix is a measured matrix, not a revert).
4. Still resolution check: take one photo, then look for the capture-time log
   line `SoftwareIsp: Input 4028x3016-RGGB-10-CSI2P` (imx486 full res). If it
   says a smaller input, the still fell back — report the log lines.
5. Record ~10 s video, rotate the phone during preview (not during the
   recording) — orientation of the MP4 should follow the landscape orientation.
