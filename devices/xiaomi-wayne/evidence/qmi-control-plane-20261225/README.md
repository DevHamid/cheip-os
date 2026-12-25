# QMI control-plane proof — 2026-12-25 (read-only)

Saved output of one read-only probe session, run over the USB-gadget link
(`ssh root@192.168.1.1`) on the **ImmortalWrt 24.10 ROM** (vendor 4.19 kernel
`4.19.325-LKGeek-perf-devhamid`, uptime 49 512 s at the first command,
modem `ONLINE`). This is the reference implementation on the same phone and the
same modem firmware — it is **not** the pmOS/mainline image, which was not
reachable for testing (the phone boots the OpenWrt ROM).

No traffic was generated, no state was changed: every command below is a read
(`qmicli` Get / `mmcli` show / sysfs statistics).

## What each file is

| file | command | result |
|---|---|---|
| `01-qrtr-lookup.txt` | `/usr/lib/wayne/radio/qrtr-lookup` (no filter) | 72 rows. Modem at node 0: DMS 2, NAS 3, WMS 5, UIM 11, WDS 1, CAT 10, Voice 9, PDC 36, EFS 21, IPA 49. AP at node 1: RFS 14, servreg locator 64, TFTP 4096, DHMS 52, DIAG transports. |
| `02-dms-operating-mode.txt` | `qmicli -d qrtr://0 --dms-get-operating-mode` | `online` |
| `03-dms-get-ids.txt` | `qmicli -d qrtr://0 --dms-get-ids` | answered (IMEI/ESN/MEID redacted) |
| `04-uim-card-status.txt` | `qmicli -d qrtr://0 --uim-get-card-status` | provisioning application = slot 2 / app 1; slot 1 usim `detected` (not ready), slot 2 usim `ready` + isim `detected`, PIN1 `disabled` |
| `05-nas-serving-system.txt` | `qmicli -d qrtr://0 --nas-get-serving-system` | `registered`, CS `attached`, PS `attached`, LTE, PLMN 510-10 (TELKOMSEL), roaming off, TAC 7452 (cell id redacted) |
| `06-nas-signal.txt` | `qmicli -d qrtr://0 --nas-get-signal-strength` | LTE RSRP −107 dBm, RSSI −74 dBm, RSRQ −15 dB, SINR 9.0 dB |
| `07-wms-routes.txt` | `qmicli -d qrtr://0 --wms-get-routes` | 6 routes: point class 0/1 → `nv` store-and-notify, class 2 → `uim` store-and-notify |
| `08-wms-supported.txt` | `qmicli -d qrtr://0 --wms-get-supported-messages` | QMI error 71 `InvalidQmiCommand` — the firmware does not implement this Get |
| `09-wms-help.txt` | `qmicli --help-wms` | this build (1.36.0) has **no** message list/send option |
| `10-mmcli-modem0.txt` | `mmcli -m 0` | ports `qrtr0 (qmi)` + `rmnet_ipa0 (net)`, plugin `qcom-soc`, state `connected`, LTE, TELKOMSEL, signal 63 % (IMEI/own number redacted) |
| `11-mmcli-bearer0.txt` | `mmcli -m 0 --bearer=0` | default-attach bearer on `rmnet_data0`, 10.129.106.149/30, gw .150, DNS 192.168.154.30, MTU 1500, 1 121 436 392 B rx / 113 180 690 B tx since 2026-12-24T15:09:50Z |
| `12-mmcli-sms-list.txt` | `mmcli -m 0 --messaging-list-sms` | 6 SMS, all `(received)` |
| `13-counter-delta.txt` | `rmnet_data0` statistics read twice, 15 s apart | rx +2175 B, tx +2318 B, both drop counters 0 |

Redaction: IMEI, ESN, MEID, own number, serving cell id and SMSC are replaced
with `<redacted-…>` tokens. Nothing else was altered.

## Provenance

- Card: `t_d0c042a3` (kanban board `linux-wayne-mainline`), 2026-12-25.
- `qmicli 1.36.0`, `mmcli 1.22.0`, modem firmware
  `MPSS.AT.3.1-00777-SDM660_GEN_PACK-1.290939.2.294155.1` (Jun 02 2020),
  carrier config `ROW_Commercial`.
- SMS timestamp seen in `mmcli -s 5` (`2026-12-25T04:54:30+07`) is inside this
  boot, so the receive path was exercised during this session; the text and the
  originator number are not reproduced here.
