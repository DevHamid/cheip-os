# Xiaomi Mi 6X (`xiaomi-wayne`)

Snapdragon 660 (SDM660), 4 or 6 GB RAM, Adreno 512, 5.99" 1080x2160 LCD,
eMMC, single boot partition. postmarketOS with the sdm660-mainline kernel
plus the patches in `kernel/`.

The Mi 6X is the **same board as the Mi A2** (`xiaomi-jasmine_sprout`), sold
under a different name in China. The device tree therefore includes the Mi A2
one and changes three things only (model, compatible string, sound card name,
plus the second 3.3 V rail of the Wi-Fi chip). The Mi A2 port in postmarketOS
already brings display, touch, GPU, Wi-Fi, Bluetooth and haptics; whatever it
gets, this phone gets with it.

## Status

**Not booted yet.** Nothing is claimed until it is seen on this phone: the
`works` list in `device.json` is empty on purpose.

What the Mi A2 port of the same board reports (postmarketOS/Nura wiki, kernel
7.2.15): screen, touch, 3D acceleration, Wi-Fi, Bluetooth, USB networking,
storage, battery, haptics. Broken there: audio, camera, GPS, calls, SMS,
mobile data, USB OTG, fingerprint, accelerometer. The sdm660 modem is the part
mainline has never solved; expect no phone calls.

First boot checklist, in the order to test:

1. Kernel reaches userspace: `ssh user@172.16.42.1` over the USB cable
2. Display and touch
3. Wi-Fi
4. GPU (the shell draws on Skia)
5. Sound, then everything else

## Install

This erases Android and everything on the phone.

1. Unlock the bootloader with Mi Unlock.
2. Get `boot.img` and `xiaomi-wayne.img` from the same build: they only work
   together.
3. Phone off, hold Volume Down + Power until FASTBOOT appears.
4. `fastboot flash userdata xiaomi-wayne.img`
5. `fastboot flash boot boot.img`
6. `fastboot reboot`

Back to Android: flash the MIUI fastboot ROM.

## Things this phone does differently

- **`cpuidle.off=1` stays on the command line.** The PSCI idle states the
  firmware reports stall this board. It costs some standby power. (Found on
  the Mi 6X by the Debian/Phosh port in
  [jakecommon/xiaomi-wayne-debian-sdm660](https://github.com/jakecommon/xiaomi-wayne-debian-sdm660).)
- **Wi-Fi firmware is the Mi A2's for now.** The `firmware-xiaomi-jasmine_sprout`
  package ships the Mi A2 board file; this phone's own board file (the
  Debian port uses `c2-00369`, not the Mi A2's `c2-00811`) may be needed
  before 5 GHz and weak-signal reconnect behave. If Wi-Fi misbehaves, that is
  the first thing to swap.
- **Single boot partition, no A/B slots.** Both images go to the same
  partitions every time; there is no slot to fall back to.

## Build

Everything builds in GitHub Actions on a stock runner; no local toolchain.

```
sh devices/xiaomi-wayne/build.sh "$(pmbootstrap config aports)" "$PWD"
```

`build/prepare-aports.sh` copies the pmOS sdm660 kernel package into
`linux-xiaomi-wayne`, drops the patches from `kernel/` into it and sets the
flavor, then both packages are built for aarch64. The device tree is compiled
with the rest of the kernel, so a broken DTS fails the build, not the phone.

## Provenance

- `kernel/0001-...` adds `sdm660-xiaomi-wayne.dts`, derived from
  `sdm660-xiaomi-jasmine.dts` (GPL-2.0+ OR BSD-3-Clause) in
  [sdm660-mainline/linux](https://github.com/sdm660-mainline/linux) tag
  `v7.2.15-sdm660`. The three deltas are the ones the Debian port documents in
  `arch/arm64/boot/dts/qcom/sdm660-xiaomi-wayne.dts` of
  [jakecommon/linux-sdm660-xiaomi-wayne](https://github.com/jakecommon/linux-sdm660-xiaomi-wayne).
- No vendor files in this folder. Firmware comes from the aports packages the
  device package depends on.
