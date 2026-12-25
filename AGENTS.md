# AGENTS.md - rules for every agent and worker on this repo

## Phone access (hard rules, owner-mandated)

- **Target is pinned by identity, never by convenience.** The cheip-os phone is serial
  `884402d`, product `wayne`. Before ANY adb/fastboot write, prove both:
  `fastboot getvar product` -> `wayne` / `adb shell getprop ro.product.device` -> `wayne`.
  If the device is not listed as that id, STOP - never blind `fastboot reboot` or
  `fastboot flash` on whatever answers.
- **SSH goes through the owner's PC hop** (`100.86.22.114`, user `devhamid`) to
  `cheip@172.16.42.1`. Never `root@192.168.1.1` (that is the owner's ImmortalWrt unit)
  and never `picocom /dev/ttyACM*` (another device's console). On login confirm
  `uname -r` is a 7.x mainline build; otherwise abort and find the right device.
- **Prefer adb-in-recovery for writes** (the serial is visible in `adb devices`) over
  fastboot.
- **Device not detected -> pause and report.** Do not improvise a different transport.
- `userdata` is never written. `system` (p61) holds the rootfs image; `boot` is p58.
- Use `wayne-connect.sh` (in the `wayne-live-debug` skill) - it enforces all of the above.
- **Two Waynes can be attached to the PC at once.** Match them by gadget, not by name:
  cheip-os is the `cdc_ncm` gadget on `172.16.42.x`; the ImmortalWrt unit is the
  `cdc_ether` gadget on `192.168.1.x`. `ip route get 172.16.42.1` names the interface.

## Moving files and downloads

- **Download big things on the PC, never across the tailnet.** ROMs, CI artifacts and
  toolchains come from the internet: fetch them with the PC's own connection, then
  carry them to the phone over the USB gadget. A tailnet download can be DERP-relayed
  (painfully slow) and counts against the dev box's egress.
- Phone `/tmp` is tmpfs: stage and use a file in the same session. Compress multi-MB
  payloads and verify size AND md5 on both ends before using them.

## Disk before long work

If any filesystem is at 95%+, clear cache/temp/scratch or last-build leftovers first.
Never delete a working project tree.

## Documentation (every run)

Update both files with real evidence (run ids, dmesg lines, hashes):
- `devices/xiaomi-wayne/PROGRESS.md` - technical log, one dated entry per real step.
- `devices/xiaomi-wayne/CHANGELOG.md` - plain-language progress for the phone owner.
Commit and push each verified step; do not leave only a summary in chat.

## Waydroid sandboxed Play (GmsCompat)

- The layer is framework code: it can only come from a built Waydroid image,
  never from a flashable zip. The Play payload (GMS/Store/GSF/config APK) is what
  `tools/waydroid/` installs.
- Waydroid target line: `dev/lineage-23.2` (Android 16). GrapheneOS source is
  A17 only, so this is a one-release backport; reference port and tools live in
  `ci/waydroid-gmscompat/` (README there).
- The cheap experiment is the patch gate, not a build: run
  `ci/waydroid-gmscompat/patch-gate.sh` (or the `waydroid-gmscompat-gate.yml`
  workflow) and read the per-repo clean/conflict report. Free runners can do
  that; the full build needs a self-hosted runner (~300 GB, hours).
- Never claim sandboxed Play works from an APK injection alone; check the image
  with `verify-image.py` (framework hooks, GmsCompat app, config, Google not
  privileged, API >= 31).
