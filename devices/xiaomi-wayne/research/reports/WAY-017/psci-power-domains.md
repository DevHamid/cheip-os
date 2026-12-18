# WAY-017 fix report: idle and suspend, PSCI power domains

- Worker: worker-3-psci (Hermes fix worker), 2026-12-18
- Level: L2 (source-level design; no kernel build, no device access this run)
- Failing check addressed: WAY-017 (idle/suspend), successor of the interim
  retention-only idle patch
- Image hash / commit: none. This run produced no image and no patch file; it
  designs the patch from the tree, the vendor LPM table and the upstream
  bindings/drivers.
- Evidence base: `CONFLICTS.md` rows 1-2, `FEATURES.md`, `ASSESSMENT.md`,
  `PROGRESS.md` (idle sections), `TECHNICAL.md:189-195`,
  `research/idle-states-sdm630.md`, `research/EVIDENCE.md` E7/E13,
  `kernel/0002-arm64-dts-qcom-sdm630-keep-only-retention-idle-state.patch`,
  upstream `sdm630.dtsi` / `sdm670.dtsi` / `sdm845.dtsi` / `msm8916.dtsi`,
  `drivers/cpuidle/cpuidle-psci*.c`, `drivers/cpuidle/dt_idle_genpd.c`, and
  the downstream vendor LPM table in `sdm630-pm.dtsi`.

All upstream DTS line numbers below come from the read-only tree
`/opt/data/cheip-os-work/t_45f80fdb/ksrc-tag`, tag `v7.2.15-sdm660`
(commit `1bb1c3071574704f29e336a2a78f406a14ad9d12`). Its `sdm630.dtsi` is
md5-identical to the shipped tree (`7057b0aaae1c0d485f3e35917ca44f2a`), so the
line numbers are valid for what is built. The clone is shallow, so no per-file
upstream commit hashes could be resolved; file citations use the tree commit.

---

## 1. Verified current status (with citations)

### 1.1 The current DT

| item | state | evidence |
|---|---|---|
| `psci` node | `compatible = "arm,psci-1.0"; method = "smc";`, **no child power domains**, no label | `sdm630.dtsi:276-279` |
| `idle-states` node | `entry-method = "psci"`, four CPU states, **no `domain-idle-states` node** | `sdm630.dtsi:197-237` |
| CPU states (current) | pwr retention `0x00000002` 338/423/200; pwr power collapse `0x40000003` 515/1821/1000 + `local-timer-stop`; perf retention `0x00000002` 154/87/200; perf power collapse `0x40000003` 262/301/1000 + `local-timer-stop` | `sdm630.dtsi:200-236` |
| CPU references | cpu0-3 (perf, `reg = <0x100..0x103>`) at lines 66, 82, 93, 104; cpu4-7 (pwr, `reg = <0x0..0x3>`) at 115, 131, 142, 153 | `sdm630.dtsi:61-157` |
| `cpu-map` | `cluster0` = cpu4-cpu7 (pwr), `cluster1` = cpu0-cpu3 (perf) | `sdm630.dtsi:159-195` |
| `power-domains` on CPUs or `psci` | none | grep of `sdm630.dtsi` |
| `sdm660.dtsi` overrides | none for psci or idle states; its only `power-domains` properties are non-CPU consumers (rpmpd at 226 and 362-363, GCC at 340) | grep of `sdm660.dtsi` |
| MPM node | none (`qcom,mpm` does not appear in `sdm630.dtsi`) | grep of `sdm630.dtsi` |

### 1.2 What is already shipped and verified

| item | state | evidence |
|---|---|---|
| interim idle patch | `kernel/0002-...keep-only-retention-idle-state.patch` removes both power-collapse nodes and their second phandles; commit `7ab8f28ce7d03f91eafa888e4a12ab8849eda0f7` | the patch file |
| DTS check | run `49699961189`, branch `idle/t6e7290d5-interim` `8d34b51`: success, DTB 2.53 s, 59,901 B, decoded DTB has two retention states (`0x02`) and one phandle per CPU | `PROGRESS.md:32` |
| device cmdline | `cpuidle.off=1` removed from `deviceinfo:40`, verified absent in the published artifacts | `PROGRESS.md:453-471`, `:608-629`; `TECHNICAL.md:189-195` |
| hardware proof | **none**. No phone has booted the retention-only description and no standby current has been read | `PROGRESS.md:478-480` |
| kernel config | `CONFIG_ARM_PSCI_CPUIDLE_DOMAIN=y` in the pmaports kernel config | `research/PMAPORTS-ANALYSIS.md:91-93`; `EVIDENCE.md` E13 |

### 1.3 Firmware behaviour

- E7 records, on a Moto X4 (SDM630, same SoC family): PC mode is denied
  (`failed to set PC mode: -3`), only OS-initiated (OSI) mode works, and in
  OSI mode a cluster state may be requested only by the cluster's last CPU.
  Sources: `EVIDENCE.md` E7; `research/idle-states-sdm630.md` (LKML citation
  table).
- This has **not** been observed on wayne. No wayne boot log with the PSCI
  lines exists in the repo (searched for `failed to set PC mode`, `OSI mode`).
  The wayne bootloader is Xiaomi's, so the evidence is family-level only.

### 1.4 The PSCI encoding, verified

- PSCI 1.0 extended `power_state`: bits[30] = power-down type, bits[27:0] =
  state ID; affinity level lives in the state ID (bits[27:24]) for OSI.
  `include/uapi/linux/psci.h:75-89`, `:134`;
  `drivers/firmware/psci/psci.c:92-99` (`psci_power_state_loses_context()` is
  bit 30).
- The vendor composite values decode as: CPU C2D `0x2`, CPU C3 `0x40000003`,
  cluster L2 D2D + C2D `0x01000022`, cluster L2 D2D + C3 `0x41000023`, cluster
  L2 D2E + C3 `0x41000033`, cluster L2 D4 + C3 `0x41000043`, system E3
  `0x42000343`. Source: Konrad Dybcio's decode in the Oct-2026 LKML thread
  (`research/idle-states-sdm630.md`), independently confirmed by Fabricio
  Gasperini ("I had decoded the same values",
  `https://lkml.indiana.edu/2610.2/18609.html`).

### 1.5 Conflict rulings that apply

- `CONFLICTS.md` row 1: `cpuidle.off=1` and the idle fix must land in the same
  flash. Already done.
- `CONFLICTS.md` row 2: the interim fix is **superseded** by the PSCI
  power-domain description; ship the interim one first, then replace it,
  "never both". The final patch series must therefore replace patch 0002, not
  stack on top of it.

### 1.6 Unverified, stated plainly

- Whether wayne's firmware accepts OSI mode (family evidence only).
- Whether wayne's level-1 (cluster) state accepts the vendor composites.
- The exact entry/exit split of the vendor's single `latency-us` value (see
  4.3).

---

## 2. Root-cause analysis

### 2.1 A flat CPU list cannot express cluster idle

`cpu-idle-states` is a per-CPU list. An L2/cluster state is only legal when
*every* CPU in that cluster is idle, and in OSI mode the firmware expects the
*last* CPU to make the request on behalf of the cluster. A flat list has no way
to express "enter only when the last CPU of the cluster goes idle". Upstream
expresses exactly that with a generic power-domain (genpd) hierarchy: one CPU
power domain per CPU, parented to a cluster power domain, and the cluster's
`domain-idle-states` carrying the composite PSCI state. This is why the
Oct-2026 thread's root cause is "use PSCI power domains", not "fix a param".

### 2.2 Why PC mode fails and OSI is the only usable mode

In PSCI platform-coordinated (PC) mode the OS asks for a state and the
firmware decides what to do. SDM630 firmware denies the CPU power-collapse
request (`-3`; measured on the Moto X4, E7, not yet on wayne). The kernel's
`psci_set_osi_mode()` switches the firmware to
OSI mode, but `cpuidle-psci-domain.c` only calls it when the DT describes PSCI
power domains (`psci_pd_init()`, `use_osi = psci_has_osi_support()`). With no
`power-domain-*` children under `psci`, the kernel never tries, and the flat
`0x40000003` entries keep being denied and retried. The interim patch stops
the retry loop by deleting those entries; it does not fix the cause.

### 2.3 How OSI overrides the CPU state (the reason the composite matters)

In `cpuidle-psci.c`, only the deepest CPU state gets the domain-aware enter
hook (`psci_dt_cpu_init_topology()` sets
`drv->states[state_count - 1].enter = psci_enter_domain_idle_state`). That hook
does `pm_runtime_put_sync_suspend(pd_dev)`. When the domain powers off,
`psci_pd_power_off()` sets `ds->state = pd->state_idx` state's
`arm,psci-suspend-param`, and `psci_enter_domain_idle_state()` then passes
*that* value to `CPU_SUSPEND`, replacing the CPU's own state. Therefore:

- the domain state must be the **full composite** (cluster mode + CPU mode +
  affinity), not just a cluster mode;
- the composite asserts a CPU state, so the deepest CPU state must be the one
  the composite encodes. Cluster composites ending in `3` (C3) require the
  deepest CPU state to be C3. Requesting `0x41000043` while the CPU is merely
  in retention would describe the cores as powered down when the OS did not
  intend that.

The vendor table confirms the child requirements: `min-child-idx = <1>` for
D2D (child C2D), `<2>` for D2E and D4 (child C3) in `sdm630-pm.dtsi:115`,
`:126`, `:137`, `:208`, `:219`, `:230`.

### 2.4 Why the interim patch is a subset, and what it must not become

The interim patch leaves retention as the deepest state. Once a domain
hierarchy exists, the domain hook would run on *every* retention entry, and a
cluster retention composite (`0x01000022`) is consistent with that. But
retention is entered tens of times per second, so the genpd overhead would be
paid constantly, and no cluster power collapse could ever happen because the
CPU never asks for C3. The proper fix must restore C3 as the deepest CPU
state and add the C3-based cluster composites.

### 2.5 The system level is a different problem

`0x42000343` (system E3) is the vendor's level-2 state. It needs:

- `min-child-idx = <3>` (cluster D4 first), `qcom,notify-rpm` and
  `qcom,is-reset` (`sdm630-pm.dtsi:75-86`);
- an MPM wakeup description, which `sdm630.dtsi` does not have (no MPM node);
- care with the GPU: the dri-devel thread reports GPU stalls in system-level
  collapse, and Fabricio's planned series bundles the system state with the
  MPM.

Adding the system state without MPM/RPM handling can produce a phone that
does not wake. It is out of scope for this card's first patches; see 4.6.

---

## 3. Comparable implementations and upstream references

### 3.1 Upstream DTs (all at tree commit `1bb1c307`, `v7.2.15-sdm660`)

Base URL: `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/arch/arm64/boot/dts/qcom/`

| SoC | what it shows | lines |
|---|---|---|
| `sdm670.dtsi` (closest relative) | `idle-states` (CPU states `0x40000004` at 275/285), `domain-idle-states` with `cluster_sleep_0` (`0x4100c244` at 296), `cpu_pd0..7` and `cluster_pd` under `psci`, CPUs with `power-domains`/`power-domain-names = "psci"` | 269-301, 449-499 |
| `sdm845.dtsi` | same shape; `cluster_sleep_0` `0x4100c244` 3263/6562/9987 | 320-389, 712-781 |
| `msm8916.dtsi` | cluster retention `0x41000012` (221) and cluster power-down `0x41000032` (229) as two `domain-idle-state`s under one `cluster_pd` (303); CPU state `0x40000002` (209) | 209, 217-233, 277-305 |
| `sm8750.dtsi` | newer shape: **one cluster PD per physical cluster** (`cluster0_pd`, `cluster1_pd`), both children of a `system_pd` | 290-331 |

The `sm8750` example is the precedent for modelling two clusters as two power
domains. `sdm670`/`sdm845` show the minimal one-cluster variant.

### 3.2 Upstream drivers and bindings (same tree commit)

Base URL: `https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/plain/`

| file | relevant behaviour |
|---|---|
| `drivers/cpuidle/cpuidle-psci-domain.c` | provider matches `"arm,psci-1.0"`; `use_osi = psci_has_osi_support()`; calls `psci_set_osi_mode(true)`; on OSI sets `pd->power_off = psci_pd_power_off` and `GENPD_FLAG_ACTIVE_WAKEUP | GENPD_FLAG_POWER_UNKNOWN`, otherwise `GENPD_FLAG_ALWAYS_ON`; on failure it removes the created PDs |
| `drivers/cpuidle/cpuidle-psci.c` | parses `power-domains`/`power-domain-names`; only the deepest state gets the domain enter hook; `psci_enter_domain_idle_state()` uses `ds->state` when set |
| `drivers/cpuidle/dt_idle_genpd.c` | `dt_idle_pd_alloc()` parses `domain-idle-states`; `dt_idle_pd_init_topology()` turns each psci child's `power-domains` into a genpd parent/child link |
| `Documentation/devicetree/bindings/cpu/idle-states.yaml` | `cpu-idle-states` must be under `cpus`; `domain-idle-states` is the cluster container; state node names match `^(cpu|cluster|domain)-`; `entry-method = "psci"` requires `arm,psci-suspend-param` |
| `Documentation/devicetree/bindings/power/domain-idle-state.yaml` | required: `entry-latency-us`, `exit-latency-us`, `min-residency-us`; no `local-timer-stop` |
| `Documentation/devicetree/bindings/arm/psci.yaml` | child nodes must match `^power-domain-` |

### 3.3 sdm630-specific history

- `d7b264b1ba6f` ("drop idle states that are never entered", merged in the
  sdm660-mainline tree; PR #240) removed the unusable cluster states
  `pwr_cluster_sleep_0/1/2` and `perf_cluster_sleep_0/1/2` (pre-fix
  `sdm630.dtsi:270,280,290,300,310,320`).
- `04a148b9cdf6` cleared bit 30 on the CPU retention state.
- Both are described in `research/idle-states-sdm630.md` and
  `PROGRESS.md:577-604`.

### 3.4 The vendor LPM table (the source of all hardware numbers)

`https://github.com/LineageOS/android_kernel_motorola_msm8998/blob/ce9ea8f125c7302ae9b2fec84f23a69271e957c3/arch/arm/boot/dts/qcom/sdm630-pm.dtsi`

| cluster | level | `psci-mode` | `latency-us` | `time-overhead` | lines |
|---|---|---|---|---|---|
| pwr (CPU4-7) | D2D | 2 | 384 | 668 | 107-116 |
| pwr | D2E | 3 | 423 | 761 | 118-127 |
| pwr | D4 | 4 | 1821 | 2336 | 129-139 |
| perf (CPU0-3) | D2D | 2 | 329 | 601 | 200-209 |
| perf | D2E | 3 | 368 | 700 | 211-220 |
| perf | D4 | 4 | 1609 | 2154 | 222-232 |
| pwr CPU | C2D | 2 | 90 | 253 | 157-165 |
| pwr CPU | C3 | 3 | 343 | 605 | 167-176 |
| perf CPU | C2D | 2 | 87 | 241 | 250-258 |
| perf CPU | C3 | 3 | 301 | 563 | 260-269 |
| system | E3 | 3 (shift 8) | 4026 | 14773 | 75-86 |

The vendor encodes the cluster mode in bits[7:4] and the CPU mode in
bits[3:0] (`qcom,psci-mode-shift = <4>` at `:95`, `<0>` at `:144`; system
shift `<8>` at `:62`), which is exactly the composite decode in 1.4.

### 3.5 Public sdm630 power-domain work

Searched lore.kernel.org and the sdm660-mainline GitHub repo on 2026-12-18:
no public sdm630 PSCI power-domain series exists. Fabricio Gasperini wrote on
2026-10-23 that he is "working on it" and is stuck on MPM
(`https://lkml.indiana.edu/2610.2/18609.html`); the same thread states the
planned values `0x41000043` per cluster and `0x42000343` for system. There is
therefore nothing to review or copy; this report's patch is the first
concrete proposal.

---

## 4. Concrete next patch or experiment

### 4.0 Shape and constraints

- File: `arch/arm64/boot/dts/qcom/sdm630.dtsi` only. No board DTS change.
- Two experiments, because OSI support on wayne is unverified and the
  failure mode differs:
  - **Exp 1 (probe):** add the domain topology but keep every CPU and cluster
    state at retention level. If OSI is rejected, nothing power-collapses and
    the fallback is the current behaviour.
  - **Exp 2 (proper fix):** restore C3, add C3-based cluster states. Replaces
    patch 0002 (CONFLICTS row 2). Only run after Exp 1 proves OSI mode.
- The PSCI mode switch is one-way: after a successful
  `psci_set_osi_mode(true)` the firmware stays in OSI mode until reboot.

### 4.1 Experiment 1: OSI probe with retention-only states

Patch on top of the interim 0002. Four hunks.

Hunk 1: add `domain-idle-states` after `idle-states` (after `sdm630.dtsi:237`):

```dts
		domain-idle-states {
			pwr_cluster_sleep_0: cluster-sleep-0 {
				compatible = "domain-idle-state";
				idle-state-name = "pwr-cluster-retention";
				arm,psci-suspend-param = <0x01000022>;
				entry-latency-us = <284>;
				exit-latency-us = <384>;
				min-residency-us = <668>;
			};

			perf_cluster_sleep_0: cluster-sleep-1 {
				compatible = "domain-idle-state";
				idle-state-name = "perf-cluster-retention";
				arm,psci-suspend-param = <0x01000022>;
				entry-latency-us = <272>;
				exit-latency-us = <329>;
				min-residency-us = <601>;
			};
		};
```

Hunk 2: add `power-domains`/`power-domain-names` to cpu0-cpu3 (perf), for
example in `cpu@100` after `enable-method`:

```dts
			power-domains = <&cpu_pd0>;
			power-domain-names = "psci";
```

with `cpu_pd1`, `cpu_pd2`, `cpu_pd3` for `cpu@101`, `cpu@102`, `cpu@103`.
Same for cpu4-cpu7 (pwr) with `cpu_pd4`..`cpu_pd7`.

Hunk 3: extend the `psci` node (`sdm630.dtsi:276-279`):

```dts
	psci: psci {
		compatible = "arm,psci-1.0";
		method = "smc";

		cpu_pd0: power-domain-cpu0 {
			#power-domain-cells = <0>;
			power-domains = <&perf_cluster_pd>;
			domain-idle-states = <&perf_cpu_sleep_0>;
		};
		cpu_pd1: power-domain-cpu1 {
			#power-domain-cells = <0>;
			power-domains = <&perf_cluster_pd>;
			domain-idle-states = <&perf_cpu_sleep_0>;
		};
		cpu_pd2: power-domain-cpu2 {
			#power-domain-cells = <0>;
			power-domains = <&perf_cluster_pd>;
			domain-idle-states = <&perf_cpu_sleep_0>;
		};
		cpu_pd3: power-domain-cpu3 {
			#power-domain-cells = <0>;
			power-domains = <&perf_cluster_pd>;
			domain-idle-states = <&perf_cpu_sleep_0>;
		};
		cpu_pd4: power-domain-cpu4 {
			#power-domain-cells = <0>;
			power-domains = <&pwr_cluster_pd>;
			domain-idle-states = <&pwr_cpu_sleep_0>;
		};
		cpu_pd5: power-domain-cpu5 {
			#power-domain-cells = <0>;
			power-domains = <&pwr_cluster_pd>;
			domain-idle-states = <&pwr_cpu_sleep_0>;
		};
		cpu_pd6: power-domain-cpu6 {
			#power-domain-cells = <0>;
			power-domains = <&pwr_cluster_pd>;
			domain-idle-states = <&pwr_cpu_sleep_0>;
		};
		cpu_pd7: power-domain-cpu7 {
			#power-domain-cells = <0>;
			power-domains = <&pwr_cluster_pd>;
			domain-idle-states = <&pwr_cpu_sleep_0>;
		};

		pwr_cluster_pd: power-domain-cluster0 {
			#power-domain-cells = <0>;
			domain-idle-states = <&pwr_cluster_sleep_0>;
		};

		perf_cluster_pd: power-domain-cluster1 {
			#power-domain-cells = <0>;
			domain-idle-states = <&perf_cluster_sleep_0>;
		};
	};
```

Notes:
- `power-domain-cluster0` covers cpu4-cpu7 (the pwr cluster, `cpu-map`
  cluster0); `power-domain-cluster1` covers cpu0-cpu3 (perf).
- Node names are dictated by the bindings: children of `psci` must match
  `^power-domain-`, state nodes must match `^(cpu|cluster|domain)-`.

### 4.2 Experiment 2: the proper fix (replaces 0002)

Same topology as 4.1, with these differences.

Hunk 1: restore the C3 CPU states (after the retention nodes) with the
vendor-derived values:

```dts
			pwr_cpu_sleep_1: cpu-sleep-0-1 {
				compatible = "arm,idle-state";
				idle-state-name = "pwr-power-collapse";
				arm,psci-suspend-param = <0x40000003>;
				entry-latency-us = <262>;
				exit-latency-us = <343>;
				min-residency-us = <605>;
				local-timer-stop;
			};

			perf_cpu_sleep_1: cpu-sleep-1-1 {
				compatible = "arm,idle-state";
				idle-state-name = "perf-power-collapse";
				arm,psci-suspend-param = <0x40000003>;
				entry-latency-us = <262>;
				exit-latency-us = <301>;
				min-residency-us = <563>;
				local-timer-stop;
			};
```

Hunk 2: append them to the CPU lists, e.g.
`cpu-idle-states = <&pwr_cpu_sleep_0 &pwr_cpu_sleep_1>;` for cpu4-cpu7 and
`<&perf_cpu_sleep_0 &perf_cpu_sleep_1>` for cpu0-cpu3.

Hunk 3: `domain-idle-states` carries the C3 composites (two states per
cluster, shallow first):

```dts
		domain-idle-states {
			pwr_cluster_sleep_0: cluster-sleep-0 {
				compatible = "domain-idle-state";
				idle-state-name = "pwr-cluster-retention";
				arm,psci-suspend-param = <0x41000023>;
				entry-latency-us = <284>;
				exit-latency-us = <384>;
				min-residency-us = <668>;
			};

			pwr_cluster_sleep_1: cluster-sleep-1 {
				compatible = "domain-idle-state";
				idle-state-name = "pwr-cluster-power-collapse";
				arm,psci-suspend-param = <0x41000043>;
				entry-latency-us = <515>;
				exit-latency-us = <1821>;
				min-residency-us = <2336>;
			};

			perf_cluster_sleep_0: cluster-sleep-2 {
				compatible = "domain-idle-state";
				idle-state-name = "perf-cluster-retention";
				arm,psci-suspend-param = <0x41000023>;
				entry-latency-us = <272>;
				exit-latency-us = <329>;
				min-residency-us = <601>;
			};

			perf_cluster_sleep_1: cluster-sleep-3 {
				compatible = "domain-idle-state";
				idle-state-name = "perf-cluster-power-collapse";
				arm,psci-suspend-param = <0x41000043>;
				entry-latency-us = <545>;
				exit-latency-us = <1609>;
				min-residency-us = <2154>;
			};
		};
```

Hunk 4: the CPU PDs' `domain-idle-states` become the C3 nodes
(`<&pwr_cpu_sleep_1>` for cpu4-cpu7, `<&perf_cpu_sleep_1>` for cpu0-cpu3);
the cluster PDs list both states in order:
`domain-idle-states = <&pwr_cluster_sleep_0>, <&pwr_cluster_sleep_1>;` and
the same for perf.

Patch-series bookkeeping: Exp 2 must be a single replacement for
`kernel/0002-...`, or a new patch after dropping 0002 from the series.
Shipping both the interim deletion and the restored states is exactly what
`CONFLICTS.md` row 2 forbids.

### 4.3 Where every number comes from

Rule used by the earlier sdm630 mainline cluster nodes and reused here:
`exit-latency-us = qcom,latency-us`,
`entry-latency-us = qcom,time-overhead - qcom,latency-us`,
`min-residency-us = qcom,time-overhead`. The rule reproduces the deleted
values exactly for the D2D and D4 states (pwr 284/384 and 515/1821, perf
272/329 and 545/1609), which is why it is considered the intended mapping.

| state | param | entry | exit | min-res | arithmetic |
|---|---|---|---|---|---|
| pwr C3 | `0x40000003` | 262 | 343 | 605 | 605-343 |
| perf C3 | `0x40000003` | 262 | 301 | 563 | 563-301 |
| pwr cluster D2D+C3 | `0x41000023` | 284 | 384 | 668 | 668-384 |
| perf cluster D2D+C3 | `0x41000023` | 272 | 329 | 601 | 601-329 |
| pwr cluster D4+C3 | `0x41000043` | 515 | 1821 | 2336 | 2336-1821 |
| perf cluster D4+C3 | `0x41000043` | 545 | 1609 | 2154 | 2154-1609 |
| pwr cluster retention | `0x01000022` | 284 | 384 | 668 | 668-384 |
| perf cluster retention | `0x01000022` | 272 | 329 | 601 | 601-329 |

Do **not** reuse the old `min-residency-us = <9987>`: that is the sdm845
cluster value (`sdm845.dtsi:352-360`), not an SDM630 number. `time-overhead`
is the vendor's break-even estimate and is the only defensible value in the
sources read.

The entry/exit split is the one unverified input: the vendor gives one
`latency-us` and one `time-overhead`, not an entry/exit pair. The split only
affects governor choices and wakeup accounting, not the PSCI parameter. It
must be corrected from measurement (4.5) before the patch is called final.

Separate observation, not changed here: the current pwr retention latencies
338/423 are the pwr cluster **D2E** numbers (`sdm630-pm.dtsi:118-127`), and
perf retention 154/87 is `241-87`/`87`, i.e. the perf CPU C2D numbers. The
pwr CPU C2D numbers are 163/90 (`253-90`/`90`). That is a pre-existing
inaccuracy, worth its own one-change patch.

### 4.4 CI verification

Use the same `DTS check` job that produced run `49699961189` (branch
`idle/t6e7290d5-interim`, commit `8d34b51`) on the patched branch. It builds
`sdm660-xiaomi-wayne.dtb` only; it cannot verify firmware behaviour.

After the job, decode the DTB and assert (script in the job or locally on the
artifact):

```sh
dtc -I dtb -O dts sdm660-xiaomi-wayne.dtb > wayne.dts
# Exp 1 expectations
grep -cE '^\s+power-domain-cpu[0-7] \{' wayne.dts   # 8
grep -cE '^\s+power-domain-cluster[01] \{' wayne.dts # 2
grep -c 'arm,psci-suspend-param = <0x01000022>' wayne.dts # 2
grep -c 'arm,psci-suspend-param = <0x41000043>' wayne.dts # 0 in Exp 1, 2 in Exp 2
grep -c 'arm,psci-suspend-param = <0x40000003>' wayne.dts # 0 in Exp 1, 2 in Exp 2
# every cpu node must carry a power-domains phandle
grep -c 'power-domain-names = "psci"' wayne.dts # 8
```

Expected DTB size grows by roughly the node text (a few hundred bytes); the
exact size is not a criterion, the decoded content is.

### 4.5 Device verification later (phone required)

Boot log:

```sh
dmesg | grep -iE 'psci|CPUidle'
# PASS Exp 1/2:
#   psci: OSI mode supported.
#   ... a CPUidle line about the CPU PM domain topology being initialized
# FAIL (OSI denied):
#   Firmware Bug: failed to set OSI mode: -3
```

If the FAIL line appears, stop: do not flash Exp 2. The exact OSI success
strings are `OSI mode supported.` (`psci.c`) and the topology message from
`cpuidle-psci-domain.c`; grep for `topology` rather than trusting one wording.

Domain state:

```sh
mount -t debugfs none /sys/kernel/debug 2>/dev/null
cat /sys/kernel/debug/psci
ls /sys/kernel/debug/pm_genpd/
for d in /sys/kernel/debug/pm_genpd/*; do
  echo "== $d"; cat "$d/idle_states" "$d/active_time" "$d/total_idle_time"
done
cat /sys/devices/system/cpu/cpu0/cpuidle/state*/name
cat /sys/devices/system/cpu/cpu0/cpuidle/state*/usage
```

Criteria:
- `power-domain-cpu0..7` and `power-domain-cluster0/1` exist.
- Exp 1: the cluster retention states show non-zero usage and zero rejected
  entries. Any `rejected` growth means the firmware refuses the composite;
  capture `dmesg` and revert.
- Exp 2: `pwr-cluster-power-collapse` / `perf-cluster-power-collapse` usage
  grows during a 30-minute screen-off idle; rejected stays zero.
- CPU C3 usage grows and the old failed-entry loop does not return
  (`trace_psci` or the cpuidle `usage` vs rejected split).

Power and stability:
- 10-minute screen-off current, read from the fuel gauge (WAY-016):
  `cat /sys/class/power_supply/*/current_now` (and `voltage_now`). Compare
  with the retention-only image. There is no reliable predicted number: the
  Moto X4 measurement (277 mA to ~117 mA) was taken after *dropping* cluster
  states, so it is a warning that wrongly-entered deeper states can also cost
  more than they save. Measure, do not assume.
- 5 cold boots, each with the dmesg lines above.
- 30-minute idle + 30-minute load soak with thermal zones under 90 C
  (WAY-025).
- Do not test `echo mem > /sys/power/state` in this card: it uses PSCI
  SYSTEM_SUSPEND and, without MPM wakeup configuration, may not resume.

### 4.6 Phase 3 (out of scope, separate card)

After Exp 2 is proven: add a `system_pd` with `0x42000343` above the two
cluster PDs, plus the MPM description and RPM notification. Prerequisites:
an MPM node/driver for sdm630, and the GPU wakeup question answered. This is
the only way to reach the vendor's E3 state from cpuidle; `echo mem` uses
`SYSTEM_SUSPEND` and is a different path.

---

## 5. Risks and rollback

| risk | likelihood | impact | mitigation |
|---|---|---|---|
| wayne firmware rejects OSI | unknown; family evidence says OSI works | Exp 1: topology removed, current behaviour; Exp 2: C3 restored in PC mode, denial loop | gate Exp 2 on Exp 1's dmesg; stop if OSI is denied |
| firmware rejects a cluster composite | medium | CPU retries; elevated power, no hang | watch `rejected` counters; revert on first growth |
| hang on L2 D4 (vendor marks `is-reset`) | low, but severe | no boot | keep the previous boot image; reflash |
| two-cluster PD model does not match firmware's view | low | requests denied while the other cluster runs (safe), or a wrong power-down | fall back to the single `cluster_pd` shape used by sdm845/sdm670 |
| local-timer-stop mismatch | low | missed wakeups | C3 keeps `local-timer-stop`; revert if a timer hang appears |
| retention-path overhead in Exp 1 | high but expected | small perf/power cost | Exp 1 is a probe only; Exp 2 moves the domain path to C3 |
| wrong latency split | high | suboptimal state selection | measure; not a correctness issue |
| system state without MPM | not attempted | no wakeup | excluded (4.6) |

Rollback:
1. Keep the current boot image (`xiaomi-wayne-boot.img`, sha256 `f20c4847...`
   per `ASSESSMENT.md`) and the current release image before flashing.
2. On any failure: reflash the previous boot image; the DT is inside the
   kernel, so this restores the previous idle description without touching
   the rootfs.
3. `cpuidle.off=1` is only a kill switch if it is already in the flashed
   cmdline; re-adding it requires rebuilding the boot image, so it is not a
   field remedy. The boot-image reflash is.

---

## 6. Board card updates for WAY-017

The card currently reads `status: 01-ready`, `round: 0`, with an empty Fix
report. Proposed edits (for the orchestrator, not applied here):

Front matter: keep `status: 01-ready`, `depends_on: WAY-016`,
`assignee: worker-3-psci`; set `round: 1`.

Summary (line 18) replace with:

> Interim retention-only idle shipped. Proper fix designed: per-CPU +
> per-cluster PSCI power domains in `sdm630.dtsi`, in two experiments (OSI
> probe with retention states, then C3 + cluster D4). Report:
> `research/reports/WAY-017/psci-power-domains.md`. Owed: patch, CI DTS
> check, device measurement.

Acceptance: add

> - Report specifies the exact DT hunks, the CI DTB assertions and the device
>   checks (dmesg OSI lines, `pm_genpd` usage/rejected, 10-min screen-off
>   current, 5 boots, WAY-025 soak)
> - Exp 2 is only run after Exp 1 shows `Initialized CPU PM domain topology
>   using OSI mode`
> - No system-level (`0x42000343`) state is added before MPM wakeup is
>   described (separate card)

Fix report block (line 30-31) replace with:

> Report: `devices/xiaomi-wayne/research/reports/WAY-017/psci-power-domains.md`
> (L2, source-level, 2026-12-18, worker-3-psci). No image, no patch file yet.
> Most important next action: build Exp 1 and read the OSI dmesg lines on
> wayne before restoring C3.

Orchestrator log: append

> - 2026-12-18 [time] WAY-017 design report written; Exp 1/Exp 2 split; waiting
>   on patch + CI + device access

Evidence section: add the report path.
