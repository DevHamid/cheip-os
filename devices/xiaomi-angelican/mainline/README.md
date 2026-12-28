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
  - touch disabled: touch is the Chipone TDDI part of the same ICNL9911C
    on SPI3 (stock driver `CTS-SPIDrv`, firmware `chipone-tddi-truly.bin`,
    hwid `991110`, fwid `9954`, `Longcheer-M505-Xiaomi-C3L`; seen in the
    stock dmesg and last_kmsg logs). There is no mainline driver yet. The
    stock angelican overlay (`dtbodts/01_dtbdump_fragment@0.dts` from
    `redmi-mt6765-dev/redmi_angelican_dump`, `fragment@27`) puts it on
    `spi3` at 9.6 MHz with `chipone,irq-gpio` GPIO0 (int polarity LOW in
    the stock log), `chipone,rst-gpio` GPIO174 and 720x1600. The node is
    `compatible = "chipone,icnl9911c-touch"`, IRQ GPIO0 falling edge,
    `reset-gpios = <&pio 174 GPIO_ACTIVE_LOW>`,
    `firmware-name = "chipone-tddi-truly.bin"`, `status = "disabled"`. Only
    the chip select setup delay still comes from dandelion;
  - `simple-framebuffer` (736x1600) stays enabled as the only output;
  - `bootargs` without `panel_helitai.model=2`;
  - battery node notes the uncertain charger block.
  Taken unchanged from dandelion and still to check on angelican: charger
  BQ25601, TPS65132 bias, backlight/reset GPIOs, flash LED, STK3335 light
  sensor, SC7A20 accelerometer, audio and vibration.
- `angelican_defconfig`: a copy of
  `devices/xiaomi-dandelion/kernel/config-xiaomi-dandelion.aarch64` saved
  after `olddefconfig` on WSL with GCC 13.3. There are no
  angelican-specific options: the panel and touch drivers are not built for
  this phone (`ft8756` and `hx83102` are off; `nt36xxx-spi` from the
  dandelion patches stays on). The difference to dandelion's file is only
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

Build of 2026-12-28 on WSL with `aarch64-linux-gnu-gcc` 13.3.0: RC=0
after the firmware files were in place; this build has the panel and touch
nodes corrected to the Chipone ICNL9911C that the phone logs show, and the
GE8320 `drm/imagination` fixes from patch 0002.

- `arch/arm64/boot/Image`: 29 042 696 B, sha256
  `837aa52126a06ee9f89183562609ad6b1e846c8e91c9ab7cbb2cfcec100243e4`,
  release `7.4.0-rc7-mt6765+` (SMP PREEMPT), 0 modules.
- `arch/arm64/boot/dts/mediatek/mt6765-xiaomi-angelican.dtb`: 47 722 B,
  sha256 `378f25ebea34c3d1eb1eb9cf23fe15b9b44afdc2863f6e9df896d93de2e94de6`.
  The DTB contains `xiaomi,angelican`, `Xiaomi Redmi 9C NFC`,
  `chipone,icnl9911c`, `chipone,icnl9911c-touch` and
  `chipone-tddi-truly.bin`, with touch on GPIO0 (IRQ) and GPIO174 (reset).
- Patch `0001` and patch `0002` apply clean with `patch -p1` on
  `00bf501...` plus the 13 dandelion patches.

## Not tested on hardware

I packed a test boot image and I did not flash it: `boot-mainline-7.4-gpu-gadget.img` (not in this repository because it is built, not source): 67 108 864 B, sha256 `dd4cef3a38ee1b281a7fda9e05950d1412fd7a6b0b36e04ac129d5a4527ee179`,
Android header v2, 2048 B pages, base `0x40000000`, kernel offset
`0x00080000`, ramdisk offset `0x11b00000`, tags/dtb offset `0x07880000`.
It holds the `7.4.0-rc7-mt6765+` Image with the GE8320 fixes (29 042 696 B),
the Alpine test
initramfs with a USB ACM gadget console (`initramfs-gadget.cpio.gz`,
4 046 996 B) and this angelican DTB (47 722 B), with cmdline
`bootopt=64S3,32N2,64N2 earlycon=mtk8250,0x11002000 console=ttyS0,921600n1
console=tty0 console=ttyGS0 clk_ignore_unused regulator_ignore_unused
pd_ignore_unused`. The image is padded to 64 MiB like the boot partition.
I checked the header, the payload offsets and the kernel hash in the image,
and the Image strings contain `powervr.slc_bypass`,
`powervr.mmu_slc_bypass`, `[drm] SLC bypass enabled` and
`[drm] MMU page SLC bypass enabled`. No mainline kernel has booted on this
phone yet.

## Resources and performance design

`PERFORMANCE.md` lists the resources I found (mainline MT6765 repos,
dandelion 7.3.8 and 7.1 ports, the GE8320 GPU fixes and Mesa patch,
the stock angelican dump) and the phased design for a fast and efficient
kernel: baseline measurements first, then config trimming, memory,
scheduler, GPU DVFS and UI path. Nothing in it is tuned or claimed on
this phone yet.

## Open items

- Test `boot-mainline-7.4-gpu-gadget.img` on the phone (`fastboot boot` if
  supported, otherwise `fastboot flash boot`; to return to Android with
  root, flash the Magisk-patched boot image from `../magisk/README.md`).
- Driver for the Chipone ICNL9911C panel (stock LCM driver `icnl9911c`).
- Touch driver for the Chipone TDDI on SPI (`chipone-tddi-truly.bin`).
- Wi-Fi and Bluetooth through the WMT driver; start `CONSYS_INIT_MT6765`
  with the angelican firmware.
- Test the GPU driver (PowerVR GE8320) with the GE8320 fixes, then Mesa.
- Charger, PMIC and GPIO nodes from the stock angelican DTB.
