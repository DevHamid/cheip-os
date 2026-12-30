#!/bin/sh
# Builds the packages for the Xiaomi Redmi 9C NFC (M2006C3MNG,
# xiaomi-angelican): the mainline Linux 7.4 kernel, the postmarketOS device
# package and the Cheip OS device package.
#
# Usage: build.sh <pmaports-dir> <cheip-os-repo-dir> [image]
#
# The PowerVR firmware is not redistributable and is not in git. Point FW at
# the directory that holds rogue_22.87.104.18_v1.fw (or its powervr/
# subdirectory), or keep it in
# ~/CheipOS/angelican/mainline-kernel/firmware/powervr/.
set -eu

A=${1:?usage: build.sh <pmaports-dir> <cheip-os-repo-dir> [image]}
REPO=${2:-$(cd "$(dirname "$0")/../.." && pwd)}
PORT="$REPO/devices/xiaomi-angelican"
PATH="$HOME/.local/bin:$PATH"
export PATH

# The kernel source is pinned to one upstream commit. Its tarball is checked
# against this SHA-512 before anything is copied into pmaports.
_KERNEL_REPO="https://github.com/Linux-Mainline-on-MT6765/linux-mt6765"
_KERNEL_COMMIT="00bf501d5d6c2ba18a177b35226c5b0a870431f6"
_KERNEL_SHA512="8c9cdb25bd60416c211dc51ccf6cd8c5270abc5240c3f7266a3be15db35cf5cdd8c91ff9a6e77b8aa279f5586c3c9640227e434f2bf2ac07ebdaf741b9ec5ed3"
_KERNEL_TAR="linux-xiaomi-angelican-mainline-$_KERNEL_COMMIT.tar.gz"

_FW_NAME="rogue_22.87.104.18_v1.fw"
_FW_SHA512="f01a4708439c407cbf7704cc4a3f2bdd1ed95c576842e44d8b62d6606d8a4bd5eb57b52b044b6200a166e38b8c27ecd2b91f2f0f4fbdcc279d4f7e015d2ac13c"

CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/cheip-xiaomi-angelican"
mkdir -p "$CACHE"

_check_kernel_tar() {
	echo "$_KERNEL_SHA512  $1" | sha512sum -c -
}

# Download to a temporary file, check it, then move it into the cache. A
# partial file from an interrupted download never stays in the cache.
_download_kernel_tar() {
	rm -f "$CACHE/$_KERNEL_TAR.tmp"
	if command -v curl >/dev/null 2>&1; then
		curl -fsSL -o "$CACHE/$_KERNEL_TAR.tmp" \
			"$_KERNEL_REPO/archive/$_KERNEL_COMMIT.tar.gz"
	else
		wget -qO "$CACHE/$_KERNEL_TAR.tmp" \
			"$_KERNEL_REPO/archive/$_KERNEL_COMMIT.tar.gz"
	fi
	_check_kernel_tar "$CACHE/$_KERNEL_TAR.tmp"
	mv "$CACHE/$_KERNEL_TAR.tmp" "$CACHE/$_KERNEL_TAR"
}

if [ -f "$CACHE/$_KERNEL_TAR" ] && _check_kernel_tar "$CACHE/$_KERNEL_TAR"; then
	:
else
	echo "cached tarball missing or corrupt, downloading again" >&2
	rm -f "$CACHE/$_KERNEL_TAR"
	_download_kernel_tar
fi

[ -d "$A" ] || { echo "pmaports dir not found: $A" >&2; exit 1; }
[ -d "$PORT/mainline" ] || { echo "port files not found in $PORT/mainline" >&2; exit 1; }
[ -d "$PORT/device" ] || { echo "port files not found in $PORT/device" >&2; exit 1; }

# 1. Mainline kernel package (linux-xiaomi-angelican-mainline). The PowerVR
# firmware is embedded by CONFIG_EXTRA_FIRMWARE; pmaports cannot download it
# because it is not redistributable, so build.sh puts it next to the APKBUILD.
if [ -n "${FW:-}" ]; then
	if [ -f "$FW/$_FW_NAME" ]; then
		FW_FILE="$FW/$_FW_NAME"
	elif [ -f "$FW/powervr/$_FW_NAME" ]; then
		FW_FILE="$FW/powervr/$_FW_NAME"
	else
		echo "firmware not found in FW=$FW: expected $_FW_NAME or powervr/$_FW_NAME" >&2
		exit 1
	fi
else
	FW_FILE="$HOME/CheipOS/angelican/mainline-kernel/firmware/powervr/$_FW_NAME"
fi
if [ ! -f "$FW_FILE" ]; then
	echo "firmware not found: $FW_FILE (set FW to its directory)" >&2
	exit 1
fi
echo "$_FW_SHA512  $FW_FILE" | sha512sum -c - || {
	echo "wrong SHA-512 for $FW_FILE" >&2
	exit 1
}

ML="$A/device/testing/linux-xiaomi-angelican-mainline"
rm -rf "$ML"
mkdir -p "$ML"
cp "$PORT/mainline/APKBUILD" "$PORT/mainline/config-xiaomi-angelican-mainline.aarch64" \
	"$PORT/mainline/wrap-mtk-dtb.py" "$PORT"/mainline/000[0-6]-*.patch "$ML/"
cp "$FW_FILE" "$ML/$_FW_NAME"

# 2. postmarketOS device package (device-xiaomi-angelican)
rm -rf "$A/device/testing/device-xiaomi-angelican"
mkdir -p "$A/device/testing/device-xiaomi-angelican"
cp "$PORT/device/APKBUILD" "$PORT/device/deviceinfo" \
	"$PORT/device/kernel-cmdline.conf" "$A/device/testing/device-xiaomi-angelican/"

# 3. Cheip OS device package (cheip-device-xiaomi-angelican)
rm -rf "$A/cheip/cheip-device-xiaomi-angelican"
mkdir -p "$A/cheip"
cp -r "$PORT/pkg" "$A/cheip/cheip-device-xiaomi-angelican"

pmbootstrap checksum cheip-device-xiaomi-angelican \
	linux-xiaomi-angelican-mainline device-xiaomi-angelican

# 4. Cheip OS core packages into pmaports (sets ui=cheip)
( cd "$REPO" && sh scripts/pmaports-cheip.sh "$A" )

pmbootstrap config device xiaomi-angelican

# 5. Build the packages for aarch64. --force rebuilds existing APK files when
# an APKBUILD or a source file changed.
pmbootstrap -y build --force --arch aarch64 \
	linux-xiaomi-angelican-mainline \
	device-xiaomi-angelican \
	cheip-device-xiaomi-angelican

[ "${3:-}" = image ] || exit 0

: "${CHEIP_INSTALL_PASSWORD:?set CHEIP_INSTALL_PASSWORD to the user password for the image}"
pmbootstrap -y install --password "$CHEIP_INSTALL_PASSWORD" \
	--add cheip-device-xiaomi-angelican

OUT=$(mktemp -d)
pmbootstrap export "$OUT"
echo "Exported Cheip OS images for xiaomi-angelican to: $OUT"
ls -lh "$OUT"
