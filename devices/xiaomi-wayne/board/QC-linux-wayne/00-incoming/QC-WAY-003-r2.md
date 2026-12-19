---
id: QC-WAY-003-r2
title: QC: GPU adreno+zap firmware in the initramfs
board: QC-linux-wayne
ticket: WAY-003
round: 2
image: next Port images build from ipa2-port after commit c621048 (device-xiaomi-wayne pkgrel 10)
commit: c621048
station: S1 Display/Input
status: 00-incoming
created: 2026-12-19 02:15
---

## Under test
Ticket WAY-003 (Firmware loading paths), round 2. The orchestrator verified the fix live
on the r8 install by adding the files to /etc/mkinitfs/files-extra/99-adreno.files:

- before: `Direct firmware load for qcom/a530_pm4.fw failed with error -2`,
  `Unable to load a512_zap.mbn`, `gpu hw init failed: -2`
- after: `loaded qcom/a530_pm4.fw from new location`, `loaded qcom/a530_pfp.fw`,
  no zap error, no `gpu hw init failed`, `/dev/dri/renderD128` present

## Checks that must now PASS

1. A fresh image built from ipa2-port contains `/etc/mkinitfs/files-extra/99-adreno.files`
   with the six paths (pm4, pfp, a512_zap.mbn/b00/b01/b02).
2. After install and boot, `dmesg | grep -iE 'a530|zap'` shows both firmware loads and no
   `gpu hw init failed`; `/dev/dri/renderD128` exists.
3. GPU devfreq node `5000000.gpu` exists and no `gpu.*fault|error|timeout` lines appear
   while the UI runs for 10 minutes.
4. Open gap: nothing on the current image actually renders through the GPU (no compositor,
   no GL test tool). A render verification (e.g. kmscube or an EGL test binary shipped in
   the image) is still required before this card can claim "GPU works", not just "GPU init".

## Independence rules (QC worker)
1. You did not write this fix. Do not read the fix report's conclusions until your own results are saved.
2. Boot the image given above fresh (`fastboot boot`, no flashing). Record `uname -r` and the image hash.
3. Run `parity-check.sh --baseline ./baseline --active` into reports/WAY-003/qc-r2/ and the full regression (all other IDs must not get worse than the last accepted run).
4. For tiles with MANUAL steps, ask the human operator the exact question and record the answer verbatim.
5. Flaky = fails once in three runs: that is a FAIL. Need 3/3 PASS for hardware-timing checks (Wi-Fi, modem, audio, sensors).
6. You may not edit code, DT, config or firmware. Only report.

## QC report (use templates/qc-report.md)
