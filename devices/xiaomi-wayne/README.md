# Cheip OS on the Xiaomi Mi 6X (`xiaomi-wayne`)

**A rescue for a 2018 Snapdragon 660 phone.** No Android and no vendor kernel:
a mainline Linux kernel, the Slint shell, and whatever the hardware gives us.

| | |
|---|---|
| Phone | Xiaomi Mi 6X (`wayne`) |
| SoC | Snapdragon 660 (SDM660), 4× Kryo 260 gold + 4× Kryo 260 silver, Adreno 512 |
| Memory | 4 or 6 GB RAM, 5.99" 1080×2160 LCD, eMMC |
| Kernel | `sdm660-mainline` 7.2.15 plus the patches in `kernel/`, built by CI |
| Status | **port** — boots to the initramfs debug shell on hardware; panel, touch and USB come up; the rootfs mount failed on a sparse image and the fix is building |

## What to expect

The Mi 6X is the **Mi A2 (`xiaomi-jasmine_sprout`) board under another name**:
same SoC, same panel, same touch controller. postmarketOS already runs on the
Mi A2, so this phone inherits its state of the art — which is honest and
limited.

**Expected to work** (as on the Mi A2 port, kernel 7.2.15): screen, touch, 3D
acceleration, Wi-Fi, Bluetooth, USB networking, storage, battery, haptics.

**Known not to work**: audio, camera, GPS, fingerprint, accelerometer, USB OTG,
and the whole cellular side — calls, SMS, mobile data. The sdm660 modem has
never been solved on mainline. Treat this as a **Wi-Fi tablet**.

Those are not all the same kind of "not working", and the difference decides how
expensive each one is:

- **Camera** — the driver has been upstream since 2020 and the tree already
  describes the camera block; it is switched off (`status = "disabled"` in
  `sdm630.dtsi`) and no sensor driver is enabled. Enablement plus per-sensor work,
  not a new driver.
- **Audio** — a real port: `sound/soc/qcom/` has no sdm660 machine driver.
- **Mobile data** — a different driver family (the phone has IPA v2.6L; mainline
  starts at v3.1). The experimental driver now initializes on-device, and the
  BAM/SMMU DMA fault is fixed and verified. Mobile data still does not work:
  ModemManager cannot find the modem's network port, so cellular remains an
  open integration task. A live check also found the modem's QMI radio mode
  stuck at "shutting down"; setting the mode online did not create the missing
  QMI control services were already responding. A boot image with earlier IPA
  loading and a fail-closed DMS recovery unit was built; artifact inspection
  confirmed the IPA module is in initramfs and the unit is enabled in the image.
  Only the boot partition was tested (UUIDs matched to the installed system),
  with exact readback and a fresh rollback backup. After reboot the phone's USB
  gadget still pings but SSH and debug ports are closed, so the runtime result
  is unknown. The DMS unit is in the image's rootfs, which was not written in
  this boot-only test. See [PROGRESS.md](PROGRESS.md).
- **CPU frequency scaling** — a real port too: no clock driver and no voltage
  table in mainline at any version, so the phone runs at fixed clocks and runs
  warm. The gap and the plan are in [CPUFREQ.md](CPUFREQ.md).

What we deliberately do not run together — and what that costs — is written down in
[CONFLICTS.md](CONFLICTS.md). The sources behind every "not yet" above are in
[research/](research/README.md), including the ones we rejected.

None of that is a claim about *this* phone until it is seen on *this* phone,
which is why `works[]` in `device.json` is empty on purpose.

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

If the image is only a little bigger than the system partition, the zip does not
stop: it first shrinks the boot partition inside the image (it holds the kernel
and a small initramfs, about 15 MB of files, in hundreds of MB of space) and
moves the root filesystem down, keeping every file, and only then continues.
New builds are also made with a small boot partition from the start
(`boot_size` 128 in pmbootstrap), so this is a safety net, not the normal path.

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

- **`cpuidle.off=1` is on the way out, and standby current cannot be measured
  yet.** The flag was there because the firmware's PSCI idle states stall this
  board (found on the Mi 6X by the Debian/Phosh port in
  [jakecommon/xiaomi-wayne-debian-sdm660](https://github.com/jakecommon/xiaomi-wayne-debian-sdm660)).
  Two patches replace it: the device tree keeps one retention state per CPU
  (build-verified, DTS check run 49699961189) and `deviceinfo` drops the flag,
  because a retention state keeps its context. Neither has been flashed, so the
  command line still carries the flag in every image built so far. And there is
  no battery current source in the config we build: the pmOS config asks for
  `CONFIG_BATTERY_QCOM_FG=m` (`config-postmarketos-qcom-sdm660.aarch64:2813`), a
  symbol this tree does not have — it still ships `pmi8998_fg.c` under
  `CONFIG_BATTERY_PMI8998_FG` (`drivers/power/supply/Kconfig:771`) — and a config
  line for an unknown symbol is dropped silently. So `modules-initfs`'s
  `pmi8998_fg` entry could never load, and the only `current_now` in sysfs is the
  charger's USB input current (`qcom_smbx.c:696`). No mA number exists for this
  board until the fuel gauge is built. See `PROGRESS.md`.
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
| `MODEM.md` | the modem map taken from the vendor tree, and what each part costs |
| `WIFI.md` | the board-file question settled: container contents, QMI board id, regulatory domain |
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
