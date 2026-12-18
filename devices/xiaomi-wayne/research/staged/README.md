# Staged, not applied

> **Update 2026-12-18:** `0001-clk-qcom-sdm660-cpu-osm-driver.patch` and
> `0002-wayne-osm-no-tz.patch` are byte-identical to `kernel/0004-...` and
> `kernel/0005-...`, which are applied to every build. The "not applied"
> statements below now apply only to the remaining files.

Patches here are **kept, reviewed, and deliberately not merged into `kernel/`**.
A file in `kernel/` is applied to every image we build. A file here is not.
Nothing in this directory is built; the port's `prepare-aports.sh` only copies
`kernel/*.patch`.

The point of keeping them in the repo rather than in a scratch directory is
that a scratch directory gets cleaned up. These did: the OSM patch was staged
under `/opt/data/cheip-os-work/t_8ff2141a/` and a disk cleanup removed it,
leaving `CONFLICTS.md` pointing at a path that no longer existed. A staged
patch that can disappear is not a decision, it is a bookmark.

## 0001-clk-qcom-sdm660-cpu-osm-driver.patch

- Source: `sdm660-mainline/linux` pull request 239, head commit
  `9c7be88a099fccffb1a48868b858f82cc4828aaf` (state: open when downloaded).
- 9 files, 2823 diff lines: the OSM clock driver, its Kconfig and Makefile
  entries, the DT binding, and DT changes for sdm630, sdm636, sdm660 and the
  whyred board.
- sha256 `f01cf62a356a0b247de61e8db469b3d7bb7d4a9ed0f2e267f0fe2d686b164cea`
- Re-fetch with:
  `gh api repos/sdm660-mainline/linux/pulls/239 -H "Accept: application/vnd.github.v3.diff"`

**Why it is staged and not applied.** See `CONFLICTS.md` row 3, which carries
the full reasoning. In short: the patch ships real voltage tables, so the old
"no voltage table" objection does not hold; but it adds `qcom,osm-no-tz` only
to the sdm636 whyred board and to no sdm630/sdm660 file, while our board is
precisely the one whose bootloader leaves OSM unprogrammed. The `cpu_clock_osm`
node has no `status` property, so the DT default enables it on probe.

Merging it as-is is either a no-op (the driver waits for LUTs nobody programs)
or a partial initialisation. Nobody has measured which, because no phone has
booted it. Landing it needs one of:

1. an `qcom,osm-no-tz` property for sdm660 that is correct for this SoC, or
2. a measured proof, from the phone, that TrustZone does program OSM here.

The second is a thirty-second read on a booted device. That is the owner's call
and it is the reason this file exists rather than a patch in `kernel/`.

## 0002-wayne-osm-no-tz.patch

The missing half of the DVFS story, and it corrects a mistake in the ruling.

`clk_osm_probe()` in the PR refuses to register unless the board node carries
`qcom,osm-no-tz`, because only the no-TZ init path (Linux programs PLL, GFMUX,
APM, FSM itself) is implemented. PR 239 sets that property **only** in
`sdm636-xiaomi-whyred-common.dtsi`, the one board it was tested on. So on wayne,
PR 239 alone gives the OSM node and **no clock provider at all** —
`cpufreq-dt` then sits in deferred probe.

That matters because it changes what "merge it blind" would do. The earlier
note in `CONFLICTS.md` worried about a partial initialisation; the actual
failure mode without this property is a driver that never registers. That is
safe, and it means PR 239 is testable on its own without risk to the hardware.

So the complete DVFS change is 0001 + 0002 together. Both stay here because
`CONFLICTS.md` row 4 rules that DVFS must land **with** the thermal cooling
maps, and those are not written yet: today the CPU zones trip at 70 °C
`passive` with nothing to act on, so DVFS without maps is faster heat rather
than less heat. That sequencing, not the driver, is what holds this back.

## 0003-tools-u128-header-fix.patch

An alternative to disabling BTF: it repairs the `__u128` failure in the host
`tools/` build instead of turning the feature off. Not applied, because BTF buys
nothing on a phone and disabling it was the smaller change. Kept because if BTF
is ever wanted back, this is the starting point.
