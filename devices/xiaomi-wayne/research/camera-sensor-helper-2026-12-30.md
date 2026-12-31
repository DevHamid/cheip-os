# wayne camera: the missing CameraSensorHelper / AGC gain-code bug (2026-12-30)

Offline analysis on `fix/camsensor`, built on the live 0.6.49 phone log and the
exact libcamera source the image ships. No phone writes. Companion to
`research/camera-quality-2026-12-30.md` (the imx486.yaml Ccm) — this note
explains the DARK / GRAINY / BLACK-AND-WHITE part, which the Ccm alone does not
fix.

## Symptom and the log lines

Owner: "Camera is grainy. Just bad camera. After taking, picture result is
Black and white." Saved JPEG (1940x2588, from a 2592x1940 capture, 3-component
JPEG): mean RGB ~30/255, channel differences within noise — very dark and
effectively monochrome. Live log 2026-12-30:

```
WARN  IPASoftIsp softisp.cpp:108 Failed to create camera sensor helper for
      imx486/imx376
WARN  CameraSensorProperties ... No static properties available for 'imx486'
      (and 'imx376')
```

## Root cause — no CameraSensorHelper for imx486/imx376

The image's soft ISP is `temp/libcamera 99990.8.0-r1` (libcamera v0.8.0, simple
pipeline + software ISP). Two databases have no entry for wayne's sensors:

1. **Gain model** — `src/ipa/libipa/camera_sensor_helper.cpp`
   (`CameraSensorHelperFactoryBase::create()`, line 266): no `imx486` /
   `imx376` registration. `IPASoftIsp::init()` calls it at
   `src/ipa/softisp/softisp.cpp:104` and logs the warning at 105-109 when it
   returns null.
2. **Static properties** — `src/libcamera/sensor/camera_sensor_properties.cpp`
   (`CameraSensorProperties::get()`, line 81): no `imx486` / `imx376` entry, so
   it logs "No static properties available" (line 615-617) and returns null.

### Why that makes the frame dark and monochrome

`src/ipa/libipa/agc.h` (the AGC glue used by softisp, rkisp1, ipu3):

```cpp
// extractControls, agc.h:95-106
return { exposure, sensor ? sensor->gain(gainCode) : gainCode };
// prepareControls, agc.h:108-117
controls.set(V4L2_CID_ANALOGUE_GAIN,
             static_cast<int32_t>(sensor ? sensor->gainCode(gain)
                                         : static_cast<uint32_t>(gain)));
```

With `sensor == nullptr`:

- `extractControls` returns the raw **gain code** as the "gain" (e.g. 256 for
  a 1x fixed-point code), so the AGC's luminance estimate (`agc.cpp:797-798`,
  `effectiveExposureValue = lineDuration * exposure * gain`) is corrupted.
- `prepareControls` writes the AGC's desired gain **directly as the gain
  code**. The wayne drivers (`0008-media-i2c-add-imx376-and-imx486-drivers.patch`)
  encode gain in register 0x0204 as:
  - imx486: `512 / (512 - code)`, code 0..480 (16x max),
  - imx376: `1024 / (1024 - code)`, code 0..960 (16x max, the driver comment
    says so literally).
  So a requested 2x gain becomes gain code 2 -> real ~1.004x (imx486) / 1.002x
  (imx376). The AGC's feedback loop keeps raising its "gain" but each step moves
  the real gain by almost nothing, and the wrong gain is also fed back into the
  EV estimate — the sensor stays at ~1x, the frame stays dark and noise
  dominates the little signal there is. Low signal + no Ccm (the imx486.yaml
  problem) = the dark, grainy, effectively-monochrome photo.
- `AgcAlgorithm::init()` (`agc.cpp:376-384`) sets the gain limits to
  `[0, 480]` (imx486) / `[0, 960]` (imx376) instead of `[1.0, 16.0]`, and the
  default gain to 0 instead of 1.0.

The missing static properties do NOT break exposure directly:
`CameraSensorLegacy::sensorDelays()` (`camera_sensor_legacy.cpp:504-523`)
returns the defaults `{2,1,2,2}` when the entry is absent, so DelayedControls
still gets sane values. The "No static properties available" line is cosmetic;
the helper (gain model) is the functional bug.

## The fix (device-scoped)

`devices/xiaomi-wayne/pmaports/libcamera/` — a full copy of pmaports
`temp/libcamera` (v0.8.0, pkgver 99990.8.0) with `pkgrel=100` and
`wayne-sensor-helper.patch` added to `source=`/`sha512sums=`:

- `src/ipa/libipa/camera_sensor_helper.cpp`: `CameraSensorHelperImx486`
  (`AnalogueGainLinear{ 0, 512, -1, 512 }`, black level 4096 — same as
  imx258) and `CameraSensorHelperImx376`
  (`AnalogueGainLinear{ 0, 1024, -1, 1024 }`, black level 4096 — same as
  imx355). Verified: the struct order is `{m0, c0, m1, c1}`
  (`camera_sensor_helper.h:35-40`), so `{ 0, 512, -1, 512 }` gives
  gain = `(0*code + 512)/(-1*code + 512)` = `512/(512-code)`. ✓
- `src/libcamera/sensor/camera_sensor_properties.cpp`: entries for imx486
  (unit cell 1250 nm, imx258-family test-pattern map) and imx376 (unit cell
  1000 nm, imx355-family test-pattern map); empty sensorDelays -> same
  defaults libcamera already uses for imx258/imx355.

Grounded values:
- imx486 = Sony 12 MP, 4032x3016, 1/2.9", **1.25 um** (Xiaomi Mi A2 rear main).
- imx376 = Sony 20 MP, 5184x3880, 1/2.78", **1.00 um** (Mi A2 rear-aux + front).
- Both test-pattern menus: Disabled/Solid Colour/Eight Vertical Colour Bars/
  Colour Bars Fade to Grey/PN9 (0..4) — matches the imx258/imx355 map.
- Gain codes/max from the wayne driver patch: imx486 `IMX486_ANA_GAIN_MAX 480`,
  imx376 `IMX376_ANA_GAIN_MAX 960 /* 1024 / (1024 - code), x16 */`.

## The shell still path is NOT the bug (checked, no change)

`shell/src/camera.rs` `Still::grab`/`try_size` builds
`libcamerasrc ! capsfilter(video/x-raw,format=RGBA,WxH) ! appsink` with **no
videoconvert** between libcamerasrc and capsfilter. That is correct: the
software ISP's `DebayerCpu::formats()` (`software_isp/debayer_cpu.cpp:436-441`)
produces `ABGR8888` among others, and gst-libcamera maps
`GST_VIDEO_FORMAT_RGBA -> formats::ABGR8888`
(`src/gstreamer/gstlibcamera-utils.cpp:67`). So libcamerasrc hands the RGBA caps
the debayered RGB directly — a videoconvert would be a no-op, and the monochrome
is not a caps/colour-conversion artifact. The dark, noise-dominated RGBA data is
what the AGC bug produced. No shell change (upstream rule: device PR touches
only `devices/xiaomi-wayne/`).

## What the owner should test after the next flash

1. Log lines that must DISAPPEAR:
   - `Failed to create camera sensor helper for imx486` / `... imx376`,
   - `No static properties available for 'imx486'` / `'imx376'`,
   - `Configuration file 'imx486.yaml' not found ... falling back to
     uncalibrated.yaml` (the imx486.yaml from the device package fixes this).
2. Preview: no longer near-black / noisy; color cast comparable to the other
   two lenses.
3. Saved photo: brighter, colored, mean RGB well above ~30/255 and channel
   differences clearly non-noise (a color chart shot is the decisive test).
4. AGC debug lines: with the helper, `gain: [1, 16]` instead of `gain: [0, 480]`
   (imx486) / `[0, 960]` (imx376).

## Verification

- Patch `wayne-sensor-helper.patch` applies cleanly with `git apply --check`
  on the pristine libcamera-v0.8.0 tree, and in build order (0001, 0002, then
  wayne-sensor-helper) — verified on a git-init'd copy of the exact
  `libcamera-v0.8.0.tar.gz` (sha512 21ada092... matches the pmaports
  APKBUILD). 0001/0002 do not touch either patched file.
- Every non-URL source in the overlay APKBUILD matches its sha512sums
  byte-for-byte; the 0001/0002 patches, qcam.desktop and all ten tuning files
  are the byte-identical files pmaports ships (sha512-verified).
