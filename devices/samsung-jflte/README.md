# Samsung Galaxy S4 (`samsung-jflte`)

[Magyarul](README.hu.md)

GT-I9505, the Snapdragon variant of the S4: APQ8064 (Snapdragon 600, four
Krait cores up to 1.89 GHz), 2 GB RAM, Adreno 320, 1080×1920 Super AMOLED,
BCM4335 Wi-Fi. The Exynos S4 (GT-I9500) is a different phone and is not
covered.

## Install

Cheip OS runs from the internal memory (userdata). Android is gone after
this; back up the phone first, and copy the `efs` and `modemst*`
partitions to the PC (they hold the IMEI). Steps in
[`install.json`](install.json). The short form:

1. Unlocked bootloader and TWRP (any custom-ROM S4 already has both).
2. In TWRP, write `lk2nd.img` (`lk2nd-msm8960`) to the `boot` partition.
3. In TWRP, write the Cheip OS image (`samsung-jflte.img`) to `userdata`,
   for example `cat samsung-jflte.img | adb shell -T "dd of=/dev/block/platform/msm_sdcc.1/by-name/userdata bs=4M"`.
4. Reboot. lk2nd starts the kernel from the image (extlinux), no
   `fastboot flash boot`: the kernel + initramfs (22 MB) do not fit the
   10 MB boot partition anyway.

Back to Android: restore the TWRP backup or flash a ROM from TWRP
(Volume Up + Home + Power).

## What's here

- [`device.json`](device.json): status, what works.
- [`APKBUILD`](APKBUILD) + `files/`: the `cheip-device-samsung-jflte`
  package, installed next to `postmarketos-ui-cheip`:
  - `brcmfmac-s4.conf`: `feature_disable=0x82000` turns off the firmware
    supplicant and SAE of the BCM4335 (firmware from 2013). With them on,
    the 4-way handshake never finishes on WPA2 routers that still offer a
    TKIP group cipher (many ISP routers), and the shell reports a wrong
    password. `roamoff=1` as on other old brcmfmac phones. Needs a reboot,
    not a module reload: reloading leaves the chip dead (`-110`) until the
    next boot.
  - `50-s4-wifi.conf`: NetworkManager without MAC randomisation and Wi-Fi
    power save, PMF optional.
  - `shell.env`: `SLINT_BACKEND=linuxkms-skia-opengl`. The `*-mdp`
    backends write the MSM8226 MDSS registers at `0xfd900000` through
    `/dev/mem`; on APQ8064 (MDP4) that address is something else and the
    screen goes dark. Plain KMS with the GPU works at 60 Hz.
  - `s4-backlight.start`: the backlight stays at `bl_power=4` after the
    shell starts (its screen-on path is Lumia-specific); this turns it on
    once after boot. To be replaced by a proper fix.
- [`kernel/`](kernel): `linux-postmarketos-qcom-apq8064` pointed at the
  [apq8064-mainline](https://github.com/apq8064-mainline/linux)
  `s4_staging` branch, with the pmaports config merged with the branch's
  `qcom-apq8064_defconfig` (adds cpufreq, WCD9310/SLIMbus audio, MAX77693
  charger, thermistor; no pmaports option is lost). The pmaports kernel
  (commit `9e45147`) boots too, but its CPUs stay at 384 to 918 MHz with no
  cpufreq and it has no sound card.

## Status

Works: display, touch, GPU (freedreno, Skia GL), Wi-Fi, audio (speaker),
charging and battery, USB networking, power/volume/home keys, CPU
frequency scaling.

Missing: rotation, camera and flashlight (kernel support is in
`s4_staging`, the shell side is Lumia-specific), Bluetooth (not tested),
modem, deep sleep.
