# Features we deliberately do not run together

Owner rule for this port: make it as feature-rich as the hardware allows, **but if two
features conflict, do not push both — skip one and say so**. This file is that register.
It is the honest answer to "what did we choose not to have, and what does it cost".

Every ruling below is either **verified in the tree** (`file:line` in
`sdm660-mainline/linux@v7.2.15-sdm660`) or **stated as a hypothesis** to be confirmed by
the task named next to it.

| # | Pair | Type | Ruling | Why | Confirmed by |
|---|---|---|---|---|---|
| 1 | `cpuidle.off=1` vs the interim idle-state fix | hard | The flag goes in the **same flash** as the DT fix | Keeping both makes the fix a no-op: the cmdline switch disables cpuidle entirely, so nothing can enter the corrected states | `idle` task |
| 2 | Interim idle fix vs PSCI power domains | supersede | Ship the interim one first, then replace it — never both | The interim fix is a subset (drop cluster states). The domain description is what actually expresses "only a cluster's last CPU may request a cluster state" | `idle` → `psci` |
| 3 | CPU frequency (OSM) vs CPRh voltage | hard | **Not pushed — held for the owner.** See the assessment below | PR 239 *does* ship voltage tables (`qcom,{pwr,perf}cl-corner-uv`, 21/27 corners) so the table is not the gap — the gap is that the patch adds no `qcom,osm-no-tz` to sdm630/sdm660, so the driver waits on TrustZone to program the LUTs that our bootloader leaves unprogrammed | `cpufreq` task |

| 4 | CPU frequency vs thermal cooling maps | sequencing | Land the cooling maps with DVFS, not after | Today `cpuss*-thermal` trips at 70 °C `passive` with **no** cooling map, and `#cooling-cells` on cpu0-7 is inert without cpufreq. DVFS without maps is faster heat, not less heat | `thermal` task |
| 5 | OSM cpufreq vs firmware LMH (`QCOM_LMH=m`) | overlap | Measure both, do not disable LMH blind | LMH throttles in firmware, OSM in the OS. Double-throttling is a measurement question, not a build question | `cpufreq` task |
| 6 | IPA v2.6L port vs mainline `ipa` (v3.1+) | hard | Mutually exclusive in config **and** DT | Both claim `qcom,ipa`. The vendor DTS says `qcom,ipa-hw-ver = <6>` (v2.6L); `drivers/net/ipa/data/` has no sdm660 entry. One driver family at a time, and say which in the patch header | `ipa` task |
| 7 | Internal PM660L analog codec vs `wcd9335`/`wsa881x` | hard | Internal path only | postmarketOS already builds `SND_SOC_MSM8916_WCD_ANALOG/DIGITAL` + `SND_SOC_QDSP6` and explicitly disables WCD9335/WSA881X. Two codec families on one card is a probe fight | `audio` task |
| 8 | Camera streaming vs no CPU DVFS | sequencing | Camera after DVFS, or accept and record the heat | Streaming at fixed clocks on a SoC whose CPU thermal trips have nothing to act on is a heat source with no governor | `camera` task |
| 9 | THP `ALWAYS` vs `MADVISE` on 4 GB with zram | tradeoff | A/B only, not a conflict | `:896 CONFIG_TRANSPARENT_HUGEPAGE=y`, `:898 # ..._MADVISE is not set`. Both are legitimate; the question is which reclaims better on 4 GB | `config` task |

### Row 3, in detail (2026-12-16, after reading the actual PR 239 diff)
`sdm660-mainline/linux#239` (`9c7be88`, 9 files, +2602/-8) is a real and well-formed
enablement: `drivers/clk/qcom/clk-cpu-osm-sdm660.c` (new), `SDM_CPU_OSM_660`, the
DT bindings, and DT that restores `operating-points-v2` on every CPU plus
`cpu_clock_osm` with `qcom,{pwr,perf}cl-corner-uv` voltage tables and
`qcom,apm-threshold-voltage`. The worker's patch is byte-identical to the PR
diff and build-verified on a throwaway kernel branch. The earlier ruling —
"frequency without the voltage table" — is **superseded**: the tables are
in the patch.
What remains unverified is narrower and sharper:
- The `cpu_clock_osm` node has **no `status` property** in the sdm630/sdm660
  hunks, so the DT default enables it the moment the driver probes.
- `qcom,osm-no-tz` is added **only to the sdm636 whyred board**
  (`sdm636-xiaomi-whyred-common.dtsi`), and to **no sdm630/sdm660 file** — the
  patch's own comment there is "TZ does not initialise OSM on this device".
  Our board is the one where TZ does *not* initialise OSM.
So merged as-is, the nearest outcome is a driver that does not probe — and that
is now known precisely rather than guessed: `clk_osm_probe()` **refuses to
register** unless the node carries `qcom,osm-no-tz`, so without it wayne gets
the OSM node and no clock provider, and `cpufreq-dt` sits in deferred probe.
That is safe, and it means PR 239 is testable on its own. The missing property
is written and staged as `research/staged/0002-wayne-osm-no-tz.patch`; 0001 +
0002 together are the complete change. **Decision: keep it staged**, not merged. It lives in the repo at
`devices/xiaomi-wayne/research/staged/0001-clk-qcom-sdm660-cpu-osm-driver.patch`
(sha256 `f01cf62a…`, see that directory's README). The earlier staging path
under `/opt/data/cheip-os-work/` was removed by a disk cleanup, which is why the
artifact is now committed. Land it together with either an `osm-no-tz` for
sdm660 or a measured proof that TZ does program OSM here. The board task stays
open. This is the one ruling the owner should confirm while flashing, since the
probe is a 30-second on-phone read.


## What "skip" costs, in plain words

- **No mobile data** unless someone finishes the IPA v2 port. Calls and SMS do not need it;
  a browser does. This is the single biggest thing the phone cannot do.
- **No audio** until the machine driver series lands. That also means no voice calls,
  because voice runs through the ADSP.
- **No camera** until the two disabled DT nodes are enabled and a sensor driver is chosen.
  The CAMSS driver itself has been upstream since 2020 (`camss.c:5600`).
- **Warm phone** until CPU DVFS exists. The only limiters today are firmware LMH and GPU
  devfreq; the 70 °C CPU trips do nothing.

## Rule for adding a row

A conflict is real only if the two features would fight over the same resource at runtime
(same compatible, same codec path, same clock/voltage owner, or one disabling the other).
Two features that merely compete for attention are a priority, not a conflict — do not pad
this table with those.
