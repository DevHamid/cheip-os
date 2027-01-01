# Xiaomi Redmi 9C NFC (`xiaomi-angelican`)

Port of Cheip OS to the Xiaomi Redmi 9C NFC, model M2006C3MNG. Android
reports the device as `angelican`; the folder name is
`xiaomi-angelican` to match the postmarketOS name. The phone has a
MediaTek Helio G35 (MT6765G) with eight Cortex-A53 cores, a PowerVR GE8320
GPU, 2 to 4 GB of RAM and a 720x1600 IPS LCD. The display and touch part is
a Chipone ICNL9911C. The CPU is 64-bit, so the port is `aarch64`.

**Cheip OS boots on the phone.** Since v35 the Cheip OS image built with
pmbootstrap reaches the Cheip UI menu on the mainline 7.4 kernel; since
v36 the stock touch firmware is embedded in the kernel so the touchscreen
works from the initramfs at cold boot, and Wi-Fi and Bluetooth work. Since
v37 the postmarketOS zram service is no longer enabled, because
`cheip-shell` sets up zram itself.
`device.json` lists `display`, `touch`, `usb`, `wifi` and `bluetooth`
in `works`; 16 subsystems remain in `missing` and there is no `tested`
release yet (`status` is `port`).

## Where the port stands

- **v37 Cheip OS image (2026-12-31, current)**: built with pmbootstrap
  (`pmbootstrap install --password cheip --add cheip-device-xiaomi-angelican`,
  kernel `7.4.0-rc7-mt6765 #1-postmarketOS`, built 13:04:09 UTC) and
  flashed with fastboot (`boot` and `userdata`). The only change since
  v36 is in `pkg/cheip-device-xiaomi-angelican` 0.1-r3: the post-install
  and post-upgrade scripts remove `postmarketos-zram-swap` from the
  default runlevel. Its `zramstart` asks for `zstd`, which the built-in
  zram does not offer (`lzo-rle` and `lzo` only), so the service ended
  `stopped`; `cheip-shell` sets up `/dev/zram0` itself. The kernel config
  is unchanged. The boot image `boot-cheip.img` is 67 108 864 B, sha256
  `967f8fbab9f22d8564c05a343bde4eff0215df0600cfb489e03a229b7cb74f56`; the
  root filesystem `xiaomi-angelican.img` is 2 014 314 496 B, sha256
  `84b286b3e0f7449fee669aa3b61ed3e3b087f8f2cbbfb1690065c5e353ede402`;
  `vmlinuz` is 11 563 768 B, sha256
  `1872673862ff8194d1a60d812bb3dde84debe97e8dab76ca1610c3be66cd0112`
  (kernel package `linux-xiaomi-angelican-mainline-7.4.0-r0.apk`,
  13 430 668 B, sha256
  `4f20b1e04b56eb00e4c3a4db9ced1fdbad07ad20484268a9f03edb1ca3a9c5df`);
  the initramfs is 9 494 830 B, sha256
  `c97812202c3b13e68ef58068041495b4a2aa2938bb68e306f5df3b6996f64f33`
  (same as v36); the DTB is 64 452 B, sha256
  `9c5b2cf9c972a69dd64829950a450fa1511869278e7347a5d8f5a71cb45819fb`.
  The kernel config is 214 738 B, sha256
  `78d872525cdfe51b0916b95da61c5692f9ce10515f2bc50b6a75c9ab17eaee7b`
  (`angelican_defconfig` and its alias are identical).
- **v36 Cheip OS image (2026-12-31, history)**: built with pmbootstrap
  (`pmbootstrap install --password cheip --add cheip-device-xiaomi-angelican`,
  kernel `7.4.0-rc7-mt6765 #1-postmarketOS`, built 12:31:37 UTC) and
  flashed with fastboot (`boot` and `userdata`). Changes: the stock touch
  firmware `chipone_firmware.bin` is embedded in the kernel through
  `CONFIG_EXTRA_FIRMWARE`; `CONFIG_ZSMALLOC=y` and `CONFIG_ZRAM=y` are
  built in; `modemmanager` and `polkit` are no longer in the OpenRC
  default runlevel (both are D-Bus activated on demand);
  `angelican-cpu-governor` is in `default` instead of `boot`; and
  `pkg/cheip-device-xiaomi-angelican` 0.1-r2 adds a `.post-upgrade`
  script so the runlevel changes also apply on package upgrades
  (apk-tools 3 does not run `.post-install` on an upgrade). The boot image
  `boot-cheip.img` is 67 108 864 B, sha256
  `91abe0d6abab638ce2b9b8dfc3f8ddbae8eb12ac806f84c2ffbd021f2080973f`;
  the root filesystem `xiaomi-angelican.img` is 2 014 314 496 B, sha256
  `0a3b2e8535d87517a6e14bf488b981d1ca33daa9fdf234ae7e8836c5e66c0604`;
  `vmlinuz` is 11 563 768 B, sha256
  `3a74bb640f74c50d57b57ed6e31ce5d7ef8e7bb22bf440ed952d214d3184733c`
  (kernel package `linux-xiaomi-angelican-mainline-7.4.0-r0.apk`,
  13 430 685 B, sha256
  `81335cca6fe004d687cb0edde60bdf726d67a27367b607bc953936b2865fb2ce`);
  the initramfs is 9 494 830 B, sha256
  `c97812202c3b13e68ef58068041495b4a2aa2938bb68e306f5df3b6996f64f33`;
  the DTB is 64 452 B, sha256
  `9c5b2cf9c972a69dd64829950a450fa1511869278e7347a5d8f5a71cb45819fb`.
  The kernel config is 214 738 B, sha256
  `78d872525cdfe51b0916b95da61c5692f9ce10515f2bc50b6a75c9ab17eaee7b`
  (`angelican_defconfig` and its alias are identical).
- **v35 Cheip OS image (2026-12-31, history)**: built with
  `pmbootstrap install --password cheip --add cheip-device-xiaomi-angelican`
  (UI `cheip`, device `xiaomi-angelican`). The root filesystem
  `xiaomi-angelican.img` is 2 014 314 496 B, sha256
  `f2119f897db0bf90f52e2b3359dde0e809706c2edf479e153bce588ac5f7d035`
  (GPT: 487 MiB boot FAT/ext2 partition with vmlinuz, initramfs and dtbs,
  and a 1.4 GiB Linux root partition with 552 packages, including
  `cheip-device-xiaomi-angelican`, `cheip-shell`,
  `postmarketos-ui-cheip`, `device-xiaomi-angelican` and
  `linux-xiaomi-angelican-mainline`). The kernel `vmlinuz` is
  11 501 583 B, sha256
  `1f8d9e2e26d7822c82c654dbb1525de0f72d71c38b0cc84b9e0151e486a78ebc`;
  the untouched pmOS initramfs is 9 494 708 B, sha256
  `661d0c42fc94f8269767e6e7917c14b1432a7f48dfebe506f8cca5d1001e8f79`.
  Both were flashed with fastboot: `boot` and `userdata`. Android was
  replaced; the stock MIUI fastboot ROM is the way back.
- **Boot image recipe**: the raw pmbootstrap `boot.img` does not boot on
  this LK. The working image is repacked from `boot-mainline-v34.img`
  with magiskboot: unpack with `unpack -n -h`, replace
  `ramdisk.cpio` with the untouched pmOS initramfs, set the header
  cmdline to `quiet splash plymouth.ignore-serial-consoles
  plymouth.prefer-fbcon bootopt=64S3,32N2,64N2 buildvariant=user
  pmos_boot_uuid=8caca4c2-d0bc-42ba-981c-0e72c2e52bcd
  pmos_root_uuid=e0cc0d31-70bf-4a0f-b6bf-36a4361aadca
  pmos_rootfsopts=defaults watchdog.handle_boot_enabled=1` and repack.
  The resulting `boot.img` is 67 108 864 B, sha256
  `7042bc4ace2ae02be8261fe98373e54e5aafc2b68b9402f50cfadb672420b19e`
  (kernel, DTB, AVB footer and header from v34, ramdisk and cmdline as
  above). `build.sh` builds this image in step 6 of the image export:
  with `STOCK_BOOT` set to the stock `boot.img` from the MIUI fastboot
  ROM it copies the AVB tail and `os_version` from the stock boot image,
  appends `watchdog.handle_boot_enabled=1` to the cmdline and pads to
  64 MiB. `$OUT/boot-cheip.img` is byte-identical to
  `boot-cheip-normal2.img` for the v35 export.
- **UI, display, touch, USB, Wi-Fi and Bluetooth in Cheip OS**:
  `cheip-shell` starts on `card2-DSI-1` (Chipone ICNL9911C panel,
  720x1600) and the Cheip UI menu is visible on the screen. The touch
  device is `chipone-tddi` (the earlier `cheip-tddi` spelling in this
  README was wrong) and is registered as `/dev/input/event2`; since v36
  the stock touch firmware is loaded from the kernel at cold boot and tap
  and swipe work in the UI. Wi-Fi and Bluetooth were tested on the phone
  and work. USB is a composite gadget (`1d6b:0104`, ACM serial + NCM);
  the host gets 172.16.42.16/24 from the phone's DHCP server and SSH
  works as `cheip` at 172.16.42.1.
- **Touch firmware**: the stock `chipone-tddi` driver requests
  `chipone_firmware.bin`. The vendor file `chipone-tddi-truly.bin`
  (62 012 B, sha256
  `d0452b9b15dce423dc7b557d396d68848b7726ce9ecd802f13deb057f94ec86c`,
  sha512
  `9932caa19defb288b1d19d3bc03d9b2d3bc0b8e185f1abe59d4a369ebb7ea12c8a95f39de01fdcdf4d517505f2f7c7fc63dcdea8b6ca970c5f4e0d23e7cc7df1`)
  is proprietary and not in this repository: `build.sh` verifies its
  SHA-512 and copies it next to `mainline/APKBUILD` as
  `chipone_firmware.bin`; `mainline/APKBUILD` verifies it again and
  copies it to `firmware/` so that
  `CONFIG_EXTRA_FIRMWARE="powervr/rogue_22.87.104.18_v1.fw chipone_firmware.bin"`
  embeds it in `vmlinuz`. At cold boot the initramfs probe finds the
  firmware in the kernel: dmesg shows `Update firmware to sram ver: 0231
  size: 62012` at 5.602 s and `Start device successfully` at 5.849 s,
  before the root filesystem is mounted (6.787 s in the v36 boot, 6.653 s
  in v37). The
  earlier `angelican-touch-rebind` service and the rootfs copy of the
  firmware are no longer used; the post-install and post-upgrade scripts
  remove the old service from the default runlevel.
- **Renderer**: `pkg/shell.env` sets `SLINT_BACKEND=linuxkms-software`,
  `CHEIP_RENDERER=software` and `SLINT_SCALE_FACTOR=2.0`. There is no
  Mesa PowerVR userspace for this GPU: the `pvr` driver in Mesa 26.3.3
  and in current Mesa main has no device entry for the GE8320 BVNC
  22.87.104.18, `pvr_device_info_init` returns `-ENODEV`, and no
  usable `pvr_dri.so` is produced; the GPU is unsupported upstream. The
  kernel `powervr` driver still loads the GE8320 rogue firmware
  (`rogue_22.87.104.18_v1.fw`) and exposes `renderD129`, but GL falls
  back to `llvmpipe`. A test with `mesa-vulkan-imagination`,
  `vulkan-tools` and `libdisplay-info` was removed afterwards. On the
  software renderer the shell log shows "Using Software renderer",
  "backend linuxkms-software, renderer CPU", "fps: fixed 60 (panel
  60 Hz)"; idle use is about 26 CPU ticks per 6 s (about 4 % of one
  core), load average about 0.5.
- **CPU governor**: `pkg/angelican-cpu-governor.initd` runs from the
  default runlevel after `cheip-shell`, sets `performance` on all eight
  cores and re-applies it every 5 s for 24 rounds (120 s), because
  `cheip-shell` writes `schedutil` for the first 60 s after start. The
  post-install and post-upgrade scripts remove it from `boot` and add it
  to `default`. On v36 and v37 cpu0 to cpu7 report `performance` after boot.
- **Reboot observations (v36)**: flashed `boot` (4.23 s) and `userdata`
  (91.56 s) and ran `fastboot reboot` at 12:41:31 UTC on 2026-12-31.
  The phone answered ping at 12:41:46 UTC (15 s after reboot) and SSH at
  12:41:58 UTC (27 s after reboot, uptime 19.8 s). dmesg shows firmware
  0231 and `Start device successfully` at 5.85 s and rootfs mounted at
  6.79 s; after touch IRQ 15 had risen from 0 to 58. `/proc/swaps` lists
  `/dev/zram0` 1 048 572 KiB, priority 100 (compressor `lzo-rle`;
  `cheip-shell` sets zram up itself at boot, so `postmarketos-zram-swap`
  reports `stopped` while the swap is active). `rc-status --all` has no
  failed service; `angelican-cpu-governor` runs in the default runlevel
  and cpu0 to cpu7 are on `performance`; `cheip-shell` logs the software
  renderer. `user.cheip` shows `stopped` after the SSH session (an
  SSH-login artifact, see Known issues). The 6-minute delay before SSH
  answered, seen once in v35, did not reproduce (21 s in v35b, 27 s in
  v36).
- **Reboot observations (v37)**: flashed `boot` (4.28 s) and `userdata`
  (91.71 s) and ran `fastboot reboot` at 13:24:59 UTC on 2026-12-31. The
  phone answered ping at 13:25:15 UTC (16 s after reboot) and SSH at
  13:25:25 UTC (20 s after reboot, uptime 19.0 s). dmesg shows firmware
  0231 at 5.602 s, `Start device successfully` at 5.841 s, rootfs mounted
  at 6.653 s and `Switching root` at 6.738 s. `rc-status --all` lists no
  `postmarketos-zram-swap` entry and no failed service; `/proc/swaps`
  lists `/dev/zram0` 1 048 572 KiB, priority 100, compressor `lzo-rle`;
  `angelican-cpu-governor` runs in the default runlevel and cpu0 to cpu7
  are on `performance`; `cheip-shell` logs the software renderer.
  `user.cheip` shows `stopped` after the SSH session as in v36. The
  6-minute delay before SSH answered, seen once in v35, did not
  reproduce (21 s in v35b, 27 s in v36, 20 s in v37).
- **Pending**: PowerVR GE8320 userspace (not available in Mesa; see
  Renderer), boot time and performance tuning, and the subsystems still
  in `missing`: gpu, storage, modem, calls, sms, mobile-data, camera,
  microphone, audio, sensors, rotation, suspend, charging, battery,
  fingerprint and waydroid.
- Mainline test images v15 to v34 reach a root shell on the phone (kernel
  bring-up before the Cheip OS image). The base is
  [Linux-Mainline-on-MT6765/linux-mt6765](https://github.com/Linux-Mainline-on-MT6765/linux-mt6765)
  commit `00bf501d5d6c2ba18a177b35226c5b0a870431f6` (Linux `7.4.0-rc7`)
  with the 13 dandelion patches. The v28 `Image` is 29 175 816 B, sha256
  `3bdc002bbbbdc3d77e853f60aacae8a0daaaf1b6acb1da2a8621b009ce0b1528`, and
  the v28 DTB is 64 420 B, sha256
  `8bea1e5d9616287980377fe23e4c6bcfb555e16bc834364f4870e9f31abdd6ff`.
  Build details and the full hardware results are in `mainline/README.md`.
  The DTB only boots if it carries the stock-style reserved-memory layout,
  the `scp@10500000` node and disabled label stubs for the 49 symbols the
  stock dtbo overlay needs, and is built with `DTC_FLAGS="-@"`; otherwise
  LK cannot apply the overlay and the phone hangs with no USB.
- Mainline 7.4 is the kernel `build.sh` packages. `mainline/` has the
  seventeen patches (`0000` to `0016`; `0000` is the `chipone_tddi` base
  that `0005` replaces and `0008` to `0016` are the dandelion changes),
  the `APKBUILD` for `linux-xiaomi-angelican-mainline`, the config alias
  and `wrap-mtk-dtb.py`; `device/APKBUILD` depends on that kernel and
  `deviceinfo_dtb` is `mediatek/mt6765-xiaomi-angelican`. `build.sh`
  builds the three packages with pmbootstrap and the fork mainline package
  test v34 booted on the phone with full hardware parity with v33 on one of
  two boots (the other boot left CONNSYS not ready; cause not
  established).
- What worked in the mainline test images before the Cheip OS image: the
  USB gadget console and root shell, CONSYS and Wi-Fi with the built-in
  firmware (`phy0` and `wlan0` registered), PowerVR firmware loaded,
  `rtc0` from `mt6397-rtc`, `reboot2 bootloader` reaching fastboot in
  2.1 s through the RTC reboot-mode, touch input on the Chipone TDDI on
  SPI3 since v21j (multitouch events on `/dev/input/event2`, IRQ 15), and
  since v24 the Chipone ICNL9911C panel: `mediatek-drm` card,
  `mediatekdrmfb` fb0 at 720x1600, fbcon text on the screen and backlight
  control (`panel-icnl9911c`, 0 to 2047). Since v25 DCS readback works
  too: 0x04 (ID) returns the 3-byte payload `80 81 5d` and 0x0A (status)
  returns `0x9c`. Since v26 the panel driver checks 0x0A every 2 s and
  recovers the panel (reset, init table, brightness) when the check fails.
- Touch bring-up: the ChipOne TDDI part on SPI3 works on the mainline test
  kernel since v21j. The stock v1.3.17 vendor `chipone_tddi` driver (in
  `mainline/` as patch 0005) probes after the v18 GPIO descriptor fix and
  reads `hwid 991110`; the stock `chipone-tddi-truly.bin` (62 012 B,
  version 0231) is loaded to SRAM, the chip enters normal mode and the
  driver registers `input2` `chipone-tddi`. The key fix was a fixed 500 us
  delay between the SPI header and data phase
  (`CTS_SPI_HDR2DATA_DELAY_US` = 500), plus `regulator-always-on` on the
  two panel bias rails and the 1.8 V LCM LDO so they are not turned off at
  `regulator_init_complete`. A touch test during v21j produced real
  `EV_ABS` multitouch events and IRQ 15 rose from 18 to 125. The SPI path
  forces `to_flash=false`, so the flash was not written.
- Panel: since v24 the Chipone ICNL9911C (`chipone,icnl9911c`,
  `status = "okay"`) is driven by `panel-chipone-icnl9911c.c` (patch
  0003): a 720x1600 4-lane video-mode panel with reset GPIO45, TPS65132
  bias on i2c6 at 0x3e (enable GPIO168/173), 1.8 V LCM LDO on GPIO178 and
  backlight on GPIO154 plus DCS 0x51. `mediatek-drm` creates a card, fb0
  is `mediatekdrmfb` (720x1600), fbcon console text shows on the screen at
  boot and brightness works through
  `/sys/class/backlight/panel-icnl9911c`. v22/v23 stayed black: v22 used
  `enable-gpios` on `regulator-fixed` (ignored), and v23 used `gpios`
  without `enable-active-high`, so gpiolib-of kept GPIO178 active-low and
  physically low (LDO off). v24 adds `enable-active-high`. Since v25 patch
  0004 fixes DCS readback on MT6765 (DCS 0x37 set-maximum-return-size entry
  before each read, four `readl()` RX words): 0x04 returns the
  long-response payload `80 81 5d` and 0x0A returns `9c` (the stock ESD
  check value). The stock `compare_id` expects `00 80 00` for 0x04; the
  driver only logs the ID. Since v26 the driver polls 0x0A every 2 s while
  enabled and, on a failed check or read error, resets the panel, re-sends
  the init table and restores the backlight; the boolean parameter
  `esd_force_fail` (readable and writable at
  `/sys/module/panel_chipone_icnl9911c/parameters/esd_force_fail`) makes
  the next check fail on purpose to test recovery.
- Power, audio and sensors on the v26 DTS: the BQ25601 charger, the
  MT6357 fuel gauge (`mt6357-battery`: Full, 100 %, 4.446 V, 28.5 C),
  the thermal zones, ALSA card 0 (`NFC`) with the MT6357 codec, the
  SC7A20 accelerometer on SPI4 (about 1 g on Z) and the STK3335-X light
  sensor on I2C1 all bind and report. Since v27 (patch 0006) the light
  sensor driver uses the STK3335-X integration-time tables, so the ALS
  responds (raw 24 at x64 gain and 800 ms in dim ambient light; the lux
  scale is not calibrated). Playback/capture and a real charge cycle
  were not checked yet.
- Camera and I2C on v28: the base DTS sets `mediatek,ch-offset = <0x100>`
  on i2c3/i2c4/i2c6 (the stock `ch_offset_default`), which makes
  `i2c-mt65xx` use the AP shadow register bank and enable the channel via
  SMC; i2c6 stays disabled (panel bias stays on the i2c-gpio bus). In a
  separate v28cam test image with the hi1337 driver and camera DTS
  plus the media config, i2c2/i2c4 transfers worked and hi1337, seninf
  and camsv1 registered (`/dev/media0`, `/dev/video0`); this needed
  `num-lanes` on the CSI PHY nodes (`mipi_csi0` 2, `mipi_csi2` 4).
  Full RAW capture, ISP/demosaic, front HI556/depth OV02B, EEPROM and AF
  are still pending or not ported.
- Downstream kernel (reference only, not built by `build.sh`): Linux 4.9.196
  from [steftim/kernel_xiaomi_angelican](https://github.com/steftim/kernel_xiaomi_angelican),
  commit `7b1c75eac39a268307812e9f3aec3fe32dd87af1`. It builds on WSL with
  GCC 13.3.0 (`aarch64-linux-gnu-gcc`): `Image.gz-dtb` is 11 359 268 B,
  release `4.9.196-shironeko+`, no modules. The three patches in `kernel/`
  apply cleanly to that commit and the config passes `olddefconfig` without
  changes. It has no modern DRM/KMS or Mesa driver for the GE8320, so it
  stays as a reference for bring-up; `build.sh` uses the mainline kernel.
- Root and logs on stock MIUI: the stock boot image was patched with Magisk
  v31.1 (`new-boot.img`, 67 108 864 B, sha256
  `409930a440f09b7a9c94ef5a9089708c1f6f569a90eb8fba15a912ebbb30212a`; the
  kernel still reports `4.9.190-perf-g726745c074e7`) and ADB shell had
  root. Procedure in `magisk/README.md`. The stock logs summary is in
  `logs/README.md`; the raw files (194 files, 22 MB) stay out of this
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
- The bootloader is unlocked (`verifiedbootstate orange`). Waydroid and
  Android are not part of this port; flashing the Cheip OS rootfs image
  replaced Android on the test phone.

## Files

- `device.json`: status and what works. `works` is `display`,
  `touch`, `usb`, `wifi` and `bluetooth`; 16 subsystems remain in
  `missing` and there is no `tested` field yet.
- `install.json`: install steps for the web installer (English, Spanish
  and Arabic).
- `PROGRESS.md`: record of v1 to v37: what was tried, what happened, what
  failed and what is left.
- `kernel/`: downstream package `linux-xiaomi-angelican` (`APKBUILD`,
  config, patches 0001 to 0003, notes in `README.md`), kept as reference;
  `build.sh` does not build it.
- `device/`: package `device-xiaomi-angelican` (`APKBUILD`,
  `deviceinfo`, `kernel-cmdline.conf`).
- `pkg/`: package `cheip-device-xiaomi-angelican` 0.1-r3
  (`APKBUILD`, `shell.env` with the software renderer, CPU governor
  init script, post-install and post-upgrade).
- `mainline/`: mainline 7.4 files used by `build.sh`: DTS,
  `angelican_defconfig` and its alias
  `config-xiaomi-angelican-mainline.aarch64`, seventeen patches (`0000`
  to `0016`: `chipone_tddi` ROCKNIX base, DTS, PowerVR, ICNL9911C panel,
  MT6765 DSI DCS readback fix, stock chipone_tddi v1.3.17 touch driver,
  STK3335-X light sensor, SC7A20 accelerometer, wifi-fwdl fixes, STP BT
  LE commands, speaker on lineout, MMC HS400, DSI lane rate, MT6357 fuel
  gauge SoC, PowerVR MIPS page flush, STP firmware assert text and
  earlycon memcon), `APKBUILD`, `wrap-mtk-dtb.py`, `SHA256SUMS`
  and notes in `README.md`. The compiled DTB is not committed.
- `magisk/README.md`: how the stock boot image was patched with Magisk v31.1
  and how ADB shell gets root, for collecting logs. Not part of the install.
- `logs/README.md`: summary of the logs collected on the stock system and
  the mainline/Cheip OS tests.
- `build.sh`: downloads the pinned mainline kernel tarball to a temporary
  file and checks its SHA-512 before it uses it (a bad cached file is
  downloaded again), needs the PowerVR firmware
  (`rogue_22.87.104.18_v1.fw`) from `FW=<dir>` or
  `~/CheipOS/angelican/mainline-kernel/firmware/powervr/` and checks its
  SHA-512, needs the stock touch firmware `chipone-tddi-truly.bin` from
  `$CNS_DIR` (or `~/CheipOS/angelican/firmware-stock/`), verifies its
  SHA-512 and copies it to `mainline/` as `chipone_firmware.bin`, copies
  the mainline kernel package (`APKBUILD`, config alias, patches `0000`
  to `0016`, `wrap-mtk-dtb.py`, the PowerVR firmware, the touch firmware
  and the five CONNSYS/wifi-fwdl blobs, the latter seven flat next to the
  `APKBUILD` where `prepare()` expects them), the device package and the
  Cheip OS package into pmaports, and builds them with `pmbootstrap`. It
  builds with `--force`, so a changed APKBUILD is rebuilt.

## Known issues

- GPU: PowerVR GE8320 userspace is missing. `gpu` stays in `missing`;
  the shell uses the Slint software renderer. The kernel `powervr` driver
  and rogue firmware load and expose `renderD129`, but Mesa `pvr`
  (26.3.3 and current main) has no entry for BVNC 22.87.104.18
  (`pvr_device_info_init` returns `-ENODEV`), so there is no usable
  `pvr_dri.so`. This is an upstream Mesa limitation, not a device-tree or
  kernel issue.
- Touch firmware: the stock `chipone-tddi-truly.bin` (embedded in
  `vmlinuz` as `chipone_firmware.bin`) is proprietary and not in this
  repository; `build.sh` needs it in `$CNS_DIR` or
  `~/CheipOS/angelican/firmware-stock/` and checks its SHA-512. Since
  v36 the initramfs probe loads it at cold boot (firmware 0231, "Start
  device successfully" at 5.85 s), so no rebind service is needed.
- The raw pmbootstrap `boot.img` has no AVB tail and does not boot on this
  LK (the phone loops at the Redmi logo). `build.sh` (image step,
  `STOCK_BOOT`) repacks it with the AVB tail and `os_version` from the
  stock boot image; recipe in `PROGRESS.md` (v37) and
  `mainline/README.md`.
- Services/residual state: `modemmanager` and `polkit` are D-Bus
  activated on demand and no longer start from the OpenRC default
  runlevel; `rc-status --all` shows no failed service after the v36 and
  v37 boots. Since v37 `postmarketos-zram-swap` is also removed from
  `default`: its `zramstart` asks for `zstd`, which the built-in zram does
  not offer (`lzo-rle` and `lzo` only), so it ended `stopped`;
  `cheip-shell` configures `zram0` itself and `/proc/swaps` lists
  `/dev/zram0` (1 GiB, priority 100). `user.cheip` exits with status 255
  (`XDG_RUNTIME_DIR unset`) when it is started as part of an SSH login; it
  is an SSH-session artifact, not a boot failure. A 6-minute delay before
  SSH answered was seen once in v35 and did not reproduce (21 s in v35b,
  27 s in v36, 20 s in v37).
- DCS readback works since v25 (patch 0004): 0x04 returns the
  long-response payload `80 81 5d` and 0x0A returns `0x9c`. The stock
  `compare_id` expects `00 80 00` for 0x04 and the reason this panel
  answers `80 81 5d` is not confirmed; the driver only logs the ID and
  does not fail on it. Periodic ESD check (0x0A every 2 s) and panel
  recovery work since v26 (patch 0003), tested with the `esd_force_fail`
  hook; how the short video stop for each read looks on the physical panel
  and a recovery after a real panel fault were not checked yet.
- Charger, PMIC and GPIO nodes are copied from dandelion's DTS or taken from
  the live phone tree. On v26 they bind and report: BQ25601 charger, MT6357
  fuel gauge (status Full, 100 %, 4.446 V, 28.5 C), thermal zones, ALSA
  card 0 with the MT6357 codec, SC7A20 accelerometer and STK3335-X light
  sensor (since v27 the ALS and proximity respond; the lux scale is not
  calibrated). Still unchecked or missing: a real charge/discharge, audio
  playback/capture, microphone, modem, calls, SMS, mobile data, camera
  capture (hi1337/seninf/camsv register in v28cam; i2c6 stays disabled on
  the bit-bang for now), suspend, fingerprint and Waydroid.
- The downstream 4.9 kernel has no DRM/KMS or Mesa driver for the PowerVR
  GE8320, so it cannot run the Cheip shell.
- Fastboot on this phone cannot read partitions (`fastboot fetch` fails), so
  the stock `boot.img` and the way back come only from the official MIUI
  fastboot ROM.
- `fastboot boot` does not run the image on this LK. It accepts the command
  but boots the flashed boot partition; `fastboot flash boot` must be used.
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

The full Cheip OS install was run on the test phone: `boot.img` to
`boot` and `xiaomi-angelican.img` to `userdata`, as in `install.json`.
That replaced Android with Cheip OS and the phone booted to the UI menu
(v35, v36 and v37). It is a test build, not a release; `device.json` has no
`tested` version.

Before flashing anything, save the official MIUI fastboot ROM for
`angelican_eea` (V12.0.14.0.QCSEUXM) and check its MD5
`045e97ab3c8fd2aac35eab67f7eb4568`. Fastboot on this phone cannot read
partitions (`fastboot fetch` fails), so this ROM is the only backup and way
back to Android.

1. Unlock the bootloader. This erases all data. The test phone already had
   the bootloader unlocked.
2. Enter fastboot: turn the phone off, hold Volume Down and Power until the
   fastboot screen shows, then connect the USB cable. If Android is running
   with USB debugging, `adb reboot bootloader` also works. On Windows I had
   to attach the phone to WSL with `usbipd`; the native Windows fastboot
   did not see it.
3. Flash the Cheip OS images from a computer with fastboot:

   ```sh
   fastboot flash boot boot.img
   fastboot flash userdata xiaomi-angelican.img
   fastboot reboot
   ```

   Use the repacked `boot.img` from `build.sh` (`boot-cheip.img`, see
   `PROGRESS.md` v37 and `mainline/README.md`); the raw pmbootstrap
   `boot.img` does not boot.
   The boot image contains the pmOS initramfs and the `pmos_boot_uuid` /
   `pmos_root_uuid` of the flashed rootfs image.
4. To go back to Android, enter fastboot again (if the screen is stuck on the
   Redmi logo, hold Power for about 15 seconds, then Volume Down and Power)
   and flash the stock MIUI fastboot ROM with MiFlash or the `flash_all`
   script from the ROM folder. Flashing the Magisk-patched stock boot image
   (`new-boot.img`, see `magisk/README.md`) plus the stock userdata
   restores the rooted Android 10 as well.

Risks:

- The bootloader is unlocked and verified boot reports orange. A bad boot
  image can leave the phone stuck at the Redmi logo with no USB. It does not
  recover by itself; use the key combo.
- `fastboot boot` does not run the image on this LK. `fastboot flash boot`
  must be used.
- Do not write to vendor, modem, nvram, bootloader (lk/lk2), para, recovery
  or super. The test steps only touched boot and userdata.
- Writing userdata erases Android and its data. Back up photos and files
  first.

`install.json` has the full Cheip OS steps with the backup and revert
details.

## Kernel source and checks

`build.sh` pins the mainline kernel to `Linux-Mainline-on-MT6765/linux-mt6765`
commit `00bf501d5d6c2ba18a177b35226c5b0a870431f6`, downloads the tarball
from that commit and checks its SHA-512 before it copies anything into
pmaports:

```
8c9cdb25bd60416c211dc51ccf6cd8c5270abc5240c3f7266a3be15db35cf5cdd8c91ff9a6e77b8aa279f5586c3c9640227e434f2bf2ac07ebdaf741b9ec5ed3
```

The same hash is in `mainline/APKBUILD` for the package source. The script
checks the hash on a temporary file and only then moves it into the cache,
so a cut download never stays in the cache.

The kernel config embeds two firmware files through
`CONFIG_EXTRA_FIRMWARE`: `powervr/rogue_22.87.104.18_v1.fw` (PowerVR
GE8320) and `chipone_firmware.bin` (stock touch firmware, copied from
`chipone-tddi-truly.bin`). Both are proprietary and not in this
repository. `build.sh` takes the PowerVR file from
`$FW/rogue_22.87.104.18_v1.fw` (or
`$FW/powervr/rogue_22.87.104.18_v1.fw`), or from
`~/CheipOS/angelican/mainline-kernel/firmware/powervr/` when `FW` is not
set, and checks its SHA-512

```
f01a4708439c407cbf7704cc4a3f2bdd1ed95c576842e44d8b62d6606d8a4bd5eb57b52b044b6200a166e38b8c27ecd2b91f2f0f4fbdcc279d4f7e015d2ac13c
```

It takes the touch firmware from `$CNS_DIR/chipone-tddi-truly.bin` or
`~/CheipOS/angelican/firmware-stock/chipone-tddi-truly.bin`, checks its
SHA-512

```
9932caa19defb288b1d19d3bc03d9b2d3bc0b8e185f1abe59d4a369ebb7ea12c8a95f39de01fdcdf4d517505f2f7c7fc63dcdea8b6ca970c5f4e0d23e7cc7df1
```

and copies it next to the kernel APKBUILD as `chipone_firmware.bin`.
`mainline/APKBUILD` checks both hashes again in `prepare()`, copies them
to `firmware/` in the kernel tree and stops if a file is missing or
wrong.

The downstream 4.9 kernel (`kernel/APKBUILD`) still pins
`steftim/kernel_xiaomi_angelican` commit
`7b1c75eac39a268307812e9f3aec3fe32dd87af1` (SHA-512
`ae1c4a05dcff18114b921e99267d4ac4af30fcdc414d0052acdbb1ed114bd72c94136a41b2c70906363bffebf7af04e27a39eadc19b7830bfaacd034a98a4a7f`)
as a reference; `build.sh` no longer builds it.

## Credits

- Kernel source: steftim/kernel_xiaomi_angelican.
- Mainline MT6765 work: Linux-Mainline-on-MT6765/linux-mt6765 and
  the Redmi 9A (dandelion) port in this repository.
- postmarketOS references: `linux-xiaomi-cereus` (same drvgen step) and
  `device-xiaomi-rosemary-downstream`.
