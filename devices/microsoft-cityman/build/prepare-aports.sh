#!/bin/sh
# Prepares the Lumia 950 XL packages inside a pmaports clone.
#   prepare-aports.sh <pmaports-dir> <repo-dir>
# - linux-microsoft-cityman: Linux 7.3 with the patches and settings of kernel/.
# - libcamera-cityman: ours, which knows the two cameras, beside pmaports' own.
# - cityman-modemmanager: mobile data, see modemmanager/.
# - cityman-gst-v4l2: jumps in videos, see gst-v4l2/.
# - cityman-tools: two sound programs, see tools/.
# - device-microsoft-cityman and cheip-device-microsoft-cityman: copied.
# Safe to run twice: the image workflow calls it, then build.sh does again.
set -eu
PMA="$1"; REPO="$2"; DEV="$REPO/devices/microsoft-cityman"
K="$PMA/device/testing/linux-microsoft-cityman"

rm -rf "$K"; mkdir -p "$K"
cp "$DEV"/kernel/*.patch "$DEV"/kernel/config "$DEV"/kernel/*.config "$DEV"/kernel/cheip.dtsi "$DEV"/kernel/v4l2loopback/v4l2loopback* "$K/"
cp "$DEV"/kernel/v4l2loopback/Makefile "$K/v4l2loopback.mk"
PATCHES=$(cd "$DEV/kernel" && ls ./*.patch | sed 's|^\./||' | tr '\n' ' ')
sed "s|@PATCHES@|$PATCHES|" "$DEV/linux-microsoft-cityman/APKBUILD" > "$K/APKBUILD"

rm -rf "$PMA/device/testing/device-microsoft-cityman" "$PMA/cheip/cheip-device-microsoft-cityman"
rm -rf "$PMA/cheip/cityman-modemmanager" "$PMA/cheip/cityman-gst-v4l2" "$PMA/cheip/libcamera-cityman" "$PMA/cheip/cityman-tools"
mkdir -p "$PMA/cheip"
cp -r "$DEV/libcamera" "$PMA/cheip/libcamera-cityman"
cp -r "$DEV/device-microsoft-cityman" "$PMA/device/testing/"
cp -r "$DEV/modemmanager" "$PMA/cheip/cityman-modemmanager"
cp -r "$DEV/gst-v4l2" "$PMA/cheip/cityman-gst-v4l2"
cp -r "$DEV/tools" "$PMA/cheip/cityman-tools"
cp -r "$DEV/pkg" "$PMA/cheip/cheip-device-microsoft-cityman"
echo "prepared: $K"
