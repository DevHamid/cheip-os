# Evidence Ledger

Confidence: **H** = primary source read directly in this session;
**M** = secondary/snippet or partially conflicting; **L** = author knowledge or inference, needs verification.
Dates are as shown on the source. Today = 2026-12-16.

| ID | Claim supported | Source | Conf |
|---|---|---|---|
| E1 | A public out-of-tree IPA v2.6L port exists for lavender (SDM660) on mainline 7.0.x via postmarketOS: modem boots, ModemManager registers on LTE, PDP context activates, `qmapmux0.0` gets an IPv4 address, 28 patches. Blocked: uplink TX triggers an AP BAM bus access error on pipe 4; downlink untested. | github.com/1DKT8H/linux-sdm660-lavender-modem (README, fetched) | H |
| E2 | Early mainline status for this SoC (pmaports MR !1095): "no sdm660 SoC in mainline", only individual drivers; boot-only proof of concept. Shows how far it has moved. | gitlab.com/postmarketOS/pmaports MR 1095 | H (historic) |
| E3 | postmarketOS packages `linux-postmarketos-qcom-sdm660` ("close to mainline"), 6.14.6 as of May 2025, maintainer Alexey Minnekhanov; newer builds ship 7.0.x per E1/E4. | pkgs.postmarketos.org | M |
| E4 | CPU frequency: sdm660-mainline PR #239 (Oct 2026) adds an "SDM660-Family CPU OSM" clock driver; author tested only SDM636 (whyred); a commenter on an SDM660-family device (host "xiaomi-jason", 7.0.14) saw cpufreq sysfs files but clock-driver errors and no real frequency change (benchmarks pinned near 597 MHz). PR open, no reviews. | github.com/sdm660-mainline/linux/pull/239 (fetched) | H |
| E5 | Why cpufreq is hard: on MSM8998/SDM630/660 the bootloader does not initialise OSM or CPRh, so the OS must program them. AngeloGioacchino Del Regno's "full OSM programming" series (v4 Jan 2021, v6 Jul 2021) tried this inside qcom-cpufreq-hw; a Qualcomm reviewer (Taniya Das) objected that the driver targets firmware-programmed tables and suggested a separate driver. | lore.kernel.org / lists.sr.ht search results | M |
| E6 | CAMSS for SDM630/636/660 (CSIPHY 3ph, CSID 5.0, ISPIF 3.0, VFE 4.8) was posted Oct 2020, reviewed by Robert Foss, and applied to qcom/linux for-next (Dec 2020 bot mail). Author noted similarity to MSM8998. | lore.kernel.org thread 20201022174706.8813-1-kholk11 | H |
| E7 | Idle/suspend: Oct 2026 LKML series "sdm630: Fix the CPU idle states" (Fabricio Akio): of five idle states per CPU, four are never entered; cluster states use PSCI params not matching the vendor encoding; firmware denies platform-coordinated mode ("failed to set PC mode: -3") and works only in OS-initiated mode, where cluster states may be requested only by a cluster's last CPU, so a flat list cannot express them. Dropping cluster states cut battery current 277 mA to ~117 mA on a Moto X4 (SDM630). Maintainer Konrad Dybcio accepted dropping them as a temporary step; proper fix = PSCI power domains. | lkml.iu.edu 2610.2/18609, 2610.2/11285 | H |
| E8 | Audio: Richard Acayan's "SDM660 sound card and internal MI2S support" series (v2) adds `sound/soc/qcom/sdm660.c`; pmOS SDM670 MR text says the SDM660 sound card upstreaming is "waiting for further review"; SDM660 LPASS LPI TLMM pinctrl was applied Sept 2025. A search snippet of the Nura wiki says internal codec (headphone out, internal mic) works since 6.17 in the community tree. These are consistent only if the 6.17 claim means the community tree, not upstream. | linux-sound archive; gitlab.postmarketos.org MR 8445; lkml 2508.3/01256; wiki.nura.eco (snippet only) | M |
| E9 | Community wiki status for the SDM660/630/636 family: SMP/cpufreq/cpuidle partial, UART/storage/display/pinctrl/I2C work, USB and GPU partial, audio partial. | wiki.nura.eco (search snippet; page blocked to fetch) | M |
| E10 | Qualcomm's vendor reference for this SoC is msm-4.4, branch LA.UM.7.2.c27-07400-sdm660.0 on CodeLinaro (cited inside the upstream LPI pinctrl patch). | lkml 2508.3/01256 | H |
| E11 | sdm660-mainline carries device DTS for lavender (Tianma/BOE panel variants) and others (clover, jasmine, platina, tulip). | github.com/sdm660-mainline/linux PR 26 | M |
| E12 | Mi 6X (wayne): SDM660, Adreno 512, announced April 2018. | LineageOS-derived device tree README | H |

| E13 | `main` pmaports snapshot: kernel 7.2.15 from sdm660-mainline tag, QDSP6+LPI pinctrl+MSM8916 WCD analog enabled, WCD9335/WSA881X off, `ARM_PSCI_CPUIDLE_DOMAIN=y`, CAMSS=m but `I2C_QCOM_CCI` off, `BATTERY_PMI8998_FG=m`, jasmine initramfs loads pmi8998_fg/qcom_smbx/qcom-spmi-rradc, SDM660 UCM package dated 2026-11-18. | user-uploaded pmaports-main.zip | H |
| E14 | `linux-gpib` snapshot: kernel 6.14.6, GCC, no QDSP6, no LPI pinctrl, no PMI8998 FG, no UCM package. | user-uploaded pmaports-linux-gpib.zip | H |
| E15 | Firmware packaging: ath10k firmware-5.bin generated with ath10k-fwencoder; board-2.bin from a separate pinned gitlab repo; a512_zap from TheMuppets wayne-common; installed as postmarketos/a512_zap.mbn. | firmware-xiaomi-jasmine_sprout/APKBUILD (both zips) | H |

## Not verified (do not rely on these)

- Kernel source, DTS and patches: not in your archives (fetched at build time from sdm660-mainline/linux). `cpuidle.off=1` appears in neither archive.
- nura.eco pages themselves: access denied by Anubis bot protection.
- Whether jasmine/wayne use the PM660L internal analog codec (likely, from
  E8 context) versus wcd9335/wsa881x. Check downstream DTS `sound` node.
- Whether Wayne (as opposed to jasmine) uses the same fuel-gauge wiring; pmOS uses pmi8998_fg on jasmine (E13).
- That 4.19.325 was the final upstream 4.19 release (author knowledge).
- Mainline `ipa` driver starting at v3.1 (your claim; consistent with my knowledge).
