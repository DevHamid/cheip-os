# Xiaomi Redmi Note 8 Pro (`xiaomi-begonia`)

I am porting Cheip OS to my own Redmi Note 8 Pro. This is my working folder
for the port, with the steps I ran and what failed on the phone.

Maintained by Artur ([darkonline](https://github.com/darkonline)), author of
the base port, with [vicentolabs](https://github.com/vicentolabs) as
co-maintainer; see [Credits](#credits).

Phone: MediaTek Helio G90T (MT6785V/CC), 2x Cortex-A76 + 6x Cortex-A55,
Mali-G76 MC4 (Panfrost), 6 GB RAM, 6.53 inch 1080x2340 LCD (this unit is a
Tianma panel), 128 GB UFS 2.1 + microSD, 4500 mAh, 64-bit (`aarch64`).
Bootloader is unlocked with Mi Unlock. MIUI 12.5.7.0.RGGEUXM (Android 11)
was on the phone before I installed Cheip OS.

Status: `port`, in progress. Tested on Cheip OS 0.6.46 with kernel
`6.16.4-r109` (image version 3) and `6.16.4-r111` (`#112`). Later kernels
`r114`-`r117` add a performance kernel config (no debug info, no ftrace,
HZ=1000, THP madvise, multi-gen LRU, builtin zram zstd), the first power-off
patch, `r117` goes back to the CSOT firmware filename in the DTS with the
Tianma blob installed under it, and `r118` restores the offset-0 frame
parser (an offset-1 variant had crept in for `r115`-`r117` and left the
touch dead). Kernel `r118` is the one in image `r119`, where the touch was
confirmed on the phone. Image `r120` carries kernel `6.16.4-r119` with the
full vendor MT6359 power-off sequence.

On 2026-12-28 I merged what Artur's `v0.120.136` adds and keeps: his
patches `0129`-`0136`, the `20261228` out-of-tree modules, libcamera
`r66`, the SCO/BTCVSD Bluetooth audio tools and the charger, PipeWire and
udev fixes. His `0129`, `0131`, `0133` and `0134` are not the same
patches as mine, so I moved my touch and power-off patches to `0137`-`0140`:
the tree is now 140 consecutive patches (`0001`-`0140`) and the kernel
APKBUILD is `r121`. Image `r120` on the phone still has the old numbers.
The full log of what I tried is in [PROGRESS.md](PROGRESS.md).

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
- Touch: works well on the phone with kernel `r118` (image `r119`,
  confirmed by the user). The unit has a Tianma panel; the Tianma blob is
  installed under the CSOT filename the DTB asks for, patch `0137` parses
  the frame from offset 0 and `0138` clamps the edges (in image `r119`
  they were numbered `0129` and `0131`).

## What is missing

- Power off: the phone did not turn off from the menu; the kernel console
  stayed on screen. `0139` only cleared PWRHOLD. Patch `0140` (kernel
  `6.16.4-r119`, image `r120`; numbered `0133` and `0134` there) runs the
  full vendor MT6359 sequence (RTC shutdown, TMA `0x9ca6` +
  `SDN_DLY_ENB`, `BBPU` reload, PWRHOLD) and, when a charger is present,
  the vendor TOPRGU "charger" reset like stock. Tested on the phone with the
  USB cable connected (`/sbin/poweroff` over SSH): the phone left Linux,
  SSH closed and the USB device disappeared instead of staying on the
  console. The unplugged test on `r120` failed (user report and screen
  photos, 2026-12-28): the console keeps printing a `bm_update_status` line
  every 10 s and its timestamps keep going up, so the kernel stays alive and
  neither the PMIC cut nor a reset happens. `poweroff` stays in `missing`;
  the dmesg lines of `mt6397-rtc` of that attempt are still pending to see
  which step is skipped without a charger.
- Old touch notes (kept for history, with the numbers I used then: they are
  `0137`/`0138` now): it delivers events, but it is not usable yet with the CSOT touch
  firmware. I get ghost contacts and the edges are unreliable. The kernel
  delivers events across the full range, but raw captures show the Novatek IC
  reporting up to 7 contacts at once. This unit has a Tianma panel, and
  mainline 6.16.4 loads the CSOT touch firmware. I tested the Tianma firmware
  on the phone by putting it in the initramfs under the CSOT name (`mkinitfs`
  and a reboot), and the touch improved a lot. The packaged variant with
  patch `0132` (DTS asking for the Tianma filename) never made the touch work
  on a flashed image, so `0132` is reverted: the DTS asks for the CSOT name
  again and `sources/packages/firmware-xiaomi-begonia` (commit `ea59e1c`)
  installs the Tianma blob under `nt36672a_begonia_csot.bin.zst`, exactly
  like the manual test. Kernel `r117` carries that packaged fix. The real
  cause of the dead touch on flashed images turned out to be patch `0129`:
  `r115`-`r117` shipped an offset-1 variant (read `max_touches*6+1`, parse
  from `buf[1]`) and on the phone the parser only logged `slot out of
  range` / `unknown state` messages. Disassembly of the modules showed
  `r111` (touch worked) parsed from offset 0. Kernel `r118` restores offset
  0 and touch is confirmed on the phone with image `r119` (`works` in
  `device.json`).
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
| `kernel/` | 140 consecutive patches (`0001` to `0140`: `0129`-`0136` are Artur's, `0137`-`0140` are mine) and config for Linux 6.16.4, plus `kernel/README.md` with the pinned commit and sha512 |
| `pmaports/linux-postmarketos-mediatek-mt6785/` | kernel APKBUILD and the out-of-tree module tarball (Wi-Fi/BT/FM/GPS, CCCI modem, TFA98xx, VCODEC, VPU) |
| `pkg/` | `cheip-device-xiaomi-begonia`: `shell.env`, `cheip-shell.service`, `cheip-session-begonia`, `cheip-pre-begonia`, udev rules, firmware import service and script |
| `device-xiaomi-begonia/` | pmaports device package and `deviceinfo` |
| `firmware/` | read-only first-boot import from the phone's `vendor` partition, and a local MIUI extractor |
| `sources/` | darkonline's sources: `begonia-support`, `begonia-config`, `begonia-wifi`, `begonia-modem`, `begonia-gps`, `begonia-audio`, `begonia-fp`, `begonia-vcodec`, `begonia-vpu`, and patched `packages/`, including the `firmware-xiaomi-begonia` overlay with the CSOT and Tianma touch blobs (downloaded by abuild) |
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

The first 128 patches and `0129`-`0136` come from Artur's tree (his
`v0.120.136`): BT SCO throttle, BTCVSD front end, the real SOC after
charging, the low battery voltage throttle, the SPM suspend watchdog log,
OV8856 at 16 MP and the active Bayer order, and LVTS re-initialisation on
resume. The last four are mine, renumbered so that every patch stays
consecutive (image `r120` still has them as `0129`, `0131`, `0133` and
`0134`):

- `0137` (was `0129`) parses the frame from offset 0, retries the SPI read
  3 times and drops out-of-range points. The offset-1 version (read
  `*6+1`, parse from `buf[1]`) broke all touch events on the phone; it was
  in the tree for `r115`-`r117` and is removed in `r118`.
- `0138` (was `0131`) clamps the right and bottom edge to `max - 1` for the
  compositor window, after the range check of `0137`. It is in the tested
  `r111` kernel. It was regenerated for the offset-0 parser in `r118`.
- A patch that made the device tree ask for
  `novatek/nt36672a_begonia_tianma.bin` instead of the CSOT blob (`0132`
  then) was reverted in `r117` and is no longer in the set: flashed images
  with it left the touch dead. The DTS asks for the CSOT name and the
  firmware overlay installs the Tianma blob under that CSOT name, which is
  what worked in the manual initramfs test.
- `0139` (was `0133`) stops the sys-off chain after the `mt6397` PWRHOLD
  write (power off did not finish the job before). It stays under `0140`.
- `0140` (was `0134`, rewritten for image `r120`) runs the whole vendor
  MT6359 power-off sequence: EOSC32 clock, 32K export off unless an RTC GPIO
  user exists, alarm cleared, `BBPU` = KEY|CLR|PWREN with `AL_MASK` = DOW
  and CLR wait, TMA `0x9ca6` (MT6359P) with `SDN_DLY_ENB` cleared,
  `BBPU` |= KEY|RELOAD, then PWRHOLD. With a charger (`CHR_CON0` bit 0,
  sampled in a power-off prepare handler) it then does the vendor TOPRGU
  "charger" reset (`wdt_arch_reset(0)`); without one it waits up to 1.1 s
  and resets anyway; `NOTIFY_STOP` is still returned if it is somehow
  alive. Kernel `6.16.4-r119` is built and flashed in image `r120`; the
  current tree is `r121` (140 patches, Artur's two new config options,
  extmod `20261228`), not flashed yet.

## Build

`build.sh` copies the device and kernel packages into `$APORTS` and builds
them with `pmbootstrap`. Defaults are on for a full image:

- `BEGONIA_BUILD_SUPPORT=1` stages and builds `begonia-support` (systemd).
- `BEGONIA_BUILD_PATCHED=1` injects and builds patched `mesa`, `modemmanager`,
  `libcamera` and `iio-sensor-proxy` from `sources/packages/`.
- `BEGONIA_BUILD_LIBFPRINT=1` adds `libfprint` (opt-in).
- `BEGONIA_BUILD_FIRMWARE=1` copies `firmware-xiaomi-begonia` from
  `sources/packages/` (commit `ea59e1c`) into `$APORTS/device/testing` and
  builds it. It installs the Tianma blob as the CSOT filename the DTS asks
  for. The tarball is downloaded from the `mt6785-mainline/firmware` repo by
  abuild; no blobs are in this repo.
- `BEGONIA_FW_DIR=<dir>` points to a local folder with MIUI firmware for a
  local build. Never use it in public CI.

The systemd fix for the Cheip UI is one line in
`packaging/postmarketos-ui-cheip/APKBUILD`
(`options="... pmb:default-systemd pmb:support-systemd"`). It is outside the
device folder and needs its own pull request.

## Credits

- **Maintainer, author of the base port: Artur
  ([darkonline](https://github.com/darkonline))** -
  [darkonline/nura-xiaomi-begonia](https://github.com/darkonline/nura-xiaomi-begonia):
  the Linux port, kernel patches, out-of-tree modules, services and packages.
  Beta 0.109.128 was the base of this port. His tag `v0.120.136` is merged
  here on 2026-12-28 (patches `0129`-`0136`, extmod `20261228`, libcamera
  `r66`, SCO/BTCVSD tools, charger/PipeWire/udev fixes), so patches
  `0001`-`0136` are his. Repo code MIT, kernel and modules GPL-2.0-only.
- **Co-maintainer: [vicentolabs](https://github.com/vicentolabs)** -
  everything added or improved here on top of the base port:
  - Cheip OS integration: the `cheip-device-xiaomi-begonia` package,
    `cheip-session-begonia` session and service, `cheip-pre-begonia`, install
    and build steps, and the firmware overlay step in `build.sh`.
  - systemd and the missing `/run/user/10000` directory (the screen stayed
    grey before that fix).
  - Kernel config optimisation (no debug info, no ftrace, HZ=1000, THP
    madvise, multi-gen LRU, builtin zram zstd).
  - Touch on a Tianma unit: `0137` (`0129` in image `r120`) parses the
    frame from offset 0, `0138` (`0131`) clamps the edges, an earlier
    patch that asked for the Tianma filename is removed and the
    `firmware-xiaomi-begonia` overlay installs the Tianma blob under the
    CSOT filename the DTB asks for.
  - Power-off patches `0139` and `0140` (`0133` and `0134` in image
    `r120`; full vendor MT6359 sequence and the TOPRGU charger reset; with a
    cable the phone leaves Linux and USB, without one it still does not turn
    off, so `poweroff` stays in `missing`).
  - Merging Artur's `v0.120.136` (2026-12-28): keeping every patch
    consecutive with his `0129`-`0136` in place, the extmod `20261228`
    swap, libcamera `r66`, the SCO/BTCVSD Bluetooth audio tools in
    `stage-begonia-support.sh` and his charger, PipeWire and udev files.
  - Camera fix: libcamera packages in the device package and
    `CHEIP_CAMERA_TURN=180` in `shell.env` (not tested on the phone yet).
  - Documentation, progress log and the tests on the phone.
- [Dinolek](https://github.com/Dinolek) and `mt6785-mainline`: upstream
  postmarketOS port and kernel tree.
- [eyesblue/begonia-linux](https://github.com/eyesblue/begonia-linux): another
  begonia port on kernel 7.4.
- Device request: [cheip-os#220](https://github.com/cheipstudio-cmyk/cheip-os/issues/220).
