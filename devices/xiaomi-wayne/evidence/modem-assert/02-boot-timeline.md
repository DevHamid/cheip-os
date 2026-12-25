# 02 — Recorded mainline observations of the assert

Date: 2026-12-25. All times from MODEM.md live records on serial 884402d.

| time | event | source |
|---|---|---|
| t=27 s | MBA + mpss up; `remote processor modem is now up`; IPA receives modem-running event | MODEM.md 2026-12-21 probe |
| t=185 s | `ps_logging_helper.c:1043` assert; remoteproc `crashed`; IPA `transaction timeout (ch3, ...)` right after | same |
| t=1944.9 s | second recorded assert on a different boot | repo record cited in evidence/README.md |
| pre-assert | `qrtr-lookup` lists modem services; `qmicli --dms-get-ids` returns IMEI/ESN/MEID | MODEM.md 2026-12-24 probe |
| post-assert | `mmcli -L` empty; no /dev/wwan*; remoteproc state `crashed` | same |
| restart test | `echo start > .../remoteproc1/state` blocked >180 s, state stuck `crashed`, writer killed | MODEM.md |

## Why `start`/`stop` hang on a crashed modem (inference from driver, applies to the in-tree qcom_q6v5_mss.c and mainline)

Post-fatal the firmware is dead. `qcom_q6v5_request_stop()` waits for `stop_ack`/`stop_done` that never arrive; `q6v5_start()` re-waits for the ready handshake. The sysfs `state` store serializes on the remoteproc lock, so `start`/`stop` blocks until the wait times out or the writer is killed; state stays `crashed`. Recovery is a phone reboot only. Do not write `start` on a crashed modem as a test, and do not write modem partitions.

## Timing reads (inference)

Two recorded asserts at 185 s and 1944.9 s — not a fixed timer; varies with log/traffic production. Argues against a watchdog/fixed-timer cause (H4), consistent with log-buffer fill (H1). A later boot must re-measure; do not generalize from two points.
