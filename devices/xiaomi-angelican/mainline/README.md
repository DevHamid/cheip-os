# Mainline MT6765 for xiaomi-angelican

Base: [Linux-Mainline-on-MT6765/linux-mt6765](https://github.com/Linux-Mainline-on-MT6765/linux-mt6765),
commit `00bf501d5d6c2ba18a177b35226c5b0a870431f6` (Linux `7.4.0-rc7`).
This is the same base and the same 13 dandelion patches as the Redmi 9A
port in `devices/xiaomi-dandelion/` (PR #426). I did not copy those patches
here; the kernel package notes for them are in
`devices/xiaomi-dandelion/kernel/`.

## Contents

- `mt6765-xiaomi-angelican.dts`: adapted from the patched
  `mt6762g-xiaomi-dandelion.dts` (1529 lines). Changes for angelican:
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
    backlight enable GPIO154 (`fragment@2` and `fragment@41`). The stock
    overlay also enables the 1.8 V LCM LDO on GPIO178; it is not modeled
    in our DTS yet;
  - touch: touch is the Chipone TDDI part of the same ICNL9911C on SPI3
    (stock driver `CTS-SPIDrv`, firmware `chipone-tddi-truly.bin`, hwid
    `991110`, fwid `9954`, `Longcheer-M505-Xiaomi-C3L`; seen in the stock
    dmesg and last_kmsg logs). The vendor `chipone_tddi` driver (built with
    `CONFIG_TOUCHSCREEN_CHIPONE_TDDI=y`, fixed in v18 as described
    below) now probes on hardware in SPI +
    ICNL9911C mode (v18m2 module, v19 built-in): it takes
    `chipone,irq-gpio` GPIO0 and `chipone,rst-gpio` GPIO174 through GPIO
    descriptors, registers `input3` `chipone-tddi`, reads `hwid 991110`
    over SPI and writes `chipone_firmware.bin` from `/lib/firmware` to
    SRAM (CRC ok). The chip still does not enter normal mode after that
    (see Open items), so touch stays in `missing`. The node is
    `compatible = "chipone-tddi"`, on `spi3` at 9.6 MHz (stock overlay
    `fragment@27`: `chipone,irq-gpio` GPIO0, `chipone,rst-gpio`
    GPIO174, 720x1600), with `chipone,irq-gpio = <&pio 0
    GPIO_ACTIVE_HIGH>`, `chipone,rst-gpio = <&pio 174
    GPIO_ACTIVE_HIGH>`, `chipone,x-res = <720>`, `chipone,y-res =
    <1600>`, `firmware-name = "chipone-tddi-truly.bin"` (informational;
    the driver requests `chipone_firmware.bin`) and
    `status = "okay"`. The ACTIVE_HIGH flags come from the working DTS
    (the driver applies its own active levels through `gpiod_*`). The
    v18 GPIO descriptor fix is not in this repository yet; it is in my
    local driver copy.
  - `simple-framebuffer` (736x1600) stays enabled as the only output;
  - `bootargs` without `panel_helitai.model=2`;
  - battery node notes the uncertain charger block.
  Taken unchanged from dandelion and still to check on angelican: charger
  BQ25601, TPS65132 bias, backlight/reset GPIOs, flash LED, STK3335 light
  sensor, SC7A20 accelerometer, audio and vibration.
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
  and the `arch/arm64/boot/dts/mediatek/Makefile` entry. It goes on top of
  the 13 dandelion patches. The defconfig is not in the patch; copy it to
  `.config`.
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
so link or copy it there too.

```bash
cd ~/CheipOS/angelican/mainline-kernel
for p in /tmp/dand/devices/xiaomi-dandelion/kernel/00*.patch; do patch -p1 < $p; done
patch -p1 < ~/CheipOS/cheip-os/devices/xiaomi-angelican/mainline/0001-arm64-dts-mediatek-add-xiaomi-angelican.patch
patch -p1 < ~/CheipOS/cheip-os/devices/xiaomi-angelican/mainline/0002-powervr-ge8320-mt6765.patch
cp ~/CheipOS/cheip-os/devices/xiaomi-angelican/mainline/angelican_defconfig ~/CheipOS/angelican/mainline-angelican-out/.config
make O=~/CheipOS/angelican/mainline-angelican-out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
make O=~/CheipOS/angelican/mainline-angelican-out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j8 Image mediatek/mt6765-xiaomi-angelican.dtb
```

## Verified

Kernel build of 2026-12-29 (v19) on WSL with `aarch64-linux-gnu-gcc`
13.3.0 (a local build tree, same sources as the mainline tree plus patch
0002 and the fixed `chipone_tddi` driver):
release `7.4.0-rc7-mt6765` (SMP PREEMPT), 0 modules in the image.

- `Image`: 29 177 864 B, 307 `cts_` symbols (sha256
  `4994798e727598eba480727736d51e9550920cf09c2536c99ec5448d2c894f62`),
  compressed as `Image-v19.gz` 11 699 249 B for the v19 boot image.
- `mt6765-xiaomi-angelican.dtb` (v19, built from the DTS in this folder
  with `gcc -E` + `dtc -@`): 64 066 B, sha256
  `a9d74992d4acf072fdbf65fccde31bd971551c3173acb42333fbe2122ceb6f7a`.
  `/chosen/bootargs` is set with `fdtput` after dtc to
  `earlycon=memcon,0x47d1f000 keep_bootcon=1 loglevel=7 console=ttyGS0
  console=tty0` (v19; v17 used `console=tty0` only).
- The DTB contains `xiaomi,angelican`, `Xiaomi Redmi 9C NFC`,
  `chipone,icnl9911c` (panel), `chipone-tddi`,
  `chipone-tddi-truly.bin` and, on the MT6357 RTC node
  (`/soc/pwrap@1000d000/pmic/rtc`), `mode-recovery = <0x10>` and
  `mode-bootloader = <0x2000>`.
- Patch `0001` and patch `0002` apply clean with `patch -p1` on
  `00bf501...` plus the 13 dandelion patches.

## Hardware results (2026-12-28/29, v15-v19)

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
- Note: after an Oops in the gadget shell the tty echoes but no shell
  reads; to recover use Power ~15 s, then Vol- + Power for fastboot.
- Boot image v19 (built, not in this repository): 67 108 864 B, sha256
  `bf54c87e5a01278db19dd45e3101de3f1f24f669ca84321b72a8c8aae74465ef`:
  kernel `Image-v19.gz` 11 699 249 B, ramdisk
  `initramfs-gadget-v19.cpio.gz` 4 236 376 B (rootfs-gadget +
  `/bin/insmod`, `/lib/firmware/chipone_firmware.bin` = stock
  `chipone-tddi-truly.bin`, `/bin/reboot2`), `dtb-v19.dtb`, header
  cmdline `bootopt=64S3,32N2,64N2 buildvariant=user`, os_version
  0x14000167, AVB footer copied from the stock boot image.

## Open items

- Driver for the Chipone ICNL9911C panel (stock LCM driver `icnl9911c`):
  the init sequence is not in the local stock extracts (it is in the
  stock kernel/LK binaries as `icnl9911c_vdo_hdp_boe_{xinli,tianma}` and
  LK `[LK/LCM]icnl9911c----tps6132----cmd=...`) and there is no
  mainline driver yet; until then mediatek-drm cannot create a card and
  the panel stays off. The stock panel binding (reset GPIO45, TPS65132/6132
  bias on i2c6 at 0x3e with enables GPIO168 and GPIO173, backlight GPIO154,
  1.8 V LCM LDO on GPIO178) is described above.
- Touch: the ChipOne TDDI part of the same ICNL9911C on SPI3 now probes
  with the patched vendor `chipone_tddi` driver (built-in in v19) and
  writes the stock `chipone-tddi-truly.bin` to SRAM with a matching CRC,
  but after `Enter normal mode` the chip answers `ffff`/-5 and stays in
  `0(IDLE-BOOT)` with `fw id 0x00`; touch input does not work yet.
  Open: why the SRAM download does not start (program address,
  enter-normal timing, reset/bias GPIO levels, or the panel not being
  powered/initialised, since the TDDI is the panel's own controller) and
  whether the `chipone-tddi-tianma.bin` variant (61 864 B) behaves
  differently. The DTS uses GPIO0 for the interrupt (parsed as
  `int gpio 512`, `irq 15`).
- External CONNSYS/wifi firmware and `regulatory.db` are optional so far
  (the built-in patch/RAM code works).
- Charger, PMIC and GPIO nodes from the stock angelican DTB; GPU/Mesa use.
