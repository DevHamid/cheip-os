---
id: QC-WAY-003-r1
title: QC: Firmware loading paths
board: QC-linux-wayne
ticket: WAY-003
round: 1
image: run 50276980375 (artifact verified: all six new firmware files in xiaomi-wayne.img; artifact not retained on disk)
commit: e9077c0
station: S1 Display/Input
status: 00-incoming
created: 2026-12-18 14:27
---

## Under test
Ticket WAY-003 (Firmware loading paths), image/commit above. Fix report: reports/WAY-003/fix-r1/

## Checks that must now PASS


## Independence rules (QC worker)
1. You did not write this fix. Do not read the fix report's conclusions until your own results are saved.
2. Boot the image given above fresh (`fastboot boot`, no flashing). Record `uname -r` and the image hash.
3. Run `parity-check.sh --baseline ./baseline --active` into reports/WAY-003/qc-r1/ and the full regression (all other IDs must not get worse than the last accepted run).
4. For tiles with MANUAL steps, ask the human operator the exact question and record the answer verbatim.
5. Flaky = fails once in three runs: that is a FAIL. Need 3/3 PASS for hardware-timing checks (Wi-Fi, modem, audio, sensors).
6. You may not edit code, DT, config or firmware. Only report.

## QC report (use templates/qc-report.md)
