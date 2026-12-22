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
