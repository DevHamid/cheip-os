# CPU frequency scaling on the Mi 6X — OSM PR #239 evaluation

Status: **verified on hardware 2026-12-21 — DVFS moves both clusters.** PR #239 was rebased cleanly onto `v7.2.15-sdm660`: all 21 commits applied with no conflicts (rebase inventory, `OSM-PR239-INVENTORY.md:3-9`; port CI run **50697121748**, final result at `OSM-PR239-INVENTORY.md:127-130`). A 2026-12-24 re-check on the current image (kernel `7.2.15-sdm660` `#3-xiaomi-wayne` built 2026-12-22) confirmed DVFS control at register level; see "On-device measurement (2026-12-24)" below.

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

## On-device measurement (2026-12-24)

Measured over SSH through the owner's PC hop on the running ChiepOS phone
(serial `884402d`), kernel `7.2.15-sdm660` `#3-xiaomi-wayne` built
2026-12-22 18:07:39 UTC (current port image; no image flashed, no partition
written for the test). Raw logs:
`/opt/data/kanban/boards/linux-wayne-mainline/workspaces/t_eee3bf9a/probe1.txt`
(probe), `probe4.txt` (per-OPP sweep), `pin1.txt` (pinned-cap test).

- Both policies are `cpufreq-dt` with governor `schedutil`:
  `policy0` 21 OPPs `300000..1824000`, `policy1` 28 advertised OPPs
  `300000..2342400`. The OPP tables come from the OSM LUTs, not a fixed DT
  list (`kernel/0004-clk-qcom-sdm660-cpu-osm-driver.patch`).
- Pinned-max test: with `scaling_max_freq=300000` on both policies,
  `scaling_cur_freq` read `300000/300000` and stayed there while four busy
  loops ran (the cap is enforced). Releasing the cap under the same load moved
  the clusters to `1171200/2035200`; after the load they fell back to
  `300000/1574400`. Original limits were restored (trap on exit).
- Register-level readback via `clk_summary` (`clk_ops.recalc_rate` reads the
  OSM `DCVS_PERF_STATE_DESIRED_REG`, so the value is the hardware register,
  not the cpufreq cache): every `policy0` rate and every `policy1` rate up to
  `2112000` read back exactly. For `policy1`:
  `req=2188800 ccf=2208000000`, `req=2265600 ccf=2208000000`,
  `req=2342400 ccf=2208000000` — the top three advertised perfcl OPPs are
  never programmed (see finding below).
- Boot dmesg (root): `pwrcl_efuse: efuse 0x3040008c -> speedbin 1`,
  `pwrcl: 21 LUT rows loaded`, `perfcl: 26 LUT rows loaded`, both clusters
  `enabled` without a TZ rejection.

## Finding: perfcl top OPPs not programmable on speedbin 1

wayne fuses speedbin 1. `qcom,perfcl-speedbin1-v0` in patch 0004 holds
26 LUT rows, max `2208000 kHz`, while the shared `cpu_perf_sdm660_opp_table`
advertises 28 rates up to `2342400 kHz`. `clk_osm_determine_rate` rounds any
rate above `2112000` up to the highest LUT row (`2208000000`), so `policy1`
reports `cpuinfo_max_freq=2342400` while hardware runs `2208000` at best.
`policy1/stats/time_in_state` still logs the requested rates (the top rate
accumulated ticks), which made `2342400` look "genuinely reachable" in the
2026-12-21 measurement — that claim is wrong for speedbin 1.

Fix staged: `kernel/0010-arm64-dts-qcom-sdm660-perfcl-opp-match-speedbin1.patch`
drops `opp-2188800000/2265600000/2342400000` and adds `opp-2208000000` (the
row that exists in `qcom,perfcl-speedbin1-v0` in patch 0004 - nothing
invented), making `cpu_perf_sdm660_opp_table` identical to the speedbin-1
LUT (26 rows). `pwrcl` is already exact (21 rows = 21 OPPs, max `1824000`).
The patch applies cleanly on top of patch 0004 (verified against the fork
base). Still pending: port-image CI build + on-device re-check after the
fixed image is flashed.

## What remains unverified

Voltage and current accuracy are still unproven: the series supplies open-loop
corner voltages from DT with no CPRh (`OSM-PR239-INVENTORY.md:77-83`), so the
frequency is real but the voltage at each rate is an assumption. Sustained
top-rate stability and the 70 °C thermal-throttle path are separate open tasks
(thermal cooling maps).
