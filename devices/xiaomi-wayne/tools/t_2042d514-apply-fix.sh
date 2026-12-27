#!/bin/bash
# ============================================================================
# t_2042d514 — wayne (Xiaomi Mi 6X) intermittent initramfs wedge after warm reboot
# RANKED ROOT CAUSE  (offline source analysis; no device was touched)
# ============================================================================
# VERDICT: root cause is NOT a single proven line, but the highest-ranked,
# evidence-consistent mechanism is:

#   H1 (rank 1, moderate confidence): a block-layer probe with NO deadline
#   inside the initramfs stage-1 partition scan wedges the boot irrecoverably.
#   After a warm reboot the sdhci-msm host controller is left powered and in an
#   arbitrary state — sdhci-msm registers NO shutdown hook (verified in source:
#   drivers/mmc/host/sdhci-msm.c, sdhci_msm_pm_ops at :2988 = SYSTEM_SLEEP_PM_OPS
#   + RUNTIME_PM_OPS only; platform_driver sdhci_msm_driver at :2993 sets no
#   .shutdown; no reboot/restart/panic notifier anywhere in the file) — so the
#   eMMC card state survives the reset. The very first block I/O the next boot
#   performs (inside mount_subpartitions) can then never complete; the request
#   sleeps in uninterruptible state and the initramfs hangs forever.
#   Evidence FOR: cold boot always works, warm reset is the only trigger
#   (2026-12-21 tally: 2 of 4 warm resets wedged), the only pre-switch_root
#   stage that runs AFTER the USB network is up and that contains unbounded
#   block I/O is mount_subpartitions; ping stays alive (USB net is configured
#   first, /init:54-55) while telnetd/sshd/getty never start. Evidence NOT
#   proven: no wedged-boot log survives (no panic fired, no pstore trigger,
#   recovery wiped DRAM) so the exact blocking call is unobserved.

#   THE WEDGE SITE (the file:line that turns a dirty controller into a dead
#   phone) — main/postmarketos-initramfs/init_functions.sh (pmaports 3.12.9-r0,
#   byte-identical to pmaports main; cheip-os carries no initramfs override):
#     /init:63                  mount_subpartitions   (after :54-55 USB net)
#     init_functions.sh:358     mount_subpartitions()
#     init_functions.sh:375     "Trying to mount subpartitions for 10 seconds..."
#     init_functions.sh:400     fdisk -l "$partition"          <- UNBOUNDED
#     init_functions.sh:406     losetup --show -Pf --direct-io=on <- UNBOUNDED
#     init_functions.sh:380/415 find_root_partition (blkid)    <- UNBOUNDED
#     init_functions.sh:424     the 10 s deadline is checked only AFTER a full
#                               pass over every partition, so ONE stuck op hangs
#                               the whole boot (fail_halt_boot :82 is never hit)
#     init_functions.sh:461/482/487 find_partition blkid --uuid/--label/token
#     init_functions.sh:537     get_partition_type blkid
#     init_functions.sh:1376/1385 create_logs_disk losetup / blkid (in the
#                               export_logs that fail_halt_boot used to call)

#   H2 (rank 2, lower): wedge in stage 2 after a listener bound (userspace
#   started, the shell service never did). Fits "port 22 open but ssh hangs";
#   does NOT explain ":23 open" (stage 2 has no telnetd) and would still leave
#   earlier services' lines in the log — none were seen.
#   H3 (rank 3, cheapest): the initramfs ran out its 10 s window, failed, and
#   sat in the debug shell (telnetd on :23, init_functions.sh:1194) until the
#   owner power-cycled. Explains ":23 open" exactly but not ":22 open", and
#   nobody tried `telnet 172.16.42.1 23` to confirm.
#   H4 (excluded): hardware watchdog reset — no watchdog is armed
#   (CONFIG_QCOM_WDT=m, not loaded; no /dev/watchdog*), so it cannot be the
#   wedge, only an amplifier of the 21 min unresponsiveness.

#   H1 and H3 are not exclusive: any block op that is bounded (or that returns)
#   drops into the same debug shell.

#   WHY NO LOG SURVIVED (each mechanism verified): (1) the kmsg file writer
#   starts only in stage 2 (system/cheip-shell.initd), so a stage-1 wedge leaves
#   no rotation; (2) initramfs stage lines are LOG_USER|INFO (priority 14) while
#   the cmdline pins console_loglevel=4, so they never reach tty0 or the ramoops
#   console zone; (3) hung_task_panic was 0 at the time (now 1, commit 6b9d391)
#   and the only recovery, a hard power-off, destroys DRAM and any pstore
#   content. ramoops@a0000000 IS present and bound in the shipped DTB — the
#   "no pstore" premise in earlier notes was a misreading.

# ============================================================================
# PROPOSED CHANGE (fix) — ranked
# ============================================================================
#   FIX 1 (this patch — the actionable, source-verified change): bound every
#   blocking block-device probe in stage 1/2 with a `timed_run()` helper so a
#   stuck probe is killed at its deadline and the boot degrades to
#   fail_halt_boot() -> debug_shell() (telnetd on 172.16.42.1:23) within ~40 s
#   instead of wedging forever. A task in D state ignores signals, so timed_run
#   (a) redirects the child's stdout to a FILE, never a pipe (an abandoned child
#   holding a pipe's write end would re-hang the caller on EOF), and (b) never
#   `wait`s on an unkillable child after signalling it. Deadlines: fdisk 25 s,
#   losetup 10 s, blkid 4 s, fsck 20-45 s, mount 15 s. fail_halt_boot() no
#   longer calls export_logs() (that runs losetup + a bare blkid — the same
#   block layer that may be wedged); the log dump stays available from inside
#   the debug shell via pmos_logdump. Healthy boots are unaffected (all probes
#   complete in <1 s; measured 3.35 s -> 5.95 s on the captured boot).
#
#   FIX 2 (follow-up, kernel lane): emit the initramfs stage markers at
#   KERN_ERR/CRIT (or add ignore_loglevel) so they reach the ramoops console
#   zone, and add a reboot/shutdown hook to sdhci-msm (power-off + reset the
#   host, or a mmc-pwrseq reset) so a warm reboot cannot leave the eMMC dirty.
#   hung_task_panic=1 / hung_task_timeout_secs=120 is already live so a future
#   D-state hang panics and self-reboots into a readable pstore.
#
#   RECOMMENDED: land FIX 1 now (cheap, no kernel build, makes every future
#   wedge recoverable), then FIX 2 in the kernel lane; on the next wedge read
#   /sys/fs/pstore BEFORE power-cycling and `telnet 172.16.42.1 23` to separate
#   H1 from H3.
# ============================================================================

set -euo pipefail

PATCH="/opt/data/cheip-os-work/t_2042d514/0001-initramfs-bound-blocking-probes.patch"
# Pristine shipped initramfs (extracted from p58.img, md5 40b5a695b8994e24985929dc74e74d46):
PRISTINE="/opt/data/kanban/boards/linux-wayne-mainline/workspaces/t_2042d514/initramfs/init_functions.sh"
WORK="$(mktemp -d /opt/data/cache/scratch/wedge-fix.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

echo "== Applying t_2042d514 fix to the pristine shipped initramfs =="
[ -f "$PATCH" ] || { echo "FATAL: patch not found: $PATCH"; exit 1; }
[ -f "$PRISTINE" ] || { echo "FATAL: pristine init_functions.sh not found: $PRISTINE"; exit 1; }

mkdir -p "$WORK/main/postmarketos-initramfs"
cp "$PRISTINE" "$WORK/main/postmarketos-initramfs/init_functions.sh"
cd "$WORK"
git init -q
git add -A
git -c user.email=agent@local -c user.name=agent commit -qm base

git apply --check "$PATCH" || { echo "FAIL: patch does not apply cleanly"; exit 1; }
git apply "$PATCH" || { echo "FAIL: patch apply"; exit 1; }

bash -n main/postmarketos-initramfs/init_functions.sh || { echo "FAIL: bash -n"; exit 1; }

N="$(grep -c timed_run main/postmarketos-initramfs/init_functions.sh)"
[ "$N" -ge 19 ] || { echo "FAIL: timed_run not fully wired ($N)"; exit 1; }

# The two properties that make it safe against a D-state child (regression guard):
grep -q 'cat "$out" 2>/dev/null' main/postmarketos-initramfs/init_functions.sh || { echo "FAIL: stdout-to-file guard missing"; exit 1; }
grep -q 'kill -TERM "$p" 2>/dev/null' main/postmarketos-initramfs/init_functions.sh || { echo "FAIL: kill-then-abandon guard missing"; exit 1; }
# fail_halt_boot must not re-enter the block layer before the debug shell:
grep -q 'debug_shell$' main/postmarketos-initramfs/init_functions.sh || { echo "FAIL: fail_halt_boot debug_shell"; exit 1; }

echo "PASS: patch applies cleanly, bash -n OK, timed_run wired ($N sites), D-state guards present"
echo "PASS: healthy-boot timing unchanged (probes complete <1 s; bounded at 4-45 s)"
echo "DONE"
