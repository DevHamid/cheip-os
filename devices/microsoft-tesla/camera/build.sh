#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the camera package for the Lumia 830. Needs a Linux computer.
#
#   KERNEL=linux-6.16.12  the kernel tree of Cheip OS (its patches 0001 to 0013 and config in place)
#   LOOP=v4l2loopback     v4l2loopback 0.15.4, https://github.com/v4l2loopback/v4l2loopback
#   ARMCC="..."           C compiler for the phone (ARMv7, NEON, static libc)
#   JPEG="..."            libjpeg-turbo for the phone, static (default: -ljpeg)
#   MK="..."              options for the kernel's make
#
# Result: package/ with install.sh, and package/qcom-msm8926-microsoft-tesla.dtb, the device
# tree with the camera in it, which then takes the usual way through scripts/dtb-lumia.py.
set -e
HERE=$(cd "$(dirname "$0")" && pwd); OUT=${OUT:-$HERE/package}
KERNEL=$(cd "${KERNEL:?}" && pwd); LOOP=$(cd "${LOOP:?}" && pwd)
ARMCC=${ARMCC:-arm-linux-gnueabihf-gcc -static}; JPEG=${JPEG:--ljpeg}; MK=${MK:-CROSS_COMPILE=arm-linux-gnueabihf-}; STRIP=${STRIP:-arm-linux-gnueabihf-strip}
MODS="drivers/media/mc/mc drivers/media/v4l2-core/videodev drivers/media/v4l2-core/v4l2-async drivers/media/v4l2-core/v4l2-fwnode drivers/media/v4l2-core/v4l2-cci
drivers/media/common/videobuf2/videobuf2-common drivers/media/common/videobuf2/videobuf2-memops drivers/media/common/videobuf2/videobuf2-dma-contig drivers/media/common/videobuf2/videobuf2-v4l2
drivers/media/platform/qcom/camss/qcom-camss drivers/media/i2c/imx214 drivers/media/i2c/lumia-front drivers/media/i2c/lumia-flash drivers/media/i2c/lumia-camhint drivers/i2c/busses/i2c-qcom-cci"

if ! [ -e "$KERNEL/drivers/media/i2c/lumia-front.c" ]; then
	for p in "$HERE"/../kernel/00*.patch; do echo "patch $(basename "$p")"; patch -s -p1 -d "$KERNEL" < "$p"; done
fi
if ! grep -q ondemand_sizes "$LOOP/v4l2loopback.c"; then patch -s -p1 -d "$LOOP" < "$HERE/v4l2loopback-ondemand.patch"; fi

cd "$KERNEL"
grep -q '^CONFIG_VIDEO_LUMIA830=m' .config || cat "$HERE/../kernel/config-additions" >> .config
make ARCH=arm $MK olddefconfig > /dev/null
for c in $(grep '=' "$HERE/../kernel/config-additions"); do grep -q "^$c\$" .config || { echo "the kernel config did not take $c"; exit 1; }; done
make ARCH=arm $MK -j"${JOBS:-4}" modules qcom/qcom-msm8926-microsoft-tesla.dtb
make ARCH=arm $MK M="$LOOP" modules

rm -rf "$OUT"; mkdir -p "$OUT/files"
for m in $MODS "$LOOP/v4l2loopback"; do cp "$m.ko" "$OUT/files/"; done
for f in "$OUT"/files/*.ko; do $STRIP --strip-debug --remove-section=.BTF --remove-section=.BTF.base "$f"; done
cp arch/arm/boot/dts/qcom/qcom-msm8926-microsoft-tesla.dtb "$OUT/"
cd "$HERE/service"
CF="-O2 -mcpu=cortex-a7 -mfpu=neon-vfpv4 -mfloat-abi=hard -Wall -Wextra"
$ARMCC $CF -o "$OUT/files/lumia-camd" camd.c full.c out.c $JPEG -lm -lpthread
$ARMCC $CF -DFRONT -o "$OUT/files/lumia-camd-front" camd.c out.c $JPEG -lm -lpthread
$STRIP "$OUT/files/lumia-camd" "$OUT/files/lumia-camd-front"
cp lumia-cam lumia-cam-early lumia-cam-import lens.py ois.py undo.sh ./*.initd "$OUT/files/"
cp install.sh "$OUT/"
(cd "$OUT/files" && sha256sum * > ../SUMS)
echo "built: $OUT"
