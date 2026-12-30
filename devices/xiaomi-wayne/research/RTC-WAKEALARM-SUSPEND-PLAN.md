# wayne RTC-wakealarm suspend/resume test plan

Target: Xiaomi Mi 6X (wayne, sdm660), mainline cheip-os image.
Goal: prove the kernel can enter `mem` suspend and come back once, on the PM660
RTC alarm, and that PR #87 (kernel 0023, `wakeup-source` on pm660 rtc@6000) is
actually present in the flashed DT.

Reference (canonical harness, in origin/main — NOT on the current
`docs/wayne-wedge-timeline-fix` worktree):
- tools: `devices/xiaomi-wayne/tools/suspend-cycle.sh` (one cycle, one attempt,
  verdict, lock file, log per run)
- doc:   `devices/xiaomi-wayne/research/SUSPEND-HARNESS.md`
- patch: `devices/xiaomi-wayne/kernel/0023-arm64-dts-qcom-pm660-rtc-wakeup-source.patch`
  (adds `wakeup-source;` to the `rtc@6000` node in `arch/arm64/boot/dts/qcom/pm660.dtsi`)

## PREREQUISITE — the flashed image must carry BOTH PR #85 and PR #87

The next flash must be built from `origin/main` (or a branch that contains the
merge commits `3d0d9f48` = PR #85 and `1374aa1c` = PR #87). A flash from a
branch without them lacks `suspend-cycle.sh` on the tree and the `wakeup-source`
property in the DTB — the test would silently test the wrong kernel.

## 0. On-device sanity: is the harness present and is 0023 in the DT?

    # image includes the harness file (tools/ files are NOT in the device pkg,
    # so it must be scp'd from the dev box; verify it made it):
    ls -l /tmp/suspend-cycle.sh

    # did the DTB actually get the 0023 wakeup-source property? (empty file /
    # 0-byte = property absent; a present non-empty node = present):
    find /proc/device-tree -name wakeup-source -path '*rtc*' 2>/dev/null
    # expected: a hit under the spmi/pmic rtc@6000 node, e.g.
    #   /proc/device-tree/soc/spmi@.../pmic@0/rtc@6000/wakeup-source
    # (the rtc@6000 node is the one with reg 0x6000/0x6100 and interrupt 0x61)

    # authoritative runtime signal — is rtc0 registered as a wakeup source?
    cat /sys/class/rtc/rtc0/device/power/wakeup   # expected: "enabled"

## 1. Copy the harness to the phone (from the dev box, over the USB gadget)

    scp devices/xiaomi-wayne/tools/suspend-cycle.sh cheip@172.16.42.1:/tmp/

## 2. Dry run ON THE PHONE — local console/serial, root, NEVER over SSH

    sudo sh /tmp/suspend-cycle.sh --dry-run --delay 60

Expected outcome of the dry run, with PR #87 present:
- `PREFLIGHT RESULT: 0 blocker(s)`
- the line   `[ok]   rtc0 is a registered wakeup source (.../device/power/wakeup=enabled)`
  (this replaces the pre-0023 warning
   `[warn] no .../device/power/wakeup: rtc0 is not registered as a wakeup source. ...`)
- `VERDICT: preflight clean, ready for a real run:`

The dry run writes nothing (no wakealarm, no suspend, no log, no mount).

If the dry run blocks on the modem (the common case — remoteproc1(modem) asserts
~185 s after boot and stays `crashed`), the harness is working correctly; the
modem is already dead, so nothing is lost by stopping it:

    echo stop > /sys/class/remoteproc/remoteproc1/state
    sudo sh /tmp/suspend-cycle.sh --dry-run --delay 60      # re-run until 0 blockers

(`--allow-crashed-rproc` exists for an experiment but makes the result
ambiguous — a freeze failure behind a dead modem cannot be attributed.)

## 3. The real run — one cycle, one attempt, RTC wake

Prerequisites: phone in hand, screen visible, charger plugged in or battery
> 25 %, nothing unsaved, a way to press the power button, a local console.

    sudo sh /tmp/suspend-cycle.sh --yes --delay 60

Fixed order inside the tool (never skipped, never reordered):
preflight → record before-state + `sync` → arm `/sys/class/rtc/rtc0/wakealarm`
(`echo 0` then `echo +60`) → `echo mem > /sys/power/state` (blocks until the
phone resumes) → record after-state → verdict.

Expected console/log sequence:
    suspend-cycle: wakealarm armed at <rtc-epoch> (RTC), suspend in 60s
    SUSPENDING-NOW <utc> epoch=<epoch>
    <screen goes dark; ~60 s later the phone comes back>
    AFTER-RESUME epoch=<epoch> elapsed=61s write_rc=0
    ================ RESULT ================
    kernel           7.2.15-sdm660
    mem_sleep        [s2idle]
    suspend_stats    success 0 -> 1   fail 0 -> 0
    wall clock       61s out (alarm at +60s)
    wakealarm after  0
    verdict          PASS
    log              /var/log/suspend-cycle/suspend-cycle-<ts>-<pid>.log
    ========================================

Kernel log shows the two lines that make it a real cycle:
    PM: suspend entry (s2idle)
    PM: suspend exit

## PASS / FAIL

The harness's own verdict logic (from `classify()`), with `SLACK=10`:

| verdict | exit | condition (from suspend_stats delta) | meaning |
|---|---|---|---|
| PASS | 0 | fail delta == 0, success delta == 1, elapsed >= (delay - 10) | one suspend, one resume, ~on time |
| EARLY | 1 | fail delta == 0, success delta == 1, elapsed <  (delay - 10) | resumed before the alarm: another wakeup source — RTC path unproven |
| ABORTED | 2 | success delta == 0 | write returned, no attempt recorded: kernel refused before freezing (failed_freeze/failed_prepare, pending wakeup event) |
| FAIL | 1 | fail delta > 0 | last_failed_dev / last_failed_step name the device that said no |
| ANOMALY | 1 | success delta > 1 | something else suspended too; re-run on a quiet system |

The test plan for THIS task:
- **PASS** — verdict PASS (exit 0) AND
  `cat /sys/class/rtc/rtc0/device/power/wakeup` == `enabled`
  (the preflight `[ok] rtc0 is a registered wakeup source` line), AND
  `success: 1`, `fail: 0`, all `failed_*` == 0 in `/sys/kernel/debug/suspend_stats`,
  AND `wakealarm` reads back `0` (one-shot, disarmed by firing), AND
  `dmesg` shows `PM: suspend entry (s2idle)` then `PM: suspend exit`.
- **PASS WITH CAVEAT** — verdict PASS but `rtc0` wakeup is `disabled` or the
  `device/power/wakeup` file is absent. s2idle works and the phone woke on the
  alarm (any interrupt exits s2idle), but the 0023 `wakeup-source` either did
  not land in the flashed DT or rtc-pm8xxx does not gate on it. Record the
  preflight line verbatim; this is exactly the evidence the deep-state work
  (PSCI power domains) needs, not a suspend failure.
- **FAIL** — any other verdict (EARLY/ABORTED/FAIL/ANOMALY), or a hang
  (the script's last line `suspend-cycle: done.` never appears).

Report, always: the `RESULT` block verbatim, `mem_sleep` value (still `[s2idle]`
— a PASS is "s2idle works", NEVER "deep sleep fixed"), the preflight wakeup
line, and `suspend_stats` before/after. One PROGRESS.md entry.

## If the phone does not resume (read before running)

1. Wait up to `--delay` + 60 s (an s2idle resume can take seconds).
2. Is it hung or just dark? Screen black is NOT a hang here. If it answers on
   the USB gadget (`ip route get 172.16.42.1` on the PC, then SSH), it resumed —
   fix the panel in this order (DEBUG-RUNBOOK.md):
       echo 0    > /sys/class/graphics/fb0/blank        # the write that unblanks
       echo 0    > /sys/class/backlight/backlight/bl_power
       echo 2000 > /sys/class/backlight/backlight/brightness
       printf ' ' > /dev/tty0
       rc-service cheip-shell restart
3. Really hung (nothing answers): hold Power ~10 s (PMIC hardware reset), then
   ~20 s, then power on normally. Loses nothing — suspend never writes to
   storage; rootfs (p61) and boot (p58) are untouched.
4. After a forced power cycle, the log tells you which marker is missing:
       tail -n 20 /var/log/suspend-cycle/suspend-cycle-*.log
       grep -c SUSPENDING-NOW <log>   # 1 = armed
       grep -c AFTER-RESUME     <log>   # 0 = the write never returned: a real hang
   There is no ramoops/pstore node in this tree, so nothing else survives.
5. NEVER "fix" a resume failure with `fastboot erase` / `-w` / `format`, a
   userdata write, or a boot/rootfs reflash. No data wipe. Compare against the
   boot backup (`/root/boot-backups/`) if the phone also fails a cold boot.
6. Do not leave a hung phone overnight (no watchdog; ~330 mA standby drains the
   pack flat) — that is why `--min-battery 25` and the 600 s delay cap exist.

## Known risks, in the order they bite

1. RTC not a wakeup source — this is what PR #87 fixes; the harness preflight
   and dry run surface it (warn vs `[ok]`).
2. No watchdog node — a hung suspend never self-reboots; a human must hold the
   power button. Harness refuses SSH by default and caps delay at 600 s.
3. Crashed modem rproc — refused by preflight on purpose.
4. Reboot-to-logo / memcg wedge (`drain_all_stock` before `wb_memcg_offline`) —
   re-check `grep drain_all_stock mm/memcontrol.c` on the 7.2.15 tree before a
   suspend soak; a wedged reboot looks exactly like a resume failure.
5. No touch wake — the touchscreen has no `wakeup-source`; only the power key
   and the RTC can wake it.
