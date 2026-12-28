# Xiaomi Redmi 9C NFC (`xiaomi-angelican`)

I started this port for my own Redmi 9C NFC, model M2006C3MNG. It has a
MediaTek Helio G35 (MT6765G) with eight Cortex-A53 cores, a PowerVR GE8320
GPU, 2 to 4 GB of RAM and a 720x1600 IPS LCD. The CPU is 64-bit, so the port
is `aarch64`.

Nothing here has booted Cheip OS on the phone yet. I compiled the downstream
and mainline kernels on WSL, booted the stock MIUI
system with Magisk v31.1 for root and collected logs, but I have not flashed
a Cheip OS image or seen the shell start. `device.json` says the same: `works`
is empty and every subsystem is in `missing`.

## Where the port stands

- Downstream kernel: Linux 4.9.196 from
  [steftim/kernel_xiaomi_angelican](https://github.com/steftim/kernel_xiaomi_angelican),
  commit `7b1c75eac39a268307812e9f3aec3fe32dd87af1`. It builds on WSL with
  GCC 13.3.0 (`aarch64-linux-gnu-gcc`): `Image.gz-dtb` is 11 359 268 B,
  release `4.9.196-shironeko+`, no modules. The three patches in `kernel/`
  apply cleanly to that commit and the config passes `olddefconfig` without
  changes.
- With `build.sh` I built the three packages for aarch64 in pmbootstrap on
  WSL: `linux-xiaomi-angelican`, `device-xiaomi-angelican` and
  `cheip-device-xiaomi-angelican`. The kernel package ships `/boot/vmlinuz`
  (`Image.gz-dtb`) and `/boot/dtbs/mediatek/mt6765.dtb`, and `deviceinfo`
  has `deviceinfo_dtb="mediatek/mt6765"`. I have not run the image step
  (`build.sh ... image`) and I have not flashed anything.
- The downstream 4.9 kernel has no modern DRM/KMS and no Mesa driver for the
  PowerVR GE8320. The Cheip shell (Slint KMS plus GPU) needs a mainline
  kernel, so I keep the downstream kernel for bring-up and logs.
- Mainline: I moved to
  [Linux-Mainline-on-MT6765/linux-mt6765](https://github.com/Linux-Mainline-on-MT6765/linux-mt6765)
  commit `00bf501d5d6c2ba18a177b35226c5b0a870431f6` (Linux `7.4.0-rc7`),
  the base and the 13 patches of the Redmi 9A (dandelion) port. My DTS for
  angelican is adapted from the patched dandelion one: MT6765G CPU OPPs, no
  OPP below 0.8 V, panel and touch nodes disabled, `simple-framebuffer` on.
  The full `Image` builds on WSL with GCC 13.3.0 once the firmware blobs
  are in `firmware/`: `7.4.0-rc7-mt6765+`, 29 042 696 B, sha256
  `837aa52126a06ee9f89183562609ad6b1e846c8e91c9ab7cbb2cfcec100243e4`, 0
  modules; the angelican DTB is 47 943 B, sha256
  `462d51c30c1b7c547b0b42b421f26c4217fb97af25e79354b3e708366b978079`.
  I packed a test `boot-mainline-7.4-gadget.img` (Image 7.4, Alpine test
  initramfs with USB ACM console and the angelican DTB; 67 108 864 B,
  sha256
  `0cf33ba64c9b1a004ce1f33b4fa52f13f3e32fd79c3e2461a0230f07bc9218ca`)
  but I did not flash it and no mainline kernel has booted on the phone. The
  stock logs show the real panel is a Chipone ICNL9911C (driver
  `icnl9911c`, `ICNL_VDO_HDP_BOE_XINLI`) and touch is the Chipone TDDI on
  SPI (`CTS-SPIDrv`, `chipone-tddi-truly.bin`, IRQ GPIO0, reset GPIO174 on
  `spi3`); drivers for both, Wi-Fi/BT (WMT), GPU and the charger nodes
  still need work. Details in `mainline/README.md`.
- Root on stock MIUI: I patched the stock boot image with Magisk v31.1
  (`new-boot.img`, 67 108 864 B, sha256
  `409930a440f09b7a9c94ef5a9089708c1f6f569a90eb8fba15a912ebbb30212a`; the
  kernel still reports `4.9.190-perf-g726745c074e7`) and gave root to the
  ADB shell from the Magisk app (Superuser → Grant Superuser → Shell, uid
  2000). Procedure in `magisk/README.md`. The patched image is not in this
  folder because it is built from the stock `boot.img`.
- Logs: I collected logcat, dmesg, dumpsys, pstore/`console-ramoops`,
  tombstones, ANR, dropbox and Magisk state with root on the stock system
  (summary in `logs/README.md`). The raw files (194 files, 22 MB) stay out
  of this repository because they contain device data (Wi-Fi SSIDs, BSSIDs
  and similar). Findings: the current boot is clean (0 fatal lines in
  logcat, 0 Oops/panic/OOM in dmesg, empty crash buffer and tombstones); the
  previous boot ended in an ordered reboot to the bootloader from `adbd`, not
  a crash; the dropbox holds 43 `keymaster` entries (26-byte signing
  failures), 8 `system_server_wtf` (`SettingsProvider: Requested user 10 does
  not exist`), 6 `SYSTEM_LAST_KMSG` (clean reboots, no panic), and the 2 ANRs
  are from 2026-09-07 (Gboard and Google). Magisk logs `lsetxattr
  '/sbin/setlockstate' … Read-only file system` and `post-fs-data: Magisk
  environment incomplete, abort` (no modules, Zygisk off; root works). The
  load average of about 24 with the CPU mostly idle comes from 24 MediaTek
  kernel threads that always sit in state D.
- Stock firmware: MIUI V12.0.14.0.QCSEUXM (Android 10, `angelican_eea`).
  Fastboot on this phone cannot read partitions (`fastboot fetch` fails with
  `Unable to get max-fetch-size` in both bootloader and fastbootd), so
  `boot.img` and the vendor files come from the official MIUI fastboot ROM
  (4 040 831 430 bytes, MD5 `045e97ab3c8fd2aac35eab67f7eb4568`, checked).
- Boot image layout from the stock `boot.img`: Android header v2, page 2048,
  kernel at 0x40080000, ramdisk at 0x51B00000, second at 0x40F00000,
  tags/dtb at 0x47880000. Those offsets are in `device/deviceinfo`.
- The bootloader is unlocked (`verifiedbootstate orange`). I did not touch
  Waydroid or Android on this port.

## Files

- `device.json`: status and what is tested. Right now nothing is tested, so
  `works` is empty.
- `install.json`: install steps for the web installer.
- `kernel/`: package `linux-xiaomi-angelican` (`APKBUILD`, config,
  patches 0001 to 0003, notes in `README.md`).
- `device/`: package `device-xiaomi-angelican` (`APKBUILD`, `deviceinfo`,
  `kernel-cmdline.conf`).
- `pkg/`: package `cheip-device-xiaomi-angelican` (`APKBUILD`, `shell.env`,
  CPU governor init script and post-install).
- `mainline/`: DTS, defconfig and patch for mainline 7.4 on MT6765 (based on
  dandelion's 13 patches), not used by `build.sh` yet; build notes in
  `README.md`.
- `magisk/README.md`: how the stock boot image was patched with Magisk v31.1
  and how ADB shell gets root, for collecting logs. Not part of the install.
- `logs/README.md`: summary of the logs collected on the stock system.
- `build.sh`: downloads the pinned kernel tarball to a temporary file,
  checks its SHA-512 before it uses it (a bad cached file is downloaded
  again), copies the three packages into pmaports and builds them with
  pmbootstrap. It builds with `--force`, so a changed APKBUILD is rebuilt.

## Known issues

- Nothing boots Cheip OS on the phone yet: no Cheip OS image has been
  flashed, `works` is empty and all subsystems are in `missing`.
- The downstream 4.9 kernel has no DRM/KMS or Mesa driver for the PowerVR
  GE8320, so it cannot run the Cheip shell. It is kept for bring-up and logs.
- The mainline DTS is based on dandelion's, with the panel and touch nodes
  disabled. Missing: a driver for the Chipone ICNL9911C panel (stock
  driver `icnl9911c`); touch (Chipone TDDI on SPI3, stock `CTS-SPIDrv`,
  firmware `chipone-tddi-truly.bin`, IRQ GPIO0, reset GPIO174); Wi-Fi and
  Bluetooth through WMT; the
  GE8320 GPU driver and Mesa; charger and PMIC nodes checked against the
  angelican stock DTB.
- The fingerprint reader has no driver.
- The test `boot-mainline-7.4-gadget.img` was built but never flashed.
- Fastboot on this phone cannot read partitions (`fastboot fetch` fails with
  `Unable to get max-fetch-size`), so the stock `boot.img` and the way back
  come only from the official MIUI fastboot ROM.
- Magisk on the stock boot logs `lsetxattr '/sbin/setlockstate' … Read-only
  file system` and `post-fs-data: Magisk environment incomplete, abort`.
  Root and `su` work; Zygisk and modules are not available.
- `logcat -L` fails on this device (`logcat read failure`). Last-boot kernel
  logs come from pstore (`console-ramoops`) and dropbox `SYSTEM_LAST_KMSG`;
  there is no user-space logcat from earlier boots.
- ADB drops for about 70 seconds under heavy dumps; the phone does not
  reboot.
- Stock MIUI blocks `adb install`, `input`, `settings put` and `pm grant`; the
  Magisk app has to be installed by hand from the phone.

## Install

I have not run these steps on a phone yet. The file names match what the
release workflow exports: `boot.img` and `xiaomi-angelican.img`. The
Magisk-patched boot image in `magisk/README.md` is only for collecting logs
on stock MIUI and is not part of this install.

1. Download the official MIUI fastboot ROM for `angelican_eea`
   (V12.0.14.0.QCSEUXM) and check its MD5. This ROM is the way back to
   Android, because fastboot on this phone cannot dump the partitions.
2. Unlock the bootloader if it is still locked. Unlocking erases all data.
3. Turn the phone off. Hold Volume Down and Power until the fastboot screen
   shows, then connect the USB cable.
4. From a computer with Android platform-tools:

   ```sh
   fastboot flash boot boot.img
   fastboot flash userdata xiaomi-angelican.img
   fastboot reboot
   ```

5. To go back to Android, flash the stock fastboot ROM with MiFlash or the
   `flash_all` script from the ROM folder.

`install.json` has the same steps with the backup and revert details.

## Kernel source and checks

`build.sh` pins the kernel to commit
`7b1c75eac39a268307812e9f3aec3fe32dd87af1`, downloads the tarball from that
commit and checks its SHA-512 before it copies anything into pmaports:

```
ae1c4a05dcff18114b921e99267d4ac4af30fcdc414d0052acdbb1ed114bd72c94136a41b2c70906363bffebf7af04e27a39eadc19b7830bfaacd034a98a4a7f
```

The same hash is in `kernel/APKBUILD` for the package source. The script
checks the hash on a temporary file and only then moves it into the cache,
so a cut download never stays in the cache.

## Credits

- Kernel source: steftim/kernel_xiaomi_angelican.
- Mainline MT6765 work: Linux-Mainline-on-MT6765/linux-mt6765 and
  the Redmi 9A (dandelion) port in this repository.
- postmarketOS references: `linux-xiaomi-cereus` (same drvgen step) and
  `device-xiaomi-rosemary-downstream`.
- Maintainer: [vicentolabs](https://github.com/vicentolabs).
