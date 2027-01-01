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

## v20 to v21j: touch works, DTB base lesson

- v20: with the v3.4.3 TCS driver and the other stock firmware
  `chipone-tddi-tianma.bin` (61 864 B) the chip still answered `ffff` on
  the TCS path (CRC error `recv ffff != 8c01`). That layer was dropped
  and the stock v1.3.17 `chipone_tddi` protocol (7-byte header, CRC16 in
  normal mode) was ported.
- v21: the v1.3.17 driver probes, but the firmware work fails to open
  `/lib/firmware/chipone_firmware.bin` (-2 ENOENT) because in 7.4
  `filp_open()` from a kworker runs with kthread/init_fs. v21b switched
  `cts_firmware.c` to `request_firmware()` with the bare file name.
- v21b to v21d: SRAM write (62 012 B) and CRC OK, normal mode/SRAM-BOOT
  entered, `Init firmware data` reads X (719) but the Y read (0x8092)
  returns `ff ff ff ff` on every attempt.
- v21e/v21f: probes show the chip answers from 500 kHz to 4 MHz and
  reads of 1, 2 and 4 bytes work; the failure depends on the gap between
  the 7-byte header and the data phase. With logs in between, 0x8092
  passes while 0x8007 still fails.
- v21g: adaptive 100/300 us header-to-data delay. 100 us fails 0x8092;
  300 us passes and all remaining `Init firmware data` reads pass;
  `Start device successfully` at 6.5485 s, `input2` `chipone-tddi`
  registered, IRQ 15 requested and fired. At 32.7 s the kernel disables
  `lcd-bias-pos`, `lcd-bias-neg` and `lcm-ldo18` at
  `regulator_init_complete` (the LK cmdline has no
  `regulator_ignore_unused`), so the TDDI loses its rails and the touch
  read returns zeros.
- v21h/v21i: driver cleaned up to a fixed 500 us header-to-data delay
  (`CTS_SPI_HDR2DATA_DELAY_US` = 500) and `regulator-always-on` added to
  the two bias rails and `lcm-ldo18`. v21h built the DTB without
  `DTC_FLAGS="-@"` (48 010 B, no `__symbols__`); v21i built it with `-@`
  (60 742 B, 235 symbols) from the mainline-style DTS without the overlay
  symbol stubs. Both flashed and rebooted, and neither showed up on USB:
  LK could not apply the stock dtbo overlay (`fdtoverlay` fails with
  `FDT_ERR_NOTFOUND` on the v21i DTB). The phone hung and needed the key
  combo each time.
- v21j: DTB base with the stock-style `/reserved-memory` layout, the
  `scp@10500000` node and disabled label stubs for the 49 symbols the
  overlay's `__fixups__` needs, built with `DTC_FLAGS="-@"`
  (64 322 B, sha256
  `9810a2c9213654ce0ee912cb39ca38a05422a8a79e99512aa5e98c4d68c1fc90`).
  `fdtoverlay` with the stock `dtbo-0.dtb` applies cleanly offline
  (76 root nodes, touch `okay`). Gadget at 10.5 s; the effective cmdline
  is the DTS `/chosen/bootargs`. `dmesg`: hwid 991110, firmware 0231 to
  SRAM, CRC OK, normal mode SRAM-BOOT, `Init firmware data` complete
  (X 719, Y 1599), `Release firmware`, `Start device successfully` at
  5.846 s; at 31.7 s `regulator: Not disabling unused regulators` and
  `lcd-bias-pos`/`lcd-bias-neg` stay `enabled`. `/dev/input/event2` is
  `chipone-tddi`, IRQ 15 fired 18 times at boot. A touch test with
  `dd if=/dev/input/event2 bs=24 count=500` during finger swipes gave
  real `EV_ABS` multitouch events (ABS_MT_SLOT, TOUCH_MAJOR,
  ABS_MT_POSITION_X/Y around 0x2e8/0x30a, TRACKING_ID, PRESSURE,
  BTN_TOUCH, SYN_REPORT) and IRQ 15 rose from 18 to 125. Touch input
  works on the mainline test kernel; the screen stays dark because there
  is still no panel driver.
- Android 10 with Magisk root was restored after v21j; `boot_completed=1`
  and `su -c id` returned root.

## v22 to v24: display bring-up (2026-12-29)

- Panel: the real panel is a Chipone ICNL9911C TDDI (stock LCM driver
  `icnl9911c_vdo_hdp_boe_xinli`, stock dmesg `[Vendor]XINLI
  [IC]icnl9911c`, 720x1600). I wrote `panel-chipone-icnl9911c.c` from the
  vendor driver `icnl9911c_vdo_hdp_boe_xinli.c`: reset GPIO45, TPS65132
  bias on i2c6 at 0x3e with enables GPIO168/173, 1.8 V LCM LDO on
  GPIO178, backlight GPIO154 plus DCS 0x51, 4 lanes, sync-pulse video
  mode, `hs_rate = 553998000`, 884x1654 totals at 60 Hz for the visible
  720x1600 area.
- v22: enabled the panel node (`compatible = "chipone,icnl9911c"`,
  `status = "okay"`), added the driver (Kconfig/Makefile) and
  `CONFIG_DRM_PANEL_CHIPONE_ICNL9911C=y`, and disabled
  `simple-framebuffer`. `mediatek-drm` created a card and attached the
  panel, but the screen stayed black. Cause: `lcd_ldo18` used
  `enable-gpios`, which `regulator-fixed` ignores, so GPIO178 was never
  requested.
- v23: changed `lcd_ldo18` to the unnamed `gpios` property. The screen
  was still black: gpiolib-of forces the regulator-fixed GPIO to
  active-low unless `enable-active-high` is present, so GPIO178 came out
  as "out lo ACTIVE LOW", physically low, and the LDO stayed off even
  though the regulator framework reported 1.8 V. DCS readback was probed:
  `mtk_dsi_recv_cnt()` expects DI-type packets and returns 0 bytes.
- v24: added `enable-active-high` to `lcd_ldo18` (with `gpios = <&pio
  178 GPIO_ACTIVE_HIGH>`), a raw RX dump in `mtk_dsi.c`, and DCS 0x04
  read retries in the panel driver. Result: `gpio-178
  (regulator-lcd-ldo18) out hi`; `vsp`/`vsn` 5.9 V and `vddi` 1.8 V;
  `regulator.3 lcm-ldo18 1800000 uV`, bias rails 5 900 000 uV; DRM
  connected with mode 720x1600; fb0 `mediatekdrmfb`; backlight
  `panel-icnl9911c` 1024 of 2047; fbcon colour framebuffer 45x50 at
  6.13 s. The raw RX buffer showed the panel does answer (0x04:
  `5d5d5d92ce815d5d5d5d5d5d5d5d5d5d`, 0x0A:
  `9c9c9c47069c9c9c9c9c9c9c9c9c9c9c`), but `mtk_dsi` still does not
  parse it to bytes; the panel works without readback. In a visual test
  I set brightness 2047 and wrote `ICNL9911C PRUEBA VISUAL v24 FILA
  1/2/3`, `BRILLO AL MAXIMO 2047` and `BL_POWER CICLO OK` to `/dev/kmsg`
  and cycled `bl_power`. On the phone the console text is visible on the
  screen: the ICNL9911C panel works on the mainline test kernel. Android
  10 with Magisk root was restored after the test (`boot_completed=1`,
  `su -c id` = root).
- The DTS, defconfig, panel driver, `mtk_dsi` log line and the v1.3.17
  `chipone_tddi` driver now live in `mainline/` as patches 0001 to 0005
  (0003 panel, 0004 DSI readback fix since v25, 0005 touch driver).
  They apply clean on `00bf501...` plus the 13 dandelion patches and
  reproduce the tested tree.

## v25: DCS readback on MT6765 (2026-12-29)

- With the display working in v24 the DCS reads still returned 0 bytes.
  I read the stock `DSI_dcs_read_lcm_reg_v2()` (MT6765 dispsys
  `ddp_dsi.c`) again: for every read it queues two command-queue
  entries, first a set-maximum-return-size entry (DCS 0x37, Data0 =
  min(rx_len, 10), Data1 = 0) and then the read instruction, with queue
  size 2. It reads the RX registers as four 32-bit words with `readl()`
  and takes the long-response payload at `read_data + 4` (short
  responses at `read_data + 1`). The stock panel driver also sends a raw
  `0x00033700` before reading 0x04 in `lcm_compare_id()`.
- v25: patch 0004 adds the 0x37 entry before the read on MT6765
  (`mtk_dsi_cmdq()`, `cmdq_size = 2`) and reads the RX buffer as four
  words with `readl()` (logged as `mt6765 RX words: ...`). Result on the
  phone: DCS 0x04 returns a long response, RX words `1600031c ab5d8180
  00000029 00000000`: DI 0x1c, word count 3, payload `80 81 5d` (the
  driver logs `after reset: DCS 0x04 #0 -> 3 bytes: 80 81 5d`). DCS 0x0A
  returns a short response, RX word `1e009c21`: DI 0x21, data `9c` (the
  driver logs `DCS 0x0A -> 9c (expected 9c)`), the value the stock ESD
  check expects.
- The display stays healthy with the new reads: DRM mode 720x1600
  connected, `/dev/dri/card0` to `card2`, `renderD128/129`, backlight
  `panel-icnl9911c` 1024 of 2047, `lcm-ldo18` 1 800 000 uV, bias rails
  5 900 000 uV, GPIO 45/154/161/162/168/173/178 out hi, touch `Start
  device successfully` at 5.85 s, `fbcon: Taking over console` at 15.23 s,
  gadget at 11.0 s.
- The stock `compare_id()` for both the xinli and tianma drivers expects
  `00 80 00` from 0x04; this panel answers `80 81 5d` as a valid long
  response (DI 0x1c, WC 3). I did not find the cause and could not check
  what stock returns on this phone (no compare_id log). The panel driver
  only logs the ID and does not fail on it.
- The v25 Image is 29 110 280 B (sha256
  `d9c092250840cfd34e10de347858584a6c1e3fdf621186605ed176989103272d`),
  `Image-v25.gz` 11 664 040 B, the DTB is the v24 one (64 353 B, sha256
  `fc1ed8d318abf49aa5ba6104273de192fdb4a07512eff3afd5bf0cdd717b19cf`),
  the initramfs is the v21j one, and `boot-mainline-v25.img` is
  67 108 864 B (sha256
  `d4215a248d03bcba15fac84e90b4ae61d5ebfa2164428833395d9ba4a12ad4a6`).
- Patch 0004 is now
  `0004-drm-mediatek-dsi-fix-dcs-readback-on-mt6765.patch` (2 752 B);
  the five patches still apply clean on `00bf501...` plus the 13
  dandelion patches and reproduce the tested tree.
- Android 10 with Magisk root was restored after the test
  (`boot_completed=1`, `su -c id` = root).

## v26: periodic ESD check and recovery (2026-12-29)

- The vendor LCM driver polls the panel from a kworker every ~2 s
  (`lcm_esd_check()` reads DCS 0x0A and expects 0x9c). With DCS readback
  working since v25 the same check can run in the mainline panel driver.
- v26 (patch 0003): the panel driver adds a mutex, a 2 s delayed work
  and counters. Once the panel is enabled the work reads DCS 0x0A; if
  the value is not 0x9c or the read fails, it recovers: hardware reset
  (GPIO45), the vendor init table (sleep out + display on), the current
  backlight level and a new 0x0A read. The first three good checks are
  logged, failures and recoveries always are. The work is cancelled in
  `disable` (outside the lock, so a worker blocked on the mutex cannot
  deadlock) and through a devm action. A test hook, the boolean module
  parameter `esd_force_fail` (0644), makes the next check fail on purpose.
  The raw RX words log in `mtk_dsi.c` (patch 0004) is now `drm_dbg()`
  so that a read every 2 s does not fill dmesg; the upstream `dsi get
  %zd byte` `drm_info()` line is left as it came.
- Result on the phone: checks #1/#2/#3 at 3.05, 5.10 and 7.15 s log
  `ESD check #1: DCS 0x0A -> 9c ok` (2.05 s apart), and `dsi get 1 byte
  data from the panel address(0xa)` appears every ~2 s (7 reads at
  12.8 s uptime) with no `failed to switch cmd mode` and no DSI
  timeouts: reading while video is active (stop, command mode, read,
  restart video) works.
- Forced recovery: `/sys/module/panel_chipone_icnl9911c/parameters/`
  contains `esd_force_fail` (default `N`). `echo 1` before check #10
  (21.49 s) logs `check #10 treated as failed`, `ESD check #10 failed:
  status read error -5, recovering` and `ESD recovery #1 ok` at 22.36 s
  (0.87 s: reset, 200 ms of init delays, init writes, brightness, 0x0A).
  A second `echo 1` hit check #12 (26.47 s) and recovered in 0.87 s
  (`ESD recovery #2 ok`); check #11 in between was good, so the poll
  keeps running after a recovery.
- Other state: DRM connected, `/dev/dri/card0` to `card2`,
  `renderD128/129`, `/dev/fb0` `mediatekdrmfb`, backlight
  `panel-icnl9911c` 1024 of 2047, supplies vsp/vsn 5 900 000 uV and
  vddi 1 800 000 uV, IRQ 15 `chipone-tddi` (`mt-eint` 0, Edge)
  registered, SPI3 147 interrupts, gadget at 11.1 s. Not checked: the
  physical screen during the reads/recovery (no eyes on the panel from
  the gadget shell; no DSI errors logged) and touch with finger swipes.
- Touch node checked against the stock `dtbo-0.dtb` overlay (decompiled):
  `chipone,irq-gpio` GPIO0 flags 0, `chipone,rst-gpio` GPIO174, x-res
  720, y-res 1600, SPI max frequency 9.6 MHz, reg 0; our DTS touch node
  is identical, so the IRQ GPIO open item is closed.
- Artifacts: v26 `Image` 29 175 816 B (sha256
  `a69db9847510499094c3a3f0bb9f3dae5824d51f015dd7ec6df67b18b9262248`),
  `Image-v26.gz` 11 666 398 B (sha256
  `bb09d42533e12d8e2e60351529a89173ad30db1ac10d19b6ce5ed5d017d9b153`),
  DTB same as v24 (64 353 B, sha256
  `fc1ed8d318abf49aa5ba6104273de192fdb4a07512eff3afd5bf0cdd717b19cf`),
  initramfs same as v21j (4 236 317 B, sha256
  `285177a44a7c9b5d1d87b679b7436fb4f6ea8ee28990fa2c4da7e390f494b33c`),
  `boot-mainline-v26.img` 67 108 864 B (sha256
  `76498e1109f0708cade1f081f92b28cf8347fbce91ff464828151412f9018457`).
- Patches: 0003 is now 683 lines (panel driver 644 lines, Kconfig and
  Makefile), 0004 is 70 lines with the `drm_dbg()` RX words line. All
  five apply clean with `patch -p1` on `00bf501...` plus the 13
  dandelion patches and reproduce the tested tree byte-identical
  (0002 unchanged, checked reverse then forward). SHA256SUMS updated.
- Android 10 with Magisk root was restored after the test
  (`boot_completed=1`, `su -c id` = root).

## Power, audio and sensors checked on v26 (2026-12-29 and 30)

These parts were already declared in the v26 DTS and config; I rebooted
the same v26 image (no code, DTS or config change, so there is no new
version) to check what binds and what it reports.

- Charger and gauge: `/sys/class/power_supply/` has `bq256xx-charger`
  (node `charger@6b` on i2c5, `ti,bq25601`: USB online=1, status Full,
  health Good, charge type Trickle, `CONSTANT_CHARGE_CURRENT_MAX`
  1500000 uA, `CONSTANT_CHARGE_VOLTAGE` 4368000 uV,
  `INPUT_CURRENT_LIMIT` 2000000 uA, `INPUT_VOLTAGE_LIMIT` 4600000 uV)
  and `bq256xx-battery` (profile: `VOLTAGE_MAX_DESIGN` 4400000 uV,
  `VOLTAGE_MIN_DESIGN` 3400000 uV, `CHARGE_FULL_DESIGN` 5000000 uAh,
  precharge 180000 uA, termination 240000 uA, `MODEL_NAME` bq25601),
  plus `mt6357-battery` from the MT6357 fuel gauge
  (`/soc/pwrap@1000d000/pmic/fuel-gauge`, `mediatek,mt6357-fuel-gauge`):
  status Full, capacity 100 %, `voltage_now` 4446000 uV, `current_now`
  628 uA, temp 285 (28.5 C); the `platform:mt6357-fuel-gauge` consumer
  is on `5-006b`. `bq256xx-otg-vbus` is registered at 5000 mV,
  disabled.
- Thermal zones: `soc-thermal` 33500, `battery-thermal` 28523 (the
  battery NTC table) and `mt6357-battery` 28500, with
  `cooling_device0/1`.
- The warning `mt6357-battery: Failed to locate of_node [id: -1]` is
  expected: the MT6357 mfd core creates the `mt6357-battery` cell too,
  but the DTS uses the `fuel-gauge` node; the fuel-gauge and battery
  drivers are mutually exclusive ("multiple MT6357 gauges enabled"), so
  only the gauge probes. The `bq2560x_charger` and `switching_charger`
  clients at 0x6b failing with -16 come from the stock dtbo overlay and
  are noise.
- Audio: ALSA card 0 (`NFC`, `Redmi 9C NFC`), codec `mt6357-sound`
  (`vaud28-supply` at `/soc/pwrap@1000d000/pmic/sound-codec`);
  `mt6765-afe-pcm 11220000.afe: mtk_afe_combine_sub_dai(), num of dai
  16`, `mt6765_mt6357 sound: audio-routing not found: using legacy
  probe`, `ASoC: mux CM2_Mux_IO Input Mux has no paths`. `/proc/asound`
  and `/dev/snd` have controlC0, two playback PCMs
  (`MultiMedia1_PLayback` on 0-0 and 0-1) and two capture PCMs (0-2,
  0-3) plus the timer; `Afe_ISR_Handle` IRQ 205 is registered (count
  0). The `pstate` line near the sound probe (0.57 s) is the debug
  warning `early ioremap leak of 1 areas detected`
  (`mm/early_ioremap.c:102`), not audio.
- Accelerometer: `sc7a20` on `spi4.0` (`silan,sc7a20`, `iio:device0`,
  `/dev/iio:device0`) with `mount_matrix`, `sampling_frequency` and
  `in_accel_x/y/z_raw`: x -180, y -4, z 1067 (about 1 g on Z with the
  phone flat), plus `in_accel_scale_available`. The `SPI driver
  st-accel-spi has no spi_device_id for ...` lines are normal OF-table
  matches.
- Light sensor: `stk3310` on `i2c1` 0x47 (`sensortek,stk3335`,
  `iio:device3`, `/dev/iio:device3`) exposes `in_illuminance_raw` (0),
  `in_proximity_raw` (4), the scale and integration-time attributes and
  `in_proximity_nearlevel`. The driver logs `stk3310 1-0047: new
  unknown chip id: 0x5f` because 0x5f (the PDT_ID seen on this phone)
  is not in its chip ID list (STK3335 expects 0x51); `stk3310_init()`
  only logs it and continues, enabling ALS, PS and the PS interrupt.
  `iio:device1` is `MT6357`, `iio:device2` `11001000.auxadc` and
  `iio:device4` `battery-thermal-sensor`.
- Not checked yet: a real charge/discharge cycle, OTG vbus, audio
  playback or capture (no player in the initramfs), microphone, the
  light sensor response to real light (raw stayed 0); there is no
  magnetometer node.
- Raw logs (identical copies on C: and D:):
  `logs/power-audio-v26/test-20261229T230631Z-poweraudio.txt`
  (8876 B) and `...-poweraudio2.txt` (7193 B);
  `logs/sensors-v26/test-20261229T231038Z-sensors.txt` (7566
  B, sha256 `5473b03ea0f5b70f3a908e0416aa5211c501b981135ff9da7b49e93129ee49e3`).
  Android 10 with Magisk root was restored after each test
  (`boot_completed=1`, `su -c id` = root).

## v27: STK3335-X light sensor fix (2026-12-30)

- Starting point (v26): the light sensor `stk3310` on `i2c1` 0x47
  (`iio:device3`) bound and answered on the proximity side
  (`in_proximity_raw` 4 -> 291/320 when `in_proximity_integration_time`
  was raised from 0.000185 to 0.094720/0.378880 s) but
  `in_illuminance_raw` stayed 0 at every integration time tried. A
  regmap dump through debugfs
  (`/sys/kernel/debug/regmap/1-0047-stk3310_regmap/registers`, debugfs
  mounted by hand) showed STATE 0x03, PSCTRL 0x01, ALSCTRL1 0x02,
  FLAG 0x10 = 0x01 (FLG_ALS_DR clear), PS data 0x11/0x12 = 0x0143
  (323), ALS data 0x13/0x14 = 0. The driver message `new unknown chip
  id: 0x5f` was only informational: `stk3310_check_chip_id()` logs it
  and continues, and the channels come from the compatible.
- Cause: the mainline `stk3310` driver's integration-time table (16
  entries, 0.000185 s to 6.062080 s) belongs to the STK3310/STK3311 and
  the driver writes the table index into `IT_ALS[3:0]`/`IT_PS[3:0]`.
  On the STK3335-X (datasheet v1.2; register map and PDT_ID 0x5f at
  0x3E match this phone) only indices 0..6 are valid: `IT_ALS` 0..6 =
  25 ms, 50 ms, 100 ms, 200 ms, 400 ms, 800 ms, 1600 ms; `IT_PS` 0..6
  = 96 us, 192 us, 384 us, 768 us, 1.54 ms, 3.07 ms, 6.14 ms; the
  remaining values are reserved. The values tried in the live test
  (0.094720, 0.378880 and 1.515520 s) wrote indices 9, 11 and 13
  (reserved), so the ALS produced no data. Gains are x1/x4/x16/x64 in
  the STK3335-X datasheet too, matching the driver scale table
  (6.4/1.6/0.4/0.1), so the scale table did not change.
- Proof on v26 (same image, wrote the driver's own table indices 0..6):
  `0.011840` (index 6, chip 1600 ms) at gain x1 gave raw 1;
  `0.005920` (index 5, chip 800 ms) with `in_illuminance_scale` 0.1
  (index 3, chip x64) gave raw 34; the shorter times at x1 (indices
  0, 4 and 5) gave 0 in the dim ambient light.
- Patch 0006 (`mainline/0006-iio-light-stk3310-add-stk3335x.patch`,
  `drivers/iio/light/stk3310.c`): adds a `stk3335_chip_info` selected
  by the `sensortek,stk3335` compatible (and the `stk3335` i2c id)
  with the STK3335-X ALS and PS integration-time tables, its own
  `*_integration_time_available` strings and `iio_info`; adds PDT_ID
  0x5f to the known chip ID list (silences `new unknown chip id:
  0x5f`); read_raw/write_raw/read_avail use the per-chip tables. The
  other chips (STK3013, STK3310, STK3311, STK36C61) keep the original
  16-entry table. `Image` 29 175 816 B, sha256 `bd21648e...`;
  `Image-v27.gz` 11 666 906 B, sha256 `86a7032f...`; `dtb-v27.dtb`
  same as v24; `boot-mainline-v27.img` 67 108 864 B, sha256
  `204e0e21...`.
- v27 on hardware (flash 4.3 s, gadget at 11.05 s): the hardware
  defaults read `in_illuminance_integration_time` 0.100000 and
  `in_proximity_integration_time` 0.000096; the available lists are
  `0.025000 0.050000 0.100000 0.200000 0.400000 0.800000 1.600000`
  (ALS) and `0.000096 0.000192 0.000384 0.000768 0.001540 0.003070
  0.006140` (PS); `in_illuminance_scale_available` is still
  `6.4 1.6 0.4 0.1`. Writing `0.1` (x64) and `0.8` gave
  `in_illuminance_raw` 24 in dim ambient light; back to `6.4` and
  `0.05` gave 0 (the x1/100 ms default also reads 0 there); the
  invalid value `0.001` was rejected (unchanged); `in_proximity_raw`
  4; dmesg has no `unknown chip id` line. Android 10 with Magisk root
  restored (`boot_completed=1`, `su -c id` = root).
- Raw logs (identical copies on C: and D:):
  `logs/light-v27/test-20261229T231651Z-light-v26-it.txt`
  (2411 B), `...-light-v26-regmap.txt` (2274 B),
  `...-light-v26-indices.txt` (3612 B) and
  `test-20261229T232944Z-light-v27-verify.txt` (2337 B).
- Not calibrated: the absolute lux scale is the upstream driver table
  and was not compared with a lux meter; only dim ambient light was
  measured (no bright-light test).

## v28: I2C channel offsets and CSI PHY lanes (2026-12-30)

- Starting point: an earlier camera test on v26/v27 showed the HI1337
  camera powering up on i2c2 0x20 but every i2c2/i2c4 transfer ending in
  `-110` (ETIMEDOUT), and `seninf@1a040000` deferred forever on
  `11c14000.phy` (CSI PHY). i2c3 was fast NACK and i2c6 was already
  bypassed with an i2c-gpio bit-bang for the panel bias.
- Root cause 1 (i2c): the stock DT gives i2c2, i2c3, i2c4 and i2c6
  `ch_offset_default = <0x100>` (i2c2/i2c6 also `ch_offset_ccu =
  <0x200>`). The mainline `i2c-mt65xx.c` already implements
  `mediatek,ch-offset`: with 0x100 it uses the AP shadow register bank
  at offset 0x100 and enables the channel with
  `arm_smccc_smc(MTK_SIP_I2C_CONTROL, ...)` (secure id 2/3/4/6 for
  bases 0x11009000/0x1100f000/0x11011000/0x1100d000). Without the
  property the driver stays on bank 0 and the transfers never complete.
  With `mediatek,ch-offset = <0x100>` on i2c2 and i2c4 the HI1337
  probe completed, read the chip id without `chip id mismatch` and
  dmesg had no I2C/SMC errors.
- Root cause 2 (CSI PHY): `phy-mtk-mipi-csi-0-5.c` requires
  `num-lanes` in the PHY node (`of_property_read_u32(np,
  "num-lanes", ...)`); without it the probe returns `-EINVAL`, the
  supplier never registers and `seninf` stays deferred. `mt6765.dtsi`
  lacked the property; as in the Lenovo DTS, `&mipi_csi0 { num-lanes =
  <2>; }` and `&mipi_csi2 { num-lanes = <4>; }`. Both phys
  (`phy-11c10000.phy.1` and `phy-11c14000.phy.2`), `seninf` and
  `camsv1` then registered.
- Test image `v28cam` (not the base v28): v27 sources plus two
  camera patches (`hi1337-mainline.patch`,
  `cameras-angelican-dts.patch`), the DTS lines above plus
  `ch-offset` on i2c2/i2c4, and the media config enabled in
  `.config` (`MEDIA_SUPPORT`, `MEDIA_CAMERA_SUPPORT`,
  `MEDIA_PLATFORM_SUPPORT`, `MEDIA_CONTROLLER`, `VIDEO_DEV`,
  `VIDEO_V4L2_I2C`, `VIDEO_V4L2_SUBDEV_API`, `V4L2_FWNODE`,
  `V4L2_ASYNC`, `V4L2_CCI`, `MTK_SENINF30`, `MTK_CAMSV`,
  `VIDEO_HI1337`, `PHY_MTK_MIPI_CSI_0_5`; the last is selected by
  `MTK_SENINF30`). Boot image `boot-mainline-v28cam.img`
  67 108 864 B, sha256 `18ed2ac2...`. On hardware: panel ESD check #3
  `DCS 0x0A -> 9c ok`; hi1337 `power on: mclk 24000000 Hz, dovdd
  1800000 uV, avdd 2800000 uV, dvdd 1100000 uV`; subdevs
  `v4l-subdev0 1a040000.seninf`, `v4l-subdev1 hi1337 2-0020`,
  `v4l-subdev2 1a050000.camsv`, `video0 1a050000.camsv video
  stream`, `/dev/media0`, `/dev/i2c-2/4`. The `-16`
  registration errors for the stock overlay's extra camera clients
  (`camera_main@20` etc.) are noise. Android 10 with Magisk root was
  restored after the test.
- Base v28 change: patch 0001/DTS adds only `mediatek,ch-offset =
  <0x100>` on `&i2c3`, `&i2c4` and `&i2c6` (i2c6 stays
  disabled and the panel bias stays on the i2c-gpio bus; the hardware
  i2c6 with ch-offset was not tested). No camera nodes in the base DTS;
  the camera nodes are kept in `cameras-angelican-dts.patch` and that
  patch is rebased on this commit. `angelican_defconfig` is unchanged, so
  the v28 `Image`
  29 175 816 B, sha256 `3bdc002b...`, differs from v27 only in the
  uname build number, timestamp and build-id (30 bytes);
  `Image-v28.gz` 11 666 907 B, sha256 `9b5f72ed...`;
  `dtb-v28.dtb` 64 420 B, sha256 `8bea1e5d...`;
  `boot-mainline-v28.img` 67 108 864 B, sha256 `2159943f...`.
- v28 on hardware (flash 4.26 s, gadget at 11.06 s): ESD checks #1-#3
  ok (`DCS 0x0A -> 9c`), gadget active on `musb-hdrc.0`, i2c
  adapters 1/3/4/5/7 present (i2c3 and i2c4 are `i2c-mt65xx`), no i2c
  timeout, failed channel enable or SMC error in dmesg; only the expected
  overlay `-16` client noise. Android 10 with Magisk root restored
  (`boot_completed=1`, `su -c id` = root).
- Raw logs (outside the repository):
  `logs/cam-test/test-20261229T234039Z-cam-v28-boot.txt`
  (5061 B), `...-cam-v28-topology.txt` (6856 B),
  `...-cam-v28-final.txt` (3055 B) and
  `logs/i2c-v28/test-20261229T234641Z-i2c-v28-live.txt`
  (5312 B). The C: and D: copies are identical (C: `logs` is a link to
  D:).

## v29 to v29h: mainline 7.4 packaging and panel-disable tests (2026-12-30)

- Built the mainline 7.4 tree (`linux-mt6765` commit `00bf501d`) with
  patches 0001 to 0006 in `cheip-os`, using `/home/cheip/build-ml.sh`.
  Build log `/tmp/ml-build.log`, `EXIT=0`. Image 29 175 816 B, the same
  size as v27 and v28.
- Synced `cheip-os/devices/xiaomi-angelican/mainline/` from
  `cheip-os-doc`. Created `APKBUILD`
  (`linux-xiaomi-angelican-mainline`, mainline 7.4, GCC) and the config
  alias `config-xiaomi-angelican-mainline.aarch64`.
- Patched and compiled variants to isolate the v29 boot loop:
  - v29: mainline 7.4 patched tree, flashed
    `boot-mainline-v29.img` (sha256
    `d1d362da...`). Looped: no USB gadget.
  - v29b: serial console variant (sha256 `bab77902...`).
  - v29c: panel disabled (sha256 `ac823d1a...`).
  - v29d: new drivers disabled plus paneloff dtb (sha256
    `b0379629...`).
  - v29e: kernel v28 plus paneloff dtb (sha256 `e4e94d2f...`). Looped
    like v29d.
- Extracted the v28 and v29 kernels: identical configs. v28 boots, v29
  loops. The loop was not the kernel config.
- v29f: identity repack of v28 via magiskboot. Byte-identical to v28
  (sha256 `2159943f...`). Flashed; gadget COM11 appeared. The
  packaging path is sound.
- v29g: v28 kernel plus paneloff dtb built via magiskboot (sha256
  `74c85ef5...`). Looped, no gadget. Root cause: the paneloff dtb was a
  raw standard dtb (magic `d00dfeed`) without the 64-byte Mediatek
  container header (magic `d7b7ab1e`) that the bootloader unwraps; it
  also lacked `__symbols__`.
- v29h: fixed the paneloff dtb. Decompiled the v28 inner dtb, changed
  `panel@0` (`chipone,icnl9911c`) `status` from `"okay"` to
  `"disabled"`, kept `__symbols__`, recompiled, re-wrapped in the
  Mediatek header. Built `boot-mainline-v29h.img` (sha256
  `67a83d8c464b91e291816115c63be0647fc141e34cac43e9b8cbaf9a61aebd86`).
  Flashed; gadget COM11 appeared. Disabling the panel did not break boot.
- The panel driver (patch 0003) and the DSI readback fix (patch 0004)
  remain in `mainline/`. The panel node is `status = "okay"` in the base
  DTS; disabling it (v29h) keeps boot alive, so the panel node itself is
  not the cause of the v29 loop. The loop cause was the dtb container
  format, now understood.
- v29h boots to the serial gadget. Display and touch were not re-tested
  on v29h in this cycle; the panel and touch results from v24 to v28
  (panel works, touch works) stand for the patched tree.
- After testing, restored Android 10 plus Magisk by flashing
  `magisk/patch/new-boot.img`. Verified `sys.boot_completed=1` and
  `su -c id` returns `uid=0(root)` with context `u:r:magisk:s0`.
  `ro.product.device=angelican`, `ro.build.version.release=10`.



- Cheip OS itself: no Cheip OS image has been built, flashed or booted.
  `device.json` has no `tested` version, `works` is empty and all 21
  subsystems are in `missing`.
- Display: resolved on the mainline test kernel in v24 (panel, fbcon and
  backlight work), since v25 DCS readback works too (0x04 payload
  `80 81 5d`, 0x0A status `0x9c`) and since v26 the driver polls 0x0A
  every 2 s and recovers the panel on failure (tested with the
  `esd_force_fail` hook). Open: the panel driver only logs the ID (the
  stock driver expects `00 80 00`); the read-during-video stop and a
  recovery were not checked on the physical screen (only through logs)
  and no real panel fault triggered a recovery; the display is not part
  of a Cheip OS install because no Cheip OS image or Mesa/PowerVR
  userspace exists yet.
- Touch is no longer open on the mainline test kernel (v21j) and the
  driver is patch 0005 in `mainline/`. The touch node was checked
  against the stock `dtbo-0.dtb` overlay and matches it (IRQ GPIO0,
  reset GPIO174, 720x1600, 9.6 MHz SPI). Still to do: a longer touch
  session with finger swipes to confirm orientation on the 720x1600
  panel. `touch` stays in `missing` in `device.json` because Cheip OS
  itself has not been built or booted.
- Mainline DTB: the boot DTB must keep the stock-style reserved-memory
  layout, the SCP node and the overlay symbol stubs, and be built with
  `DTC_FLAGS="-@"`. A clean mainline-style DTS without them hangs in LK
  with no USB (v21h, v21i).
- Camera: the v28 base DTS adds the i2c channel offsets; in the
  `v28cam` test image with the hi1337 driver and camera DTS plus
  the media config, hi1337 (2-0020), seninf and camsv1 registered
  (`/dev/media0`, `/dev/video0`). Full RAW capture, lane routing,
  ISP/demosaic, the front HI556/depth OV02B, EEPROM and AF are still
  pending or not ported. i2c6 has `ch-offset` in the DTS but stays
  disabled on the i2c-gpio bit-bang until tested.
- GPU: the PowerVR firmware loads but there is no Mesa/PowerVR userspace
  stack for the Cheip shell yet.
- Charger, PMIC, battery, sensors and audio: the v26 DTS nodes bind and
  report at the driver level (see "Power, audio and sensors checked on
  v26"): BQ25601 charger, MT6357 fuel gauge, thermal zones, ALSA card 0
  with the MT6357 codec, SC7A20 accelerometer and the STK3335-X light
  sensor (ALS and PS respond since v27 with patch 0006, see "v27:
  STK3335-X light sensor fix"; the raw lux scale was not calibrated
  against a lux meter and only dim ambient light was measured). Still
  unchecked or missing: a real charge/discharge cycle, audio
  playback/capture and microphone, modem, calls, SMS, mobile data,
  suspend, fingerprint and Waydroid; camera capture is in the camera
  bullet above. All of these stay in
  `missing` in `device.json` because none of it runs under a Cheip OS
  install yet.
- Recovery: when mainline hangs the phone does not reboot to fastboot by
  itself. I hold Power for about 15 seconds, then Volume Down and Power.
  The first Oops in a gadget shell left the tty echoing with no shell
  reading; the key combo was the way out.
- Not verified while writing: live `adb shell getprop ro.product.device`
  (phone disconnected), the full Cheip OS install in `install.json`, and
  any Cheip OS version (none exists yet).


## v29i: prerequisites for patch 0005 (chipone touch driver) (2026-12-30)

- Located the 13 dandelion patches that patch 0005 depends on: they live on
  the `origin/pr-426` branch of cheip-os (`devices/xiaomi-dandelion/kernel/`),
  not on the working branch. Copied all 13 (plus the dandelion config and
  uniloader config) into `devices/xiaomi-dandelion/kernel/` so the build
  instructions in `mainline/README.md` (`for p in .../00*.patch`) work.
  Applied cleanly on a clean `00bf501d` tree.
- Found that patch 0005 also needs the ROCKNIX chipone_tddi v3.4.3 base
  (`drivers/input/touchscreen/chipone_tddi/`, 26 508 lines), which is not
  in the 13 dandelion patches nor in the mainline base. Extracted it from the
  patched mainline-kernel tree (where it was staged as a new directory) into
  `mainline/0000-input-touchscreen-chipone-tddi-rocknix-base.patch` (1 143 663 B).
  With that base in place, patch 0005 applies cleanly and produces the stock
  vendor v1.3.17 sources (`cts_plat_mtk_config.h` present, Kconfig
  "ChipOne TDDI SPI touchscreen"). Verified the full sequence 0000 to 0006
  applies clean on a fresh tree; 0006 (STK3335) also applied.
- Updated `mainline/README.md`: build loop now runs 0000 to 0006, and the
  Contents section documents 0000 as the prerequisite for 0005.
- Not verified on hardware: this is a build-side change only. No new image
  was built or flashed; the phone stays on Android 10 plus Magisk.

## Integration v29-v29i prepared for commit (2026-12-30)

- Copied `mainline/0000-input-touchscreen-chipone-tddi-rocknix-base.patch` and the
  updated `mainline/README.md` from `cheip-os` into `port/xiaomi-angelican/mainline/`.
- Regenerated `mainline/SHA256SUMS` (12 entries) including `0000`; `sha256sum -c`
  passes for every file.
- In `cheip-os`, added `0000` to `source` and `sha512sums` of
  `devices/xiaomi-angelican/mainline/APKBUILD` and applied 0000..0006 in order in
  `prepare()` (removed the workaround that ignored 0005's missing-file errors).
- Verified the full sequence 0000 to 0006 applies cleanly on a fresh tree
  (`00bf501d`); no image was built or flashed.
- `device.json` left unchanged: `works` empty, all subsystems in `missing`.

## v30: fork mainline sources booted on hardware (2026-12-30)

- First hardware test of the kernel as packaged by this port (upstream
  tarball `00bf501d`, `mainline/0000` to `0006`, config alias, PowerVR
  firmware), built in a local build tree outside the repository
  (not in the repository and not from `mainline-kernel`). `olddefconfig` after patches, then
  `make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- -j8 DTC_FLAGS="-@" Image.gz dtbs`
  with GCC 13.3.0.
- Two gaps in the packaged sources had to be worked around in the build
  tree only (not in the repository yet):
  - `0000` does not wire the touch driver into the parent Kconfig and
    Makefile (`source "drivers/input/touchscreen/chipone_tddi/Kconfig"` and
    `obj-$(CONFIG_TOUCHSCREEN_CHIPONE_TDDI) += chipone_tddi/`). Without those
    two lines `olddefconfig` silently drops
    `CONFIG_TOUCHSCREEN_CHIPONE_TDDI=y` from the config alias and the touch
    driver is not built.
  - `CONFIG_CONSYS_INIT_MT6765=y` and the wifi-fwdl `.incbin` sources
    need five MediaTek vendor blobs that the upstream tarball does not
    ship: `firmware/soc1_0_ram_bt_1_1_hdr.bin`,
    `firmware/soc1_0_ram_wifi_1_1_hdr.bin`,
    `firmware/soc1_0_ram_mcu_1_1_hdr.bin`,
    `firmware/soc1_0_patch_mcu_1_1_hdr.bin`,
    `firmware/WIFI_RAM_CODE_soc1_0_1_1.bin` (plus the same two under
    `firmware/wifi/`). They were copied from `mainline-kernel/firmware` for
    this build; `mainline/APKBUILD` and `build.sh` only handle the PowerVR
    firmware, so a clean build from the port fails on them.
- Artifacts: `Image-v30.gz` 11 658 302 B, sha256 `750843ad...`; raw DTB
  64 420 B, sha256 `8bea1e5d...` (identical to the port reference);
  wrapped DTB 64 484 B, sha256 `f9c9afb7...` (identical to v28);
  `boot-mainline-v30.img` 67 108 864 B, sha256 `b1873505...` (v28 template
  with kernel and DTB replaced, cmdline
  `bootopt=64S3,32N2,64N2 buildvariant=user`, gadget initramfs unchanged).
- Flashed with WSL fastboot (3.8 s) and rebooted; the gadget `1d6b:0104`
  (COM11) appeared and gave a root shell on
  `7.4.0-rc7-mt6765 #1 SMP PREEMPT`.
- Works in the boot log and live shell (raw logs in `logs/v30-mainline/`):
  panel `chipone,icnl9911c` prepared (DCS `0x04` -> `80 81 5d`, DCS
  `0x0A` -> `9c`), ESD checks ok; `fb0` 720x1600, fbcon 45x50;
  backlight `panel-icnl9911c` (1024/2047); DRM card1 `powervr` (firmware
  loaded, v1.1), card2 `mediatek` with `DSI-1`; `chipone-tddi` as
  input2/event2, touch firmware 0231 loaded to SRAM and started; ALSA card
  0 "Redmi 9C NFC"; STK3310 light sensor in IIO; `bq256xx-charger`,
  `bq256xx-battery`, `mt6357-battery`; CONNSYS init and wifi-fwdl
  downloaded the built-in patch and RAM code, `wlan0` registered (down,
  no userspace); `stp-bt` registered `hci0`; MMC HS400.
- Not there compared with the v28/v29 tree: the accelerometer (IIO has
  only MT6357, auxadc, stk3310 and battery-thermal-sensor). The angelican
  DTS declares `silan,sc7a20` and its support is dandelion patch 0007
  (`iio-st-accel-spi-sc7a20`), not in this port yet.
  `regulatory.db` is still missing (expected).
- Not checked while booted: real finger swipes on the panel (touch
  orientation) and the physical screen appearance; only logs were read.
- Restored Android 10 plus Magisk with `magisk/patch/new-boot.img`
  (sha256 `409930a4...`); verified `sys.boot_completed=1`,
  `ro.bootmode=normal` and `su -c id` root (`u:r:magisk:s0`). The phone
  stayed on Android afterwards.
- Raw logs (outside the repository):
  `logs/v30-mainline/test-20261230T2114Z-v30-dmesg.txt`
  (58 301 B) and
  `logs/v30-mainline/test-20261230T2117Z-v30-runtime.txt`
  (3 164 B).
## v31: dandelion patches on top of the fork package (2026-12-30)

- Built from a copy of the v30 tree plus ten
  dandelion patches from `devices/xiaomi-dandelion/kernel/` (PR #426),
  applied on top of `0000` to `0006` and the two v30 build-tree
  workarounds, in this order: `0002-wifi-fwdl-fullmac-fixes`,
  `0005-stp-bt-le-commands`, `0006-asoc-mt6765-speaker-on-lineout`,
  `0007-iio-st-accel-spi-sc7a20`, `0008-mmc-mtk-sd-mt6765-hs400`,
  `0009-drm-mediatek-dsi-panel-lane-rate`, `0010-power-mt6357-fuel-gauge-soc`,
  `0011-drm-imagination-flush-mips-page-tables`, `0012-stp-firmware-assert-text`
  and `0013-debug-earlycon-memcon`. `0001` (dandelion DTS), `0003`
  (helitai panel) and `0004` (Novatek touch) are specific to dandelion
  and were not applied. All applied cleanly (`0011` with one hunk
  offset). Incremental build with GCC 13.3.0, 17 s.
- Artifacts: `Image-v31.gz` 11 661 390 B, sha256 `139faa5a...`; raw DTB
  identical to v30 (`8bea1e5d...`); wrapped DTB identical to v30
  (`f9c9afb7...`); `boot-mainline-v31.img` 67 108 864 B, sha256
  `caa99e47...` (v28 template with kernel and wrapped DTB replaced,
  gadget initramfs unchanged).
- Flashed with WSL fastboot (4.0 s) and rebooted; gadget COM11 root shell
  on `7.4.0-rc7-mt6765 #2 SMP PREEMPT`.
- New compared with v30, in the boot log and live shell:
  - accelerometer: `iio:device0` named `sc7a20`; raw x/y/z change
    between reads (34/-110/1033, then 41/-134/1099; about 1 g on Z). The
    missing piece of v30 is back.
  - earlycon `memcon0` at 0x47d60000 active
    (`printk: legacy bootconsole [memcon0] enabled`).
  - Bluetooth: `hci0` fills the hidden LE commands and fakes the
    0x0c77 command complete.
  - wifi-fwdl fullmac: firmware start succeeds, `wlan0` registered on
    `phy0` (address 42:4b:45:e1:ce:6e), `native80211=1`; the
    `stp-wifi` control-plane client gives up (`CONSYS not ready after 150
    retries, aborting`) and leaves the device to the fullmac driver
    (v30 had the control plane up and no netdev from fwdl).
  - panel with the lane rate taken from `hs_rate`: prepared, ESD #1-#3
    ok, `fb0` 720x1600, `card2-DSI-1` mode 720x1600, fbcon 45x50.
  - touch firmware 0231 loads to SRAM and starts.
  - battery: `mt6357-battery` capacity 100, status Charging at capture;
    `bq256xx-charger` Full. `power_supply` list unchanged.
  - PVR firmware v1.1 loaded, card1 powervr, card2 mediatek.
- Still not checked: sound through the speaker, real finger swipes and
  panel appearance, any GPU workload.
- Raw logs (outside the repository):
  `logs/v31-mainline/test-20261230T2121Z-v31-dmesg.txt` (59 764 B)
  and `logs/v31-mainline/test-20261230T2122Z-v31-runtime.txt`
  (2 678 B).
- Restored Android 10 plus Magisk with `magisk/patch/new-boot.img`
  (sha256 `409930a4...`); verified `sys.boot_completed=1`,
  `ro.bootmode=normal` and `su -c id` root (`u:r:magisk:s0`). The phone
  stayed on Android afterwards.
- Evidence: these ten patches are the dandelion set that angelican
  needs; the workarounds are still needed for a clean build from the
  fork.
## v32: clean build from the fork (2026-12-30)

- First build made from the fork alone (commit `2196caf`: `mainline/`
  as committed, patches `0000` to `0007`, `APKBUILD`, the config, the
  DTS and the six firmware blobs that `build.sh` copies), without
  local workarounds or dandelion patches outside the package. The build
  harness runs `prepare`, `build` and `package`
  from the `APKBUILD` with GCC 13.3.0, `-j8`, from 21:50:00Z to
  22:02:49Z; no errors, 18 warnings.
- `0000` fix before the build: the first regenerated `0000` had
  `cts_builtin_firmware.h` with LF, but the deletion hunk of `0005`
  expects CRLF (the file as it is in ROCKNIX and in the old `0000`), so
  `prepare` failed at `0005` (`cts_builtin_firmware.h.rej`). Commit
  `2196caf` rebuilds `0000` from the old `0000` (CRLF kept) plus the
  two `Kconfig`/`Makefile` hunks; `0000` sha256 `d0c5dc50...`, sha512
  `fe0f9da1...`; `APKBUILD` and `SHA256SUMS` updated. The series `0000`
  to `0007` then applies clean (83 files patched, exit 0) and the
  config ends with `CONFIG_TOUCHSCREEN_CHIPONE_TDDI=y`,
  `CONFIG_DRM_PANEL_CHIPONE_ICNL9911C=y`, `CONFIG_CONSYS_INIT_MT6765=y`
  and `CONFIG_IIO_ST_ACCEL_SPI_3AXIS=y`.
- Artifacts: `Image-v32.gz` 11 658 227 B, sha256 `670bb132...`; `Image`
  sha256 `28cdda71...`; raw DTB 64 420 B, sha256 `8bea1e5d...` (same as
  v30/v31); wrapped DTB 64 484 B, sha256 `f9c9afb7...` (same as
  v30/v31); `boot-mainline-v32.img` 67 108 864 B, sha256
  `4aa192e1...`.
- Flashed with WSL fastboot (4.5 s) and rebooted at 22:03:56Z; gadget
  COM11 root shell on `7.4.0-rc7-mt6765 #1-postmarketOS SMP PREEMPT`.
- Boot and live checks:
  - CONNSYS init with the five `.incbin` blobs: EMI 0xbf000000 size
    0x400000; ROM patches bt (0x8b51d at 0x80000), wifi (0x2f980 at
    0x140000) and mcu (0x19604 at 0x0); "CONSYS hardware startup
    complete (ROM patch loaded)", sync0=0x1d1e. `request_firmware` for
    the external patch/RAM code fails (-2, no firmware files in the
    initramfs) and wifi-fwdl falls back to the built-in copies (patch
    26 654 B, ram 606 224 B): regions 0-4 downloaded, WIFI_START done,
    `phy0` and `wlan0` (ae:91:0a:34:bf:d2) registered, WPDMA IRQ 207.
  - Bluetooth: `stp-bt` registers `hci0` on channel 0 and fakes the
    0x0c77 command complete.
  - Accelerometer: `iio:device0` = `sc7a20`, raw x/y/z 50/-132/1102
    (about 1 g on Z; per-axis `in_accel_{x,y,z}_scale` files exist,
    there is no shared `in_accel_scale`). Other IIO devices: MT6357,
    11001000.auxadc, stk3310, battery-thermal-sensor.
  - Touch: the stock chipone_tddi v1.3.17 driver probes spi3.0 (hwid
    991110, boot mode 5 SPI_PROGRAM-BOOT), reads firmware 0231
    (62 012 B) from its built-in image, writes it to SRAM (CRC check,
    SRAM-BOOT, version 0231, lib v2.10, 719x1599, 32x18, flip X, ESD
    method 3) and reports "Start device successfully"; the optional
    flash probe fails with JEDEC ID ffffff and falls back to SRAM. An
    extra SPI registration named `touch@0` (cs 0) is rejected with
    -EBUSY before the real `touchscreen@0` node probes; harmless. The
    vendor driver logs `input_set_capability: unknown type 0 (code 0)`
    with a call trace during probe and continues.
  - Panel: prepared, DCS 0x0A -> 9c (expected 9c); after reset DCS 0x04
    #0 -> 80 81 5d (still not 00 80 00); fb0 mediatekdrmfb,
    card2-DSI-1 mode 720x1600; fbcon takes over the console at 17.38 s
    (45x50 colour framebuffer); ESD checks every ~2 s, all ok.
  - Power: `mt6357-battery` capacity 100, status Full at the runtime
    capture (Charging in the boot log); `bq256xx-charger` Full;
    `bq256xx-battery` present without capacity/status values.
  - PowerVR: loads `powervr/rogue_22.87.104.18_v1.fw` (FW v1.1 build
    6976702, SLC bypass enabled, `powervr 1.0.0` on minor 1) with a
    `_opp_set_regulators: no regulator (gpu) found` warning (-ENODEV).
  - Other benign messages: `usb-conn-gpio` connector defers waiting for
    a role switch, `power-controller sync_state() pending due to
    1400000.wdma`, `mtk-socinfo` -ENOENT, duplicate i2c clients
    (camera_sub_backup, bq2560x_charger, switching_charger) and missing
    `regulatory.db`.
- Not checked: real finger swipes, panel appearance, speaker/mic
  playback, charging, OTG, camera, modem, suspend, GPU workload.
- Raw logs (outside the repository):
  `logs/v32-mainline/test-20261230T2204Z-v32-dmesg.txt` (57 737 B)
  and `logs/v32-mainline/test-20261230T2205Z-v32-runtime.txt`
  (8 728 B).
- Restored Android 10 plus Magisk with `magisk/patch/new-boot.img`
  (sha256 `409930a4...`); verified `sys.boot_completed=1`,
  `ro.bootmode=normal`, model `M2006C3MNG`, Android 10 and `su -c id`
  root (`u:r:magisk:s0`). The phone stayed on Android afterwards.

## v33: clean build from the fork with patches 0000 to 0016 (2026-12-30)

- First build from the fork with the ten dandelion changes packaged
  (commit `c555db7`: `mainline/` carries patches `0000` to `0016`,
  `APKBUILD` applies all 17 in order and `SHA256SUMS` lists 22 sources).
  Patches `0008` to `0016` are dandelion `0002` and `0005` to `0013`
  copied byte-identical from `devices/xiaomi-dandelion/kernel/`; the
  three dandelion-specific ones (`0001` DTS, `0003` Helitai panel,
  `0004` Novatek touch) are not packaged. Same set as the v31 test,
  now built by `prepare`, `build` and `package` from the packaged
  `APKBUILD` alone.
- Preparation: the series `0000` to `0016` applies clean on the fresh
  `00bf501d` tarball (95 files patched, exit 0; six hunks with offsets
  only). Config: `CONFIG_TOUCHSCREEN_CHIPONE_TDDI=y`,
  `CONFIG_DRM_PANEL_CHIPONE_ICNL9911C=y`, `CONFIG_CONSYS_INIT_MT6765=y`,
  `CONFIG_IIO_ST_ACCEL_SPI_3AXIS=y`. Build from 22:24:47Z to 22:34:45Z
  (9 min 58 s) with GCC 13.3.0 and `-j8`; 0 errors, 18 warnings (the
  same kinds as v32: `-Wold-style-declaration` in the touch driver and
  `-Wmissing-prototypes`).
- Artifacts: `Image-v33.gz` 11 663 277 B, sha256 `f5a3c110...`; `Image`
  sha256 `5b5876ac...`; raw DTB 64 420 B, sha256 `8bea1e5d...` (same as
  v32); wrapped DTB 64 484 B, sha256 `f9c9afb7...` (same as v32);
  `boot-mainline-v33.img` 67 108 864 B, sha256 `d4784609...`.
- Flashed with WSL fastboot (4.25 s) and rebooted at 22:35:36Z; gadget
  COM11 root shell on `7.4.0-rc7-mt6765 #1-postmarketOS SMP PREEMPT`
  (gcc 13.3.0, built 23:34:37 CET).
- Boot and live checks:
  - earlycon memcon0 is active: `earlycon: memcon0 MMIO:0x47d60000
    (options '')`, `printk: legacy bootconsole [memcon0] enabled`;
    `memcon_size=0x10000` is consumed and no longer listed as an
    unknown parameter. One new warning at boot: `Debug warning: early
    ioremap leak of 1 areas detected` at `mm/early_ioremap.c:102`
    (`check_early_ioremap_leak`); benign, boot continues.
  - Bluetooth: `hci0` registers on channel 0 and the LE fill-in runs:
    `hci0: stp-bt: controller hides its LE commands, filling in octets
    25-28`, then the fake 0x0c77 command complete.
  - CONNSYS and Wi-Fi: same healthy path as v32; built-in patch
    (26 654 B) and RAM code (606 224 B), regions 0-4, WIFI_START done,
    `phy0` and `wlan0` (ba:cd:8f:62:10:f3; the MAC changes per boot),
    WPDMA IRQ 207.
  - Accelerometer: `iio:device0` = `sc7a20`, raw x/y/z 37/-106/1106
    (about 1 g on Z; per-axis `in_accel_{x,y,z}_scale` files). Other
    IIO devices: MT6357, 11001000.auxadc, stk3310,
    battery-thermal-sensor.
  - Touch and panel: same as v32; chipone_tddi hwid 991110, firmware
    0231 (62 012 B) written to SRAM, "Start device successfully",
    JEDEC ffffff falls back to SRAM; panel DCS 0x0A -> 9c, after reset
    DCS 0x04 #0 -> 80 81 5d; fb0 mediatekdrmfb, 720x1600; fbcon 45x50;
    ESD checks ok every ~2 s.
  - MMC: `mmc0: new HS400 MMC card at address 0001` (Y2P064, 58.2 GiB),
    same as v32.
  - Sound: ALSA card #0 `Redmi 9C NFC` (Redmi_9C_NFC), `mt6357-sound`
    prints 0x00000002; `controlC0`, `pcmC0D0p`, `pcmC0D1p`,
    `pcmC0D2c`, `pcmC0D3c`.
  - Power: `mt6357-battery` capacity 100, status Full; `bq256xx-charger`
    Full; `bq256xx-battery` present without capacity/status.
  - PowerVR: `powervr/rogue_22.87.104.18_v1.fw` loads (FW v1.1 build
    6976702) with the same `no regulator (gpu) found` warning.
  - Other messages as in v32 (the extra `touch@0` registration -EBUSY,
    the `input_set_capability` trace, `usb-conn-gpio` deferral,
    `sync_state()` pending on 1400000.wdma, `mtk-socinfo` -ENOENT,
    duplicate i2c clients, missing `regulatory.db`).
- Not checked: real finger swipes, panel appearance, audio playback,
  microphone, charging, OTG, camera, modem, suspend, GPU workload.
- Raw logs (outside the repository):
  `logs/v33-mainline/test-20261230T2235Z-v33-dmesg.txt` (58 984 B)
  and `logs/v33-mainline/test-20261230T2236Z-v33-runtime.txt`
  (7 470 B; the last two dmesg filters in the live script failed because
  the console dropped the quotes; the dmesg file has the full log).
- Restored Android 10 plus Magisk with `magisk/patch/new-boot.img`
  (sha256 `409930a4...`); verified `sys.boot_completed=1`,
  `ro.bootmode=normal`, model `M2006C3MNG`, Android 10 and `su -c id`
  root (`u:r:magisk:s0`). The phone stayed on Android afterwards.

## v34: pmbootstrap build of the kernel package (2026-12-30)

- `build.sh` fix: the five CONNSYS/wifi-fwdl blobs were copied into
  `firmware/` and `firmware/wifi/` under the mainline package copy, but
  `prepare()` expects them flat next to the `APKBUILD` (it checks the
  SHA-512 and copies them into the kernel tree itself). `_copy_cns` now
  copies them flat; the five call sites pass name and SHA-512 only.
- Ran `build.sh <pmaports> <repo>` from the fork with the full series
  `0000` to `0016` and the same config. It copied the packages into
  pmaports, ran `pmbootstrap checksum` (the regenerated `APKBUILD` is
  identical to `mainline/APKBUILD`) and built all three packages:
  `linux-xiaomi-angelican-mainline-7.4.0-r0.apk` (13 368 965 B, sha256
  `27dc6785...`), `device-xiaomi-angelican-0.1-r0.apk` (2 489 B, sha256
  `1ea01c37...`) and `cheip-device-xiaomi-angelican-0.1-r0.apk` (2 830 B,
  sha256 `b50fe8f1...`). Kernel built inside the pmbootstrap chroot with
  `aarch64-alpine-linux-musl-gcc (Alpine 16.2.0)`, `#1-postmarketOS`,
  built 23:15:54 UTC.
- Content of the kernel package: `boot/vmlinuz` 11 501 583 B (gzip,
  sha256 `1f8d9e2e...`, uncompressed Image 27 011 080 B) and
  `boot/dtbs/mediatek/mt6765-xiaomi-angelican.dtb` 64 484 B, sha256
  `f9c9afb7...` (byte-identical to the v32/v33 wrapped DTB), plus the
  upstream mt6765 dtbs. `device-xiaomi-angelican` depends on the
  mainline kernel package.
- Test image: repacked the `boot-mainline-v28.img` template with the
  package `vmlinuz` and DTB (`magiskboot unpack -n -h`, replace kernel
  and dtb, repack): `boot-mainline-v34.img` 67 108 864 B, sha256
  `c6aea460...`.
- Boot 1 (flashed 23:18:24Z): root shell on the gadget console, earlycon
  memcon0, early ioremap leak warning, panel DCS 0x0A -> 9c and ESD
  checks, chipone 991110 firmware 0231 "Start device successfully",
  MMC HS400 (Y2P064, p1 to p43), sc7a20, ALSA card `Redmi 9C NFC`,
  PowerVR firmware, fb0 720x1600, power supplies as in v33. CONNSYS did
  not come up: WFWD deferred with `init=0 mcu+0x600=0x0` from 0.33 s to
  11.24 s, no `WFWD: success`, no `phy0`/`wlan0`/`hci0`, `stp_hub_bt`
  and `18000000.wifi` left in the deferred probe list and `sync_state()`
  pending on `10006000.clock-controller` for `18002000.consys`. The
  captured dmesg of that boot is missing a few lines (console output
  dropped bytes; the `Memory:` line is cut mid-line), so the consys-init
  message after the ROM patch lines was not captured.
- Restored Android, then re-flashed the same image and booted again
  (23:27:39Z): full parity with v33. consys-init prints `no pinctrl
  handle: -19` and `CONSYS hardware startup complete (ROM patch loaded)`
  at 0.6236 s; WFWD logs `CONSYS ready init=1 mcu+0x600=0x1d1e`, the
  built-in patch (26 654 B) and RAM code (606 224 B), regions 0 to 4,
  WIFI_START done, `WFWD: success sync0=0x6`, `phy0` and `wlan0`
  (`c6:2b:57:0e:71:54`), WPDMA IRQ 207; `hci0` on channel 0 with the LE
  fill-in and the fake 0x0c77 complete; `iio:device0` sc7a20, stk3310,
  MT6357, auxadc, battery-thermal-sensor; ALSA card #0 `Redmi 9C NFC`;
  DSI 720x1600; `devices_deferred` empty. Writing the device name to the
  driver `unbind` and `bind` files at 26.2 s re-ran the startup and it
  completed again.
- Reading: the CONNSYS bring-up failed on one of two boots of the same
  image and did not repeat on the second boot; the cause of that first
  failure was not established. The v30 to v33 images (local build with
  GCC 13.3.0) all reached the startup complete line on their first boot.
- Not checked: real finger swipes, panel appearance, audio playback,
  microphone, charging, OTG, camera, modem, suspend, GPU workload, and
  the `build.sh ... image` step (no Cheip OS image built).
- Raw logs (outside the repository):
  `logs/v34-mainline/test-20261230T2318Z-v34-dmesg.txt` (53 825 B),
  `test-20261230T2319Z-v34-runtime.txt` (10 451 B),
  `test-20261230T2328Z-v34b-dmesg.txt` (7 411 B) and
  `test-20261230T2328Z-v34b-runtime.txt` (2 170 B).
- Restored Android 10 plus Magisk with `magisk/patch/new-boot.img`
  (sha256 `409930a4...`); verified `sys.boot_completed=1`,
  `ro.bootmode=normal`, model `M2006C3MNG`, Android 10 and `su -c id`
  root (`u:r:magisk:s0`). The phone stayed on Android afterwards.

## v35: first Cheip OS image (pmbootstrap install, flash and UI boot) (2026-12-30/31)

- Build: `pmbootstrap -y install --password cheip --add
  cheip-device-xiaomi-angelican` (UI `cheip`, device
  `xiaomi-angelican`); DONE 00:33:06Z. Export (`pmbootstrap export`,
  01:33:20Z) produced `boot.img`, `initramfs`, `vmlinuz`, `dtbs/` and
  `xiaomi-angelican.img`.
- Rootfs `xiaomi-angelican.img`: 2 014 314 496 B, sha256
  `f2119f897db0bf90f52e2b3359dde0e809706c2edf479e153bce588ac5f7d035`;
  GPT with p1 EFI System 487M (boot: vmlinuz, initramfs, dtbs) and p2 Linux
  root (ARM-64) 1.4G; 552 apk packages including
  `cheip-device-xiaomi-angelican`, `cheip-shell`,
  `postmarketos-ui-cheip`, `device-xiaomi-angelican` and
  `linux-xiaomi-angelican-mainline`. Kernel `vmlinuz` 11 501 583 B,
  sha256 `1f8d9e2e26d7822c82c654dbb1525de0f72d71c38b0cc84b9e0151e486a78ebc`;
  untouched pmOS initramfs 9 494 708 B, sha256
  `661d0c42fc94f8269767e6e7917c14b1432a7f48dfebe506f8cca5d1001e8f79`.
- Raw pmbootstrap `boot.img` 21 067 776 B, sha256
  `ae8baecb0a5802103f34409fb76ec308f1b4d53a10ba000b7493b26a64493022`
  does not boot on this LK.
- Working boot image: magiskboot `unpack -n -h boot-mainline-v34.img`
  (keeps the v34 header, kernel, DTB and AVB footer), replace
  `ramdisk.cpio` with the untouched pmOS initramfs, set the header
  cmdline to `quiet splash plymouth.ignore-serial-consoles
  plymouth.prefer-fbcon bootopt=64S3,32N2,64N2 buildvariant=user
  pmos_boot_uuid=8caca4c2-d0bc-42ba-981c-0e72c2e52bcd
  pmos_root_uuid=e0cc0d31-70bf-4a0f-b6bf-36a4361aadca
  pmos_rootfsopts=defaults watchdog.handle_boot_enabled=1`, then
  `repack -n`. Result `boot-cheip-normal2.img` 67 108 864 B, sha256
  `7042bc4ace2ae02be8261fe98373e54e5aafc2b68b9402f50cfadb672420b19e`.
- Flash: `fastboot flash userdata xiaomi-angelican.img` (9 sparse chunks,
  87.6 s, 00:35:23Z) and `fastboot flash boot boot-cheip-normal2.img`
  (4.19 s, 00:40:23Z), reboot 00:40:27Z. Android 10 with Magisk on userdata
  was replaced; the stock MIUI fastboot ROM restores it.
- First boot: OpenRC default runlevel starts `networkmanager`,
  `cheip-shell` (started 00:00:10) and `modemmanager` (initially started,
  failed on later boots). USB gadget reports composite `1d6b:0104` (ACM
  serial + NCM); the host gets 172.16.42.16/24 from the phone's DHCP server
  (172.16.42.1) and SSH works as `cheip`. `cheip-shell` first ran on
  `linuxkms-femtovg` + `renderer GPU` through llvmpipe (MESA ZINK
  `VK_ERROR_INCOMPATIBLE_DRIVER`), then was switched to the Slint software
  renderer. The Cheip UI menu is visible on the 720x1600 panel and the user
  confirmed the menu and touch response on the phone.
- Touch firmware: copy of the stock vendor file
  `chipone-tddi-truly.bin` (62 012 B, sha256
  `d0452b9b15dce423dc7b557d396d68848b7726ce9ecd802f13deb057f94ec86c`)
  was placed on the rootfs at `/lib/firmware/chipone_firmware.bin` and
  `/lib/firmware/chipone-tddi-truly.bin` (vendor blob not in the
  repository). The driver writes firmware 0231 to SRAM, enters normal mode
  and prints "Start device successfully"; `/dev/input/event2` delivers
  events to libinput/`cheip-shell`. Cold boot: the driver probes from the
  initramfs before rootfs mount and `request_firmware` fails `-2` at
  about 5.602 s even with the file on rootfs. A live unbind/bind of
  `spi3.0` fixed it immediately. New service `angelican-touch-rebind`
  (`pkg/`, default runlevel, after `localmount`) does the rebind after
  rootfs mount; verified live on 2026-12-31 (firmware 0231, "Start device
  successfully"). Cold-boot run after reboot is pending.
- Renderer: `pkg/shell.env` set to `SLINT_BACKEND=linuxkms-software`,
  `CHEIP_RENDERER=software`, `SLINT_SCALE_FACTOR=2.0`. Shell log shows
  "Using Software renderer", "backend linuxkms-software, renderer CPU",
  "fps: fixed 60 (panel 60 Hz)". Idle `cheip-shell` used about 26 CPU
  ticks per 6 s (about 4 % of one core); load average about 0.5; free
  memory about 1.2 GB of 1.6 GB. The kernel `powervr` driver loads
  `rogue_22.87.104.18_v1.fw` and exposes `renderD129`, but Mesa has no
  PowerVR userspace driver (`pvr_dri.so` absent), so GL would use
  llvmpipe.
- Governor: `cheip-shell` writes `schedutil` every 10 s for 60 s after
  start. New `angelican-cpu-governor` (default runlevel, after
  `cheip-shell`) sets `performance` on cpu0-7 and re-applies it every
  5 s for 24 rounds (120 s); moved from `boot` to `default`. Both
  clusters report `performance` after a reboot.
- Reboot test: the phone took about 6 minutes after reboot before SSH
  answered (uptime about 394 s at the first successful SSH connection).
  The software renderer and `performance` governor survived; touch
  firmware load failed at boot until the rebind; `modemmanager` reports
  `failed`, `postmarketos-zram-swap` is `stopped` and `/proc/swaps` is
  empty. The cause of the boot delay is not identified. Each SSH login
  spawns another `gnome-keyring-daemon --daemonize --login`.
- Pending: PowerVR GE8320 userspace (Mesa `pvr`), cold-boot check of
  `angelican-touch-rebind`, a `build.sh` step that produces the repacked
  boot image, boot time (about 6 min to SSH) and performance, swap/zram,
  `modemmanager`/`polkit` failures.
- Raw logs (outside the repository): `logs/v35-cheip/` (`ssh-ui-01..04`,
  `ssh-touch-01`, `ssh-perf-01/02`, `ssh-boot-01/02`,
  `ssh-reboot-01`, `debug-shell-01..07`).
## v35b: cold-boot touch check and build.sh boot image step (2026-12-31)

- Cold boot test (reboot 2026-12-31T01:17:05Z): SSH answered with uptime
  about 21 s (the 6-minute delay seen after the first reboot did not
  reproduce; cause unknown). `angelican-touch-rebind` runs from the
  default runlevel: `spi3.0` is rebound at 17.4 s, the chipone-tddi driver
  loads `chipone_firmware.bin`, reports firmware 0231 and "Start device
  successfully" at 17.6 s, and the touch device is `/dev/input/event2`.
  `cheip-shell` starts on the software renderer and
  `angelican-cpu-governor` leaves cpu0 to cpu7 on `performance`.
  `modemmanager`, `polkit` and `user.cheip` still report `failed`;
  `postmarketos-zram-swap` is `stopped` and `/proc/swaps` is empty.
- `build.sh`: step 6 added after `pmbootstrap export`. With `STOCK_BOOT`
  set to the stock `boot.img` from the MIUI fastboot ROM, it copies
  vbmeta, the AVB footer and `os_version` from the stock boot image into
  the exported raw `boot.img`, appends `watchdog.handle_boot_enabled=1`
  to the header cmdline and pads to the 64 MiB boot partition (the raw
  pmbootstrap image has no AVB tail and loops at the Redmi logo). The
  output `$OUT/boot-cheip.img` is byte-identical to
  `boot-cheip-normal2.img` (67 108 864 B, sha256
  `7042bc4ace2ae02be8261fe98373e54e5aafc2b68b9402f50cfadb672420b19e`)
  for the v35 export; `sh -n build.sh` and the embedded Python compile
  check pass.
- Pending: PowerVR GE8320 userspace (Mesa `pvr`), boot time and
  performance, swap/zram, `modemmanager`/`polkit` failures.
- Raw log (outside the repository): `logs/v35-cheip/ssh-coldboot-01.txt`.

## v36: embedded touch firmware, zram, failed services and GPU investigation (2026-12-31)

- GPU: the PowerVR GE8320 (BVNC 22.87.104.18) has no Mesa userspace.
  `pvr_dri.so` is absent from Alpine mesa; the `pvr` driver in Mesa
  26.3.3 and in current Mesa main has no device entry for this BVNC and
  `pvr_device_info_init` returns `-ENODEV`. A phone test with
  `mesa-vulkan-imagination`, `vulkan-tools` and `libdisplay-info` was
  removed afterwards (the phone is back to 552 packages). The kernel
  `powervr` driver loads `rogue_22.87.104.18_v1.fw` and exposes
  `renderD129`, but rendering stays on the Slint software renderer
  (`linuxkms-software`, CPU, scale 2.0). The GPU is unsupported upstream.
- zram: both kernel configs (`mainline/angelican_defconfig` and
  `mainline/config-xiaomi-angelican-mainline.aarch64`, identical) set
  `CONFIG_ZSMALLOC=y` and `CONFIG_ZRAM=y`; the module is built in.
  `/var/log/cheip-zram.txt` no longer has `modprobe: FATAL: Module zram
  not found`. `cheip-shell` sets up `/dev/zram0` itself; after boot
  `/proc/swaps` lists `/dev/zram0` 1 048 572 KiB, priority 100,
  compressor `lzo-rle`. `postmarketos-zram-swap` reports `stopped` while
  the swap is active.
- Failed services: `/var/log/logbookd.db` showed NetworkManager's first
  D-Bus query starting PolicyKit1 and ModemManager before OpenRC did; the
  OpenRC instances then lost the D-Bus names, respawned and ended
  `failed`, while the activated daemons kept running. The post-install
  and post-upgrade scripts now remove `polkit` and `modemmanager` from
  the `default` runlevel (both are D-Bus activated on demand) and move
  `angelican-cpu-governor` from `boot` to `default`.
- apk-tools 3.0.15-r1 only runs `.post-install` on a fresh install, not on
  an upgrade. The first v36 build (13:02 to 13:28 UTC) still had
  `modemmanager` in `default` and the governor in `boot` in the built
  rootfs. `pkg/cheip-device-xiaomi-angelican` now ships
  `cheip-device-xiaomi-angelican.post-upgrade` with the same content as
  `.post-install`, `pkgrel=2`, and `install="$pkgname.post-install
  $pkgname.post-upgrade"`. The rebuilt rootfs (13:30 to 13:32 UTC) has
  `angelican-cpu-governor` and `postmarketos-zram-swap` in `default`, no
  `modemmanager`, `polkit` or `angelican-touch-rebind`, and the governor
  absent from `boot`.
- Touch firmware: the stock `chipone-tddi-truly.bin` is now embedded in
  `vmlinuz` as `chipone_firmware.bin`
  (`CONFIG_EXTRA_FIRMWARE="powervr/rogue_22.87.104.18_v1.fw chipone_firmware.bin"`).
  `build.sh` verifies sha512
  `9932caa19defb288b1d19d3bc03d9b2d3bc0b8e185f1abe59d4a369ebb7ea12c8a95f39de01fdcdf4d517505f2f7c7fc63dcdea8b6ca970c5f4e0d23e7cc7df1`
  and copies the blob next to the kernel APKBUILD; `mainline/APKBUILD`
  verifies it again and copies it to `firmware/`. The old
  `pkg/angelican-touch-rebind.initd` is deleted. The firmware blob stays
  outside the repository.
- Build (final): 13:30:44 to 13:32:40 UTC, exit 0; export
  `/tmp/tmp.InaKgkDi6M` (symlinks). Kernel
  `7.4.0-rc7-mt6765 #1-postmarketOS`, built 12:31:37 UTC, package
  `linux-xiaomi-angelican-mainline-7.4.0-r0.apk` 13 430 685 B, sha256
  `81335cca6fe004d687cb0edde60bdf726d67a27367b607bc953936b2865fb2ce`;
  `vmlinuz` 11 563 768 B, sha256
  `3a74bb640f74c50d57b57ed6e31ce5d7ef8e7bb22bf440ed952d214d3184733c`;
  `initramfs` 9 494 830 B, sha256
  `c97812202c3b13e68ef58068041495b4a2aa2938bb68e306f5df3b6996f64f33`;
  DTB 64 452 B, sha256
  `9c5b2cf9c972a69dd64829950a450fa1511869278e7347a5d8f5a71cb45819fb`;
  config 214 738 B, sha256
  `78d872525cdfe51b0916b95da61c5692f9ce10515f2bc50b6a75c9ab17eaee7b`;
  `cheip-device-xiaomi-angelican` 0.1-r2 3 177 B. `boot-cheip.img`
  67 108 864 B, sha256
  `91abe0d6abab638ce2b9b8dfc3f8ddbae8eb12ac806f84c2ffbd021f2080973f`;
  rootfs `xiaomi-angelican.img` 2 014 314 496 B, sha256
  `0a3b2e8535d87517a6e14bf488b981d1ca33daa9fdf234ae7e8836c5e66c0604`.
  An earlier export `/tmp/tmp.INocvS2p0a` (rootfs sha256 `2aa7e000...`)
  was discarded because its rootfs still had the old runlevels.
- Flash and hardware test: `fastboot flash boot` 4.23 s, `fastboot flash
  userdata` 91.56 s, `fastboot reboot` at 12:41:31 UTC. Ping answered at
  12:41:46 UTC (15 s), SSH at 12:41:58 UTC (27 s, uptime 19.8 s). dmesg:
  `Update firmware to sram ver: 0231 size: 62012` at 5.602 s, `Start
  device successfully` at 5.849 s (initramfs, before rootfs mount at
  6.787 s); no `-2` request failure and no rebind. The user confirmed
  touch works at cold boot; IRQ 15 (`chipone-tddi`) rose from 0 to 58.
  `/proc/swaps` lists `/dev/zram0` 1 048 572 KiB, priority 100;
  `/var/log/cheip-zram.txt` shows no modprobe error. `rc-status --all`
  has no failed service; `angelican-cpu-governor` is started in
  `default`; cpu0 to cpu7 read `performance`; `cheip-shell` logs "Using
  Software renderer", "backend linuxkms-software, renderer CPU", "fps:
  fixed 60 (panel 60 Hz)". Wi-Fi and Bluetooth were tested on the phone
  and work. `user.cheip` reports stopped after the SSH login (exit 255,
  `XDG_RUNTIME_DIR unset`; left unfixed, not a boot failure).
- Pending: PowerVR GE8320 userspace (Mesa limitation), boot time and
  performance tuning, and the subsystems still in `missing`.
- Raw logs (outside the repository): `logs/v36-cheip/`.

## v37: postmarketos-zram-swap removed from the default runlevel (2026-12-31)

- Root cause of the stopped zram service: `/sbin/zramstart` asks for
  `zstd` by default, the built-in zram only offers `lzo-rle` and `lzo`,
  so `zramctl` fails and the service ends `stopped` while `cheip-shell`
  sets up `/dev/zram0` itself. `pkg/cheip-device-xiaomi-angelican`
  0.1-r3 adds `rc-update -q del postmarketos-zram-swap default` to
  `.post-install` and `.post-upgrade` (`pkgrel=3`, sha512 of the
  post-upgrade script updated). No other change since v36; the kernel
  config is unchanged.
- Build: 13:03:06 to 13:05:12 UTC, exit 0; export `/tmp/tmp.9yS2t6oym1`.
  Kernel `7.4.0-rc7-mt6765 #1-postmarketOS` built 13:04:09 UTC, package
  `linux-xiaomi-angelican-mainline-7.4.0-r0.apk` 13 430 668 B, sha256
  `4f20b1e04b56eb00e4c3a4db9ced1fdbad07ad20484268a9f03edb1ca3a9c5df`;
  `vmlinuz` 11 563 768 B, sha256
  `1872673862ff8194d1a60d812bb3dde84debe97e8dab76ca1610c3be66cd0112`;
  `initramfs` 9 494 830 B, sha256
  `c97812202c3b13e68ef58068041495b4a2aa2938bb68e306f5df3b6996f64f33`
  (same as v36); DTB 64 452 B, sha256
  `9c5b2cf9c972a69dd64829950a450fa1511869278e7347a5d8f5a71cb45819fb`
  (same as v36); config 214 738 B, sha256
  `78d872525cdfe51b0916b95da61c5692f9ce10515f2bc50b6a75c9ab17eaee7b`
  (same as v36); `cheip-device-xiaomi-angelican` 0.1-r3 3 298 B, sha256
  `9950b9874085fe56f703b8db598e694866edee391670bd493bc11f65c17fcce9`.
  `boot-cheip.img` 67 108 864 B, sha256
  `967f8fbab9f22d8564c05a343bde4eff0215df0600cfb489e03a229b7cb74f56`;
  rootfs `xiaomi-angelican.img` 2 014 314 496 B, sha256
  `84b286b3e0f7449fee669aa3b61ed3e3b087f8f2cbbfb1690065c5e353ede402`.
  Rootfs chroot verified: `default` has `angelican-cpu-governor`,
  `bluealsa`, `bluetooth`, `cheip-bootcheck`, `cheip-firmware`,
  `cheip-shell`, `cheip-usb`, `local`, `networkmanager`, `sshd`,
  `swapfile` and `udev-postmount`; no `postmarketos-zram-swap`.
- Flash and cold-boot test: `fastboot flash boot` 4.28 s, `userdata`
  91.71 s, `fastboot reboot` at 13:24:59 UTC. Ping answered at 13:25:15 UTC
  (16 s), SSH at 13:25:25 UTC (20 s, uptime 19.02 s). dmesg: `Update
  firmware to sram ver: 0231 size: 62012` at 5.602 s, `Start device
  successfully` at 5.841 s, rootfs mounted at 6.653 s, `Switching root`
  at 6.738 s. `rc-status --all` has no `postmarketos-zram-swap` entry and
  no failed service; `/proc/swaps` lists `/dev/zram0` 1 048 572 KiB,
  priority 100, compressor `lzo-rle` (zram log has no modprobe error);
  cpu0 to cpu7 on `performance`; `cheip-shell` logs the software
  renderer; `user.cheip` shows `stopped` after the SSH session as in v36;
  Wi-Fi and Bluetooth work. `rc-service postmarketos-zram-swap status`
  still reports `stopped` when queried directly because the init script
  remains installed, it is just not enabled in `default`.
- Raw logs (outside the repository): `logs/v37-cheip/`.
