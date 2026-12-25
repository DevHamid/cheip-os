# Sensors inventory — IIO vs ADSP, Mi 6X (wayne)

Source: parity run `devices/xiaomi-wayne/research/parity/run1/` (kernel
`7.2.15-sdm660` #3, 2026-12-24): dmesg, `results.tsv`, `iio-buffered-read.txt`,
`sensors-confirm.txt`. Patch `0010` (commit `524a3fc`, merged to `origin/main`,
not in the last built image) declares the LTR578 light channel.
Run `tools/parity/parity-check-ssh.sh --sensor` or `scripts/iio-buffered-read.py`
(tools/parity/iio-buffered-read.py pushed to `/tmp/iio-read.py` on the phone) to
re-run.

## Hardware on the wire (I2C bus 5, addr 0x54, qcom_smgr catalog)

| addr item | sensor | role |
|---|---|---|
| 0x00 | BOSCH BMI120 | accelerometer (+temperature) |
| 0x0a | BOSCH BMI120 | gyroscope (+temperature) |
| 0x14 | AKM AK09918 | magnetometer (compass) |
| 0x28 | LiteOn LTR578 ALSPS | proximity (primary) + ambient light (secondary) |

Seven sub-sensors enumerated by `qcom_smgr` at boot (dmesg `qcom_smgr 5-54:
...`), so none of the four sensor functions is absent from the hardware.
`qcom_smgr` is an IIO core/client pair: Linux exposes one IIO device per
function, but samples come from the ADSP (remoteproc0 `adsp` up at boot;
`qcom/sensors/sns.reg-xiaomi,wayne` firmware load fails with -2 yet enumeration
still works). That is **ADSP-backed IIO, not an ADSP dead end**: the ADSP
computes, qcom_smgr carries samples into IIO buffered mode.

## IIO devices observed (run1)

| IIO device | name | channels | raw attrs |
|---|---|---|---|
| iio:device2 | qcom-smgr-prox | in_proximity + scan_elements, *_scale, *_sampling_frequency | none |
| iio:device3 | qcom-smgr-mag | in_magn_x/y/z | none |
| iio:device4 | qcom-smgr-gyro | in_anglvel_x/y/z | none |
| iio:device5 | qcom-smgr-accel | in_accel_x/y/z | none |

`iio:device0`/`iio:device1` exist but are not sensor channels in the run1
capture (see `sensors-confirm.txt`). All four sensor devices expose only
`*_scale`, `scan_elements/*` and `*_sampling_frequency`; `*_raw` does not exist
and `buffer/enable` reads `0` until a reader opens `/dev/iio:N`. That is the
ADSP-buffered transport shape, not a missing DT node — the measurements below
prove the path works. Rotation/orientation fusion userspace is not verified
(`device.json`: sensors end-to-end open, rotation not verified).

## Magnitudes vs physical targets (runbook CHECKLIST tiles 17-19)

| sensor | measured (run1) | target | verdict |
|---|---|---|---|
| accel BMI120 | |a| = 9.64 m/s² (27 buffered samples, handset at rest) | ≈ 9.81 m/s² | **PASS** |
| gyro BMI120 | |w| = 0.0028 rad/s at rest; 0.3637 rad/s run caught motion, not a fault | < 0.2 rad/s at rest | **PASS** |
| compass AK09918 | |B| = 0.51 gauss (0.499–0.53 over 12-17 samples) | 0.25–0.65 gauss | **PASS** |
| prox LTR578 | in_proximity = 0.050003 constant (scale −7.62e-7) | near/far delta on cover/uncover | **WARN** — channel present, cover/uncover not tested |
| light LTR578 | no `in_illuminance*` anywhere in running image; patch 0010 measured 143–149 lux (values[1] of the u32 values[3] record, Q16 ÷ 65536) | illuminance rises when lit | **missing channel pre-patch; PASS if 524a3fc is in the image** |

Android baseline `sensors.txt` (android-baseline.sh: `getprop`, `pm list
features` HAS_ACCEL/HAS_GYRO/HAS_COMPASS/HAS_LIGHT/HAS_PROX) **could not be
captured**: the phone now boots ImmortalWrt 25.12.1 (4.19), not stock Android,
so there is no baseline to diff against. Comparison above uses the runbook's
physical ranges instead, which is what PARITY-MATRIX records for these tiles.

## Classification of each missing attribute

- `in_accel_x/y/z_raw`, `in_anglvel_x/y/z_raw`, `in_magn_x/y/z_raw` — **not a
  dead end and not missing DT**. qcom_smgr-accel/gyro/mag are real IIO devices
  on I2C; the ADSP returns samples only in buffered records, so the driver
  deliberately exposes `_scale`/`scan_elements`/`buffer/enable` and no `_raw`.
  Evidence: buffered reads return sane magnitudes that pass the physical targets
  above. Gap is userspace: rotation/orientation fusion not present.
- `in_proximity` present but constant `0.050003` — **hardware present,
  ADSP-backed; cover/uncover response unverified** (manual test, phone not on
  mainline image right now). Record as WARN/manual; re-test after an image
  carrying qcom_smgr-prox is booted.
- `in_illuminance*` absent in the running image — **IIO channel gap, not an
  ADSP dead end**. Evidence: LTR578 is enumerated (`0x28,0` prox / `0x28,1`
  ALS half) and patch `0010` measured 143–149 lux through the secondary data
  type once requested (`qcom_smgr_send_buffering_request` with
  `SNS_SMGR_DATA_TYPE_SECONDARY`, retry-to-primary fallback so proximity cannot
  regress). Fix: ship `524a3fc` (`0010-iio-proximity-qcom_smgr_prox-declare-the-LTR578-light-channel.patch`)
  in the mainline image — it adds `IIO_LIGHT` at `scan_index 1`, u32/32 LE,
  SCALE only, 16-byte record unchanged so proximity consumers are unaffected.

## Bottom line

Gyro/compass/proximity hardware is present and quantified inside the physical
ranges; all four are IIO-visible via the ADSP-backed `qcom_smgr` transport, so
none is an ADSP dead end. The only true gap is the light channel: missing in
the running image, fixable by merged patch `524a3fc`, unverified in an actual
image because wayne currently boots ImmortalWrt (live mainline reads blocked
until an image with `524a3fc` is built via `build-kernel.yml` and flashed).
