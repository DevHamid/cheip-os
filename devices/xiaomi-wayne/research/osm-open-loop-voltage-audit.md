# PR #239 open-loop voltage audit (wayne / SDM660)

Date: 2026-12-25. Companion to `CPUFREQ.md` (frequency result) and
`OSM-PR239-INVENTORY.md` (rebase/CI inventory).

Question: the OSM series has no CPRh, so every rate runs at a voltage taken from
static DT values. Are those values right, and what actually consumes them?

## Sources compared

| side | file | what |
|---|---|---|
| PR | `origin/osm-pr239:arch/arm64/boot/dts/qcom/sdm660.dtsi` | `qcom,{pwrcl,perfcl}-corner-uv` (21 / 28 entries), 21 / 28-entry OPP tables, `qcom,apm-threshold-voltage = <872000>` |
| PR | `drivers/clk/qcom/clk-cpu-osm-sdm660.c` | `clk_osm_parse_corner_uv()`, `clk_osm_setup_hw_table()` (`:397-403`), `clk_osm_resolve_apm_corners()` (`:836`), `clk_osm_set_rate()` (`:612`) |
| downstream | MiCode/Xiaomi_Kernel_OpenSource, branch `jasmine-q-oss`, `arch/arm/boot/dts/qcom/sdm660-regulator.dtsi` | CPRh `apc0` (Silver) / `apc1` (Gold) corner tables for SDM660 |
| downstream | same branch, `arch/arm/boot/dts/qcom/sdm660_wayne.dtsi:1280-1291` | wayne's own OSM node: `vdd-pwrcl-supply = <&apc0_pwrcl_vreg>`, `vdd-perfcl-supply = <&apc1_perfcl_vreg>`, 8-row pwrcl LUT (VC 1..8) |
| downstream | same branch, `msm8998-v2-interposer-sdm660.dtsi:259-410` | the file the PR's DT comment cites as provenance |

## 1. Do the DT values match a downstream table?

Yes, but not the file the PR cites. `sdm660-regulator.dtsi` defines, for SDM660:

```
apc0 (pwrcl, 8 corners, bins 0/1/3/4 identical)
  fmax (bin1)  300  633.6  902.4  1113.6  1401.6  1536  1747.2  1843.2  MHz
  ceiling uV  724   724    724     788     868    1068   1068    1068
  floor uV    588   588    596     652     712     744    784     844

apc1 (perfcl, 7 corners)
  fmax (bin1)  300  1113.6  1401.6  1747.2  1958.4  2150.4  2208  MHz
  ceiling uV  724    724     788     868     988     988    1068
  floor uV    588    596     652     712     744     784     844
```

The PR's per-row arrays reproduce exactly the rule "ceiling of the first
downstream corner whose fmax >= row frequency":

```
pwrcl, 21 rows: 724x9 (300..883.2) | 788x3 (960..1094.4) | 868x4 (1171.2..1401.6) | 1068x5 (1478.4..1824)
perfcl, 28 rows: 724x11 (300..1056) | 788x4 (1132.8..1344) | 868x5 (1420.8..1728) | 988x5 (1804.8..2112) | 1068x3 (2208..2342.4)
```

Each run boundary is the downstream corner fmax, so the derivation is faithful
and never lands below the ceiling for a row. Two corrections though:

- The DT comment cites `msm8998-v2-interposer-sdm660.dtsi`. That file is the
  MSM8998-v2 SoC and its ceilings are *different*: 828 / 900 / 952 / 1056 mV
  over 22 (apc0) and 30/26 (apc1) corners. The values in the PR match
  `sdm660-regulator.dtsi` (724 / 788 / 868 / 988 / 1068 over 8 / 7 corners), i.e.
  the real SDM660 CPRh data. Cite that file instead - the two disagree by
  ~104 mV at corner 0.
- "conservative (slightly high)" is right relative to the ceiling, but the
  ceiling is not the voltage the hardware runs at. Downstream clamps the fused
  open-loop result into `[floor, ceiling]` per fuse corner and runs
  `qcom,cpr-hw-closed-loop`, so the real rail sits between the two columns
  above - at the top corner somewhere in 844..1068 mV, not 1068 mV.

## 2. What actually consumes corner-uv in the PR?

`clk_osm_setup_hw_table()` writes one 32-bit `VOLT_REG` per LUT row:

```
volt_val = ((virtual_corner & 0x3f) << 16) | ((vc_to_uv[vc] / 1000) & 0xfff)
```

so the array lands in the OSM's per-row open-loop voltage field (mV) and in
`clk_osm_resolve_apm_corners()` (first VC whose uV >= 872000 -> pwrcl VC 17 /
1478.4 MHz, perfcl VC 21 / 1804.8 MHz). Those two places are where the OSM
decides whether to switch the cluster onto the APM/mem-acc path.

## 3. The finding: nothing in the series programs the CPU rail

- Both OPP tables carry `opp-hz` only: no `opp-microvolt` anywhere in
  `sdm660.dtsi` / `sdm630.dtsi` / `sdm660-xiaomi-wayne.dts`.
- No `cpu-supply` on cpu0..cpu7, and `clk_osm_set_rate()` writes only
  `DCVS_PERF_STATE_DESIRED_REG`; it never touches a regulator.
- Downstream binds the same two clock domains to the CPRh corner regulators
  (`vdd-pwrcl-supply` / `vdd-perfcl-supply`, `sdm660_wayne.dtsi:1290-1291`), so
  the rail and the OSM's voltage field always agree there.

With the PR the rail is whatever the bootloader left. On a whyred (SDM636) that
was measured at ~870 mV (`mohannadzidan`, PR comment 2026-12-03). If a wayne
bootloader does the same, every row from VC 17/21 up is telling the OSM it has
868-1068 mV while the rail is 870 mV: the APM/mem-acc switch happens on a
voltage that does not exist, and the cluster is clocked 2.2-2.34 GHz at a
voltage downstream never allows (ceiling there is 988-1068 mV).

Consequence for the frequency result: the OSM-side programming is real, the
voltage/frequency pair is an assumption. A soak that only watches cpufreq and
temperature can pass while the SoC is silently undervolted, so the soak has to
read the rail back.

## 4. Planned sustained-top-rate sanity test (handed to the thermal card)

Runs on the PR kernel only, after `t_137dd948` (70 C cooling maps) is in the
same image. No partition writes; recovery is a plain reboot.

Preconditions: `uname -r` = 7.2.15-sdm660, both policies present, dmesg shows
`pwrcl: 21 LUT rows loaded` / `perfcl: 26 LUT rows loaded` and no TZ rejection,
`/sys/class/thermal` readable, USB-ECM management path up.

1. Baseline: both policies capped at 300 MHz, 5 min idle, record temperature and
   the rail.
2. Soak: `scaling_min_freq = scaling_max_freq = top` on both policies, eight
   `taskset`-pinned spinners, 10 min, sample every 5 s:
   `policy*/scaling_cur_freq`, `cpu3-thermal`, both cluster zones, gpu zone,
   `policy*/stats/time_in_state`, and the rail:
   `cat /sys/class/regulator/*/microvolts` (or
   `/sys/kernel/debug/regulator/regulator_summary` with `REGULATOR_DEBUG`) for
   `pm660_s6`/the CPRh consumers.
3. Pass: top rate held in every sample while all zones stay under 70 C, no trip,
   no oops/SError, `time_in_state` accumulating at the top rate.
4. Fail-closed: any trip at/above 70 C, any zone at/above 85 C, any spontaneous
   reboot, oops, SError or DCC dump -> stop, drop both caps to 300 MHz, and
   record it as an open-loop voltage failure (not a thermal one) unless the
   temperatures show the throttle was the cause.
5. Repeat with one cluster at a time, and with 4 spinners, to separate
   rail-limited from thermally limited behaviour.

Open question the test cannot answer on its own: the rail value it reads is the
bootloader's, not one the kernel chose. Until the series grows `opp-microvolt`
plus `cpu-supply` (or CPRh), a passing soak means "this bootloader voltage
survived 10 minutes at the top OPP on this device", not "the OSM is safe".
