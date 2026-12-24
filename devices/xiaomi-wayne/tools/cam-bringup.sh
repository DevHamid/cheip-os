#!/bin/sh
# Camera bring-up on wayne (Mi 6X) — run as root on the phone.
# Card t_45f80fdb. Nothing here writes a partition.
#
# Usage: sh cam-bringup.sh [outdir]     (default /tmp/cam)
#
# What it proves, in order:
#   1. camss + cci bound and the three sensors answered on the CCI bus
#   2. the media graph has sensor -> csiphy -> csid -> ispif -> vfe -> video
#   3. one raw Bayer frame from the rear MAIN sensor (imx486 @ 0x10, CCI1,
#      csiphy1/csid1/ispif1 -> msm_vfe0_rdi0 -> /dev/video0), saved on disk
#
# Entity names in 7.2.15: sensor "imx486 3-0010" (v4l2_i2c_subdev_init uses
# client->name + adapter number), "msm_csiphy1", "msm_csid1", "msm_ispif1",
# "msm_vfe0_rdi0", video node "msm_vfe0_video0".

set -u
OUT=${1:-/tmp/cam}
mkdir -p "$OUT"
MDEV=/dev/media0

say() { printf '\n=== %s\n' "$*"; }

say "kernel"
uname -a
cat /proc/version

say "dmesg: camera stack (last 90 lines)"
dmesg | grep -iE 'camss|csiphy|csid|ispif|vfe|imx376|imx486|cci|dw976|eeprom' | tail -90

say "i2c: CCI buses and clients"
ls -l /sys/bus/i2c/devices/ 2>&1
echo "--- drivers"
for d in imx486 imx376; do
        printf '%s: ' "$d"
        ls /sys/bus/i2c/drivers/$d/ 2>/dev/null | tr '\n' ' '
        echo
done

say "v4l2 devices"
v4l2-ctl --list-devices 2>&1

say "media topology"
if [ ! -e "$MDEV" ]; then
        echo "NO $MDEV — camss did not register"; exit 1
fi
media-ctl -p -d "$MDEV" 2>&1 | tee "$OUT/media-ctl.txt"

say "libcamera sensors"
cam -l 2>&1 || echo "cam -l failed"

# ---- choose the sensor: rear main imx486 first, else any imx entity --------
SENSOR=$(media-ctl -p -d "$MDEV" 2>/dev/null \
        | sed -n 's/.*entity [0-9]*: \(imx486 [0-9]-[0-9a-f]*\).*/\1/p' | head -1)
[ -n "$SENSOR" ] || SENSOR=$(media-ctl -p -d "$MDEV" 2>/dev/null \
        | sed -n 's/.*entity [0-9]*: \(imx376 [0-9]-[0-9a-f]*\).*/\1/p' | head -1)
echo "SENSOR=$SENSOR"
[ -n "$SENSOR" ] || { echo "NO SENSOR ENTITY in the media graph"; exit 1; }

# Adapter numbers: cci registers i2c-bus@0 first, so i2c-2 = CCI0, i2c-3 = CCI1.
#   imx486 3-0010 -> rear main, cci_i2c1, csiphy1/csid1/ispif1
#   imx376 3-001a -> front,     cci_i2c1, csiphy2/csid2/ispif2
#   imx376 2-001a -> rear aux,  cci_i2c0, csiphy0/csid0/ispif0
case "$SENSOR" in
imx486*)      PHY=1; CSID=1; ISPIF=1 ;;
"imx376 3-001a") PHY=2; CSID=2; ISPIF=2 ;;
"imx376 2-001a") PHY=0; CSID=0; ISPIF=0 ;;
*)            echo "cannot map $SENSOR to a CSI line"; exit 1 ;;
esac
RDI=msm_vfe0_rdi0
VID=/dev/video0
echo "pipeline: $SENSOR -> msm_csiphy$PHY -> msm_csid$CSID -> msm_ispif$ISPIF -> $RDI -> $VID"

# 1280x960 is a supported imx376 mode; for imx486 the driver picks the nearest
# (2016x1508 or 4032x3016) from the format we set here.
W=1280; H=960
MBUS="SBGGR10_1X10"
PIXFMT=BG10          # V4L2_PIX_FMT_SBGGR10P, packed 10-bit

say "set formats on the whole pipeline"
for e in "$SENSOR" "msm_csiphy$PHY" "msm_csid$CSID" "msm_ispif$ISPIF" "$RDI"; do
        media-ctl -d "$MDEV" --set-v4l2 "\"$e\":1[fmt:$MBUS/${W}x${H}]" 2>&1 \
                || media-ctl -d "$MDEV" --set-v4l2 "\"$e\":0[fmt:$MBUS/${W}x${H}]" 2>&1
done

say "topology after format"
media-ctl -p -d "$MDEV" 2>&1 | tee "$OUT/media-ctl-after.txt"

say "capture ONE frame"
# yavta wants the V4L2 pixel format name; v4l2-ctl takes the 4CC "BG10".
if command -v v4l2-ctl >/dev/null 2>&1; then
        v4l2-ctl -d "$VID" --set-fmt-video=width=$W,height=$H,pixelformat=$PIXFMT \
                --stream-mmap=1 --stream-skip=2 --stream-count=1 \
                --stream-to="$OUT/frame.raw" 2>&1
fi

say "result"
ls -l "$OUT"
if [ -s "$OUT/frame.raw" ]; then
        echo "frame.raw size: $(wc -c < "$OUT/frame.raw")"
        md5sum "$OUT/frame.raw"
        nz=$(od -An -tu1 "$OUT/frame.raw" | tr -s ' ' '\n' | grep -vc '^0$')
        echo "non-zero bytes: $nz"
        echo "FRAME CAPTURED: $OUT/frame.raw"
else
        echo "NO FRAME"
        exit 1
fi
