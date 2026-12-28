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

## 6. Touchscreen root cause found (test still pending)

- Raw SPI/event captures showed well-formed contacts in up to 7 slots at
  once, with smooth paths and RELEASE+NEW pairs in the same slot. The
  driver parser is not the source of the ghosts.
- Stock data shows this phone has a Tianma panel. The mainline 6.16.4 device
  tree asks only for the CSOT touch firmware
  (`novatek/nt36672a_begonia_csot.bin`). The Tianma firmware exists in
  postmarketOS firmware commit `ea59e1c` and a pmaports MR !8852 splits the
  two panel variants.
- Prepared the Tianma firmware in `begonia-dump/miui/tianma-fw-test/`.
  The quick test on the phone (copy the Tianma `.zst` over the CSOT name,
  unbind and bind `spi2.0`, restart `cheip-shell`) was not done yet when
  this log was written.
- If the firmware does not fix it, the next checks are the EMI test without
  the USB cable, a lower SPI clock, or the stock init commands.

## What works on the phone with Cheip OS

- Builds used: Cheip OS 0.6.46 shell, kernel `6.16.4-r109` (version 3) and
  `6.16.4-r111` (`#112`).
- Display and graphics session: the Cheip OS session starts and draws after
  the `/run/user/10000` fix. I saw the session stay up with `cheip-shell`
  active and DRM connected.
- Touch: works very badly (ghost contacts, unreliable edges). Confirmed by
  the user on the phone with kernel `#112`. The Tianma firmware test is still
  pending.
- Wi-Fi, Bluetooth and flashlight: confirmed by the user on the phone.
- USB networking and SSH over `172.16.42.1`.
- Internal storage: the rootfs boots from the `userdata` partition.
- Camera: does not work.
- Everything else is untested on Cheip OS: GPU acceleration, audio, modem,
  SMS, mobile data, calls, sensors, rotation, vibration, buttons, battery,
  charging, suspend, NFC, IR, FM radio, GPS, video decode, fingerprint.

## What is missing / next

- Test the Tianma touch firmware on the phone and check if the ghost
  contacts and edges improve.
- Run `scripts/first-boot-dump.sh` on the phone and check the units that
  were not verified yet (firmware import, modem chain, audio, battery,
  charging).
- Rebuild the device package with `cheip-pre-begonia` pkgrel 5 in the image
  (not via a manual fix).
- Fingerprint: missing and not tested.
- Restore to Android 11 stock + Magisk + USB debugging whenever a flash is
  needed for logs, per the rule used during the port.
- The codename was confirmed earlier with `fastboot getvar product`
  (`product: begonia`). `adb shell getprop ro.product.device` could not be
  run again at the end because the phone was not connected.
