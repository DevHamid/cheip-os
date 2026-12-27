# Warm-reboot wedge root cause (t_2042d514) — 2026-12-27

**Verdict:** not a single proven line, but the highest-ranked evidence-consistent mechanism:

- **H1 (rank 1):** an unbounded block-layer probe inside the initramfs stage-1 partition scan wedges the boot. After a warm reboot sdhci-msm is left powered in an arbitrary state — **no `.shutdown` hook** (sdhci-msm.c `sdhci_msm_pm_ops` :2988 = SYSTEM_SLEEP_PM_OPS + RUNTIME_PM_OPS only; platform_driver :2993 sets no `.shutdown`; no reboot/panic notifier) — so the eMMC state survives. The first block I/O next boot (inside `mount_subpartitions`) never completes; the request sleeps in D state, initramfs hangs forever.
  - Wedge site: `init_functions.sh:358` `mount_subpartitions()`, `:400` `fdisk -l`, `:406` `losetup --show -Pf --direct-io=on`, `:380/415` `find_root_partition` (blkid), `:424` the 10 s deadline is checked only AFTER a full pass — one stuck op hangs the whole boot.
  - Evidence FOR: cold boot always works, warm reset is the only trigger (2 of 4 warm resets wedged 2026-12-21), only `mount_subpartitions` runs after USB net is up; ping stays alive, telnetd/sshd never start. Not proven: no wedged log survives (no panic, no pstore, recovery wiped DRAM).
- **H2 (rank 2):** wedge in stage 2 after a listener bound (fits "port 22 open but ssh hangs"; does not explain ":23 open").
- **H3 (rank 3):** the initramfs ran out its 10 s window and sat in the debug shell (telnetd on :23, init_functions.sh:1194) — explains ":23 open", not ":22 open".
- **H4 (excluded):** hardware watchdog — no watchdog armed (CONFIG_QCOM_WDT=m, not loaded).

**Fix FIX 1 (landed here):** `0001-initramfs-bound-blocking-probes.patch` — bound every blocking block-device probe in stage 1/2 with a `timed_run()` helper so a stuck probe is killed at its deadline and the boot degrades to `fail_halt_boot() -> debug_shell()` within ~40 s instead of wedging. A D-state task ignores signals, so `timed_run` redirects stdout to a FILE (never a pipe — an abandoned child holding a pipe write end re-hangs the caller on EOF) and never waits on an unkillable child. Deadlines: fdisk 25 s, losetup 10 s, blkid 4 s, fsck 20–45 s, mount 15 s. `fail_halt_boot()` no longer calls `export_logs()` (that runs losetup + bare blkid — the same block layer that may be wedged). Healthy boots unaffected (all probes < 1 s; measured 3.35 s -> 5.95 s on the captured boot).

**Fix FIX 2 (kernel lane, follow-up):** emit initramfs stage markers at KERN_ERR/CRIT so they reach ramoops, and add a reboot/shutdown hook to sdhci-msm (power-off + reset the host). `hung_task_panic=1` / `hung_task_timeout_secs=120` is already live so a future D-state hang panics into a readable pstore.

**Offline gate (pass):** `bash tools/t_2042d514-apply-fix.sh` exits 0 — patch applies cleanly to the pristine shipped initramfs 3.12.9-r0, `bash -n` passes, `timed_run` wired at >=19 sites, stdout-to-file + kill-then-abandon D-state guards present.
**Device soak (after owner consent + identity gate 884402d/wayne):** N>=4 warm reboots; each must reach userspace within ~90 s; on any wedge, read /sys/fs/pstore BEFORE power-cycling and `telnet 172.16.42.1 23` to separate H1 from H3.

(From completed worker deleg_4fcfb39f task-5.)
