# CPU frequency scaling on the Mi 6X — OSM PR #239 evaluation

Status: **corrected 2026-12-25 — the driver loads and is handed a rate, but the
hardware clock does not follow it.** Measuring the real clock (ARM PMU cycle
counter, plus an independent fixed-iteration timing loop) shows both clusters
running at a *fixed* frequency at every `scaling_max_freq`, including the
300 MHz floor: pwrcl ≈ 1379 MHz, perfcl ≈ 599 MHz, ratio 1.00 where 1.64/2.10
was expected. Everything reported on 2026-12-21 came from `scaling_cur_freq`
and `time_in_state`, i.e. software state that follows the *requested* OPP and
never the hardware. The OSM work is still built, probed and enabled; what is
refuted is the claim that it is controlling the clusters. Raw numbers and the
method: "On-device measurement (2026-12-25)" below.

## What is verified

- PR #239 was rebased cleanly onto `v7.2.15-sdm660`: all 21 commits applied with no conflicts (rebase inventory, `OSM-PR239-INVENTORY.md:3-9`; port CI run **50697121748**, final result at `OSM-PR239-INVENTORY.md:127-130`).
- The wayne port carries the OSM driver as `kernel/0004-clk-qcom-sdm660-cpu-osm-driver.patch`; its config enables `CONFIG_SDM_CPU_OSM_660=y` (`config-additions:53-57`; inventory `OSM-PR239-INVENTORY.md:87-94`). The successful port-image build was run **50697121748** (`OSM-PR239-INVENTORY.md:127-140`).
- The resulting boot image contains the built-in OSM driver, not merely a successful build: the uncompressed kernel contained the OSM compatible string, driver name, and no-TZ requirement string. The boot image hash matched the run log (`OSM-PR239-INVENTORY.md:143-158`; run **50697121748**).
- Probe requires `qcom,osm-no-tz`; the wayne-specific property is supplied by `kernel/0005-wayne-osm-no-tz.patch` (`0004-clk-qcom-sdm660-cpu-osm-driver.patch:2711-2727`; `0005-wayne-osm-no-tz.patch:3-15,25-28`; inventory `OSM-PR239-INVENTORY.md:92-94`; run **50697121748** built the wayne port tree).
- PR #239 does not add CPR/CPRh support. Voltage is open-loop, read from static DT corner values; the DT comments identify these as CPR corner ceilings, not measured values (`0004-clk-qcom-sdm660-cpu-osm-driver.patch:2425-2428,2558-2564,2608`; inventory `OSM-PR239-INVENTORY.md:77-83`; run **50697121748** built this OSM tree).
- On the running kernel both clusters' OSM clocks are registered and consumed by
  the cpufreq policies (`clk_summary`: `cpu-osm-pwrcl` ← `cpu0`,
  `cpu-osm-perfcl` ← `cpu1`), and the driver's own LUT counts match the live DT
  arrays (pwrcl speedbin1 = 21 rows, perfcl speedbin1 = 26 rows).

## On-device measurement (2026-12-21) — sysfs only, superseded

Kept for the record because it is exactly the evidence class that misled us: it
measured `scaling_cur_freq` and `policy*/stats/time_in_state` and concluded
"DVFS moves both clusters". Both files are software. `cpufreq-dt` reports
through `.get = cpufreq_generic_get()` → `clk_get_rate()`, and the OSM clock's
`recalc_rate()` simply reads back the `DCVS_PERF_STATE_DESIRED_REG` value the
driver itself wrote (`clk-cpu-osm-sdm660.c:612-637`). Neither ever samples the
hardware. The 2026-12-25 measurement below shows the clock does not move at all,
so the 2026-12-21 conclusion is withdrawn. Its 19/25 rate counts are superseded
too: this image reads 21/28.

## On-device measurement (2026-12-25) — real hardware clock, PMU + timing loop

Phone `884402d` (ChiepOS), reached over the owner's PC hop; kernel
`7.2.15-sdm660`, `#3-xiaomi-wayne SMP PREEMPT Thu Dec 24 22:59:32 UTC 2026`,
uptime 4 h 32 m at the start. No image flashed, no partition written; the only
mutation is `scaling_max_freq`, restored at the end (`300000/1824000`,
`300000/2342400` read back).

**Method.** The image has no `perf` binary, so the ARM PMU is driven directly:
`perf_event_open(PERF_TYPE_HARDWARE, PERF_COUNT_HW_CPU_CYCLES,
exclude_kernel=1)` per task, read around a fixed 2,000,000-iteration integer
loop (`x = (x*1103515245 + 12345) & 0xFFFFFFFF`) pinned with
`sched_setaffinity` to one core of each policy. `perf_event_paranoid=2`, PMU
`ok`. Each test reports PMU cycles, `process_time` and wall time, so the clock
is `cycles / cpu_seconds`, and `iterations / wall_second` is an independent,
PMU-free check of the same thing. Caps were interleaved A/B/A/B (3 rounds each)
so drift cannot fake a ratio.

**Topology as the kernel sees it** (matters for `taskset`): the DT node names
sort `cpu@0, cpu@1, cpu@100…cpu@103, cpu@2, cpu@3`, so Linux cpu numbers are
scrambled against the labels — `policy0` = Linux `cpu0,5,6,7` = MPIDR cluster 0
(parts `0x51/0x801`, `capacity` 640) = **pwrcl**; `policy1` = `cpu1..4` =
cluster 1 (parts `0x51/0x800`, `capacity` 1024) = **perfcl**. `taskset -c 0`
is a pwrcl core, `taskset -c 4` a perfcl core.

**dmesg (boot, this image):**

```
qcom-clk-cpu-osm-sdm660 179c0000.clock-controller: pwrcl_efuse: efuse 0x3040008c -> speedbin 1
qcom-clk-cpu-osm-sdm660 179c0000.clock-controller: pwrcl: 21 LUT rows loaded, speedbin=1
qcom-clk-cpu-osm-sdm660 179c0000.clock-controller: perfcl_efuse: efuse 0x3040008c -> speedbin 1
qcom-clk-cpu-osm-sdm660 179c0000.clock-controller: perfcl: 26 LUT rows loaded, speedbin=1
qcom-clk-cpu-osm-sdm660 179c0000.clock-controller: pwrcl: enabled, initial rate 300000000 Hz
qcom-clk-cpu-osm-sdm660 179c0000.clock-controller: perfcl: enabled, initial rate 300000000 Hz
```

**`scaling_available_frequencies`, verbatim (21 / 28 rates):**

```
policy0  300000 364800 441600 518400 595200 672000 748800 825600 883200 960000
         1036800 1094400 1171200 1248000 1324800 1401600 1478400 1555200 1670400
         1747200 1824000
policy1  300000 345600 422400 499200 576000 652800 729600 806400 902400 979200
         1056000 1132800 1190400 1267200 1344000 1420800 1497600 1574400 1651200
         1728000 1804800 1881600 1958400 2035200 2112000 2188800 2265600 2342400
```

Note that 1113600 is not in either list; a write of it lands on 1094400 (pwrcl)
and 1056000 (perfcl), which is why the tables below use the table ends.

**Test 1 — does the cap move the clock?**

| policy | cpu | `scaling_max_freq` | PMU clock (3 rounds) | cyc/iter | iter/s |
|---|---|---|---|---|---|
| pwrcl | 0 | 300000 | 1380.7 / 1379.4 / 1379.8 MHz | 2056 / 1963 / 1956 | 653k / 689k / 691k |
| pwrcl | 0 | 1824000 | 1380.8 / 1381.2 / 1379.7 MHz | 1977 / 1949 / 1994 | 641k / 699k / 678k |
| perfcl | 1 | 300000 | 599.5 / 599.2 / 599.6 MHz | 830 / 831 / 829 | 717k / 698k / 714k |
| perfcl | 1 | 2342400 | 598.9 / 598.5 / 599.4 MHz | 830 / 831 / 830 | 685k / 670k / 713k |

Measured ratio top/floor = **1.001** on pwrcl (1824000/300000 = 6.08 expected)
and **0.999** on perfcl (7.81 expected). `iterations/second` is flat to ±5 %
across the whole range, so the result does not depend on the PMU's semantics: a
core really at 300 MHz cannot execute the same loop at the same speed as at
1.8 GHz. **The cap is not honoured by the hardware; the clusters sit at a fixed
~1379 / ~599 MHz.**

**Test 2 — the OPP rows that have no LUT row (2265600, 2342400):**

| request | `scaling_max_freq` | `scaling_cur_freq` | clk framework rate | PMU clock |
|---|---|---|---|---|
| 2265600 | 2265600 (stays) | 2265600 | **2208000000** (clamped) | 599.5 MHz |
| 2342400 | 2342400 (stays) | 2342400 | **2208000000** (clamped) | 599.5 MHz |

The write succeeds and sticks, `scaling_cur_freq` reports the requested OPP, but
the clock tree never takes it: `clk_osm_determine_rate()` finds no speedbin-1
row ≥ 2265600 (the 26-row table ends at 2208000) and clamps. So the earlier "top
rate reached" claim was a sysfs value sitting on top of a clamp to the table
top — and the core did not clock even that high.

**Layer by layer, same instant** (`scaling_cur_freq` vs the clock tree vs the
silicon):

| requested | `scaling_cur_freq` p0/p1 | `cpu-osm-pwrcl` / `perfcl` rate | measured clock p0/p1 |
|---|---|---|---|
| 300000 / 300000 | 300000 / 300000 | 300000000 / 300000000 | ~1380 / ~599 MHz |
| 1824000 / 2342400 | 1824000 / 2342400 | 1824000000 / **2208000000** | ~1380 / ~599 MHz |

`cpufreq-dt` uses `.get = cpufreq_generic_get`, i.e. `clk_get_rate()` of a cached
value, and `clk_osm_recalc_rate()` reads back `DCVS_PERF_STATE_DESIRED_REG` —
the register `clk_osm_set_rate()` wrote. Both are a mirror of the *request*,
which is why `scaling_cur_freq` showed 2342400 while the clock tree held
2208000 and the silicon held 599 MHz.

**The software counters still "visit" every rate** — `policy1/stats/time_in_state`
after the run ends with `2188800 788`, `2265600 1624`, `2342400 207027`
(10 ms ticks). That is the same class of evidence the jason reporter had while
his cores stayed at ~597 MHz, and it is exactly why it cannot settle the
question.

**Thermal snapshot** (m°C, immediately before/after the run): cpu0 54000/52100,
cpu1 60500/56600, cpu2 60500/57600, cpu3 64000/59500, pwr-cluster 61800/58900,
gpu 61800/58500, aoss 59800/57600, cpuss0 52700/52100, cpuss1 55000/54300,
battery 41800/42000. `pwr-cluster-thermal` has a 70 °C passive trip
(`trip_point_0_temp=70000`); it was not crossed, so nothing here is throttling.

**What could not be read.** The OSM register block (`0x179c0000`/`0x179d0000`:
`ENABLE_REG` 0x1004, `DCVS_PERF_STATE_DESIRED_REG` 0x1f10, the row table at
0x1150) is unreachable from userspace on this image: `CONFIG_STRICT_DEVMEM=y`
makes a `/dev/mem` mmap of it return `EACCES` even as root. So "the sequencer
never took the RCG over" is an inference from the flat clock, not a register
readback.

**Observation vs inference.** Observed: the hardware clock is flat across every
requested rate on both clusters; the clock tree clamps 2265600/2342400 to
2208000; the driver's bookkeeping is consistent (21 LUT rows / 21 OPPs pwrcl,
26 LUT rows vs 28 OPPs perfcl). Inferred, not proven: the OSM's desired-state
write is not reaching the cluster mux — perfcl's 599.4 MHz coincides with
`gpll0` = 600 MHz in `clk_summary`, which is what a cluster parked on the
bootloader's parent would look like. Telling "sequencer not running" from
"RCG/mux never switched to the OSM output" needs a register dump (driver
debugfs, or a `STRICT_DEVMEM=n` build), not more sysfs.

## What remains unverified

Voltage and current accuracy: the series supplies open-loop corner voltages from
DT with no CPRh (`OSM-PR239-INVENTORY.md:77-83`) and nothing programs the CPU
rail (audit below), so even a working OSM would be running open-loop. Sustained
top-rate stability and the 70 °C throttle path stay open (thermal card
`t_137dd948`) — but the top-rate soak is moot until the clock actually moves:
`scaling_max_freq=2342400` produces 599 MHz today.

## Open-loop voltage audit (2026-12-25)

`research/osm-open-loop-voltage-audit.md` compares the DT corner arrays against
the stock SDM660 CPRh tables (`jasmine-q-oss`,
`sdm660-regulator.dtsi`/`sdm660_wayne.dtsi`). Result: the per-row values are
exactly the downstream CPR *ceilings* of the corner each row falls into
(apc0 724/788/868/1068 mV over 8 corners; apc1 724/788/868/988/1068 over 7),
so the derivation is faithful — but nothing in the series programs the CPU rail:
the OPP tables carry no `opp-microvolt` and cpu0..7 have no `cpu-supply`, so the
rail stays at the bootloader value while `clk_osm_set_rate()` only writes the OSM
desired-state index. The corner arrays reach hardware only as the per-row
`VOLT_REG` field and the APM crossover. Downstream instead binds both domains to
the CPRh corner regulators (`sdm660_wayne.dtsi:1290-1291`).

So a passing top-rate soak would prove the bootloader voltage survived, not that
the OSM voltage/frequency pair is safe. The soak procedure (rail readback, 70 °C
abort, time_in_state cross-check) is in section 4 of the audit and has been
handed to the thermal card `t_137dd948`.
