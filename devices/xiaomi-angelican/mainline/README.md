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
  - panel disabled: the stock LCM is `hx83012d_vdo_hdp_boe_tongxingda`
    (Himax HX83012D) and there is no mainline driver for it yet. The node is
    `compatible = "boe,hx83012d"`, `status = "disabled"`. Candidates to
    check later: `panel-helitai.c` (used by dandelion) and
    `panel-himax-hx83102.c` (has the `realme,rmx2180-hx83102d` panel);
  - touch disabled: the stock driver is `fts_ts` (FocalTech on SPI3, IRQ
    GPIO0), so the node is `compatible = "focaltech,ft8006s"`,
    `status = "disabled"`. Candidates: `focaltech-ft8756.c` and
    `nt36xxx-spi.c` (patch 0004 of dandelion);
  - `simple-framebuffer` (736x1600) stays enabled as the only output;
  - `bootargs` without `panel_helitai.model=2`;
  - battery node notes the uncertain charger block.
  Taken unchanged from dandelion and still to check on angelican: charger
  BQ25601, TPS65132 bias, backlight/reset GPIOs, flash LED, STK3335 light
  sensor, SC7A20 accelerometer, audio and vibration.
- `angelican_defconfig`: a copy of
  `devices/xiaomi-dandelion/kernel/config-xiaomi-dandelion.aarch64` (saved
  after `olddefconfig`) with two extra options:
  `CONFIG_DRM_PANEL_HIMAX_HX83102=y` and
  `CONFIG_TOUCHSCREEN_FOCALTECH_FT8756=y`. The rest of the difference is
  only GCC 13.3 toolchain options from `olddefconfig`.
- `0001-arm64-dts-mediatek-add-xiaomi-angelican.patch`: adds the new DTS
  and the `arch/arm64/boot/dts/mediatek/Makefile` entry. It goes on top of
  the 13 dandelion patches. The defconfig is not in the patch; copy it to
  `.config`.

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
cp ~/CheipOS/cheip-os/devices/xiaomi-angelican/mainline/angelican_defconfig ~/CheipOS/angelican/mainline-angelican-out/.config
make O=~/CheipOS/angelican/mainline-angelican-out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- olddefconfig
make O=~/CheipOS/angelican/mainline-angelican-out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j8 Image mediatek/mt6765-xiaomi-angelican.dtb
```

## Verified

Build of 2026-12-28 on WSL with `aarch64-linux-gnu-gcc` 13.3.0: RC=0
after the firmware files were in place.

- `arch/arm64/boot/Image`: 29 110 280 B, sha256
  `9cd67f531f371d3ec7f5c31c516eef2864c9d2a0f76b88b0ab16274a5a62ad98`,
  release `7.4.0-rc7-mt6765+` (SMP PREEMPT), 0 modules.
- `arch/arm64/boot/dts/mediatek/mt6765-xiaomi-angelican.dtb`: 47 640 B,
  sha256 `e37de430bbac9c63c93eb66ec99e99d5d146a31d2340091b7172ff7ce08d003a`.
  The DTB contains `xiaomi,angelican`, `Xiaomi Redmi 9C NFC`,
  `boe,hx83012d` and `focaltech,ft8006s`.

## Not tested on hardware

I packed a test boot image and I did not flash it: `boot-mainline-7.4-gadget.img` (not in this repository because it is built, not source): 67 108 864 B, sha256 `56b5d8067b53c9873344c8895d6b8473d2bc59171379816b406f9b8df28adb29`,
Android header v2, 2048 B pages, base `0x40000000`, kernel offset
`0x00080000`, ramdisk offset `0x11b00000`, tags/dtb offset `0x07880000`.
It holds the `7.4.0-rc7-mt6765+` Image (29 110 280 B), the Alpine test
initramfs with a USB ACM gadget console (`initramfs-gadget.cpio.gz`,
4 046 996 B) and this angelican DTB (47 640 B), with cmdline
`bootopt=64S3,32N2,64N2 earlycon=mtk8250,0x11002000 console=ttyS0,921600n1
console=tty0 console=ttyGS0 clk_ignore_unused regulator_ignore_unused
pd_ignore_unused`. The image is padded to 64 MiB like the boot partition.
I checked the header and the payload offsets, but no mainline kernel has
booted on this phone yet.

## Open items

- Test `boot-mainline-7.4-gadget.img` on the phone (`fastboot boot` if
  supported, otherwise `fastboot flash boot`; to return to Android with
  root, flash the Magisk-patched boot image from `../magisk/README.md`).
- Driver for the HX83012D panel.
- Touch driver for the FocalTech SPI3 part.
- Wi-Fi and Bluetooth through the WMT driver; start `CONSYS_INIT_MT6765`
  with the angelican firmware.
- GPU driver (PowerVR GE8320) and Mesa.
- Charger, PMIC and GPIO nodes from the stock angelican DTB.
