# Analysis of Your Two pmaports Archives

Inputs: `pmaports-main.zip` (files dated 2026-12-15) and `pmaports-linux-gpib.zip` (files dated 2025-08-23).
Only the SDM660-related packages were extracted and compared: `linux-postmarketos-qcom-sdm660`,
`soc-qcom-sdm660`, `device-xiaomi-jasmine_sprout`, `firmware-xiaomi-jasmine_sprout`,
`alsa-ucm-conf-qcom-sdm660` (main only), `device-xiaomi-lavender`.
Confidence tags as in EVIDENCE.md. All facts below were read from the files (H) unless marked.

## 0. Important limit

Neither archive contains kernel source, device-tree files, or patches. The kernel package downloads
`github.com/sdm660-mainline/linux` at tag `v<pkgver>-sdm660` at build time. So:

- Anything about `sdm660-xiaomi-jasmine.dts`, `&adreno_gpu`, `wifi@18800000`, regulators, or
  `cpuidle.off=1` **cannot be verified from these zips**. I did not find `cpuidle` anywhere in either archive,
  so `cpuidle.off=1` comes from your own tree or build, not from pmaports.
- What I can verify is kernel **config**, **firmware packaging**, **userspace packages**, and **how the two
  snapshots differ**.

## 1. The two snapshots are 16 months apart, not two views of the same thing

| | `linux-gpib` zip | `main` zip |
|---|---|---|
| Date of files | 2025-08-23 | 2026-12-15 |
| Kernel | 6.14.6 (tag `v6.14.6-sdm660`) | 7.2.15 (tag `v7.2.15-sdm660`) |
| Kernel maintainer | Alexey Minnekhanov | Barnabas Czeman |
| Toolchain | GCC | clang/LLVM (`LLVM=1`) |
| Config lines that differ | | 1090 |
| Audio userspace | none | `alsa-ucm-conf-qcom-sdm660` (git 2026-11-18, maintainer Nickolay Goppen) |
| `SND_SOC_QDSP6`, `PINCTRL_LPASS_LPI` | not set | module |
| `BATTERY_PMI8998_FG` | absent | module |
| Jasmine initramfs modules | `msm`-style minimal (41 bytes) | adds `pmi8998_fg`, `qcom_smbx`, `qcom-spmi-rradc` |

**Consequence:** if your work was based on `linux-gpib` (6.14.6), your list of "missing" features is stale.
Several items moved between Aug 2025 and Dec 2026. Rebase on `main` before doing any new work.

## 2. Feature-by-feature, using the main snapshot

### Battery: more advanced than your list says (H for config, L for behaviour)
- Config has `BATTERY_PMI8998_FG=m`, `CHARGER_QCOM_SMB2=m`, `CHARGER_QCOM_SMB1351=m`, `CHARGER_QCOM_SMBB=m`, `QCOM_SPMI_RRADC=m`.
- `device-xiaomi-jasmine_sprout/modules-initfs` loads `pmi8998_fg`, `qcom_smbx`, `qcom-spmi-rradc` early.
- This answers the earlier open question: postmarketOS uses `pmi8998_fg` as the fuel gauge on jasmine,
  so that driver choice is not a guess.
- Still unknown from these files: whether jasmine's DTS node is correct and whether charging works. **[unverified]**
- Wayne (Mi 6X) is a sibling board; do not copy charger limits blindly. Compare Wayne's downstream DTS.

### Audio: external codecs are *disabled*; internal codec path is built (H)
- `SND_SOC_WCD9335` and `SND_SOC_WSA881X`: **not set**.
- Enabled: `SND_SOC_MSM8916_WCD_ANALOG`, `SND_SOC_MSM8916_WCD_DIGITAL`, `SND_SOC_QDSP6` and its AFE/ASM/ADM/routing parts,
  `PINCTRL_SDM660_LPASS_LPI`, plus a dedicated SDM660 UCM package.
- So your earlier premise ("codecs `wcd9335.c`/`wsa881x.c` exist, no machine driver") describes the wrong
  codec family for pmOS's Jasmine/Lavender target. Their path is internal analog codec plus QDSP6.
- There is **no `CONFIG_SND_SOC_SDM660` line** in the main `.config`. Either the config was not refreshed
  after the machine driver landed, or the machine driver sits behind another symbol or is not in tag 7.2.15 yet.
  Check in the kernel tree: `grep -rn "sdm660" sound/soc/qcom/Kconfig sound/soc/qcom/Makefile`. **[open question]**
- `alsa-ucm-conf-qcom-sdm660` existing in Nov 2026 strongly suggests userspace audio configuration is being actively worked. (M)

### Wi-Fi and GPU firmware: shared Mi 6X / Mi A2 vendor tree (H)
- `firmware-xiaomi-jasmine_sprout` builds `firmware-5.bin` with `ath10k-fwencoder` (WCN3990, hw1.0), and takes `board-2.bin`
  from a separate repo (`gitlab.com/m.01001101.01010110/firmware-xiaomi-jasmine_sprout`, a pinned commit).
- It takes the GPU zap shader `a512_zap.elf` from `TheMuppets/proprietary_vendor_xiaomi_wayne-common`.
  `wayne-common` is the shared vendor tree for Mi 6X (wayne) and Mi A2 (jasmine) **[inference from the repo name]**.
- The zap shader is installed as `postmarketos/a512_zap.mbn` under the firmware dir (main: `/usr/lib/firmware`; gpib: `/lib/firmware`).
  **The DT `firmware-name` for the GPU must match this path** or the GPU will fail to start. This is a concrete
  checklist item for your GPU test.
- Your BDF concern: the board data file is jasmine's but its blobs come from the common Wayne vendor tree.
  This lowers, but does not remove, the risk that jasmine's BDF is wrong for Wayne. To check:
  extract with `ath10k-bdencoder -e board-2.bin` and compare the `bus=snoc,qmi-board-id=...` entries to your
  device's stock `bdwlan` files.
- Mesa workaround: `soc-qcom-sdm660` installs `FD_MESA_DEBUG=noblit` for Adreno 508/509/512 because of an open Mesa issue (8442).
  Expect rendering bugs on A512 even when the kernel side works. (H)

### Modem control plane: your claim is confirmed (H)
- `soc-qcom-sdm660-rproc` depends on `msm-modem`, `qcom-diag`, `rmtfs`, `tqftpserv`, `bootmac`.
- OpenRC post-install enables `tqftpserv`, `diag-router`, `rmtfs` at boot.
- `ModemManager` is not in any depends list. So "missing only ModemManager" is accurate for packaging.
- `QCOM_Q6V5_MSS=m`, `QCOM_RMTFS_MEM=m`, `QRTR=m` (was built-in in 6.14.6).
  `QRTR=m` means modem services depend on module load order; check `qrtr` loads before `rmtfs` starts.

### Mobile data (H for config)
- `QCOM_IPA=m` and `RMNET=m` are enabled: that is the mainline IPA driver for IPA v3+, which does not drive SDM660's IPA 2.6L.
- `QCOM_BAM_DMA=y` and `ARM_SMMU_QCOM`, `QCOM_IOMMU` are present, which are the building blocks the out-of-tree 2.6L port (E1) uses.
- The E1 port ships its own `config-postmarketos-qcom-sdm660.aarch64` and `APKBUILD` modelled on this package.
  Diffing its config against your main config shows exactly what it changes.

### CPU frequency (H)
- Present: `CPU_FREQ`, schedutil default, `ARM_QCOM_CPUFREQ_HW=m`, `ARM_QCOM_CPUFREQ_NVMEM=m`, `QCOM_CPR=m`, `QCOM_SPM=m`, `CPU_FREQ_THERMAL=y`.
- Absent: any OSM/CPU-clock symbol. This matches E4 (the OSM driver is an open PR, not in 7.2.15).
- `ARM_QCOM_CPUFREQ_HW` cannot drive SDM660 by itself (E5).

### Idle/suspend: the kernel side is already ready (H)
- Enabled: `ARM_PSCI_CPUIDLE=y`, **`ARM_PSCI_CPUIDLE_DOMAIN=y`**, `PM_GENERIC_DOMAINS(_SLEEP/_OF)=y`, `DT_IDLE_STATES=y`, `DT_IDLE_GENPD=y`.
- That is the exact kernel support the LKML thread (E7) says is needed for the proper fix (PSCI power domains).
  What is missing is **DT**: describe CPUs as PSCI power domains with cluster and system states.
- Governor is `menu` (TEO is off); not a blocker.

### Camera: concrete blockers identified (H)
- `VIDEO_QCOM_CAMSS=m` and `VIDEO_QCOM_VENUS=m`: core driver is built.
- **`I2C_QCOM_CCI` is not set**, and **no sensor drivers are enabled** (all IMX entries are not set; check OV/S5K too).
- Therefore the camera needs, at minimum: enable CCI, enable the sensor driver for your phone's sensors,
  add DT for CAMSS/CCI/sensor regulators. Wayne's rear sensors are not named in these files. **[unverified]**
  Find them from the downstream DTS (`qcom,camera` nodes) and `dmesg` on stock Android.

## 3. What this changes in the earlier research

| Earlier statement | Updated |
|---|---|
| Battery: "needs a DTS node" | Drivers and initramfs loading already exist for jasmine in main. Your gap is Wayne-specific DT. |
| Audio: wcd9335/wsa881x are the codecs | pmOS builds the internal codec path and disables those. Re-check your board's codec. |
| Camera: check DT | Also enable `I2C_QCOM_CCI` and a sensor driver. |
| Suspend: DT fix | Kernel already has PSCI domain idle enabled. |
| Wi-Fi: unknown BDF | BDF source repo and shared vendor tree identified; verify with `ath10k-bdencoder`. |
| "Tree" = linux-gpib | That snapshot is 6.14.6 from Aug 2025. Use main (7.2.15). |

## 4. Next experiments, in order

1. Rebase your work on `main` (7.2.15). Do not mix with the 6.14.6 snapshot.
2. Diff configs: `diff <(sort your.config) <(sort main.config)`; your tree and main may differ more than expected.
3. In the kernel tag, run:
   ```bash
   grep -rn "sdm660" sound/soc/qcom/Kconfig sound/soc/qcom/Makefile
   ls arch/arm64/boot/dts/qcom | grep -E "sdm660|sdm630|sdm636"
   grep -n "idle-states\|psci\|domain" arch/arm64/boot/dts/qcom/sdm630.dtsi | head -80
   ```
4. Compare your jasmine DTS to a Wayne downstream DTS for PMIC wiring, panel, codec before reusing any node.
5. Then proceed with the order in HOWTO-AND-CAVEATS.md.
