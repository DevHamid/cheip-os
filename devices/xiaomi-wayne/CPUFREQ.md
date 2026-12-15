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
