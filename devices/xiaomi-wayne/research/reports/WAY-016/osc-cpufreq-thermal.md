# WAY-016 / WAY-018 fix report: CPU DVFS (OSM + CPRh) and thermal cooling maps

- Worker: worker-2-cpufreq (Hermes fix worker), 2026-12-18
- Level: L2 (source-level analysis; no kernel build, no device access this run)
- Failing checks addressed: WAY-016 (CPU frequency OSM + CPRh), WAY-018 (thermal zones/cooling maps)
- Image hash / commit: none. This run produced no image; it reads the patches already in
  `kernel/` and the device evidence already in `PROGRESS.md`.
- Evidence base: `kernel/0004..0006`, `research/staged/0001/0002`, `CPUFREQ.md`,
  `CONFLICTS.md`, `FEATURES.md`, `PROGRESS.md`, upstream `sdm630.dtsi` and `cpr.c`.

---

## 1. Verified current status (with citations)

### 1.1 CPU DVFS (WAY-016, the OSM half)

| item | state | evidence |
|---|---|---|
| CPU clock provider | present: `qcom,sdm660-cpu-clock-osm` at `179c0000`, `#clock-cells = <1>` | `kernel/0004-clk-qcom-sdm660-cpu-osm-driver.patch:1375-1384` (sdm660 node), `:532-540` (sdm630 node) |
| CPU `clocks` phandles | cpu0-3 = index 1 (perfcl), cpu4-7 = index 0 (pwrcl) | `0004:251-314`; inherited by sdm660.dtsi which includes sdm630.dtsi |
| CPU OPP tables | restored on all 8 CPUs; perfcl 28 OPPs 300 MHz-2.3424 GHz, pwrcl 21 OPPs 300 MHz-1.824 GHz | `0004:1104-1309` (sdm660 tables), `:1313-1366` (CPU nodes); decode also in `CPUFREQ.md:97-117` |
| OPP contents | **`opp-hz` only** - no `opp-microvolt`, no `opp-supported-hw`, no `opp-level` | `0004:323-410`, `:412-524`, `:1104-1309` (grep: no `opp-microvolt` anywhere in the patch) |
| `cpu-supply` / regulator | **none**. The OSM driver never calls `regulator_get()` | grep of `0004`: no `regulator`; voltage is driven by the OSM APM block, not the regulator framework |
| voltage source | open-loop uV per virtual corner from `qcom,{pwr,perf}cl-corner-uv` (21 / 28 entries) plus `qcom,apm-threshold-voltage = <872000>` | `0004:1552-1567` |
| what those uV are | the patch itself says: "CPR ceiling of the first stock corner ... Not measured values" | `0004:556-557`, `:1400-1403` |
| speed-bin LUT | per-cluster rows `<freq freq_data override spare vc>`; sdm660 has perfcl bins 0/1/3 (bin2 deleted) and pwrcl bins 0/1/3 | `0004:1405-1507`, `:1386` |
| no-TZ opt-in | `qcom,osm-no-tz` on the wayne board node only | `kernel/0005-wayne-osm-no-tz.patch:24-28`; driver refuses to probe otherwise at `0004:2725-2727` |
| build config | `CONFIG_SDM_CPU_OSM_660=y` in `config-additions` (comment still says "DVFS TEST BRANCH ONLY") | `kernel/config-additions:53-57` |
| on-device, 2026-12-17 | two policies, `schedutil`, 21 and 28 steps; observed `scaling_cur_freq` moving 300000 -> 1094400, 1651200 -> 1728000; 8-core load: big 2.34 GHz, idle 300 MHz; cpu0 zone 55.6 C | `PROGRESS.md:737-743`, `:801-805`; `CPUFREQ.md:129-149` |

**What is not proven.** `scaling_cur_freq` is not a measurement of the PLL. The
driver's `recalc_rate()` reads back `DCVS_PERF_STATE_DESIRED_REG` - the index
software just wrote - and returns the table frequency for it:

- `0004:2239-2252` `set_rate()` writes the LUT index to `DCVS_PERF_STATE_DESIRED_REG`;
- `0004:2254-2264` `recalc_rate()` reads the same register and returns
  `osm_table[index].frequency`.

So the device log proves the OSM request path and the schedutil/governor path,
not that the CPU PLL changed. A tester on another SDM660 (Xiaomi Jason) reports
the same: frequency files exist, but `7zz b` gives the same score at min and max
(`https://github.com/sdm660-mainline/linux/pull/239`, comment thread). This is
the one open question on the DVFS half.

Second open item, from the device numbers: the two cpufreq cooling devices were
reported as `cpufreq-cpu0` max_state 20 (21 OPPs) and `cpufreq-cpu1` max_state 27
(28 OPPs) (`PROGRESS.md:809-810`). The DT gives cpu0-3 the 28-OPP perfcl table
(`0004:1313-1339`), so a policy on cpu0 should have max_state 27. Either the
device note swapped the two devices, or OPPs are being dropped for the big
policy. This matters for WAY-018 because 0006 targets `&cpu0`.

PR 239 is still **open**, head `9c7be88a099fccffb1a48868b858f82cc4828aaf`
(queried 2026-12-18 via the GitHub API), byte-identical to
`research/staged/0001` (sha256 `f01cf62a...`) and therefore to `kernel/0004`.

### 1.2 CPRh (the other half of WAY-016)

| item | state | evidence |
|---|---|---|
| mainline CPR driver | only matches `qcom,qcs404-cpr`; it is a genpd + regulator driver that calls `regulator_set_voltage(drv->vdd_apc, ...)` | `drivers/pmdomain/qcom/cpr.c` in torvalds master: match table line 1706, `regulator_set_voltage` line 443 |
| SDM660 CPR | not supported. It is CPR-Hardened (CPRh), handled by the unmerged CPR3/4/CPRh series with compatible `qcom,sdm630-cprh` | `https://lore.kernel.org/lkml/20201126184559.3052375-9-angelogioacchino.delregno@somainline.org/T/`, LWN v10: `https://lwn.net/Articles/923624/` |
| downstream SDM660 node | `qcom,cprh-sdm660-kbss-regulator` | `https://android.googlesource.com/kernel/msm/+/fc0faf1b5e3e195a7293cb6ed62fd31726ab2466/Documentation/devicetree/bindings/regulator/cprh-kbss-regulator.txt` |
| why `QCOM_CPR=m` is set but does nothing | the base config has it (`research/PMAPORTS-ANALYSIS.md:87`), but there is no `qcom,qcs404-cpr` node and no sdm660 CPR driver. It binds nothing on wayne. | `sdm630.dtsi` (upstream master) has no CPR node |

CPRh is not a missing piece of the working OSM stack. It is an **alternative
owner of the same CPU voltage rail**, which is exactly `CONFLICTS.md` row 3.

### 1.3 Thermal (WAY-018)

Nine zones in `sdm630.dtsi` (upstream master content; fork line 2588 per
`FEATURES.md:26`, `PROGRESS.md:112-117`):

| zone | tsens | trips | cooling map before 0006 | after 0006 |
|---|---|---|---|---|
| aoss-thermal | 0 | 105 C hot | none | none |
| cpuss0-thermal | 1 | 125 C hot | none | none |
| cpuss1-thermal | 2 | 125 C hot | none | none |
| cpu0-thermal | 3 | 70 C passive (+110 C critical) | none | `&cpu0`, full range |
| cpu1-thermal | 4 | 70 C passive (+110 C critical) | none | `&cpu0`, full range |
| cpu2-thermal | 5 | 70 C passive (+110 C critical) | none | `&cpu0`, full range |
| cpu3-thermal | 6 | 70 C passive (+110 C critical) | none | `&cpu0`, full range |
| pwr-cluster-thermal | 7 | 70 C passive (+110 C critical) | none | **none** |
| gpu-thermal | 8 | 85 C passive, 90 C hot, 110 C critical | `&adreno_gpu` | `&adreno_gpu` |

Source: `sdm630.dtsi` master `:2613-2791`; GPU map `:2767-2771` (`FEATURES.md:26`
cites fork `:2742`). 0006: `kernel/0006-arm64-dts-qcom-sdm630-cpu-thermal-cooling-maps.patch:40-98`.

On device: cooling devices exist (`cpufreq-cpu0` 20, `cpufreq-cpu1` 27,
`devfreq-5000000.gpu` 5) but every CPU zone showed `cdevs=0` before 0006
(`PROGRESS.md:807-813`). 0006 applies after 0002+0004 and the DTB decoded from the
artifact carries the four maps, but it has **not** been booted alone
(`PROGRESS.md:855-865`; `0006:32-33`).

Gap after 0006: `pwr-cluster-thermal` still has a 70 C passive trip and no
actuator, and `cpuss0/1` are 125 C notification-only. The 110 C critical trips
will cause a thermal shutdown (no `critical-action` override).

---

## 2. Root-cause analysis

### 2.1 DVFS: the code path is complete; the proof of frequency is not

The OSM driver does the right thing structurally: it programs the LUT into
`FREQ_REG`, loads the sequencer microcode, sets up APM/FSM, then `set_rate()`
only writes a LUT index and lets hardware sequence PLL and voltage
(`0004:2033`, `:2056-2087`, `:2239-2252`). That is the same model as
`qcom-cpufreq-hw` for SDM845+, just with Linux writing the LUT instead of
reading a pre-programmed one (`0004:2212-2220`).

But because `recalc_rate()` echoes the request register, every userspace reading
(`scaling_cur_freq`, `clk_summary`, `cpufreq_stats`) is circular. The only
non-circular checks are (a) elapsed time of a fixed workload, (b) PMU cycle
counts, or (c) the APCS PLL/OSM registers. None has been done. The Jason tester's
flat benchmark is the same gap on another board, not a separate bug.

The OPP/policy anomaly (`cpufreq-cpu0` max_state 20 on a 28-OPP table) has two
possible causes and they are distinguishable with one command: either the
device note swapped the policy names (documentation error), or cpufreq-dt is
clipping the big policy's table (real bug, probably because `determine_rate()`
only returns LUT rows present for the fused speed bin, `0004:2266-2294`). In the
second case the top of the OPP table is advertised but not settable, which is
also what would make a benchmark flat at "max".

The speed-bin fallback is a smaller safety issue: if the efuse reads a bin whose
LUT property is absent (e.g. bin 2 for perfcl), the driver silently uses bin0
(`0004:2578-2584`), and bin0's top row can be above the fused part's rated top.
Better to clamp to the fused bin's top or fail probe loudly.

### 2.2 CPRh: a different voltage owner, not a missing driver in this stack

The OSM APM block sequences the CPU rail from the open-loop corner table: the
driver writes APM threshold/crossover registers (`0004:2056-2087`) and the
hardware applies the voltage. The regulator framework is not in the loop at all
(there is no `cpu-supply` and no `opp-microvolt`).

CPRh is closed-loop hardware that measures the CPU ring oscillator and adjusts
the **same** rail. The unmerged CPR3/CPRh driver does `regulator_set_voltage()`
on `vdd-apc`, registers a genpd on the CPU devices, and populates CPU OPP
voltages. Running both would mean two masters writing one regulator and two
different OPP voltage models. That is a hard conflict, not a merge order. The
`CONFLICTS.md` row 3 ruling stands: do not push both. The only reason to add CPRh
later is efficiency (the corner-uv values are ceilings, so the OSM is likely
over-volting), and that is an A/B after the DVFS baseline is proven, never a
simultaneous landing.

### 2.3 Thermal: 0006 covers half the passive trips and has one aggressive stage

`0006` correctly targets the four `cpu0..cpu3-thermal` zones at `&cpu0`: those
zones are the perf-cluster core sensors and `&cpu0` owns that cluster's cpufreq
policy. The leftover is `pwr-cluster-thermal` (tsens 7, 70 C passive): it is the
power cluster's zone and there is a cooling device for that cluster
(cpu4-7 policy), but no map points at it. So the little cluster can still heat
past 70 C with no OS actuator.

Two secondary observations:

- One stage at 70 C with 1 C hysteresis and `THERMAL_NO_LIMIT` on both bounds
  lets `step_wise` walk the cooling state all the way down to the lowest OPP.
  That is intentional but untested; there is no data on what it does to UI
  responsiveness under sustained load.
- `cpuss0/1` at 125 C are notification-only. Adding a trip there would be
  inventing a policy value; leave them until sustained-load data exists.

---

## 3. Comparable implementations / upstream references

| what | where | state / hash |
|---|---|---|
| OSM CPU clock driver (our 0004) | `https://github.com/sdm660-mainline/linux/pull/239` | open, head `9c7be88a099fccffb1a48868b858f82cc4828aaf`, 21 commits |
| OSM driver design model | `qcom-cpufreq-hw.c` in the same tree (mainline) | merged; cited in `0004:2212-2220` |
| CPR (v1) mainline driver | `drivers/pmdomain/qcom/cpr.c` (was `drivers/soc/qcom/cpr.c`) | only `qcom,qcs404-cpr` |
| CPR3/CPR4/CPRh series (SDM630/636/660, MSM8998) | `https://lore.kernel.org/lkml/20201126184559.3052375-9-angelogioacchino.delregno@somainline.org/T/` | never merged |
| same, v10 | `https://lwn.net/Articles/923624/` | `[PATCH v10 0/6]`, 2023-02-17, not merged |
| downstream SDM660 CPRh binding | `https://android.googlesource.com/kernel/msm/+/fc0faf1b5e3e195a7293cb6ed62fd31726ab2466/Documentation/devicetree/bindings/regulator/cprh-kbss-regulator.txt` | vendor reference |
| thermal zone source | `https://github.com/sdm660-mainline/linux/blob/master/arch/arm64/boot/dts/qcom/sdm630.dtsi` | master, `:2613-2791` |
| mainline thermal-map precedents | `sc7180.dtsi` (every CPU in one map, each CPU its own policy), `sdm845.dtsi` (GPU only) | cited in `PROGRESS.md:867-869` |

---

## 4. Concrete next patch or experiment

### 4.1 Experiment A (WAY-016, device, no code): is the PLL actually changing?

Run on the phone, in this order. Nothing here writes to hardware registers.

```sh
# 0. which LUT was selected (the driver logs speedbin at probe)
dmesg | grep -iE 'osm|speedbin|LUT rows'

# 1. policy <-> cluster mapping (settles the max_state anomaly)
for p in /sys/devices/system/cpu/cpufreq/policy*; do
  echo "$p related=$(cat $p/related_cpus) gov=$(cat $p/scaling_governor) \
min=$(cat $p/cpuinfo_min_freq) max=$(cat $p/cpuinfo_max_freq) \
cur=$(cat $p/scaling_cur_freq)";
done

# 2. cooling devices as the thermal core sees them
for c in /sys/class/thermal/cooling_device*; do
  echo "$c type=$(cat $c/type) max=$(cat $c/max_state)";
done

# 3. actual frequency: pin one policy to min, then max, and count cycles.
#    Use cpuinfo_min_freq / cpuinfo_max_freq from step 1, not literals.
P=/sys/devices/system/cpu/cpufreq/policy0
MIN=$(cat $P/cpuinfo_min_freq); MAX=$(cat $P/cpuinfo_max_freq)
for f in $MIN $MAX; do
  # order matters: shrink max before lowering min, raise min before raising max
  if [ "$f" = "$MIN" ]; then
    echo $f > $P/scaling_max_freq; echo $f > $P/scaling_min_freq
  else
    echo $f > $P/scaling_min_freq; echo $f > $P/scaling_max_freq
  fi
  taskset -c 0 sh -c 'while :; do :; done' &   # one busy CPU
  L=$!; sleep 1
  perf stat -a -e cycles -- sleep 2 2>&1 | grep cycles || \
      openssl speed -evp sha256 -seconds 2 2>&1 | grep -E '^sha256' | tail -1
  kill $L
done
echo $MIN > $P/scaling_min_freq; echo $MAX > $P/scaling_max_freq

# 4. if the numbers are flat, read the OSM/PLL state (read-only)
busybox devmem 0x179c1004   # OSM pwrcl state (downstream debug read)
busybox devmem 0x179c3004   # OSM perfcl state
busybox devmem 0x17916004   # pwrcl PLL L-value
busybox devmem 0x17816004   # perfcl PLL L-value
```

Decision rules:

- **Cycles/s or sha256 throughput scales ~5-7x between min and max** -> the PLL
  follows; the Jason benchmark was not sensitive. WAY-016's DVFS half is done,
  and the remaining work is tuning (idle OPP, governor) only.
- **Flat, and the devmem L-values are identical at min and max** -> the OSM
  request register changes but the PLL does not. The bug is in the driver's
  enable/sequencer path, not in DT; next step is a driver patch, not a DTS one.
- **Flat, but the L-values change** -> the PLL changes and the workload is
  wrong; redo with a CPU-bound benchmark.
- **Step 1 shows `related_cpus=0-3` and `cpuinfo_max_freq=2342400`** -> cpu0-3
  is the performance cluster (as the DT says), the "little cluster at max while
  idle" note in `CPUFREQ.md:141-143` is a cluster-label mix-up, and the
  `cpufreq-cpu0` max_state 20 figure in `PROGRESS.md:809` was mis-recorded.
  Then 0006 is correct as written and `pwr-cluster-thermal` must map to `&cpu4`.
- **Step 1 shows `related_cpus=0-3` and `cpuinfo_max_freq=1824000`** -> the OPP
  table is being clipped; that is a real bug and 0006's `&cpu0` target must be
  re-checked before it is trusted.

### 4.2 Patch B (WAY-018): give `pwr-cluster-thermal` an actuator

Prerequisite: Experiment A. Assuming step 1 confirms cpu0-3 = perf and
cpu4-7 = pwr (the DT's own assignment, `0004:251-314`), the pwr-cluster zone
belongs to the cpu4-7 policy, so:

```diff
--- a/arch/arm64/boot/dts/qcom/sdm630.dtsi
+++ b/arch/arm64/boot/dts/qcom/sdm630.dtsi
@@ pwr-cluster-thermal {
 	thermal-sensors = <&tsens 7>;
 
+	cooling-maps {
+		map0 {
+			trip = <&pwr_cluster_alert0>;
+			cooling-device = <&cpu4 THERMAL_NO_LIMIT THERMAL_NO_LIMIT>;
+		};
+	};
+
 	trips {
 		pwr_cluster_alert0: trip-point0 {
```

No new temperature value is invented: it reuses the existing 70 C trip and
`THERMAL_NO_LIMIT`, exactly like 0006. It should be a separate patch (0007 in
`kernel/`, renumbering the IPA patches or appended after them) so it can be
dropped independently.

CI verification (no local build):

1. push a throwaway branch, run the normal Port images workflow;
2. decode the DTB from the boot artifact with `dtc` (the method used for 0004
   and 0006) and check five maps: four `cpuN_alert0` -> `&cpu0` plus one
   `pwr_cluster_alert0` -> `&cpu4`, each with `THERMAL_NO_LIMIT`.

Device verification later:

```sh
# before: every CPU zone cdevs=0
for z in /sys/class/thermal/thermal_zone*; do
  echo "$z $(cat $z/type) cdevs=$(ls $z | grep -c cdev) temp=$(cat $z/temp)";
done
# sustained load (8 cores), then watch temp plateau and cpufreq max drop
for c in /sys/devices/system/cpu/cpu[0-7]; do (while :; do :; done &) ; done
watch -n1 'cat /sys/class/thermal/thermal_zone*/temp; cat /sys/devices/system/cpu/cpufreq/policy*/scaling_cur_freq'
```

Pass: the pwr-cluster zone's temp reaches 70 C and its `cdevN` becomes active
with a non-zero cur_state, and the corresponding policy's max frequency drops;
the phone does not shut down at 110 C.

### 4.3 Patch C (WAY-016, safety, only after A): do not fall back silently

If Experiment A's dmesg shows a speed-bin fallback (`... not found, using
speedbin0`), change `0004:2578-2584` to either clamp the OPP table to the fused
bin's top frequency or return `-EOPNOTSUPP`. That is a driver patch in
`DevHamid/linux-sdm660`, not a DT one. Do not do this speculatively: no fallback
has been observed on wayne yet.

### 4.4 What NOT to do

- Do not add `opp-microvolt` or `cpu-supply` to the CPU OPP tables: the OSM APM
  is the voltage owner, and adding a regulator would create the same
  double-owner problem as CPRh.
- Do not enable `QCOM_CPR` for sdm660 or port the CPR3 series while OSM is the
  baseline (`CONFLICTS.md` row 3).
- Do not disable firmware LMH (`QCOM_LMH`) to "clean up" throttling
  (`CONFLICTS.md` row 5): measure both first.

---

## 5. Risks and rollback

| change | risk | rollback |
|---|---|---|
| 0004+0005 (already in `kernel/`) | OSM writes to a live PLL; a bad LUT can hang the board | keep the previous boot image; `wayne-boot-flash` skill restores the boot partition from the backup |
| Experiment A (read-only) | none; the min/max writes are standard cpufreq sysfs and are restored at the end | `echo $MIN > scaling_min_freq` etc. |
| Patch B (pwr-cluster map) | a wrong cooling-device phandle fails **silently** (the first 0006 cut did); an over-aggressive map can pin the little cluster at 300 MHz under load | drop the patch from `kernel/`, rebuild; no persistent state |
| 110 C critical trips | thermal core shuts the phone down at 110 C (`critical` default action) | expected safety behaviour, not a regression; note the reboot cause in dmesg |
| CPRh (if ever) | two voltage owners on VDD_APC; possible brown-out or hang | don't merge it; if tested, it must be a separate image with OSM disabled, and a bootable baseline kept |

What was not tested: anything on hardware this run; the phone is unreachable
(SSH down, the only serial console belongs to another Wayne device). No build
was run either - all conclusions are source- and log-level.

---

## 6. Board card updates

### WAY-016 (CPU frequency OSM + CPRh)

- **Summary** (replace): "OSM DVFS is landed and live: 0004 (PR 239 head
  `9c7be88`) + 0005 (`qcom,osm-no-tz`) give two schedutil policies, 21 and 28
  OPPs. Remaining: prove the PLL actually follows the OSM request (today's proof
  only reads back the request register), settle the policy/cluster labels, and
  keep CPRh out (hard conflict with OSM APM, CONFLICTS row 3)."
- **Acceptance additions**:
  - `perf stat -e cycles` (or a fixed workload) differs by more than 4x between
    `scaling_max_freq = cpuinfo_min_freq` and `cpuinfo_max_freq` on one policy.
  - `related_cpus` and `cpuinfo_max_freq` for both policies are recorded, and
    the cluster labels in `CPUFREQ.md`/`PROGRESS.md` are corrected if needed.
  - The selected speed bin from `dmesg` is recorded for both clusters.
- **Status**: keep `01-ready` (the measurement needs the phone); do not mark
  done on `scaling_cur_freq` alone.
- **CPRh sub-item**: mark "held - not a deliverable" with a pointer to
  `CONFLICTS.md` row 3. It is a separate driver generation (CPR3/CPRh,
  `qcom,sdm630-cprh`), not merged upstream, and cannot coexist with OSM.

### WAY-018 (Thermal zones and cooling maps)

- **Summary** (replace): "Nine zones; only gpu-thermal had a map. 0006 adds
  four cpu0-3 -> &cpu0 maps (70 C passive), DTB-verified but not booted alone.
  pwr-cluster-thermal (70 C passive) is still unmapped; add it after the
  policy/cluster mapping is measured."
- **Acceptance additions**:
  - On device, all CPU zones report a non-zero `cdev` count after the patch.
  - A sustained 8-core load reaches the 70 C trip and the throttled policy's
    max frequency drops; temperature plateaus below 110 C.
  - `pwr-cluster-thermal` has exactly one map to the policy that owns cpu4-7.
- **depends_on**: WAY-016 stays (its mapping measurement decides the phandle).
- **Status**: `01-ready` only for the pwr-cluster patch after WAY-016's
  Experiment A; 0006 itself needs one boot to be verified.

### Cross-cutting

- `CONFLICTS.md` row 3 should be updated from "held for the owner" to
  "resolved: OSM is the voltage owner; CPRh is excluded" once the owner
  acknowledges - the no-TZ question is already answered by the 2026-12-17 boot
  (`PROGRESS.md:737-743`).
- `kernel/config-additions:53` still says "DVFS TEST BRANCH ONLY"; it is now the
  shipped configuration and the comment should say so.
