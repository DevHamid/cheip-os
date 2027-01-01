# Camera on wayne

Where the camera actually stands, and the shortest honest path to a first frame.

## Hardware

The Mi 6X (wayne) has three camera sensors: **IMX486** as the rear main,
**IMX376** as the rear auxiliary and as the front sensor. (Child investigation,
corroborated by Xiaomi's module records and the upstream camera series; not
measured on this handset.)

| slot (DT `cell-index`) | position | part | CCI bus | CSIPHY / CSID | MCLK | reset | VANA / VDIG |
|---|---|---|---|---|---|---|---|
| 0 | rear auxiliary, 20 MP | IMX376 | `cci_i2c0` | 0 / 0 | MCLK0, tlmm 32 | tlmm 48 | tlmm 46 (2.8 V) / pm660l gpio 3 (1.35 V) |
| 1 | **rear main**, 12 MP | IMX486 | `cci_i2c1` | 1 / 1 | MCLK3, tlmm 35 | tlmm 52 | tlmm 51 (2.8 V) / pm660l gpio 4 (1.2 V) |
| 2 | front, 20 MP | IMX376 | `cci_i2c1` | 2 / 2 | MCLK1, tlmm 33 | tlmm 47 | tlmm 46 (2.8 V) / pm660l gpio 3 (1.35 V) |

Rear main is slot **1**, not slot 0: the vendor DT numbers the 20 MP auxiliary
module first, so "camera@0 = main" wires the wrong CSIPHY/CSID/mclk.

## Observations (2026-12-22, kernel 7.2.15-sdm660) — superseded, kept for the record

- CAMSS was **running**: `v4l2-ctl --list-devices` reported
  `driver qcom-camss`, `platform:ca00020.camss`; `media-ctl -p -d /dev/media0`
  showed CSIPHY0-2, CSID0-3, ISPIF0-3 and `msm_vfe0_rdi0 -> msm_vfe0_video0`
  (`/dev/video0`).
- **No sensor was in the media graph**: the count of `imx*`/`ov*` entities in
  `media-ctl -p` was **0**, and `/sys/bus/i2c/devices/` had no camera client.
  CCI was present as `i2c-2` and `i2c-3` with nothing on them. At that moment
  the tree had neither a sensor driver nor sensor DT nodes — that was the gap,
  not the camera subsystem.

## 2026-12-27: no DT/config patch is needed — the observed log is a pre-0009 DTB

Checked against `origin/main` on 2026-12-27:

- **Config** — `devices/xiaomi-wayne/kernel/config-additions` sets
  `CONFIG_VIDEO_QCOM_CAMSS=y`, `CONFIG_I2C_QCOM_CCI=y`, `CONFIG_VIDEO_IMX376=y`,
  `CONFIG_VIDEO_IMX486=y`, `CONFIG_V4L2_CCI_I2C=y` (selected by 0008). The
  kernel's own `arch/arm64/configs/sdm660_defconfig` only has
  `CONFIG_VIDEO_QCOM_CAMSS=m`; the pmOS build uses the appended additions.
  No ov/s5k/imx586 symbol is enabled (nor needed: wayne has no such part).
- **DT** — `0009` adds the three sensor nodes with `vana`/`vcore`/`vio`
  rails, MCLK, reset, pinctrl and 4-lane endpoints to csiphy0/1/2, and adds
  `vdda-supply` / `vdd_sec-supply` to `&camss`. Decoding the appended DTB of
  the published `ports` boot image (`xiaomi-wayne-boot.img`, kernel
  `7.2.15-sdm660 #3-xiaomi-wayne Sat Dec 26 09:46:16 UTC 2026`) shows
  `camss@ca00020` with `vdda-supply`/`vdd_sec-supply` and the three
  `camera@1a` / `camera@10` / `camera@1a` nodes on `cci@ca0c000`.
- **Driver** — the kernel `Image` in that boot image embeds the
  `sony,imx486` / `sony,imx376` match tables and IKCONFIG reports
  `CONFIG_VIDEO_IMX376=y`, `CONFIG_VIDEO_IMX486=y`, `CONFIG_VIDEO_QCOM_CAMSS=y`,
  `CONFIG_I2C_QCOM_CCI=y`.

`qcom-camss ... supply vdda not found, using dummy regulator` (CSID resources in
`csid_res_660` look up `vdda`/`vdd_sec` on `camss->dev`) therefore identifies a
DTB predating `0009` (the installed boot partition, built before 0009); it is
not a missing-supply bug in main. `fastboot boot` is RAM-only, so a reboot
returns to the old installed image. The Dec 25 capture run already showed all
three sensors bound (`imx486: 1-0010`, `imx376: 0-001a 1-001a`) and the
pipeline streaming up to the VFE write-master overflow addressed by `0024`.
Boot an image built from main at or after `0024` before reading the camera
graph.

## State at 2026-12-24: driver + board DT are in the tree

The gap above is closed on `main`, and the stack is built **into the kernel**
rather than as modules — the rootfs on p61 is read-only through dm-verity, so
only a boot image can carry new code:

- `kernel/0007-media-qcom-camss-fix-streaming-on-sdm660.patch` — CAMSS_TOP
  GDSC, ISPIF allocation for VFE 4.8, CSIPHY rate/settle, CSID mapping (port of
  upstream `sdm660-mainline/linux` PR #270, still open upstream).
- `kernel/0008-media-i2c-add-imx376-and-imx486-drivers.patch` — new
  `drivers/media/i2c/imx376.c` and `imx486.c` plus `VIDEO_IMX376` /
  `VIDEO_IMX486` (port of upstream PR #267, still open; tested by its author on
  jasmine, not on wayne).
- `kernel/0009-arm64-dts-qcom-jasmine-add-camera-sensors.patch` on top of
  `kernel/0003-arm64-dts-qcom-sdm660-enable-camss-and-cci.patch` — the three
  sensor nodes with their rails, MCLK, reset GPIOs, pinctrl and CSIPHY
  endpoints. `sdm660-xiaomi-wayne.dts` includes the jasmine file, so wayne gets
  them too.
- `kernel/config-additions` — `CONFIG_VIDEO_QCOM_CAMSS=y`, `CONFIG_I2C_QCOM_CCI=y`,
  `CONFIG_VIDEO_IMX376=y`, `CONFIG_VIDEO_IMX486=y` and the media core they need,
  all `=y`.

Build evidence (2026-12-24): the boot image from `port-images.yml` run
51100950609 was decoded offline. Its DTB carries `camss@ca00020` and
`cci@ca0c000` `status = "okay"`, the three CSIPHY endpoints (4 data lanes) and
the three sensor nodes — `sony,imx376` at `0x1a` on CCI0 (rear auxiliary),
`sony,imx486` at `0x10` on CCI1 (rear main), `sony,imx376` at `0x1a` on CCI1
(front) — with the eeproms at `0x58`, `0x50`, `0x51`. The kernel `Image` in the
same boot image contains the `sony,imx486` / `sony,imx376` match strings, i.e.
both drivers are really built in. **Nothing on the phone has been measured
yet** — the device's sshd stopped completing its banner on 2026-12-24, so no
probe and no frame is claimed here.

## The path, in order

1. **Boot an image from a run at or after 51100950609** (`fastboot boot`, no
   partition write). Older `#N` builds have no sensor driver in them and would
   show the pre-driver state, not a probe failure.
2. **Read the probe result from dmesg.** The drivers are silent on success, so
   the signal is the absence of their own failure lines:
   - `imx486 3-0010: chip id mismatch: 486!=...` or `failed to read chip id 486`
     (`imx486.c:912,918`) means the sensor did not answer on that address — try
     the alternate address noted in the DTS comment (`0x1a` for the IMX486,
     `0x10` for the IMX376);
   - `camss ca00020.camss: Failed to register async subdev nodes: -517`
     (`camss.c:5487`) means an endpoint is declared but no sub-device ever
     completes it (an `-EPROBE_DEFER` loop);
   - `failed to get regulators` / `input clock frequency must be 24000000 Hz` /
     `link-frequencies must list ...` are the DTS-side probe failures.
   Positive checks: `ls /sys/bus/i2c/drivers/imx486/` shows `3-0010` bound,
   `/sys/bus/i2c/devices/` shows `2-001a`, `3-0010`, `3-001a`, and
   `media-ctl -p -d /dev/media0` lists the sensor entity linked to `csiphy1`.
3. **Prove one raw frame.** Set the Bayer format on the link, then capture one
   buffer from `msm_vfe0_rdi0` (`/dev/video0`) with `yavta`. A correctly sized
   non-empty raw buffer is the milestone. It is not a JPEG, not autofocus and
   not proof of the rear main camera.
4. **Then** the other two slots, and separately autofocus (DW9763), EEPROM,
   flash and libcamera integration.

## Blocked vs unwritten

- **No longer unwritten:** the drivers and the board DT are in the tree and in
  the built image (evidence above).
- **Unverified on hardware:** the probe itself, the I2C addresses (the drivers'
  documented defaults, not measured here), rail sequencing, and whether the
  CSIPHY rate fixes from PR #270 are enough to stream on wayne.
- **Upstream status:** #267 and #270 are open, not merged; the ports here are
  ours to maintain until they land.

## Risk notes

Wrong reset polarity, rail order, lane count or link frequency leaves the sensor
silent or prevents streaming, and it looks exactly like a missing driver. Change
one thing per build. The rails are `regulator-fixed` switched by GPIO; GPIO 51 is
the rear-main VANA enable in the vendor DT and is also muxed as a "standby" pin
by the rear-aux pinctrl state there — do not copy that inconsistency.

## 2026-12-28 — why the graph had no links (async notifier root cause)

OBSERVATION on the 0.6.46 image (`7.2.15-sdm660`), read-only plus dynamic
debug, no flash:

- `/dev/media0` showed `msm_csiphy0/1/2` pad0 with no incoming link, and
  `imx486 1-0010` / `imx376 1-001a` / `imx376 0-001a` with 0 links; no
  `/dev/v4l-subdev*` existed. All three sensors were bound to their drivers.
- `file v4l2-async.c +p` and `file camss.c +p`, then unbind/bind each sensor:

  ```
  qcom-camss ca00020.camss: v4l2-async: 1-0010 bound (ret 0)
  qcom-camss ca00020.camss: v4l2-async: 1-001a bound (ret 0)
  qcom-camss ca00020.camss: v4l2-async: 0-001a bound (ret 0)
  imx486 1-0010: v4l2-async: fwnode match: need .../camera@10,
                  trying .../camera-lens@e
  imx486 1-0010: v4l2-async: direct match not found
  ```

  The CAMSS notifier itself bound all three sensors, but never printed
  `v4l2-async: complete`.

Root cause: `v4l2_async_nf_parse_fwnode_sensor()` turns the sensors'
`lens-focus = <&cam_rear_vcm>` / `<&cam_rear2_vcm>` properties into async
connections on each sensor's **subdev notifier**, and
`v4l2_async_nf_can_complete()` returns false for the CAMSS notifier while any
bound sensor's subdev notifier still has a waiting connection. The VCM nodes
are `dongwoon,dw9763` / `dongwoon,dw9768`; `drivers/media/i2c/dw9768.c`
matches `dongwoon,dw9768`, but `CONFIG_VIDEO_DW9768` was not enabled in
`kernel/config-additions`, so the lens never registered a subdev and the
connection waited forever. Hence `camss_subdev_notifier_complete()` never ran:
no sensor->csiphy links, no `/dev/v4l-subdev*`.

Fix: `CONFIG_VIDEO_DW9768=y` in `kernel/config-additions` (the DT already
supplies `vin-supply` and `vdd-supply`, which is what the driver asks for).
Still unverified until a build is flashed: that the VCM probes and the
notifier completes (expect `v4l2-async: complete` and `/dev/v4l-subdev0..N`).
