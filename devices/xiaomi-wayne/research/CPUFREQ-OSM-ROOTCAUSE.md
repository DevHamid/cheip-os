# Why the wayne CPU clusters ignore frequency requests — OSM root cause

Status: **2026-12-26, source analysis only.** No image was built, flashed or
booted for this note; everything below is derived from the patch series in
`kernel/` and from the two on-device measurements already recorded in
`../CPUFREQ.md`. The one patch it produces (`kernel/0022-…`) is unverified on
hardware and says so.

## The observation to explain

`../CPUFREQ.md:88-102`: with `scaling_max_freq` at the 300 MHz floor and at the
table top alike, a PMU cycle count and an independent fixed-iteration loop both
read **pwrcl ≈ 1379 MHz** and **perfcl ≈ 599 MHz** (ratio 1.00, expected
6.08 / 7.81). `../CPUFREQ.md:117-129` shows the three layers disagree:
`scaling_cur_freq` follows the request, the clock tree clamps 2265600/2342400
to 2208000, the silicon does not move at all.

**Neither measured rate exists in any OPP.** pwrcl's table is
`300000…1324800, 1401600, …, 1824000` and perfcl's is
`300000…576000, 652800, …, 2342400` (`kernel/0004-clk-qcom-sdm660-cpu-osm-driver.patch:1509`
and `:1435`; the same 21/28 lists are what the phone advertises,
`../CPUFREQ.md:77-82`). So no cpufreq policy, governor, thermal state or OPP
rounding can have produced 1379.8 / 599.4 MHz: the clusters are running on
whatever parent the bootloader left them on. perfcl's 599.4 MHz coincides with
`gpll0` = 600 MHz in `clk_summary` (`../CPUFREQ.md:154-156`), i.e. the APCS
RCG's source select is still on its safe/aux parent, which is exactly what the
working lavender port calls index 0
(`devices/xiaomi-lavender/kernel/0010-clk-qcom-sdm660-cpu-osm-cprh.patch:1875-1879`).

## Ranked causes

### 1. The OSM sequencer has no clock: `apcs osm_clk_src` is never programmed (no-TZ path) — cause

The FSM that reprograms the cluster PLL, the GFMUX and the APCS RCG is clocked
by `osm_clk_src`, which lives in the APCS common window, not in the OSM window.
The DT has carried that window since PR 239 — `reg`/`reg-names` include
`apcs_common` at `0x179d1000`
(`kernel/0004-clk-qcom-sdm660-cpu-osm-driver.patch:1375-1384`, and the sdm630
and whyred nodes at `:532` and `:923`) — but the driver **never maps it and
never writes it**: the only `apcs_common` occurrences in 0004 are the DT
`reg-names` lines, and the register defines stop at `ENABLE_REG` 0x1004,
`DCVS_PERF_STATE_DESIRED_REG` 0x1f10 and `OSM_CORE_TABLE_SIZE` 0x2000
(`:1678`, `:1686`, `:1690`).

Downstream does not leave this to chance. The lavender port, same SDM660 OSM v1
block, same driver lineage, programs it to 200 MHz before the FSM is started:
`clk_osm_setup_apcs_osm_clk()` writes `CFG_RCGR 0x130` = src_sel 1, divider 2
(GPLL0/3) and kicks `CMD_RCGR 0x12c`
(`devices/xiaomi-lavender/kernel/0010-clk-qcom-sdm660-cpu-osm-cprh.patch:1692-1721`),
from probe, right after mapping `apcs_common`
(`:1989-1996`), and its header lists "aux_clk (300 MHz) + cpr_clk (19.2 MHz) +
**osm_clk_src (200 MHz) setup**" as one of the SDM660 bring-up items it had to
add on top of PR 239 (`:313-321`). That port's README reports cpufreq as
working with true physical scaling (`devices/xiaomi-lavender/README.md:26`).

wayne is the board that needs this: it is the `qcom,osm-no-tz` board
(`kernel/0005-wayne-osm-no-tz.patch:25-28`), and 0004's probe refuses to run
without it because "only the no-TZ init path is implemented"
(`kernel/0004-…patch:2725-2727`). On that path Linux does the PLL/GFMUX/APM
setup and loads the FSM microcode (`:1739-1783`, `:2778-2780`) — and stops
there. TrustZone is the thing that normally brings `osm_clk_src` up, and on
wayne TrustZone has done nothing.

Result: the FSM has microcode and an enable bit (`clk_osm_enable()` writes
`ENABLE_REG` = 1, `:2296-2306`, called at `:2685`), but no clock to execute on.
Every `DCVS_PERF_STATE_DESIRED_REG` write lands and no transition is ever taken
— the desired register keeps the last request while the cluster stays on its
boot parent. This is symmetric across both clusters because the clock is shared,
which matches the observation (both frozen) where a per-cluster bug would not.

**Fix:** `kernel/0022-clk-qcom-sdm660-osm-give-the-fsm-its-200mhz-clock.patch`
maps `apcs_common` and sets `osm_clk_src` to 200 MHz before any cluster is
enabled, and logs the value that was there first.

**How to falsify it:** the patch prints `apcs osm_clk_src boot cfg=0x…`. If that
already decodes to src_sel 1 / div 2 (200 MHz) on wayne, the write is skipped,
the patch is a no-op, and the cause is 1b below rather than 1a.

### 1b. The RCG handover sequence is also missing (same gap, no patch)

Downstream parks the cluster on the RCG's index-0 source and *then* enables the
FSM, before moving to a boot rate
(`devices/xiaomi-lavender/kernel/0010-…patch:1875-1887`). wayne does the
opposite order and writes no index 0: `clk_osm_enable()` first, then
`clk_osm_set_rate(table[0])` (`kernel/0004-…patch:2684-2694`). Not patched here:
it is unobservable offline and, unlike 1a, there is no evidence it is needed
once the block clock exists (index 0 is 300 MHz, the same rate table[0] already
writes).

### 2. The driver reports the request, not the hardware — real defect, already fixed by 0021

`clk_osm_set_rate()` writes the LUT index and returns 0 without reading
anything back (`kernel/0004-…patch:2239-2252`), and `clk_osm_recalc_rate()`
reads the *same* `DCVS_PERF_STATE_DESIRED_REG` (`:2254-2264`). So `clk_get_rate()`,
`cpufreq-dt`'s `.get`, `scaling_cur_freq` and `time_in_state` are all a mirror
of the last request — which is why the OSM "looked like it worked" on
2026-12-21 (`../CPUFREQ.md:26-36`). `kernel/0021-…patch:110-135` now reads
`DCVS_PERF_STATE_CURRENT_REG` (0x1f14) and `:96-107` waits for the transition
and logs one `dev_err` per boot when it never happens.

This is a *reporting* bug, not the reason the clock is flat: it cannot explain
1379.8 / 599.4 MHz, but it is the reason the flat clock went unnoticed for four
days.

### 3. OPP/LUT mismatch at the top of the perfcl table — real, already fixed by 0021

Speed bin 1 (QFPROM 0x3040008c >> 29 = 1, `../CPUFREQ.md:66-69`) has no LUT row
for 2265600/2342400 — its top row is 2208000 — and PR 239 had dropped the
2188800 row that exists in both bins. So `clk_osm_determine_rate()` silently
clamped requests for the top two OPPs to 2208000 and `clk_osm_find_index()`
failed on 2188800 (`kernel/0004-…patch:2266-2294`, `:2222-2237`;
`../CPUFREQ.md:104-115`). `kernel/0021-…patch:156-194` fixes both sides: the
perfcl OPP table now ends at 2208000 and the bin-1 LUT gains the 2188800 row
(27 OPPs = 27 LUT rows; pwrcl was already 21/21, `../CPUFREQ.md:21-24,66-71`).

Real, worth keeping, but it only ever affected the two top rows — it cannot
make a 300 MHz request run at 1379 MHz.

### 4. Thermal / cooling maps — ruled out

`kernel/0006-arm64-dts-qcom-sdm630-cpu-thermal-cooling-maps.patch:45-58,64-76`
adds passive stages at 70/80/90 °C with state windows 1..20 (cpu4) and 1..27
(cpu0). Nothing was tripped during the measurement: the hottest zone read 64 °C
before the run and 59.5 °C after, and `pwr-cluster-thermal`'s 70 °C passive trip
was never crossed (`../CPUFREQ.md:137-141`). Even when tripped, a cooling device
can only lower `max_state`; it cannot pin a cluster at a rate that is not in the
OPP table.

### 5. DVFS governor pinning — ruled out

`kernel/config-additions:59-61` adds only the clock symbol; there is no governor
override, and the pmOS base config's default (`schedutil`) is what ran. More
decisively, a governor can only select OPP rates, and 1379.8 / 599.4 MHz are not
OPP rates (see above).

## What this does not establish

- No OSM register was read on wayne: `CONFIG_STRICT_DEVMEM=y` blocks a
  `/dev/mem` map of `0x179c0000`/`0x179d0000`, so "the FSM is not running" is
  still an inference from the flat clock plus the missing clock setup, not a
  readback (`../CPUFREQ.md:143-158`). Patch 0022 is written so that the next
  boot answers it in one dmesg line.
- Voltage stays open-loop: the OPP tables carry no `opp-microvolt` and cpu0..7
  have no `cpu-supply`, so nothing programs the CPU rail
  (`research/osm-open-loop-voltage-audit.md`). A working OSM would therefore be
  fast and unverified, not fast and safe.
- The 1379.8 MHz pwrcl figure is *not* explained by 1a alone (perfcl on
  `gpll0` = 600 MHz is): if pwrcl boots on its own PLL rather than on GPLL0,
  its boot parent is a rate the LUT cannot produce, which is consistent with
  "nobody ever programmed it" but needs the register dump to confirm.
