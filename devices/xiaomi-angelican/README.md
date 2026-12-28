# Xiaomi Redmi 9C NFC (`xiaomi-angelican`)

I started this port for my own Redmi 9C NFC, model M2006C3MNG. It has a
MediaTek Helio G35 (MT6765G) with eight Cortex-A53 cores, a PowerVR GE8320
GPU, 2 to 4 GB of RAM and a 720x1600 IPS LCD. The CPU is 64-bit, so the port
is `aarch64`.

Nothing here has booted Cheip OS on the phone yet. I compiled the downstream
kernel and the first mainline device tree on WSL, but I have not flashed a
Cheip OS image or seen the shell start. `device.json` says the same: `works`
is empty and every subsystem is in `missing`.

## Where the port stands

- Downstream kernel: Linux 4.9.196 from
  [steftim/kernel_xiaomi_angelican](https://github.com/steftim/kernel_xiaomi_angelican),
  commit `7b1c75eac39a268307812e9f3aec3fe32dd87af1`. It builds on WSL with
  GCC 13.3.0 (`aarch64-linux-gnu-gcc`): `Image.gz-dtb` is 11 359 268 B,
  release `4.9.196-shironeko+`, no modules. The three patches in `kernel/`
  apply cleanly to that commit and the config passes `olddefconfig` without
  changes.
- The downstream 4.9 kernel has no modern DRM/KMS and no Mesa driver for the
  PowerVR GE8320. The Cheip shell (Slint KMS plus GPU) needs a mainline
  kernel, so I keep the downstream kernel for bring-up and logs.
- Mainline: I work on the `mt6765-devel` branch of
  [TheKnightSky/linux-mt6765](https://github.com/TheKnightSky/linux-mt6765).
  My first DTS for angelican is a copy of the Redmi 9A (dandelion) one and
  compiles. The real panel (`hx83012d_vdo_hdp_boe_tongxingda`), touch on
  SPI3, Wi-Fi/BT (WMT), GPU and the charger nodes still need work.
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
  `build.sh` yet.
- `build.sh`: checks the pinned kernel tarball, copies the three packages
  into pmaports and builds them with pmbootstrap.

## Install

I have not run these steps on a phone yet. The file names match what the
release workflow exports: `boot.img` and `xiaomi-angelican.img`.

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

The same hash is in `kernel/APKBUILD` for the package source.

## Credits

- Kernel source: steftim/kernel_xiaomi_angelican.
- Mainline MT6765 work: TheKnightSky/linux-mt6765.
- postmarketOS references: `linux-xiaomi-cereus` (same drvgen step) and
  `device-xiaomi-rosemary-downstream`.
- Maintainer: [vicentolabs](https://github.com/vicentolabs).
