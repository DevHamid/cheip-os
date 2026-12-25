# Bounded initramfs stage 1: no more silent wedge after a warm reboot

Card t_dfff6a47 (parent t_2042d514). Builds on
[2026-12-22-initramfs-wedge-analysis.md](2026-12-22-initramfs-wedge-analysis.md),
which established that the wedged boot produced no log at all and that the
`mount_subpartitions()` hang was structurally consistent but unprovable from
what survived.

Nothing was written to the phone for this note: it is a source change plus a
CI build.

## 1. The change in one paragraph

`mount_subpartitions()` in `main/postmarketos-initramfs/init_functions.sh`
scanned every block device with `fdisk -l` and `losetup -Pf` inside a 10 s
window that was only checked *between* probes, so a single block op stuck in
kernel D state (a warm reboot can leave sdhci-msm dirty; it registers no
shutdown hook) hung stage 1 forever, after USB networking was already up - the
phone answered ping and nothing else for 21 minutes. Now every block probe has
a hard deadline, the discovery runs as two bounded attempts with a real
fallback, and every stage writes a marker that reaches the console and the
ramoops console zone. A wedge now ends in the documented recovery path (debug
shell with telnetd on `172.16.42.1:23` plus the ACM getty) in well under two
minutes, and the next boot can say which stage it died in.

## 2. The bounds

| probe | deadline | why that number |
|---|---|---|
| `fdisk -l <partition>` | 15 s | a healthy one takes milliseconds; 15 s tolerates a slow card without letting one probe eat the attempt |
| `losetup --show -Pf` | 10 s | same |
| `losetup -d` (cleanup of a wrong loop) | 5 s | cleanup must never be the thing that hangs |
| `blkid --uuid/--label/--match-token/<dev>` | 4 s | called in a 30 s poll loop; a hung one would stall that loop |
| `e2fsck` / `fsck.f2fs` | 450 s | a real journal replay can take minutes; on timeout it goes straight to the debug shell instead of the upstream "press a key" wait, which on a wedged device never comes |
| `fsck.vfat` / `fsck.xfs` | 200 s | |
| `mount` (boot, root, stowaway, logs) | 15 s | |
| attempt window | 10 s, checked *inside* the per-partition loop | upstream checked it only after a full pass, so a sick device could run many probes past its deadline |
| whole discovery | 2 attempts + 5 s settle + mdev re-scan | then the loud marker and `wait_boot_partition()` (30 s) -> `fail_halt_boot()` -> debug shell |

Worst case from "block layer is dead" to "debug shell answers": one probe
overrun (15 s) + attempt 1, 5 s settle, attempt 2, then the 30 s boot-partition
poll, i.e. about 80 s. A healthy boot is unchanged: the baseline in the
analysis note was 8.9 s from power-on to `switch_root`, and the added cost is
one 50 ms poll per bounded probe.

`mount_subpartitions()` deliberately does **not** call `fail_halt_boot()`
itself: a device with a normal `pmOS_boot`/`pmOS_root` layout has no
subpartitions at all, so "no subpartitions" is not an error. The verdict stays
with `wait_boot_partition()`, which is also what the upstream recovery path
expects.

The poll interval is 50 ms, but only after probing that the shell accepts a
fractional `sleep`: busybox needs `FLOAT_DURATION` for that (Alpine's busybox
has it, dash and some ash builds do not), and a shell that refuses the argument
returns from `sleep` instantly, so the loop would burn every tick in
milliseconds and abandon commands that are still healthy. On such a shell the
poll falls back to whole seconds - slower, never wrong.

## 3. The fallback

Attempt 2 is not a repeat of attempt 1:

* the candidate list is rebuilt from `/dev/disk/by-partlabel/*`, `/dev/mapper/*`
  and `/proc/diskstats` - upstream computed it once *before* the loop, so a
  device node that mdev published late was never looked at;
* `mdev -s` is run after the settle to re-publish nodes;
* `losetup` runs without `--direct-io=on`, i.e. buffered loop I/O through the
  page cache, which still works when the controller refuses direct I/O (the
  same flag was removed for kernel 3.x on the santos port because it oopsed
  there).

If both attempts fail: `ERROR: failed to mount subpartitions after 2 attempts!`
plus the marker `mount_subpartitions: FAILED after 2 attempts`, then the normal
boot-partition wait and the debug shell.

## 4. Why the markers reach ramoops

The initramfs logs through `logger -p user.info`, i.e. priority 6, and the
cmdline pins `loglevel=4`: those lines never reached `tty0` or the pstore
console zone, which is exactly why the 2026-12-22 boot left no trace. The new
`stage_mark()` writes straight to `/dev/kmsg` as `KERN_ERR` (level 3), which is
console-visible at `loglevel=4` and therefore recorded by the ramoops console
zone that `ramoops@a0000000` already provides. `/sys/fs/pstore` is not
writable, so "persistent" here means "the console recorded it".

One marker per stage: log up, USB network up, `mount_subpartitions` start /
attempt / root found / failed, boot partition found, `/boot` mounted,
initramfs-extra extracted, `/boot` unmounted, `fail_halt_boot` entering the
debug shell. Each carries the uptime, so it lines up with the dmesg timeline
that the 2026-12-22 reconstruction had to guess at.

## 5. Offline demonstration (executed)

`devices/xiaomi-wayne/tools/initramfs-wedge-sim.sh` runs the real
`init_functions.sh` from the aports tree against a simulated block layer:

    $ sh devices/xiaomi-wayne/tools/initramfs-wedge-sim.sh .../main/postmarketos-initramfs/init_functions.sh
    shell: bash
    == layer 1: timed_run() ==
      bounded a never-returning command in 2s (deadline 2s)
      large output intact (164000 bytes)
      consecutive calls independent
      whole-second fallback keeps a healthy command alive
    ok: timed_run
    == layer 2: mount_subpartitions() retry and failure path ==
      marker: mount_subpartitions: start
      [stub] attempt 1, window 10s
    ERROR: subpartition mount failed on attempt 1, retrying with buffered I/O after 5s
      marker: mount_subpartitions: attempt 1 failed, retrying
      [stub] mdev -s
      [stub] attempt 2, window 10s
      marker: mount_subpartitions: root found on attempt 2 (/dev/loop0p2)
    ok: retry reaches the fallback attempt and keeps the result
      (the two ERROR lines below are the scripted failure, expected)
      marker: mount_subpartitions: start
      [stub] attempt 1, window 10s, failing
    ERROR: subpartition mount failed on attempt 1, retrying with buffered I/O after 5s
      marker: mount_subpartitions: attempt 1 failed, retrying
      [stub] attempt 2, window 10s, failing
    [pmOS-rd] ERROR: failed to mount subpartitions after 2 attempts!
      marker: mount_subpartitions: FAILED after 2 attempts, boot partition wait follows
      marker: stage1: mount_subpartitions done (root=none)
      marker: fail_halt_boot: entering debug shell
      [stub] debug_shell reached
    ok: two failed attempts end in fail_halt_boot -> debug_shell (0s)
    == layer 3: probe bounds wired ==
    ok: fdisk -l bounded (15 s)
    ok: losetup attach bounded (10 s)
    ok: losetup detach bounded (5 s)
    ok: blkid bounded (4 s)
    ok: e2fsck bounded (450 s)
    ok: mount bounded (15 s)
    ok: fallback attempt drops --direct-io=on
    ok: stage markers present
    ok: loud failure marker present

    RESULT: all checks passed

What it proves: a command that never returns is bounded and does not block the
caller; a failed discovery retries once with the fallback and keeps the result;
two failed attempts end in the debug shell with the markers in order; a shell
that refuses `sleep 0.05` falls back to whole-second polling instead of
spinning (a spin would abandon healthy commands in milliseconds); and the probe
bounds are actually wired into the shipped file.

What it does **not** prove: it never touches a block device, and it does not
exercise `mount_subpartitions_attempt()`'s own scan loop, because that loop
gates on `/sys/class/block/<name>/partition`, which cannot be faked without a
root chroot. The handset soak (card t_594206d4) is the test for that path. It
also cannot prove the D-state hypothesis - only a real wedged boot can, and the
next one now leaves markers behind.

## 6. Build wiring

* `devices/xiaomi-wayne/build/prepare-aports.sh` applies both patches to the
  pmaports clone with `git apply` from the aports root
  (`GIT_CEILING_DIRECTORIES` keeps it from walking up into the cheip-os
  checkout and treating the paths as foreign), refuses to continue if a patch
  no longer applies, greps for the two sentinels afterwards, bumps the
  package's `pkgrel` by 100 (the cache trap documented in `build.sh`), runs
  `pmbootstrap checksum`, and finally runs the simulation above.
* `devices/xiaomi-wayne/build.sh` force-builds `postmarketos-initramfs`
  alongside the kernel and device packages.
* Both files stay inside `devices/xiaomi-wayne/`, so the "Own folder only"
  gate stays green.

## 7. CI evidence

Branch `initramfs/bounded-mount-t_dfff6a47`, workflow `Port images`,
`devices=xiaomi-wayne`, `ui=none` (the console lane, which is the same
initramfs and kernel):

| run | result |
|---|---|
| 51789505354 (`ddee354`) | patch applied, `RESULT: all checks passed` in the prepare step; died afterwards on `device-xiaomi-wayne: checksum failed` — `wget: HTTP/1.1 503 Backend.max_conn reached` from codeload.github.com |
| 51791274097 (`e4ad72b`) | patch applied, `RESULT: all checks passed`; died on `linux-xiaomi-wayne: checksum failed` — `wget: HTTP/1.1 429 Too Many Requests` for the kernel tarball |
| 51792497015 (`cd141f3`) | patch applied, `RESULT: all checks passed`; died in the kernel prepare: `0017-arm64-dts-qcom-xiaomi-wayne-Add-the-IPA.patch` is malformed on main (`patch: **** malformed patch at line 68`) — two context lines lost their leading space in 7144ff0, so **no** image could be built from main since 02:39Z that day |

The first two failures are GitHub rate-limiting the runner while several image
builds ran concurrently, not this change: in both logs the initramfs prepare
step applies the patches, regenerates the package checksums and runs the
simulation green before the unrelated package fetch fails. The third is a
pre-existing breakage on main, repaired here (byte-identical to commit 7d55665
on `fix/camss-sdm660-vfe-vbif`).

{{CI_FINAL}}

## 8. What is still open

* The handset soak (t_594206d4) has not run: 20 warm reboots, each classified by
  whether the shell came back, with the pstore record of the previous boot.
* The next wedge, if any, must be triaged by reading `/sys/fs/pstore` and
  `cheip-kmsg*.log` *before* any reboot (the 2026-12-22 log was destroyed by the
  reboot 45 min later).
* `telnet 172.16.42.1 23` is still the zero-cost way to separate "hung in stage
  1" from "sat in the debug shell" - and with the fix deployed, the debug shell
  is what a wedge should now produce.
