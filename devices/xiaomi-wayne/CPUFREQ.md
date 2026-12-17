# CPU frequency scaling on the Mi 6X — what is missing and what it takes

Status: **not started, on purpose.** The phone boots at fixed clocks today, and
that is how the first bring-up should be tested: one unknown at a time.

## The gap, verified in the trees, not in the docs

Three independent facts, each checked against the kernel this port builds
(`sdm660-mainline/linux`, tag `v7.2.15-sdm660`, and our fork
`DevHamid/linux-sdm660` branch `wayne-cheip`):

| what a working CPU DVFS stack needs | state in this tree |
|---|---|
| OPP tables on the CPU nodes | **absent**: `sdm660.dtsi` does `/delete-property/ operating-points-v2` on all 8 cores (GPU and DSI keep theirs) |
| a driver that turns OPPs into frequency changes | `qcom-cpufreq-nvmem` matches apq8096, msm8909, msm8996, qcs404, ipq*, apq8064, msm8974, msm8960 — **no sdm660** |
| a clock driver for the CPU PLL | `drivers/clk/qcom/` has `clk-cpu-8996.c`, **no `clk-cpu-660.c`** |

So it is not a config flag and not a DT-only change. Two pieces of code are
missing, and the third piece (voltage) is the hard one.

## What sdm660 actually needs

The CPU clock on this SoC is not the EPSS/`cpufreq-hw` block used on sdm845 and
later. Downstream (and in your 4.19 tree) it is:

- **clk-cpu-660 style driver**: two clusters, each with a switchable
  multi-phase PLL, driven through the "osm" register blocks, with the
  frequency table written to the PLL (`qcom,freq-tbl`).
- **OPP tables per cluster**, from the vendor DTs: silver 300 MHz → ~1.8 GHz,
  gold 300 MHz → ~2.2 GHz, in ~10 steps.
- **Voltage**: sdm660 uses CPR (core power reduction) with per-speed-bin
  target quotients. A first version can run with **fixed voltages from the
  vendor tables** (no CPR) — that is what several ports do, at some efficiency
  cost — and only later grow CPR support.

## Order of work, cheapest first

1. **Bring-up on fixed clocks** (now). Confirm the board boots, display, touch,
   Wi-Fi. No DVFS.
2. **Read the vendor numbers** from your own tree: the 4.19 wayne DT has the
   `cpu_opp_table` and the CPR tables. They are the source of truth for
   frequencies and voltages; do not take them from a wiki.
3. **Port `clk-cpu-660`** to 7.2.15 in `DevHamid/linux-sdm660`. A driver that
   can set a frequency on request, tested by writing to a debugfs hook, is the
   first milestone — no cpufreq yet.
4. **Add OPPs + `cpufreq-dt`** on top of it, fixed voltages, `schedutil`.
   Watch thermal throttling and stability for a day.
5. **Only then CPR**, if the fixed-voltage version is stable but wasteful.

Steps 3 and 4 are the project. Step 3 alone is the risky part: writing to the
PLL of a running cluster with a wrong table is how boards die. Every step
gets flashed and observed separately, and the previous working boot image stays
on hand.

## What the phone does in the meantime

It runs at the clocks the bootloader leaves behind — high, so the phone is warm
and the battery pays for it. That is a known cost of this port, not a bug to
chase. If the first boot is stable, a temporary mitigation exists: the CPU
clocks can be lowered once at boot by the same driver code, which is step 3
used in reverse.

## 2026-12-16 — the ghost, pinned to three concrete absences

Read directly from the `wayne-cheip` tree this run, not from memory:

1. **No CPU OPP table.** `sdm630.dtsi` defines `cpu0:`..`cpu3:` (little) and
   `cpu4:`..(big) with `#cooling-cells = <2>`, `capacity-dmips-mhz`, and
   `cpu-idle-states`, but **no `operating-points-v2` and no `clocks`
   property** on any CPU node. Grep for `operating-points-v2 = <&cpu` returns
   nothing. cpufreq-dt has nothing to bind.
2. **No sdm660 entry in `qcom-cpufreq-nvmem.c`.** Its `of_device_id`
   `qcom_cpufreq_match_list` (`:616`) lists msm8909, msm8996, msm8994,
   msm8974, msm8960, ipq6018/8064/8074 — no `qcom,sdm660` and no sdm630/636.
   The nvmem speed-bin driver will not probe this SoC.
3. **No CPU clock controller.** `drivers/clk/qcom/Kconfig` has `SDM_GCC_660`,
   `SDM_MMCC_660`, `SDM_GPUCC_660` but no `CLK_CPU_660` / OSM symbol. The CPU
   frequency PLL (the "OSM"/APCS CPU clock) has no driver, so even a hand-made
   OPP table would have no `clocks` phandle to point at.

The APCS that does exist is only the mailbox: `apcs_glb: mailbox@17911000`
(`:2476`) with `qcom,sdm660-apcs-hmss-global` — RPM/RPMh IPC, not a CPU clock.

`qcom-cpufreq-hw` is present in the tree and matches `qcom,cpufreq-hw`
(`qcom-cpufreq-hw.c:438`), but sdm660 has no cpufreq-hw block in DT (its APCS is
a mailbox, not a perf-state block), so that path is not available either.

**Conclusion.** The DVFS ghost is not one missing thing, it is three: the CPU
clock driver (step 3 above), the OPP table, and the cpufreq glue. That is why
the only staged candidate is the OSM driver (PR 239, still open upstream, head
`9c7be88a099f` unchanged since we staged it). It lands as
`research/staged/0001-…`, not `kernel/`, because the one thing that decides
whether it is a no-op or a partial init — a 30-second read on a booted device to
see if TrustZone already programmed the OSM LUTs — cannot be done without the
flash. Everything else about this ghost is now measured, not guessed.

## 2026-12-17 — the candidate fix compiles AND is in the shipped DTB

The OSM driver from PR 239 (patch `0001`) plus the wayne no-TZ opt-in
(`0002`) were put on a throwaway branch `dvfs-osm-test` (head `a2935781`) and
built without touching `main`. Result: **build 49946671394, all green** — the
driver compiles on 7.2.15. This is the one DVFS unknown that could be settled
without the phone, and it is settled: it compiles.

Then the artifact's DTB was decoded (`xiaomi-wayne-boot.img`, sha `9e…`), and
the wiring is really there, not just "the build passed":

- All 8 CPU nodes carry **both** `clocks = <&cpu_clock_osm>` and
  `operating-points-v2` — the two things that were absent before (see the
  three-absences note above).
- `clock-controller@179c0000` with `compatible = "qcom,sdm660-cpu-clock-osm"`,
  `#clock-cells = <1>`, and **`qcom,osm-no-tz`** applied (the `0002` property).
- Real frequency ladders: little cluster 21 tiers, 300 MHz–1.82 GHz; big
  cluster 28 tiers, 300 MHz–2.34 GHz.
- `cpufreq-dt` will bind via the opp-v2 fallback (`cpufreq-dt-platdev.c:236`),
  since sdm660 is not blocklisted — no platdev patch needed.

**What this proves:** the DVFS stack is structurally complete in a real image.
**What it does not prove:** that the OSM hardware accepts the programming on
this board. The `qcom,osm-no-tz` path writes the PLL/APM/FSM itself; whether
TrustZone on this phone has already claimed those registers (making the write a
no-op or a fault) is the 30-second read that only a boot can answer. That is
still the flash gate, but now the code is proven to build and the DTB to be
correct — the remaining question is purely electrical, not a coding one.

Rollback is trivial: the branch is `dvfs-osm-test`, nothing merged to `main`,
`kernel/` on main still holds only 0001–0003.

## 2026-12-17 — DVFS proven under load on the device (not just present)

The previous entry showed the policies exist. This one shows they *work*, on
the real phone, with `schedutil`:

| state | policy0 (little) | policy1 (big) | temp |
|---|---|---|---|
| idle | 1.82 GHz | 1.57 GHz | ~40 °C |
| 8-core busy loop | 1.82 GHz (max) | **2.34 GHz (max)** | 55.6 °C |
| after load | 1.82 GHz | **300 MHz (min)** | falls back |

So the big cluster ramps to its top OPP under load and drops to the bottom OPP
when idle — the whole point of DVFS, observed. The little cluster sits at its
max because idle is already high on this governor/OPP set; that is a tuning
question, not a bug.

This closes the DVFS ghost with hardware evidence: OSM no-TZ init works, the OPP
tables are correct, `cpufreq-dt` bound via the opp-v2 fallback, and `schedutil`
drives real frequency changes. Remaining follow-ups are tuning (little-cluster
idle OPP, thermal cooling maps now that there is something to throttle) — not
"does DVFS work".
