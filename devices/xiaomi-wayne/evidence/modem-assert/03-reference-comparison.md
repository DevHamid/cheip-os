# 03 — Wayne vs lavender reference port

Date: 2026-12-25. lavender = 1DKT8H/linux-sdm660-lavender-modem (Redmi Note 7, SDM660, postmarketOS kernel 7.0.x, 28-patch IPA v2.6L port). README fetched this session; treated as primary for lavender claims.

| item | wayne (this card) | lavender |
|---|---|---|
| DTS modem node | `sdm660-xiaomi-jasmine.dts` → `sdm630.dtsi`, `qcom,sdm660-mss-pil`, enabled via jasmine include | same sdm660 family DTS (sdm630.dtsi shared with wayne/jasmine) |
| mpss carveout | 0x8ac00000 / 0x7e00000 (126 MiB) | same family values (MODEM.md vendor-vs-upstream table) |
| mba carveout | 0x94800000 / 0x200000 | same |
| clocks | xo, iface, bus, mem, gpll0_mss, snoc_axi, mnoc_axi, qdss (+ xo/qdss/mem proxies) | same eight names expected by `qcom_q6v5_mss` |
| halt regs | syscon offsets via `qcom,halt-regs` (0x1f63000/0x1f65000/0x1f64000) | same |
| glink edge | IRQ 452, apcs_glb 15, remote-pid 1, label "modem" | same |
| smp2p | smem <435>, <428>, IRQ 451, apcs_glb 14 | same |
| Firmware version | `MPSS.AT.3.1-00777-SDM660_GEN_PACK-1.290939.2.294155.1` (01, strings from wayne modem partition dump) | not published in the public repo (`firmware-xiaomi-lavender` opaque) — unknown |
| Firmware delivery | `msm-firmware-loader` from phone's own modem/apnhlos partitions | same (APKBUILD deps identical: msm-firmware-loader, soc-qcom-sdm660, soc-qcom-sdm660-rproc) |
| Userspace stack | modemmanager 1.25.95, qrtr, libqmi, rmtfs, tqftpserv — image scan + runlevel links verified | same stack (identical APKBUILD depends) |
| IPA data driver | staged kernel/0012-0017 (XerlB nitrogen port), not proven live; no `rmnet_ipa0` on 2026-12-24 (only lo, usb0, usb1, wlan0) | `ipa2-lite` 28 patches; `qmapmux0.0` gets carrier IPv4; uplink TX blocked at BAM pipe 4 |
| Modem stability | asserts ~185 s after boot | README: modem "loads firmware and boots without crashing" |

## What is not the gap

Platform description: wayne's DTS numbers match the vendor tree and `sdm630.dtsi` verbatim (MODEM.md comparison table) — carveouts, clocks, halt offsets, glink edge, smp2p all agree. Userspace: identical stack to lavender, both packaged and verified.

## Remaining differences (unresolved without the next boot)

- Firmware version: unreadable for lavender from public sources; read wayne's own version at next boot from dmesg boot lines (`cheip: segment ... loaded`) — see 06 capture kit.
- IPA presence/absence: wayne's IPA is not proven live; lavender runs IPA and does not crash — but that correlation alone does not prove causation (see 04 H2).
- NV content: never compared; not in scope without reading modem partitions (forbidden by this card).
