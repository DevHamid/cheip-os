# Suspend harness — one cycle, RTC wake, suspend_stats

`tools/suspend-cycle.sh`, for wayne (Xiaomi Mi 6X) on the mainline image.

The question this answers is small and exact: **can this kernel enter `mem`
suspend and come back on the PM660 RTC alarm, once, cleanly?** The phone has
never recorded an attempt — `suspend_stats` was `success: 0 / fail: 0` on
2026-12-22 and `mem_sleep` is `[s2idle]` only (SUSPEND.md). So the first real
result on the phone is the interesting one, and it needs a harness that leaves
evidence even if the phone never comes back.

## What it proves, and what it does not

| It proves | It does not prove |
| --- | --- |
| the kernel entered `mem` and returned (one `success` counter) | that deep sleep exists — `mem_sleep` stays `[s2idle]`, which is suspend-to-idle |
| the wake came from the RTC alarm, not from something else | that the overnight drain is fixed, or anything about mA |
| which device refuses suspend, when it refuses (`last_failed_dev`, `last_failed_step`) | that a resume that hung once will not hang again |

Reporting rule from SUSPEND.md still applies: a PASS is "s2idle works", never
"deep sleep fixed".

## The tool

    devices/xiaomi-wayne/tools/suspend-cycle.sh

    sh tools/suspend-cycle.sh --dry-run [--delay 60]   # validate, never suspends
    sudo sh tools/suspend-cycle.sh --yes [--delay 60]  # one cycle, one attempt
    sh tools/suspend-cycle.sh --self-test              # offline logic test

Options: `--delay N` (5..600 s, default 60), `--out DIR` (default
`/var/log/suspend-cycle`), `--min-battery PCT` (default 25), `--allow-remote`
(allow an SSH session; only when you are holding the phone), `--allow-crashed-rproc`,
`--root DIR` (fixture only — a real run refuses any `--root` other than `/`).

Exit codes: `0` PASS (or a clean dry-run / self-test), `1` FAIL or EARLY,
`2` refused by preflight or ABORTED, `3` usage error.

It supersedes the older `tools/suspend_test.sh`, which arms the alarm and
suspends with no preflight, no lock, no verdict and no SSH guard. Keep
`suspend_test.sh` for its read-only capability report; use `suspend-cycle.sh`
for anything that actually suspends.

Fixed order, never skipped: **preflight → record before-state (synced to disk)
→ arm the alarm → `echo mem` → record after-state → verdict.** One attempt per
invocation; there is no retry loop and no polling loop anywhere in the script.

## Offline validation (this is what was run; the phone was not)

`--self-test` builds a throwaway sysfs fixture in `$TMPDIR`, runs the same
preflight against it, and checks the verdict logic:

    $ sh tools/suspend-cycle.sh --self-test
    == classify (verdict logic) ==
    PASS classify PASS
    PASS classify EARLY
    PASS classify ABORTED
    PASS classify FAIL
    PASS classify ANOMALY
    == preflight against a fixture ==
    PASS clean fixture: 0 blockers
    PASS preflight wrote nothing to wakealarm
    PASS no mem in state -> refused
    PASS crashed rproc -> refused
    PASS crashed rproc + --allow-crashed-rproc -> allowed
    PASS missing wakealarm -> refused
    PASS garbage suspend_stats -> refused
    PASS 10% battery -> refused
    == dry run against the fixture ==
    PASS dry run on clean fixture exits 0
    PASS dry run says so
    PASS dry run prints the suspend command
    PASS dry run left wakealarm alone

`sh -n` and `dash -n` are clean. The real-run path was exercised end to end
against the same fixture (a plain file cannot suspend), which produced a
complete log with the `PRE-SUSPEND`/`AFTER-RESUME` markers and the verdict
`ABORTED`, exit 2 — i.e. the script terminates, reports and cleans up its lock.
That is a code-path test, not a device result.

## Step 1 — dry run on the phone (do this first)

Copy the script to the phone first (it is POSIX `sh`, needs only `awk` and
`dmesg`; nothing else from the repo):

    # on the dev box, over the PC hop / USB gadget
    scp devices/xiaomi-wayne/tools/suspend-cycle.sh cheip@172.16.42.1:/tmp/

Then, on the phone's own console, as root — the terminal app or a local serial
console, **not** over SSH:

    sudo sh /tmp/suspend-cycle.sh --dry-run --delay 60

Expected shape (this exact output came from the fixture; paths are the same
without the prefix):

    suspend-cycle: DRY RUN - nothing is written, nothing is suspended
    uname: 7.2.15-sdm660
    PREFLIGHT (root=/)
      [ok]      /sys/power/state offers mem (freeze mem disk)
      [note]    mem_sleep=[s2idle] -> 'mem' is suspend-to-idle, NOT deep sleep (SUSPEND.md)
      [ok]      /sys/kernel/debug/suspend_stats readable (success 0, fail 0)
      [ok]      /sys/class/rtc/rtc0/wakealarm exists (currently '0')
      [ok]      /sys/class/rtc/rtc0/wakealarm writable
      [warn]    no /sys/class/rtc/rtc0/device/power/wakeup: rtc0 is not registered as a wakeup source. ...
      [ok]      no crashed remoteproc
      [ok]      battery at 78%
      [ok]      panel unblanked (fb0/blank=0)
    PREFLIGHT RESULT: 0 blocker(s)

    WOULD DO, in this order:
      1. create /var/log/suspend-cycle/suspend-cycle-<timestamp>-<pid>.log
      2. echo 0 > /sys/class/rtc/rtc0/wakealarm ; echo +60 > /sys/class/rtc/rtc0/wakealarm
      3. echo mem > /sys/power/state   <-- the phone suspends here
      4. on return: /sys/kernel/debug/suspend_stats, ... -> same log
      5. verdict from the suspend_stats delta, exit 0/1/2

    NOT DONE IN A DRY RUN: no wakealarm write, no suspend, no mount, no log file.
    VERDICT: preflight clean, ready for a real run:

A dry run writes nothing: no wakealarm, no suspend, no log, no mount.

**On the current image the first dry run will most likely stop on the
remoteproc check**, because the modem asserts ~185 s after boot and stays
`crashed` (MODEM.md). That is the harness working:

      [blocked] crashed remoteproc: remoteproc1(modem) - stop it first
                (echo stop > /sys/class/remoteproc/<n>/state; the modem is already
                dead, see MODEM.md) or pass --allow-crashed-rproc

Stop the crashed rproc (it is already dead, nothing is lost), re-run the dry
run, and only then go on. `--allow-crashed-rproc` exists for an experiment, but
a failed freeze behind a crashed modem cannot be attributed, so the result would
be ambiguous.

## Step 2 — the real run

Prerequisites, in plain words: phone in your hand, screen visible, charger
plugged in or battery above 25 %, nothing unsaved, and a way to press the power
button.

    sudo sh /tmp/suspend-cycle.sh --yes --delay 60

What you should see on the console, and then in the log:

    suspend-cycle: wakealarm armed at 1798262460 (RTC), suspend in 60s
    SUSPENDING-NOW 2026-12-26T18:04:12Z epoch=1798262400
    <the screen goes dark; ~60 s later the phone comes back>
    AFTER-RESUME epoch=1798262461 elapsed=61s write_rc=0

    ================ RESULT ================
    kernel           7.2.15-sdm660
    mem_sleep        [s2idle]
    suspend_stats    success 0 -> 1   fail 0 -> 0
    wall clock       61s out (alarm at +60s)
    wakealarm after  0
    verdict          PASS
    log              /var/log/suspend-cycle/suspend-cycle-...-....log
    ========================================

and in the kernel log, the two lines that make it a real cycle:

    PM: suspend entry (s2idle)
    ...
    PM: suspend exit

`suspend_stats` afterwards: `success: 1`, `fail: 0`, every `failed_*` at 0.
`wakealarm` reads back `0` because the alarm is one-shot and disarms itself when
it fires.

## Reading the verdict

| verdict | exit | meaning | what it means for the port |
| --- | --- | --- | --- |
| `PASS` | 0 | exactly one suspend, one resume, out for about `--delay` | s2idle works; `mem_sleep` is still `[s2idle]`, so not deep sleep |
| `EARLY` | 1 | one suspend succeeded but it came back well before the alarm | something else resumed it (USB, power key, a wakeup IRQ): the RTC wake path is unproven — read the `wakeup_sources` block |
| `ABORTED` | 2 | the write returned, no attempt recorded | the kernel refused before freezing: pending wakeup event, or `failed_freeze`/`failed_prepare` |
| `FAIL` | 1 | `fail` went up | `last_failed_dev` / `last_failed_step` name the device that said no |
| `ANOMALY` | 1 | more than one success in the window | something else suspended too; re-run on a quiet system |

Pressing the power key while it is dark is a legitimate experiment: if the
phone comes back on the key but not on the alarm, the verdict is `EARLY` and the
answer is "s2idle works, the RTC alarm does not wake it" — which is exactly the
DT gap in `research/suspend-standby-audit.md` §3 (`rtc@6000` has no
`wakeup-source`).

## The log, and what survives a hang

`/var/log/suspend-cycle/suspend-cycle-<ts>-<pid>.log`, one file per run, never
overwritten. Structure, in order: preflight as it looked just before arming →
kernel/cmdline/mem_sleep → RTC vs system clock delta → remoteproc states →
`suspend_stats` before → dmesg tail before → `wakeup_sources` → `PRE-SUSPEND`
marker → (arm) → `SUSPENDING-NOW` → `AFTER-RESUME` → `suspend_stats` after →
dmesg `PM:` lines → RESULT block.

The before-state is `sync`ed before the alarm is armed, so it is on disk even if
the phone hangs. **There is no ramoops/pstore node in this tree** (no `ramoops`
in `devices/xiaomi-wayne/kernel/*.patch`), so nothing else survives a hang. After
a forced power cycle:

    tail -n 20 /var/log/suspend-cycle/suspend-cycle-*.log
    grep -c SUSPENDING-NOW  <log>    # 1
    grep -c AFTER-RESUME    <log>    # 0  => the write never returned: a real hang

## Recovery plan if the phone does not resume

Read this before the run, not after.

**1. Wait.** Up to the `--delay` plus 60 s. An s2idle resume can take seconds, and
the console has to come back before the script can print anything.

**2. Is it hung, or just dark?** The screen going black is not a hang on this
phone. Check, in this order:

- Does the phone answer on the USB gadget (`ip route get 172.16.42.1` on the PC,
  then SSH over the PC hop)? If it answers, it **resumed** — it is the panel.
- Then the panel, in this exact order (DEBUG-RUNBOOK.md, "The screen is black
  but the phone answers"):

      echo 0 > /sys/class/graphics/fb0/blank        # the write that actually unblanks
      echo 0    > /sys/class/backlight/backlight/bl_power
      echo 2000 > /sys/class/backlight/backlight/brightness
      printf ' ' > /dev/tty0                        # reset the console blank timer
      rc-service cheip-shell restart

  `bl_power` and `brightness` alone do nothing while `fb0/blank` is 4.

**3. Really hung (nothing answers, screen stays dark):** hold **Power for ~10 s**
— the PMIC does a hardware reset; if that does nothing, hold ~20 s. Then power
on normally. This loses nothing: suspend never writes to storage, and the rootfs
(p61) and boot (p58) are untouched by a power cycle.

**4. After the forced power cycle,** read the log as above and record which
marker is missing. That difference — "armed, never suspended" vs "suspended,
never resumed" — is the whole result.

### What is safe, and what is not

Safe: waiting, the panel sequence above, a long-press power cycle, a normal
reboot, re-running the harness once the phone is up, pulling the USB cable.

Not safe, and not a fix for this: `fastboot erase`/`fastboot -w`/`fastboot
format`, writing `userdata`, re-flashing the rootfs, or re-flashing `boot` to
"repair" a resume failure. **Never a data wipe.** A suspend hang says nothing
about the images on p58/p61; if the phone also fails a normal cold boot, that is
a different problem and the boot backup (`/root/boot-backups/`) is the thing to
compare against — not a wipe.

Do not leave a hung phone overnight: with no watchdog it sits at the measured
standby baseline (~330 mA, SUSPEND.md) and drains the pack flat. Charge it before
the test for the same reason (`--min-battery 25` refuses below that).

## Known risks, in the order they will bite

1. **The RTC may not be a wakeup source.** `rtc@6000` in `pm660.dtsi` has no
   `wakeup-source` property (audit §3), so the alarm can be armed and the phone
   may still never wake. The harness warns about this in preflight and in the
   dry run; it cannot fix it. If the run ends in a hang, this is the first
   hypothesis — not a broken suspend.
2. **No watchdog node** in `pm660.dtsi`/`pm660l.dtsi`/`sdm630.dtsi`, so a hung
   suspend never reboots itself. A human must be at the phone. That is why the
   harness refuses an SSH session by default and why the delay is capped at
   600 s.
3. **Crashed modem rproc** (asserts ~185 s after boot, IPA transaction
   timeouts). Refused by preflight on purpose: a freeze failure behind a dead
   modem cannot be attributed.
4. **Reboot-to-logo / memcg wedge** (project memory: `drain_all_stock(memcg)`
   before `wb_memcg_offline()`). On wayne's 7.2.15 tree this must be re-checked
   (`grep drain_all_stock mm/memcontrol.c`) before a suspend soak, because a
   wedged reboot after a suspend test looks exactly like a resume failure.
5. **No touch wake**: the touchscreen has no `wakeup-source` either, so tapping
   the panel will not wake it. The power key and the RTC are the only candidates.

## What to record afterwards

One PROGRESS.md entry with: kernel string, `--delay`, the RESULT block verbatim,
the `PM: suspend entry/exit` lines, and `suspend_stats` before/after. If it hung:
the log tail, which marker is missing, how long the power button was held, and
whether the phone came back on the power key (EARLY) or not at all.
