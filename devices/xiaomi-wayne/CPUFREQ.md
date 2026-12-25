# CPU frequency scaling on the Mi 6X — OSM PR #239 evaluation

Status: **verified on hardware 2026-12-21 — DVFS moves both clusters.** PR #239 was rebased cleanly onto `v7.2.15-sdm660`: all 21 commits applied with no conflicts (rebase inventory, `OSM-PR239-INVENTORY.md:3-9`; port CI run **50697121748**, final result at `OSM-PR239-INVENTORY.md:127-130`). The on-device pinned-frequency test that was missing is now done; see "On-device measurement" below.

## What is verified

- The wayne port carries the OSM driver as `kernel/0004-clk-qcom-sdm660-cpu-osm-driver.patch`; its config enables `CONFIG_SDM_CPU_OSM_660=y` (`config-additions:53-57`; inventory `OSM-PR239-INVENTORY.md:87-94`). The successful port-image build was run **50697121748** (`OSM-PR239-INVENTORY.md:127-140`).
- The resulting boot image contains the built-in OSM driver, not merely a successful build: the uncompressed kernel contained the OSM compatible string, driver name, and no-TZ requirement string. The boot image hash matched the run log (`OSM-PR239-INVENTORY.md:143-158`; run **50697121748**).
- Probe requires `qcom,osm-no-tz`; the wayne-specific property is supplied by `kernel/0005-wayne-osm-no-tz.patch` (`0004-clk-qcom-sdm660-cpu-osm-driver.patch:2711-2727`; `0005-wayne-osm-no-tz.patch:3-15,25-28`; inventory `OSM-PR239-INVENTORY.md:92-94`; run **50697121748** built the wayne port tree).
- PR #239 does not add CPR/CPRh support. Voltage is open-loop, read from static DT corner values; the DT comments identify these as CPR corner ceilings, not measured values (`0004-clk-qcom-sdm660-cpu-osm-driver.patch:2425-2428,2558-2564,2608`; inventory `OSM-PR239-INVENTORY.md:77-83`; run **50697121748** built this OSM tree).

## On-device measurement (2026-12-21)

Measured over SSH through the owner's PC hop on the running ChiepOS phone
(serial `884402d`), kernel `7.2.15-sdm660` `#3-xiaomi-wayne` built 2026-12-20
07:20:10 UTC (the port image from run **50578490155**). No image was flashed and
no partition was written for the test. Raw log:
`/opt/data/cheip-os-work/t_8ff2141a/dvfs-live-20261221.txt`.

- Both policies are `cpufreq-dt` with governor `schedutil`:
  `policy0` 19 rates `300000..1824000`, `policy1` 25 rates `300000..2342400` —
  i.e. the OPP tables come from the OSM LUTs, not a fixed DT list.
- Pinned-max test: with `scaling_max_freq=300000` on both policies, `scaling_cur_freq`
  read `300000/300000` and stayed there while four busy loops ran (the cap is
  enforced). Releasing the cap under the same load moved the clusters to
  `1171200/2342400`, and after the load they fell back to `300000/1574400`.
  The driver was handed its original limits back at the end.
- `policy1/stats/time_in_state` visited all 25 perfcl rates, top rate included
  (24354 ticks at 2342400), so the highest OSM rate is genuinely reachable.
- Boot dmesg (root): `pwrcl_efuse: efuse 0x3040008c -> speedbin 1`,
  `pwrcl: 21 LUT rows loaded`, `perfcl: 26 LUT rows loaded`, both clusters
  `enabled` without a TZ rejection.
- Thermal snapshot immediately before the test: cpu3 48.2 °C, pwr-cluster 46.9 °C,
  gpu 47.2 °C — no trip was active.

## What remains unverified

Voltage and current accuracy are still unproven: the series supplies open-loop
corner voltages from DT with no CPRh (`OSM-PR239-INVENTORY.md:77-83`), so the
frequency is real but the voltage at each rate is an assumption. Sustained
top-rate stability and the 70 °C thermal-throttle path are separate open tasks
(thermal cooling maps). None of this invalidates the measured frequency control.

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

So a passing top-rate soak proves the bootloader voltage survived, not that the
OSM voltage/frequency pair is safe. The soak procedure (rail readback, 70 °C
abort, time_in_state cross-check) is in section 4 of the audit and has been
handed to the thermal card `t_137dd948`.

Note on the numbers above: the 2026-12-21 log recorded `policy0` 19 rates and
`policy1` 25 rates, while the PR DT has 21 and 28 OPPs. That count has not been
reproduced and the phone has since moved to another image, so treat the rate
counts as unconfirmed; the top rates, the cap behaviour and the climb values
came from the same log and are unchanged.

