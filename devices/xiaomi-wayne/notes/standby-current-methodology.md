# Standby-current measurement methodology — wayne (Mi 6X)

How a suspend-current number is obtained on wayne, what has to be true before
it means anything, and where the result is recorded. This page defines the
method only; the measurement itself is executed by task **`t_4cfa5b49`**
(see "Handoff" at the end). Existing figures quoted below are the measured
2026-12-25 baseline from `SUSPEND.md`, not new readings.

## 1. Precondition — the device must reach `mem` suspend cleanly

A current sample taken while the phone is only screen-off idle is **not**
suspend current. Before any suspend-current sample is taken, the kernel must
show a clean `mem` suspend/resume cycle on this boot:

- `/sys/kernel/debug/suspend_stats`: `success` increments by at least 1 and
  `fail` does **not** increment (`last_failed_dev`, `last_failed_errno`,
  `last_failed_step` remain empty/unchanged). Snapshot the file immediately
  before and after the cycle and diff the two.
- The wake source is the RTC alarm: arm `+60` s on
  `/sys/class/rtc/rtc0/wakealarm`, write `mem` to `/sys/power/state`, and the
  RTC fires within 60 s ± 10 s with the device back in userspace.
- `/proc/uptime` is monotonic across the cycle (no reboot), and the panel and
  USB-ECM link are alive afterwards.
- No `D`-state task and no crashed remoteproc at the time of the attempt.
  Both have blocked suspend on this board before: a `sh` stuck in
  `ath10k_snoc_remove` produced `Freezing user space processes failed`
  (2026-12-21, `PROGRESS.md`), and a modem firmware assert leaves a kworker
  in `ipa_cmd_pipeline_clear_wait` (`remoteproc1 = crashed`). Check
  `cat /sys/class/remoteproc/*/state` and `ps` for `D` state first.

Evidence of how this precondition is reached and captured:
`SUSPEND.md`, `research/suspend-standby-audit.md`, and the harness in
`notes/suspend-test.md` (`tools/suspend_test.sh`, `tools/suspend_stats.py`).
On the current record the handset has **not yet shown a clean `mem` cycle**:
`/sys/power/mem_sleep` is `[s2idle]` only, the last checked `suspend_stats`
was `success: 0 fail: 0`, and the earlier attempts were aborted freezes
(`fail` counted, `success` stayed 0). If the precondition fails, the run stops
here and records `last_failed_*`; it does not proceed to a current number.

Never test suspend over the network link: a resume that does not come back
needs a physical power button. Run the suspend cycle on a local
console/serial path only.

## 2. Measurement methodology

**Instrument / power rail.** The only real battery-current source on this
board is the PMI8998 fuel gauge exposed as `/sys/class/power_supply/qcom-battery`
(`pmi8998_fg.c`, `CONFIG_BATTERY_PMI8998_FG=m`): `current_now` in µA
(negative = pack discharging), with `voltage_now` (µV), `capacity` (%),
`temp`, `status`. Do **not** use `pm660-charger/current_now` — that is the USB
input current (`qcom_smbx.c`), not the pack. With the fuel gauge absent the
board has no usable instrument and the measurement cannot run.

**Power state.** Screen off (`/sys/class/backlight/backlight/bl_power = 4`,
`/run/cheip-screen-off` present; the backlight path is board-specific and the
script does not touch it) and charger input suspended — the USB-ECM management
link stays up and the pack supplies the system:

    echo force-discharge > /sys/class/power_supply/pm660-charger/charge_behaviour

or physically unplug (the bundled `tools/standby-current.sh` refuses to start
when `pm660-charger/online = 1`). Note that the panel still scans out in
video mode on this driver (`fb0/blank` not writable), so even this state is
not a display-off deep idle; the measured 2026-12-25 number includes it.

**Sampling interval and length.** Two documented shapes exist, both using the
same node:

- `tools/standby-current.sh`: `qcom-battery/current_now` every 30 s for
  10 min (20 samples), one log line per sample
  `epoch_s elapsed_s current_now_uA voltage_now_uV capacity_pct`, with
  `suspend_stats` and `/proc/uptime` logged before and after and min/max/avg
  printed at the end.
- the manual 2026-12-25 windows in `SUSPEND.md`: 5–15 s spacing, 95–96
  samples per arm, reporting mean/median/min/max/sd, not a single smoothed
  read.

Use 30 s spacing for a suspend-current run (same protocol as the interim
measurement so numbers stay comparable). Report raw samples plus mean,
median, min, max, sd and n.

**Warm-up / settle.** After screen-off, after a charger-state change, and
after a resume, let the device quiesce before the window: discard the initial
samples until load average has settled and two consecutive 30 s intervals
agree within the fuel-gauge noise, and confirm no wakeup source is active
(`/sys/kernel/debug/wakeup_sources`) and no task is in `D` state. Do not
sample immediately after the resume transition. The 2026-12-25 windows were
taken at load ~0.17–0.19.

**Telling suspend current from idle.** Idle (screen off, charger suspended,
cpuidle running) keeps `suspend_stats` flat, shows per-CPU retention usage
rising in `/sys/devices/system/cpu/cpu*/cpuidle/state*/usage`, and produced
**~330 mA** on this board (mean −340/−342 mA, median −331, spread
−476..−326, sd 21–28). Suspend is identified by the *precondition* evidence
around the window, not by a small current drop: `suspend_stats.success`
increases by ≥1, `fail` stays flat, the RTC wake fires on time, and
`/proc/uptime` advances across the gap with no reboot. For an idle-baseline
window, `suspend_stats` must stay unchanged; for a suspend window, it must
increment. Always log both snapshots so the distinction is auditable.

**Expected ballpark.** For this platform the measured screen-off idle baseline
is **~330 mA** (`SUSPEND.md`, 2026-12-25). The actual `mem`-suspend current
for wayne is **unknown** — no clean suspend cycle has been measured on this
handset yet. Reference only: LKML reports a Moto X4 (SDM630, same SoC family)
dropping from 277 mA to ~117 mA once cluster states were added; wayne does
not currently sit in that range and must not be assumed to reach it. Record
what is measured, not the reference.

## 3. Pass/fail thresholds and recording

**Precondition gate (pass/fail):**

- PASS: `suspend_stats.success` +≥1, `fail` delta 0, no `last_failed_*`
  detail, RTC wakealarm fired within 60 s ± 10 s, device returned to userspace,
  `/proc/uptime` monotonic, panel and USB-ECM alive.
- FAIL: any `fail` increment, missing wake, reboot or non-monotonic uptime,
  or a `D`-state task / crashed remoteproc at attempt time. Record the
  `last_failed_dev`/`errno`/`step` and stop; no current number is claimed.

**Measurement validity gate:**

- PASS: root shell, `qcom-battery` present and readable, charger not
  charging (`online = 0` or `force-discharge` accepted), screen off
  (`bl_power = 4`), ≥20 samples over the window, `suspend_stats` before/after
  logged and consistent with the window kind (unchanged for idle, success
  incremented for suspend).
- FAIL: any missing precondition, missing node, or a window torn by another
  worker's reboot/flash (uptime reset/log truncated) — mark the run invalid
  and repeat; do not smooth over it.

**Current threshold.** No numeric pass threshold has been agreed for wayne
suspend current (unknown until the first clean cycle). Until then: report the
raw distribution, compare the mean against the ~330 mA idle baseline and the
~117 mA SDM630 reference, and treat a difference inside the fuel-gauge noise
band (observed sd 21–28 mA; a 2 mA delta was called "inside noise") as no
change. A result is only called an improvement when it clears that band and
the precondition gate passed.

**How results are recorded.** Raw samples and both `suspend_stats` /
`/proc/uptime` snapshots stay in the task workspace and are committed under
`devices/xiaomi-wayne/evidence/` when quoted; the written result goes in
`SUSPEND.md` (standby-current section) with the kernel line, serial/identity
gate, date, sample count, mean/median/min/max/sd, usage deltas, and the soak/
resume outcome, plus a short `PROGRESS.md` entry at the end with the CI run
number and evidence path. Documentation edits are committed directly (no
patch numbering). Report the raw before/after pair and any failed/torn window
plainly; never fabricate or smooth a number.

## 4. Handoff — task `t_4cfa5b49`

The measurement defined above is executed by **task `t_4cfa5b49`** ("Measure
before/after standby current without cpuidle.off=1 and document it"; on the
`linux-wayne-mainline` board, workspace `t_4cfa5b49`). That card is the
follow-up that runs the live suspend-current measurement and records the
result; this card only documents the methodology and does **not** execute the
measurement. Its existing 2026-12-25 before/after result (cpuidle.off=1
removed) is the ~330 mA idle baseline quoted above; the suspend-current pass
must satisfy the precondition gate first. If the suspend cycle is still not
clean when `t_4cfa5b49` runs, it records the failed suspend and the board
stays on the idle baseline rather than claiming a suspend number.
