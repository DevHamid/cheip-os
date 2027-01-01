# sdm630 CPU idle states — verified encoding and node shape (7.2.15 tree)

Verification only. No patch is written here; task t_6e7290d5 owns the patch.

## Sources read (all fetched this run, not remembered)

- `DevHamid/linux-sdm660`, branch `wayne-cheip` @ `bf699c353223f1d647debc725c3b7d01e4b367bc`
  → `arch/arm64/boot/dts/qcom/sdm630.dtsi`, 2779 lines.
- Tag `v7.2.15-sdm660` (@ `4230b3d7516f…`): the same file is **byte-identical**
  to `wayne-cheip` (`diff` empty), so every line number below is valid for both.
- `arch/arm64/boot/dts/qcom/sdm660.dtsi` and `sdm660-xiaomi-wayne.dts`: **no**
  `idle-states` / `arm,psci-suspend-param` / `cpu_sleep` reference — the board DTS
  does not override the SoC idle states.
- LKML thread `[PATCH 0/2] arm64: dts: qcom: sdm630: Fix the CPU idle states`
  (Fabricio Akio via B4 Relay, 2026-10-11) and its replies (see Citations).

## 1. What the tree actually has

`sdm630.dtsi` currently carries **four** idle-state nodes, not five, and **two**
per-CPU lists, not one:

| node | line | `idle-state-name` | `arm,psci-suspend-param` | class |
|---|---|---|---|---|
| `pwr_cpu_sleep_0: cpu-sleep-0-0` | 200-207 | `pwr-retention` | `0x00000002` | retention |
| `pwr_cpu_sleep_1: cpu-sleep-0-1` | 209-217 | `pwr-power-collapse` | `0x40000003` + `local-timer-stop` | power collapse |
| `perf_cpu_sleep_0: cpu-sleep-1-0` | 219-226 | `perf-retention` | `0x00000002` | retention |
| `perf_cpu_sleep_1: cpu-sleep-1-1` | 228-236 | `perf-power-collapse` | `0x40000003` + `local-timer-stop` | power collapse |

`entry-method = "psci"` sits at **sdm630.dtsi:198** (inside `idle-states {` at 197).

CPU references (all eight CPUs list exactly two states):

- `cpu0..cpu3` (`cpu@100..103`, perf cluster): lines **66, 82, 93, 104** —
  `cpu-idle-states = <&perf_cpu_sleep_0 &perf_cpu_sleep_1>;`
- `cpu4..cpu7` (`cpu@0..3`, pwr cluster): lines **115, 131, 142, 153** —
  `cpu-idle-states = <&pwr_cpu_sleep_0 &pwr_cpu_sleep_1>;`

The "five states per CPU" in the task body is the cover letter's count of the
**pre-fix list**, which mixed CPU and cluster levels: each CPU named five nodes —
2 CPU-level + 3 cluster-level. Quoting the cover letter
(`20261011-sdm630-idle-states-v1-0-3181d488dc0f@gmail.com`):

> Of the five idle states sdm630.dtsi gives each CPU, four are never entered.
> The three cluster states use PSCI parameters that are not in the encoding the
> vendor kernel uses, and cpuidle records no successful entry into them.

The three cluster nodes were already removed from this tree by `d7b264b1ba6f`
(see §3). For the record, at `c1c2d3dd` (its parent) they were
`pwr_cluster_sleep_0/1/2` (`sdm630.dtsi:270, 280, 290`, `0x400000f2/f3/f4`,
named `*-cluster-dynamic-retention` / `*-cluster-retention`) and
`perf_cluster_sleep_0/1/2` (`:300, 310, 320`, same params) — 6 nodes total,
3 per CPU. None of them is retention in the PSCI sense: all six set bit 30.

## 2. Retention vs power collapse, and the correct retention parameter

**Retention = `0x00000002`. Power collapse = `0x40000003`.**
The only difference is **bit 30** (`0x40000000`).

Encoding, from the tree itself:

- `include/uapi/linux/psci.h:85-89` — PSCI 1.0 extended `power_state`:
  `PSCI_1_0_EXT_POWER_STATE_ID_MASK 0xfffffff` (bits 27:0),
  `PSCI_1_0_EXT_POWER_STATE_TYPE_SHIFT 30`,
  `PSCI_1_0_EXT_POWER_STATE_TYPE_MASK (0x1 << 30)`.
- `include/uapi/linux/psci.h:75-82` — the PSCI 0.2 encoding (StateID bits 15:0,
  type bit 16, affinity bits 25:24). `0x00000002` is valid under **both**
  encodings, so it cannot be rejected by `psci_power_state_is_valid()` either way.
- `drivers/firmware/psci/psci.c:92-99` — `psci_power_state_loses_context()`
  returns `state & TYPE_MASK`: bit 30 set ⇒ the state loses context, i.e. it is a
  power-down, not retention. Retention must have it **clear**.
- `drivers/firmware/psci/psci.c:101-108` + `drivers/cpuidle/cpuidle-psci.c:232-247`
  — the DT value is read from `arm,psci-suspend-param` and validated; it is passed
  to CPU_SUSPEND unchanged, so the DT value *is* the firmware's `power_state`.

Vendor decoding (authoritative for this SoC), Konrad Dybcio,
`2e5bfe2f-f639-4c55-bb4e-e8893e9f098d@oss.qualcomm.com` (2026-10-15):

```
C2D, no cluster state    2        0x00000002
C3, no cluster state     3        0x40000003
pwr/perf L2 D2D + C2D    L2 2     0x01000022
pwr/perf L2 D2D + C3     L2 2     0x41000023
pwr/perf L2 D2E + C3     L2 3     0x41000033
pwr/perf L2 D4 + C3      L2 4     0x41000043
System PC + L2 D4 + C3   sys3,L2 4 0x42000343
```

C2D (`0x00000002`) is the retention state, C3 (`0x40000003`) the power collapse.
Patch 2/2 of the thread
(`20261011-sdm630-idle-states-v1-2-3181d488dc0f@gmail.com`, committed as
`04a148b9cdf6` "arm64: dts: qcom: sdm630: Fix the CPU retention idle state
parameter") makes exactly that change, and carries
`Reviewed-by: Konrad Dybcio <konrad.dybcio@oss.qualcomm.com>`
(`1be0ad8d-cf9d-4d54-9c16-e9e3213717ed@oss.qualcomm.com`).

**Consequence for the patch: the retention parameter is already correct in
`wayne-cheip` — `0x00000002` on both retention nodes (lines 203 and 222).
Nothing changes there.** The remaining work is deletion only.

## 3. `entry-method` and whether any retention parameter changes

- `entry-method = "psci"` **stays as-is** (`sdm630.dtsi:198`). The binding makes it
  `const: psci` for ARM64 with `enable-method = "psci"` CPUs
  (`Documentation/devicetree/bindings/cpu/idle-states.yaml:331-341`), and
  `psci.yaml:89-99` requires `arm,psci-suspend-param` in every state node under an
  `entry-method = "psci"` idle-states node. There is no DT value for OSI vs PC
  mode — that is a runtime PSCI call, see below.
- **No** `arm,psci-suspend-param` on a remaining node changes: both retention
  nodes already read `0x00000002`.
- Do **not** add `local-timer-stop` to retention: per
  `idle-states.yaml:390-394` its presence means the local timer control logic is
  lost on entry; the retention nodes correctly omit it. Both power-collapse nodes
  carry it (lines 216, 235) and both go away with them.
- `entry-latency-us` / `exit-latency-us` / `min-residency-us` on the retention
  nodes (338/423/200 at 204-206, 154/87/200 at 223-225) are untouched — the
  accepted series changed no timing values.

Why PC mode fails and why nothing in DT can fix it: `psci.c:783-799` sets
"Default to PC mode" (`psci_set_osi_mode(false)`) at PSCI 1.0 init; the firmware
answers `PSCI_RET_DENIED` (`include/uapi/linux/psci.h:134`, value `-3`), printed
by `psci.c:171-172` as `failed to set PC mode: -3`. OSI is only switched on when
the DT describes PSCI power domains (`drivers/cpuidle/cpuidle-psci-domain.c:158-164`),
and the hierarchical topology is only used in OSI mode
(`drivers/cpuidle/cpuidle-psci.c:252-255`). A flat `cpu-idle-states` list cannot
express "only the cluster's last running CPU may request this", which is why the
cluster states cannot simply be re-encoded in this list — Fabricio Akio measured
that with `0x41000043` in the flat list the firmware returns DENIED to nearly
every request and battery current roughly doubles
(`CANxzQdH3eC97bb+eef=wizrxoB4XfvROzg8iHFxCrN_a+TZiSg@mail.gmail.com`, 2026-10-20).
Konrad Dybcio accepted dropping them: "Temporarily, yes"
(`4455607d-53b1-46fc-934f-7e7ae8f3d8@oss.qualcomm.com`, 2026-10-23).

## 4. Exact change this verification licenses

**Delete** (node + the phandle in every CPU list that names it):

1. `pwr_cpu_sleep_1: cpu-sleep-0-1` — `sdm630.dtsi:209-217`
   (`pwr-power-collapse`, `0x40000003`, 515/1821/1000, `local-timer-stop`)
   and drop `&pwr_cpu_sleep_1` from lines 115, 131, 142, 153.
2. `perf_cpu_sleep_1: cpu-sleep-1-1` — `sdm630.dtsi:228-236`
   (`perf-power-collapse`, `0x40000003`, 262/301/1000, `local-timer-stop`)
   and drop `&perf_cpu_sleep_1` from lines 66, 82, 93, 104.

**Keep, unchanged, final parameter `0x00000002`:**

- `pwr_cpu_sleep_0: cpu-sleep-0-0` — `sdm630.dtsi:200-207`
  (`pwr-retention`, 338/423/200, no `local-timer-stop`).
- `perf_cpu_sleep_0: cpu-sleep-1-0` — `sdm630.dtsi:219-226`
  (`perf-retention`, 154/87/200, no `local-timer-stop`).

Both must survive: they belong to different clusters (`cpu-map` cluster0/cluster1,
`sdm630.dtsi:159-195`), so deleting one leaves a cluster with no idle state.

Resulting shape: `idle-states { entry-method = "psci"; }` holding exactly two
`arm,idle-state` nodes, `arm,psci-suspend-param = <0x00000002>` on both, each CPU
naming one phandle.

## 5. Cross-check against what already exists

- Branch `idle/t6e7290d5-interim` @ `8d34b518dadf572c96c94aace13fc6082888093f`
  (built green in DTS check run 49699961189 per the previous attempt on this card;
  I re-fetched the file myself) contains exactly that shape: 2761 lines, two
  `idle-states` nodes, `arm,psci-suspend-param = <0x00000002>` at 203 and 213,
  one phandle per CPU. Diff against `wayne-cheip` is the 8 phandle edits plus the
  two deleted nodes — nothing else.
- `devices/xiaomi-wayne/kernel/0002-arm64-dts-qcom-sdm630-keep-only-retention-idle-state.patch`
  in `DevHamid/cheip-os` implements the same deletion. It matches this note, so it
  needs no correction on the encoding question.

## 6. Not verified here

- No hardware, no boot, no `state*/usage` reading. Current numbers in the thread
  are the Moto X4 (SDM630) measurements by Fabricio Akio, not wayne.
- Cluster/system idle is **not** restored by any value in this list. It needs the
  PSCI power-domain description (`0x41000043` per cluster domain-idle-state,
  `0x42000343` system power collapse, per Konrad's decode and Fabricio's plan in
  `CANxzQdH3eC97bb…`). Out of scope for this task.

## Citations

| # | Claim | Citation |
|---|---|---|
| 1 | Current node set, line numbers, params | `DevHamid/linux-sdm660` `wayne-cheip` @ `bf699c35`, `arch/arm64/boot/dts/qcom/sdm630.dtsi:197-237`, `:66,82,93,104,115,131,142,153` (identical in tag `v7.2.15-sdm660` @ `4230b3d7`) |
| 2 | Cluster states dropped, vendor cluster encoding | commit `d7b264b1ba6f78aa366db5a968e71d0c3bd05f16` "arm64: dts: qcom: sdm630: Drop the cluster idle states" (Fabricio Akio, committed by Alexey Minnekhanov 2026-11-17) |
| 3 | Retention param `0x40000002` → `0x00000002` | commit `04a148b9cdf6c05ad3c20dd5bea441aac1595504` "…Fix the CPU retention idle state parameter"; patch 2/2 `20261011-sdm630-idle-states-v1-2-3181d488dc0f@gmail.com` |
| 4 | Bit 30 = state loses context | `include/uapi/linux/psci.h:85-89`; `drivers/firmware/psci/psci.c:92-99` |
| 5 | Vendor state table (C2D `0x2`, C3 `0x40000003`) | Konrad Dybcio, `2e5bfe2f-f639-4c55-bb4e-e8893e9f098d@oss.qualcomm.com`, 2026-10-15 |
| 6 | Retention patch reviewed | Konrad Dybcio, `1be0ad8d-cf9d-4d54-9c16-e9e3213717ed@oss.qualcomm.com`, 2026-10-15 |
| 7 | Firmware denies PC mode; flat list cannot express last-CPU rule | `psci.c:783-799`, `:161-174`; `include/uapi/linux/psci.h:134`; cover letter `20261011-sdm630-idle-states-v1-0-3181d488dc0f@gmail.com`; Fabricio Akio `CANxzQdH3eC97bb+eef=wizrxoB4XfvROzg8iHFxCrN_a+TZiSg@mail.gmail.com` |
| 8 | Dropping cluster states accepted as temporary | Konrad Dybcio, `4455607d-53b1-46fc-934f-7e7ae8f3d8@oss.qualcomm.com`, 2026-10-23 ("Temporarily, yes") |
| 9 | `entry-method = "psci"` required, param required | `Documentation/devicetree/bindings/cpu/idle-states.yaml:331-341`, `:372-379`; `Documentation/devicetree/bindings/arm/psci.yaml:89-99` |
| 10 | `local-timer-stop` semantics | `Documentation/devicetree/bindings/cpu/idle-states.yaml:390-394` |
| 11 | OSI only via PSCI power domains | `drivers/cpuidle/cpuidle-psci-domain.c:158-164`; `drivers/cpuidle/cpuidle-psci.c:252-255` |

Archive pages used for 5-8: `https://lkml.indiana.edu/2610.1/{07131,07130,07132,18440,18449}.html`,
`https://lkml.indiana.edu/2610.2/{11285,18609}.html`.
