# Xiaomi Redmi Note 8 Pro (`xiaomi-begonia`)

I am porting Cheip OS to my own Redmi Note 8 Pro. This is my working folder
for the port, with the steps I ran and what failed on the phone.

Phone: MediaTek Helio G90T (MT6785V/CC), 2x Cortex-A76 + 6x Cortex-A55,
Mali-G76 MC4 (Panfrost), 6 GB RAM, 6.53 inch 1080x2340 LCD (this unit is a
Tianma panel), 128 GB UFS 2.1 + microSD, 4500 mAh, 64-bit (`aarch64`).
Bootloader is unlocked with Mi Unlock. MIUI 12.5.7.0.RGGEUXM (Android 11)
was on the phone before I installed Cheip OS.

Status: `port`, in progress. Tested on Cheip OS 0.6.46 with kernel
`6.16.4-r109` (image version 3) and `6.16.4-r111` (`#112`). The full log of
what I tried is in [PROGRESS.md](PROGRESS.md).

<p>
  <img src="photos/lock.png" width="24%" alt="Lock screen on the Redmi Note 8 Pro">
  <img src="photos/home.png" width="24%" alt="Home screen on the Redmi Note 8 Pro">
  <img src="photos/about.png" width="24%" alt="About phone, Cheip OS 0.6.46">
  <img src="photos/wifi.png" width="24%" alt="Wi-Fi settings with 17 networks">
</p>

## What works on my phone

- Display and session: `cheip-shell` starts under systemd and the screen
  draws after I fixed the missing `/run/user/10000` directory. It was a grey
  screen before that fix.
- Wi-Fi and Bluetooth work on the phone.
- Flashlight works on the phone.
- USB networking and SSH on `172.16.42.1`.
- Storage: the rootfs boots from the `userdata` partition.

## What is missing

- Touch: it delivers events, but it is not usable yet. I get ghost contacts
  and the edges are unreliable. The kernel delivers events across the full
  range, but raw captures show the Novatek IC reporting up to 7 contacts at
  once. This unit has a Tianma panel, and mainline 6.16.4 loads the CSOT
  touch firmware. The Tianma firmware is in
  `begonia-dump/miui/tianma-fw-test/` outside git, and the test on the phone
  is still pending. Touch stays in `missing` in `device.json` until it works
  properly.
- Camera does not work.

Everything else is untested on Cheip OS and stays in `missing` in
`device.json`: GPU acceleration, audio, headphone jack, modem, SMS, mobile
data, calls, sensors, rotation, vibration, buttons, CPU scaling, suspend,
battery, charging, IR, NFC, FM radio, GPS, hardware video decode. Fingerprint
is missing and not tested. I did not copy any result from the Redmi 9C NFC
or another device.

The Nura beta (Plasma Mobile on the same kernel) booted on this phone and
most hardware worked there, but I do not count that as Cheip OS. It only
helped me debug the kernel and touch.

## Install (steps I ran)

These are the steps I ran on this phone. They replace Android.

Before anything:

- Unlock the bootloader (Mi Unlock). Unlocking erases the phone.
- Back up your files. I backed up 3.5 GB over ADB and copied DCIM (49 GB)
  separately before flashing.
- Back up the unique partitions `nvram`, `nvdata`, `nvcfg`, `persist`,
  `proinfo`, `protect1`, `protect2` (IMEI, MAC addresses, calibration) with
  `mtkclient` in BROM mode. Keep two copies. The install itself does not
  write to them.
- Keep the MIUI 12.5 fastboot ROM for your region. I used
  `V12.5.7.0.RGGEUXM` and took `vbmeta.img` from it.
- Keep a way back to Android: `flash_all.sh` / `flash_all.bat` from the MIUI
  ROM, or MiFlash in **clean all** mode. Never use `flash_all_lock`, never
  relock the bootloader, and never run `fastboot flashing lock`.

Risks I hit:

- `fastboot flash vbmeta` failed several times with USB error 22. If that
  happens before a reboot, do not boot the phone in that state. I wrote
  `vbmeta` with flags 3 using `mtkclient` in BROM mode instead: power off,
  hold Volume Up + Volume Down, connect USB, then write the flags-3 vbmeta
  image. Keep `mtkclient` and UsbDk ready.
- A bad boot image can leave the phone black. BROM + `mtkclient` and SP
  Flash Tool recovered mine.
- `fastboot boot` does not work on this bootloader. Images have to be
  flashed.

With the phone off, hold Volume Down + Power until FASTBOOT appears, then:

```sh
fastboot getvar product              # must say: product: begonia
fastboot flash userdata xiaomi-begonia.img
fastboot flash boot boot.img
fastboot --disable-verity --disable-verification flash vbmeta vbmeta.img
fastboot reboot
```

The boot image is called `boot.img`. The first boot took 2 to 3 minutes;
the screen stayed black with the backlight on for a while. If the screen
stays grey after the boot, check that `/run/user/10000` exists and is owned
by `user` (the permanent fix is in `pkg/cheip-pre-begonia`).

Back to Android: run `flash_all.sh` or `flash_all.bat` from the MIUI ROM
(not `flash_all_lock`). I also went back with Magisk 31.1 on the stock boot
image and `vbmeta` with verification disabled to read logs. Details are in
`scripts/rescue-stock-magisk.md`.

## What is here

| Path | What it is |
|---|---|
| `device.json` | device data, maintainer, tested version, works and missing |
| `install.json` | fastboot steps for the installer |
| `PROGRESS.md` | log of what I tried, what passed, what failed |
| `kernel/` | 130 numbered patches and config for Linux 6.16.4, plus `kernel/README.md` with the pinned commit and sha512 |
| `pmaports/linux-postmarketos-mediatek-mt6785/` | kernel APKBUILD and the out-of-tree module tarball (Wi-Fi/BT/FM/GPS, CCCI modem, TFA98xx, VCODEC, VPU) |
| `pkg/` | `cheip-device-xiaomi-begonia`: `shell.env`, `cheip-shell.service`, `cheip-session-begonia`, `cheip-pre-begonia`, udev rules, firmware import service and script |
| `device-xiaomi-begonia/` | pmaports device package and `deviceinfo` |
| `firmware/` | read-only first-boot import from the phone's `vendor` partition, and a local MIUI extractor |
| `sources/` | darkonline's sources: `begonia-support`, `begonia-config`, `begonia-wifi`, `begonia-modem`, `begonia-gps`, `begonia-audio`, `begonia-fp`, `begonia-vcodec`, `begonia-vpu`, and patched `packages/` |
| `scripts/` | helper scripts, including `stage-begonia-support.sh` and `first-boot-dump.sh` |
| `build.sh` | build script for pmbootstrap; checks the pinned kernel tarball sha512 |

No proprietary firmware, phone data or private keys are in this folder. On
first boot `begonia-import` reads calibration data from the phone's own
partitions, read-only. The stock chroot binaries and firmware come from the
phone's MIUI partitions.

## Kernel

Linux 6.16.4 from `mt6785-mainline/linux`, pinned to commit
`203a993f86cdd71d2936ee0f301f733f5a15afcd` (tag `6.16.4-r0`). The tarball
sha512 is in `kernel/README.md`, in the kernel APKBUILD and checked in
`build.sh` before the build. The boot image is `boot.img`.

Touch patches after the first boot:

- `0129` parses the frame from offset 0, retries the SPI read 3 times and
  drops out-of-range points. The earlier offset-1 version broke all touch
  events on the phone.
- `0131` clamps the right and bottom edge to `max - 1` for the compositor
  window. It is in the tested `r111` kernel.

## Build

`build.sh` copies the device and kernel packages into `$APORTS` and builds
them with `pmbootstrap`. Defaults are on for a full image:

- `BEGONIA_BUILD_SUPPORT=1` stages and builds `begonia-support` (systemd).
- `BEGONIA_BUILD_PATCHED=1` injects and builds patched `mesa`, `modemmanager`,
  `libcamera` and `iio-sensor-proxy` from `sources/packages/`.
- `BEGONIA_BUILD_LIBFPRINT=1` adds `libfprint` (opt-in).
- `BEGONIA_FW_DIR=<dir>` points to a local folder with MIUI firmware for a
  local build. Never use it in public CI.

The systemd fix for the Cheip UI is one line in
`packaging/postmarketos-ui-cheip/APKBUILD`
(`options="... pmb:default-systemd pmb:support-systemd"`). It is outside the
device folder and needs its own pull request.

## Credits

- [darkonline/nura-xiaomi-begonia](https://github.com/darkonline/nura-xiaomi-begonia):
  the Linux port, kernel patches, out-of-tree modules, services and packages.
  Repo code MIT, kernel and modules GPL-2.0-only.
- [Dinolek](https://github.com/Dinolek) and `mt6785-mainline`: upstream
  postmarketOS port and kernel tree.
- [eyesblue/begonia-linux](https://github.com/eyesblue/begonia-linux): another
  begonia port on kernel 7.4.
- Device request: [cheip-os#220](https://github.com/cheipstudio-cmyk/cheip-os/issues/220).
