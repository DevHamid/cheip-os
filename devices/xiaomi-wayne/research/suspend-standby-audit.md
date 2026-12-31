# Suspend/standby audit — wayne (Mi 6X), kernel 7.2.15-sdm660

Offline findings for card t_7f24f44d (deep sleep). All citations are against
the checked-out trees:

- `/opt/data/cheip-os-work/kernel-src` — reference mainline DTS (sdm630.dtsi,
  sdm660.dtsi, pm660.dtsi, pm660l.dtsi, sdm660-xiaomi-jasmine.dts,
  sdm660-xiaomi-wayne.dts).
- `/opt/data/cheip-os-work/main-2026-12-24/devices/xiaomi-wayne/kernel/` —
  the board's numbered patches and config-additions, applied at build time.
- Live phone evidence: devices/xiaomi-wayne/triage/2026-12-24-baseline.txt
  (read-only, 2026-12-24T20:50 UTC, serial 884402d).

## 1. Kernel config — suspend/resume symbols

`kernel/config-additions` sets **none** of CONFIG_SUSPEND, CONFIG_PM_SLEEP,
CONFIG_PM_WAKELOCKS, CONFIG_CPU_IDLE. They come from the pmOS sdm660 base
config (fetched from pmaports at build time; no local copy of that file is
kept in this repo).

Running image, verified on the phone (SUSPEND.md, PROGRESS.md, baseline
triage):

- CONFIG_SUSPEND=y, CONFIG_PM_SLEEP=y, CONFIG_PM_SLEEP_SMP=y
- CONFIG_PM_GENERIC_DOMAINS=y, CONFIG_ARM_PSCI_CPUIDLE=y
- CONFIG_CPU_IDLE=y, governor `menu` (`cpuidle: using governor menu` in
  dmesg, baseline triage §cpuidle)
- CONFIG_QCOM_RPMH=y, CONFIG_QCOM_RPMHPD=y (per SUSPEND.md)
- CONFIG_BATTERY_PMI8998_FG=m — added by config-additions:27; this is what
  makes `qcom-battery/current_now` real battery current (live reading
  -273925 µA while discharging) instead of the charger's USB input current.
  Without it the standby-current script has nothing to measure.

Not set anywhere visible: CONFIG_PM_WAKELOCKS. It is not in config-additions
and the locally kept config copy does not show it. Wakeup paths in this tree
use `irq_set_wakeup`/wakeup_source rather than legacy wakelocks. To confirm
against the wayne image, grep the resolved config at the next build:

    zgrep -E 'CONFIG_(SUSPEND|PM_SLEEP|PM_WAKELOCKS|CPU_IDLE|ARM_PSCI_CPUIDLE|BATTERY_PMI8998_FG)' /proc/config.gz

Note: a config line for a symbol the tree does not have is dropped silently
(config-additions header documents this from the CONFIG_BATTERY_QCOM_FG
experience).

## 2. Device tree — idle/retention states (patch 0002)

`kernel/0002-arm64-dts-qcom-sdm630-keep-only-retention-idle-state.patch`
(applies to `arch/arm64/boot/dts/qcom/sdm630.dtsi`):

- Deletes `pwr_cpu_sleep_1` (sdm630.dtsi:209-217 in the pre-patch tree,
  `idle-state-name = "pwr-power-collapse"`,
  `arm,psci-suspend-param = <0x40000003>`) and `perf_cpu_sleep_1`
  (:228-236, same param), plus their phandles from every CPU's
  `cpu-idle-states` list (8 phandle edits: cpu@100-103 perf cluster,
  cpu@0-3 pwr cluster).
- Keeps `pwr_cpu_sleep_0` / `perf_cpu_sleep_0` unchanged:
  `arm,psci-suspend-param = <0x00000002>`, no `local-timer-stop`,
  entry latencies as in the tree.
- `entry-method = "psci"` stays (sdm630.dtsi:198).

Encoding verification (researched in research/idle-states-sdm630.md):

- Bit 30 (0x40000000) = "state loses context" per
  `drivers/firmware/psci/psci.c:92-99` (`psci_power_state_loses_context()`);
  retention must have it clear. `0x00000002` is valid under both PSCI 0.2 and
  1.0 encodings (`include/uapi/linux/psci.h:75-89`).
- Vendor decode (Konrad Dybcio): C2D retention = 0x00000002, C3 power
  collapse = 0x40000003. Power collapse is denied by the wayne firmware
  (`PSCI_RET_DENIED`, "failed to set PC mode: -3", psci.c:161-174); failed
  requests are retried instead of sleeping, which is why dropping the
  deepest state cut measured idle failures toward zero on the SDM630
  reference board.
- Resulting shape: exactly two `arm,idle-state` nodes under
  `idle-states { entry-method = "psci"; }`, both `0x00000002`, one phandle
  per CPU. Matches DTS check run 49699961189 (branch
  `idle/t6e7290d5-interim`, commit 8d34b51): decoded DTB carries two idle
  states, `arm,psci-suspend-param = 0x02`, one per CPU. Build-verified
  green; **not booted on hardware**.

Cluster/system idle (0x41000043 per cluster, 0x42000343 system) is not in
this list and returns only with the PSCI power-domain series (task
t_267ccbb2) — out of scope here.

## 3. Device tree — RTC and wakeup sources

RTC:

- `pm660.dtsi:44-49`: `rtc@6000`, compatible `qcom,pm8941-rtc`, regs
  `<0x6000> <0x6100>` ("rtc", "alarm"), interrupts `<0x0 0x61 0x1>`
  (IRQ_TYPE_EDGE_RISING). No `status` property → enabled by default; no
  `wakeup-source` property either.
- Live phone: `/sys/class/rtc/rtc0` exists with a writable `wakealarm`
  (task-body live probe; baseline triage §power_supply shows both PMIC
  supplies up). So the RTC alarm IS the wake path for suspend tests on the
  current image, and `echo +<sec> > /sys/class/rtc/rtc0/wakealarm` is the
  arming command.

Touch:

- `sdm660-xiaomi-jasmine.dts:161-173`: `touchscreen@1`,
  compatible `novatek,nt36672a-ts`, irq `tlmm 67 EDGE_RISING`, pinctrl
  "sleep" state exists (:167-169). **No `wakeup-source` property** → touch
  cannot wake the system from suspend today.

Watchdog:

- `pm660.dtsi`, `pm660l.dtsi`, `sdm630.dtsi`, `sdm660.dtsi` contain **no
  watchdog node** at all — not `qcom,pm8916-wdt` (that exists only in
  pm8916.dtsi) and not any `qcom,apss-wdt-*`. There is no pm660 watchdog
  device in this tree.

## 4. Known blockers relevant to suspend testing

**Modem rproc stuck after firmware assert** (MODEM.md, live probe
2026-12-21, serial 884402d): the modem firmware asserts at ~185 s after
boot (`ps_logging_helper.c:1043: Assertion failed at C253DB0A, function:
C253E165`), remoteproc1 goes `crashed`, IPA logs a transaction timeout, and
a manual `echo start > .../remoteproc1/state` blocks the sysfs writer for
>180 s with state stuck at `crashed` (writer killed). A crashed rproc blocks
suspend/freeze, so suspend tests must check `cat /sys/class/remoteproc/*/state`
first and must not run while the modem is crashed. Interaction:

- t_1a2b7d2a — ModemManager control plane is packaged and in the image
  (runlevel links verified via /etc/wayne-modem-control-plane), but `mmcli -L`
  finds no modem until the data path exists (no rmnet port → "Failed to find
  a net port in the QMI modem").
- t_dd344171 / t_b8159b5a — IPA v2.6L data port (sdm660 = IPA v2.6L,
  `qcom,ipa-hw-ver = <6>`); mainline `drivers/net/ipa/` has no v2.x driver;
  blocked.

**Reboot-to-logo / memcg wedge** (per project memory): branch
`debug/reboot-memcg-stock-offline-e12`, fix =
`drain_all_stock(memcg)` in `mem_cgroup_css_offline()` before
`wb_memcg_offline()`, 3/3 reboots OK with CONFIG_MEMCG=y, KMEM off. On the
sdm660-7.3.y tree `drain_all_stock()` already exists after
`wb_memcg_offline()`, so that old branch is obsolete there; on wayne's
7.2.15 it must be re-checked (`grep drain_all_stock mm/memcontrol.c`) before
any suspend/reboot soak, because a wedged reboot after a suspend test looks
exactly like a suspend resume failure.

## 5. Tools

`devices/xiaomi-wayne/tools/standby-current.sh` (new):

- Preconditions: root, screen off (bl_power=4 / /run/cheip-screen-off, set by
  hand), charger unplugged (refuses if pm660-charger/online=1),
  qcom-battery present.
- Samples `qcom-battery/current_now` every 30 s for 10 min (20 samples) into
  `/var/log/standby-current/standby-current-<ts>.log`, one line per sample:
  `epoch_s elapsed_s current_now_uA voltage_now_uV capacity_pct`.
- Logs `suspend_stats` and `/proc/uptime` before and after; prints min/max/
  average µA at the end.
- `sh -n` and `dash -n` clean.

It does not attempt suspend itself — on the current image `mem_sleep` is
`[s2idle]` only, so there is no `deep` to enter yet.

## 6. Exact suspend/resume commands for the live card

On the phone, as root, never over the network link:

    mount -t debugfs none /sys/kernel/debug
    cat /sys/power/mem_sleep        # expect [s2idle]; no `deep` yet
    echo +60 > /sys/class/rtc/rtc0/wakealarm
    cat /sys/class/rtc/rtc0/wakealarm
    echo mem > /sys/power/state     # phone goes dark; RTC alarm brings it back
    cat /sys/kernel/debug/suspend_stats   # success/fail after resume
    dmesg | tail -n 80

Repeat at 120 s and 300 s; a growing `fail` counter without a resume means
the wake source did not fire.
