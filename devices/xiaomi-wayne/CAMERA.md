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

## The VFE VBIF: why the write master overflows (patches 0019, 0020)

Evidence: `evidence/camera-capture-2026-12-25/` and PR #41.

What the 2026-12-24 image proved: the whole receive side works. `imx486 1-0010`
→ `msm_csiphy1` → `msm_csid1` → `msm_ispif1` → `msm_vfe0_rdi0`, 30 fps of SOF,
`VIDIOC_STREAMON` accepted. The VFE RDI then takes its register update and its
write master overflows on **every** frame (`VFE_0_IRQ_STATUS_1` bit 9,
`IMAGE_MASTER_0_BUS_OVERFLOW`; 30 times in 5 s on VFE0, 153 in 8 s on VFE1,
sometimes with the bus-error bit 4). No `IMAGE_MASTER_n_PING_PONG` and no
`IMAGE_COMPOSITE_DONE_n` ever arrive, the frame buffer stays empty, and
streamoff ends in `VFE halt timeout` because the write master never idles.
Both VFEs do it, so it is not the VFE0 power domain.

Reading: frames reach the write master and nothing drains them to memory. The
VFE's AXI path does not go straight to the NoC — it goes through a VBIF block
at `0xca40000`, which the vendor device tree maps as the second reg of each VFE
node and the vendor ISP driver programs before every stream:

```
reg = <0xca10000 0x4000>, <0xca40000 0x3000>;
reg-names = "vfe", "vfe_vbif";
vbif-entries = <3>;  vbif-regs = <0x124 0xac 0xd0>;
                     vbif-settings = <0x3 0x40 0x1010>;
```

(`sdm660-camera.dtsi`; trinket and qm215 carry the same `0x124` value.)
`msm_isp47_init_hardware_reg()` writes qos-regs, ds-regs and then vbif-regs
before setting `BUS_CFG = 0x101`. camss has the qos and ds values hardcoded in
`camss-vfe-4-8.c` and they match the vendor ones, but it never maps or programs
the VBIF on `CAMSS_660`: `vfe_res_660` has no `has_vbif`, and
`vfe_vbif_apply_settings()` is only reached from the VFE 4.1 path.

So: `0019` adds the region to `sdm630.dtsi` and to the sdm660-camss binding,
`0020` sets `has_vbif`/`vbif_name` on both `vfe_res_660` entries, selects the
settings per SoC, and applies them from `vfe_set_qos()` in
`camss-vfe-4-8.c` — the hook the VFE 4.1 path already uses.

Ruled out before writing the patch, from the device itself: no SMMU/IOMMU fault
lines anywhere in the ring buffer and an empty `/sys/kernel/debug/iommu/`, so
the buffer IOVA is not being rejected; the VBIF clocks (`vfe_ahb`/`vfe_axi` =
`CAMSS_VFE_VBIF_AHB_CLK`/`CAMSS_VFE_VBIF_AXI_CLK`) are already in
`vfe_res_660` and enabled. Missing interconnect votes (`vfe_res_660` has no
`icc_res`, unlike sm6150) stay a hypothesis for a later patch: it would slow the
path down, not stop it.

Run **51793703419** builds the pair, and the artifact was decoded offline before
the phone is touched: the DTB appended to `xiaomi-wayne-boot.img` carries 15
`reg` entries on `camss@ca00020`, the 15th named `vfe_vbif` at
`0x0ca40000`/`0x3000`, and the `Image` inside the same boot image carries
`VFE: VBIF error %d`, a string only `0020` introduces. That is compiled and
linked, not observed: no frame has completed yet, and the VBIF hypothesis stands
or falls on the next capture.

Acceptance is unchanged: one non-empty `/tmp/cam/frame.raw` of 24,321,024 B
(4032x3016 `SRGGB10P`).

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
