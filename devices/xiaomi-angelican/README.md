# Xiaomi Redmi 9C NFC (`xiaomi-angelican`)

I started this port for my own Redmi 9C NFC, model M2006C3MNG. Android
reports the device as `angelican`; I keep the folder name
`xiaomi-angelican` to match the postmarketOS name. The phone has a
MediaTek Helio G35 (MT6765G) with eight Cortex-A53 cores, a PowerVR GE8320
GPU, 2 to 4 GB of RAM and a 720x1600 IPS LCD. The display and touch part is
a Chipone ICNL9911C. The CPU is 64-bit, so the port is `aarch64`.

Cheip OS does not run on the phone yet. I have not built a Cheip OS image,
flashed one or seen the shell start. `device.json` has no `tested` version,
`works` is empty and all 21 subsystems are in `missing`.

The mainline test kernel does boot on the phone. Since v15 I can flash a test
boot image and get a root shell over a USB ACM gadget console
(`/dev/ttyGS0`). That is kernel bring-up, not a Cheip OS install. The
Cheip shell, DRM/KMS and the apps are still missing.

## Where the port stands

- Mainline test images v15 to v19 reach a root shell on the phone. The base
  is [Linux-Mainline-on-MT6765/linux-mt6765](https://github.com/Linux-Mainline-on-MT6765/linux-mt6765)
  commit `00bf501d5d6c2ba18a177b35226c5b0a870431f6` (Linux `7.4.0-rc7`)
  with the 13 dandelion patches. The v19 `Image` is 29 177 864 B, sha256
  `4994798e727598eba480727736d51e9550920cf09c2536c99ec5448d2c894f62`, and
  the v19 DTB is 64 066 B, sha256
  `a9d74992d4acf072fdbf65fccde31bd971551c3173acb42333fbe2122ceb6f7a`.
  Build details and the full hardware results are in `mainline/README.md`.
- What works in those test images: the USB gadget console and root shell,
  `simple-framebuffer` `fb0` at 736x1600x32 with fbcon (no backlight),
  CONSYS and Wi-Fi with the built-in firmware (`phy0` and `wlan0`
  registered), PowerVR firmware loaded, `rtc0` from `mt6397-rtc`, and
  `reboot2 bootloader` reaching fastboot in 2.1 s through the RTC
  reboot-mode. DRM only has `card0` vgem and `card1` powervr; there is no
  mediatek-drm card because no panel driver attaches to DSI.
- Touch: the ChipOne TDDI part on SPI3 now probes with the vendor
  `chipone_tddi` driver after I replaced the legacy GPIO calls with GPIO
  descriptors. In v19 it reads `hwid 991110`, registers `input3`
  `chipone-tddi` and writes the stock `chipone-tddi-truly.bin` (62 012 B,
  version 0231) to SRAM with a matching CRC. Then `Enter normal mode` fails
  (`recv ffff`, `-5`), the chip stays in `0(IDLE-BOOT)` with `fw id:
  0x00`, and touch input does not work. The SPI path forces
  `to_flash=false`, so the flash was not written.
- Panel: the node is `compatible = "chipone,icnl9911c"` and
  `status = "disabled"`. There is no mainline driver for this panel yet.
- Downstream kernel: Linux 4.9.196 from
  [steftim/kernel_xiaomi_angelican](https://github.com/steftim/kernel_xiaomi_angelican),
  commit `7b1c75eac39a268307812e9f3aec3fe32dd87af1`. It builds on WSL with
  GCC 13.3.0 (`aarch64-linux-gnu-gcc`): `Image.gz-dtb` is 11 359 268 B,
  release `4.9.196-shironeko+`, no modules. The three patches in `kernel/`
  apply cleanly to that commit and the config passes `olddefconfig` without
  changes. With `build.sh` I built the three packages for aarch64 in
  pmbootstrap on WSL: `linux-xiaomi-angelican`, `device-xiaomi-angelican`
  and `cheip-device-xiaomi-angelican`. I did not run the image step or
  boot this kernel. It has no modern DRM/KMS or Mesa driver for the GE8320,
  so it cannot run the Cheip shell and stays as a reference for bring-up.
- Root and logs on stock MIUI: I patched the stock boot image with Magisk
  v31.1 (`new-boot.img`, 67 108 864 B, sha256
  `409930a440f09b7a9c94ef5a9089708c1f6f569a90eb8fba15a912ebbb30212a`;
  the kernel still reports `4.9.190-perf-g726745c074e7`) and gave root to
  the ADB shell from the Magisk app. Procedure in `magisk/README.md`. I
  collected logcat, dmesg, dumpsys, pstore/`console-ramoops`, tombstones,
  ANR, dropbox and Magisk state with root on the stock system; the summary
  is in `logs/README.md`. The raw files (194 files, 22 MB) stay out of this
  repository because they contain device data (Wi-Fi SSIDs, BSSIDs and
  similar).
- Stock firmware: MIUI V12.0.14.0.QCSEUXM (Android 10, `angelican_eea`,
  4 040 831 430 bytes, MD5 `045e97ab3c8fd2aac35eab67f7eb4568`). Fastboot on
  this phone cannot read partitions (`fastboot fetch` fails with
  `Unable to get max-fetch-size` in both bootloader and fastbootd), so the
  stock `boot.img` and the way back to Android come from this ROM.
- Boot image layout from the stock `boot.img`: Android header v2, page
  2048, kernel at 0x40080000, ramdisk at 0x51B00000, second at 0x40F00000,
  tags/dtb at 0x47880000. Those offsets are in `device/deviceinfo`.
- The bootloader is unlocked (`verifiedbootstate orange`). I did not touch
  Waydroid or Android on this port.

## Files

- `device.json`: status and what is tested. Nothing is tested for Cheip OS
  yet, so `works` is empty and there is no `tested` field.
- `install.json`: install steps for the web installer.
- `PROGRESS.md`: record of v1 to v19: what I tried, what happened, what
  failed and what is left.
- `kernel/`: package `linux-xiaomi-angelican` (`APKBUILD`, config,
  patches 0001 to 0003, notes in `README.md`).
- `device/`: package `device-xiaomi-angelican` (`APKBUILD`,
  `deviceinfo`, `kernel-cmdline.conf`).
- `pkg/`: package `cheip-device-xiaomi-angelican` (`APKBUILD`,
  `shell.env`, CPU governor init script and post-install).
- `mainline/`: DTS, defconfig, two patches, checksums and notes for
  mainline 7.4 on MT6765 (based on dandelion's 13 patches), not used by
  `build.sh` yet.
- `magisk/README.md`: how the stock boot image was patched with Magisk v31.1
  and how ADB shell gets root, for collecting logs. Not part of the install.
- `logs/README.md`: summary of the logs collected on the stock system.
- `build.sh`: downloads the pinned downstream kernel tarball to a temporary
  file, checks its SHA-512 before it uses it (a bad cached file is downloaded
  again), copies the three packages into pmaports and builds them with
  pmbootstrap. It builds with `--force`, so a changed APKBUILD is rebuilt.

## Known issues

- No Cheip OS image has been built, flashed or booted on the phone yet.
  `works` is empty and all subsystems are in `missing`.
- The Cheip shell needs DRM/KMS and a Mesa GPU driver. The mainline test
  kernel has no mediatek-drm card because the Chipone ICNL9911C panel has no
  driver. The PowerVR firmware loads, but that is not a working display or
  GPU stack for Cheip OS.
- Touch does not work. The driver probes and loads firmware to SRAM, but
  the chip does not enter normal mode. The stock `chipone-tddi-tianma.bin`
  variant (61 864 B) has not been tried yet.
- The panel driver `icnl9911c` is missing. Its init sequence is in the stock
  kernel and LK binaries (`icnl9911c_vdo_hdp_boe_xinli`,
  `icnl9911c_vdo_hdp_boe_tianma`, `[LK/LCM]icnl9911c----tps6132----cmd=...`)
  and has not been extracted.
- Charger, PMIC and GPIO nodes are copied from dandelion's DTS or taken from
  the live phone tree and are not checked against the angelican stock DTB.
  Battery, charging, sensors, audio, modem, calls, SMS, mobile data, camera,
  microphone, suspend, fingerprint and Waydroid are not done.
- The downstream 4.9 kernel has no DRM/KMS or Mesa driver for the PowerVR
  GE8320, so it cannot run the Cheip shell.
- Fastboot on this phone cannot read partitions (`fastboot fetch` fails), so
  the stock `boot.img` and the way back come only from the official MIUI
  fastboot ROM.
- `fastboot boot` does not run the image on this LK. It accepts the command
  but boots the flashed boot partition; I have to use `fastboot flash boot`.
  A mainline boot image also needs an AVB vbmeta and footer copied from the
  stock boot image or LK loops at the Redmi logo.
- If mainline hangs, the phone does not recover by itself. Hold Power for
  about 15 seconds, then Volume Down and Power to enter fastboot.
- Magisk on the stock boot logs `lsetxattr '/sbin/setlockstate' ... Read-only
  file system` and `post-fs-data: Magisk environment incomplete, abort`.
  Root and `su` work; Zygisk and modules are not available.
- `logcat -L` fails on this device (`logcat read failure`). Last-boot kernel
  logs come from pstore (`console-ramoops`) and dropbox `SYSTEM_LAST_KMSG`;
  there is no user-space logcat from earlier boots. ADB drops for about
  70 seconds under heavy dumps; the phone does not reboot.
- Stock MIUI blocks `adb install`, `input`, `settings put` and `pm grant`;
  the Magisk app has to be installed by hand from the phone.

## Install

I have not installed Cheip OS on the phone yet. The steps below are the ones
I ran with the mainline test boot images. They are the base for the future
Cheip OS install; the full install (`boot.img` and `xiaomi-angelican.img`
to userdata, as in `install.json`) has not been run.

Before flashing anything, save the official MIUI fastboot ROM for
`angelican_eea` (V12.0.14.0.QCSEUXM) and check its MD5
`045e97ab3c8fd2aac35eab67f7eb4568`. Fastboot on this phone cannot read
partitions (`fastboot fetch` fails), so this ROM is the only backup and way
back to Android.

1. Unlock the bootloader. This erases all data. My phone already had the
   bootloader unlocked.
2. Enter fastboot: turn the phone off, hold Volume Down and Power until the
   fastboot screen shows, then connect the USB cable. If Android is running
   with USB debugging, `adb reboot bootloader` also works. On Windows I had
   to attach the phone to WSL with `usbipd`; the native Windows fastboot
   did not see it.
3. Flash a boot image from a computer with fastboot:

   ```sh
   fastboot flash boot boot.img
   fastboot reboot
   ```

   `boot.img` is the image to test. The mainline test images v15 to v19
   boot to the USB console. I have not flashed a Cheip OS `boot.img`.
4. To go back to Android, enter fastboot again (if the screen is stuck on the
   Redmi logo, hold Power for about 15 seconds, then Volume Down and Power)
   and flash the Magisk-patched stock boot image (`new-boot.img`, see
   `magisk/README.md`):

   ```sh
   fastboot flash boot new-boot.img
   fastboot reboot
   ```

   Or flash the stock MIUI fastboot ROM with MiFlash or the `flash_all`
   script from the ROM folder.

Risks:

- The bootloader is unlocked and verified boot reports orange. A bad boot
  image can leave the phone stuck at the Redmi logo with no USB. It does not
  recover by itself; use the key combo.
- `fastboot boot` does not run the image on this LK. I have to use
  `fastboot flash boot`.
- Do not write to vendor, modem, nvram, bootloader (lk/lk2), para, recovery
  or super. The test steps only touched boot. The full Cheip OS install also
  writes userdata, which erases Android and its data.
- Unlocking erases all data, and writing userdata for Cheip OS erases it
  again. Back up photos and files first.

`install.json` has the full Cheip OS steps with the backup and revert
details.

## Kernel source and checks

`build.sh` pins the kernel to commit
`7b1c75eac39a268307812e9f3aec3fe32dd87af1`, downloads the tarball from that
commit and checks its SHA-512 before it copies anything into pmaports:

```
ae1c4a05dcff18114b921e99267d4ac4af30fcdc414d0052acdbb1ed114bd72c94136a41b2c70906363bffebf7af04e27a39eadc19b7830bfaacd034a98a4a7f
```

The same hash is in `kernel/APKBUILD` for the package source and in
`kernel/README.md`. The script checks the hash on a temporary file and only
then moves it into the cache, so a cut download never stays in the cache.

## Credits

- Kernel source: steftim/kernel_xiaomi_angelican.
- Mainline MT6765 work: Linux-Mainline-on-MT6765/linux-mt6765 and
  the Redmi 9A (dandelion) port in this repository.
- postmarketOS references: `linux-xiaomi-cereus` (same drvgen step) and
  `device-xiaomi-rosemary-downstream`.
- Maintainer: [vicentolabs](https://github.com/vicentolabs).
