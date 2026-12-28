# Progress record: Xiaomi Redmi 9C NFC (`xiaomi-angelican`)

This is a record of what I tried on the phone, what happened and what is
left. Only results seen on this phone are here. Raw serial and kernel logs
stay outside the repository; build details are in `mainline/README.md`.

## Phone and working base

- Model M2006C3MNG. `ro.product.device` is `angelican` (seen in the
  captured `getprop`; the phone was not connected when I wrote this, so I
  could not run `adb shell getprop` again). Folder and `device.json`
  codename: `xiaomi-angelican`.
- Stock system: MIUI V12.0.14.0.QCSEUXM, Android 10, kernel
  `4.9.190-perf-g726745c074e7`, bootloader unlocked.
- Root on stock: Magisk v31.1 patched boot image (`new-boot.img`), ADB
  shell granted root.
- Base for every test: Android 10 with Magisk root and USB debugging. The
  loop was: flash a test boot image, watch USB and the serial console, go
  back to Android, read logs, build the next version. Image names carry the
  version.

## Setup, logs and downstream kernel (2026-12-27 and 28)

- Collected logcat, dmesg, dumpsys, pstore, tombstones, ANR and dropbox on
  the rooted stock system. Summary in `logs/README.md`; the raw logs are
  not in the repository.
- Saved the official MIUI fastboot ROM for `angelican_eea` and checked its
  MD5. `fastboot fetch` fails on this phone, so the ROM is the way back to
  Android and the source of the stock `boot.img`.
- Built the downstream Linux 4.9.196 kernel from
  `steftim/kernel_xiaomi_angelican` commit
  `7b1c75eac39a268307812e9f3aec3fe32dd87af1` with three patches
  (`Image.gz-dtb` 11 359 268 B) and the three pmbootstrap packages from
  `build.sh`. I did not run the image step or boot this kernel.
- Started the mainline MT6765 tree from
  `Linux-Mainline-on-MT6765/linux-mt6765` commit
  `00bf501d5d6c2ba18a177b35226c5b0a870431f6` (Linux 7.4.0-rc7) with the 13
  dandelion patches and an angelican DTS.
- `fastboot boot` does not run the image on this LK: it accepts Sending and
  Booting but boots the flashed boot partition. I tested this with the
  stock boot image too. From then on every test used
  `fastboot flash boot <image>`.
- LK also requires an AVB vbmeta and footer after the boot image sections.
  Images without it loop at the Redmi logo before the kernel runs. The
  packaging script now copies the stock AVB tail with `--avb-from`.

## v1 to v14: getting the kernel past LK

- v1 to v3: images without the AVB tail. LK rejected them and the phone
  looped at the Redmi logo. Mainline never ran.
- v4 to v6: with the AVB tail LK accepted the image, but the screen stayed
  on the Redmi logo and there was no USB. I tried debug markers in
  `head.S` and `setup_arch` and read pstore. Nothing appeared: the
  mainline DTB was failing in LK before the jump to the kernel.
- v7: first real mainline log. With the stock DTB and
  `earlycon=memcon,0x47d1f000`, pstore captured the kernel start, GICv3,
  timer and CPUs 0 to 3. CPU4 failed to come online. The hardware watchdog
  armed by LK reset the phone at about 12 seconds. There was still no USB.
- v8 and v9: mainline DTB failed in LK. First `No node __symbols__ in main
  dtb`, then `Couldn't find 'chosen' symbol in main dtb`. I dumped the
  stock `dtbo` from Android; its `__fixups__` lists 49 symbols that LK
  looks up in the main DTB. The stock DTB has all of them.
- v10: added the `chosen` label and disabled stub nodes for the missing
  symbols. The overlay passed and LK then stopped on the missing SCP node.
- v11: added the stock `scp@10500000` node. SCP loaded, then LK hung in
  `reserved_memory_conflict_check`: my fixed `/reserved-memory` children
  overlapped the regions LK adds itself.
- v12 to v14: removed the fixed reserved-memory children, then tried a
  root-level ramoops node and placeholder labels. The phone did not leave
  a kernel log in those tests, so the result was not clear from the phone
  alone.
- v15: copied the stock `/reserved-memory` layout (six children without
  `reg`, labels for `consys_mem` and `wifi_mem`) and put the ramoops node
  under the root. This booted.

## v15 to v17: root shell over USB

- v15: the phone enumerated as `1d6b:0104` (USB ACM gadget, serial
  `ANGELICAN0001`, COM11 on Windows). Root shell on `/dev/ttyGS0`;
  `uname` showed `7.4.0-rc7-mt6765`, 8 CPUs. Problems: `simplefb` failed
  with -12 because the DTS used framebuffer base 0x7ec50000 and the real
  LK framebuffer is at 0x7ef50000; CONSYS and WiFi failed with -22; there
  was no mediatek-drm card; the touch driver was the wrong one
  (`nt36xxx-spi` asking for `novatek_ts_hlt_fw.bin`).
- v16: fixed the framebuffer base. `simple-framebuffer` `fb0` came up at
  736x1600x32 with fbcon, without backlight. CONSYS init and
  `wifi-fwdl-fullmac` worked with their built-in firmware and registered
  `phy0` and `wlan0`. PowerVR firmware loaded; DRM had `card0` vgem and
  `card1` powervr only. `mt6397-rtc` registered `rtc0`. Touch with
  `nt36xxx-spi` read chip id 0x00 and failed with -6: the touch part is a
  ChipOne TDDI on SPI3, not Novatek.
- v17: added `mode-recovery = <0x0010>` and
  `mode-bootloader = <0x2000>` to the MT6357 RTC node and removed the
  unused syscon-reboot-mode. A small static `/bin/reboot2` helper reached
  fastboot (`18d1:d00d`) in 2.1 seconds with no key combo. I restored
  Android through fastboot. In expdb12 the session after `reboot2` has the
  same `[FASTBOOT] reboot to boot loader` line as `adb reboot bootloader`.

## v18 and v19: touch driver

- v18: built the vendor `chipone_tddi` driver into the kernel as `=y`
  with the touch node `compatible = "chipone-tddi"` on SPI3. The phone
  did not enumerate USB for more than a minute. The manual key combo
  worked; Android was restored and expdb13 had no mainline trace.
- v18m and v18m2: built the driver as a module to capture the failure. A
  first module run produced an Oops. Cause: the 7.4 tree's compat shim
  `include/linux/of_gpio.h` returns `-ENOSYS` (-38) from
  `of_get_named_gpio()`; the driver ignored the failure and later called
  `input_unregister_device(NULL)`, which Oopses and killed PID 1 when the
  driver was built in.
- Fix: `cts_platform.{c,h}` use `fwnode_gpiod_get_index()` and
  `gpiod_*` with the existing `chipone,irq-gpio` and
  `chipone,rst-gpio` properties, `cts_sysfs.c` uses
  `desc_to_gpio`/`gpiod_get_value`, `cts_driver.c` checks the return of
  `cts_init_platform_data()`, and cleanup only unregisters a non-NULL
  input device. The fix is in my local driver copy and was sent to the
  owner of the tree; it is not in this repository.
- v18m2 with the fix: `insmod` returned 0. The driver parsed interrupt
  GPIO0 (gpio 512, irq 15), reset GPIO174 (gpio 686) and X/Y 720/1600;
  registered `input3` `chipone-tddi` (`event3`); read `hwid 991110`
  over SPI; got boot mode 5 (`SPI-PROG-BOOT/INVALID-BOOT`) and fwid
  `ffff`; created `/sys/class/touchscreen/ICNL9911C`; and bound to
  `spi3.0`. At about 15 seconds the firmware work asked for
  `chipone_firmware.bin`, did not find it and entered `0(IDLE-BOOT)`.
- v19: built-in fixed driver plus the stock `chipone-tddi-truly.bin`
  (62 012 B, version 0231) as `/lib/firmware/chipone_firmware.bin` in the
  initramfs. Gadget came up at 11 seconds. The driver probed at boot
  without panic and read `hwid 991110`. At about 15 seconds:
  `Update firmware to sram ver: 0231 size: 62012`, `fw crc:
  0xc8c5f0fb`, and the SRAM CRC matched. Then `Enter normal mode` failed:
  `CTS-TCS crc error: recv ffff != 8c01 calc`, `Read boot mode failed
  -5`, the chip stayed in `0(IDLE-BOOT)`, `fw id: 0x00`, reset, and
  `Start device successfully`. The SPI path forces `to_flash=false`, so
  only SRAM was written and the flash was not touched. Touch input does
  not work.
- I restored Android 10 with Magisk after v19 and confirmed root. The
  phone is not connected to USB when I write this, so the last state I
  could check is the restored Android.

## What failed or is unresolved

- Cheip OS itself: no Cheip OS image has been built, flashed or booted.
  `device.json` has no `tested` version, `works` is empty and all 21
  subsystems are in `missing`.
- Panel: no driver for the Chipone ICNL9911C. `mediatek-drm` does not
  create a card. The init sequence is in the stock kernel and LK binaries
  (`icnl9911c_vdo_hdp_boe_xinli`, `icnl9911c_vdo_hdp_boe_tianma`, LK
  `[LK/LCM]icnl9911c----tps6132----cmd=...`) and has not been extracted.
- Touch: why the firmware in SRAM (CRC ok) does not enter normal mode. Open
  causes: program address, timing of `Enter normal mode`, reset or bias
  GPIO levels, the panel not being powered or initialised, or the other
  firmware variant `chipone-tddi-tianma.bin` (61 864 B).
- Display output: only `simplefb` on the LK framebuffer, no backlight and
  no DRM/KMS driver for the panel. The PowerVR firmware loads but there is
  no Mesa/GPU stack for Cheip OS.
- Charger, PMIC, battery, sensors, audio, modem, calls, SMS, mobile data,
  camera, microphone, suspend, charging, fingerprint and Waydroid are not
  done. Charger and PMIC nodes in the DTS still need checking against the
  angelican stock DTB.
- Recovery: when mainline hangs the phone does not reboot to fastboot by
  itself. I hold Power for about 15 seconds, then Volume Down and Power.
  The first Oops in a gadget shell left the tty echoing with no shell
  reading; the key combo was the way out.
- Not verified while writing: live `adb shell getprop ro.product.device`
  (phone disconnected), the full Cheip OS install in `install.json`, and
  any Cheip OS version (none exists yet).
