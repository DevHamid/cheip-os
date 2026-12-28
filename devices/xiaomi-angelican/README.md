# Xiaomi Redmi 9C NFC (`xiaomi-angelican`)

I started this port for my own Redmi 9C NFC, model M2006C3MNG. It has a
MediaTek Helio G35 (MT6765G) with eight Cortex-A53 cores, a PowerVR GE8320
GPU, 2 to 4 GB of RAM and a 720x1600 IPS LCD. The CPU is 64-bit, so the port
is `aarch64`.

Nothing here has booted Cheip OS on the phone yet. I compiled the downstream
kernel and the first mainline device tree on WSL, booted the stock MIUI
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
- Mainline: I work on the `mt6765-devel` branch of
  [TheKnightSky/linux-mt6765](https://github.com/TheKnightSky/linux-mt6765).
  My first DTS for angelican is a copy of the Redmi 9A (dandelion) one and
  compiles. The full `Image` builds (`7.1.0-mt6765+`, 33 804 296 B, sha256
  `dc5c85966f1478751fb77e83f4f2ed588368e5a4422618748eef6c89dd927906`, 0
  modules) and I packed a test `boot-mainline.img` (Image, an Alpine test
  initramfs and the angelican DTB; 67 108 864 B, sha256
  `a90775ff8fdce7a633c8825df6a8724e6844047edb7233d4efdb4aa994a170da`). I
  have not flashed it. The real panel (`hx83012d_vdo_hdp_boe_tongxingda`),
  touch on SPI3, Wi-Fi/BT (WMT), GPU and the charger nodes still need work.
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
- `mainline/`: first DTS, defconfig and patch for `linux-mt6765`, not used by
  `build.sh` yet; build notes in `README.md`.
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
- The mainline DTS is still a copy of dandelion's. Missing: a driver for the
  `hx83012d_vdo_hdp_boe_tongxingda` panel; touch on SPI3 (ChipOne, FocalTech,
  Novatek, Himax or Ilitek depending on the batch); Wi-Fi and Bluetooth
  through WMT; the GE8320 GPU driver and Mesa; charger and PMIC nodes (stock
  uses `bq2560x`, `eta6963`, `cx7601` or `sgm41513`, dandelion uses MT6370).
- The fingerprint reader has no driver.
- The test `boot-mainline.img` was built but never flashed.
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
- Mainline MT6765 work: TheKnightSky/linux-mt6765.
- postmarketOS references: `linux-xiaomi-cereus` (same drvgen step) and
  `device-xiaomi-rosemary-downstream`.
- Maintainer: [vicentolabs](https://github.com/vicentolabs).
