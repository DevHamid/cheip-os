# Camera (t_45f80fdb): camss + CCI + sensor nodes — findings & staged kit

Prepared 2026-12-27 by deleg_bcb2f841 worker (offline source analysis, no device).

## Verdict

The camera lane is **fully staged in the repo** — the patches and the config are
already in `devices/xiaomi-wayne/kernel/`. Nothing new needs to be added; the lane
is gated only on **the next build applying the chain** and **on-device bring-up**
(cam-bringup.sh). This supersedes the earlier "attempt 4" conclusion (which said the
rear sensor was unreachable): what changed is that the drivers now exist
(`sdm660-mainline/linux` PR #267 carried `imx376.c`/`imx486.c`, tested on jasmine).

## Ranked gaps (by severity/dependency)

| Rank | Gap | Why it is fatal | Status |
|------|-----|-----------------|--------|
| 1 | camss & CCI not enabled in DT (`status = "okay"`) | Drivers won't probe; no kernel entry points | **FIXED** — `0003-arm64-dts-qcom-sdm660-enable-camss-and-cci.patch` in chain |
| 2 | Missing CCI I2C bus driver (`CONFIG_I2C_QCOM_CCI`) | Sensors sit on CCI I2C buses; no client enumeration | **FIXED** — `CONFIG_I2C_QCOM_CCI=y` in config-additions |
| 3 | Missing sensor drivers (`imx376.c`, `imx486.c`) | No V4L2 subdev bindings; sensors can't register | **FIXED** — `0008-media-i2c-add-imx376-and-imx486-drivers.patch` in chain |
| 4 | Missing sensor regulator nodes in DT | Camera power rails not provisioned; sensors stay powered off | **FIXED** — `0009-arm64-dts-qcom-jasmine-add-camera-sensors.patch` (adds cam_imx376_avdd, cam_imx486_avdd/dvdd regulator-fixed nodes, gpio + vin-supply) |

## Staged kit (in `devices/xiaomi-wayne/kernel/`)

- `0003-arm64-dts-qcom-sdm660-enable-camss-and-cci.patch` — wayne camss + CCI enable
- `0007-media-qcom-camss-fix-streaming-on-sdm660.patch` — camss streaming fixes on SDM660
- `0008-media-i2c-add-imx376-and-imx486-drivers.patch` — the two sensor drivers (from MediaTek register tables)
- `0009-arm64-dts-qcom-jasmine-add-camera-sensors.patch` — sensor nodes + regulators (wayne includes jasmine)
- `0019-media-qcom-camss-vote-vfe-mem-interconnect-on-sdm660.patch` — VFE mem interconnect vote
- config: `CONFIG_VIDEO_QCOM_CAMSS=y`, `CONFIG_I2C_QCOM_CCI=y` (built-in, not =m — camss is a bus controller nothing loads on demand; the tree already lost a device to a =m symbol no init script asked for)

## On-device verification (after flash, run as root)

- `cam-bringup.sh [outdir]` — proves (1) camss+cci bound and the three sensors answered on CCI, (2) media graph sensor->csiphy->csid->ispif->vfe->video, (3) one raw Bayer frame captured
- `sensorchk.sh` — i2cdetect -y 3 sensor presence + imx486 sysfs name
- Offline precheck before flashing: `cam-dtb-check.py boot.img` confirms the built image carries the imx OF match strings + camss/cci okay in the appended DTB (this is the fast gate — run it on the built image before flashing)
- Sensors on wayne (Mi 6X): IMX486 12MP rear main (cci_i2c0 @ 0x10), IMX376 20MP rear secondary + front (cci_i2c0 @ 0x1a)

## Files from the worker kit (reference, not committed to repo)

The kit lived in `/opt/data/cheip-os-work/t_45f80fdb/` (0001/0007/0008/0009 patches,
wayne-camera-sensor-mtp.dtsi, cam-bringup.sh, cam-dtb-check.py, sensorchk.sh,
config-additions-camera.txt). The repo chain already carries equivalents (0003 instead
of the local 0001); the config additions were merged into config-additions.
