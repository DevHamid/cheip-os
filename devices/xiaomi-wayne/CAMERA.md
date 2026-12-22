# Camera on wayne

Where the camera actually stands, and the shortest honest path to a first frame.

## Hardware

The Mi 6X (wayne) has three camera sensors: **IMX486** as the rear main,
**IMX376** as the rear auxiliary and as the front sensor. (Child investigation,
corroborated by Xiaomi's module records and the upstream camera series; not
measured on this handset.)

## Observations (2026-12-22, kernel 7.2.15-sdm660)

- CAMSS is **running**: `v4l2-ctl --list-devices` reports
  `driver qcom-camss`, `platform:ca00020.camss`; `media-ctl -p -d /dev/media0`
  shows CSIPHY0-2, CSID0-3, ISPIF0-3 and `msm_vfe0_rdi0 -> msm_vfe0_video0`
  (`/dev/video0`).
- **No sensor is in the media graph**: the count of `imx*`/`ov*` entities in
  `media-ctl -p` is **0**, and `/sys/bus/i2c/devices/` has no camera client.
  CCI is present as `i2c-2` and `i2c-3` with nothing on them.
- The kernel config already has the SoC side: `CONFIG_I2C_QCOM_CCI=m`,
  `CONFIG_MEDIA_SUPPORT=m`, `CONFIG_MEDIA_CONTROLLER=y`,
  `CONFIG_VIDEO_V4L2_SUBDEV_API=y`, `CONFIG_V4L2_FWNODE=m`,
  `CONFIG_VIDEO_QCOM_CAMSS=m`, `CONFIG_VIDEOBUF2_DMA_SG=m`.
- Our patch `kernel/0003-arm64-dts-qcom-sdm660-enable-camss-and-cci.patch`
  (`&camss { status = "okay" }; &cci { status = "okay" };`) has done its job:
  both blocks are live.

So the missing piece is **the sensor: driver + board DT**, not the camera
subsystem.

## The path, in order

1. **Do not redo the SoC enablement.** CAMSS and CCI are up.
2. **Take the SDM660 CAMSS fixes first.** Upstream `sdm660-mainline/linux`
   PR [#270](https://github.com/sdm660-mainline/linux/pull/270) addresses the
   top GDSC, ISPIF allocation/reset, CSIPHY rate selection and the CSID2/3 ->
   VFE mapping. Our tree has `CAMSS_660` resources (3 CSIPHY, 4 CSID, 2 VFE)
   but these fixes are **open, not merged** into 7.2.15 - a registered media
   graph does not mean a stream works.
3. **One sensor: rear auxiliary IMX376 on CCI0 -> CSIPHY0 -> CSID0 -> VFE0
   RDI0.** Upstream PR [#267](https://github.com/sdm660-mainline/linux/pull/267)
   carries an `imx376` driver and jasmine DT work and reports raw captures on
   **jasmine** (the Mi A2 twin), not on wayne. Treat it as a candidate series
   to review and rebase, not as a merged driver.
   - `drivers/media/i2c/imx376.c`, `Kconfig` (`VIDEO_IMX376`), `Makefile`.
   - DT shape only (not ready to merge): a `camera@10` child on `&cci_i2c0`
     with `compatible = "sony,imx376"`, the reset GPIO, 24 MHz MCLK, the rails
     from the Wayne module data, and a graph endpoint to CAMSS port 0.
   - `reg = <0x10>` comes from a public IMX376 driver's default address and is
     **not confirmed on this handset** - do not claim I2C detection until the
     sensor binds and reads its ID.
4. **Prove one raw frame before anything else.** Driver binds, `media-ctl -p`
   shows the entity linked to CSIPHY0/CSID0, set the Bayer format and size,
   capture one buffer from the VFE0 RDI0 node with `yavta`. A correctly sized
   non-empty raw buffer is the milestone. It is not a JPEG, not autofocus and
   not proof of the rear main camera.
5. **Only then** rear main IMX486 (CCI1 -> CSIPHY1/CSID1) and front IMX376
   (CCI1 -> CSIPHY2/CSID2, where the CSID2/VFE fix matters). Autofocus
   (DW9763), EEPROM, flash and libcamera integration are separate follow-ups
   and none is needed for a fixed-focus raw still.

## Blocked vs unwritten

- **Unwritten, not blocked:** no `imx376.c` / `imx486.c` in our tree and no
  `VIDEO_IMX376` / `VIDEO_IMX486` symbols. That is an implementation gap.
- **Upstream status:** #267 is a draft, #270 is open. Both are encouraging
  evidence, neither is a merged driver and neither has been tested on wayne.
- **Unmeasured on this unit:** sensor I2C addresses, rail sequencing, CSI lane
  count and link frequency. Copying Xiaomi's downstream DT verbatim is unsafe;
  its naming and rails are inconsistent.

## Risk notes

Wrong reset polarity, rail order, lane count or link frequency leaves the sensor
silent or prevents streaming, and it looks exactly like a missing driver. Change
one thing per build.
