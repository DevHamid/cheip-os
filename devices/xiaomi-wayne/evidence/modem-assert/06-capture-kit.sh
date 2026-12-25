#!/bin/sh
# 06-capture-kit.sh — read-only collector for the next mainline boot (t_47ff0d44)
# Run ON the phone over the sanctioned path:
#   wayne-connect.sh ssh 'sh -s' < 06-capture-kit.sh > capture-bootA.txt
# or push then run:  wayne-connect.sh ssh 'sh /tmp/06-capture-kit.sh'
# BusyBox-safe (ash): no bashisms, writes only to /tmp (tmpfs), no modem partition writes.
# Every section is prefixed with a header line so one file holds a complete boot.

SEP="--------------------------------------------------------------------------"

sec() { echo; echo "### $1"; echo "$SEP"; }

have() { command -v "$1" >/dev/null 2>&1; }

sec "identity"
date -u 2>/dev/null || echo "(no date)"
uname -a 2>/dev/null || cat /proc/version
uptime 2>/dev/null
grep -o 'androidboot.serialno=[^ ]*' /proc/cmdline 2>/dev/null
grep -o 'product=wayne' /proc/cmdline 2>/dev/null || true

sec "remoteproc"
for r in /sys/class/remoteproc/*; do
  [ -e "$r" ] || continue
  echo "$(basename "$r") name=$(cat "$r/name" 2>/dev/null) state=$(cat "$r/state" 2>/dev/null)"
done

sec "dmesg-modem-window"
if have dmesg; then
  dmesg 2>/dev/null | grep -iE 'q6v5|mss|modem|ipa|qmi|glink|assert|fatal|remoteproc' | tail -n 220
else
  echo "(dmesg unavailable)"
fi

sec "kmsg-logs"
for f in /var/log/cheip-kmsg.log /var/log/cheip-kmsg-prev.log; do
  [ -e "$f" ] || { echo "$f: (not present)"; continue; }
  echo "--- $f tail ---"
  tail -n 120 "$f" 2>/dev/null
done

sec "qrtr"
have qrtr-lookup && qrtr-lookup 2>/dev/null || echo "(qrtr-lookup unavailable)"

sec "network-interfaces"
ls -d /sys/class/net/* 2>/dev/null | while read i; do
  base=$(basename "$i")
  oper=$(cat "$i/operstate" 2>/dev/null)
  echo "$base operstate=$oper"
done

sec "modemmanager"
have mmcli && mmcli -L 2>/dev/null || echo "(mmcli unavailable)"

sec "process-states"
ps 2>/dev/null | grep -E ' modem|mmcli|rmtfs|tqftps|ModemManager|qrtr| D |DW' || echo "(ps parse empty)"

sec "end"
echo "capture complete: $(date -u 2>/dev/null)"

# Also stage a copy in /tmp for redundancy (tmpfs, gone after reboot — redirect stdout too).
if [ -w /tmp ]; then
  : >/tmp/modem-assert-capture-last.txt 2>/dev/null || true
fi
