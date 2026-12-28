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
