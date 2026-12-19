# Kernel patch manifest

Every `*.patch` in this directory is applied by `build/prepare-aports.sh` to the
postmarketOS sdm660 kernel package. This table is the record of what each one
is and its exact content hash; `tools/patch-manifest-check.py` fails the build
if a patch is added, removed or modified without updating this file.

Update after any edit: `sha256sum kernel/*.patch`.

| patch | sha256 | purpose | origin |
|---|---|---|---|
| 0001-arm64-dts-qcom-Add-Xiaomi-Mi-6X-wayne.patch | c37a604b40d5e1fbd893025fa61a6c3a1095033c9bb8bd9aa9c9c7a7c11421cc | Xiaomi Mi 6X (wayne) device tree | local |
| 0002-arm64-dts-qcom-sdm630-keep-only-retention-idle-state.patch | 02662e4f426b734fdb4f5b4132e4e71e28a604d394cf03a7f725448f006e121d | keep only the retention idle state (PSCI experiment prep) | local |
| 0003-arm64-dts-qcom-sdm660-enable-camss-and-cci.patch | 5caf9030640afb02b8871e577aba5556733826a19e9bb7843f5a35cfa0995806 | enable CAMSS and CCI | local |
| 0004-clk-qcom-sdm660-cpu-osm-driver.patch | ffd8302acb83ac30deebd81dc102cf540df28e31b65a06ee876d6abc0ac9496b | SDM660 CPU OSM clock driver (CPU DVFS) | upstream PR 239 (head 9c7be88a099f); research/staged/0001 is a copy |
| 0005-wayne-osm-no-tz.patch | 6a9675742000dda5307f574fc8f08325a81384e4fa69c809773ffa6abe7d3b79 | wayne: OSM without TrustZone | local; research/staged/0002 is a copy |
| 0006-arm64-dts-qcom-sdm630-cpu-thermal-cooling-maps.patch | 7c65cc925042d1756d69f4d5dccca619ff0f9a9c32bf8dca370e3dde74de3067 | CPU thermal zones: cooling maps | local |
| 0007-ipa-v2-driver-sdm660.patch | 03b283d7377cf27754ea5f33b9143252781894a1ce4499bef45f22dc03aafd1f | IPA v2 driver backport | LKML IPA series, v2-era snapshot |
| 0008-ipa-dts.patch | 0c6c60645a0a912f65ce93a36e61edf5436e0ee35ed4264ba81ab12a2e7a04eb | IPA v2.6L and BAM nodes in DT | local |
| 0009-dma-prep-imm-cmd.patch | e4bda9df8f45ab4a63958d23241fae96995f942055da5fb1a1fc160ef30f524a | dmaengine: add DMA_PREP_IMM_CMD | local (upstream uses a BAM vendor-range flag) |
| 0010-ipa-cmd-const-tag-mask.patch | d235df8665dd6a2661c3671cd8751f7dc3eb690a097b0f44e6ac6ccfcc82e4ca | net: ipa: keep the tag-status mask a compile-time constant | local |
| 0011-ipa-uc-late-load.patch | 386d7f69d562f987f899af998595b0c45e74128f362054ab566c7e37200f025d | net: ipa: accept a microcontroller ready response that arrives early | local |
| 0012-arm64-dts-qcom-sdm630-psci-power-domains.patch | dc3507e18291b5b76665125026679c9758fe5aa4dec7c13759fbabf5dbec5782 | PSCI CPU/cluster power domains, retention-only first experiment (WAY-017) | local; research/reports/WAY-017 |
| 0013-camss-pr267-pr270.patch | 06f21152e1fd7d364dbf46864a3d4fbda94ea0341f1d237e9febd9eaa861a0f5 | CAMSS SDM660 fixes: ISPIF allocation, CSID2/3 VFE mapping, VFE genpd runtime PM, CSIPHY clock rates, CAMSS TOP GDSC | sdm660-mainline/linux PR 270 (head 7bc1c5ef08e3); PR 267 repeats the same seven commits |
| 0014-ipa-ep45-dump.patch | 0d4f9d55fd19b1a2abaedd3a80c75225e1b40bcfff7e7d410b9820e8433dd1b9 | TEMPORARY WAY-008 diagnostic: dump IPA EP4/EP5 registers and software DMA ring state at programming, rmnet open, and IPA QMI pre/post points; remove after investigation | local |

## Rules

- One patch per file, numbered without gaps, applied in filename order.
- A patch that exists twice (here and under `research/staged/`) is listed once
  with the copy named in the origin column. The staged copy is a research
  artifact and is never applied.
- Do not edit a patch without updating its hash here - the check runs in CI
  on the next build.
