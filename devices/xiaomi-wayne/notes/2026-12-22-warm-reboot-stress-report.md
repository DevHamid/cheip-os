# Warm-reboot stress report — xiaomi-wayne initramfs wedge

Card: `t_594206d4` — "Stress-test warm reboots and prove the wedge is fixed or bounded"
Profile: `dbg-kernel`; device: xiaomi-wayne (Xiaomi Mi 6X), serial `884402d`, PC hop `100.86.22.114` -> `cheip@172.16.42.1`.
Date: 2026-12-25 (UTC).

## 1. Status

**Post-patch warm-reboot set: not executed.** The bounded-probe patch (PR #55, `bd87777`, merged on `origin/main`) is **not** in the running image, and no exclusive reboot window + p58 write authorization is available while sibling cards are live on this handset. This report documents the verified baseline, the pre-patch state of the running image, the harness, and the exact unblock steps.

## 2. Device and running image

| item | value |
|---|---|
| kernel | `7.2.15-sdm660 #3-xiaomi-wayne`, built `Thu Dec 24 22:59:32 UTC 2026` |
| boot image | p58 (`/dev/mmcblk1p58`), rootfs on p61 (`/dev/mmcblk0p61` dm-0) |
| p58 md5 | `9380924b730a000c3ca55d79ed8ae8ad` (read from `/dev/mmcblk1p58`) |
| `/proc/cmdline` root | `pmos_root_uuid=70fc6b79-3ac6-4db8-a76d-1367e63658bf` |
| `/proc/sys/kernel/panic` | `120` |
| `/proc/sys/kernel/hung_task_panic` | `1` |
| `/sys/fs/pstore` at probe time | empty (`total 0`) |
| ramoops region | 4 MiB at `0xa0000000` (jasmine-family DTS, inherited by wayne); console/dmesg/pmsg zones 128 KiB each, `max_reason=2` (panic/oops only) |

**Pre-patch verification (this run):** `dmesg` contains 0 `stage:` markers and 0 `mount_subpartitions` lines, so the running initramfs is the unpatched one — every measurement below is a **pre-patch** measurement. The pstore console zone exists but holds no record because no boot has panicked since the region was last cleared.

## 3. Baseline: wedge rate before the patch

Source: `devices/xiaomi-wayne/PROGRESS.md` (2026-12-21 entry) + the 2026-12-22 forensic reconstruction (`notes/2026-12-22-initramfs-wedge-analysis.md`, card `t_10d66ac6`).

| date (UTC) | boots | wedged (no userspace) | reached userspace | notes |
|---|---|---|---|---|
| 2026-12-21 | 4 | 2 | 2 | "2 warm resets wedged in the initramfs ... 2 (power cycle, recovery-menu action) reached userspace" — intermittent race, cause unknown then |
| 2026-12-22 | ~5 (recorded) | 1 | ≥3 | warm reboot `14:06:11Z` -> boot #2 never reached userspace; no log; recovered by force power-cycle at ~14:27Z (~21 min). Boots #3/#4 reached userspace (`cheip-kmsg.log` rotation observed) |

**Documented baseline: 3 wedges across 5+ recorded boots; canonical tally 2/4 warm resets wedged.** Both wedges share the same signature: USB networking up (phone answers ping), nothing else, initramfs hung in `mount_subpartitions()` stage 1 — the only pre-`switch_root` stage with unbounded block I/O after USB comes up. The wedged boot left no log because initramfs `logger` lines are priority 6 against `loglevel=4` and `/var/log/cheip-kmsg.log` only exists from stage 2 on.

## 4. Method

Harness: `devices/xiaomi-wayne/tools/warm-reboot-stress.sh`, run on the bridge PC (single ssh hop to `172.16.42.1`; the password is supplied via `WAYNE_PW`/`WAYNE_ASKPASS` and never appears in argv or in the repo).

Per iteration `i`:
1. identity gate (`/proc/device-tree/model` = "Xiaomi Mi 6X", `androidboot.serialno=884402d`, `androidboot.hwdevice=wayne`) — abort otherwise;
2. arm self-recovery: `panic=60`, `hung_task_panic=1` (so a D-state wedge dumps to ramoops and reboots by itself instead of needing a power press);
3. write a `wr-stress <label> iter i <utc>` marker to `/dev/pmsg0` — the next boot exports it from `/sys/fs/pstore/pmsg-ramoops-0`, so every boot leaves one persistent trace even without a panic;
4. warm `reboot`;
5. poll ssh until `--boot-timeout` (default 300 s); during the outage probe telnet `:23` — open means the initramfs debug shell (the patch's designed recovery), closed means a dead stage 1;
6. if no userspace: wait up to `--wedge-wait` (default 420 s) for a hung-task panic self-reboot;
7. snapshot the new boot (boot_id, uptime, kernel, dmesg stage-marker count + last marker, `/sys/fs/pstore` listing + console bytes, `cheip-kmsg-prev.log` size/mtime) and append one JSON line.

Verdicts: `OK` / `WEDGE_SHELL` (debug shell reached) / `WEDGE_HUNG` (dead) / `PANIC_RECOVERED` (self-rebooted after panic) / `ABORT_*`. Abort rule: two consecutive non-userspace boots stop the run cold — no reflash, no retry storm; recover with the power button and read pstore/kmsg before rebooting again. Modes: `probe` (read-only), `run --n N [--start K] [--label pre|post] [--log FILE]`, `report --log FILE`.

## 5. Post-patch results

Not executed — table intentionally empty. The patched initramfs must first be deployed to p58:

1. **Build the patched boot image (offline):** repack the current p58 image with the initramfs from PR #55 (`devices/xiaomi-wayne/initramfs/0001-initramfs-bound-blocking-probes.patch` + `0002-initramfs-stage-markers.patch`, applied via `devices/xiaomi-wayne/build/prepare-aports.sh` in CI). Keep kernel, DTB, appended DTB and cmdline byte-identical to the running p58 so the installed rootfs UUID (`70fc6b79…`) still matches — a CI-built image has a build-time UUID and will NOT boot on this handset without rewriting p61, which the standing device rules exclude.
2. **Verify offline:** `initramfs-wedge-sim.sh` passes against the patched `init_functions.sh`; unpacked patched image contains `stage_mark`/`timed_run`; header/kernel/DTB/cmdline match the running p58.
3. **Backup:** full 64 MiB `dd` of p58 to `/root/boot-backups/` + off-device copy (already exists: `boot.p58.pre-idle-20261225.img`); restore path: `dd` the backup back to p58 from the initramfs debug shell, or recovery/fastboot if the phone never reaches userspace.
4. **Window:** exclusive warm-reboot window on the handset — `t_10d3f216` (same profile) and `t_b8159b5a` are active on this device; no p58 write and no reboot stress while either is mid-run.
5. **Run:** `./warm-reboot-stress.sh run --n 20 --label post --log run-post.jsonl`, then `report --log run-post.jsonl`, then commit log + report + this note.

## 6. Acceptance status (this run)

| criterion | required | actual |
|---|---|---|
| >= 20 post-patch warm reboots executed | >= 20 | 0 (blocked — patched image not deployed, no window) |
| zero unrecoverable wedges (or every wedge in pstore with last-stage marker) | 0 unrecoverable | n/a (no runs) |
| report committed | this file | committed with the harness |

## 7. Unblock

Needed: (1) the repacked, patched boot image staged on the PC (offline work, no device touch), (2) one exclusive p58 write + reboot window with the handset idle, (3) owner confirmation for the p58 write (backup + restore path stated above). Once deployed, a single warm reboot verifies the patch is live (stage markers in dmesg, `telnet 172.16.42.1 23` as the wedge discriminator), then the 20-boot soak runs unattended (self-recovery via `panic=60`/`hung_task_panic=1` bounds each wedge at ~6-7 minutes).
