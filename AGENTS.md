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

## Disk before long work

If any filesystem is at 95%+, clear cache/temp/scratch or last-build leftovers first.
Never delete a working project tree.

## Documentation (every run)

Update both files with real evidence (run ids, dmesg lines, hashes):
- `devices/xiaomi-wayne/PROGRESS.md` - technical log, one dated entry per real step.
- `devices/xiaomi-wayne/CHANGELOG.md` - plain-language progress for the phone owner.
Commit and push each verified step; do not leave only a summary in chat.
