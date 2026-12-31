# Suspend and standby on wayne

What the phone does when it is idle, measured rather than assumed.

## Observations (2026-12-22, kernel 7.2.15-sdm660)

```
# cat /sys/power/mem_sleep
[s2idle]
# cat /sys/power/state
freeze mem disk
# cat /sys/kernel/debug/suspend_stats
success: 0
fail: 0
failed_freeze: 0
failed_prepare: 0
```

- The kernel offers **`s2idle` only**; there is no `deep` entry in `mem_sleep`.
- `suspend_stats` is all zero: **the phone has never recorded a suspend attempt**,
  so there is no failing suspend to debug yet - the state simply is not used.
- Idle cost while Android is frozen: 1,536,488 -> 1,537,162 interrupts in 20 s
  (`/proc/interrupts`), i.e. ~34 IRQs/s, with `system_server` still the top
  process at 335 MB RSS. With Android awake the same count rose 13,910 in 60 s
  (~232 IRQs/s).
- `remoteproc0=crashed` (the modem, see MODEM.md), `remoteproc1`/`remoteproc2`
  (ADSP, CDSP) `running`.

## Inference (unproven)

A `deep` sleep state on this SoC needs a PSCI/system-sleep description in the
DT plus firmware that supports it. Nothing in the current tree provides one, so
the kernel correctly advertises s2idle and nothing in userspace can enter a
deep state. That is a **kernel-side gap**, not a missing config toggle: the
running config already has `CONFIG_SUSPEND`, `CONFIG_PM_SLEEP`,
`CONFIG_PM_GENERIC_DOMAINS`, `CONFIG_CPU_IDLE`, `CONFIG_ARM_PSCI_CPUIDLE`,
`CONFIG_QCOM_RPMH` and `CONFIG_QCOM_RPMHPD`, and the only cpuidle driver in
use is `psci_idle` with WFI and retention states.

Not proven: that the overnight drain is caused by this. Android doing work
(`kcompactd0` at 13 % CPU with Android awake) and the Wi-Fi retry loop (see
WIFI.md) are credible contributors and both are measured, but neither is
demonstrated to block s2idle.

## What to do next, in this order

1. **Measure the drain before changing anything.** Screen off, Wi-Fi known
   good, note `/sys/class/power_supply/*/capacity` and `/proc/uptime` at t0 and
   after an hour; subtract the IRQ counter delta. This is reversible and needs
   no kernel work.
2. **Fix the Wi-Fi retry loop** (WIFI.md). A radio that keeps failing
   `qmi config: -110` is awake work for nothing.
3. **Then** the kernel question: whether SDM660 firmware supports a real deep
   state at all. Do not add a guessed DT suspend state and do not attempt
   suspend remotely - a resume that does not come back needs a physical
   power cycle.

## Rules

- Never test suspend over the network link. If a suspend hangs, the phone needs
  someone to hold the power button, and there is no remote recovery path.
- `s2idle` is not deep sleep. Do not report battery work as "deep sleep fixed"
  while `mem_sleep` still shows `[s2idle]`.

## Standby current — `cpuidle.off=1` removed (2026-12-25)

Change: `cpuidle.off=1` removed from the device cmdline (port cmdline change,
no patch number — committed directly per the documentation rule). The image
keeps only WFI + retention idle states per CPU (`cpu-sleep-0-0`/`cpu-sleep-1-0`);
the power-collapse states are absent from the DT (that is the separate
PSCI-power-domain task).

CI run number: measured boot = kernel 7.2.15-sdm660 #3-xiaomi-wayne, built
Thu Dec 24 22:59:32 UTC 2026, serial 884402d; its boot-header kernel payload
matches CI run 51677927038 (port-images.yml, branch dbg-pstore/t_85d29e47,
success) byte-for-byte (kernel payload sha256 compared on the running image).
The same change — cmdline without `cpuidle.off=1`, DT retention-only — was
verified earlier in CI runs 49794779269 / 50973140600 (branch
t_d24f4a9c-idle-cmdline, parent card t_d24f4a9c).

dmesg evidence (screen-off boot, same image):

	dmesg | grep -iE "psci|cpuidle"
	[    0.000000] psci: probing for conduit method from DT.
	[    0.000000] psci: PSCIv1.0 detected in firmware.
	[    0.000000] psci: Using standard PSCI v0.2 function IDs
	[    0.000000] psci: MIGRATE_INFO_TYPE not supported.
	[    0.000000] psci: SMC Calling Convention v1.0
	[    0.000000] psci: OSI mode supported.
	[    0.000000] psci: [Firmware Bug]: failed to set PC mode: -3
	[    0.048560] cpuidle: using governor menu
No "failed to create CPU PM domains"; no power-collapse states; governor menu.
/sys/power/mem_sleep = [s2idle]; suspend_stats success:0 fail:0 (suspend never
attempted on this boot).

Measurement method:
- Screen off: backlight 0, bl_power 1, re-asserted every sample (fb0/blank not
  writable on this driver — the panel stays in video-mode scanout).
- Charger input suspended: `echo force-discharge >
  /sys/class/power_supply/pm660-charger/charge_behaviour` (the USB-ECM
  management link stays up; the pack supplies the system).
- qcom-battery/current_now (+ voltage_now) sampled repeatedly over stable
  windows (5-15 s spacing); report mean/median/min/max/sd, not a smoothed
  single read. raw samples are in the task workspace (ab2.log/ab3.log).
- `state*/usage` counters read before and after each window to prove states
  are entered, not merely present: with states enabled, cpu-sleep-0-0/1-0 usage
  rose ~20-35k per window (retention entered, usage flat at 0 when disabled);
  WFI usage rose where retention was disabled.

Raw numbers (current_now, negative = pack discharging):

	mode                          n    mean   median   min       max     sd     load
	cpuidle.off=1 equivalent      95   -340   -331     -476      -326    28     0.19
	(retention disabled, WFI only)                                              3
	cpuidle.off=1 removed         96   -342   -331     -420      -326    21     0.17
	(retention enabled)                                                                  

	before mA: -340 mA mean (median -331, spread -476..-326)
	after  mA: -342 mA mean (median -331, spread -420..-326)
	delta (after - before): -2 mA — inside the fuel-gauge noise band; no
	measurable difference between retention-on and WFI-only on this board.

Reference point (LKML, Moto X4 SDM630): dropping the cluster states cut standby
from 277 mA to ~117 mA. Wayne does NOT land in that range: it sits at ~330 mA
both before and after, i.e. about 3x the Moto X4's after number and flat across
the cpuidle change. What dominates is not cpuidle: with the screen backlight off
the panel is still scanned out (connector dpms read-only; stopping cheip-shell
did not move the draw), so retention-state entry saves at most a few mA here.
The ~330 mA figure is the measured standby baseline and is the input to the
PSCI-power-domain task (real cluster power-collapse states are what this port
needs to move it toward the ~100 mA class).

state*/usage evidence (example window, retention enabled):
 cpu0 s1 (cpu-sleep-0-0) usage +23326, time +23326; cpu4 s1 (cpu-sleep-1-0)
 usage +25606; per-CPU retention usage rises every window while cpuidle is
 on and stays exactly flat when the states are disabled — the states are
 entered, not merely present. WFI usage rises only on the WFI-only windows.

Soak result: continuous screen-off A/B windows with charger input suspended,
uptime monotonic across ~19 min of clean run (no reboot/hang, sshd answered
throughout). Two earlier long windows were torn by concurrent workers rebooting
the handset (log truncated, uptime reset) — that is logged, not smoothed.
The parent card's dedicated 5-reboot + 30-min soak (t_d24f4a9c) was not
re-run here; its verified-boot precondition holds on this boot (cmdline has no
cpuidle.off=1; DT retains only cpu-sleep-0-0/1-0).

Note: this mA figure is the input to the PSCI-power-domain task.

