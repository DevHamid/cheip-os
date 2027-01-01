# SDM660 Mainline: Research Answers

Evidence IDs (E1..E12) refer to EVIDENCE.md. Statements without an ID are my inference
and are labelled **[inference]**.

## Per-feature reality check

| Feature | Your assessment | What the evidence says |
|---|---|---|
| Mobile data | Out of reach, IPA v2.6L unsupported upstream | Upstream IPA starts at v3.x (your claim, plausible). But a 28-patch port exists and gets to an IP address (E1). Stuck on uplink BAM error. **Hard, not unreachable.** |
| Camera | No camss for sdm660 | Driver accepted 2020 (E6). Your tree lacks DT nodes/sensor wiring. **DT + sensor work, medium effort.** |
| CPU freq | No clock driver, no OPP | Correct that nothing is merged. OSM clk driver is in an open PR, tested on SDM636 only, failing on an SDM660-family device (E4). Root cause is that the bootloader never initialises OSM/CPRh (E5). |
| Audio | No machine driver, one real port | Machine driver exists as a patch series under review (E8). Internal-codec boards likely need that, not wcd9335/wsa881x (verify). |
| Suspend | cpuidle.off=1, PSCI stalls | Root cause identified (E7): wrong PSCI params and OSI-only firmware. Interim DT fix exists. |
| GPU | Wired, needs dmesg | Consistent with community "partial" (E9). Zero-code check. |
| Wi-Fi | Needs BDF | Right instinct: board-2.bin is per-device calibration. |
| Battery | Needs DT node | Verify fuel-gauge hardware first (see Not verified). |
| Modem | Needs ModemManager | Matches lavender port behaviour (E1). |

## 1. Why is mainline still incomplete?

Four independent reasons, in order of evidence strength:

1. **The bootloader leaves hardware unprogrammed.** CPU frequency needs the OS to
   program OSM and CPRh itself (E5). That is a full driver, not a table.
   The first attempt (2021) was contested on design grounds and split out. Five years later
   the replacement is still an open PR (E4).
2. **Firmware quirks that look like bugs.** PSCI refuses platform-coordinated mode and
   accepts cluster states only from a cluster's last CPU (E7). A flat DT list cannot
   express this; it needs PSCI power domains. That was learned in October 2026.
3. **Older-generation blocks.** IPA v2.x predates the architecture the mainline driver
   was written for. Someone has to write a second driver family (E1 is exactly that).
4. **Volunteer labour.** The tree is carried by a handful of community developers
   (E2, E3, E11). **[inference]** Qualcomm and Linaro upstreaming effort concentrated
   on newer SoCs; I did not find evidence of Qualcomm-funded SDM660 enablement.

## 2. Is it fixable?

Yes for everything on your list, with different odds:

| Item | Effort | Odds with one dev **[inference]** |
|---|---|---|
| GPU, Wi-Fi, modem control | Days | High |
| Idle/suspend (PSCI power domains) | Weeks | Medium-high; others are already on it (E7) |
| Audio | Weeks | Medium; patches exist (E8) |
| Camera | Months | Medium; per-sensor work |
| Battery | Weeks | Medium; safety-critical, needs hardware knowledge |
| CPU freq | Months | Medium-low alone; best as tester/debugger of PR #239 |
| Mobile data | Months | Low alone; good odds as collaborator on E1 |

## 3. How far has the community gotten?

- Mainline 7.0.x boots reliably on lavender; USB networking and SSH work (E1).
- Modem boots, SIM read, LTE registration, PDP activation, QMAP interface with IP (E1).
- Display, storage, pinctrl, I2C work; USB and GPU partial (E9).
- Camera driver upstream since 2020 (E6).
- Idle-state root cause found in Oct 2026 (E7).
- CPU OSM driver proposed Oct 2026 (E4).

## 4. Is it worth fixing?

Depends on what "worth" means:

- **As a daily driver:** marginal. Without mobile data and working suspend the phone is
  a Wi-Fi device with poor standby. A 2018 phone also has aging hardware.
- **As a learning platform:** excellent. Every blocker maps to a different kernel
  subsystem (clk, cpuidle/PSCI, ASoC, V4L2, networking/DMA).
- **As a contribution:** high leverage; shared DTSI fixes help the whole family (E7 was
  tested on a Moto X4 yet fixes sdm630.dtsi for everyone).
- **Security:** a mainline-based kernel receives stable fixes; the vendor tree does not.

If the goal is a usable phone, buy a better-supported device. If the goal is
understanding and contribution, this is a good target.

## 5. What can and can't go wrong

See HOWTO-AND-CAVEATS.md. Summary:

- Can go wrong: battery/charger DT mistakes, regulator voltage mistakes, modem NV/EFS
  loss, wrong Wi-Fi calibration, thermal runaway with fixed clocks and no governor.
- Cannot go wrong (practically): booting a bad kernel with `fastboot boot`; reboot restores
  the installed system.
- Remaining unfixable-for-now: anything needing closed Hexagon firmware changes
  (modem DSP behaviour), and features where signed firmware blocks are required.

## 6. Why is a 2018 SoC still unsupported, and why so slow?

The honest answer is a combination of: no vendor upstreaming (inference), OS-programmed
power hardware (E5), firmware that behaves differently from what DT assumes (E7),
and a small maintainer pool (E2, E3). Progress is not slow in absolute terms:
from "no SoC in mainline" (E2) to modem registration on 7.0.x (E1) is large.
It is slow relative to flagship SoCs, which have paid engineers.

## 7. New possibilities not yet taken

1. **Cross-device test matrix.** Most SDM660-family bugs reported are single-device.
   A shared triage script (scripts/triage-dmesg.sh) producing identical output
   across Wayne, lavender, whyred, jason would show which failures are SoC-wide
   versus board-specific. E4's report was on a different board than the author tested.
2. **IPA TX debugging by comparison.** E1 documents the exact failure (BAM error on
   pipe 4 after matching downstream FIFO size and DMA sync). Others can bisect the
   difference between downstream SPS/BAM setup and mainline `bam_dma`.
   Hypotheses to test **[inference]**: descriptor FIFO IOMMU mapping through the IPA
   SMMU context; BAM peer/system-mode flags on the AP-to-IPA pipe; endianness of
   descriptors; pipe-to-pipe ordering at SSR.
3. **PSCI power domains** as the real suspend fix, then measure battery current on Wayne
   with the interim patch first, to build a before/after dataset (E7 method: screen off,
   charger input suspended, read battery current).
4. **Reuse MSM8998 knowledge.** The camss author noted SDM630/660 is very similar to
   MSM8998 (E6); OSM/CPRh is shared with MSM8998 (E5). MSM8998 work (better supported)
   may port with small deltas.
5. **Downstream decoding with LLM assistance, verified by hardware.** Maintainer
   Konrad Dybcio publicly used an LLM to decode downstream PSCI states (E7); the
   method is accepted if verified on hardware before submission.

## 8. Is a breakthrough possible?

Not a scientific one. The realistic breakthroughs are engineering milestones:

1. IPA uplink working (mobile data), the biggest unlock.
2. PSCI power-domain idle (suspend, battery life).
3. A validated OSM driver on SDM660 (cpufreq plus thermal control).

None needs new theory; each needs hardware time and careful comparison with downstream.

## 9. Best way to pursue this

Ordered for momentum and safety:

1. Run the triage script on Wayne. Fix nothing yet; learn what actually fails.
2. Get GPU, Wi-Fi, modem control working (days). Builds confidence and a baseline.
3. Apply the interim idle-states fix; replace `cpuidle.off=1`; measure standby current.
4. Test PR #239 on Wayne; report results with full dmesg (high value, low risk).
5. Contact the IPA port author with Wayne reproduction of the TX failure.
6. Audio, then camera DT, then battery last (highest safety risk).
7. Upstream only what you can verify on hardware; send small patches.

## Corrections to the premise (summary)

- "No camss": driver exists upstream; check DT.
- "Qualcomm stopped at 4.19.325": that is the upstream 4.19 LTS end; Qualcomm's SoC BSP is msm-4.4. **[L]**
- "Linux 5.10/5.14 is the newest": community builds run 7.0.x to 7.2.y branches (E1, E4).
- "Suspend: firmware PSCI stalls": cause identified as DT encodings plus OSI mode (E7).
