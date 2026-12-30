# Why wayne never suspends — and the smallest change that makes it reachable

Offline analysis for the suspend card (kernel 7.2.15-sdm660, serial 884402d).
Sources: SUSPEND.md (live facts 2026-12-22), suspend-standby-audit.md,
shell/src/ctl_sleep.rs, shell/src/ctl_settings.rs, shell/src/system.rs,
system/cheip-helper, devices/xiaomi-wayne/pmaports/device-xiaomi-wayne/APKBUILD,
devices/xiaomi-lavender/pkg/cheip-sleep (the reference helper).

## What the kernel offers

`/sys/power/mem_sleep = [s2idle]`, `/sys/power/state = freeze mem disk`.
The resolved config has CONFIG_SUSPEND=y, CONFIG_PM_SLEEP=y,
CONFIG_PM_GENERIC_DOMAINS=y, CONFIG_ARM_PSCI_CPUIDLE=y, CONFIG_QCOM_RPMH=y,
CONFIG_QCOM_RPMHPD=y (suspend-standby-audit.md §1). **s2idle is available and
nothing in the config blocks it.** There is no `deep` entry: a true deep state
needs a PSCI system-sleep description plus firmware support, which is the
separate PSCI-power-domain task (t_267ccbb2) and is out of scope here.

`suspend_stats` is all zero (SUSPEND.md): **the phone has never attempted a
suspend.** This is the key observation — there is no failing suspend to debug.
The state simply is never used.

## Why it is never attempted (the actual blocker)

Two userspace facts, both in the tree:

1. **The shell's automatic sleep is gated on a helper wayne does not ship.**
   `shell/src/ctl_sleep.rs` sets `HELPER = /usr/libexec/cheip/cheip-sleep` and
   `available()` / `timer()` both check `Path::new(HELPER).exists()`. If the
   file is absent, `available()` is false and `timer()` returns an inert timer:
   the autosleep path never fires. The sleep it would trigger is
   `helper sleep <secs>` -> `/usr/libexec/cheip/cheip-helper sleep` ->
   `exec /usr/libexec/cheip/cheip-sleep` (cheip-helper:1276-1280), which also
   fails without the file. **wayne ships no cheip-sleep anywhere** (grep of
   devices/xiaomi-wayne/ is empty; the APKBUILD installs wayne-modem-watch but
   no cheip-sleep). lavender/bonito/rolex each ship one
   (`devices/<dev>/pkg/cheip-sleep`); wayne does not.

2. **The "Deep sleep" settings toggle is a no-op on wayne and is not suspend.**
   `x:deepsleep` (ctl_settings.rs:1779) calls
   `cheip-helper deepsleep on|off`, which touches `/var/lib/cheip/deepsleep`
   and calls `oc_dtb()` (cheip-helper:1026-1033). `oc_dtb()` only patches
   msm8926 **Lumia** DTBs (`/boot/qcom-msm8926-microsoft-*.dtb`,
   cheip-helper:58-69); on wayne those files do not exist and the function
   returns 0 doing nothing. It is a CPU power-collapse DT toggle for Lumia,
   not a system-suspend switch — and on wayne it is inert. The user-facing
   "Deep sleep on from the next restart" toast is misleading on this device.

So nothing in userspace ever writes `/sys/power/state`, and there is no code
path that could. The kernel is ready; the phone is not asked.

## What a first attempt will hit (unproven, to be measured)

If someone writes `freeze` (or `mem`, which maps to the s2idle default):

- **Crashed modem rproc** (remoteproc0=crashed per SUSPEND.md, MODEM.md): the
  audit (§4) treats a crashed rproc as blocking freeze and makes the result
  ambiguous. The preflight must refuse on it and tell the operator to stop it
  first (`echo stop > .../remoteprocN/state`; the modem is already dead, so
  nothing is lost).
- **Wakeup sources that may not quiesce** (unproven): the modem glink/IPA edge,
  the ADSP/CDSP remoteprocs (running), the USB-ECM gadget, the Wi-Fi retry
  loop (WIFI.md). Any of these can make the `freeze` write return immediately
  or keep the SoC busy — `suspend_stats` (failed_freeze / failed_prepare /
  last_failed_*) plus `/sys/kernel/debug/wakeup_sources` are the evidence.
- **RTC wakeup-source on the CURRENT image**: patch 0023
  (`wakeup-source` on pm660 rtc@6000) was merged 2026-12-26 (1374aa1c), AFTER
  the flashed 7.2.15 #3 image (built 2026-12-24). So on the current image
  `rtc0/device/power/wakeup` is absent and a timed RTC wake may not fire. The
  next flash from a branch containing 1374aa1c fixes it; until then the probe
  warns and the operator must plan a physical power-key wake.

## The smallest safe change

No kernel patch is needed to make s2idle reachable and measurable. The change
is userspace:

1. **Ship a wayne `cheip-sleep`** (added to the device package, installed to
   `/usr/libexec/cheip/cheip-sleep`). It is what the shell's autosleep path
   waits for, and it writes **`freeze`** (the explicit s2idle entry — never
   `mem`, so the intent is unambiguous when `mem_sleep` only has s2idle). It
   arms `/sys/class/rtc/rtc0/wakealarm` for the requested seconds, uses
   `/sys/power/wakeup_count` so a pending wakeup event refuses the attempt
   instead of silently aborting, and refuses on: no-sleep flag, screen on,
   charger plugged in, sound playing, apk running, a crashed remoteproc. This
   makes suspend reachable from the shell and leaves a log
   (`/var/log/cheip-sleep.log`).
2. **`tools/wayne-suspend-probe.sh`** — the bounded measurement: read-only
   snapshot by default (SSH-safe), one `--freeze N` cycle on request, with
   `suspend_stats` + dmesg before/after.

Both are additive, touch no partition, and are reversible. `deepsleep` is
left alone (it is a Lumia DT feature, not suspend); the analysis above is what
a maintainer reads before renaming or rewiring that toggle.

## What to measure (the probe answers, in order)

1. `cat /sys/power/mem_sleep` — still `[s2idle]`; a PASS is "s2idle works",
   NEVER "deep sleep fixed".
2. `suspend_stats` delta — success +1, fail +0 = one real cycle.
3. `dmesg | grep 'PM:'` — `PM: suspend entry (s2idle)` then `PM: suspend exit`.
4. `rtc0/device/power/wakeup` — `enabled` (0023 landed) vs absent (current
   image: timed wake may not fire).
5. `wakeup_sources` top lines — which source held the SoC busy if the write
   returned early (EARLY) or the attempt was refused (ABORTED).
