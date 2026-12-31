# Logs collected on the phone (stock MIUI, with root)

Summary of the logs I took on the stock system with root on 2026-12-28
(00:31 to 00:38, phone time), before any Cheip OS image is flashed. The raw
files are 194 files / 22 MB and stay outside this repository: they contain
device data (Wi-Fi SSIDs, BSSIDs and similar). Ask the maintainer if you
need them for review.

Phone state at the time: MIUI V12.0.14.0.QCSEUXM (Android 10, API 29),
kernel `4.9.190-perf-g726745c074e7`, uptime ~1 h 05 (booted 23:33:36 on
2026-12-27), battery 92 % on USB. Root came from the Magisk v31.1 patched
boot image; how to grant `su` to the ADB shell is in `../magisk/README.md`.

## What was collected

| Folder | Size | Contents |
|---|---|---|
| `logcat/` | 3.1 MB | `logcat -b all -d -v threadtime`: 20 149 lines from 23:33:36.825 to 00:35:52.569 (all buffers). `logcat-crash.txt` is empty. |
| `kernel/` | 2.4 MB | `dmesg` (18 924 lines), clean copy without ANSI codes, `last_kmsg` (= pstore `console-ramoops`, 257 KB). |
| `dumpsys/` | 11 MB | Full `dumpsys` (204 services, 10.7 MB) and the service list. |
| `system/` | 68 KB | `getprop`, `/proc` basics, `uname`/`df`/`mount`, top/load/memory snapshot. |
| `magisk/` | 8 KB | Magisk version/modules, SQL dump of `magisk.db`, `/cache/magisk.log`. |
| `device-dump/` | 3.7 MB | Root copies of `/data/tombstones` (empty), `/data/anr` (2 ANRs + binderinfo), `/data/system/dropbox` (66 entries), `/cache/recovery`, MIUI debug logs, `/data/adb`; second dropbox snapshot; the 4 gzipped `SYSTEM_LAST_KMSG` entries decompressed. |

## Findings

- **Current boot is clean**: 0 fatal/assert lines in logcat, 0 Oops / panic /
  BUG / OOM in dmesg, empty crash buffer, empty `/data/tombstones`. The
  1 193 errors in logcat are the usual MIUI/MTK noise (`LoadedApk` 235,
  `PinnerService` 225, `ImsManager` 105, `UsbModeChooserActivity` 62,
  `BatteryExternalStatsWorker` 62, `RILC` 59…).
- **Previous boot ended in an ordered reboot**: `console-ramoops` ends with
  `init: Received sys.powerctl='reboot,bootloader' from pid: 7395
  (/system/bin/adbd)` at 23:30:10 (our `adb reboot bootloader` to flash
  Magisk), then `reboot: Restarting system with command 'bootloader'`. The
  `dump wdt reg` lines after it are part of MediaTek's normal reset path, not
  a watchdog timeout.
- **Dropbox (66 entries)**: 43 `keymaster` (26-byte signing failures),
  8 `system_server_wtf` (`SettingsProvider: Requested user 10 does not
  exist`), 6 `SYSTEM_LAST_KMSG` (2 small from 2026-09-07; 4 gzipped from
  2026-12-27 22:19 and 22:34 UTC, `Last boot reason: reboot`, no panic),
  4 `SYSTEM_BOOT`, 4 `SYSTEM_AUDIT`, 1 `system_app_wtf`.
- **ANR**: 2, both from 2026-09-07 (Gboard and Google quicksearchbox). None
  from this boot.
- **Magisk**: `lsetxattr '/sbin/setlockstate' … Read-only file system` and
  `post-fs-data: Magisk environment incomplete, abort`; 7 `su: request
  rejected (2000)` before root was granted to Shell. No modules,
  `bootloop=0`.
- **System load**: load average ~24 with the CPU ~80 % idle is cosmetic: the
  24 processes in state D are MediaTek kernel threads that always sit there
  (`wdtk-0..7`, `charger_thread`, `battery_thread`, `ccci_*`,
  `chre_kthread`, `scp_power_reset`, `hang_detect`, `gauge_*`,
  `mdrt_thread`…). Memory: 2.8 GB total, ~1.3 GB available, 87 MB swap used.
- During the dump ADB dropped for about 70 s (offline, then back) without
  a reboot.
- Hardware seen in the logs: the LCM driver is `icnl9911c` (Chipone
  ICNL9911C TDDI) and `sys.panel.display` is `ICNL_VDO_HDP_BOE_XINLI`;
  touch is `mtk-tpd` with the Chipone driver `CTS-SPIDrv`, firmware
  `chipone-tddi-truly.bin` (hwid `991110`, fwid `9954`,
  `Longcheer-M505-Xiaomi-C3L`), reset GPIO0. `uinput-focaltech` is the
  fingerprint module (`persist.vendor.sys.fp.vendor=focaltech`), not
  touch.

## Limitations

- `logcat -L` (last boot) fails on this phone (`logcat read failure`).
  Last-boot kernel logs come from pstore `console-ramoops`,
  `/proc/last_kmsg` and dropbox `SYSTEM_LAST_KMSG`; there is no user-space
  logcat from earlier boots.
- Of earlier boots only the kernel tail is kept (pstore ring overlaps).

## How to repeat

With root granted to Shell (see `../magisk/README.md`), from a computer
with `adb`:

```sh
adb exec-out su -c "logcat -b all -d -v threadtime" > logcat-all-threadtime.txt
adb exec-out su -c "dmesg"                         > dmesg.txt
adb exec-out su -c "dumpsys"                       > dumpsys-all.txt
adb exec-out su -c "cat /sys/fs/pstore/console-ramoops" > last_kmsg.txt
adb exec-out su -c "cat /cache/magisk.log"         > magisk.log
```

Large dumps can make ADB drop for about a minute; wait and retry.

## v30-mainline (2026-12-30)

- `v30-mainline/test-20261230T2114Z-v30-dmesg.txt`: full dmesg
  from the first hardware boot of the fork mainline sources (00bf501d +
  mainline/0000-0006 + two local build-tree fixes; see
  `../PROGRESS.md`, section v30). Captured over the USB gadget console
  (COM11, 115200).
- `v30-mainline/test-20261230T2117Z-v30-runtime.txt`: live
  checks (fb0, backlight, DRM cards, input devices, IIO, wlan0, power
  supplies).
- The phone was restored to Android 10 plus Magisk after the test.

## v31-mainline (2026-12-30)

- `v31-mainline/test-20261230T2121Z-v31-dmesg.txt`: full dmesg
  of v31 (v30 tree plus dandelion patches 0002 and 0005-0013). Shows the
  SC7A20 accelerometer, earlycon memcon0, BT LE fill-in, wifi-fwdl
  fullmac with wlan0, panel lane rate and ESD checks. Captured over the
  USB gadget console (COM11, 115200).
- `v31-mainline/test-20261230T2122Z-v31-runtime.txt`: live
  checks (IIO list with sc7a20 and raw x/y/z, power supplies, DSI mode,
  ip link).
- The phone was restored to Android 10 plus Magisk after the test.

## v32-mainline (2026-12-30)

- `v32-mainline/test-20261230T2204Z-v32-dmesg.txt`: full dmesg
  of v32, the first clean build from the fork (`2196caf`, patches 0000
  to 0007 only). Shows CONNSYS init with the embedded ROM patches,
  wifi-fwdl fullmac falling back to its built-in patch/RAM code and
  registering wlan0 on phy0, STP BT with hci0, the SC7A20 accelerometer,
  the stock chipone_tddi driver starting firmware 0231 from SRAM, the
  panel ESD checks and the PowerVR firmware load. Captured over the USB
  gadget console (COM11, 115200).
- `v32-mainline/test-20261230T2205Z-v32-runtime.txt`: live
  checks (IIO list with sc7a20 and raw x/y/z, wlan0/hci0, power
  supplies, DSI mode, touch firmware start, WFWD regions).
- The phone was restored to Android 10 plus Magisk after the test.

## v33-mainline (2026-12-30)

- `v33-mainline/test-20261230T2235Z-v33-dmesg.txt`: full dmesg of v33,
  the first clean build from the fork with patches 0000 to 0016
  (dandelion 0002 and 0005-0013 packaged as 0008-0016). Shows earlycon
  memcon0 active (with its early ioremap leak warning), CONNSYS init
  and wifi-fwdl fullmac with wlan0 on phy0, STP BT with hci0 and the LE
  fill-in, the SC7A20 accelerometer, touch firmware 0231 from SRAM,
  panel ESD checks, MMC HS400, the ALSA card and the PowerVR firmware
  load. Captured over the USB gadget console (COM11, 115200).
- `v33-mainline/test-20261230T2236Z-v33-runtime.txt`: live checks (IIO
  list with sc7a20 raw x/y/z and per-axis scales, wlan0/hci0, power
  supplies, DSI mode, ALSA card, touch firmware start).
- The phone was restored to Android 10 plus Magisk after the test.

## v34-mainline (2026-12-30)

- `v34-mainline/test-20261230T2318Z-v34-dmesg.txt` (53 825 B) and
  `test-20261230T2319Z-v34-runtime.txt` (10 451 B): first boot of v34,
  the kernel built by `build.sh` with pmbootstrap
  (`linux-xiaomi-angelican-mainline-7.4.0-r0.apk`, Alpine GCC 16.2.0).
  Panel, touch, MMC HS400, sc7a20, the ALSA card and PowerVR come up;
  CONNSYS stays not ready (`WFWD: CONSYS not ready init=0 mcu+0x600=0x0`)
  so there is no wlan0/hci0. The dmesg capture lost a few lines of the
  console output.
- `v34-mainline/test-20261230T2328Z-v34b-dmesg.txt` (7 411 B) and
  `test-20261230T2328Z-v34b-runtime.txt` (2 170 B): second boot of the
  same image; CONNSYS startup completes, wlan0 on phy0, hci0 with
  stp-bt, sc7a20, the ALSA card, DSI 720x1600 and `devices_deferred`
  empty. The dmesg file holds filtered excerpts (consys, pinctrl, WFWD).
- The phone was restored to Android 10 plus Magisk after the test.

## v35-cheip (2026-12-31)

- `v35-cheip/ssh-ui-01..04.txt`: OpenRC state, `cheip-shell` log,
  `card2-DSI-1`, input devices, backlight and UI restart checks after the
  first Cheip OS boot (rootfs sha256 `f2119f89...`, boot
  `boot-cheip-normal2.img` sha256 `7042bc4a...`).
- `v35-cheip/ssh-touch-01.txt`: `chipone-tddi` on `event2`, cold-boot
  firmware request failure (`-2`) and firmware load after the `spi3.0`
  rebind (firmware 0231, "Start device successfully").
- `v35-cheip/ssh-perf-01.txt`, `ssh-perf-02.txt`: governor, load,
  memory, top and renderer log (FemtoVG on llvmpipe before the switch,
  software renderer after; governor performance).
- `v35-cheip/ssh-boot-01.txt`, `ssh-boot-02.txt`: boot/runlevel checks and
  UI/hardware state.
- `v35-cheip/ssh-reboot-01.txt`: state after the reboot test (software
  renderer, governor performance, touch firmware failed at boot,
  `modemmanager` failed, load).
- `v35-cheip/debug-shell-01..07.txt`: bring-up diagnostics (shell.env,
  cheip-session, renderer markers, firmware files, SSH/doas checks).
- Raw logs stay outside the repository (they contain device data).
- Cold-boot check (`v35-cheip/ssh-coldboot-01.txt`): reboot
  2026-12-31T01:17:05Z, SSH up at uptime about 21 s; `spi3.0` rebound at
  17.4 s, firmware 0231 and "Start device successfully" at 17.6 s,
  `event2` touch device, shell on the software renderer, governor
  `performance`; `modemmanager`/`polkit`/`user.cheip` failed,
  `postmarketos-zram-swap` stopped.

## v36-cheip (2026-12-31)

- `v36-cheip/flash-v36.log`: fastboot flash of `boot` (4.23 s) and
  `userdata` (91.56 s) and `fastboot reboot` at 12:41:31 UTC.
- `v36-cheip/ssh-boot-01.txt`: uname, uptime, `/proc/swaps`, zram log,
  input devices, IRQ 15, `rc-status --all` after the v36 boot.
- `v36-cheip/ssh-dmesg-touch.txt`: chipone-tddi initramfs firmware load
  (firmware 0231, "Start device successfully" at 5.849 s) and rootfs
  mount at 6.787 s.
- `v36-cheip/ssh-state-01.txt`: CPU governor, software renderer log,
  zram compressor, processes and service state.
- `v36-cheip/build-v36.log`: pmbootstrap build of the final v36 image
  (13:30 to 13:32 UTC, exit 0).
- Raw logs stay outside the repository (they contain device data).

## v37-cheip (2026-12-31)

- `v37-cheip/flash-v37.log`: fastboot flash of `boot` (4.28 s) and
  `userdata` (91.71 s) and `fastboot reboot` at 13:24:59 UTC.
- `v37-cheip/ssh-boot-01.txt`: state after the v37 boot (uname, uptime,
  `/proc/swaps` with zram0, zram log, `rc-status --all` without
  `postmarketos-zram-swap` or failed services, governor, input devices,
  IRQ 15, shell log, chipone firmware timing).
- `v37-cheip/build-v37.log`: pmbootstrap build of the v37 image
  (13:03 to 13:05 UTC, exit 0).
- Raw logs stay outside the repository (they contain device data).
