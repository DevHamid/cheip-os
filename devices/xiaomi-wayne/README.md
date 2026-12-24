# Cheip OS on the Xiaomi Mi 6X (`xiaomi-wayne`)

**A rescue for a 2018 Snapdragon 660 phone.** No Android and no vendor kernel:
a mainline Linux kernel, the Slint shell, and whatever the hardware gives us.

| | |
|---|---|
| Phone | Xiaomi Mi 6X (`wayne`) |
| SoC | Snapdragon 660 (SDM660), 4× Kryo 260 gold + 4× Kryo 260 silver, Adreno 512 |
| Memory | 4 or 6 GB RAM, 5.99" 1080×2160 LCD, eMMC |
| Kernel | `sdm660-mainline` 7.2.15 plus the patches in `kernel/`, built by CI |
| Status | **port** — Cheip OS shell runs on mainline `7.2.15-sdm660` with the Skia renderer on Adreno 512 (freedreno FD512); hardware verified on 2026-12-24: display/touch, GPU, CPU/GPU DVFS, battery + charging, Bluetooth controller (hci0), speaker playback, Waydroid Android on freedreno. Open: Wi-Fi/BT data path, audio capture, camera capture, cellular (IPA v2.6L), suspend, sandboxed-Play image — see `PROGRESS.md`. |

## What to expect

The Mi 6X is the **Mi A2 (`xiaomi-jasmine_sprout`) board under another name**:
same SoC, same panel, same touch controller. postmarketOS already runs on the
Mi A2, so this phone inherits its state of the art — which is honest and
limited.

**Verified working on this phone (2026-12-24, kernel 7.2.15-sdm660 #3)**: screen
(1080x2160 at 60 Hz, shell on Skia OpenGL), touch, 3D acceleration (Mesa
freedreno FD512), CPU frequency scaling (300 MHz-1.82/2.34 GHz) and GPU devfreq
(up to 588 MHz), battery gauge + charging, Bluetooth controller (`hci0` up),
speaker playback, and the Waydroid Android container rendering on freedreno.

**Still open**: Wi-Fi and Bluetooth data paths, audio microphone capture, camera
capture, the whole cellular side (calls, SMS, mobile data — the sdm660 modem
firmware asserts), suspend/deep sleep, GPS, fingerprint, rotation, and the
sandboxed-Play Waydroid image. See `PROGRESS.md` for the dated evidence.

Those are not all the same kind of "not working", and the difference decides how
expensive each one is:

- **Camera** — the driver has been upstream since 2020; the tree already
  describes the camera block and our DTS enables CAMSS/CCI, the sensor drivers
  are in the patch series. What is left is per-sensor capture proof, not a new
  driver.
- **Audio** — speaker playback works through the sdm660 card; the microphone
  capture chain (DEC mux/ADC) is the part still missing.
- **Mobile data** — a different driver family (the phone has IPA v2.6L; mainline
  starts at v3.1). The hardest item on the list.
- **CPU frequency scaling** — solved with kernel patches `0004`/`0005` (OSM
  driver without TZ); see [CPUFREQ.md](CPUFREQ.md) for the history.

What we deliberately do not run together — and what that costs — is written down in
[CONFLICTS.md](CONFLICTS.md). The sources behind every "not yet" above are in
[research/](research/README.md), including the ones we rejected.

The checklist-based scorecard (20 Android "Manual Test" tiles plus the system items) is
[PARITY-MATRIX.md](PARITY-MATRIX.md): 39 of 52 automated checks pass on the current
kernel. It also records why nothing there is called "Android-equivalent" yet - the
phone no longer runs stock Android, so there is no baseline to compare against.

None of that is a claim about *this* phone until it is seen on *this* phone:
`works[]` in `device.json` lists only what was observed on the device, with the
date and the evidence in `PROGRESS.md`.

## Install

You need an unlocked bootloader, a USB cable and a Linux PC. **Your Android data
is not touched.** This writes the boot and system partitions and leaves
`userdata` — photos, apps, messages — exactly as it is, so going back to Android
does not need a format.

### Option A — recovery zip (one file)

```sh
# phone in TWRP -> Advanced -> ADB Sideload, then on the PC:
adb devices                        # must say "sideload"
adb sideload cheip-os-xiaomi-wayne-<version>.zip
```

The zip backs up your boot partition to `/sdcard/wayne-backup/` before writing
anything (that backup now survives, because userdata survives), checks the image
fits in `system` before touching a byte, reads the boot image back and compares
md5, then streams the root filesystem into the system partition and proves a
partition table landed there. It does not reboot on its own.

### Option B — fastboot (two images)

```sh
fastboot flash system xiaomi-wayne.img
fastboot flash boot   xiaomi-wayne-boot.img
fastboot reboot
```

Both images must come from the same build: they only work as a pair.

### Getting back to Android

```sh
fastboot flash boot   /path/to/boot-p58-<date>.img   # the zip made this backup
fastboot flash system <the stock ROM's system.img>
```

No wipe: the data partition was never written, so Android boots on its own data
again. Formatting data is what a wipe-based installer forces — the phone comes
back with a foreign filesystem in userdata and Android can only offer to erase
it. This port does not do that.

## First boot checklist

In this order, one at a time:

1. Kernel reaches userspace: `ssh user@172.16.42.1` over the USB cable
2. Display and touch
3. Wi-Fi
4. GPU (the shell draws on Skia)
5. Sound, then everything else

## Build it yourself

Everything builds in GitHub Actions on a stock runner; no local toolchain.

```
Actions -> Port images -> Run workflow -> devices: xiaomi-wayne, ui: none   # first boot
Actions -> Port images -> Run workflow -> devices: xiaomi-wayne, ui: cheip,
             runner: ubuntu-24.04-arm                                       # desktop
Actions -> Recovery zip (rom.zip) -> Run workflow
```

`ui: none` builds a **console image**: kernel, device package and initramfs, no
Slint shell and no gst/webkit. That is what a port's first boot needs — text on
the panel, `ssh user@172.16.42.1` over USB, `dmesg` to read — and it does not
wait for the Rust shell, so it is also the faster lane.

`ui: cheip` is the desktop and needs `runner: ubuntu-24.04-arm`. The default
x86_64 runner cannot finish it today: pmbootstrap builds through an x86_64
chroot, and the Alpine packages that chroot needs are mid-rebuild upstream
(`so:libxml2.so.2` has no provider). The native arm runner has no x86_64
package in the way. Both variants publish under the same names, so the newest
build is the one in `ports` — check `xiaomi-wayne.version` and the `.sha256`
before flashing.

Artifacts go to the `ports` release, the flashable zip to `wayne-rom`. A cold
run is about an hour, most of it the kernel. Locally:

```sh
sh devices/xiaomi-wayne/build.sh "$(pmbootstrap config aports)" "$PWD"
```

## Things this phone does differently

- **`cpuidle.off=1` is gone and battery current exists now.** Checked on the
  phone on 2026-12-24: `/proc/cmdline` has no `cpuidle.off`, and
  `/sys/class/power_supply/qcom-battery/current_now` exists (fuel gauge built)
  next to `pm660-charger/current_now`. The retention-only cpuidle states from
  patch `0002` are what the phone runs. The earlier notes about a missing
  config symbol in `config-postmarketos-qcom-sdm660` are historical; see
  `PROGRESS.md`.
- **Wi-Fi: the board file is not the unknown part.** `firmware-xiaomi-jasmine_sprout`
  installs one generic `board-2.bin`: 25 images keyed only by QMI board id
  (`4 7 9 a b d e f 14 30-37 102 104-109 ff`), nothing device-specific, so there
  is no "Mi A2 board file" to swap out. `ath10k` picks the image by the board id
  the WLAN DSP reports over QMI (`0xff` on every WCN3990 board of this class read
  so far), and the `c2-00369` / `c2-00811` pair once quoted here is a firmware
  *release* string, not a board id. The real defect is the `ff` image's
  regulatory domain, `0x809C`, which pins `phy0` to CN and ignores
  `iw reg set`. Evidence, the drop-in blob and the two-step test: `WIFI.md`.
- **Single boot partition, no A/B slots.** Both images go to the same
  partitions every time; there is no slot to fall back to.
- **One panel in the device tree.** If this unit shipped a BOE panel instead of
  the Tianma TL060FVXS16-00, the screen stays black on boot while everything
  else works.
- **A boot that hangs now leaves a note.** The phone's RAM already had a small
  reserved patch kept aside for the last thing the kernel printed
  (pstore/ramoops: the upstream jasmine DTS node `ramoops@a0000000`, 4 MiB,
  split 128 KiB console / 128 KiB record / 128 KiB pmsg, and `CONFIG_PSTORE`,
  `CONFIG_PSTORE_RAM`, `CONFIG_PSTORE_CONSOLE` =y in the shipped image). What
  was missing is what turns a silent hang into a written note: a task stuck in
  uninterruptible sleep raises no exception, so nothing is ever dumped.
  `CONFIG_DETECT_HUNG_TASK` + `CONFIG_BOOTPARAM_HUNG_TASK_PANIC` in
  `kernel/config-additions` panic after 120 s in D state, and
  `CONFIG_PANIC_TIMEOUT=-1` (base config) reboots at once, so the next boot
  reads `/sys/fs/pstore/dmesg-ramoops-0` (the blocked task's stack) and
  `console-ramoops-0` (the console tail — written continuously, so it exists
  after any reboot, not only after a panic). Read them with
  `cat /sys/fs/pstore/*`; a `console-ramoops-0` that ends mid-sentence is the
  point where the boot stopped.

## Inside this folder

| file | what it is |
|---|---|
| `device.json` | the contract: what works, what does not, how to install |
| `install.json` | the flash recipe the installer shows |
| `ASSESSMENT.md` | the honest state: proven, built-but-unproven, skipped, blocked |
| `TECHNICAL.md` | partitions, offsets, build chain, firmware, hard parts |
| `CHANGELOG.md` | plain-language history for whoever owns the phone |
| `PROGRESS.md` | dated log with run numbers — what was proven, and when |
| `CPUFREQ.md` | the missing CPU frequency scaling, verified and planned |
| `PARITY-MATRIX.md` | the Android-parity scorecard: 20 tiles + system items, per-tile PASS/FAIL/WARN and the parity level reached |
| `tools/parity/` | the parity checker adapted for the SSH path, plus the buffered-IIO sensor reader it needs |
| `MODEM.md` | the modem map taken from the vendor tree, and what each part costs |
| `WIFI.md` | the board-file question settled: container contents, QMI board id, regulatory domain |
| `WAYDROID.md` | Android apps on this phone: kernel prerequisites, which image, what is still unproven |
| `FEATURES.md` | what the kernel tree already gives us per subsystem: enablement or port |
| `kernel/` | the device tree patch and the extra kernel config |
| `build.sh`, `build/` | what CI runs to make the packages |
| `pmaports/` | the device package: APKBUILD, deviceinfo, initfs modules |

## Provenance

- `kernel/0001-...` adds `sdm660-xiaomi-wayne.dts`, derived from
  `sdm660-xiaomi-jasmine.dts` (GPL-2.0+ OR BSD-3-Clause) in
  [sdm660-mainline/linux](https://github.com/sdm660-mainline/linux) tag
  `v7.2.15-sdm660`. The deltas are the ones the Debian port documents in
  `arch/arm64/boot/dts/qcom/sdm660-xiaomi-wayne.dts` of
  [jakecommon/linux-sdm660-xiaomi-wayne](https://github.com/jakecommon/linux-sdm660-xiaomi-wayne).
- No vendor files in this folder. Firmware comes from the aports packages the
  device package depends on.

Maintained by [@DevHamid](https://github.com/DevHamid).
