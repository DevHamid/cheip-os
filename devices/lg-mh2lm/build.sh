#!/bin/sh
# Build postmarketOS for the LG G8X ThinQ (lg-mh2lm, SM8150) with this
# folder's device tree patch and device package.
#
# Inputs:
#   CHEIP_OUT       directory to write artifacts into. Defaults to
#                   <repo root>/out/lg-mh2lm/ when unset.
#   PMOS_PASSWORD   password for the user "user" in the image (required).
#   PMB             pmbootstrap command. Defaults to pmbootstrap.
#
# Expects pmbootstrap already set up for the device (pmbootstrap init,
# device lg-mh2lm) and GNU sed.
#
# Output:
#   $CHEIP_OUT/boot.img       kernel + device tree + initramfs, for
#                             fastboot boot
#   $CHEIP_OUT/lg-mh2lm.img   rootfs, for fastboot -S 256M flash OP_a
#
# Notes:
#   - The device tree patch goes into linux-postmarketos-qcom-sm8150 after
#     the package's own patches, as 0004.
#   - Install steps: README.md and install.json.
set -eu

: "${PMOS_PASSWORD:?set PMOS_PASSWORD}"
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
OUT=${CHEIP_OUT:-$ROOT/out/lg-mh2lm}
PMB=${PMB:-pmbootstrap}

APORTS=$($PMB config aports)
K="$APORTS/device/testing/linux-postmarketos-qcom-sm8150"
P=0004-arm64-dts-qcom-add-LG-G8X-mh2lm.patch

rm -rf "$APORTS/device/testing/device-lg-mh2lm"
cp -r "$HERE/device-lg-mh2lm" "$APORTS/device/testing/"
cp "$HERE/kernel/0001-arm64-dts-qcom-add-LG-G8X-mh2lm.patch" "$K/$P"
# List the patch once in source=, before the closing quote
grep -q "$P" "$K/APKBUILD" ||
	sed -i "/^source=\"/,/^\"/ s|^\"\$|\t$P\n\"|" "$K/APKBUILD"

$PMB checksum linux-postmarketos-qcom-sm8150 device-lg-mh2lm
$PMB -y install --password "$PMOS_PASSWORD"

mkdir -p "$OUT"
EXP=$(mktemp -d)
$PMB export "$EXP"
cp -L "$EXP/boot.img" "$EXP/lg-mh2lm.img" "$OUT/"
rm -rf "$EXP"
ls -l "$OUT"
