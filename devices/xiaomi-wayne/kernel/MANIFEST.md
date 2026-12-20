# Kernel patch manifest

Every `*.patch` in this directory is applied by `build/prepare-aports.sh` to the
postmarketOS sdm660 kernel package. This table is the record of what each one
is and its exact content hash.

Update after any edit: `sha256sum *.patch`, then `tools/check-patch-manifest.py`
(it hashes every patch against this table and fails on a missing row, a stale
row or a hash that does not match).

| patch | sha256 | purpose | origin |
|---|---|---|---|
| 0001-arm64-dts-qcom-Add-Xiaomi-Mi-6X-wayne.patch | c37a604b40d5e1fbd893025fa61a6c3a1095033c9bb8bd9aa9c9c7a7c11421cc | Xiaomi Mi 6X (wayne) device tree | local |
| 0002-arm64-dts-qcom-sdm630-keep-only-retention-idle-state.patch | 02662e4f426b734fdb4f5b4132e4e71e28a604d394cf03a7f725448f006e121d | keep only the retention idle state (PSCI experiment prep) | local |
| 0003-arm64-dts-qcom-sdm660-enable-camss-and-cci.patch | 5caf9030640afb02b8871e577aba5556733826a19e9bb7843f5a35cfa0995806 | enable CAMSS and CCI | local |
| 0004-clk-qcom-sdm660-cpu-osm-driver.patch | f01cf62a356a0b247de61e8db469b3d7bb7d4a9ed0f2e267f0fe2d686b164cea | SDM660 CPU OSM clock driver (CPU DVFS) | upstream PR 239 |
| 0005-wayne-osm-no-tz.patch | 6a9675742000dda5307f574fc8f08325a81384e4fa69c809773ffa6abe7d3b79 | wayne: OSM without TrustZone | local |
| 0006-arm64-dts-qcom-sdm630-cpu-thermal-cooling-maps.patch | 7c65cc925042d1756d69f4d5dccca619ff0f9a9c32bf8dca370e3dde74de3067 | CPU thermal zones: cooling maps | local |
| 0007-bam-irq-metadata.patch | 9653ae3f8d31d58a138398168daa09d5a70a66448faef08ec35719e5b39b08dd | bam_dma: metadata buffer support, per-channel IRQ retire, bam_dma_poll() for IPA (bisect E: the bam_dma.c half of the IPA v2 series, alone) | LKML IPA series (bam-dma-immediate + metadata), bisect split |
| 0008-dma-prep-imm-cmd.patch | e4bda9df8f45ab4a63958d23241fae96995f942055da5fb1a1fc160ef30f524a | dmaengine: add DMA_PREP_IMM_CMD | local (upstream uses a BAM vendor-range flag) |
| 0009-ipa-driver-sdm660.patch | 417094e07cb00f79b3f7e9aa3d711b08fa5446b66af5e2c898e63f8e090b6289 | the 40 IPA driver file diffs of the IPA v2 series (bisect F: driver code, no device tree) | LKML IPA series, bisect split |
| 0010-ipa-cmd-const-tag-mask.patch | d235df8665dd6a2661c3671cd8751f7dc3eb690a097b0f44e6ac6ccfcc82e4ca | ipa_cmd: keep the tag mask a compile-time constant (FIELD_PREP) | local |
| 0011-ipa-dt-node.patch | 0c6c60645a0a912f65ce93a36e61edf5436e0ee35ed4264ba81ab12a2e7a04eb | IPA/BAM/GSI/imem/SMP2P device tree for wayne (bisect G: the DT that hung A/C) | LKML IPA series, bisect split |
| 0012-ipa-probe-breadcrumbs.patch | 1fabada6037f6fc6595ece74ed5b1d58ebfe0b47146ff4cc529083d134e6d323 | "CHIP: ipa stage N" dev_info breadcrumbs through ipa_probe, ipa_config, ipa_power_init and ipa_setup, so the last line on the panel names the step a boot hang died in (bisect H hang) | local (debug instrumentation) |
