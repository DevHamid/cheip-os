# Mainline MT6765 for xiaomi-angelican

Base: [Linux-Mainline-on-MT6765/linux-mt6765](https://github.com/Linux-Mainline-on-MT6765/linux-mt6765),
commit `00bf501d5d6c2ba18a177b35226c5b0a870431f6` (Linux `7.4.0-rc7`).
This is the same base as the Redmi 9A port in `devices/xiaomi-dandelion/`
(PR #426), which carries 13 dandelion patches. Ten changes of that
series are packaged here unchanged: the SC7A20 accelerometer as patch
`0007` and the other nine as patches `0008` to `0016` (listed below).
The remaining three dandelion patches (DTS, Helitai panel and Novatek
touch) are dandelion-specific and not used here. The v31 test build
applied the same ten changes on top of the packaged tree and booted
(see `PROGRESS.md`, v31).

## Contents

- `mt6765-xiaomi-angelican.dts`: adapted from the patched
  `mt6762g-xiaomi-dandelion.dts` (1529 lines), 1684 lines. Changes for
  angelican:
  - `compatible = "xiaomi,angelican", "mediatek,mt6765"`,
    `model = "Xiaomi Redmi 9C NFC"` and `model = "Redmi 9C NFC"` in `sound`;
  - MT6765G CPU operating points (big 900 to 2301 MHz, little 400 to
    1800 MHz) with no OPP below 0.8 V, as tested on dandelion;
  - panel: on this phone the panel is a Chipone ICNL9911C TDDI (stock LCM
    driver `icnl9911c_vdo_hdp_boe_xinli`, `sys.panel.display =
    ICNL_VDO_HDP_BOE_XINLI`, 720x1600; seen in the stock dmesg and getprop
    logs). Since v22 the node is enabled (`compatible =
    "chipone,icnl9911c"`, `status = "okay"`) and is driven by
    `panel-chipone-icnl9911c.c` (patch 0003). The driver takes reset
    GPIO45 (active low), the two bias rails and the 1.8 V LDO as supplies
    (`vsp-supply = <&lcd_bias_pos>`, `vsn-supply = <&lcd_bias_neg>`,
    `vddi-supply = <&lcd_ldo18>`), backlight enable GPIO154
    (`backlight-gpios`) and DCS 0x51 brightness with the vendor packing
    (0 to 2047, 11 bits over two bytes, 72 % scaling, minimum 14). It is
    a 4-lane RGB888 sync-pulse video-mode panel with a continuous clock,
    `hs_rate = 553998000` (vendor PLL 277 MHz, DDR), 884x1654 totals at
    60 Hz for the visible 720x1600 area. The stock overlay matches
    dandelion for this panel: reset GPIO45, bias on i2c6 at 0x3e with
    enable GPIO168 and GPIO173, and backlight enable GPIO154 (`fragment@2`
    and `fragment@41`). The 1.8 V LCM LDO on GPIO178 is modeled as
    `lcd_ldo18` (`lcm-ldo18`, `regulator-fixed`) with `gpios = <&pio 178
    GPIO_ACTIVE_HIGH>` and `enable-active-high`: `regulator-fixed` ignores
    `enable-gpios` (v22) and gpiolib-of forces the GPIO to active-low
    without `enable-active-high` (v23), so both are needed. `lcd_ldo18`
    and the two bias rails (`lcd-bias-pos`, `lcd-bias-neg`) carry
    `regulator-always-on` since v21j: they also feed the touch side of
    the TDDI, so the panel driver never drops them;
  - touch: touch is the Chipone TDDI part of the same ICNL9911C on SPI3
    (stock driver `CTS-SPIDrv`, firmware `chipone-tddi-truly.bin`, hwid
    `991110`, fwid `9954`, `Longcheer-M505-Xiaomi-C3L`; seen in the stock
    dmesg and last_kmsg logs). The node is `compatible = "chipone-tddi"`
    on `spi3` at 9.6 MHz (stock overlay `fragment@27`: `chipone,irq-gpio`
    GPIO0, `chipone,rst-gpio` GPIO174, 720x1600), with `chipone,irq-gpio =
    <&pio 0 GPIO_ACTIVE_HIGH>`, `chipone,rst-gpio = <&pio 174
    GPIO_ACTIVE_HIGH>`, `chipone,x-res = <720>`, `chipone,y-res = <1600>`,
    `firmware-name = "chipone-tddi-truly.bin"` (informational; the driver
    requests `chipone_firmware.bin`) and `status = "okay"`. The vendor
    `chipone_tddi` driver (built with `CONFIG_TOUCHSCREEN_CHIPONE_TDDI=y`;
    the stock v1.3.17 sources are patch 0005) works on hardware since
    v21j: it reads `hwid 991110`, loads `chipone_firmware.bin` version
    `0231` to SRAM, enters normal mode, reads the firmware data,
    registers `input2` `chipone-tddi` (`/dev/input/event2`) and reports
    real multitouch events on IRQ 15 (`mt-eint`);
  - `simple-framebuffer` (736x1600) is disabled since v22; the
    ICNL9911C panel is the only display output;
  - `bootargs` without `panel_helitai.model=2`, with `loglevel=2`,
    `fbcon=map:0 fbcon=font:TER16x32` and
    `clk_ignore_unused=1 regulator_ignore_unused=1 pd_ignore_unused=1`
    (in v21j and later the effective cmdline is this `/chosen/bootargs`
    from the DTS, not the cmdline passed by LK);
  - battery node notes the uncertain charger block;
  - LK overlay support: the boot DTB is loaded before LK applies the
    stock `dtbo-0.dtb`, so the DTS keeps the stock-style
    `/reserved-memory` layout (six children), the `scp@10500000` node and
    disabled label stubs for the 49 symbols that the overlay's
    `__fixups__` needs (`chosen`, `odm`, `touch`, `mtkfb`, `i2c7` to
    `i2c9`, `gpio`, `lcm-module-list`, ...). The DTB must be built with
    `DTC_FLAGS="-@"` so that `__symbols__` is present. Without the stubs,
    or without `-@`, LK cannot apply the overlay: `fdtoverlay` fails with
    `FDT_ERR_NOTFOUND` and the phone hangs after the flash with no USB
    (v21h, v21i). With them,
    `fdtoverlay -i mt6765-xiaomi-angelican.dtb -o merged.dtb dtbo-0.dtb`
    succeeds (76 root nodes, touch `okay`, 13 `regulator-always-on`
    properties).
  - I2C channel offsets (v28): `mediatek,ch-offset = <0x100>` on
    `&i2c3`, `&i2c4` and `&i2c6` (the stock DT's
    `ch_offset_default`, which selects the AP shadow register bank and
    enables the channel via SMC in `i2c-mt65xx`). `&i2c6` stays
    `status = "disabled"` and the panel bias stays on the `i2c-gpio`
    bus until the hardware i2c6 is tested. Camera nodes are not in this
    DTS: a separate camera patch adds hi1337, i2c2, the CSI PHY
    `num-lanes` and seninf/camsv.
  Taken unchanged from dandelion: charger BQ25601, flash LED, STK3335
  light sensor, SC7A20 accelerometer, audio and vibration. On v26 the
  charger, fuel gauge, audio card and both sensors bind and report; the
  flash LED and vibration were not checked on hardware (see the
  hardware results below and PROGRESS.md).
- `angelican_defconfig`: a copy of
  `devices/xiaomi-dandelion/kernel/config-xiaomi-dandelion.aarch64` saved
  after `olddefconfig` on WSL with GCC 13.3, plus
  `CONFIG_TOUCHSCREEN_CHIPONE_TDDI=y` from v19 and
  `CONFIG_DRM_PANEL_CHIPONE_ICNL9911C=y` from v22 (the only
  angelican-specific options; the remaining difference to dandelion's
  file is GCC 13.3 toolchain options from `olddefconfig`). `ft8756` and
  `hx83102` stay off; `nt36xxx-spi` from the dandelion patches and
  `DRM_PANEL_HELITAI` stay on. The touch driver is built in from the
  patched kernel tree (patch 0005).
- `0000-input-touchscreen-chipone-tddi-rocknix-base.patch`: adds the ROCKNIX chipone_tddi v3.4.3 driver directory (26 508 lines) under `drivers/input/touchscreen/chipone_tddi/` and wires it into `drivers/input/touchscreen/Kconfig` (`source`) and `Makefile` (`obj-$(CONFIG_TOUCHSCREEN_CHIPONE_TDDI)`). Without those two lines `olddefconfig` drops `CONFIG_TOUCHSCREEN_CHIPONE_TDDI` and the driver never builds. Prerequisite for `0005`, which replaces it with the stock vendor v1.3.17 sources. Without this patch, `0005` cannot apply because it is a diff against this base.
- `0001-arm64-dts-mediatek-add-xiaomi-angelican.patch`: adds the new DTS
  (1684 lines) and the `arch/arm64/boot/dts/mediatek/Makefile` entry. It
  goes on top of the 13 dandelion patches. The defconfig is not in the
  patch; copy it to `.config`.
- `0002-powervr-ge8320-mt6765.patch`: the GE8320 `drm/imagination`
  workarounds from Simlalsy's dandelion 7.3.8 patch, adapted to 7.4. It
  adds automatic SLC bypass and MMU page SLC bypass for
  `mediatek,mt6765-gpu` (the GPU node in this DTS already uses that
  compatible), a synchronous MMU flush when jobs are submitted, and a
  500 ms runtime autosuspend delay. It also adds optional
  `core_clk_mhz`, `core_mv`, `active_pm_ms`, `fw_disable_clkgating`,
  `fw_dm_overlap_disable`, `slc_bypass`, `mmu_slc_bypass` and
  `axi_ace_mode` parameters; I pass none of them, so the default is no
  clock or voltage change. The patch does not repeat the 7.3.8
  `pvr_hwrt.c` hunk (7.4 already has the single-macrotile v1 layout) or
  the `pvr_vm_mips.c` `wmb()` hunks (dandelion patch 0011 already has
  them).
- `0003-drm-panel-add-chipone-icnl9911c.patch`: adds
  `drivers/gpu/drm/panel/panel-chipone-icnl9911c.c` (644 lines) and its
  `CONFIG_DRM_PANEL_CHIPONE_ICNL9911C` Kconfig and Makefile entries. It is
  the display side of the Chipone ICNL9911C TDDI: a DRM MIPI-DSI panel
  driver, 4 lanes, RGB888, sync-pulse video mode with continuous clock,
  `hs_rate = 553998000`, 720x1600 at 60 Hz (884x1654 totals), vendor
  `init_setting[]` and suspend tables, reset GPIO45, `vsp`/`vsn`/`vddi`
  supplies, backlight device `panel-icnl9911c` (0 to 2047) on GPIO154
  plus DCS 0x51. The rails stay enabled because they also feed the touch
  side. On the first `prepare` it sends the vendor pre-sleep sequence; it
  reads DCS 0x04 (ID) three times with a 20 ms gap and DCS 0x0A (status)
  and logs the bytes. Since v25 (patch 0004) the MT6765 DSI host decodes
  the responses: 0x04 returns the 3-byte payload and 0x0A returns 0x9c
  (the value the stock ESD check expects). Since v26 the driver also
  polls the panel every 2 s while it is enabled (delayed work, like the
  vendor kworker): it reads DCS 0x0A and expects 0x9c, and on a mismatch
  or read error it recovers by reset, re-sending the vendor init table
  and restoring the backlight level before checking 0x0A again. A mutex
  serialises prepare/enable/disable/unprepare, backlight updates and the
  ESD work. The boolean module parameter `esd_force_fail` (0644,
  `/sys/module/panel_chipone_icnl9911c/parameters/esd_force_fail`) makes
  the next check fail on purpose for testing recovery.
- `0004-drm-mediatek-dsi-fix-dcs-readback-on-mt6765.patch`: makes DCS
  reads work on MT6765. In `mtk_dsi_cmdq()` a read with `mt6765_regs`
  first queues a set-maximum-return-size entry (DCS 0x37, max return
  `min(rx_len, 10)`) and then the read instruction in the same command
  queue (`cmdq_size = 2`), as the stock `DSI_dcs_read_lcm_reg_v2()` does.
  In `mtk_dsi_host_transfer()` the RX buffer is read as four 32-bit words
  with `readl()` like the stock driver; the four raw words are logged
  with `drm_dbg()` (`mt6765 RX words: ...`, `drm_info()` during v25
  bring-up). Without the 0x37 entry the panel answers bytes that do not
  form a valid DSI response (v23/v24). Used since v25.
- `0005-input-touchscreen-chipone-tddi-use-stock-v1.3.17.patch`: replaces
  the dandelion base `drivers/input/touchscreen/chipone_tddi/` (v3.4.3,
  26 508 lines) with the stock vendor v1.3.17 driver from the phone
  vendor kernel (18 files, 7 722 lines, adds `cts_plat_mtk_config.h`).
  That is the driver that works on hardware since v21j: `gpiod_*`
  descriptors for `chipone,irq-gpio`/`chipone,rst-gpio`, fixed 500 us SPI
  header-to-data delay (`CTS_SPI_HDR2DATA_DELAY_US`), `request_firmware()`
  for `chipone_firmware.bin`, and a guard before
  `input_unregister_device(NULL)`. The touchscreen Kconfig/Makefile are
  unchanged (`CONFIG_TOUCHSCREEN_CHIPONE_TDDI=y` builds this directory).

- `0006-iio-light-stk3310-add-stk3335x.patch`: the mainline
  `stk3310` driver writes its own integration-time table index into
  `IT_ALS[3:0]`/`IT_PS[3:0]`. That 16-entry table (185 us to 6.06 s)
  belongs to the STK3310/STK3311; the STK3335-X populated on angelican
  (compatible `sensortek,stk3335`, PDT_ID 0x5f at register 0x3E) only
  accepts indices 0..6 per its datasheet v1.2: `IT_ALS` 0..6 select
  25 ms, 50 ms, 100 ms, 200 ms, 400 ms, 800 ms and 1600 ms, `IT_PS`
  0..6 select 96 us, 192 us, 384 us, 768 us, 1.54 ms, 3.07 ms and
  6.14 ms, and the other values are reserved (observed: ALS data stays
  0). Gains are x1/x4/x16/x64 on the STK3335-X too, so the scale table
  is unchanged. The patch adds a `stk3335_chip_info` selected by the
  `sensortek,stk3335` compatible (and the `stk3335` i2c id) with its
  own ALS and PS integration-time tables, its own
  `*_integration_time_available` strings and `iio_info`, and makes
  read_raw/write_raw/read_avail use the per-chip tables. It also adds
  PDT_ID 0x5f to the known chip ID list so the `new unknown chip id:
  0x5f` message goes away. The other chips keep the original table.
- `0007-iio-st-accel-spi-sc7a20.patch`: adds the Silan SC7A20 to
  `st_accel_spi` (the `silan,sc7a20` compatible and the `sc7a20` SPI id,
  both using `SC7A20_ACCEL_DEV_NAME`, which `st_accel.h` already defines
  in `00bf501d`). The SC7A20 is a LIS3DH clone on SPI3 in this phone and
  the Redmi 9A. On hardware (v31) it registers `iio:device0` = `sc7a20`
  and reports about 1 g on Z. Taken from
  `devices/xiaomi-dandelion/kernel/0007-iio-st-accel-spi-sc7a20.patch`.
- `0008-wifi-fwdl-fullmac-fixes.patch`: Wi-Fi fwdl fullmac fixes (
  `devices/xiaomi-dandelion/kernel/0002-wifi-fwdl-fullmac-fixes.patch`,
  unchanged): lets wifi-fwdl fall back to the built-in patch/RAM code when
  `request_firmware()` fails and register `phy0`/`wlan0`.
- `0009-stp-bt-le-commands.patch`: STP/BT LE fill-in commands (dandelion
  `0005-stp-bt-le-commands.patch`, unchanged).
- `0010-asoc-mt6765-speaker-on-lineout.patch`: MT6765 speaker on lineout
  (dandelion `0006-asoc-mt6765-speaker-on-lineout.patch`, unchanged).
- `0011-mmc-mtk-sd-mt6765-hs400.patch`: mtk-sd HS400 on MT6765
  (dandelion `0008-mmc-mtk-sd-mt6765-hs400.patch`, unchanged).
- `0012-drm-mediatek-dsi-panel-lane-rate.patch`: MediaTek DSI panel lane
  rate (dandelion `0009-drm-mediatek-dsi-panel-lane-rate.patch`,
  unchanged).
- `0013-power-mt6357-fuel-gauge-soc.patch`: MT6357 fuel gauge state of
  charge (dandelion `0010-power-mt6357-fuel-gauge-soc.patch`, unchanged).
- `0014-drm-imagination-flush-mips-page-tables.patch`: PowerVR
  `drm/imagination` flush of the MIPS page tables (dandelion
  `0011-drm-imagination-flush-mips-page-tables.patch`, unchanged).
- `0015-stp-firmware-assert-text.patch`: STP firmware assert text
  (dandelion `0012-stp-firmware-assert-text.patch`, unchanged).
- `0016-debug-earlycon-memcon.patch`: memcon earlycon (dandelion
  `0013-debug-earlycon-memcon.patch`, unchanged); the boot command line
  uses `earlycon=memcon,0x47d60000 memcon_size=0x10000`.
- `APKBUILD`: pmaports package `linux-xiaomi-angelican-mainline` (source
  URL, checksums, firmware copy and packaging steps are in Build below).
- `config-xiaomi-angelican-mainline.aarch64`: the same file as
  `angelican_defconfig` (214 738 B, sha256
  `78d872525cdfe51b0916b95da61c5692f9ce10515f2bc50b6a75c9ab17eaee7b`),
  under the name the APKBUILD expects. It embeds the PowerVR firmware and
  the stock touch firmware
  (`CONFIG_EXTRA_FIRMWARE="powervr/rogue_22.87.104.18_v1.fw chipone_firmware.bin"`,
  `CONFIG_EXTRA_FIRMWARE_DIR="firmware"`) and builds zram in
  (`CONFIG_ZSMALLOC=y`, `CONFIG_ZRAM=y`).
- `wrap-mtk-dtb.py`: wraps a raw FDT (`d00dfeed` magic, totalsize equal to
  the file size) in the 64-byte MediaTek dt_table container (`d7b7ab1e`
  magic: 32-byte header, one 32-byte entry and the raw FDT at offset 64)
  that the bootloader expects; without an output argument it rewrites the
  file in place. Wrapping the raw DTB built here (64 420 B, sha256
  `8bea1e5d9616287980377fe23e4c6bcfb555e16bc834364f4870e9f31abdd6ff`)
  gives 64 484 B, sha256
  `f9c9afb7aabe35ac4a29237b7122792206f0220a64d96bdc0dc90ce1702c5134`,
  byte-identical to the DTB in `boot-mainline-v28.img`.
- `SHA256SUMS`: sha256 of the sources in this folder (patches 0000 to
  0016, `APKBUILD`, `angelican_defconfig`, the config alias, the DTS and
  `wrap-mtk-dtb.py`). The compiled DTB is not committed.

## Build

`build.sh` in the parent folder is the packaged path: it builds
`linux-xiaomi-angelican-mainline` (this folder's `APKBUILD`) and the two
device packages with pmbootstrap.

- Source: GitHub tarball of `linux-mt6765` commit `00bf501d`, saved as
  `linux-xiaomi-angelican-mainline-00bf501d5d6c2ba18a177b35226c5b0a870431f6.tar.gz`,
  SHA-512
  `8c9cdb25bd60416c211dc51ccf6cd8c5270abc5240c3f7266a3be15db35cf5cdd8c91ff9a6e77b8aa279f5586c3c9640227e434f2bf2ac07ebdaf741b9ec5ed3`.
- Config: `prepare()` copies `config-xiaomi-angelican-mainline.aarch64`
  (same content as `angelican_defconfig`) to `.config`.
- Firmware: the config embeds `powervr/rogue_22.87.104.18_v1.fw` and
  `chipone_firmware.bin`
  (`CONFIG_EXTRA_FIRMWARE="powervr/rogue_22.87.104.18_v1.fw chipone_firmware.bin"`,
  `CONFIG_EXTRA_FIRMWARE_DIR="firmware"`). Both files are proprietary and
  not in this repository. For the PowerVR firmware, `build.sh` checks its
  SHA-512
  `f01a4708439c407cbf7704cc4a3f2bdd1ed95c576842e44d8b62d6606d8a4bd5eb57b52b044b6200a166e38b8c27ecd2b91f2f0f4fbdcc279d4f7e015d2ac13c`
  and copies it next to the APKBUILD; `prepare()` checks the same hash,
  copies it to `firmware/powervr/` in the kernel tree and stops if it is
  missing or wrong. For the touch firmware, `build.sh` takes the stock
  `chipone-tddi-truly.bin` from `$CNS_DIR` or
  `~/CheipOS/angelican/firmware-stock/`, checks its SHA-512
  `9932caa19defb288b1d19d3bc03d9b2d3bc0b8e185f1abe59d4a369ebb7ea12c8a95f39de01fdcdf4d517505f2f7c7fc63dcdea8b6ca970c5f4e0d23e7cc7df1`
  and copies it next to the APKBUILD as `chipone_firmware.bin`;
  `prepare()` checks the same hash, copies it to `firmware/` in the
  kernel tree and stops if it is missing or wrong. Since v36 the initramfs
  touch probe loads it before rootfs mount (firmware 0231, "Start device
  successfully" at 5.85 s), so no rebind service is needed.
  `CONFIG_CONSYS_INIT_MT6765=y` also makes the CONNSYS
  init driver (`drivers/misc/consys-init/rom_patches.S`) and wifi-fwdl
  (`wifi_ram_code.S`, `wifi_patch.S`) pull five MT6765 vendor blobs in
  with `.incbin`: `firmware/soc1_0_ram_bt_1_1_hdr.bin`,
  `firmware/soc1_0_ram_wifi_1_1_hdr.bin`,
  `firmware/soc1_0_ram_mcu_1_1_hdr.bin`,
  `firmware/wifi/soc1_0_patch_mcu_1_1_hdr.bin` and
  `firmware/wifi/WIFI_RAM_CODE_soc1_0_1_1.bin`. They are not
  redistributable either and are not in this repository: `build.sh`
  checks their SHA-512 and copies them next to the APKBUILD; `prepare()`
  checks the same hashes, copies them to `firmware/` and `firmware/wifi/`
  in the kernel tree and stops if any is missing or wrong.
- Patches: `prepare()` applies `0000` to `0016` in order (`0000` is the
  ROCKNIX base that `0005` replaces). They apply clean on a fresh
  `00bf501d` tree. Patches `0008` to `0016` are the nine remaining
  dandelion changes from `devices/xiaomi-dandelion/kernel/`, copied
  unchanged: dandelion `0002` to `0008`, `0005` to `0009`, `0006` to
  `0010`, `0008` to `0011`, `0009` to `0012`, `0010` to `0013`, `0011`
  to `0014`, `0012` to `0015` and `0013` to `0016`.
- Build: `make ARCH=arm64 DTC_FLAGS="-@" Image.gz dtbs modules`;
  `DTC_FLAGS="-@"` is needed for `__symbols__` and the LK overlay.
- Package: `dtbs_install` installs the DTB as
  `boot/dtbs/mediatek/mt6765-xiaomi-angelican.dtb` (matching
  `deviceinfo_dtb`), the package installs `Image.gz` as `/boot/vmlinuz`
  and then runs `wrap-mtk-dtb.py` on the installed DTB so it carries the
  64-byte MediaTek container. It does not use `make install`, which
  would also add `vmlinuz-<release>`/`vmlinux-<release>`.
- Boot cmdline: `device/kernel-cmdline.conf` has
  `bootopt=64S3,32N2,64N2 buildvariant=user` like the stock and v28 boot
  headers; the effective cmdline still comes from `/chosen/bootargs` in
  the DTS.
- Note: the tested v28/v29 tree in `mainline-kernel` is `00bf501d` plus
  the 13 dandelion patches from PR #426 and then `0001` to `0006`. Ten
  of those dandelion patches are packaged here unchanged: the SC7A20
  accelerometer as `0007` (dandelion 0007) and dandelion 0002 and
  0005-0013 as `0008` to `0016` (Wi-Fi fwdl fullmac, STP/BT LE fill-in,
  speaker on lineout, mtk-sd HS400, panel lane rate, fuel gauge SoC,
  PowerVR flush, STP assert text, earlycon memcon). Dandelion 0001
  (DTS), 0003 (Helitai panel) and 0004 (Novatek touch) are
  dandelion-specific and not packaged. The v31 test build applied the
  same ten changes on top of the packaged tree and booted (see
  `PROGRESS.md`, v31); they are now part of `mainline/APKBUILD`.

Manual build for tests (patches 0000 to 0016, config and DTB):

```bash
SRC=~/CheipOS/angelican/mainline-kernel
M=~/CheipOS/cheip-os/devices/xiaomi-angelican/mainline
for p in "$M"/00[01][0-9]-*.patch; do patch -p1 -d "$SRC" < "$p"; done
cp "$M/config-xiaomi-angelican-mainline.aarch64" "$SRC/.config"
make -C "$SRC" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
make -C "$SRC" ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j8 DTC_FLAGS="-@" Image.gz dtbs
python3 "$M/wrap-mtk-dtb.py" "$SRC/arch/arm64/boot/dts/mediatek/mt6765-xiaomi-angelican.dtb"
```

## Verified

Hardware boot of the clean build from this folder (v33, 2026-12-30; patches `0000` to `0016`): `Image-v33.gz` 11 663 277 B, sha256 `f5a3c11079c85a420df1a3aefd5d68006c01f73cc2c24d9a3f624e032e16a682`, `boot-mainline-v33.img` sha256 `d4784609d2db74858a3756a5ef53b29d2645c095c21db18ffb4b0bde700a6ba3`; earlycon memcon0, wifi-fwdl (wlan0/phy0), hci0 with LE fill-in, sc7a20, chipone 0231, panel ESD, MMC HS400 and the ALSA card all up (see `../PROGRESS.md`, section v33).

Kernel package built by `build.sh` with pmbootstrap (v34, 2026-12-30; patches `0000` to `0016`, `aarch64-alpine-linux-musl-gcc (Alpine 16.2.0)`, `#1-postmarketOS`, built 23:15:54 UTC): `linux-xiaomi-angelican-mainline-7.4.0-r0.apk` 13 368 965 B, sha256 `27dc6785248e845c575c2a895ff440e37caea9c40ee8b439f20518765f8c869f`; `boot/vmlinuz` 11 501 583 B (gzip, sha256 `1f8d9e2e26d7822c82c654dbb1525de0f72d71c38b0cc84b9e0151e486a78ebc`); `boot/dtbs/mediatek/mt6765-xiaomi-angelican.dtb` 64 484 B, sha256 `f9c9afb7aabe35ac4a29237b7122792206f0220a64d96bdc0dc90ce1702c5134` (byte-identical to the v33 wrapped DTB). The test image `boot-mainline-v34.img` (sha256 `c6aea4608f0e7df1bafc9e75712370825f89c7f6ff6db86cc425aa5ace69932a`) booted on the phone: on the second boot consys-init, wifi-fwdl (wlan0/phy0), hci0, sc7a20, chipone 0231, panel ESD, MMC HS400 and the ALSA card were all up; the first boot of the same image left the MCU not ready (see `../PROGRESS.md`, section v34).

Kernel build of 2026-12-30 (v28) on WSL with `aarch64-linux-gnu-gcc`
13.3.0 (local build tree, same sources as the mainline
tree plus patches 0001 to 0006, the DTS in this folder and
`angelican_defconfig`): release `7.4.0-rc7-mt6765` (SMP PREEMPT), 0
modules in the image.

- `Image` (v28): 29 175 816 B, sha256
  `3bdc002bbbbdc3d77e853f60aacae8a0daaaf1b6acb1da2a8621b009ce0b1528`;
  the config is unchanged from v27 and this Image differs from v27 only in
  the uname build number, timestamp and build-id (30 bytes). Compressed as
  `Image-v28.gz` 11 666 907 B, sha256
  `9b5f72ed43e477a66b7aab47f017e3d4f00097b2797b601cf88a24c932567df2`.
- `mt6765-xiaomi-angelican.dtb` (v28, built from the DTS in this folder
  with `DTC_FLAGS="-@"`): 64 420 B, sha256
  `8bea1e5d9616287980377fe23e4c6bcfb555e16bc834364f4870e9f31abdd6ff`;
  235 `__symbols__` entries covering all 49 overlay fixup symbols, 13
  `regulator-always-on` properties, and `mediatek,ch-offset = <0x100>`
  on i2c3, i2c4 and i2c6.
- `fdtoverlay -i mt6765-xiaomi-angelican.dtb -o merged.dtb dtbo-0.dtb`
  (stock overlay from the MIUI ROM) applies cleanly: 76 root nodes,
  touch node `compatible = "chipone-tddi"` `status = "okay"`.
- The DTB contains `xiaomi,angelican`, `Xiaomi Redmi 9C NFC`,
  `chipone,icnl9911c` (panel, `status = "okay"`, supplies `vsp`/`vsn`/
  `vddi`, `reset-gpios`, `backlight-gpios`), `chipone-tddi`,
  `chipone-tddi-truly.bin`, `lcd_ldo18` with `gpios` and
  `enable-active-high`, and, on the MT6357 RTC node
  (`/soc/pwrap@1000d000/pmic/rtc`), `mode-recovery = <0x10>` and
  `mode-bootloader = <0x2000>`.
- Patches `0001` to `0006` apply clean with `patch -p1` on `00bf501...`
  plus the 13 dandelion patches and reproduce the tested tree
  byte-identical (DTS, Makefile, panel Kconfig/Makefile and driver,
  `mtk_dsi.c`, `chipone_tddi/`, `stk3310.c`). Patch 0002 (unchanged from v21j) was
  checked by reversing it on the tested `drivers/gpu/drm/imagination/`
  files and applying it forward again, byte-identical.
- Boot image `boot-mainline-v28.img` (built, not in this repository):
  67 108 864 B, sha256
  `2159943fc0325c9c6863d5d7db687469551b4ce77788fae6614c1bab9ef6ed91`,
  with `Image-v28.gz`, `dtb-v28.dtb` and
  `initramfs-gadget-v28.cpio.gz` 4 236 317 B, sha256
  `285177a44a7c9b5d1d87b679b7436fb4f6ea8ee28990fa2c4da7e390f494b33c`
  (same initramfs as v21j: rootfs-gadget + stock `chipone-tddi-truly.bin`
  as `/lib/firmware/chipone_firmware.bin` + `/bin/reboot2`).

## Hardware results (2026-12-28/29/30, v15-v28)

Test loop on the phone: Android 10 + Magisk root -> `adb reboot bootloader`
-> WSL `fastboot flash boot` (usbipd attach) -> mainline boots with a USB
ACM gadget console. Restore is the same with the Magisk-patched boot image.

- v15, v16 and v17 boot to a root shell on the gadget console
  (`/dev/ttyGS0`).
- v16: `simple-framebuffer` fb0 at 0x7ef50000 (736x1600x32, fbcon 92x100,
  no backlight). CONSYS init and `wifi-fwdl-fullmac` succeed using their
  built-in ROM patch and RAM code (external `mediatek/consys/*.bin` are
  requested first and missing: "using built-in", non-fatal); phy0/wlan0
  registered; PowerVR firmware loaded. DRM has card0 vgem and card1
  powervr only: no mediatek-drm card until a panel driver attaches to DSI.
  Touch with `nt36xxx-spi` + `novatek_ts_hlt_fw.bin` reads chip id 0x00
  and fails with -6: the touch part is the ChipOne TDDI on SPI3, so the
  Novatek driver is the wrong one. `mt6397-rtc mt6357-rtc` registered as
  rtc0.
- v17: the DTS adds `mode-recovery = <0x0010>` and
  `mode-bootloader = <0x2000>` to the MT6357 RTC node and drops the
  never-used syscon-reboot-mode on the watchdog. With that the kernel
  reboot-mode driver (rtc-mt6397) writes RTC_PDN1 and LK enters fastboot:
  `sync; reboot2 bootloader` (a 2176 B static aarch64 helper in the
  initramfs that calls `reboot(LINUX_REBOOT_MAGIC1, MAGIC2,
  LINUX_REBOOT_CMD_RESTART2, "bootloader")`) reached fastboot 18d1:d00d in
  2.1 s, with no key combo and no /dev/mem helper.
- expdb (LK ring, 20 971 520 B) after v17 (expdb12, 12 sessions): S07
  fastboot 9 ms "[FASTBOOT] reboot to boot loader" (adb reboot bootloader
  from Android, flash of v17), S08 Normal Boot of mainline v17, S09
  fastboot 10 ms with the same line after `reboot2 bootloader` (restore
  flashed). Manual key combo, by contrast, shows "boot mode select takes
  510 ms" and no reboot-to-bootloader line.
- `para` first 64 B can hold "bootonce-bootloader" (left by Android when
  `adb reboot bootloader` is used). LK ignores it: a normal `adb reboot`
  still boots Android with it present.
- Boot image v17 (built, not in this repository): 67 108 864 B, sha256
  `be40002d141fa891954caeb3ab4a24bc8350896cc571f08a8b10f6e15fc63865`:
  kernel `Image.gz`, ramdisk `initramfs-gadget-v17.cpio.gz` 4 104 971 B
  (rootfs-gadget + `lib/firmware/novatek_ts_hlt_fw.bin` + `/bin/reboot2`),
  `dtb-v17.dtb`, header cmdline `bootopt=64S3,32N2,64N2 buildvariant=user`,
  os_version 0x14000167, AVB footer copied from the stock boot image.
- v18: the built-in `chipone_tddi` (`=y` in the same DTS node) did not
  bring up USB or the gadget for more than 1 minute. Key combo to
  fastboot + Android restore + expdb13 (13 sessions) gave no mainline
  evidence (the ATF/aee_wdt_dump PCs were still stock-kernel sessions),
  so the failure was isolated with a module build instead.
- v18m/v18m2 (module, `insmod /chipone_tddi.ko`, `console=ttyGS0`):
  the first module run captured the Oops chain. Root cause: the 7.4
  tree's compat shim `include/linux/of_gpio.h` returns `-ENOSYS` (-38)
  from `of_get_named_gpio()` (legacy API removed in 6.8); the driver
  ignored that failure and later called `input_unregister_device(NULL)`
  (Oops at `input_unregister_device+0x10`, killing PID 1 when built-in).
  Fix: `cts_platform.{c,h}` use `fwnode_gpiod_get_index()` + `gpiod_*`
  (con_id `chipone,irq`/`-rst`/`-cs` matching the DT properties
  `chipone,irq-gpio`/`chipone,rst-gpio`, no DTS change needed),
  `cts_sysfs.c` uses `desc_to_gpio`/`gpiod_get_value`,
  `cts_driver.c` checks `cts_init_platform_data()` and
  `cts_deinit_platform_data()` is NULL-safe. With the fix `insmod`
  returns 0: DT parsed `int gpio 512` (irq 15), `rst gpio 686`, X/Y
  720/1600; `input3` `chipone-tddi` (`event3`); hwid `991110` read
  over SPI; boot mode `5 (SPI-PROG-BOOT/INVALID-BOOT)`, fwid `ffff`;
  IRQ requested; `/sys/class/touchscreen/ICNL9911C`; bound to
  `spi3.0`. At +15 s the firmware work requests `chipone_firmware.bin`,
  fails with -2 (absent from that initramfs) and enters
  `0(IDLE-BOOT)`.
- v19 (built-in, fixed driver, stock `chipone-tddi-truly.bin` 62 012 B
  ver `0231` as `/lib/firmware/chipone_firmware.bin` in the initramfs):
  gadget at 11 s; the driver probes at boot without panic and reads
  `hwid 991110`. At +15 s `Update firmware to sram ver: 0231 size:
  62012`, `fw crc: 0xc8c5f0fb`, SRAM CRC matches. Then `Enter normal
  mode` fails: `CTS-TCS crc error: recv ffff != 8c01 calc`, `Read boot
  mode failed -5`, stays `0(IDLE-BOOT)`, `fw id: 0x00`, reset,
  `Start device successfully`. On SPI `cts_update_firmware()` forces
  `to_flash=false`, so only SRAM was written (no flash write). Android
  was restored after both v19 tests through `reboot2 bootloader` from
  the live gadget console.
- v20 (stock `chipone-tddi-tianma.bin`, 61 864 B, with the v3.4.3 TCS
  driver): the chip still answered `ffff` on the TCS path (CRC error
  `recv ffff != 8c01`). That layer was dropped and the stock v1.3.17
  `chipone_tddi` protocol (7-byte header, CRC16 in normal mode) was
  ported instead.
- v21 to v21g (v1.3.17 driver built-in): v21 probe OK, but the firmware
  work failed to open `/lib/firmware/chipone_firmware.bin` (-2 ENOENT)
  because in 7.4 `filp_open()` from a kworker runs with kthread/init_fs;
  v21b switched `cts_firmware.c` to `request_firmware()` with the bare
  file name. v21b to v21d: SRAM write (62 012 B) and CRC OK, normal
  mode/SRAM-BOOT entered, `Init firmware data` read X (719) but the Y
  read (0x8092) returned `ff ff ff ff` on every attempt. v21e/v21f
  probes showed the chip answers fine from 500 kHz to 4 MHz, and reads
  of 1, 2 and 4 bytes worked; the failure depended on the gap between
  the 7-byte header and the data phase. With logs in between, 0x8092
  passed while 0x8007 still failed. v21g (adaptive 100/300 us delay):
  100 us failed 0x8092, 300 us passed and all remaining `Init firmware
  data` reads passed; `Start device successfully` at 6.5485 s,
  `input2` `chipone-tddi` registered, IRQ 15 requested and fired. At
  32.7 s the kernel disabled `lcd-bias-pos`, `lcd-bias-neg` and
  `lcm-ldo18` at `regulator_init_complete` (the LK cmdline has no
  `regulator_ignore_unused`), the TDDI lost its rails and the touch read
  returned zeros.
- v21h/v21i (clean driver + always-on rails, first DTBs): the driver was
  cleaned up to a fixed 500 us header-to-data delay
  (`CTS_SPI_HDR2DATA_DELAY_US`), and `regulator-always-on` was added to
  `lcd-bias-pos`, `lcd-bias-neg` and `lcm-ldo18`. v21h built the DTB
  without `DTC_FLAGS="-@"` (48 010 B, no `__symbols__`); v21i built it
  with `-@` (60 742 B, 235 symbols) from the mainline-style DTS without
  the overlay symbol stubs. Both flashed and rebooted, and neither
  appeared on USB (no gadget, no Android): LK could not apply the stock
  dtbo overlay. `fdtoverlay dtb-v21i.dtb dtbo-0.dtb` fails with
  `FDT_ERR_NOTFOUND`; the same command on the v21j base succeeds.
- v21j (DTB base with the stock-style reserved-memory, the
  `scp@10500000` node and the 49 overlay symbol stubs, built with
  `DTC_FLAGS="-@"`): `dtb-v21j.dtb` 64 322 B, sha256
  `9810a2c9213654ce0ee912cb39ca38a05422a8a79e99512aa5e98c4d68c1fc90`;
  boot image `boot-mainline-v21j.img` 67 108 864 B, sha256
  `a5d9a04b2200a161d781f79f4a454b1c23ee66457ef805d04a4bdfd01bee7492`,
  with `Image-v21j.gz` (above) and `initramfs-gadget-v21j.cpio.gz`
  4 236 317 B, sha256
  `285177a44a7c9b5d1d87b679b7436fb4f6ea8ee28990fa2c4da7e390f494b33c`
  (rootfs-gadget + stock `chipone-tddi-truly.bin` as
  `/lib/firmware/chipone_firmware.bin` + `/bin/reboot2`). Gadget at
  10.5 s. The effective cmdline is the DTS `/chosen/bootargs`
  (`slot=test earlycon=memcon,0x47d60000 ... loglevel=2 ...
  clk_ignore_unused=1 regulator_ignore_unused=1 pd_ignore_unused=1`),
  not the cmdline LK passes. `dmesg`: probe `hwid 991110`; firmware
  `0231` written to SRAM; `Calc crc from sram` OK; `Enter normal mode`
  SRAM-BOOT; `Init firmware data` complete (X 719, Y 1599, 32x18, Flip
  X, Int LOW ...); `Release firmware`; `Start device successfully` at
  5.846 s. At 31.7 s `regulator: Not disabling unused regulators`;
  `lcd-bias-pos` and `lcd-bias-neg` stay `enabled`. `/dev/input/event2`
  is `chipone-tddi`; IRQ 15 (`mt-eint`, Edge) had fired 18 times at
  boot. Touch test: `dd if=/dev/input/event2 bs=24 count=500` during
  finger swipes gave real `EV_ABS` events (ABS_MT_SLOT, TOUCH_MAJOR,
  ABS_MT_POSITION_X around 0x2e8, ABS_MT_POSITION_Y around 0x30a,
  TRACKING_ID, ABS_MT_PRESSURE, BTN_TOUCH 1/0, SYN_REPORT) and IRQ 15
  rose from 18 to 125. Touch input works on the mainline test kernel;
  the screen itself stayed dark in v21j (no panel driver yet; solved in
  v24 below). Android 10 with Magisk root was restored after the test
  (`boot_completed=1`, `su -c id` = root).
- v22 (panel enabled, first panel driver): the panel node
  (`compatible = "chipone,icnl9911c"`) is `status = "okay"` and uses the
  new `panel-chipone-icnl9911c.c` with
  `CONFIG_DRM_PANEL_CHIPONE_ICNL9911C=y`; `simple-framebuffer` is off.
  `mediatek-drm` creates a card and attaches the panel, but the screen
  stays black. Cause: `lcd_ldo18` used `enable-gpios`, which
  `regulator-fixed` ignores, so GPIO178 was never requested and the
  1.8 V VDDI rail stayed as LK left it.
- v23: `lcd_ldo18` switched to the unnamed `gpios` property, but
  without `enable-active-high`. gpiolib-of forces the regulator-fixed
  GPIO to active-low in that case, so GPIO178 was requested as "out lo
  ACTIVE LOW" and stayed physically low: LDO off, screen still black.
  DCS readback was tried here: `mtk_dsi_recv_cnt()` expects DI-type
  packets and returns 0 bytes; the raw RX buffer showed the panel does
  answer (for 0x0A a `9c` byte is present, for 0x04 bytes like `5d`),
  just not in a layout the host parses.
- v24: `lcd_ldo18` adds `enable-active-high` (with `gpios = <&pio 178
  GPIO_ACTIVE_HIGH>`); `mtk_dsi.c` logs the 16 raw RX bytes (the patch
  0004 of v24, replaced in v25 by the readback fix); the panel driver
  retries the DCS 0x04 read 3 times with a 20 ms gap and the first
  `prepare` sends the vendor pre-sleep table.
  Gadget at 11.0 s, no panic. Supplies `vsp` 5 900 000 uV, `vsn`
  5 900 000 uV, `vddi` 1 800 000 uV; `gpio-178 (regulator-lcd-ldo18)
  out hi`; `lcm-ldo18` users=2, bias rails 5 900 000 uV. DRM connected,
  mode 720x1600, fb0 `mediatekdrmfb`, backlight `panel-icnl9911c`
  (1024 of 2047); fbcon colour framebuffer 45x50 at 6.13 s; touch
  `Start device successfully` at 5.99 s. Raw RX for 0x04:
  `5d5d5d92ce815d5d5d5d5d5d5d5d5d5d`, for 0x0A:
  `9c9c9c47069c9c9c9c9c9c9c9c9c9c9c`; still 0 bytes parsed, the panel
  works without readback. Visual test: brightness 2047, kmsg lines
  `ICNL9911C PRUEBA VISUAL v24 FILA 1/2/3`, `BRILLO AL MAXIMO 2047`,
  `BL_POWER CICLO OK` (bl_power 1 then 0). On the phone the console
  text is visible on the screen and the backlight responds: the
  ICNL9911C panel works on the mainline test kernel. Android 10 with
  Magisk root was restored after the test (`boot_completed=1`,
  `su -c id` = root).
- v25 (DCS readback): I compared the stock `DSI_dcs_read_lcm_reg_v2()`
  with `mtk_dsi.c`: for every read the stock driver queues a
  set-maximum-return-size entry (DCS 0x37, e.g. `0x00033700` for 3
  bytes) before the read instruction, runs both as one command queue,
  reads the four `DSI_RX_DATA` words with `readl()` and takes the
  long-response payload at `read_data + 4`. Patch 0004 now does the same
  for MT6765 reads. Result on the phone: DCS 0x04 returns a long
  response, RX words `1600031c ab5d8180 00000029 00000000`, DI 0x1c,
  word count 3, payload `80 81 5d` (3 bytes, driver log `after reset:
  DCS 0x04 #0 -> 3 bytes: 80 81 5d`); DCS 0x0A returns a short response,
  DI 0x21, data `9c` (driver log `DCS 0x0A -> 9c (expected 9c)`).
  Display stays healthy: DRM connected 720x1600, fb0/card0-2,
  backlight `panel-icnl9911c` 1024 of 2047, `lcm-ldo18` 1 800 000 uV,
  bias rails 5 900 000 uV, GPIO 45/154/161/162/168/173/178 out hi, touch
  `Start device successfully` at 5.85 s, fbcon takes over the console at
  15.23 s, gadget at 11.0 s. The stock `compare_id` expects `00 80 00`
  for 0x04 (both the xinli and tianma drivers); the panel driver only
  logs the ID and does not fail on it. Android 10 with Magisk root was
  restored after the test (`boot_completed=1`, `su -c id` = root).
- v26 (periodic ESD check and recovery): the panel driver runs a delayed
  work every 2 s once the panel is enabled; it reads DCS 0x0A and expects
  0x9c (as the vendor `lcm_esd_check()` does). Result on the phone:
  checks #1/#2/#3 at 3.05/5.10/7.15 s log `ESD check #1: DCS 0x0A -> 9c
  ok` (about 2.05 s apart, as the vendor kworker), and `dsi get 1 byte
  data from the panel address(0xa)` appears every ~2 s with no `failed
  to switch cmd mode` and no timeouts (the host stops video, switches to
  command mode for the read and restarts video). Test hook: after `echo 1
  > /sys/module/panel_chipone_icnl9911c/parameters/esd_force_fail` (the
  parameter exists, default `N`), check #10 at 21.49 s logs `ESD
  force-fail hook set, check #10 treated as failed`, `ESD check #10
  failed: status read error -5, recovering` and `ESD recovery #1 ok` at
  22.36 s (reset, init table, backlight, 0x0A read). A second `echo 1`
  failed check #12 at 26.47 s and recovered in 0.87 s (`ESD recovery #2
  ok`); check #11 in between was normal, so polling continues after a
  recovery. Other state: DRM connected, `/dev/dri/card0` to `card2`,
  `renderD128/129`, `/dev/fb0` `mediatekdrmfb`, backlight
  `panel-icnl9911c` 1024 of 2047, supplies vsp/vsn 5 900 000 uV and vddi
  1 800 000 uV, IRQ 15 `chipone-tddi` (`mt-eint` 0, Edge) registered and
  SPI3 147 interrupts, gadget at 11.1 s. I could not look at the screen
  from the gadget shell nor swipe on the panel; the read-during-video
  path logged no errors. Android 10 with Magisk root was restored after
  the test (`boot_completed=1`, `su -c id` = root).
- v26 extra checks (same image, no rebuild): power, audio and sensors
  nodes already in the DTS. `bq256xx-charger` (bq25601, USB online,
  status Full, health Good, ICHG_MAX 1500000 uA, CV 4368000 uV, input
  limit 2000000 uA, VINDPM 4600000 uV), `bq256xx-battery` (profile CV
  4370000 uV, precharge 180000 uA, termination 240000 uA) and
  `mt6357-battery` (status Full, capacity 100 %, 4446000 uV, 628 uA,
  28.5 C) via the fuel gauge on `5-006b`; thermal zones `soc-thermal`
  33500, `battery-thermal` 28523, `mt6357-battery` 28500. The
  `mt6357-battery: Failed to locate of_node` warning is expected (the
  DTS uses `fuel-gauge`; the two MT6357 gauge drivers are mutually
  exclusive). ALSA card 0 `NFC`, codec `mt6357-sound`, 16 DAIs, two
  playback and two capture PCMs plus control and timer (playback and
  capture not tested; the `early ioremap leak` warning near the probe
  is not audio). `sc7a20` on `spi4.0` (`iio:device0`): x -180, y -4,
  z 1067. `stk3310` on `i2c1` 0x47 (`iio:device3`): illum 0, prox 4;
  driver logs `new unknown chip id: 0x5f` (not in its list, expects
  0x51 for STK3335) and continues. Android 10 with Magisk root restored
  (`boot_completed=1`, `su -c id` = root). Raw logs stay outside the
  repository; summary in PROGRESS.md.
- v27 (2026-12-30, patch 0006): STK3335-X light sensor fix. On v26 the
  proximity side answered (`in_proximity_raw` 4 -> 291/320 when
  `in_proximity_integration_time` was raised to 0.094720/0.378880 s)
  while `in_illuminance_raw` stayed 0 at every integration time: the
  driver writes its own table index into `IT_ALS[3:0]`, and the values
  tried (indices 9 and 13) are reserved on the STK3335-X (datasheet v1.2
  allows only 0..6 = 25 ms..1600 ms for ALS and 96 us..6.14 ms for PS).
  With the old driver the ALS answers once a valid index is written:
  `0.011840` (index 6, chip 1600 ms) at gain x1 gave raw 1 and
  `0.005920` (index 5, chip 800 ms) with scale 0.1 (index 3, chip x64)
  gave raw 34; debugfs regmap dump showed STATE 0x03, ALSCTRL1 0x02,
  PS data 0x0143, ALS data 0x0000, FLAG 0x10 = 0x01. v27 adds patch 0006
  (per-chip STK3335 tables, PDT_ID 0x5f in the known list): on hardware
  `in_illuminance_integration_time` reads the hardware default 0.100000
  and `in_proximity_integration_time` 0.000096; the available lists are
  `0.025000 0.050000 0.100000 0.200000 0.400000 0.800000 1.600000`
  (ALS) and `0.000096 0.000192 0.000384 0.000768 0.001540 0.003070
  0.006140` (PS); writing 0.1 (x64) and 0.8 gives `in_illuminance_raw`
  24 in dim ambient light (0 at the x1/100 ms default), back to
  6.4/0.05 reads 0, `0.001` is rejected, `in_proximity_raw` 4, and
  dmesg has no `unknown chip id` line. Flash 4.3 s, gadget at 11.05 s.
  Android 10 with Magisk root restored (`boot_completed=1`, `su -c id`
  = root). Raw logs in `logs/light-v27/` (outside the repository, C:
  and D: copies); summary in PROGRESS.md.
- v28 (2026-12-30, patch 0001): I2C channel offsets. The stock DT sets
  `ch_offset_default = <0x100>` on i2c2/i2c3/i2c4/i2c6; the mainline
  `i2c-mt65xx` driver uses `mediatek,ch-offset` to select the AP
  shadow register bank (0x100) and calls
  `arm_smccc_smc(MTK_SIP_I2C_CONTROL, ...)` to enable the channel, which
  explains the i2c2/i2c4 `-110` timeouts seen in the earlier camera test.
  The CSI PHY driver also needs `num-lanes` in `mipi_csi0` (2) and
  `mipi_csi2` (4), otherwise `seninf` defers forever on
  `11c14000.phy`. A separate test image `v28cam` (v27 +
  `hi1337-mainline.patch` and `cameras-angelican-dts.patch` + those
  DTS lines + media config) registered `v4l-subdev0 1a040000.seninf`,
  `v4l-subdev1 hi1337 2-0020`, `v4l-subdev2 1a050000.camsv`,
  `video0 1a050000.camsv video stream`, `/dev/media0` and
  `/dev/i2c-2/4`: the camera powers on (mclk 24 MHz, dovdd 1.8 V, avdd
  2.8 V, dvdd 1.1 V), the chip id matches and there are no i2c/SMC errors.
  The base v28 adds only `mediatek,ch-offset = <0x100>` on i2c3/i2c4/
  i2c6 (i2c6 stays disabled, panel bias stays on the i2c-gpio bus; no
  camera nodes). On hardware: flash 4.26 s, gadget at 11.06 s, ESD checks
  #1-#3 `DCS 0x0A -> 9c`, gadget on `musb-hdrc.0`, i2c adapters
  1/3/4/5/7 and no i2c timeout/SMC error. Android 10 with Magisk root
  restored (`boot_completed=1`, `su -c id` = root). Raw logs outside
  the repository: `logs/cam-test/` (v28cam) and `logs/i2c-v28/`
  (v28); summary in PROGRESS.md.
- Note: after an Oops in the gadget shell the tty echoes but no shell
  reads; to recover use Power ~15 s, then Vol- + Power for fastboot.
- Boot image v19 (built, not in this repository): 67 108 864 B, sha256
  `bf54c87e5a01278db19dd45e3101de3f1f24f669ca84321b72a8c8aae74465ef`:
  kernel `Image-v19.gz` 11 699 249 B, ramdisk
  `initramfs-gadget-v19.cpio.gz` 4 236 376 B, `dtb-v19.dtb`, header
  cmdline `bootopt=64S3,32N2,64N2 buildvariant=user`, os_version
  0x14000167, AVB footer copied from the stock boot image.

## Open items

- DCS readback on MT6765 works since v25 (patch 0004): 0x04 returns the
  long response payload `80 81 5d` and 0x0A returns `0x9c`. The stock
  `compare_id` for the xinli and tianma drivers expects `00 80 00` for
  0x04; I could not confirm why this panel answers `80 81 5d`, so the
  panel driver only logs the ID and does not fail on it. Periodic ESD
  check and recovery work since v26 (patch 0003): DCS 0x0A every 2 s,
  reset + init table + brightness on failure, tested with the
  `esd_force_fail` hook. Not checked yet: how the short video stop for
  each read looks on the physical panel (possible brief flicker every
  2 s) and a recovery after a real panel fault (only the forced path was
  tested).
- Touch works on the mainline test images since v21j and the driver is
  in patch 0005. The touch node was checked against the stock
  `dtbo-0.dtb` overlay (decompiled): `chipone,irq-gpio` = GPIO0 flags 0,
  `chipone,rst-gpio` = GPIO174, x-res 720, y-res 1600, SPI max frequency
  9.6 MHz and reg 0, identical to the touch node in
  `mt6765-xiaomi-angelican.dts` (IRQ stamped as GPIO0 / gpio 512, irq
  15). Still to do: a longer touch session with finger swipes to confirm
  the multitouch coordinates are oriented as expected on the 720x1600
  panel.
- External CONNSYS/wifi firmware and `regulatory.db` are optional so far
  (the built-in patch/RAM code works).
- Charger, PMIC and GPIO nodes: the stock overlay merge and the v26
  driver checks are done for the charger (BQ25601), fuel gauge
  (MT6357), audio codec, light sensor (STK3335) and accelerometer
  (SC7A20); since v27 (patch 0006) the light sensor ALS responds too
  (raw 24 at x64 and 800 ms in dim ambient light; the absolute lux
  scale is the upstream driver table and was not calibrated against a
  lux meter). Still unchecked on hardware: a real charge/discharge, OTG
  vbus, audio playback/capture, microphone, flash LED and vibration.
- Camera and I2C: since v28 the base DTS has `mediatek,ch-offset =
  <0x100>` on i2c3/i2c4/i2c6 (stock `ch_offset_default`), which makes
  `i2c-mt65xx` use the AP shadow register bank and enable the channel
  through SMC. In the separate v28cam test (the hi1337 driver and
  camera DTS plus media config) i2c2/i2c4 transfers worked and hi1337
  2-0020, seninf and camsv1 registered (`/dev/media0`, `/dev/video0`);
  the CSI PHYs also need `num-lanes` (`mipi_csi0` 2,
  `mipi_csi2` 4) from the camera patch. Full RAW capture, lane routing,
  ISP/demosaic, the front HI556/depth OV02B, EEPROM and AF are still
  pending or not ported. i2c6 has `ch-offset` now but stays disabled;
  the panel bias remains on the i2c-gpio bit-bang and the hardware bus was
  not tested.
- Display and touch work in the mainline test kernel since v21j/v22 and in
  Cheip OS since v35: `cheip-shell` reaches the UI menu on the ICNL9911C
  panel with the Slint software renderer. Since v36 the stock touch
  firmware is embedded in the kernel and the initramfs probe loads it at
  cold boot (firmware 0231, "Start device successfully" at 5.85 s); the
  old `angelican-touch-rebind` service is gone. Wi-Fi and Bluetooth were
  tested in Cheip OS and work. Still missing: Mesa PowerVR userspace for
  the GE8320 (Mesa `pvr` 26.3.3 and current main have no entry for BVNC
  22.87.104.18; `pvr_device_info_init` returns `-ENODEV`).

## v35 Cheip OS boot image (2026-12-31)

- The pmbootstrap `boot.img` (kernel 11 501 583 B, ramdisk 9 494 708 B,
  sha256 `661d0c42fc94f8269767e6e7917c14b1432a7f48dfebe506f8cca5d1001e8f79`)
  has no AVB tail and does not boot on this LK (the phone loops at the
  Redmi logo).
- Working recipe: `magiskboot unpack -n -h boot-mainline-v34.img` (keeps
  the v34 header, kernel, DTB and AVB footer from the stock boot image),
  replace `ramdisk.cpio` with the untouched pmOS initramfs, set the header
  cmdline to `quiet splash plymouth.ignore-serial-consoles
  plymouth.prefer-fbcon bootopt=64S3,32N2,64N2 buildvariant=user
  pmos_boot_uuid=8caca4c2-d0bc-42ba-981c-0e72c2e52bcd
  pmos_root_uuid=e0cc0d31-70bf-4a0f-b6bf-36a4361aadca
  pmos_rootfsopts=defaults watchdog.handle_boot_enabled=1` and repack
  with `magiskboot repack -n`. Output `boot-cheip-normal2.img`
  67 108 864 B, sha256
  `7042bc4ace2ae02be8261fe98373e54e5aafc2b68b9402f50cfadb672420b19e`.
- `build.sh` step 6 builds the same image: with `STOCK_BOOT` set to the
  stock `boot.img` from the MIUI fastboot ROM it adds the stock AVB tail
  and `os_version`, appends `watchdog.handle_boot_enabled=1` and pads to
  64 MiB; `$OUT/boot-cheip.img` is byte-identical to
  `boot-cheip-normal2.img` for the v35 export.
- Cold-boot test (reboot 2026-12-31T01:17:05Z): SSH answered at uptime
  about 21 s; `angelican-touch-rebind` rebinds `spi3.0` at 17.4 s and
  the driver prints firmware 0231 and "Start device successfully" at
  17.6 s.
- The DTS `bootargs` no longer sets `watchdog.handle_boot_enabled=0`
  (removed in the DTS and patch 0001); the boot image header cmdline sets
  `watchdog.handle_boot_enabled=1`.
- Flashed to `boot` together with the pmbootstrap rootfs
  `xiaomi-angelican.img` (sha256 `f2119f89...`) in `userdata`; the
  phone reaches the Cheip UI menu on the Chipone ICNL9911C panel (720x1600)
  with the Slint software renderer, touch works once the stock
  `chipone_firmware.bin` is loaded, and USB networking/SSH work. See
  `PROGRESS.md` (v35) for details and pending items.

## v36 Cheip OS image (2026-12-31)

- Kernel package `linux-xiaomi-angelican-mainline-7.4.0-r0.apk`
  (13 430 685 B, sha256
  `81335cca6fe004d687cb0edde60bdf726d67a27367b607bc953936b2865fb2ce`),
  built 12:31:37 UTC with Alpine GCC 16.2.0 from the config above:
  `boot/vmlinuz` 11 563 768 B, sha256
  `3a74bb640f74c50d57b57ed6e31ce5d7ef8e7bb22bf440ed952d214d3184733c`;
  `initramfs` 9 494 830 B, sha256
  `c97812202c3b13e68ef58068041495b4a2aa2938bb68e306f5df3b6996f64f33`;
  `boot/dtbs/mediatek/mt6765-xiaomi-angelican.dtb` 64 452 B, sha256
  `9c5b2cf9c972a69dd64829950a450fa1511869278e7347a5d8f5a71cb45819fb`.
  `vmlinuz` contains the built-in firmware names
  `powervr/rogue_22.87.104.18_v1.fw` and `chipone_firmware.bin`.
- `cheip-device-xiaomi-angelican` 0.1-r2 (3 177 B) adds
  `cheip-device-xiaomi-angelican.post-upgrade` with the same content as
  `.post-install`: `angelican-cpu-governor` moved from `boot` to
  `default`, `polkit` and `modemmanager` removed from `default`
  (D-Bus activated on demand) and the old touch rebind service removed
  from `default`. apk-tools 3 does not run `.post-install` on an
  upgrade, hence the separate `.post-upgrade` script.
- `build.sh` now also copies the stock touch firmware as described in
  Build (Firmware), and the two kernel configs set `CONFIG_ZSMALLOC=y`
  and `CONFIG_ZRAM=y`.
- Exported images flashed on 2026-12-31: `boot-cheip.img` 67 108 864 B,
  sha256 `91abe0d6abab638ce2b9b8dfc3f8ddbae8eb12ac806f84c2ffbd021f2080973f`;
  `xiaomi-angelican.img` 2 014 314 496 B, sha256
  `0a3b2e8535d87517a6e14bf488b981d1ca33daa9fdf234ae7e8836c5e66c0604`.
  Flash times: boot 4.23 s, userdata 91.56 s; `fastboot reboot` at
  12:41:31 UTC. Ping answered at 12:41:46 UTC (15 s), SSH at 12:41:58 UTC
  (uptime 19.8 s). dmesg: touch firmware 0231 loaded at 5.602 s, "Start
  device successfully" at 5.849 s, rootfs mounted at 6.787 s; after touch
  IRQ 15 had 58 events. `/proc/swaps` shows `/dev/zram0` 1 048 572 KiB,
  priority 100, compressor `lzo-rle` (`cheip-shell` sets zram up itself;
  `postmarketos-zram-swap` reports stopped). No failed service in
  `rc-status --all`; cpu0 to cpu7 on `performance`; `cheip-shell` on
  the software renderer; Wi-Fi and Bluetooth work. See `../PROGRESS.md`
  section v36 and `../logs/README.md`.

## v37 Cheip OS image (2026-12-31)

- Kernel package `linux-xiaomi-angelican-mainline-7.4.0-r0.apk`
  (13 430 668 B, sha256
  `4f20b1e04b56eb00e4c3a4db9ced1fdbad07ad20484268a9f03edb1ca3a9c5df`),
  built 13:04:09 UTC with Alpine GCC 16.2.0 from the unchanged config:
  `boot/vmlinuz` 11 563 768 B, sha256
  `1872673862ff8194d1a60d812bb3dde84debe97e8dab76ca1610c3be66cd0112`;
  `initramfs` 9 494 830 B, sha256
  `c97812202c3b13e68ef58068041495b4a2aa2938bb68e306f5df3b6996f64f33`
  (same as v36); `boot/dtbs/mediatek/mt6765-xiaomi-angelican.dtb` 64 452 B,
  sha256 `9c5b2cf9c972a69dd64829950a450fa1511869278e7347a5d8f5a71cb45819fb`
  (same as v36). `vmlinuz` contains the built-in firmware names
  `powervr/rogue_22.87.104.18_v1.fw` and `chipone_firmware.bin`.
- `cheip-device-xiaomi-angelican` 0.1-r3 (3 298 B, sha256
  `9950b9874085fe56f703b8db598e694866edee391670bd493bc11f65c17fcce9`)
  adds `rc-update -q del postmarketos-zram-swap default` to
  `.post-install` and `.post-upgrade`. The postmarketOS zram service
  failed to start because its `zramstart` asks for `zstd` and the built-in
  zram only offers `lzo-rle` and `lzo`; `cheip-shell` sets up `/dev/zram0`
  itself, so the service is no longer enabled. No other change since v36.
- Exported images flashed on 2026-12-31: `boot-cheip.img` 67 108 864 B,
  sha256 `967f8fbab9f22d8564c05a343bde4eff0215df0600cfb489e03a229b7cb74f56`;
  `xiaomi-angelican.img` 2 014 314 496 B, sha256
  `84b286b3e0f7449fee669aa3b61ed3e3b087f8f2cbbfb1690065c5e353ede402`.
  Flash times: boot 4.28 s, userdata 91.71 s; `fastboot reboot` at
  13:24:59 UTC. Ping answered at 13:25:15 UTC (16 s), SSH at 13:25:25 UTC
  (20 s, uptime 19.0 s). dmesg: touch firmware 0231 at 5.602 s, "Start
  device successfully" at 5.841 s, rootfs mounted at 6.653 s, switching
  root at 6.738 s. `rc-status --all` has no `postmarketos-zram-swap` entry
  and no failed service; `/proc/swaps` shows `/dev/zram0` 1 048 572 KiB,
  priority 100, compressor `lzo-rle`; cpu0 to cpu7 on `performance`;
  `cheip-shell` on the software renderer; Wi-Fi and Bluetooth work. See
  `../PROGRESS.md` section v37 and `../logs/README.md`.
