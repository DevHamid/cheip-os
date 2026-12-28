# Mainline MT6765 for xiaomi-angelican (first DTS)

Base: `TheKnightSky/linux-mt6765`, branch `mt6765-devel` (commit `22b4320e4`,
Linux 7.1). My working branch is `angelican-xiaomi`.

## Contents

- `mt6765-xiaomi-angelican.dts`: a copy of `mt6762g-xiaomi-dandelion.dts`
  (Redmi 9A) with `compatible = "xiaomi,angelican", "mediatek,mt6765"` and
  `model = "Xiaomi Redmi 9C NFC"`. Clocks, pinctrl, UART, USB OTG, MMC,
  MT6370, keys and the `simple-framebuffer` (736x1600) are unchanged from
  dandelion. The header comment lists what still needs adjusting.
- `angelican_defconfig`: a copy of `dandelion_defconfig` with the header
  changed. It builds with the same drivers as dandelion.
- `0001-arm64-dts-mediatek-add-xiaomi-angelican.patch`: diff against
  `mt6765-devel` (new DTS, entry in
  `arch/arm64/boot/dts/mediatek/Makefile`, and `angelican_defconfig`).

## Verified

```bash
make O=~/CheipOS/angelican/mainline-out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- angelican_defconfig
make O=~/CheipOS/angelican/mainline-out ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j2 dtbs
# -> arch/arm64/boot/dts/mediatek/mt6765-xiaomi-angelican.dtb (28 972 B), RC=0
```

Full `Image` build (2026-12-27): RC=0, 0 errors and 0 warnings, release
`7.1.0-mt6765+`. `Image` is 33 804 296 B (sha256
`dc5c85966f1478751fb77e83f4f2ed588368e5a4422618748eef6c89dd927906`),
`vmlinux` is 405 016 136 B and there are 0 modules.

## Not tested on hardware

I built a test `boot-mainline.img` and did not flash it. It is 67 108 864 B
(sha256 `a90775ff8fdce7a633c8825df6a8724e6844047edb7233d4efdb4aa994a170da`)
and packs the `7.1.0-mt6765+` Image (33 804 296 B, sha256
`dc5c85966f1478751fb77e83f4f2ed588368e5a4422618748eef6c89dd927906`, 0
modules; `vmlinux` is 405 016 136 B), an Alpine test initramfs and the
angelican DTB (28 972 B). The image is not in this folder because it is
built, not source.

The DTS inherits from dandelion several parts that may not match angelican:

- chargers: stock uses `bq2560x`, `eta6963`, `cx7601` or `sgm41513`, while
  dandelion uses MT6370;
- panel: the stock panel is `hx83012d_vdo_hdp_boe_tongxingda` and has no
  driver;
- touch: SPI3 with ChipOne, FocalTech, Novatek, Himax or Ilitek depending on
  the batch. Mainline only has himax hx83112b/hx852x and ilitek_ts_i2c;
- NFC and the exact GPIOs.

## Open items

- Test `boot-mainline.img` on the phone (`fastboot boot` if supported,
  otherwise `fastboot flash boot`; to return to Android with root, flash the
  Magisk-patched boot image from `../magisk/README.md`).
- Driver for the HX83012D panel.
- Touch driver for the SPI3 parts.
- Wi-Fi and Bluetooth through the WMT driver.
- GPU driver and Mesa for the PowerVR GE8320.
- Charger and PMIC nodes from the stock DTB.
