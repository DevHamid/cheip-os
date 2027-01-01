# Progress log: Cheip OS on Xiaomi Redmi Note 8 Pro (begonia)

Keep this honest. Only things tried on this phone are listed as results.
Everything else is marked pending. Dates are 2026.

## Phone and base state

- Phone: Redmi Note 8 Pro, EEA variant (`begonia_eea`), 6 GB RAM, unit with a
  Tianma panel (the stock DT reports `sys.panel.display=TIANMA`).
- Stock firmware at the start: MIUI 12.5.7.0.RGGEUXM, Android 11, bootloader
  locked.
- Backed up files over ADB before flashing: 3.5 GB, 14,580 files in
  `backup-xiaomi/`. DCIM (49 GB) was copied by hand. I did not flash until
  that copy was confirmed.
- Unlocked the bootloader with Mi Unlock. ADB then reported
  `ro.boot.flash.locked=0` and `verifiedbootstate=orange`.
- Downloaded the MIUI fastboot ROM
  `begonia_eea_global_images_V12.5.7.0.RGGEUXM.tgz` (MD5 checked) and
  extracted `vbmeta.img` and the other images.

## 1. First Linux boot: Nura beta

- Flashed `boot.img` and the Nura beta 0.109.128 rootfs from
  `darkonline/nura-xiaomi-begonia`, plus `vbmeta` with verification disabled.
- `vbmeta` failed over fastboot several times (USB error 22). Recovered with
  `mtkclient` in BROM mode: read `nvram`, `nvdata`, `nvcfg`, `persist`,
  `proinfo`, `protect1`, `protect2`, and wrote `vbmeta` with flags 3.
- The phone booted Nura (Plasma Mobile, kernel 6.16.4). USB network and SSH
  worked on `172.16.42.1`.
- Touch was wrong: ghost contacts and dead areas in the lower and right
  parts of the screen. Captured `/dev/input/event2` over SSH
  (`evcap2` to `evcap5`). The mainline Novatek driver read the frame from
  offset 0 with no retry.

## 2. Back to Android to read the vendor data

- Flashed MIUI 12.5.7.0.RGGEUXM stock again with `flash_all` (never
  `flash_all_lock`).
- Installed Magisk 31.1, patched the boot image, flashed it with `vbmeta`
  flags 3. Root worked over ADB.
- Dumped the stock device tree, dmesg, logcat and HAL list to
  `begonia-dump/android-stock/`. The stock touch node has the Tianma config
  (`fw02`/`mp02`, display-maker 6). The stock IR has a separate node.

## 3. First Cheip OS build

- WSL2 Ubuntu 24.04 worked after a reboot. Installed pmbootstrap (nura fork)
  and ran `pmbootstrap init` with device `xiaomi-begonia` and UI `cheip`.
- Build problems fixed along the way: CRLF in APKBUILDs and patches, test
  signing key permissions, `vpuctl` header inside the extmod tarball, Alpine
  edge Python 3.15 mismatch (used the prebuilt aarch64 `cheip-shell` 0.6.46
  from the release), duplicate `libcamera` in pmaports, and the
  `begonia-support-firmware` dependency in the build copy.
- Version 1 (`begonia-dump/cheip-builds/version1/`): kernel `6.16.4-r109`,
  flashed `userdata`, `boot` and `vbmeta` with flags 3. The phone booted and
  SSH worked, but the image was OpenRC, not systemd. `systemctl` did not
  exist and no graphical session started: black screen with backlight on.
- Touch in version 1 gave no events. The driver probed but no touch events
  arrived without a compositor.

## 4. Version 2: systemd

- Added `pmb:default-systemd pmb:support-systemd` to
  `packaging/postmarketos-ui-cheip/APKBUILD` (this one line is outside the
  device folder and needs its own pull request).
- Version 2 (`.../version2/`) was built with systemd and a rootfs with
  `cheip-shell` and `begonia-support`. Mesa in the image was still the
  mirror build, not the patched fork. No flash log for version 2; the phone
  stayed on version 1 until version 3.

## 5. Version 3 and kernel retry

- Touch patch history:
  - `0129` first version parsed the frame from offset 1. On the phone the
    driver discarded every frame (`slot N unknown state`, out of range).
  - The offset was removed (`offset 0`, retry x3, range check kept). The
    kernel was rebuilt, and version 3 (`.../version3/`, kernel `6.16.4-r109`)
    was flashed with `boot.img`, `xiaomi-begonia.img` and `vbmeta.img`.
- In version 3 the driver delivered touch events across the whole range
  (X up to 1079, Y up to 2166) with no "unknown state" warnings. The screen
  still did not respond on the right side, and later the raw capture showed
  that the Novatek IC itself was reporting ghost contacts.
- `user@10000.service` failed at boot (`pam_systemd: name is not activatable`).
  `cheip-shell` ran as a system service with a hand-made runtime directory.
- Kernel `6.16.4-r111` (`#112`, with `0131` clamp) was flashed later. After
  that the screen stayed grey: `cheip-shell` restarted in a loop because
  `/run/user/10000` did not exist. Creating it as root and restarting
  `cheip-shell` fixed it. The persistent fix is in `pkg/cheip-pre-begonia`
  (`/run/user/<uid>` created as root) plus `pkg/APKBUILD` pkgrel 5.

## 6. Touchscreen root cause found, Tianma test done (capture pending)

- Raw SPI/event captures showed well-formed contacts in up to 7 slots at
  once, with smooth paths and RELEASE+NEW pairs in the same slot. The
  driver parser is not the source of the ghosts.
- Stock data shows this phone has a Tianma panel. The mainline 6.16.4 device
  tree asks only for the CSOT touch firmware
  (`novatek/nt36672a_begonia_csot.bin`). The Tianma firmware exists in
  postmarketOS firmware commit `ea59e1c` and a pmaports MR !8852 splits the
  two panel variants.
- Tested the Tianma firmware on the phone: copied the Tianma `.zst` over the
  CSOT name and rebuilt the initramfs with `mkinitfs` (the touch driver
  probes in the initramfs, so copying the file in `/lib/firmware` alone is
  not enough after a reboot; unbind and bind of `spi2.0` fails with
  `missing irq` on 6.16.4). Backed up the CSOT initramfs and boot image
  first. After the reboot the driver bound again and the touch improved a
  lot. The raw capture of that boot still has to be analysed.
- Prepared the packaged fix, not built or tested yet: patch `0132` asks for
  `novatek/nt36672a_begonia_tianma.bin` in the DTS, and the
  `firmware-xiaomi-begonia` overlay in `sources/packages/` (commit `ea59e1c`,
  as in pmaports MR !8852) installs both blobs and lists both for mkinitfs.
- Rebased `0131` on top of `0129` (the old `0131` failed to apply after
  `0129`; that was the build failure of the `r112` attempt). Kernel `r112`
  has the rebased patch and is pending build.
- 2026-12-28 later: the packaged variant with `0132` (DTS asking for
  `novatek/nt36672a_begonia_tianma.bin`) always left the touch dead on
  flashed images (r115, r116 with `.ko.zst`, kernel r116 with `.ko`). The
  kernel config diff against the working `r111` has nothing touch related,
  and the packaged Tianma blob is identical to the one from the manual test.
  `0132` is reverted: the DTS asks for `novatek/nt36672a_begonia_csot.bin`
  again and the firmware overlay installs the Tianma blob under that CSOT
  filename (the exact manual test that worked). Kernel `6.16.4-r117`.
- 2026-12-28 evening: `r118` (kernel `r117` + firmware `r1`, DTB asks for
  `csot.bin`, initramfs carries only the Tianma blob under that name) still
  left the touch dead on the phone. SSH over USB (`172.16.42.1`) was
  working, so I read `dmesg` on the phone: the driver probes, uploads the
  firmware without errors, IRQ 28 fires, but the parser logs hundreds of
  `slot N out of range` / `slot N unknown state` lines. Disassembling
  `novatek-nvt-ts-core.ko` from `kernel-r111.apk` and from `r117` showed
  the cause: `r111` reads `max_touches*6` bytes and parses from `buf[0]`
  (the SPI helper reads the status byte in its own transfer); the patch
  `0129` in the tree for `r115`-`r117` read `max_touches*6+1` and parsed
  from `buf[1]` (the offset-1 variant the docs warned about). `nvt_ts_irq`
  was the only function that differed. `0129` is fixed to offset 0 (renamed
  `0129-input-touchscreen-novatek-nvt-ts-offset0-range-retry.patch`,
  `novatek-nvt-ts.h` untouched) and `0131` regenerated on top of it; all
  131 patches apply cleanly to the pristine 6.16.4 tarball. Kernel
  `6.16.4-r118`.

## What works on the phone with Cheip OS

- Builds used: Cheip OS 0.6.46 shell, kernel `6.16.4-r109` (version 3) and
  `6.16.4-r111` (`#112`).
- Display and graphics session: the Cheip OS session starts and draws after
  the `/run/user/10000` fix. I saw the session stay up with `cheip-shell`
  active and DRM connected.
- Touch: works very badly with the CSOT firmware (ghost contacts, unreliable
  edges; confirmed on the phone with kernel `#112`). With the Tianma blob in
  the initramfs under the CSOT name (`mkinitfs` test) the touch improved a
  lot and the user called it good. The packaged variant with `0132` never
  worked on flashed images; `r117` packages the manual test (Tianma blob
  under the CSOT filename). The dead touch on flashed images was caused by
  the offset-1 `0129` in the tree for `r115`-`r117`; kernel `r118` restores
  the offset-0 parser. Confirmed on the phone with image `r119` (kernel
  `r118`): the user called the touch great and `touch` is in `works` in
  `device.json`.
- Wi-Fi, Bluetooth and flashlight: confirmed by the user on the phone.
- USB networking and SSH over `172.16.42.1`.
- Internal storage: the rootfs boots from the `userdata` partition.
- Camera: did not work. Fix written 2026-12-28 (Buffy): missing libcamera packages in pkg/APKBUILD and camera turn; needs a new image and a phone test (see the end).
- Everything else is untested on Cheip OS: GPU acceleration, audio, modem,
  SMS, mobile data, calls, sensors, rotation, vibration, buttons, battery,
  charging, suspend, NFC, IR, FM radio, GPS, video decode, fingerprint.

## What is missing / next

- Power off: image `r120` (kernel `6.16.4-r119`, full MT6359 sequence in
  `0134`) is flashed. With the USB cable connected, `/sbin/poweroff` over
  SSH took the phone off Linux and off USB. The unplugged test on `r120`
  failed (user report, 2026-12-28: it still does not turn off). Next: ask
  for a screen photo and the `mt6397-rtc:` dmesg lines (or console) to
  see which step stops; power off stays in `missing`. Analyse the raw
  touch capture of the Tianma boot if needed.
- Run `scripts/first-boot-dump.sh` on the phone and check the units that
  were not verified yet (firmware import, modem chain, audio, battery,
  charging).
- Rebuild the device package with `cheip-pre-begonia` (pkg pkgrel 7) in the image
  (not via a manual fix).
- Fingerprint: missing and not tested.
- Restore to Android 11 stock + Magisk + USB debugging whenever a flash is
  needed for logs, per the rule used during the port.
- The codename was confirmed earlier with `fastboot getvar product`
  (`product: begonia`). `adb shell getprop ro.product.device` could not be
  run again at the end because the phone was not connected.

## Camera fix (2026-12-28, Buffy)

- `pkg/APKBUILD`: `pkgrel` 6; `depends` adds `libcamera libcamera-gstreamer libcamera-ipa`.
  The shell Camera app needs GStreamer `libcamerasrc` (from `libcamera-gstreamer`);
  nothing else in the image pulled libcamera in. The sha512 of `shell.env` is updated.
- `pkg/shell.env`: `CHEIP_CAMERA_TURN=180`. All five sensors have `rotation = <270>`
  in the device tree (counter-clockwise); `camera.rs` reads it as clockwise.
- Not tested on the phone yet: needs a new image with these packages.
  Details in `D:\Documentos\CheipOS\camara-begonia\README.md`; patch in `camera-fix.patch`.

## Performance optimisation (2026-12-28, r335)

- Kernel r115 (was r113/r114, bumped because the build needs zstd in makedepends): CONFIG_DEBUG_INFO_NONE, no ftrace/function tracer, HZ=1000, THP madvise, CONFIG_LRU_GEN + CONFIG_LRU_GEN_ENABLED, CONFIG_ZRAM=y (zstd), CONFIG_MODULE_COMPRESS_ZSTD.
- cheip-shell.service no longer waits on NetworkManager/ModemManager/bluetooth (now Wants=); deviceinfo_initfs_compression=zstd; cheip-pre-begonia sets vm.swappiness=100, vm.page-cluster=0, vm.vfs_cache_pressure=50, THP madvise (best-effort).
- Prepared, not built/tested on phone. device.json unchanged.

## Power off: MT6359 full sequence (2026-12-28, kernel r119, image r120)

- History: `0022`/`0133` only cleared PWRHOLD; image `r119` (kernel r118)
  still left the phone on the console (that test had the USB cable
  connected). The first `0134` draft (kernel r119 APKBUILD, never built)
  only unlocked the TMA with the MT6358 key `0x9ca7` and cleared
  `SDN_DLY_ENB`.
- Rewritten `0134` (full vendor sequence from LineageOS mt6785
  `mt_power_off` -> `rtc_bbpu_power_down` -> `hal_rtc_bbpu_pwdn`,
  addresses from `upmu_6785.h`): EOSC32 clock on and DCXO 32K manual off;
  32K export off if no RTC GPIO user; alarm cleared (IRQ_EN, PDN2, read
  IRQ_STA); `BBPU` `0x588` = KEY|CLR|PWREN, `AL_MASK` `0x590` = DOW,
  trigger and wait for CLR; TMA `0x9ca6` (MT6359P) at `0x3a8`,
  `SDN_DLY_ENB` (bit 8 of `PSEQ_ELR1` `0xa56`) cleared, TMA locked;
  `BBPU` |= KEY|RELOAD; trigger; PWRHOLD (`0xa08` bit 0) cleared. A
  `SYS_OFF_MODE_POWER_OFF_PREPARE` handler reads the charger (`CHR_CON0`
  `0xa88` bit 0). After PWRHOLD: like `mt_power_off()`, with a charger it
  resets through TOPRGU (vendor `wdt_arch_reset(0)`, `arch_reset(0,
  "charger")`: `watchdog@10007000`, bypass-power-key bit of NONRST_REG2
  cleared, pwrap disabled, SWRST); without a charger it waits up to 1.1 s
  and resets anyway; if still alive, waits 5 s and returns `NOTIFY_STOP`.
  Progress messages are `pr_emerg` because the cmdline has `quiet`.
- Validation and build: 132 patches apply cleanly to the pristine 6.16.4
  tarball (0 failures, result identical to the edited tree); APKBUILD
  sha512 updated; kernel `6.16.4-r119` built (19:48) and contains the new
  `rtc-mt6397.ko`; `pmbootstrap install` (19:49) produced image `r120`:
  `boot-r120.img` and `xiaomi-begonia-r120.img` in the workspace root,
  `pmos_root_uuid=bbf66c31-52d3-43e2-bd54-6eb824f20649`,
  `pmos_boot_uuid=189a147d-0898-4037-a36e-dbc622ec25ac`.
- Flashed pair r120 in fastboot (serial v8ivduha55lvx8cq, product begonia):
  userdata 11/11 sparse OK (96.8 s), boot OK, reboot OK at 19:55:33.
  Phone booted `6.16.4 #120-postmarketos-mediatek-mt6785`; dmesg:
  `mt6397-rtc mt6359-rtc: MT6359 power-off handler registered (toprgu ok,
  pwrap ok)`.
- Phone test with the USB cable connected: `echo 123456 | sudo -S
  /sbin/poweroff` over SSH printed `Call to PowerOff failed: The name is
  not activatable` (there is no systemd-logind on the image; `/sbin/reboot
  -> systemctl` still falls back to the direct syscall, as it did for
  `reboot bootloader`, which put the phone in fastboot), then SSH port 22
  closed, `fastboot devices` stayed empty and the phone's USB device
  disappeared from Windows PnP and did not come back after 1-2 minutes.
  So with a charger the phone now leaves Linux instead of staying on the
  fbcon (LK charger mode from the TOPRGU "charger" reset, or power cut).
  Visual state of the screen with the cable was not seen. The unplugged
  test on `r120` failed (user report, 2026-12-28: the phone still does
  not turn off); `poweroff` stays in `missing` in `device.json`.

## Merge of Artur's v0.120.136 and renumbering (2026-12-28)

- Compared `darkonline/nura-xiaomi-begonia` tag `v0.120.136` (main `c0beb687`)
  with our tree (base: his beta 0.109.128). His `sources/` is identical to
  0.109.128 except: kernel patches `0129`-`0136`, extmod `20261228`, libcamera
  `r66` (new yaml tuning for ov8856/gc2375/gc5035/s5k3t1, tap-to-focus, GPU
  debayer NR/sharpening), SCO/BTCVSD tools in `begonia-wifi` (`sco_bridge.c/h`,
  `cvsd.c/h`, `bt_bridge.c`, `fmapp/begonia-fm-radio`), `begonia-config`
  (`deploy.sh` builds with `-pthread -lm`, PipeWire switch-on-connect
  blocklist for the FM source, udev `wwan0at[2-5]` ignore), `begonia-gps/logdw.py`,
  `begonia-fp` patch header, and changes to mesa/iio-sensor-proxy/discover/
  plasma/cosmic-ext-camera that are his Nura/Plasma work or header only (not
  taken).
- Took: his patches `0129`-`0136` copied verbatim; our touch patches
  `0129` and `0131` renamed to `0137` and `0138`, our power-off patches `0133`
  and `0134` renamed to `0139` and `0140` (his `0129`, `0131`, `0133`, `0134`
  are different patches). 140 patches `0001`-`0140` consecutive. Config: ours
  (HZ=1000, THP madvise, LRU_GEN, ZRAM=y, no debug info) plus only his two
  new options `CONFIG_MT6359_LBAT_THROTTLE=y` and `CONFIG_SND_SOC_MTK_BTCVSD=m`.
  Kernel APKBUILD now `pkgrel=121` on his APKBUILD base with our pin (commit
  `203a993f...`, URL by commit, `zstd` in makedepends), extmod `20261228`
  (`begonia-extmod-20261226.tar.xz` removed) and all sha512sums regenerated.
  Userland reference files and `sources/packages/libcamera` updated from his
  tree; `scripts/stage-begonia-support.sh` builds `bt_bridge` with
  `sco_bridge.c`/`cvsd.c` and `-pthread -lm` (as his `deploy.sh` does) and
  stages `begonia-fm-radio` (app, desktop, icon) as his deploy does.
  `build.sh` comment says 140 patches and mentions v0.120.136 as merged.
- Validation: all 140 patches apply cleanly in order to a pristine 6.16.4
  tarball (`203a993f...`); sha512sums of the kernel APKBUILD (140 patches +
  config + extmod + tarball), device APKBUILD, pkg and libcamera match the
  files; `tools/device_check.py devices/xiaomi-begonia` ok; `bash -n build.sh`
  and `sh -n scripts/stage-begonia-support.sh` ok. Not built or flashed yet:
  kernel `r121` / image `r121`. Not verified here: remote tarballs of the
  APKBUILD sources (downloaded at build time).
- Docs: README, `kernel/README.md`, `device.json` notes and this file updated
  with the new numbering (old numbers kept in parentheses as history: image
  `r120` on the phone was built with the old numbers). `works` and `missing`
  in `device.json` unchanged: nothing new was tested on Cheip OS.
- Published on `vicentolabs/cheip-os` branch `port/redmi-note-8-pro` and
  PR #478 updated (credits: Artur `0001`-`0136` + base, vicentolabs
  `0137`-`0140` + Cheip OS integration + this merge); commented on
  cheip-os#220; opened a PR to `darkonline/nura-xiaomi-begonia` with our four
  patches renumbered `0137`-`0140` (touch tested on a Tianma unit, power-off
  with cable works, without cable still fails and is RFC/WIP).

- Phone photos of the failed unplugged `poweroff` on `r120` (2026-12-28,
  20:36): the screen shows `[bm_update_status] uisoc:100 100 soc:90 ubat:4270
  ibat:... car:83/84` lines every 10 s and the kernel timestamps keep going
  up (seen up to 2275 s), so the kernel is alive: no PMIC cut and no TOPRGU
  reset happened. Next: read the dmesg lines of `mt6397-rtc` from that boot
  to see which step of `0140` is skipped without a charger.

## Power off in the prepare handler, r121 and r122 (2026-12-29)

- Kernel `r121` (merge of Artur's `v0.120.136`, 140 patches, extmod
  `20261228`) flashed on the phone and SSH working. First `poweroff` tests:
  - With the USB cable connected: the phone leaves Linux and USB (as on
    `r120`).
  - Without a cable: the kernel stayed alive on the console. The
    `console-ramoops` archived on the phone (`/var/lib/pstore-archive`)
    showed the cause: the atomic `SYS_OFF_MODE_POWER_OFF` handler ran inside
    an RCU read-side critical section and called regmap -> `pwrap_read16()` ->
    `usleep_range_state()` -> `schedule()` ("Voluntary context switch within
    RCU read-side critical section!"), so `RTC_BBPU 0x3 stuck, mask 0x2`, the
    PWRHOLD write never reached the PMIC (`PMIC interface CRC error`), the
    kernel hung and the watchdog only reset after 31 s.
- Fix (`0150`, then numbered `0141`; kernel `r122`, image `r122`): the
  whole EOSC/F32KOB/alarm/RTC_BBPU/SDN_DLY/PWRHOLD sequence runs in the
  `SYS_OFF_MODE_POWER_OFF_PREPARE` handler (process context, sleeping
  allowed) with the sleeping `regmap_read_poll_timeout()`; the atomic
  handler only logs: with a charger it waits 100 ms and resets through
  TOPRGU to charger mode; without one it returns `NOTIFY_STOP` without a
  TOPRGU reset (no charger-mode loop).
- Built `r122`, `pmbootstrap install`, `check-rootfs.sh --strict-firmware`
  and flashed the boot+userdata pair; kernel `#123-postmarketos-mediatek-mt6785`,
  SSH on `user@172.16.42.1`.
- `poweroff` on `r122`:
  - With the cable: the phone leaves Linux and USB.
  - Without a cable: the PMIC cuts power. The console ends right after
    `PWRHOLD write ret=0, PPCCTL0=0x0 RTC_BBPU=0x3` (earlier lines in that
    log: `sdn_ret=0 PSEQ_ELR1=0x3400 PPCCTL0=0x1 RTC_BBPU=0x3`,
    `dropping PWRHOLD`); the "still powered 1.1 s" wait, "power-off
    handler" and "Power down" lines never arrive. There are also
    `rejecting I/O to offline device` errors from the PMIC regmap as it
    goes.
  - But the next boot without a cable, as reported by the user, stays at the
    Redmi logo and turns off again in a loop ("se queda en redmi, y se apaga
    asi en bucle"). The phone ended in fastboot; with a cable and
    `fastboot reboot` it boots Linux `r122` again with
    `androidboot.bootreason=PMIC_cold_reboot` and an empty wakealarm.
  - The `cheip-a23` watchdog script lives in tmpfs and does not persist.
- PMIC registers read live on `r122` with a cable through
  `/sys/kernel/debug/regmap/1000d000.pwrap/registers` (format `0588: 0001`):
  `RTC_BBPU` (0x0588) = 0x0001, `PSEQ_ELR1` (0x0a56) = 0x3400 (bit 8
  `SDN_DLY_ENB` = 0), `PPCCTL0` (0x0a08) = 0x0001 (PWRHOLD = 1), `CHR_CON0`
  (0x0a88) = 0x0001, `RTC_AL_*` 0x0590 = 0x0010, 0x05b6 = 0x0201, 0x05c4 =
  0x0486, 0x0790 = 0xa00e, 0x0518 = 0. Mainline does not write PWRHOLD or
  PPCCTL0 (only the power-off patch does), so PWRHOLD = 1 at boot comes from
  the bootloader.
- Open theories for the loop at the logo: (a) PWRHOLD is not asserted on a
  cold boot and the PMIC cuts power at the logo; (b) something before the
  kernel (LK / bootreason); (c) `console-ramoops` survives the cut, so a
  failed boot that reaches the kernel leaves a trace in
  `/var/lib/pstore-archive`. Pending experiment: arm `cheip-a23` (wait for
  `online=0`, sleep 2, sync, `/sbin/poweroff -f`), recover with Vol Down +
  Power to fastboot, cable and `fastboot reboot`, then read
  `/var/lib/pstore-archive`. Questions to the user about the loop (does it
  turn off by itself or when a key is pressed, how long it stays at the logo,
  does it reach the charge screen, does it power on by itself) are still to
  be asked. `poweroff` stays in `missing` in `device.json`.

## Review of PedrinSEP's PR #481 and merge of Artur's v0.126.145 (2026-12-29)

- Reviewed `PedrinSEP` PR #481 to `vicentolabs/cheip-os` (OPEN, not draft,
  2026-12-28T08:39Z, branch `PedrinSEP:feat/xiaomi-begonia`, 3 commits
  `8e17dc7c`, `3d590c55`, `1a9e2c5f`, 21 files, +1544/-0, only
  `devices/xiaomi-begonia/`: README, build.sh, deploy.sh, device.json,
  install.json and 16 files in `files/`; no kernel, no pmOS device package,
  no firmware, no `device-xiaomi-begonia/`). Declared license is
  GPL-3.0-or-later (Cheip repo code is MIT). Method is different:
  `install.json` `method: ssh-rootfs`; `build.sh`/`deploy.sh` build
  `cheip-shell` and copy by SSH into an existing pmOS install made with
  `PedrinSEP/begonia-pmos-wifi` (its drivers/DT: patches 0019/0020/0022).
  It announces "Verified live" (60 FPS, 117.8 MB, Waydroid Android 13 in
  21 s, audio 4/4, IR, battery, LVTS). Own contributions: `cheip-ir`
  (398 L), `cheip-usb-begonia` (348 L), `ir-codes.json`,
  `cheip-helper-begonia` (370 L; OTA newest `response[0]`, lxc 7.0 patches
  `nodev,create=dir,optional` in mnt_extra/tmp/var/run,
  `multi_windows=false`), `52_waydroid.nft`, `50-cheip-network.rules`,
  `50-cheip-sensors.rules`, `90-cheip-begonia.rules`;
  `cheip-pre-begonia`/`cheip-session-begonia`/`cheip-shell.service`/portal
  units reuse the public template `devices/xiaomi-beryllium/files/*` with
  their own changes (begonia-mic-init/begonia-jackd,
  `ExecStart=/usr/libexec/cheip/cheip-session`, `user@10000.service`); no
  proof of literal copy from #478 was found, and the README of
  `begonia-pmos-wifi` says "0 lines of #478". Credits in #481: only
  cheipstudio-cmyk/cheip-os and `sabbirbbs` (beryllium), without Artur or
  vicentolabs; his repo `begonia-pmos-wifi` (created 2026-12-27T18:14Z,
  only author PedrinSEP) does credit Artur now in its README ("nura-port/"
  patches for deep sleep, cameras/libcamera, fpcd/libfprint FPC1511, fuel
  gauge) and mentions vicentolabs/#478. Its `device.json` declares
  maintainer PedrinSEP, `works` display/touch/gpu/wifi/bluetooth/audio/mic/
  headset/charging/battery/thermal/ir/usb and `missing` camera/fingerprint/
  modem/calls/sms/suspend; `install: emmc`. vicentolabs' review comment on
  #481 was posted (2026-12-28T22:55:54Z); no reviews or more comments yet.
- Artur `darkonline/nura-xiaomi-begonia` tag `v0.126.145` (HEAD
  `fd0c19ca`, 2026-12-29T17:10Z, base `v0.120.136`): kernel APKBUILD
  `pkgrel=126`, `_extmod="begonia-extmod-20261229"`, `_tag="$pkgver-r0"`,
  tarball `linux-6.16.4-r0.tar.gz` (sha512 `d65e1b9f...`), 145 patches. New
  patches `0137`-`0145` (touch firmware by panel, DTS both firmwares +
  `mediatek,lcm-names`, Tianma panel init, UI SOC at charge rate, S5KGW1
  9280x6944, CAMSV x2, AK09918, tcpm USB PD). `firmware-xiaomi-begonia`
  installs both blobs (`nt36672a_begonia_csot.bin.zst` and
  `nt36672a_begonia_tianma.bin.zst`), `10-touch-firmware.files` lists both.
  New/updated packages: `begonia-fm-radio` (Kirigami app), `cosmic-ext-camera`,
  `iio-sensor-proxy` r54, `firmware-xiaomi-begonia`, `plasma-mobile` r51,
  `mesa`, `discover`, `begonia-wifi/fmapp` (old binary removed, now
  CMake/qml/src), `begonia-config/deploy.sh` (+npu/portrait only when not
  staging), `begonia-support` APKBUILD adds `begonia-fm-radio`;
  `sources/README.md` documents using it as a base; new
  `sources/begonia-camera` and `sources/begonia-vpu/npu`. `0016`, `0022`,
  `0024` are identical to `v0.120.136`. His kernel config differs from ours
  only in our performance options (HZ=1000, LRU_GEN, ZRAM=y, THP madvise,
  no DEBUG_INFO/FTRACE against HZ_250/ZRAM=m/etc.), all other active options
  are the same.
- Applied in the port tree:
  - `kernel/0001-0145` replaced with his `v0.126.145` set; our five
    patches renumbered to `0146`-`0150` (touch retry `0146`, clamp `0147`,
    power-off `0148`-`0150`); kept the touch patches on purpose: they
    apply cleanly on top of his `0137` and are tested improvements.
  - Extmod `begonia-extmod-20261229.tar.xz` (sha512 `aad090f0...`) in
    `pmaports/linux-postmarketos-mediatek-mt6785/`, `20261228` removed.
  - Kernel APKBUILD = his base with `pkgrel=127`, `0146`-`0150` in
    `source`, all sha512sums regenerated (150 patches + config + extmod +
    tarball). `build.sh`: `KERNEL_TAG=6.16.4-r0`, `KERNEL_TARBALL`,
    `KERNEL_SHA512`, 150 patches, comments updated.
  - Config stays ours, unchanged.
  - `sources/` replaced with his `v0.126.145` `sources/` (`begonia-audio`,
    `begonia-camera`, `begonia-config`, `begonia-fp`, `begonia-gps`,
    `begonia-modem`, `begonia-support`, `begonia-vcodec`, `begonia-vpu`,
    `begonia-wifi`, `packages`, `README.md`); kept
    `sources/begonia-audio/tests/ucm-check.sh`; removed
    `README-darkonline.md`.
  - `sources/packages/firmware-xiaomi-begonia/APKBUILD` `pkgrel 0 -> 2` (with
    a comment) so it supersedes the old local `r1` that installed the Tianma
    blob under the CSOT name; the old `r0`/`r1` apks and the old
    `begonia-support` apk were removed from the package cache.
  - `scripts/stage-begonia-support.sh`: dropped the three `put ... fmapp/...`
    lines (the package installs the app now). `scripts/check-rootfs.sh`:
    checks both blobs (CSOT and Tianma).
  - `build.sh`: in the support staging step it deletes the
    `begonia-fm-radio` dependency from the staged `begonia-support`
    APKBUILD; Cheip OS has no Plasma/Kirigami desktop, so `begonia-fm-radio`
    is not built; `fm_tool` and the `fm-radio` CLI stay.
  - README, `device.json` notes, `kernel/README.md` and this file updated
    (numbering `0001`-`0150`, base `v0.126.145`, tag tarball, no overlay,
    both blobs). `works` and `missing` in `device.json` unchanged: nothing
    new tested on the phone yet.
- Validation before the build: all 150 patches apply in order to the pristine
  `linux-6.16.4-r0` tarball (applied 150, failed 0; `nvt_ts_firmware_for_panel`
  and `POWER_OFF_PREPARE` present, retry and clamp present); sha512sums of
  the kernel APKBUILD 152/152 ok (tarball checked separately against
  `d65e1b...`); `sh -n`/`bash -n` of `build.sh`, stage and check-rootfs ok;
  `tools/device_check.py devices/xiaomi-begonia` ok.
- Build of kernel `r127` (image `r127`), 2026-12-29 20:23: OK
  (`firmware-xiaomi-begonia` `r2`, `iio-sensor-proxy` `r54`, kernel `r127`).
  `begonia-support` had to be rebuilt: after removing the old apks from the
  package cache, `pmbootstrap build begonia-support` stopped with
  `cyclical build dependency: can't build begonia-support, no binary package
  for begonia-support` (its `depends` pins its own subpackage
  `begonia-support-firmware=$pkgver-r$pkgrel`). Workaround: build once from
  the staged APKBUILD with that one line removed, restore the APKBUILD and
  build again; the final `begonia-support-0.109.128-r0.apk` has
  `depend = begonia-support-firmware=0.109.128-r0` and no
  `begonia-fm-radio`.
- `pmbootstrap -y install --password 123456 --add cheip-device-xiaomi-begonia`
  (20:26) OK; rootfs check `scripts/check-rootfs.sh --strict-firmware`:
  PASS=107 FAIL=0 WARN=0, both touch blobs present
  (`nt36672a_begonia_csot.bin.zst` and `nt36672a_begonia_tianma.bin.zst`,
  `10-touch-firmware.files` lists both). Installed: kernel `6.16.4-r127`,
  `device-xiaomi-begonia` `6-r4`, `cheip-device-xiaomi-begonia` `0.1.0-r10`,
  `begonia-support` `0.109.128-r0`, `firmware-xiaomi-begonia` `20260617-r2`,
  `libcamera` `r66`, `iio-sensor-proxy` `r54`, `modemmanager` `r50`; mesa
  came from the binary repo as `26.3.3-r1` (newer than the local `r54`
  build, as the install warning says).
- Copied `boot-r127.img` and `xiaomi-begonia-r127.img` to the workspace root
  and flashed the pair in fastboot (serial v8ivduha55lvx8cq): boot OK,
  userdata 15/15 sparse OK (113 s), reboot OK.
- Phone booted `6.16.4 #128-postmarketos-mediatek-mt6785` (r127); SSH on
  `user@172.16.42.1`; `cheip-shell` and `graphical.target` active,
  `card0-DSI-1` connected. `cmdline` has `LCM_name=NONE` and
  `androidboot.bootreason=PMIC_cold_reboot`; `/proc/device-tree/chosen/atag,videolfb`
  carries `tianma_fhd_nt36672a_dsi_vdo_lcm_drv`. The driver
  `novatek-nvt-ts-spi` is bound to `spi2.0` and input2 is `spi2.0`. Touch
  on r127 is not confirmed by the user yet.
- pstore: on the first r127 boot `/var/lib/pstore-archive/20861224-211544`
  (phone RTC reads 2086-12-24) held the console of the boot before flashing;
  it ends with `systemd-shutdown` and `reboot: Restarting system` at 370 s
  (no power-off lines, nothing about the loop). `/sys/fs/pstore` was empty
  after archiving. To reproduce the unplugged power off on r127 the script
  `/tmp/arm23b.sh` was left running on the phone (waits for
  `mt6360-chg.1.auto/online` = 0, sleeps 2 s, `sync`, `/sbin/poweroff -f`);
  user test pending.

## Power off confirmed on r127 and menu workaround (2026-12-29)

- Tested unplugged power off on r127 (kernel `6.16.4-r127`, image r127)
  with a watchdog script on the phone (`/tmp/arm24.sh`, log to
  `/var/log/pw-watchdog.log` and `/dev/kmsg`): it waits for
  `mt6360-chg.1.auto/online` = 0, sleeps 2 s, `sync`, then runs
  `/sbin/poweroff -f`. Three runs (phone clock 2086-12-24):
  - 21:33:14 unplug, cut around 21:33:18. `console-ramoops-0` (archived
    as `/var/lib/pstore-archive/20861224-213335`) shows the MT6359
    sequence (RTC_BBPU 0x3, sdn_ret=0, `dropping PWRHOLD`,
    `PWRHOLD write ret=0, PPCCTL0=0x0 RTC_BBPU=0x3`) and nothing after;
    the still-powered message did not print, so the PMIC cut power.
  - 21:42:56 unplug, cut around 21:43:00; no pstore dump survived that
    cold boot.
  - 21:54:49 unplug; `/var/log/pw-watchdog.log` ends at
    `21:54:51 lanzando /sbin/poweroff -f` and nothing was written after
    it, so the cut came right there.
- The following cold boots all had `androidboot.bootreason=PowerKey`
  (the user pressed Power). `Startup finished` was 5.2-5.7 s kernel +
  36.1-36.3 s userspace = 41-42 s, and they reached the Cheip session
  with no loop at the Redmi logo; the loop seen on r122 (user report) did
  not reproduce on r127. The phone RTC is behind after power off (it
  reads 2086-12-24 and the journal clock is off at the start of each
  boot).
- Menu Power off (Cheip OS shell): the kernel is not the problem there.
  `cheip-helper` (part of Cheip OS, B10, reported to Buffy) runs
  `setsid sh -c "... killall5 -15; sleep 1; killall5 -9; sync; umount -a -r;
  mount -o remount,ro /; sync; $how -f"` from the `cheip-shell.service`
  cgroup, which by default has `KillMode=control-group`. When
  `cheip-shell` died in the `killall5`, systemd stopped the unit and
  killed the rest of the cgroup, worker included, before `umount` /
  `remount ro` / `poweroff -f`; the phone stayed on a console with the
  shell dead. Evidence: `journalctl -b -1` of the 21:16:27 attempt
  (`cheip-helper power off`, journald SIGTERM from killall5 PID 34725,
  `cheip-shell.service: Deactivated successfully` 1 s later, no shutdown
  lines), a root repro outside the cgroup (`/tmp/cheip_apagado_test.sh`:
  the setsid worker survives `killall5`, `umount -a -r` rc 32,
  `mount -o remount,ro /` rc 0), and `systemd-run --unit=killtest` with
  `systemctl kill`: the `setsid sleep 300` died; with
  `--property=KillMode=process` it survived.
- Workaround on the phone: drop-in
  `/etc/systemd/system/cheip-shell.service.d/10-killmode.conf` with
  `[Service] KillMode=process` and `daemon-reload`. The cgroup of
  `cheip-shell.service` holds only `cheip-shell`, the session
  `dbus-daemon` and `xdg-permission-store` (the compositor is
  outside), so the risk is low. The user tried the menu Power off without
  a cable and confirmed it works ("si, ya va"). Afterwards the phone was
  off or unplugged and SSH did not answer, so the journal of that attempt
  was not read. The real fix belongs in `cheip-helper` (start the worker
  in its own transient unit, or use `systemctl --no-block poweroff -f` /
  `busybox poweroff -f` instead of killall5); remove the workaround then.
- Repo (device package `pkgrel` 12): `pkg/cheip-shell.service` sets
  `KillMode=process` with a comment pointing to B10, `pkg/APKBUILD` has
  the new sha512, and `device.json`, `README.md` and
  `kernel/README.md` describe the r127 result. Touch on r127 was confirmed
  by the user on 2026-12-29 (see the next section). Not tested yet: the
  charger reset to charger mode on r127 (`TOPRGU` reset "charger" 100 ms after PWRHOLD
  when the cable is connected). After `poweroff -f` the rootfs stays
  read-write and the next boot logs `Found left-over process ...
  cheip-pre-begon`; `echo 123456 | sudo -S busybox reboot -f` recovers
  a stuck console.

## Touch confirmed on r127 (2026-12-29)

- The user confirmed the touchscreen works on r127 (kernel
  `6.16.4-r127`, image r127, v0.126.145 base) on the Tianma unit. In
  this image `novatek-nvt-ts-spi` is bound to `spi2.0` (input2),
  Artur's `0137`-`0139` pick the Tianma firmware using
  `/chosen/atag,videolfb` (`tianma_fhd_nt36672a_dsi_vdo_lcm_drv`), and
  my `0146`/`0147` (offset-0 parser retry and edge clamp) are applied on
  top. No change in `works` (7) or `missing` (23): touch was already in
  `works`, confirmed on r118/r119 and now also on r127.

## Owner's review fixes: no archives, no passwordless sudo (2026-12-30)

- Fixed the two things the owner asked for in #478 (comment on 2026-12-30):
  - Removed both archives from the folder: the kernel extmod tarball
    (`begonia-extmod-20261229.tar.xz`, 3.9 MB) and the FM radio app tarball
    (`begonia-fm-radio-1.0.0.tar.gz`). Their APKBUILDs now fetch them from
    Artur's repo pinned at tag `v0.126.145` (commit
    `fd0c19caad0591fd4d8d2be1d78dfb3d99cac0c1`); the sha512 in both
    APKBUILDs is unchanged and was checked against the downloaded files.
  - Removed `sources/begonia-config/rootfs/etc/sudoers.d/90-user-nopasswd`
    (the entry that let the user run anything with `sudo` without a
    password) and its cleanup lines in `deploy.sh`/`stage-begonia-support.sh`.
    The scoped `92-begonia-nfc` entry (`NOPASSWD` only for
    `/usr/bin/nfc-poll`) stays.
- Checks: `tools/device_check.py devices/xiaomi-begonia` ok, `bash -n build.sh`
  ok, `sh -n` on `stage-begonia-support.sh` and `sources/begonia-config/deploy.sh`
  ok, kernel APKBUILD sha512sums match (150 patches + config + extmod, the
  downloaded extmod sha512 matches), the fm-radio APKBUILD sha512 matches
  the downloaded tarball, and no `90-user-nopasswd` file remains in the folder.

## Agreement on one PR for the phone (2026-12-30)

- PedrinSEP closed PR #481 on 2026-12-30 ("everything can be merged to
  #478"). #478 is the single port PR: Artur (darkonline) as maintainer and
  author of the base port, vicentolabs as co-maintainer, and PedrinSEP
  credited in README.md, device.json and the PR body for his independent
  port (#481 and PedrinSEP/begonia-pmos-wifi). None of his code is copied
  into this folder.
