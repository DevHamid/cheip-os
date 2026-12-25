#!/bin/sh
# Same path, but the capture line is VFE1 RDI0 (/dev/video3) instead of VFE0
# RDI0 (/dev/video0).  VFE0 reports IMAGE_MASTER_0 BUS OVERFLOW while the RDI
# SOF arrives at 30 fps, so the write master is not draining; VFE1 is a
# separate instance with its own GDSC and bus, which discriminates a VFE0
# power/bus problem from a global one.
set -u
OUT=/tmp/cam-dbgk
mkdir -p $OUT
DRV=/sys/bus/platform/drivers/qcom-camss
DEV=ca00020.camss
SENSOR="imx486 1-0010"
M=/dev/media0
VID=/dev/video3
RDI=msm_vfe1_rdi0

BUSY=$(ps -eo args 2>/dev/null | grep -cE "[c]am-bringup|[v]4l2-ctl" || true)
echo "== other capture running: $BUSY"
[ "$BUSY" -eq 0 ] || { echo "ABORT: another capture is in flight"; exit 9; }

echo "== unbind/bind"
timeout 30 sh -c "echo $DEV > $DRV/unbind"; echo "unbind rc=$?"
sleep 2
timeout 60 sh -c "echo $DEV > $DRV/bind"; echo "bind rc=$?"
sleep 4

echo "== path via ispif1 -> $RDI -> $VID"
media-ctl -d $M --link "\"$SENSOR\":0->\"msm_csiphy1\":0[1]"
media-ctl -d $M --link "\"msm_csiphy1\":1->\"msm_csid1\":0[1]"
media-ctl -d $M --link "\"msm_csid1\":1->\"msm_ispif1\":0[1]"
media-ctl -d $M --link "\"msm_ispif1\":1->\"$RDI\":0[1]"
media-ctl -d $M --set-v4l2 "\"$SENSOR\":0[fmt:SRGGB10_1X10/4032x3016]"
for e in msm_csiphy1 msm_csid1 msm_ispif1 "$RDI"; do
	for pad in 0 1; do media-ctl -d $M --set-v4l2 "\"$e\":$pad[fmt:SRGGB10_1X10/4032x3016]"; done
done
media-ctl -d $M -p > $OUT/topology-vfe1.txt 2>&1
grep -E 'ENABLED' $OUT/topology-vfe1.txt | grep -v IMMUTABLE

mount -t debugfs none /sys/kernel/debug 2>/dev/null
D=/sys/kernel/debug/dynamic_debug/control
for f in camss-vfe-4-8.c camss-vfe-gen1.c camss-video.c; do echo "file $f +p" > $D 2>/dev/null; done
dmesg -c > $OUT/dmesg-pre-vfe1.txt 2>/dev/null || true

echo "== stream 8 s from $VID"
timeout 8 v4l2-ctl -d $VID --set-fmt-video=width=4032,height=3016,pixelformat=pRAA \
	--stream-mmap=1 --stream-skip=3 --stream-count=1 --stream-to=$OUT/frame-vfe1.raw > $OUT/capture-vfe1.txt 2>&1
rc=$?
echo "rc=$rc bytes=$(wc -c < $OUT/frame-vfe1.raw 2>/dev/null || echo 0)"
cat $OUT/capture-vfe1.txt
dmesg > $OUT/dmesg-vfe1.txt 2>&1
for f in camss-vfe-4-8.c camss-vfe-gen1.c camss-video.c; do echo "file $f -p" > $D 2>/dev/null; done
echo "== status histograms"
grep -o 'status0 = 0x[0-9a-f]*' $OUT/dmesg-vfe1.txt | sort | uniq -c | sort -rn | head -5
grep -o 'status1 = 0x[0-9a-f]*' $OUT/dmesg-vfe1.txt | sort | uniq -c | sort -rn | head -5
echo "== camss errors"; grep -iE 'camss|vfe|overflow|violation|timeout' $OUT/dmesg-vfe1.txt | grep -v 'status0 =' | tail -15
if [ -s $OUT/frame-vfe1.raw ]; then
	echo "== FRAME"; wc -c < $OUT/frame-vfe1.raw; sha256sum $OUT/frame-vfe1.raw
	od -An -tu1 -N 262144 $OUT/frame-vfe1.raw | awk '{for(i=1;i<=NF;i++){v=$i;n++;s+=v;if(n==1||v<mn)mn=v;if(n==1||v>mx)mx=v}} END{printf "min=%d max=%d mean=%d n=%d\n",mn,mx,s/n,n}'
fi
