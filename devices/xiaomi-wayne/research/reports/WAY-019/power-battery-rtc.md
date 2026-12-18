# WAY-019/020/021/025 - battery, charging, RTC and standby power

- Worker: fix worker (subagent) / 2026-12-18
- Level: read-only analysis. No limit was changed, so no L3 approval is claimed
  here; any charge-limit change still needs written human approval (L3).
- Scope: WAY-019 (battery/fuel gauge), WAY-020 (charging, SMB2/Type-C),
  WAY-021 (RTC and wake alarms), WAY-025 (standby power and soak).
- Method: source-only. Read the repo docs, cards and patches; read the
  sdm660-mainline tree at tag `v7.2.15-sdm660`; read the pmaports sdm660 config;
  read the driver sources. The phone is unreachable (SSH down, the only serial
  console belongs to another Wayne), so nothing here is hardware-verified.

---

## 1. Verified current status (with citations)

### 1.1 Config symbols

| symbol | state | source |
|---|---|---|
| `CHARGER_QCOM_SMB2` | **not** in `config-additions`; `=m` in the pmOS sdm660 base config | `FEATURES.md:23`, `research/PMAPORTS-ANALYSIS.md:40`, `PROGRESS.md:189-190` |
| `BATTERY_PMI8998_FG` | `=m`, added by us | `kernel/config-additions:27` |
| `QCOM_TSENS` | `=y` in the base config | `FEATURES.md:23`; pmaports config `a334c1b:2308` |
| `QCOM_SPMI_RRADC` | `=m` in the base config | `research/PMAPORTS-ANALYSIS.md:40` |
| `RTC_DRV_PM8XXX` | `=y` in the pmaports config I could fetch | pmaports `a334c1b`, `main/.../config-postmarketos-qcom-sdm660.aarch64:3595` |
| `RTC_CLASS`, `RTC_HCTOSYS` | `=y`, `RTC_HCTOSYS_DEVICE="rtc0"` | same file `:3492-3494` |

Direct answer to the config check asked for by the task: `CHARGER_QCOM_SMB2` and
`QCOM_TSENS` are **not** in `config-additions`; they come from the pmaports base
config. `BATTERY_PMI8998_FG=m` is the only one we add (`config-additions:27`).

The exact pmaports snapshot the build uses is not pinned by this repo
(`research/reports/WAY-026/upstream-audit.md:47-58`). The public config at
`a334c1b` is a 5232-line file whose header is stale (5.6.0-rc1) and which does
not contain `CHARGER_QCOM_SMB2` at all, while the project's uploaded snapshot
(E13, 6526 lines) has it `=m`. The two are different snapshots. Only the build
log or `/proc/config.gz` on the phone can settle the built values.

### 1.2 Device-tree nodes (all inherited from jasmine)

`kernel/0001-arm64-dts-qcom-Add-Xiaomi-Mi-6X-wayne.patch:44` makes the wayne
board include `sdm660-xiaomi-jasmine.dts`, so every power node below is
jasmine's, not a wayne-specific one.

| node | default in `pm660.dtsi` | enabled by | driver |
|---|---|---|---|
| `rtc@6000` | **no `status`** -> enabled | nothing needed | `rtc-pm8xxx`, compatible `qcom,pm8941-rtc` (`pm660.dtsi:44-49`) |
| `charger@1000` | `status = "disabled"` (`:96`) | `sdm660-xiaomi-jasmine.dts:251-254` | `qcom_smbx.c` via `CONFIG_CHARGER_QCOM_SMB2`, compatible `qcom,pm660-charger` (`pm660.dtsi:77-78`) |
| `battery@4000` | `status = "disabled"` (`:213`) | `sdm660-xiaomi-jasmine.dts:257-262` | `pmi8998_fg.c` via `CONFIG_BATTERY_PMI8998_FG`, compatible `qcom,pmi8998-fg` (`pm660.dtsi:206-207`) |
| `adc@4500` (RRADC) | `status = "disabled"` (`:221`) | `sdm660-xiaomi-jasmine.dts:273-275` | `qcom-spmi-rradc.c`, compatible `qcom,pm660-rradc` (`pm660.dtsi:215-217`) |
| `battery` (simple-battery) | - | `sdm660-xiaomi-jasmine.dts:45-51` | power_supply core |

The jasmine battery profile is the only source of limits that currently
reaches wayne: `charge-full-design-microamp-hours = <3000000>`,
`voltage-min-design-microvolt = <3400000>`,
`voltage-max-design-microvolt = <4400000>` (`sdm660-xiaomi-jasmine.dts:48-50`).
Mi 6X is a 3010 mAh battery per the LineageOS wayne device-tree README
(https://github.com/LineageOS-MI-A2-MI-6X/android_device_xiaomi_wayne); the real
number will come from the Android baseline (`charge_full_design`,
`research/scripts/android-baseline.sh:44-47`), not from a README. 3000 vs
3010 mAh is a 0.33 % difference and matters only to percentage maths, not to
safety.

### 1.3 What the drivers require and expose

- Fuel gauge probe needs the charger supply to be registered, or it defers:
  `devm_power_supply_get_by_reference(..., "power-supplies")` then
  `-EPROBE_DEFER` (`pmi8998_fg.c:628-633`). It also requires the `soc-delta`
  IRQ by name (`:652-658`), which `pm660.dtsi:210-211` provides.
- The gauge registers supply name **`qcom-battery`**, type Battery
  (`pmi8998_fg.c:395-401`), and exposes `CAPACITY`, `CURRENT_NOW`,
  `VOLTAGE_NOW`, `TEMP`, `PRESENT` - but **no `CHARGE_FULL` or
  `CHARGE_FULL_DESIGN`** (`:305-316`). `parity-check.sh:138-142` needs both,
  so `battery.health` will be WARN and `battery.vs_android` cannot run even
  when the gauge works.
- Gauge current is in uA, positive = charging, negative = discharging
  (`pmi8998_fg.c:208-231`, sign flip at `:228`). Voltage is uV (`:240-256`).
- The charger registers as name `pm660-charger`, type USB
  (`qcom_smbx.c:780-791`, name from `:1015-1017`). Its `CURRENT_NOW` is
  **USB input current from the RRADC**, not battery current
  (`qcom_smbx.c:671-673` at mainline HEAD; the fork line quoted by the project
  is `:696`, `PROGRESS.md:185-187`).
- At probe the charger **writes the float (charge) voltage** derived from the
  battery profile: `voltage-max-design-microvolt` = 4.4 V
  (`qcom_smbx.c:1038-1064`, from `sdm660-xiaomi-jasmine.dts:50`). This is a
  hardware write and it is the L3 item, not a read-only one.
- RTC: the driver requests the alarm IRQ, sets it as a wake IRQ and marks the
  device as a wakeup source (`rtc-pm8xxx.c:651-655` at mainline HEAD). Setting
  the RTC time from Linux fails when the node has neither an nvmem "offset"
  cell nor `qcom,uefi-rtc-info` (`rtc-pm8xxx.c:249-250`, `:353-356`); the
  `pm660.dtsi:44-49` node has neither.

### 1.4 Hardware evidence

None for any of the four cards. `device.json:15-29` still lists `suspend`,
`charging` and `battery` as missing; `ASSESSMENT.md:37-50` says the gauge is
"built and enabled, never read"; `PROGRESS.md:169-197` says no mA number
exists. The idle retention-only change is build-verified only
(`ASSESSMENT.md:40-50`, `TECHNICAL.md:189-195`).

---

## 2. Root-cause analysis

There is no documented failure for battery, charger or RTC yet, so no root
cause can be claimed honestly. What can be said is what the failure chain is
and what evidence would discriminate.

### 2.1 Battery + charger (WAY-019, WAY-020)

The dependency chain is: SPMI PMIC -> RRADC (`adc@4500`) -> charger
(`charger@1000`) -> gauge (`battery@4000`).

- `modules-initfs:4-6` loads them in the order `pmi8998_fg`, `qcom_smbx`,
  `qcom-spmi-rradc` - the reverse of the dependency order. Deferred probe
  normally resolves this, but if the initramfs switches root and nothing
  re-triggers probe after all three are loaded, the gauge can stay deferred.
  This is a sequencing smell, not a proven bug (the jasmine package uses the
  same order, `research/PMAPORTS-ANALYSIS.md:41`).
- If the charger defers forever, the gauge defers forever too, because
  `pmi8998_fg.c:628-633` requires the charger supply. One missing `=m` in the
  base config (`QCOM_SPMI_RRADC`) therefore looks like three broken drivers.
- The already-known and already-fixed cause was that `CONFIG_BATTERY_QCOM_FG`
  does not exist in this tree; `config-additions:27` now sets the real symbol
  (`PROGRESS.md:458-471`).

Nothing in the DT is missing for these nodes to exist: all four are enabled
through jasmine. So the remaining candidates are (a) built config, (b) module
load/ordering, (c) inherited jasmine values being wrong for wayne.

### 2.2 RTC (WAY-021)

No code or DT blocker was found. The node is enabled by default, the
compatible string is supported by `rtc-pm8xxx`, its alarm IRQ is described, and
the config I could fetch has the driver built in. If `rtc0` is absent, the most
likely causes in order are: the built config differs from the fetched one; the
node is disabled by an override I did not find (none exists in jasmine); or the
SPMI PMIC itself did not probe.

The acceptance text "alarms can wake from suspend" is ambiguous. Whether
`suspend-to-RAM` (`mem`) exists is a runtime firmware feature, queried by PSCI
(`drivers/firmware/psci/psci.c:582-592`), not a DT property. It is unknown for
this bootloader until `/sys/power/state` is read. If `mem` is absent, only
s2idle (`freeze`) is available, and the RTC alarm can still be tested there.

### 2.3 Standby power (WAY-025)

Three separate blockers, only one of which is a kernel bug:

1. No current instrument until the gauge loads (WAY-019). The charger's
   `current_now` cannot substitute (`qcom_smbx.c:671-673`).
2. Suspend depth is unknown (2.2). A soak that claims "standby" without saying
   whether it was screen-off-awake, s2idle or `mem` is not a measurement.
3. No cpufreq and no CPU cooling maps: CPU zones trip passive at 70 C with no
   cooling map, critical at 110 C; only the GPU has cooling maps
   (`FEATURES.md:26`, `sdm630.dtsi:2638-2765`, `PROGRESS.md:113-117`). A 30-min
   load soak on this image is a heat test with no governor, so it may end at
   the 110 C critical trip, not at 90 C.

---

## 3. Comparable implementations and upstream references

| reference | URL | commit/tag | what it shows |
|---|---|---|---|
| jasmine board DTS (the inherited implementation) | https://github.com/sdm660-mainline/linux/blob/v7.2.15-sdm660/arch/arm64/boot/dts/qcom/sdm660-xiaomi-jasmine.dts | tag `v7.2.15-sdm660` | same wiring as wayne: charger, gauge and RRADC enabled, simple-battery 3.0 Ah / 3.4-4.4 V (`:45-51`, `:251-262`, `:273-275`) |
| Mi MAX 3 (nitrogen), same repo | `devices/xiaomi-nitrogen/kernel/0005-arm64-dts-qcom-xiaomi-nitrogen-Enable-battery-and-charger.patch:17-48` | local | the same PM660 charger/FG/RRADC pattern with its own battery profile (5500 mAh, 4.4 V, 3.4 V). Its values belong to that phone and must not be copied to wayne |
| SMB2 charger driver, mainline | https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/commit/?id=8648aeb5d7b7 | `8648aeb5d7b7` (short hash from the 6.15.10 changelog "Fixes:" line; not re-read on kernel.org) | the driver behind `qcom,pm660-charger`, merged in 6.5 (LWN https://lwn.net/Articles/921641/) |
| SMB2 wakeirq fix | https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/commit/?id=6c5393771c50 | `6c5393771c50` | "fix wakeirq", in 6.15.10; relevant to charger wake behaviour |
| PMIC RTC driver, mainline | https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/drivers/rtc/rtc-pm8xxx.c | HEAD, fetched 2026-12-18 | supports `qcom,pm8941-rtc`, alarm and wake IRQ |
| PM660 DTSI, fork | https://github.com/sdm660-mainline/linux/blob/v7.2.15-sdm660/arch/arm64/boot/dts/qcom/pm660.dtsi | tag `v7.2.15-sdm660` | the actual node definitions (`:44-49`, `:77-96`, `:206-221`) |
| pmaports sdm660 config | https://gitlab.com/postmarketOS/pmaports/-/raw/a334c1b558cbb754d6a3fbf489a88cd0b9ba390f/main/linux-postmarketos-qcom-sdm660/config-postmarketos-qcom-sdm660.aarch64 | `a334c1b` | RTC and TSENS symbols; not the build snapshot |

The fuel-gauge driver is **not in mainline**: the torvalds tree listing of
`drivers/power/supply/` contains `qcom_battmgr.c`, `qcom_smbb.c` and
`qcom_smbx.c`, but no `pmi8998_fg.c` (fetched 2026-12-18). It lives only in the
sdm660-mainline fork, so its quality cannot be checked against upstream review.

---

## 4. Concrete next patch or experiment (read-only first)

**No charge current or voltage limit is proposed here.** Nothing in this
section changes a limit. The first step needs no kernel patch: the nodes and
config already exist, so the task is to prove what binds.

### 4.1 Offline now: assert the inherited DT in CI (no phone)

Add assertions to the `DTS check` workflow (`dts-check.yml` in
`DevHamid/linux-sdm660`, the same lane that asserted the idle states in run
`49699961189`). After the DTB is built:

```sh
dtc -I dtb -O dts sdm660-xiaomi-wayne.dtb > wayne.dts
grep -A8  'battery@4000' wayne.dts   # expect status "okay", monitored-battery, power-supplies
grep -A10 'charger@1000' wayne.dts   # expect status "okay", io-channels to adc@4500, all 5 interrupt-names
grep -A4  'rtc@6000'     wayne.dts   # expect compatible "qcom,pm8941-rtc" and the alarm interrupt
grep -A3  'adc@4500'     wayne.dts   # expect status "okay"
```

This is the only part of the report that can be executed while the phone is
away. It proves inheritance, not probe.

### 4.2 Offline now: read the built config from the next image build

```sh
# on the phone, if CONFIG_IKCONFIG_PROC is on:
zgrep -E 'CONFIG_(BATTERY_PMI8998_FG|CHARGER_QCOM_SMB2|QCOM_SPMI_RRADC|RTC_DRV_PM8XXX|QCOM_TSENS)' /proc/config.gz
# or in the Port images build log, grep the same names
```

Expected: `=m`, `=m`, `=m`, `=y`, `=y`. Any `is not set` is the root cause and
is fixed in `kernel/config-additions` (add the line), never by guessing a DT
value.

### 4.3 On the phone (read-only), when it is reachable again

```sh
lsmod | grep -E 'pmi8998_fg|qcom_smbx|qcom_spmi_rradc'
for p in /sys/class/power_supply/*; do
  echo "== $p"; for f in type status present capacity voltage_now current_now temp online; do
    [ -e "$p/$f" ] && echo "$f=$(cat "$p/$f")"; done; done
cat /sys/class/rtc/rtc0/name /sys/class/rtc/rtc0/date /sys/class/rtc/rtc0/wakealarm
cat /sys/class/rtc/rtc0/device/power/wakeup
cat /sys/power/state; cat /sys/power/mem_sleep 2>/dev/null
dmesg | grep -iE 'pmi8998|smb|rradc|pm660|rtc|charger|battery|power_supply'
cat /sys/kernel/debug/devices_deferred
```

Expected supply names are `qcom-battery` (gauge) and `pm660-charger` (USB).
Do not plug a cable in during this step: the charger driver programmes 4.4 V
when it probes (1.3, L3).

### 4.4 RTC wake test, s2idle first

```sh
echo +120 > /sys/class/rtc/rtc0/wakealarm
rtcwake -m freeze -s 120          # s2idle; always available
# only if /sys/power/state lists mem AND the owner approves:
rtcwake -m mem -s 120
```

If `hwclock -w` returns ENODEV, that is the `rtc-pm8xxx.c:249-250` case. The
small L2 patch then is `allow-set-time` on the RTC node, addressed through
`&spmi_bus { pmic@0 { rtc@6000 { allow-set-time; }; }; };` in the wayne DTS (the
node has no label to reference directly). It is not needed for alarm testing.

### 4.5 Standby measurement, when WAY-019 passes

```sh
# 10 min screen off, awake; gauge in uA, negative = discharging
echo 0 > /sys/class/backlight/*/brightness
for i in $(seq 1 60); do
  echo "$(date +%s) $(cat /sys/class/power_supply/qcom-battery/current_now)" >> /tmp/fg.log
  sleep 10
done
awk '{s+=$2; n++} END{printf "mean %.1f mA over %d samples\n", s/n/1000, n}' /tmp/fg.log
```

Record in the same log: `/sys/power/state`, cpuidle usage per state
(`/sys/devices/system/cpu/cpu0/cpuidle/state*/{name,usage}`), modem remoteproc
state, Wi-Fi/BT state, and whether the screen was off or the system suspended.
Without those the number is not comparable with Android. For true suspend
current, use an external USB power meter: the gauge may not be readable while
the system is suspended.

---

## 5. Risks, safety notes and rollback

- **L3 - charge voltage write.** On probe the charger programmes the float
  voltage from the inherited jasmine profile: 4.4 V
  (`sdm660-xiaomi-jasmine.dts:50` -> `qcom_smbx.c:1038-1064`). The driver accepts
  anything from 3.4875 V to 4.92 V (`qcom_smbx.c:355-357`), so it will not
  refuse this value. Nobody has checked 4.4 V against the Mi 6X battery or its
  downstream DTS. Until a human does, do not charge the phone on this image.
  This needs written human approval, not a worker decision.
- **Thermal.** The 30-min load soak runs with no cpufreq and no CPU cooling
  maps; the CPU passive trip at 70 C does nothing and the critical trip is
  110 C (`sdm630.dtsi:2638-2706`). Stop at battery > 45 C or any zone >= 90 C
  (`research/AGENT-RUNBOOK.md:85-92`).
- **Suspend.** `rtcwake -m mem` may fail cleanly or hang if the firmware's PSCI
  system suspend is incomplete. Test `freeze` first and be ready to hard
  reboot.
- **Gauge trust.** `current_now` is raw SRAM IMA, not coulomb-counted; short
  samples can be noisy. Average over minutes and sanity-check against
  voltage/capacity.
- **False failure.** A deferred gauge is not a broken gauge; it can simply be
  waiting for the charger supply (2.1).

Rollback, exact steps:

1. Unplug any USB cable (stops charging immediately).
2. To stop the modules on the next boot, remove `pmi8998_fg`, `qcom_smbx` and
   `qcom-spmi-rradc` from `pmaports/device-xiaomi-wayne/modules-initfs`
   (`:4-6`) and rebuild. This also removes `battery.node`.
3. To keep the gauge but not the charger, set `&pm660_charger { status =
   "disabled"; }` in a wayne DT override. Side effect: the gauge then defers
   forever (`pmi8998_fg.c:628-633`), so this is only for a stop, not for
   measurement.
4. Revert a config experiment by deleting the added line from
   `kernel/config-additions` and rebuilding.

---

## 6. Board card updates

**WAY-019 (Battery and fuel gauge, L3)**
- Status: keep in backlog (no phone). Analysis done, nothing changed.
- New evidence: `pmi8998_fg` node is enabled by jasmine, and probe hard-depends
  on `pm660_charger` (`pmi8998_fg.c:628-633`). The gauge name is
  `qcom-battery` and it exposes no `charge_full`/`charge_full_design`, so
  `battery.health` will WARN and `battery.vs_android` cannot run
  (`pmi8998_fg.c:305-316`, `parity-check.sh:138-142`).
- Next: read-only sysfs/module check (4.3). No DT change is needed.
- Needs a human: nothing yet; L3 approval before charging, later.

**WAY-020 (Charging, SMB2/Type-C, L3)**
- Status: keep in backlog. No limit was changed or proposed.
- New evidence: charger programmes 4.4 V float voltage at probe from
  `sdm660-xiaomi-jasmine.dts:50` (`qcom_smbx.c:1038-1064`). Type-C role is not
  implemented: the board uses `extcon-usb` on GPIO 58 and dwc3 is
  `dr_mode = "peripheral"` (`sdm660-xiaomi-jasmine.dts:125-127`, `:838-844`), so
  `charge.typec` will be WARN even when charging works.
- Next: verify `CHARGER_QCOM_SMB2=m` and `QCOM_SPMI_RRADC=m` in the built
  config; then read-only `charge.*` checks with no cable.
- Needs a human: written approval of the 4.4 V float voltage against the Mi 6X
  battery/downstream DTS before any charging test.

**WAY-021 (RTC and wakeup alarms, L2)**
- Status: keep in backlog, but this is the closest to done of the four.
- New evidence: `rtc@6000` is enabled by default (`pm660.dtsi:44-49`), the
  driver supports `qcom,pm8941-rtc` and arms the alarm as a wake IRQ
  (`rtc-pm8xxx.c:651-655`), and `RTC_DRV_PM8XXX=y` is in the pmaports config I
  could fetch (`:3595`). No DT patch is needed.
- Next: read `/sys/class/rtc/rtc0` and `/sys/power/state`; test `rtcwake -m
  freeze`. Change the acceptance wording from "wake from suspend" to "wake from
  s2idle; `mem` if the firmware lists it". `hwclock -w` needs `allow-set-time`
  only if it returns ENODEV.
- Needs a human: one booted image.

**WAY-025 (Standby power and soak, L2)**
- Status: blocked, as `depends_on: WAY-017,WAY-016` already says.
- New evidence: no standby instrument until the gauge loads; suspend depth is
  unknown; the soak has no CPU cooling maps and no cpufreq, so a load soak is a
  heat test. `parity-check.sh:307-312` requires `mem` in `/sys/power/state` and
  uses `rtcwake -m mem`, which may be unavailable.
- Next: after WAY-019, measure 10-min screen-off current (4.5); report
  screen-off, s2idle and `mem` separately. Only then run the 30+30 soak, at
  reduced load if the 90 C limit is approached.
- Needs a human: phone access, and a decision on whether the soak runs before
  DVFS lands.
