#!/bin/sh
# ipa2-live-test.sh - what to read after RAM-booting a CI image that carries the
# IPA 2.6L driver (patches 0012-0017). Run as root on the phone.
#
#   sh ipa2-live-test.sh            # probe only (read-only, no modem commands)
#   sh ipa2-live-test.sh connect    # also bring a bearer up and ping (state-changing)
#
# The module comes from the SAME build as the running kernel (CONFIG_QCOM_IPA2_LITE=m):
#   tools/pull-image-file.py --manifest xiaomi-wayne-manifest.json \
#       --partition-scan /usr/lib/modules/7.2.15-sdm660/kernel/drivers/net/ipa2-lite/ipa2_lite.ko.zst \
#       --out /tmp/ipa2_lite.ko.zst --modinfo
# and is pushed to /tmp/ipa2_lite.ko before this runs.

set -u
MODE="${1:-probe}"

say() { echo; echo "== $*"; }

say "kernel"
uname -r
zcat /proc/config.gz 2>/dev/null | grep -E '^CONFIG_QCOM_IPA2_LITE|^CONFIG_QCOM_IPA=' || echo "(no config.gz)"

say "device tree: the 0017 node must be here"
FOUND=""
for f in $(find /proc/device-tree -name compatible 2>/dev/null); do
	case "$(tr -d '\000' < "$f" 2>/dev/null)" in
	*qcom,ipa-lite-v2.6*) FOUND="$f";; esac
done
if [ -n "$FOUND" ]; then echo "ipa node compatible: $FOUND"
else echo "MISSING: no qcom,ipa-lite-v2.6 in the running DT - the driver will not probe"; fi
ls /sys/bus/platform/devices/ 2>/dev/null | grep -i ipa || echo "(no ipa platform device yet)"

say "module load"
if lsmod 2>/dev/null | grep -q '^ipa2_lite'; then echo "already loaded"
elif [ -f /tmp/ipa2_lite.ko ]; then
	insmod /tmp/ipa2_lite.ko && echo "insmod ok" || echo "insmod FAILED"
else
	modprobe ipa2_lite 2>&1 && echo "modprobe ok" || echo "no module at /tmp/ipa2_lite.ko and modprobe failed"
fi
lsmod 2>/dev/null | grep -E 'ipa2_lite|ipa|rmnet'

say "dmesg after load"
dmesg 2>/dev/null | grep -aiE 'ipa2|ipa-lite|rmnet' | tail -30 || \
	grep -aiE 'ipa2|ipa-lite|rmnet' /var/log/cheip-kmsg.log | tail -30

say "net devices"
ls /sys/class/net
for n in rmnet_ipa0; do
	[ -e "/sys/class/net/$n" ] || { echo "$n: absent"; continue; }
	echo "$n: operstate=$(cat /sys/class/net/$n/operstate) mtu=$(cat /sys/class/net/$n/mtu)"
	[ -e "/sys/class/net/$n/device/modalias" ] && echo "  modalias=$(cat /sys/class/net/$n/device/modalias)"
	[ -e "/sys/class/net/$n/device/driver" ] && echo "  driver=$(basename "$(readlink /sys/class/net/$n/device/driver)")"
done

say "modem control plane"
for r in /sys/class/remoteproc/*; do echo "$(basename "$r") $(cat "$r/name" 2>/dev/null) $(cat "$r/state" 2>/dev/null)"; done
qmicli -d qrtr://0 --dms-get-operating-mode 2>&1 | tail -2
mmcli -L 2>&1 | head -3

if [ "$MODE" = connect ]; then
	say "data session (state-changing)"
	mmcli -m 0 --simple-connect="apn=${APN:-internet},ip-type=ipv4" 2>&1 | tail -5
	ip addr show 2>/dev/null | grep -E 'rmnet|qmap' -A2 | head -20
	TX0=$(cat /sys/class/net/rmnet_ipa0/statistics/tx_packets 2>/dev/null || echo 0)
	say "ping (tx_packets before=$TX0)"
	ping -c 20 -s 1300 "${PING_TARGET:-8.8.8.8}" 2>&1 | tail -4
	TX1=$(cat /sys/class/net/rmnet_ipa0/statistics/tx_packets 2>/dev/null || echo 0)
	RX1=$(cat /sys/class/net/rmnet_ipa0/statistics/rx_packets 2>/dev/null || echo 0)
	echo "rmnet_ipa0 tx_packets=$TX1 (delta $((TX1-TX0))) rx_packets=$RX1"
	dmesg 2>/dev/null | grep -aiE 'ipa2|bus error|transaction timeout' | tail -10
fi

say "done"
