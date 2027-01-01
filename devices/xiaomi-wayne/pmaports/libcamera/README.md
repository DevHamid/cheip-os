# wayne libcamera overlay

A full copy of pmaports `temp/libcamera` (libcamera v0.8.0, `pkgver=99990.8.0`)
with `pkgrel` bumped to 100 and `wayne-sensor-helper.patch` added to
`source=`/`sha512sums=`.

Why: pmaports `temp/libcamera 99990.8.0-r1` has no `CameraSensorHelper` entry
(and no `CameraSensorProperties` entry) for the two Sony sensors wayne uses,
`imx486` (12 MP rear main) and `imx376` (20 MP rear-aux + front). Without the
gain model the soft-ISP AGC treats the analogue gain **code** as the gain value
and vice versa (`src/ipa/libipa/agc.h:95-117`), so a requested 2x gain is
written as gain code 2 — ~1.004x on these sensors — and the frame stays dark
and noisy. Full root cause, file:line evidence and the owner test list:
`research/camera-sensor-helper-2026-12-30.md`.

`wayne-sensor-helper.patch` adds:

- `src/ipa/libipa/camera_sensor_helper.cpp`:
  `CameraSensorHelperImx486` (`AnalogueGainLinear{ 0, 512, -1, 512 }`, the
  imx258 model — gain = `512/(512-code)`, code 0..480, 16x max) and
  `CameraSensorHelperImx376` (`AnalogueGainLinear{ 0, 1024, -1, 1024 }`, the
  imx355 model — gain = `1024/(1024-code)`, code 0..960, 16x max). Both
  black level 4096 (0x40 at 10-bit).
- `src/libcamera/sensor/camera_sensor_properties.cpp`:
  entries for imx486 (unit cell 1250 nm) and imx376 (unit cell 1000 nm) with
  the test-pattern map both wayne drivers expose and empty sensorDelays (the
  same defaults libcamera already uses for imx258/imx355).

The gain models are grounded in the wayne driver
(`kernel/0008-media-i2c-add-imx376-and-imx486-drivers.patch`): imx376 max code
960 with the driver's own `/* 1024 / (1024 - code), x16 */` comment, imx486 max
code 480 with the imx258-family register/format. The values are nominal (the
sensor datasheets' 512/(512-code) and 1024/(1024-code) curves), not measured.

`prepare-aports.sh` drops this directory over `$PMA/temp/libcamera` and fails
the build if `wayne-sensor-helper.patch` stops registering imx486/imx376;
`build.sh` adds `libcamera` to `checksum` and `build --force`. `pkgrel 100`
beats pmaports' r1 of the same `pkgver`, exactly like the mesa and modemmanager
overlays.
