# Motorola Backflip (`motorola-backflip`)

Motorola MB300 "motus": Qualcomm MSM7201A (ARM1176, 806 MHz, VFPv1, **no
NEON**), 256 MB RAM, 320x480 MDDI panel, Adreno 130 GPU, slide-out QWERTY
with a rear "minipad". AT&T/Telcel band variants share one board (the
"morrison" interconnect PCB in the stock board file).

256 MB RAM is below the 1 GB line in [PORTING.md](../../docs/PORTING.md):
Cheip OS runs (the shell is modest), but heavy web content does not. This
device is the proof that the GPU/UI story works on fixed-function hardware;
see [docs/GLES1-UI.md](../../docs/GLES1-UI.md).

## Status (bring-up, wip)

Works on mainline (7.4-rc2 + `htc-dream` branch): boot chain (U-Boot →
zImage+DTB), fb0 panel, timers/VIC, I2C bus, pcom clocks/regulators,
ADP5588 keyboard incl. slide detect.

In tree, awaiting hardware test: `st,lis331dlh-accel` node, new
`drivers/iio/magnetometer/ak8973.c` (port from stock), b43 SDIO id for the
BCM4325 + `mmc-pwrseq-simple` WiFi power. Written on the Dream side, not
yet motus-tested: touchscreen path, GPU present.

To write (constants live in `device.json` notes + the board dts TODO
block): key08 (touch + flip), minipad, SFH7743 proximity, LM3535
backlight/ALS, bq27505 fuel gauge, MT9P012 camera (needs the MSM camera
mux first).

## Kernel

`kernel/` carries the motus-specific patches on top of the shared
MSM7201A platform work (`htc-dream` branch of the Dream's
`linux-mainline` tree):

- `0001-iio-magnetometer-add-ak8973-driver.patch` — new AK8973 IIO
  driver + binding, protocol from the stock `drivers/misc/akm8973.c`
- `0002-wireless-b43-BCM4325-sdio-id.patch` — b43 SDIO match entry for
  the Backflip's combo chip (b43 already has the 4325 LP-PHY)
- `0003-arm-dts-qcom-motus-board-sensors-wifi.patch` — board DTS:
  keyboard, accel (+ mount-matrix), compass, sdc2/WiFi pwrseq; a
  comment block carries the constants for the drivers still to come
  (key08 touch + flip slider, SFH7743, LM3535, bq27505, MT9P012)
- `config-additions` — IIO sensors + b43 for the device defconfig

Base caveat while the Dream port is unmerged: 0003's DTB line
(`qcom-msm7201a-motorola-motus.dtb`) and the `qcom-msm7201a.dtsi` it
includes come from the Dream's platform patch set; apply these on top.
Development tree (build + on-device notes):
the maintainer's decomp tree (ask for it in the issue; it is not published as a repo): `backflip/NOTES.md` and `dream-mainline/linux-mainline` (`htc-dream` branch);
`backflip/mainline/build.sh` packages the `motus-mainline.img` boot
image (appended DTB, modules + dropbear SSH in the initramfs,
`root@192.168.0.202` over the USB cable).

## Firmware

Not redistributable — pull from the device (`adb shell`):

- WiFi b43 firmware: cut from a Broadcom fullmac release with
  `b43-fwcutter` (the phone's own
  `/system/etc/wifi/sdio-g-cdc-reclaim-wme.bin` is fullmac-only and
  unusable for b43); the board's `nvram.txt` (PA trims, RSSI) comes off
  the phone and belongs in `firmware/` once its licensing is settled.
- modem/DSP: the AMSS blobs are needed for calls/SMS/audio routing;
  extraction path documented in the decomp tree (`radio/`, `dsp/`).

## Install

U-Boot (`backflip-uboot` in the decomp tree) chainloads from the microSD
or the recovery partition; the stock fastboot never enumerates USB, so
plan for `dd` of `boot-mainline` images as root or the U-Boot menu. Full
steps once the update plumbing per device exists (see `install.json`, to
be written).
