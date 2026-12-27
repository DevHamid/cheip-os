#!/bin/sh
# modem-order-probe.sh - prove qrtr.ko is up before rmtfs starts (t_45d15552).
# Run as root on the phone. Writes /tmp/modem-order-report.txt.
# Exit 0 = qrtr before rmtfs, 3 = rmtfs before qrtr, 4 = evidence missing.
R=/tmp/modem-order-report.txt; : >$R
say(){ echo "$*" | tee -a $R; }
[ "$(id -u)" = 0 ] || { echo run-as-root >&2; exit 2; }
UP=$(cut -d' ' -f1 /proc/uptime)
say "== modem order probe $(date -u) kernel $(uname -r) uptime ${UP}s"
# 1. dmesg load sequence: qrtr vs rmtfs_mem vs modem rproc, with kernel seconds
K=$(dmesg 2>/dev/null || cat /var/log/cheip-kmsg.log)
echo "$K" | grep -aE 'PF_QIPCRTR|qrtr|qcom_rmtfs_mem|rmtfs_mem|qcom-q6v5-mss|4080000.remoteproc' | head -15 | tee -a $R
Q=$(echo "$K" | grep -a PF_QIPCRTR | head -1 | awk '{print $2}' | tr -d '[]')
say "qrtr_ts=${Q:-none}"
# 2. rmtfs start = /proc/<pid>/stat field 22 (ticks since boot) / 100
P=$(pidof rmtfs | awk '{print $1}')
RS=
if [ -n "$P" ]; then S=$(awk '{print $22}' /proc/$P/stat); RS=$(awk -v t=$S 'BEGIN{printf "%.3f", t/100}'); say "rmtfs_pid=$P rmtfs_start=${RS}s"; else say "rmtfs not running"; fi
# 3. module deps: qrtr_smd depends qrtr; qcom_rmtfs_mem is the uio rmtfs maps
for m in qrtr qrtr_smd qcom_rmtfs_mem; do say "$m depends=$(modinfo -F depends $m 2>/dev/null)"; done
modprobe --show-depends qrtr_smd 2>/dev/null | tee -a $R
# 4. the three hook surfaces
say "-- /etc/modules and modules-load.d:"; grep -nE 'qrtr|rmtfs' /etc/modules 2>/dev/null | tee -a $R
for d in /etc/modules-load.d /lib/modules-load.d /run/modules-load.d; do [ -d $d ] && grep -rnE 'qrtr|rmtfs' $d 2>/dev/null | tee -a $R; done
say "-- /etc/local.d (runs at END of default, after rmtfs):"; grep -rlnE 'modprobe (qrtr|qcom_rmtfs|rmtfs)|insmod.*qrtr' /etc/local.d 2>/dev/null | tee -a $R
say "-- /etc/init.d/rmtfs depend():"; sed -n '/^depend()/,/^}/p' /etc/init.d/rmtfs 2>/dev/null | tee -a $R
for r in sysinit boot default; do ls /etc/runlevels/$r 2>/dev/null | grep -E '^(modules|rmtfs|udev-settle|qrtr-ns)$' | sed "s/^/$r: /" | tee -a $R; done
if [ -e /etc/init.d/qrtr-ns ]; then say "-- qrtr-ns depend():"; sed -n '/^depend()/,/^}/p' /etc/init.d/qrtr-ns | tee -a $R; else say "no /etc/init.d/qrtr-ns (Alpine qrtr built -Dqrtr-ns=disabled)"; fi
# 5. verdict: qrtr must register at or before rmtfs starts
if [ -n "$Q" ] && [ -n "$RS" ]; then
  if awk -v q=$Q -v r=$RS 'BEGIN{exit !(q<=r)}'; then say "ORDER OK qrtr=${Q}s <= rmtfs=${RS}s"; exit 0; fi
  say "ORDER BAD rmtfs=${RS}s < qrtr=${Q}s"; exit 3
fi
say "ORDER UNKNOWN"; exit 4
