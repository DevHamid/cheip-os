# Microsoft Lumia 640 XL (Makepeace)

[简体中文](README.zh-CN.md) · Maintainer [nildeveloper](https://github.com/nildeveloper) · Port in progress

This port uses one Makepeace device tree for the Lumia 640 XL family.
Phone observations come from **RM-1096** (LTE Dual SIM, MSM8926, 1 GB, ARMv7).
Other variants need independent testing. The shared tree cannot identify the physical
sensor or distinguish LTE variants. Use this procedure only with a confirmed
**BMA250E at 0x18**. Keep the original card if the sensor is unknown or different.

The [web installer](../../site/app.js) selects the 640 XL tree. The manual
[steps below](#install) update both copies and `extlinux/extlinux.conf`, keeping
the release kernel, initramfs, modules and userspace.

## Board changes

- Replace the Kionix node at 0x1e with the BMA250E observed at 0x18.
  The mount matrix reverses X and Y and keeps Z.
- Set WLAN TX and RX interrupts 145 and 146 to level high. Wi-Fi can
  still report HAL status 38 during startup.
- Keep the input modem binding by default. For a confirmed MSM8926 LTE phone,
  `--msm8926` selects the MSM8926 binding after checking S5 and removes
  `qcom,ext-bhs-reg`. Both modes keep `cheip.off=modem`.

[build.sh](build.sh) checks the board, CPU parking addresses, sensor wiring,
WLAN interrupts and boot entry. It reads L15 and L6 supply references from
the input tree, so renumbering them across releases is safe. It edits the
binary directly. The two Makepeace copies stay identical because [cheip-bootfix](../../system/cheip-bootfix)
saves the root copy while the installer selects the one under `/xl/`.

## Status

An RM-1096 booted Cheip OS 0.6.42 from microSD with display, touch,
GPU rendering and USB networking. Later development builds registered the
BMA250E and rotated the screen. Wi-Fi sometimes needed a retry and Bluetooth
audio could crackle. This procedure still needs a fresh-card phone test with the shared release.
Recheck rotation, Wi-Fi, Bluetooth, speaker output and backlight power on lock and wake.

Camera, torch, calls, SMS, mobile data and satellite positioning are
unavailable. NFC tag reading, deep sleep and persistence across system
updates are unverified.

## Install

Use a **spare** microSD, a Linux card reader and a phone with working Lumia SD boot. Keep your working card and back up your data. Leave the
internal bootloader alone.

1. Download `dist-qcom-msm8226.img.xz` from the [upstream releases](https://github.com/cheipstudio-cmyk/cheip-os/releases).
   Verify the archive against the SHA-256 for **that release**. For example,
   [0.6.46](https://github.com/cheipstudio-cmyk/cheip-os/releases/download/v0.6.46/dist-qcom-msm8226.img.xz) has SHA-256
   `4aed57cb644eddbd6d0416d0a059980d2066b35a19717d9cdbc7380578ebc5f6`.
   Write it with Etcher. Check the target carefully. **The selected disk is erased.**
2. Before the first boot, mount the card's first partition (`pmOS_boot`) on
   Linux. Install `device-tree-compiler` for `fdtput` and `fdtget`.
   The example below is for **RM-1096**. Omit `--msm8926` unless the LTE SoC
   is confirmed. From the repository root, adjust `boot` and run the following. The
   script writes to a new directory on the computer. The loop copies and verifies
   each file on the card, with the boot configuration last.

```sh
(
    set -eu
    boot="/media/$USER/pmOS_boot"
    out=$(mktemp -d)/boot
    sh devices/microsoft-makepeace/build.sh --msm8926 "$boot" "$out"
    for file in qcom-msm8226-microsoft-makepeace.dtb \
                xl/qcom-msm8226-microsoft-makepeace.dtb extlinux/extlinux.conf; do
        sudo install -m 0644 "$out/$file" "$boot/$file"
        cmp "$out/$file" "$boot/$file"
    done
    sync
)
```

3. Stop on any error. After verification, safely eject the card. Insert it
   with the phone off, exit installer debug mode and boot. Complete setup
   and change the password.

**Rollback** — Power off and reinsert the working card.

**New releases** — Always stage from the new card’s own boot partition. Do not
copy an older DTB forward. If validation fails, leave the card unchanged and
report the release, RM number and error. After an OTA update, recheck the
active tree and boot arguments. This script runs manually on the host.

## Check the port

Check touch, USB networking and all four CPU cores. Look for the BMA device
in `/sys/bus/iio/devices/iio:device*/name` and test rotation separately.
Time the first Wi-Fi association after a cold start. Check that
`/proc/cmdline` contains `cheip.off=modem`. Keep the modem off.
Save the [phone report](http://172.16.42.1/log.txt) over USB and remove
personal data before sharing it.
