# Mainline MT6765 for xiaomi-angelican

Base: [Linux-Mainline-on-MT6765/linux-mt6765](https://github.com/Linux-Mainline-on-MT6765/linux-mt6765),
commit `00bf501d5d6c2ba18a177b35226c5b0a870431f6` (Linux `7.4.0-rc7`).
This is the same base and the same 13 dandelion patches as the Redmi 9A
port in `devices/xiaomi-dandelion/` (PR #426). I did not copy those patches
here; the kernel package notes for them are in
`devices/xiaomi-dandelion/kernel/`.

## Contents

- `mt6765-xiaomi-angelican.dts`: adapted from the patched
  `mt6762g-xiaomi-dandelion.dts` (1529 lines), 1664 lines. Changes for
  angelican:
  - `compatible = "xiaomi,angelican", "mediatek,mt6765"`,
    `model = "Xiaomi Redmi 9C NFC"` and `model = "Redmi 9C NFC"` in `sound`;
  - MT6765G CPU operating points (big 900 to 2301 MHz, little 400 to
    1800 MHz) with no OPP below 0.8 V, as tested on dandelion;
  - panel disabled: on this phone the panel is a Chipone ICNL9911C TDDI
    (stock LCM driver `icnl9911c`, `sys.panel.display =
    ICNL_VDO_HDP_BOE_XINLI`, 720x1600; seen in the stock dmesg and getprop
    logs). There is no mainline driver for it yet. The node is
    `compatible = "chipone,icnl9911c"`, `status = "disabled"`;
    `panel-chipone-icna35xx.c` is for other Chipone parts (ICNA3512,
    ICNA3520). The stock overlay matches dandelion for this panel: reset
    GPIO45, bias on i2c6 at 0x3e with enable GPIO168 and GPIO173, and
    backlight enable GPIO154 (`fragment@2` and `fragment@41`). The 1.8 V
    LCM LDO on GPIO178 is modeled as `lcd_ldo18` (`lcm-ldo18`). Since v21j
    that regulator and the two bias rails (`lcd-bias-pos`,
    `lcd-bias-neg`) carry `regulator-always-on` so they stay enabled while
    there is no panel driver (otherwise the kernel turns them off at
    `regulator_init_complete`);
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
    `chipone_tddi` driver (part of the mainline MT6765 tree, built with
    `CONFIG_TOUCHSCREEN_CHIPONE_TDDI=y`) works on hardware in v21j with
    two fixes applied to the driver sources: GPIO descriptors instead of
    the removed legacy `of_get_named_gpio()` (v18) and a fixed 500 us
    delay between the SPI header and data phase
    (`CTS_SPI_HDR2DATA_DELAY_US` = 500 in `cts_platform.c`, v21h). The
    driver reads `hwid 991110`, loads `chipone_firmware.bin` version
    `0231` to SRAM, enters normal mode, reads the firmware data,
    registers `input2` `chipone-tddi` (`/dev/input/event2`) and reports
    real multitouch events on IRQ 15 (`mt-eint`). The driver fixes are in
    my local build tree and are not part of the patches in this folder;
  - `simple-framebuffer` (736x1600) stays enabled as the only output;
  - `bootargs` without `panel_helitai.model=2`, with
    `clk_ignore_unused=1 regulator_ignore_unused=1 pd_ignore_unused=1`
    (in v21j the effective cmdline is this `/chosen/bootargs` from the
    DTS, not the cmdline passed by LK);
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
  Taken unchanged from dandelion and still to check on angelican: charger
  BQ25601, flash LED, STK3335 light sensor, SC7A20 accelerometer, audio and
  vibration.
- `angelican_defconfig`: a copy of
  `devices/xiaomi-dandelion/kernel/config-xiaomi-dandelion.aarch64` saved
  after `olddefconfig` on WSL with GCC 13.3, plus
  `CONFIG_TOUCHSCREEN_CHIPONE_TDDI=y` from v19 (the only
  angelican-specific option). The panel driver is still not built
  (`ft8756` and `hx83102` are off; `nt36xxx-spi` from the dandelion
  patches stays on, and `chipone_tddi` is built in from the patched
  kernel tree). The rest of the difference to dandelion's file is only
  GCC 13.3 toolchain options from `olddefconfig`.
- `0001-arm64-dts-mediatek-add-xiaomi-angelican.patch`: adds the new DTS
  (1664 lines) and the `arch/arm64/boot/dts/mediatek/Makefile` entry. It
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

## Build

The config embeds proprietary firmware in the kernel image, so these files
must be in `firmware/` inside the kernel tree (they are not in this repo):

- `firmware/soc1_0_ram_bt_1_1_hdr.bin`, `soc1_0_ram_wifi_1_1_hdr.bin`,
  `soc1_0_ram_mcu_1_1_hdr.bin` (MT6765 CONNSYS, same files as dandelion
  uses from the phone vendor partition);
- `firmware/wifi/WIFI_RAM_CODE_soc1_0_1_1.bin`,
  `firmware/wifi/soc1_0_patch_mcu_1_1_hdr.bin`;
- `firmware/powervr/rogue_22.87.104.18_v1.fw` (PowerVR GE8320, from
  Imagination's `linux-firmware`).

With `O=...` the assembler looks for `firmware/` in the output directory,
so link or copy it there too. The DTB target needs `DTC_FLAGS="-@"`, or
the DTB has no `__symbols__` and LK cannot apply the stock overlay.

```bash
cd ~/CheipOS/angelican/mainline-kernel
for p in /tmp/dand/devices/xiaomi-dandelion/kernel/00*.patch; do patch -p1 < $p; done
patch -p1 < ~/CheipOS/cheip-os/devices/xiaomi-angelican/mainline/0001-arm64-dts-mediatek-add-xiaomi-angelican.patch
patch -p1 < ~/CheipOS/cheip-os/devices/xiaomi-angelican/mainline/0002-powervr-ge8320-mt6765.patch
cp ~/CheipOS/cheip-os/devices/xiaomi-angelican/mainline/angelican_defconfig ~/CheipOS/angelican/mainline-angelican-out/.config
make O=~/CheipOS/angelican/mainline-angelican-out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
make O=~/CheipOS/angelican/mainline-angelican-out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j8 DTC_FLAGS="-@" Image mediatek/mt6765-xiaomi-angelican.dtb
```

## Verified

Kernel build of 2026-12-29 (v21h to v21j) on WSL with
`aarch64-linux-gnu-gcc` 13.3.0 (local build tree `agente2-debug`, same
sources as the mainline tree plus patches 0001 and 0002, the v18/v21h
`chipone_tddi` fixes and `CONFIG_TOUCHSCREEN_CHIPONE_TDDI=y`): release
`7.4.0-rc7-mt6765` (SMP PREEMPT), 0 modules in the image.

- `Image`: 29 173 768 B, sha256
  `0d5ea41a1ee3f8ed7c7e413608e706b89023c8d58bf8e4ae42a851f2b46072e7`;
  compressed as `Image-v21j.gz` 11 664 445 B, sha256
  `fe983952b7a762a644aa3071a204701d838632c8ace6feed7b4255e14143a7d5`
  (same file as v21h and v21i) for the v21j boot image.
- `mt6765-xiaomi-angelican.dtb` (v21j, built from the DTS in this folder
  with `DTC_FLAGS="-@"`): 64 322 B, sha256
  `9810a2c9213654ce0ee912cb39ca38a05422a8a79e99512aa5e98c4d68c1fc90`;
  235 `__symbols__` entries covering all 49 overlay fixup symbols, 13
  `regulator-always-on` properties. The DTB is byte-identical when only
  DTS comments differ from the tested build.
- `fdtoverlay -i mt6765-xiaomi-angelican.dtb -o merged.dtb dtbo-0.dtb`
  (stock overlay from the MIUI ROM) applies cleanly: 76 root nodes,
  touch node `compatible = "chipone-tddi"` `status = "okay"`.
- The DTB contains `xiaomi,angelican`, `Xiaomi Redmi 9C NFC`,
  `chipone,icnl9911c` (panel), `chipone-tddi`,
  `chipone-tddi-truly.bin` and, on the MT6357 RTC node
  (`/soc/pwrap@1000d000/pmic/rtc`), `mode-recovery = <0x10>` and
  `mode-bootloader = <0x2000>`.
- Patch `0001` and patch `0002` apply clean with `patch -p1` on
  `00bf501...` plus the 13 dandelion patches.

## Hardware results (2026-12-28/29, v15-v21j)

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
  the screen itself stays dark because there is still no panel driver.
  Android 10 with Magisk root was restored after the test
  (`boot_completed=1`, `su -c id` = root).
- Note: after an Oops in the gadget shell the tty echoes but no shell
  reads; to recover use Power ~15 s, then Vol- + Power for fastboot.
- Boot image v19 (built, not in this repository): 67 108 864 B, sha256
  `bf54c87e5a01278db19dd45e3101de3f1f24f669ca84321b72a8c8aae74465ef`:
  kernel `Image-v19.gz` 11 699 249 B, ramdisk
  `initramfs-gadget-v19.cpio.gz` 4 236 376 B, `dtb-v19.dtb`, header
  cmdline `bootopt=64S3,32N2,64N2 buildvariant=user`, os_version
  0x14000167, AVB footer copied from the stock boot image.

## Open items

- Driver for the Chipone ICNL9911C panel (stock LCM driver `icnl9911c`):
  the init sequence is in the stock kernel sources
  (`icnl9911c_vdo_hdp_boe_{xinli,tianma}` and `tps65132.c` in the vendor
  LCM folder) and in LK (`[LK/LCM]icnl9911c----tps6132----cmd=...`);
  there is no mainline driver yet. Until then mediatek-drm cannot create
  a card and the panel stays off. The stock panel binding (reset GPIO45,
  TPS65132/6132 bias on i2c6 at 0x3e with enables GPIO168 and GPIO173,
  backlight GPIO154, 1.8 V LCM LDO on GPIO178) is described above; the
  bias rails and the LDO are already kept on with `regulator-always-on`.
- Touch works on the mainline test images since v21j. Still to do: fold
  the driver fixes (GPIO descriptors, 500 us header-to-data delay) into a
  `NNNN-*.patch` for this folder so a clean build from these files gets
  working touch; check the touch node's IRQ GPIO against the stock
  overlay (the driver uses `chipone,irq-gpio` GPIO0, parsed as gpio 512,
  irq 15); run a longer touch session to confirm multitouch coordinates
  are oriented as expected on the 720x1600 panel.
- External CONNSYS/wifi firmware and `regulatory.db` are optional so far
  (the built-in patch/RAM code works).
- Charger, PMIC and GPIO nodes from the stock angelican DTB; GPU/Mesa use.
