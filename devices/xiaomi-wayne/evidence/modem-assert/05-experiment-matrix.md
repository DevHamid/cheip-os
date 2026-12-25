# 05 — Experiment matrix: one variable per boot

Date: 2026-12-25. Rule: change exactly one variable between boots; capture every boot with 06-capture-kit.sh; no modem partition writes; no remoteproc `start`/`stop` while state is `crashed` (reboot instead).

| boot | variable | purpose | acceptance |
|---|---|---|---|
| A baseline | current image; IPA module not loaded; no ModemManager data connect; qmicli reads only | reference assert time and text | remoteproc up at t≈27 s; assert at t≈185 s; text `ps_logging_helper.c:1043` |
| B IPA present | Boot A + `modprobe ipa` (2.6L port, kernel/0012-0017); nothing else changed | separate IPA interaction from firmware/NV | assert time/text unchanged vs A → IPA not the trigger (H2 weakened); text becomes `ipa_util.c:1089` or assert moves into IPA event window → H2 |
| C no MM data path | Boot A with ModemManager stopped; qmicli reads only (`--dms-get-ids`, `--nas-get-serving-system`, `--wms-get-routes`) | isolate MM's mux-bound WDS sequence | qmicli calls survive (per modem-data-isolation.md probe table); assert unchanged → MM connect not the trigger |

Per-boot capture: `date -u`; `uname -r`; `uptime`; `cat /sys/class/remoteproc/*/name state`; `dmesg -T | grep -iE 'q6v5|mss|modem|ipa|qmi|glink|assert|fatal'` from boot through assert+120 s; /var/log/cheip-kmsg.log around the assert; /var/log/cheip-kmsg-prev.log tail; `qrtr-lookup`; `ls /sys/class/net`; `mmcli -L`; `ps -o pid,stat,etime,args | grep -E ' D| R|DW'`. Store each boot's output under evidence/modem-assert/<boot-label>/.
