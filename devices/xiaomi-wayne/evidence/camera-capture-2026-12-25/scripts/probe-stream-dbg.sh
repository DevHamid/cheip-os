#!/bin/sh
# One script: reset camss, rebuild the path, enable VFE ISR dynamic debug,
# stream for 5 s, then print the status-bit histogram.
# Private output dir so another worker's /tmp/cam does not collide.
set -u
OUT=/tmp/cam-dbgk
mkdir -p $OUT
DRV=/sys/bus/platform/drivers/qcom-camss
DEV=ca00020.camss
SENSOR="imx486 1-0010"
M=/dev/media0

BUSY=$(ps -eo args 2>/dev/null | grep -cE "[c]am-bringup|[v]4l2-ctl" || true)
echo "== other capture running: $BUSY"
[ "$BUSY" -eq 0 ] || { echo "ABORT: another capture is in flight"; exit 9; }

echo "== unbind/bind"
timeout 30 sh -c "echo $DEV > $DRV/unbind"; echo "unbind rc=$?"
sleep 2
timeout 60 sh -c "echo $DEV > $DRV/bind"; echo "bind rc=$?"
sleep 4
media-ctl -d $M -p 2>/dev/null | grep -c '^- entity' | sed 's/^/entities: /'

echo "== path"
media-ctl -d $M --link "\"$SENSOR\":0->\"msm_csiphy1\":0[1]"
media-ctl -d $M --link "\"msm_csiphy1\":1->\"msm_csid1\":0[1]"
media-ctl -d $M --link "\"msm_csid1\":1->\"msm_ispif1\":0[1]"
media-ctl -d $M --link "\"msm_ispif1\":1->\"msm_vfe0_rdi0\":0[1]"
echo "== formats"
media-ctl -d $M --set-v4l2 "\"$SENSOR\":0[fmt:SRGGB10_1X10/4032x3016]"
for e in msm_csiphy1 msm_csid1 msm_ispif1 msm_vfe0_rdi0; do
	for pad in 0 1; do media-ctl -d $M --set-v4l2 "\"$e\":$pad[fmt:SRGGB10_1X10/4032x3016]"; done
done
media-ctl -d $M -p > $OUT/topology-stream.txt 2>&1
grep -E 'ENABLED' $OUT/topology-stream.txt | grep -v IMMUTABLE

echo "== dynamic debug on"
mount -t debugfs none /sys/kernel/debug 2>/dev/null
D=/sys/kernel/debug/dynamic_debug/control
for f in camss-vfe-4-8.c camss-vfe-gen1.c camss-video.c camss-csid.c camss-ispif.c camss-csiphy.c; do
	echo "file $f +p" > $D 2>/dev/null
done
echo "sites: $(grep -c '=p' $D 2>/dev/null)"
dmesg -c > $OUT/dmesg-pre.txt 2>/dev/null || true

echo "== stream 5 s"
timeout 5 v4l2-ctl -d /dev/video0 --set-fmt-video=width=4032,height=3016,pixelformat=pRAA \
	--stream-mmap=1 --stream-count=1 --stream-to=$OUT/frame.raw > $OUT/capture.txt 2>&1
echo "rc=$? bytes=$(wc -c < $OUT/frame.raw 2>/dev/null || echo 0)"
cat $OUT/capture.txt
dmesg > $OUT/dmesg-dbg.txt 2>&1
for f in camss-vfe-4-8.c camss-vfe-gen1.c camss-video.c camss-csid.c camss-ispif.c camss-csiphy.c; do
	echo "file $f -p" > $D 2>/dev/null
done
echo "== status0 histogram"; grep -o 'status0 = 0x[0-9a-f]*' $OUT/dmesg-dbg.txt | sort | uniq -c | sort -rn | head
echo "== status1 histogram"; grep -o 'status1 = 0x[0-9a-f]*' $OUT/dmesg-dbg.txt | sort | uniq -c | sort -rn | head
echo "== other camss lines"; grep -iE 'camss|csid|ispif|csiphy|imx486' $OUT/dmesg-dbg.txt | grep -v 'status0 =' | tail -25
echo "== total dbg lines"; grep -c 'status0 =' $OUT/dmesg-dbg.txt
