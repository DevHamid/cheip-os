#!/bin/sh
# Evidence pull + leave the driver healthy. Read-only apart from one
# unbind/bind so the handset is not left with a wedged VFE.
set -u
OUT=/tmp/cam-dbgk
echo "== kernel/uptime"; uname -r; cut -d. -f1 /proc/uptime
echo "== probe evidence (sensors)"
dmesg | grep -iE 'imx486|imx376|cci|csiphy|csid|ispif|vfe' | grep -viE 'status0|status1' | head -40
echo "== probe deferrals"; dmesg | grep -ciE 'deferred probe|EPROBE_DEFER'
echo "== i2c devices"; ls /sys/bus/i2c/devices/ | grep -E '0010|001a' | tr '\n' ' '; echo
echo "== cam -l"; cam -l 2>&1 | head -30
echo "== topology (current)"; media-ctl -d /dev/media0 -p 2>&1
echo "== capture attempts"
for f in capture.txt capture-vfe1.txt cap-dbg.txt; do [ -f $OUT/$f ] && { echo "-- $f"; cat $OUT/$f; }; done
echo "== frame sizes"; ls -l $OUT/*.raw 2>&1
echo "== status histograms VFE0 (5s)"; grep -o 'status1 = 0x[0-9a-f]*' $OUT/dmesg-dbg.txt 2>/dev/null | sort | uniq -c | sort -rn | head -5
echo "== status histograms VFE1 (8s)"; grep -o 'status1 = 0x[0-9a-f]*' $OUT/dmesg-vfe1.txt 2>/dev/null | sort | uniq -c | sort -rn | head -5
echo "== camss error lines (whole buffer)"; dmesg | grep -iE 'camss|vfe|overflow|violation|halt' | grep -viE 'status0|status1' | tail -20
echo "== cleanup: unbind/bind to leave a healthy driver"
DRV=/sys/bus/platform/drivers/qcom-camss
timeout 30 sh -c "echo ca00020.camss > $DRV/unbind"; echo "unbind rc=$?"
sleep 2
timeout 60 sh -c "echo ca00020.camss > $DRV/bind"; echo "bind rc=$?"
sleep 3
echo "== after cleanup: entities + enabled links"
media-ctl -d /dev/media0 -p 2>/dev/null | grep -c '^- entity'
media-ctl -d /dev/media0 -p 2>/dev/null | grep -E 'ENABLED' | grep -v IMMUTABLE | wc -l
dmesg | tail -5
