# Post-flash verification: one ordered pass over the next wayne build

`devices/xiaomi-wayne/tools/post-flash-verify.sh`, for the Mi 6X on the mainline
image. Written for the build that carries the rerolled initramfs (#88), the audio
route fix (#79), the BT stable address (#80), the mic bias analysis (#82), the
Mesa/Skia fix (#83), the OSM cpufreq patch (0022), the PM660 RTC `wakeup-source`
patch (0023, #87), the suspend harness and the Venus probe.

Status: **the script is offline-verified and has not been run on a phone.** What
"offline-verified" means here is spelled out in §9 — the logic, the parsing and
every branch that can be reached without a device were exercised against
fixtures, and the numbers in the tables below come from earlier device
measurements, not from this run.

## 1. Why one script, in one order

Eleven checks that each pass on their own still do not prove the phone is the
image that was flashed. The order is what makes the report readable:

* **1 and 2 run first** because every later check assumes the right kernel and
  the right root filesystem. A phone that booted on the `LABEL=` fallback is
  running a boot image and a rootfs from different builds — every audio and modem
  result after that is about an image nobody intended to test.
* **3 before 4 and 5** because the speaker route has to be re-asserted last
  (that is the second half of #79). A capture test that runs first leaves the
  card on the capture route, and the "no sound after boot" symptom comes back.
* **6 after 3-5** because the modem asserts about 185 s after boot (MODEM.md).
  By the time the audio checks are done, the modem has had time to die — which is
  the result worth recording.
* **9 and 10 last** because they are the only checks that can take the phone away
  from you (a suspend that never resumes) or load a driver stack for the first
  time (Venus).

## 2. How to run it

Copy the tools directory, not just the script: checks 9 and 10 call
`suspend-cycle.sh` and `venus-decode-probe.sh` from the script's own directory.

```sh
# on the dev box
scp -r devices/xiaomi-wayne/tools cheip@172.16.42.1:/tmp/wayne-tools

# on the phone, at its own console (the terminal app or serial), as root:
sudo sh /tmp/wayne-tools/post-flash-verify.sh --suspend

# over the cable, without a human at the phone:
sudo sh /tmp/wayne-tools/post-flash-verify.sh
```

Two runs, and they are not the same run:

| run | what it does | what it cannot do |
|---|---|---|
| at the console with `--suspend` | everything, including one real RTC-woken suspend cycle | — |
| over SSH (no `--suspend`) | everything else; the suspend preflight is validated only | check 9 reports SKIP, because a suspend test over SSH is a hard rule violation (SUSPEND.md) |

The whole pass is about 2-4 minutes; `--suspend` adds one alarm delay (30 s by
default) plus the resume.

Re-running is expected, not a problem: `--only 3,4,5` after an audio fix,
`--skip 9` when the phone is in your hand but you do not want it to sleep.

## 3. The checks, in order

| # | check | what it actually runs | PASS means |
|---|---|---|---|
| 1 | boot | `cat /proc/cmdline`; `dmesg \| grep -i -e 'pmOS-rd'` (every marker line starts with that tag); `mount_subpartitions` found/FAILED | a root source in the cmdline, ≥ 5 stage markers (a good boot has 9), `root+boot found` |
| 2 | mounts | `findmnt`, `blkid -L pmOS_root`, `blkid -L pmOS_boot`, UUID of the mounted `/` | both labels resolve, the mounted `/` is the `pmOS_root` filesystem, the cmdline UUID matches |
| 3 | audio | `amixer -c 0 cset name='PRI_MI2S_RX Audio Mixer MultiMedia1' 1`, read-back, `speaker-test -D hw:0,0 -t sine -f 440 -p 960 -b 3840 -l 1`, then `cset name='MultiMedia2 Mixer LPI_MI2S_TX_3' 1` and a re-read of the playback route | the card `X6X` exists, the route sets and reads back on, one speaker-test period plays, and the MM2 capture route leaves the speaker route **on** |
| 4 | capture | the mic chain (`MultiMedia2 Mixer LPI_MI2S_TX_3 1`, `Digital CIC1 MUX AMIC`, `Digital DEC1 MUX ADC1`), then `arecord -D hw:0,1 -f S16_LE -r 48000 -c 1 -d 2 -t raw` | 96000 samples and ≥ 20 distinct values |
| 5 | mic | the peak of that same capture | peak ≥ `--min-peak` (300 of 32768) |
| 6 | modem | `/sys/class/remoteproc/*/state`, `qmicli -d qrtr://0 --dms-get-operating-mode`, the IPA platform device, `/sys/class/net/rmnet*` | the modem rproc is `running` and qmicli answers `online` |
| 7 | bt | `btmgmt -i 0 info`, `hciconfig hci0`, plus the two boot-time appliers | either tool reports `0A:84:40:2D:2B:75` (case-insensitive) |
| 8 | cpufreq | `scaling_*` for policy0/policy1, the OSM dmesg lines, then a fixed integer loop at the floor cap and at the top cap on each cluster | the clock ratio between floor and top is ≥ 1.3 on both policies |
| 9 | suspend | `suspend-cycle.sh --dry-run`, or `--yes --delay 30` with `--suspend` | verdict `PASS` from the harness |
| 10 | venus | `venus-decode-probe.sh` (embedded 320x240 clip) | the probe exits 0 and the venus IRQ count moved |
| 11 | touch | reads `/dev/input/event3` (or the `nt36672a-ts` node) for 5 s while you touch the panel | at least one byte of input events arrives |

## 4. Expected result for the next build

Read this before the run, so a PASS and an expected OPEN are not confused.

| # | expected | why |
|---|---|---|
| 1 | PASS | the initramfs reroll (0001 + 0002, #88) is in this build; 9 markers and `root+boot found` are what it was written to print |
| 2 | PASS | the rootfs is flashed by label; a FAIL here means the flash procedure was not followed (BOOT-ROOT-UUID-MISMATCH.md) |
| 3 | PASS | the route fix is in this build and was measured on 2026-12-26 (speaker on, tone played) |
| 4 | PASS | the ADC has converted on every run since 2026-12-26 (171 distinct values, peak 84-108) |
| 5 | **OPEN** | the mic bias current path is not fixed yet — this build carries the *analysis* (#82), not the fix. Peak 6-189 has been measured on every route |
| 6 | PASS for the control plane, **OPEN** for data | qmicli answers `online` until the firmware asserts (~185 s); `rmnet_ipa0` needs IPA v2.6L, which mainline does not have |
| 7 | PASS | the address is derived per unit and applied at boot; `02:00:5D:5E:9C:D2` means the applier did not run |
| 8 | **FAIL is the expected result** unless 0022 merged and works | on 2026-12-25 both clusters sat at a fixed ~1379/~599 MHz at every cap; the ratio was 1.00 |
| 9 | SKIP over SSH, PASS at the console | `mem_sleep` is `[s2idle]` only. 0023 gives `rtc@6000` its `wakeup-source`, so this is the first build where the alarm should actually wake the phone; before it the harness could arm the alarm and never wake |
| 10 | unknown — first measurement | nothing has ever decoded through venus on this phone; exit 5 (success, no interrupt) is the interesting failure |
| 11 | PASS | `nt36672a-ts` on `event3` has delivered touch since the port |

So a clean run of this build is expected to be **exit 1** with check 8 failing
(if 0022 did not merge), or **exit 0** with checks 5 and 6 OPEN. An exit code
above 1 means something outside that expectation moved.

## 5. Reading the report

`/tmp/post-flash-verify-report.txt` is rewritten on every run and is the thing to
pull off the phone (the phone's `/tmp` is tmpfs — pull it before a reboot). The
full transcript goes to `/var/log/post-flash-verify/post-flash-verify-<ts>-<pid>.log`,
one file per run, never overwritten.

Report format, one line per check, in check order:

```
CHECK 3 audio PASS
CHECK 5 mic OPEN peak 20 < 300: the bias noise floor only - ...
RESULT checks=11 pass=8 open=2 skip=0 fail=1 exit=1
```

`RESULT` is the line to quote. `exit` is what the script returned: the number of
FAILed checks, plus OPEN when `--strict` was given.

| verdict | counts in the exit code | what it means |
|---|---|---|
| PASS | no | the check found what this build promises |
| FAIL | yes | a regression: this build made something worse |
| OPEN | only with `--strict` | a known-unfixed item the build does not promise (mic bias, IPA data) |
| SKIP | no | not runnable here: not root, no `--suspend`, tool missing, SSH session |

A SKIP is never a pass. If a check you needed skipped, the report line says why;
fix that reason and re-run `--only N`.

## 6. Expected values, check by check

### 1. boot

```
cmdline: console=tty0 pmos_boot_uuid=… pmos_root_uuid=… loglevel=4
  [pass] cmdline names a root source
  [pass] cmdline carries pmos_boot_uuid
  [pass] 9 stage markers (initramfs reroll is in the image)
  [pass] mount_subpartitions: root+boot found
```

The markers are written by `stage_mark()` (`initramfs/0001`) to `/dev/kmsg`, so
every one of them appears in `dmesg` as `[pmOS-rd] <text>`:

```
[    0.412345] [pmOS-rd] stage1: log up, cmdline parsed
[    3.020000] [pmOS-rd] mount_subpartitions: root+boot found (root=/dev/loop1p2 boot=/dev/loop1p1)
[    3.610000] [pmOS-rd] stage1: /boot mounted
```

A good boot prints nine: seven from `/init` (`log up`, `usb network up`,
`mount_subpartitions done`, `boot partition found`, `/boot mounted`,
`initramfs-extra extracted`, `/boot unmounted`) and two from
`mount_subpartitions()` (`start`, `root+boot found`). The script matches the
`[pmOS-rd]` tag and the older `… stage: … (t=Ns)` form, so a log from a build
before the reroll still parses. The two lines that matter most:

* `mount_subpartitions: root+boot found (root=… boot=…)` — the good outcome;
* `mount_subpartitions: FAILED after 10s` — the boot image and the rootfs
  disagree, or the block layer is wedged. That is a FAIL, and
  BOOT-ROOT-UUID-MISMATCH.md is the file to read.

`_oot=/dev/dm-0` in the cmdline is the known mangling of `root=`, recorded on
2026-12-24; the script notes it and does not fail on it.

### 2. mounts

```
  [pass] / is on /dev/loop1p2
  [pass] LABEL=pmOS_root resolves to /dev/loop1p2
  [pass] LABEL=pmOS_boot resolves to /dev/loop1p1
  [pass] the mounted / is the pmOS_root filesystem (UUID 70fc6b79-…)
  [pass] cmdline pmos_root_uuid matches the mounted root
```

Three distinct failures, three distinct meanings:

| finding | meaning |
|---|---|
| `no filesystem is labelled pmOS_root` | the initramfs `LABEL=` fallback cannot work on this image |
| `the mounted / (…) is not the pmOS_root filesystem (…)` | two filesystems claim the role; the flash wrote the wrong one |
| `cmdline pmos_root_uuid … != on-disk …` (OPEN) | the phone booted through the fallback: boot and `system` came from different builds. Fix by flashing both from one build |

`/boot` is compared only when it is a real mount point; in pmOS the initramfs
mounts it, unmounts it and userspace copies the files onto the rootfs, so a plain
directory with `vmlinuz*`/`initramfs*` in it is normal.

### 3. audio (the #79 property)

Control names are exact — `cset name=…`, spaces included. The one that matters
for this build:

```
amixer -c 0 cset name='PRI_MI2S_RX Audio Mixer MultiMedia1' 1
amixer -c 0 cset name='MultiMedia2 Mixer LPI_MI2S_TX_3' 1
amixer -c 0 cget name='PRI_MI2S_RX Audio Mixer MultiMedia1'   # must still be on
```

A front-end mixer takes one backend at a time, which is what broke the old image:
switching the capture route on the `MultiMedia1` front end switched
`PRI_MI2S_RX Audio Mixer MultiMedia1` back to `off` (AUDIO-ROUTES.md §11). The fix
moves capture to `MultiMedia2` and re-asserts the speaker last. If the re-read
shows `off`, the regression is back and the phone will boot silent.

The 440 Hz tone being **audible** is not something a script can judge: the check
prints `MANUAL:` and you record `tone audible: yes/no` in PROGRESS.md.

### 4 and 5. capture and mic

`hw:0,1` is the `LPI_MI2S_TX_3` front end — the internal mic's PCM. Two seconds at
48 kHz mono is **96000 samples**; the statistics are computed from the raw S16_LE
bytes (`od -td2`), the same method as MIC-SILENCE-ANALOG-PATH.md §2.

| measurement | value seen on 2026-12-26 | what the script concludes |
|---|---|---|
| 96000 samples, 171 distinct, mean ≈ 0.28 | a real noise floor | PASS: the ADC is converting |
| one distinct value (all zeros) | the path never ran | FAIL |
| peak 6-189 | noise floor with the mic unpolarised | OPEN: the bias current path (H1) |
| peak ≥ 300 | a real signal | PASS — this is the fix landing |

The threshold is `--min-peak`, default 300 of 32768 (≈ -40 dBFS peak). It is a
threshold, not a measurement of quality: a quiet room with a working mic still
clears it, and a dead mic never does.

### 6. modem

```
  [pass] remoteproc remoteproc1 (modem) is running
  [pass] qmicli: operating mode 'online'
  [pass] IPA platform device present: 14780000.ipa
  [open] no rmnet netdev: the data path is the IPA v2.6L gap (MODEM.md), control plane only
```

`qmicli -d qrtr://0 --dms-get-operating-mode` answers `'online'` while the modem
firmware is alive; it asserts about 185 s after boot (`ps_logging_helper.c:1043`),
after which the rproc reads `crashed` and the check fails. The script prints the
uptime with the check for exactly this reason: a FAIL at 200 s and a FAIL at 30 s
are different findings.

`rmnet_ipa0` is expected to be absent — sdm660 is IPA v2.6L and mainline has no
v2.x driver. That is OPEN, not FAIL, and ModemManager will keep reporting
"No modems were found" until it exists.

### 7. bt

```
  btmgmt -i 0 info: addr 0A:84:40:2D:2B:75
  hciconfig hci0: BD Address 0a:84:40:2d:2b:75
  [pass] controller address is 0A:84:40:2D:2B:75 (stable, derived per unit)
```

The address is derived from the eMMC serial (`0x0884402d`) plus the first two
bytes of `/etc/machine-id`, with the locally-administered bit set — it is stable
per unit and is **not** a factory address (BT-BD-ADDRESS.md §5). The comparison is
case-insensitive on purpose: `hciconfig` prints upper case and a case-sensitive
compare once reported a false failure.

| observed | meaning |
|---|---|
| `02:00:5D:5E:9C:D2` | the controller's default: `wayne-bt-addr.sh` did not run |
| any other wrong address | the applier ran but the derivation input changed (eMMC serial or machine-id) |
| `btmgmt`/`hciconfig` both missing | SKIP — the image lacks BlueZ tools |

The two extra findings (applier installed, `/etc/local.d` hook armed) are what
make the address survive the *next* boot; either one missing is OPEN.

### 8. cpufreq

```
  policy0: driver=cpufreq-dt max=1824000 cur=300000 rates=21
  policy1: driver=cpufreq-dt max=2342400 cur=300000 rates=28
  policy0: 30612244 iter/s at 300000 kHz (490 ms), 29411764 iter/s at 1824000 kHz (510 ms), ratio 0.96
  [fail] policy0: the clock does not move (x0.96): the cap is not honoured by the hardware
```

21 and 28 rates are the speedbin-1 tables (CPUFREQ.md). The ratio is measured with
a fixed integer loop (Park-Miller, one thread, pinned to a CPU of that policy)
because `scaling_cur_freq` follows the *request*, not the silicon — that is the
whole lesson of 2026-12-25, where sysfs reported every rate while both clusters
sat at ~1379 and ~599 MHz.

| ratio | meaning |
|---|---|
| ≥ 1.3 | the clock follows the cap: the OSM patch is doing its job |
| ≈ 1.0 | the cap is not honoured — the 2026-12-25 result; 0022 is not in the build or is not working |
| SKIP (loop < 200 ms) | the measurement could not be taken reliably; the log says why |

The caps are written only as root and are restored in the exit trap, including on
Ctrl-C. `--cpu-iter N` forces the loop length instead of calibrating it.

### 9. suspend

`suspend-cycle.sh --dry-run` validates the preflight and prints what would happen;
`--suspend` runs one real cycle and the check reports the harness verdict:

| verdict | check |
|---|---|
| PASS | the phone entered `mem` and came back on the RTC alarm |
| EARLY / FAIL / ANOMALY | FAIL — something else woke it, the kernel refused, or two suspends happened |
| ABORTED | FAIL — the write returned without a suspend attempt |
| refused by preflight | FAIL, with the blocker quoted |

A PASS here is "s2idle works", never "deep sleep is fixed" (SUSPEND-HARNESS.md).

The one thing this build changes underneath the harness is 0023: `rtc@6000` now
declares `wakeup-source`, so `rtc0/wakealarm` should both arm and wake. If the
harness reports `ABORTED` or the wake comes from something other than the alarm,
the patch is the first thing to look at, not the harness.

### 10. venus

Exit codes are the probe's own, and the check maps them 1:1:

| probe rc | check | meaning |
|---|---|---|
| 0 | PASS | hardware decode: the venus IRQ count moved |
| 2 | SKIP | the probe needs root and found no passwordless doas/sudo |
| 3 | FAIL | no decoder node: driver not bound, or `qcom/venus-4.4/venus.mdt` missing |
| 4 | FAIL | the decode command failed (format, busy node, ENOMEM) |
| 5 | FAIL | every tool exited 0 but no venus interrupt fired — a software fallback |

Exit 5 is the interesting one: it looks like success everywhere except in
`/proc/interrupts`. VENUS-BRINGUP-PLAN.md §4 has the silence-vs-error table.

### 11. touch

`/dev/input/event3` is `nt36672a-ts`. The script prints `TOUCH THE SCREEN NOW`,
reads the node for 5 s (`dd bs=16 count=32`, bounded by `timeout`) and counts the
bytes. Zero bytes means either nobody touched the panel or the digitizer delivers
nothing — touch the screen and re-run `--only 11` before believing the second.

## 7. After the run

Record, in one PROGRESS.md entry: the kernel string (`uname -r`), the `RESULT`
line verbatim, the `CHECK` lines that were not PASS, and the manual judgement
(tone audible from the speaker, and what the panel looked like during the touch
window). Attach the report file if anything failed.

Then the open items go where they belong: mic bias → MIC-SILENCE-ANALOG-PATH.md,
cpufreq → CPUFREQ.md, data path → MODEM.md, decode → VENUS-BRINGUP-PLAN.md. Do
not re-diagnose from scratch what those files already answer.

## 8. What the script will not do

* It does not judge whether the tone is audible, or whether the panel looks right.
* It does not test call audio: there is no `q6voice` in the tree, so there is no
  voice-call DAI to route (AUDIO-ROUTES.md §9, G2).
* It does not flash, mount, format or reboot anything, and it writes no partition.
  The only writes outside `/tmp` and the log directory are the cpufreq caps (put
  back) and mixer controls (left with the speaker route on).
* It does not retry. One attempt per check, one deadline per call.

## 9. Offline validation (what was actually run; the phone was not)

`sh -n` and `dash -n` are clean. `--self-test` runs the pure logic — the sample
statistics (silence, a tone, two-valued data, a missing file), the stage-marker
parser (`found` / `failed` / `none`), the case-insensitive address compare, the
status arithmetic and the report line format — 21 assertions, all passing.

Every branch that a fixture can reach was also driven end to end against a fake
sysfs and fake tools:

| fixture | result |
|---|---|
| cmdline + dmesg in the real `[pmOS-rd]` format, nine markers, `root+boot found` | check 1 PASS (nine markers, the markers listed) |
| labels resolving to the mounted root, UUIDs matching, `/boot` a plain directory | check 2 PASS |
| mixer that keeps the playback route on (the #79 fix) | check 3 PASS |
| mixer that switches the playback route off (the old behaviour) | check 3 FAIL — the regression detector works |
| a capture with 96000 samples and 41 distinct values | check 4 PASS, check 5 OPEN (peak 20) |
| `btmgmt`/`hciconfig` printing the derived address in mixed case | check 7 PASS |
| an empty `policy0`/`policy1` table with the cap written and restored | check 8 measures, restores the cap, and fails on a ratio of 0.96 |
| an SSH session with `--suspend` | check 9 SKIP, the suspend was not attempted |
| an event node with 512 bytes, and one with none | check 11 PASS, then FAIL |

Two false results were found and fixed this way: an unpinned loop that reported
20 000 000 iter/s and a **false PASS** on cpufreq when `taskset` failed, and a
`/boot` comparison that would have failed every image where `/boot` is a plain
directory. Both are why the loop now requires a 200 ms sample and why `/boot` is
compared only when it is a real mount point.

## 10. If the run is interrupted

The exit trap puts the cpufreq caps back, removes the work directory and releases
the lock, on `Ctrl-C` as well. If the phone dies mid-run (a suspend hang), the
log ends without the `RESULT` block: the last `== N. … ==` header is the check
that was running. Nothing in the run can damage the images on `p58`/`p61`; a
power cycle is always safe (SUSPEND-HARNESS.md, recovery plan).
