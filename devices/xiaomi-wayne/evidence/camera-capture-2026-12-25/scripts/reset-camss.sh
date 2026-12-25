#!/bin/sh
# Reset the camss driver without rebooting (unbind/bind the platform device),
# then rebuild the one-path topology and set the formats.
#
# Needed because a failed stream leaves the VFE wedged: after a "VFE halt
# timeout" every later STREAMON dies with EPIPE, so a retry has to start from
# a freshly probed driver.
set -u
DRV=/sys/bus/platform/drivers/qcom-camss
DEV=ca00020.camss
SENSOR="imx486 1-0010"

BUSY=$(ps -eo args 2>/dev/null | grep -cE "[c]am-bringup|[v]4l2-ctl" || true)
echo "== other capture running: $BUSY"
[ "$BUSY" -eq 0 ] || { echo "ABORT: another capture is in flight"; exit 9; }
echo "== driver present"; ls $DRV 2>&1 | head -5
echo "== unbind"; timeout 30 sh -c "echo $DEV > $DRV/unbind" 2>&1; echo "rc=$?"
sleep 2
echo "== bind"; timeout 60 sh -c "echo $DEV > $DRV/bind" 2>&1; echo "rc=$?"
sleep 4
echo "== media device"; ls -l /dev/media0 /dev/video0 2>&1
echo "== entities after rebind"; media-ctl -d /dev/media0 -p 2>/dev/null | grep -cE '^- entity'
echo "== enabled links after rebind (expect only IMMUTABLE)"; media-ctl -d /dev/media0 -p 2>/dev/null | grep -E 'ENABLED' | grep -v IMMUTABLE | head
echo "== enable path"
media-ctl -d /dev/media0 --link "\"$SENSOR\":0->\"msm_csiphy1\":0[1]" 2>&1
media-ctl -d /dev/media0 --link "\"msm_csiphy1\":1->\"msm_csid1\":0[1]" 2>&1
media-ctl -d /dev/media0 --link "\"msm_csid1\":1->\"msm_ispif1\":0[1]" 2>&1
media-ctl -d /dev/media0 --link "\"msm_ispif1\":1->\"msm_vfe0_rdi0\":0[1]" 2>&1
echo "== formats"
media-ctl -d /dev/media0 --set-v4l2 "\"$SENSOR\":0[fmt:SRGGB10_1X10/4032x3016]" 2>&1
for e in msm_csiphy1 msm_csid1 msm_ispif1 msm_vfe0_rdi0; do
	for pad in 0 1; do
		media-ctl -d /dev/media0 --set-v4l2 "\"$e\":$pad[fmt:SRGGB10_1X10/4032x3016]" 2>&1
	done
done
echo "== state"
media-ctl -d /dev/media0 -p 2>/dev/null | grep -E 'ENABLED' | grep -v IMMUTABLE
v4l2-ctl -d /dev/video0 --get-fmt-video 2>&1 | head -4
