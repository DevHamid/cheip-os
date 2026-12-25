# STATUS — Xiaomi Mi 6X (wayne), Android-parity line

Maintained by the Orchestrator after every QC verdict (`WORKFLOW.md` §6). Levels are
the `CHECKLIST.md` section D ones: **A** hardware recognised, **B** works (human
PASS), **C** behaves like Android (measured vs baseline), **D** costs like Android.

| | |
|---|---|
| Run | 2026-12-25 (levels transcribed from `PARITY-MATRIX.md` run1, 2026-12-24 17:21 UTC — **not** re-measured for this file) |
| Kernel | `7.2.15-sdm660` `#3-xiaomi-wayne` (built Tue Dec 22 18:07:39 UTC 2026) |
| Image | CI run 51677927038 payload (`SUSPEND.md:75`); no sha256 recorded in this table |
| Tree | cheip-os `main` at `3cbc412` + this card's branch |
| Android baseline | **absent** — `baseline.env`/`features.txt` never captured (no stock Android on the handset, `adb` empty, reflash forbidden). See `PARITY-MATRIX.md` §"Missing baseline" |
| Automated parity | **75 %** (run1: 39 PASS / 13 FAIL / 6 WARN / 4 SKIP / 8 MANUAL) |
| MANUAL pending | 8 |
| First-pass yield | n/a (no QC round closed since run1) |
| Non-1:1 items | [`WAIVERS.md`](WAIVERS.md) — 8 entries, **all unsigned**: G3 is open |

## Tiles

| Tile | Level | Last QC | Ticket | Notes / waiver |
|---|---|---|---|---|
| 1 Device information | A | run1 | `t_f420405f` | `Xiaomi Mi 6X`, `qcom,sdm660`, 3594 MiB, `mmcblk1` |
| 2 Wi-Fi | A | run1 | `t_82d616b9` | `wlan0`, scan OK; `fw.load` WARN, `country 00`, random MAC per boot (open) |
| 3 Bluetooth | A | run1 | `t_28250a59` | `hci0` up; pair/scan is a human step (open) |
| 4 Cellular | A (firmware only) | run1 | `t_1a2b7d2a`, `t_47ff0d44` | remoteproc running, `mmcli -L` empty; mainline firmware asserts ~185 s (`FEATURES.md:115`) |
| 5 VoLTE | — (**Unlikely**) | run1 | **W-2** | no open IMS client; modem advertises IMS services (`evidence/qmi-control-plane-20261225/01-qrtr-lookup.txt:23,43`). Waiver unsigned |
| 6 NFC | **N/A** | run1 | **W-1** | no hardware (owner-confirmed) — waiver unsigned |
| 7 Charging port | A | run1 | `t_9132537b` | charger online; `typec` class absent **by design** (no TCPM, no PM660 port driver — CC detection in SMB2, `USB-PORT.md`); data USB2-only; both cable orientations untested |
| 8 Battery health | A | run1 | `t_687c85e8` | `qcom-battery` + `pmi8998_fg`, 3000 mAh design; `charge_full*` not exposed |
| 9 Speaker & microphone | A | run1 | `t_66379269` | card `X6X`, playback/capture devices; no usable UCM profile |
| 10 Vibration | A | run1 | `t_04e018b3` | `spmi_haptics` FF device; owner has not felt it yet |
| 11 Touch screen | A | run1 | — | `nt36672a-ts`, ABS + multitouch |
| 12 Colour & burn-in | A | run1 | — | `card1-DSI-1` connected, 1080x2160, backlight 1069/4095 |
| 13 Camera | — | run1 | `t_554e7930`, `t_4062c74f` | capture FAIL: VFE RDI write master overflows, no frame. **Quality half waived (W-4, unsigned)** |
| 14 LED flash (rear/front) | — | run1 | `t_843c69b7` | no LED class device for the PM660L flash channels |
| 15 Buttons | A | run1 | — | `pm8941_pwrkey`, `pm8941_resin`, `gpio-keys`; press is a human step |
| 16 Light & proximity | A (proximity only) | run1 | `t_b7f1366b` | prox streams (0.05 = nothing detected); **light not exposed** (LTR578 ALS half, `sns.reg-xiaomi,wayne` missing) |
| 17 Accelerometer | A | run1 | `t_b7f1366b` | \|a\| = 9.648 m/s² over 27 buffered samples |
| 18 Gyroscope | A | run1 | `t_b7f1366b` | \|w\| = 0.00276 rad/s at rest |
| 19 Compass | A | run1 | `t_b7f1366b` | \|B\| = 0.51 gauss standalone; in-run sample flaky |
| 20a Fingerprint | — (**Unlikely**) | run1 | **W-5** | sensor is FPC (`run1/dmesg.txt:69`), nothing bound; model/protocol unknown. Waiver unsigned |
| 20b Face unlock | — (**Hard**) | run1 | **W-6**, `t_107175ce`, `t_6dfe7891` | front IMX376 capture open; howdy+PAM not installed; not security-equivalent. Waiver unsigned |
| GPU / CPU freq / idle / thermal | A | run1 | `t_8ff2141a`, `t_137dd948` | render node + FD512; 2 policies 300 MHz–1.82/2.34 GHz; `cpu-sleep-0-0` entered; 12 zones, hottest 52.1 °C |
| Suspend / deep sleep | partial | `SUSPEND.md` | `t_6ad697e5`, `t_e24fc862` | `s2idle` only; no proven suspend cycle |
| Standby current vs Android | — (**Hard**) | `SUSPEND.md:118-130` | **W-7** | ≈330 mA mean screen-off; no Android figure to compare. Waiver unsigned |

## What this file does and does not claim

- It is a **transcription** of `PARITY-MATRIX.md` (run1, commit `f551860`) with the
  waiver ids attached. No level here was re-measured on 2026-12-25, and **no tile is
  claimed at level B or C** — the human steps and the Android baseline are both still
  missing.
- Level C ("behaves like Android") is unclaimable while `baseline.env` does not
  exist; `CHECKLIST.md:75` defines it as "measured values within tolerance of
  baseline". `PARITY-MATRIX.md` §"Missing baseline" has the full argument.
- G3 (`WORKFLOW.md:101-105`) additionally needs two identical full runs, 5 identical
  cold boots, a 30 min idle + 30 min load soak, and signed waivers. None of those are
  done; this file does not move the gate.
