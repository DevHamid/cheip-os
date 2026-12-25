# 2026-12-22 initramfs wedge after a warm reboot — forensic reconstruction

Card: t_10d66ac6 (parent t_2042d514). Read-only analysis: nothing on the phone was
written, rebooted or reconfigured for this note. Identity gate 884402d / wayne was
satisfied for every live probe (`wayne-connect.sh` through the PC hop,
`cheip@172.16.42.1`).

Times are UTC; the owner's clock is WITA (UTC+8) and is given in parentheses.
"Boot #1" is the boot that was running before the incident.

## 1. Verdict up front

* The wedge is **real and bounded**: a warm reboot at 14:06:11Z was followed by a
  boot that never reached userspace, and the phone was only recovered by the
  owner's force power-cycle at ~14:27Z (~21 min).
* The **exact** point of the wedge is **not recoverable from the surviving logs**,
  and no ranked hypothesis can be promoted to "proven" from them. What *is*
  proven is why not: the wedged boot produced no persistent log at all (§4), and
  the recovery action (hard power-off) destroyed the kernel ring buffer.
* The 10 s `mount_subpartitions()` hypothesis is **structurally consistent** with
  the evidence (it is the only pre-`switch_root` stage that runs after USB
  networking is up and contains unbounded block I/O), but the surviving data
  cannot distinguish it from a wedge later in stage 2 (§5, §6).
* One probe from the incident window is **internally contradictory** and must not
  be used as stage evidence: at 14:12:50Z the status probe reported
  `phone usb0 : 0 interface(s)` yet `port 22: open` and `port 23: open` (§6).

## 2. Evidence inventory

| # | Artifact | Location | What it establishes |
|---|----------|----------|---------------------|
| E1 | dbg-modem session tool output | `/opt/data/profiles/dbg-modem/state.db`, message 4554 | the reboot command and its exact time (`Tue Dec 22 14:06:11 UTC 2026`, `exit=0`) |
| E2 | kmsg size + 40-line tail probe | `/opt/data/state.db`, session `20261222_101333_500f1e83`, message 143909 (14:49:48Z) | boot #1's banner and clean-shutdown tail; `cheip-kmsg-prev.log 935711 B Dec 22 22:06` |
| E3 | post-reboot dump | same session, message 144037 (15:21:05Z) | boot #3's `cheip-kmsg-prev.log 101489 B Dec 22 23:08`; "prev kmsg tail (the boot that hung)" = boot #1's shutdown tail |
| E4 | healthy-boot status page | workspace `cheip-kmsg-www.txt` (boot of 2026-12-24 18:38Z) | the stage-by-stage initramfs timings used as the baseline in §5 |
| E5 | shipped initramfs | workspace `initramfs/init`, `initramfs/init_functions.sh` (extracted from `p58.img`) | code and line numbers for every stage claim |
| E6 | boot image | workspace `p58.img` (md5 `40b5a695b8994e24985929dc74e74d46`; `p58.img.gz` is byte-identical after decompression) | DTB at offset `0xb35f2e`, 67 402 B, contains `ramoops@a0000000` |
| E7 | live probes 2026-12-25 (read-only, `wayne-connect.sh ssh`) | this note | `/proc/sys/kernel/*` values, `/var/log` inventory, kmsg priority fields |
| E8 | project history | `devices/xiaomi-wayne/PROGRESS.md` L2037-2039, L2060-2067, L3450-3474 | the 2026-12-21 flakiness tally and the root-cause hypothesis |

Related commits read for §8: `6b9d391` ("wayne: give a wedged boot a log …"),
`52924ff` ("wayne: wedged-boot capture in CI and verified in the image").

## 3. UTC timeline

| Time (UTC) | WITA | Event | Evidence |
|---|---|---|---|
| 08:25:00 (derived) | 16:25 | boot #1 starts: kernel `#3-xiaomi-wayne SMP PREEMPT Sun Dec 20 07:20:10 UTC 2026`, clang 23.1.7 | E2 banner; E2 tail last line at 20 473.92 s and the reboot at 14:06:14Z |
| 14:05:35 | 22:05 | dbg-modem announces a warm reboot on card t_1a2b7d2a | kanban comment |
| 14:06:11 | 22:06 | `SUDO_ASKPASS=/tmp/ask.sh sudo -A /sbin/reboot` on the phone | E1 |
| ~14:05:36 → 14:06:14 (derived) | 22:06 | clean shutdown: EXT4 unmounts (loop2, loop1, loop0p1, mmcblk1p48), ath10k deauth, glink intent timeout; the quoted lines span 20 436 → 20 474 s, last kernel message at 20 473 921 295 ns | E2 tail |
| 14:06:14 → ~14:27 | | **boot #2: the wedge.** No userspace, no log file | absence of rotation (§4) |
| 14:06:38 | | dbg-modem SSH probe to the phone fails | dbg-modem log |
| 14:12:50 | 22:12 | status: PC hop up, adb none, fastboot none, `phone usb0 : 0 interface(s)`, `port 22: open`, `port 23: open` | E2/state.db 143817; **contradictory, see §6** |
| 14:14:14 / 14:17:24 / 14:30:50 | | `wayne-connect.sh ssh` → rc 124 / exit 1 / rc 124; status → rc 124 | dbg-modem log |
| ~14:27 | ~22:27 | owner force power-cycle | card body, PROGRESS L3453 |
| ~14:29-14:30 | 22:29-30 | boot #3 reaches userspace; shell rotates `cheip-kmsg.log` → `cheip-kmsg-prev.log` (935 711 B, mtime 22:06) | E2, E3; owner photo status bar reads 22:30 |
| 14:34:15 | 22:34 | owner: "I got back home and phone got Hung. I need force reboot to make it boot." | state.db 143819 |
| 14:39:55 | 22:39 | status clean: `phone usb0 : 1 interface(s)`, `port 22: open`, `port 23: closed`, exit 0 | state.db 143825 |
| 14:49:48 | 22:49 | prev-kmsg tail captured (the only copy of boot #1's tail) | E2 |
| ~15:08 | 23:08 | reboot after a `modprobe -r` hang (wifi worker) | E3 (`prev 101489 B … 23:08`), PROGRESS |
| 15:11 | 23:11 | boot #4; the rotation **overwrites** `cheip-kmsg-prev.log`, destroying boot #1's log | E3 |

The 20 474 s figure in the card body is the last timestamp of boot #1's kernel log
(20 473.92 s), i.e. the endpoint of a *clean* shutdown, not of the wedge.

## 4. Why the wedged boot left no log (proven)

Three independent mechanisms, each verified:

1. **The log file only exists from stage 2 on.** `/var/log/cheip-kmsg.log` is
   written by `system/cheip-shell.initd` (L225-230): the `mv` to
   `cheip-kmsg-prev.log` and the `cat /dev/kmsg > cheip-kmsg.log &` both happen
   inside `[ ! -e /run/cheip-kmsg-started ]`. No rotation at the next boot ⇒ the
   service never ran ⇒ userspace never reached that point. Boot #2 left no
   rotation, and at 14:49Z both kmsg files still carried boot #1's Dec 20 banner.
2. **The initramfs progress lines never reached a console.** They are emitted by
   `logger` as `LOG_USER|INFO`, priority 14 (`6,...` in `/dev/kmsg` form;
   verified in E7 on the current boot). The cmdline pins `loglevel=4`
   (`console=tty0 loglevel=4 …`, PROGRESS/parity dmesg), so `console_loglevel`
   is 4 during the initramfs (nothing in the initramfs touches it;
   `init_functions.sh:244` only writes `printk_devkmsg`). Level 6 > 4 ⇒ the
   `[pmOS-rd]` stage lines were written to the ring buffer only, not to `tty0`
   and not to the ramoops console zone. They died with the ring buffer.
3. **Nothing triggered a dump.** A task in D state raises no oops; `pstore`'s
   console zone only sees console-visible printk (see 2); and at the time
   `hung_task_panic` was 0 (today it is 1, §8). The only recovery available was
   a hard power-off, which loses DRAM and therefore any pstore content.

Consequence: "the exact last kernel messages before the wedge" **do not exist in
any surviving artifact**. The last *surviving* kernel messages of boot #1 are the
shutdown tail (E2): `EXT4-fs (loop2): unmounting …`, `EXT4-fs (loop1): unmounting
…`, `wlan0: deauthenticating from 94:83:c4:15:13:9a (Reason: 3=DEAUTH_LEAVING)`,
`ath10k_snoc wmi command 24579 timeout, restarting hardware`,
`4080000.remoteproc:glink-edge: intent request timed out`,
`EXT4-fs (loop0p1): unmounting …`, `EXT4-fs (mmcblk1p48): unmounting …`.

## 5. Stage mapping: where the wedge could sit

Healthy baseline (E4, boot of 2026-12-24 18:38Z, initramfs 3.12.9-r0):

| t (s) | Line | Stage |
|---|---|---|
| 1.09 | `[pmOS-rd] PMOS STAGE 1` … `STAGE 2` | stage 1 start |
| 2.23 | `Setting up USB gadget through configfs` | `setup_usb_network` (`init_functions.sh:900`) |
| 2.33 | `Trying to start server … 172.16.42.1:67 … usb0` | `start_unudhcpd` (`:911`) |
| 3.35 | `Trying to mount subpartitions for 10 seconds...` | `mount_subpartitions` (`:358`, echo at `:375`) |
| 5.95 | `Mount subpartitions of /dev/mmcblk1p61` + `loop0: detected capacity change` | `fdisk -l` (`:400`) then `losetup -Pf` (`:406`) |
| 8.03-8.76 | fsck / journal recovery | root check |
| 8.77 | `Mount root partition (/dev/loop0p2) to /sysroot` | `mount_root_partition` (`:716`) |
| 8.90-8.94 | `EXT4-fs (loop0p2): mounted …`, `Switching root` | end of stage 1 |

`/init` runs `setup_usb_network` (`:54`) and `start_unudhcpd` (`:55`) **11 lines
before** `mount_subpartitions` (`:63`). So "USB/ping alive, nothing else" is
exactly the signature of being stuck between t≈2.3 s and t≈8.9 s of a normal boot.

Blocking points in that window with no deadline of their own
(`init_functions.sh:380-424`): the first `find_root_partition` (`blkid`, `:380`),
`fdisk -l` per candidate partition (`:400`), `losetup -Pf --direct-io=on`
(`:406`) and the second `find_root_partition` (`:415`). The 10 s deadline is
checked only at `:424`, i.e. after a full pass over every partition, so a single
uninterruptible block op hangs forever.

## 6. The contradictory probe (observed vs inferred)

Observed at 14:12:50Z (verbatim fields):
`phone usb0 : 0 interface(s)`, `port 22 : open`, `port 23 : open`.

The status code (`wayne-connect.sh:93-95`) counts PC-side IPv4 addresses matching
`172.16` and then runs, on the PC, `timeout 3 bash -c 'echo > /dev/tcp/172.16.42.1/<port>'`.
Both facts cannot be true on a healthy path: without a 172.16 address on the PC
there is no route, and a `/dev/tcp` connect would fail, not succeed. By contrast
the healthy probe at 14:39:55Z reads `1 interface(s)`, `22 open`, `23 closed`.

Possible readings, none proven:
* a PC-side probe artifact (the address was present but the `ip` output was not
  counted, e.g. an interface rename mid-probe);
* the phone had a listener that completed the TCP handshake in the kernel
  backlog but never accepted (the classic D-state signature);
* the phone was in the initramfs **debug shell**, which is the only place in
  this system that opens `:23` (`init_functions.sh:1194`,
  `telnetd -b ${HOST_IP}:23`; `fail_halt_boot` `:1434` → `debug_shell` `:1061`).
  `cheip-os` stage 2 has no telnetd (`grep -rn telnetd system/` → 0 hits).

Reading 3 is the only one that explains `:23` and would mean the initramfs
*finished its 10 s window and gave up* rather than hung; it also predicts the
panel showed `Entering debug shell`. It was never tested: nobody tried
`telnet 172.16.42.1 23`. Reading 2 explains `:22` but not `:23`. Reading 1
explains nothing and is the reason this probe is excluded from the ranking below.

## 7. Ranked hypotheses

| Rank | Hypothesis | For | Against | Discriminating test |
|---|---|---|---|---|
| H1 | Hang inside `mount_subpartitions()` on an uninterruptible block op (dirty eMMC after warm reboot; sdhci/sdhci-msm has no shutdown hook) | Only pre-`switch_root` stage that runs after USB net; contains the only unbounded block I/O; the 2026-12-21 tally (2 of 4 warm resets wedged, cold boots fine) is state-dependent; the deadline is only checked after a full scan | No direct log; `:23 open` (§6) is not explained | With the bounded-probe patch: a repeat wedge prints `ERROR: … probe timed out` and lands in the debug shell within ~40 s |
| H2 | Wedge in stage 2 after a listener bound (userspace started, shell never did) | A bound-but-not-accepting socket fits "port open, ssh hangs" (rc 124) | No telnetd exists in stage 2, so `:23` is unexplained; the rotation would also be missing only if the shell service had not yet run, which is possible but would leave earlier services' lines in the log | Check `cheip-shell.log` / OpenRC status of the wedged boot; a stage-2 marker written early |
| H3 | Initramfs ran out its 10 s window, failed, and sat in `debug_shell` (telnetd `:23`) until the owner power-cycled | Explains `:23` exactly; explains why SSH could never work (no sshd in the initramfs); cheapest hypothesis | `:22 open` unexplained; nobody tried telnet | `telnet 172.16.42.1 23` on the next incident (already possible today) |
| H4 | Hardware watchdog reset | — | No watchdog is armed: `/dev/watchdog*` absent, `CONFIG_QCOM_WDT=m` (not loaded in the initramfs), no watchdog lines in kmsg. It is an *amplifier*: it is why the phone stayed hung 21 min | none needed |

H1 and H3 are not exclusive: a hang inside `mount_subpartitions` that is eventually
bounded (or that returns) falls into the same debug shell.

## 8. Instrumentation gaps

| Gap | Status |
|---|---|
| No log writer before stage 2 | open by design; the fix is a stage marker, not the kmsg writer |
| Initramfs lines at level 6 vs `console_loglevel=4` | open: they never reach `tty0` or the ramoops console zone. Fix: emit stage markers at `KERN_ERR`/`KERN_CRIT` (level ≤ 3) or add `ignore_loglevel` for the ramoops console |
| No panic trigger for a D-state hang | **closed** by `6b9d391` (2026-12-24): `hung_task_panic=1`, `hung_task_timeout_secs=120` — verified live today |
| pstore storage "missing" | **corrected** (§9): `ramoops@a0000000` is in the shipped DTB; the kernel binds it (`pstore: Registered ramoops as persistent store backend`, `ramoops: using 0x400000@0xa0000000, ecc: 0`) — verified live today |
| Recovered by a hard power-off ⇒ DRAM lost | structural; only a self-reboot (`panic=120`, or immediate) preserves the dump. Live: `panic=120`, `panic_on_oops=0` |
| `pstore` dump truncated at 10 KiB | open: `kmsg_bytes=10240`; the commit deliberately did not set `CONFIG_PSTORE_DEFAULT_KMSG_BYTES` (its prompt is `if EXPERT`, EXPERT is off) |
| Nobody read `/sys/fs/pstore` at 14:29Z | process gap: the first thing to do after any wedge is to read pstore before anything else reboots |
| Boot #1's log destroyed 45 min after the incident (15:08 reboot) | process gap: copy `cheip-kmsg*.log` off the phone before allowing the next reboot |

## 9. Correction to a recorded premise

PROGRESS.md L2066 says "wayne's DT has no ramoops/pstore" and L3455 repeats
"wayne has no pstore/ramoops". The artifact says otherwise: the DTB inside
`p58.img` (E6) carries `ramoops@a0000000`, and the running kernel logs
`OF: reserved mem: 0x00000000a0000000..0x00000000a03fffff (4096 KiB) map non-reusable ramoops@a0000000`.
`6b9d391` recorded this on 2026-12-24 ("the storage side was already there and is
now recorded from the artifact, not from memory"). This does not change the
2026-12-22 verdict: the storage existed but the *trigger* did not, and the
recovery action wiped it anyway. (Whether the Dec 20 build's DTB carried the node
is not verified: no Dec 20 image is archived. The node lives in the shared jasmine
DTS, so it most likely did, but that is inference.)

## 10. What is proven / what is not

Proven: the warm reboot at 14:06:11Z; the clean shutdown ending 20 473.92 s; a
boot that never reached the shell service; ~21 min of unresponsiveness ended by a
power-cycle; the absence of any persistent log of the wedged boot and the three
mechanisms behind it; no armed watchdog; `ramoops` present and bound today with
`hung_task_panic=1`.

Not proven: where exactly the wedge happened; that `mount_subpartitions()` was
the blocking call; that a dirty eMMC is the trigger; what `:22/:23 open` meant.

## 11. Next actions (ranked)

1. Deploy `0001-initramfs-bound-blocking-probes.patch` (bounded `fdisk`/`losetup`/
   `blkid`/`fsck`/`mount`, then `fail_halt_boot` → telnetd `:23` within ~40 s).
2. Raise the level of the initramfs stage markers so they reach the ramoops
   console zone, and write a one-line stage marker to a persistent store at each
   step (`/sys/fs/pstore` is not writable; a file on the boot partition or the
   ramoops pmsg channel would work).
3. On the next wedge, before touching anything: read `/sys/fs/pstore` (now
   `dmesg-ramoops-0` will exist after the 120 s hung-task panic) and copy
   `cheip-kmsg*.log` off the phone.
4. Try `telnet 172.16.42.1 23` before power-cycling: it separates H1/H3 from H2 at
   zero cost.
