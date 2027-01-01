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
`r114`-`r118` add a performance kernel config (no debug info, no ftrace,
HZ=1000, THP madvise, multi-gen LRU, builtin zram zstd) and the touch
parser fixes; image `r120` carries kernel `r119` with the first full MT6359
power-off sequence, image `r121` the merge of `v0.120.136` (140 patches) and
image `r122` kernel `r122`, where the power-off sequence runs in the
`SYS_OFF_MODE_POWER_OFF_PREPARE` handler.

On 2026-12-28 I merged Artur's `v0.120.136` (patches `0129`-`0136`, extmod
`20261228`, libcamera `r66`, SCO/BTCVSD tools) and on 2026-12-29 his
`v0.126.145`: patches `0137`-`0145` (touch firmware chosen by the panel the
bootloader reports, Tianma panel init, 64 MP main camera, CAMSV, AK09918
compass fix, USB PD at boot), extmod `20261229`, the FM radio app package
and the updated packages and services. My touch and power-off patches are
now `0146`-`0150`: 150 consecutive patches (`0001`-`0150`) and the kernel
APKBUILD is `r127`. Kernel `6.16.4-r127` was built and flashed on
2026-12-29 (image `r127`): the phone boots it, SSH works and the Cheip
session is active; power off on r127 is confirmed without a cable (the menu
Power off and a watchdog that runs `poweroff -f` after unplugging cut power
and the next cold boot took 41-42 s, no Redmi logo loop; see PROGRESS.md);
touch on r127 is confirmed by the user (2026-12-29). Image `r122` had
the old numbers (`0137`-`0141`). The full log
of what I tried is in [PROGRESS.md](PROGRESS.md).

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
  confirmed by the user). The unit has a Tianma panel. Since the
  `v0.126.145` base, Artur's `0137`-`0139` list both touch firmwares in the
  DTS and pick the one of the panel the bootloader reports; my `0146` and
  `0147` keep the offset-0 parser retry and the edge clamp (in image `r119`
  the parser fix was `0129` and the clamp `0131`; in image `r122` they were
  `0137` and `0138`). Touch is confirmed on the phone with image `r127`
  (2026-12-29, Tianma panel): the driver bound to `spi2.0` and `0137` picked
  the Tianma firmware from `/chosen/atag,videolfb`.

## What is missing

- Power off: the phone did not turn off from the menu; the kernel console
  stayed on screen. `0148` only cleared PWRHOLD. `0149` (kernel `r119`,
  image `r120`; numbered `0133` and `0134` there) runs the full vendor
  MT6359 sequence (RTC shutdown, TMA `0x9ca6` + `SDN_DLY_ENB`, `BBPU`
  reload, PWRHOLD) and, with a charger, the vendor TOPRGU "charger" reset
  like stock. `0150` (kernel `r122`, image `r122`; numbered `0141` there)
  moves the whole sequence to the `SYS_OFF_MODE_POWER_OFF_PREPARE` handler,
  because the console-ramoops of `r121` showed the atomic handler sleeping
  inside an RCU read-side critical section. With the USB cable connected,
  `poweroff` takes the phone off Linux and off USB. On `r122` without a
  cable the PMIC cut power right after the PWRHOLD log, but the next boot
  stayed in a loop at the Redmi logo (user report); the phone went to
  fastboot and came back to Linux with a cable. On `r127` (2026-12-29)
  the loop did not reproduce: three unplugged power offs cut power and the
  next cold boots reached the Cheip session in 41-42 s. The menu Power off
  failed for a different reason: `cheip-helper` (part of Cheip OS, not the
  device; reported to Buffy as B10) runs `killall5` from a detached worker
  inside the cgroup of `cheip-shell.service`, so systemd killed the worker
  when the shell died, before it remounted and called `poweroff -f`.
  `cheip-shell.service` in this package now sets `KillMode=process` so the
  worker survives; the user confirmed the menu Power off without a cable
  on `r127`. Remove that workaround when `cheip-helper` is fixed.
- Old touch notes (kept for history, with the numbers I used then: they
  were `0137`/`0138` in image `r122` and are `0146`/`0147` now): it delivers
  events, but it is not usable yet with the CSOT touch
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
  like the manual test. Kernel `r117` carries that packaged fix. In the
  `v0.126.145` merge that overlay is gone: the DTS lists both firmwares
  with `mediatek,lcm-names` and Artur's package installs both blobs. The real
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
| `kernel/` | 150 consecutive patches (`0001` to `0150`: `0001`-`0145` are Artur's from `v0.126.145`, `0146`-`0150` are mine) and config for Linux 6.16.4, plus `kernel/README.md` with the pinned tag and sha512 |
| `pmaports/linux-postmarketos-mediatek-mt6785/` | kernel APKBUILD; it downloads the out-of-tree module tarball (Wi-Fi/BT/FM/GPS, CCCI modem, TFA98xx, VCODEC, VPU) from Artur's repo pinned at commit `fd0c19ca` and checks its sha512 |
| `pkg/` | `cheip-device-xiaomi-begonia`: `shell.env`, `cheip-shell.service`, `cheip-session-begonia`, `cheip-pre-begonia`, udev rules, firmware import service and script |
| `device-xiaomi-begonia/` | pmaports device package and `deviceinfo` |
| `firmware/` | read-only first-boot import from the phone's `vendor` partition, and a local MIUI extractor |
| `sources/` | darkonline's sources (`v0.126.145`): `begonia-support`, `begonia-config`, `begonia-wifi`, `begonia-modem`, `begonia-gps`, `begonia-audio`, `begonia-fp`, `begonia-vcodec`, `begonia-vpu`, `begonia-camera`, and patched `packages/`, including `firmware-xiaomi-begonia` with the CSOT and Tianma touch blobs (downloaded by abuild) and `begonia-fm-radio` (APKBUILD only; source tarball downloaded by abuild from Artur's repo at commit `fd0c19ca`; not built for Cheip OS: no Plasma/Kirigami desktop) |
| `scripts/` | helper scripts, including `stage-begonia-support.sh` and `first-boot-dump.sh` |
| `build.sh` | build script for pmbootstrap; checks the pinned kernel tarball sha512 |

No proprietary firmware, phone data, private keys or binary archives are in
this folder. On first boot `begonia-import` reads calibration data from the
phone's own partitions, read-only. The stock chroot binaries and firmware
come from the phone's MIUI partitions. The kernel extmod and
`begonia-fm-radio` tarballs are downloaded by abuild from Artur's repo at
tag `v0.126.145` (commit `fd0c19caad0591fd4d8d2be1d78dfb3d99cac0c1`) and
checked by sha512 in their APKBUILDs.

No passwordless sudo is shipped: `90-user-nopasswd` (which let the user run
anything with `sudo` without a password) is removed. The only sudoers entry
is `92-begonia-nfc`, which allows running `/usr/bin/nfc-poll` without a
password.

## Kernel

Linux 6.16.4 from `mt6785-mainline/linux`, tag `6.16.4-r0` (archive
`linux-6.16.4-r0.tar.gz`, the same one Artur's `v0.126.145` builds). The
tarball sha512 is in `kernel/README.md`, in the kernel APKBUILD and checked
in `build.sh` before the build. The boot image is `boot.img`.

Patches `0001`-`0145` come from Artur's tree (tags `v0.120.136` and
`v0.126.145`): BT SCO throttle, BTCVSD front end, the real SOC after
charging, low battery voltage throttle, SPM suspend watchdog log, OV8856,
LVTS re-initialisation on resume, touch firmware chosen by the panel the
bootloader reports (`0137`), Tianma panel init (`0139`), UI SOC at charge
rate, 64 MP S5KGW1 mode, CAMSV, AK09918 compass fix and USB PD at boot
(`0140`-`0145`). The last five are mine, renumbered so that every patch
stays consecutive (image `r122` has them as `0137`-`0141`, image `r120` as
`0129`, `0131`, `0133` and `0134`):

- `0146` (was `0137`, `0129` in image `r120`) parses the frame from offset
  0, retries the SPI read 3 times and drops out-of-range points. The
  offset-1 version (read `*6+1`, parse from `buf[1]`) broke all touch
  events on the phone; it was in the tree for `r115`-`r117` and is removed
  in `r118`.
- `0147` (was `0138`, `0131` in image `r120`) clamps the right and bottom
  edge to `max - 1` for the compositor window, after the range check of
  `0146`. It is in the tested `r111` kernel. It was regenerated for the
  offset-0 parser in `r118`.
- A patch that made the device tree ask for
  `novatek/nt36672a_begonia_tianma.bin` instead of the CSOT blob (`0132`
  then) was reverted in `r117`: flashed images with it left the touch
  dead. In the `v0.126.145` merge (2026-12-29) Artur's `0137`-`0139` and
  his `firmware-xiaomi-begonia` replace the old overlay: the DTS lists both
  firmwares with `mediatek,lcm-names`, the package installs both blobs and
  the driver picks the one of the panel the bootloader reports.
- `0148` (was `0139`, `0133` in image `r120`) stops the sys-off chain after
  the `mt6397` PWRHOLD write (power off did not finish the job before). It
  stays under `0149`.
- `0149` (was `0140`, `0134` in image `r120`) runs the whole vendor MT6359
  power-off sequence: EOSC32 clock, 32K export off unless an RTC GPIO user
  exists, alarm cleared, `BBPU` = KEY|CLR|PWREN with `AL_MASK` = DOW and
  CLR wait, TMA `0x9ca6` (MT6359P) with `SDN_DLY_ENB` cleared, `BBPU` |=
  KEY|RELOAD, then PWRHOLD. With a charger (`CHR_CON0` bit 0, sampled in a
  power-off prepare handler) it does the vendor TOPRGU "charger" reset
  (`wdt_arch_reset(0)`). Kernel `6.16.4-r119` is built and flashed in image
  `r120`; `0150` replaces the atomic sequence and the charger reset logic.
- `0150` (was `0141` in image `r122`) moves the whole EOSC/F32KOB/alarm/
  RTC_BBPU/SDN_DLY/PWRHOLD sequence from the atomic power-off handler to
  the `SYS_OFF_MODE_POWER_OFF_PREPARE` handler (process context, sleeping
  allowed), uses the sleeping `regmap_read_poll_timeout()` and logs
  read-backs of `PSEQ_ELR1`, `PPCCTL0` and `RTC_BBPU` with `pr_emerg`. The
  r121 `console-ramoops` of the poweroff attempt shows why: the atomic
  handler ran inside an RCU read-side critical section and called regmap ->
  `pwrap_read16()` -> `usleep_range_state()` -> `schedule()` ("Voluntary
  context switch within RCU read-side critical section!"), so `RTC_BBPU
  0x3 stuck, mask 0x2`, the PWRHOLD write never reached the PMIC (`PMIC
  interface CRC error`), the kernel hung and the watchdog reset after
  31 s. The atomic handler now only logs: with a charger it waits 100 ms
  and resets through TOPRGU to charger mode; without one it returns
  `NOTIFY_STOP` without a TOPRGU reset (no charger-mode loop). Without a
  charger the prepare handler waits up to 1.1 s for the PMIC to cut power.
  Built as `r122` and flashed: with a charger it takes the phone off Linux
  and USB; without one the PMIC cut power right after the PWRHOLD log, but
  the next boot stayed in a loop at the Redmi logo (user report). On `r127`
  (2026-12-29) the loop did not reproduce (three cold boots of 41-42 s) and
  the menu Power off works without a cable with `KillMode=process` in
  `cheip-shell.service` (workaround for `cheip-helper` B10; see PROGRESS.md).

## Build

`build.sh` copies the device and kernel packages into `$APORTS` and builds
them with `pmbootstrap`. Defaults are on for a full image:

- `BEGONIA_BUILD_SUPPORT=1` stages and builds `begonia-support` (systemd).
- `BEGONIA_BUILD_PATCHED=1` injects and builds patched `mesa`, `modemmanager`,
  `libcamera` and `iio-sensor-proxy` from `sources/packages/`.
- `BEGONIA_BUILD_LIBFPRINT=1` adds `libfprint` (opt-in).
- `BEGONIA_BUILD_FIRMWARE=1` copies `firmware-xiaomi-begonia` from
  `sources/packages/` (commit `ea59e1c`) into `$APORTS/device/testing` and
  builds it. It installs both touch firmwares, CSOT and Tianma; kernel
  `0137`-`0139` pick the one of the panel the bootloader reports. The
  tarball is downloaded from the `mt6785-mainline/firmware` repo by abuild;
  no blobs are in this repo.
- `BEGONIA_BUILD_SUPPORT=1` drops the `begonia-fm-radio` dependency (Artur's
  Kirigami FM radio app package) and the Plasma Mobile pieces from the
  staged `begonia-support`: Cheip OS has no Plasma/Kirigami desktop. `fm_tool`
  and the `fm-radio` CLI are still staged.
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
  Beta 0.109.128 was the base of this port. His tags `v0.120.136` (merged
  2026-12-28: patches `0129`-`0136`, extmod `20261228`, libcamera `r66`,
  SCO/BTCVSD tools) and `v0.126.145` (merged 2026-12-29: patches
  `0137`-`0145`, extmod `20261229`, touch firmware per panel, Tianma panel
  init, 64 MP camera, CAMSV, compass and USB PD fixes, updated packages) are
  here, so patches `0001`-`0145` are his. Repo code MIT, kernel and modules
  GPL-2.0-only.
- **Co-maintainer: [vicentolabs](https://github.com/vicentolabs)** -
  everything added or improved here on top of the base port:
  - Cheip OS integration: the `cheip-device-xiaomi-begonia` package,
    `cheip-session-begonia` session and service, `cheip-pre-begonia`, install
    and build steps, and the firmware and support staging in `build.sh`.
  - systemd and the missing `/run/user/10000` directory (the screen stayed
    grey before that fix).
  - Kernel config optimisation (no debug info, no ftrace, HZ=1000, THP
    madvise, multi-gen LRU, builtin zram zstd).
  - Touch on a Tianma unit: `0146` (`0137` in image `r122`, `0129` in
    image `r120`) parses the frame from offset 0 with retry and drops
    out-of-range points, `0147` (`0138` in image `r122`, `0131` in image
    `r120`) clamps the edges.
  - Power-off patches `0148`-`0150` (`0139`-`0141` in image `r122`,
    `0133`/`0134` in image `r120`; full vendor MT6359 sequence in the
    sys-off prepare handler and the TOPRGU charger reset) and the
    `KillMode=process` workaround in `cheip-shell.service` for the menu
    Power off until `cheip-helper` (B10) is fixed; confirmed on the phone
    with image `r127` without a cable (2026-12-29).
  - Merging Artur's `v0.120.136` (2026-12-28) and `v0.126.145`
    (2026-12-29): keeping every patch consecutive (`0001`-`0150`), the
    extmod `20261228` and `20261229` swaps, the updated packages and
    services, the SCO/BTCVSD Bluetooth audio tools in
    `stage-begonia-support.sh`, and dropping the `begonia-fm-radio`
    dependency for Cheip OS (no Plasma/Kirigami desktop).
  - Camera fix: libcamera packages in the device package and
    `CHEIP_CAMERA_TURN=180` in `shell.env` (not tested on the phone yet).
  - Documentation, progress log and the tests on the phone.
- **[PedrinSEP](https://github.com/PedrinSEP)** - independent port of the
  same phone in [PR #481](https://github.com/cheipstudio-cmyk/cheip-os/pull/481)
  and [PedrinSEP/begonia-pmos-wifi](https://github.com/PedrinSEP/begonia-pmos-wifi):
  zero-blob audio drivers (`mt6785_afe_begonia`, `tfa9874_begonia`,
  `mt6359_begonia`), `bt_mtk_wmt`, IR blaster with `cheip-ir`, FunctionFS MTP
  (`cheip-usb-begonia`), Waydroid/LXC work and the `xiaomi-beryllium`
  template. He closed #481 on 2026-12-30 in favour of this PR so the port
  goes forward as one pull request. His independent work stays in his
  repository and in #481 and is not copied into this folder.
- [Dinolek](https://github.com/Dinolek) and `mt6785-mainline`: upstream
  postmarketOS port and kernel tree.
- [eyesblue/begonia-linux](https://github.com/eyesblue/begonia-linux): another
  begonia port on kernel 7.4.
- Device request: [cheip-os#220](https://github.com/cheipstudio-cmyk/cheip-os/issues/220).
