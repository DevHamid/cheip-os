#!/bin/sh
# Builds the packages for the Xiaomi Redmi 9C NFC (M2006C3MNG,
# xiaomi-angelican): the downstream kernel, the postmarketOS device package
# and the Cheip OS device package.
#
# Usage: build.sh <pmaports-dir> <cheip-os-repo-dir> [image]
set -eu

A=${1:?usage: build.sh <pmaports-dir> <cheip-os-repo-dir> [image]}
REPO=${2:-$(cd "$(dirname "$0")/../.." && pwd)}
PORT="$REPO/devices/xiaomi-angelican"
PATH="$HOME/.local/bin:$PATH"
export PATH

# The kernel source is pinned to one upstream commit. Its tarball is checked
# against this SHA-512 before anything is copied into pmaports.
_KERNEL_REPO="https://github.com/steftim/kernel_xiaomi_angelican"
_KERNEL_COMMIT="7b1c75eac39a268307812e9f3aec3fe32dd87af1"
_KERNEL_SHA512="ae1c4a05dcff18114b921e99267d4ac4af30fcdc414d0052acdbb1ed114bd72c94136a41b2c70906363bffebf7af04e27a39eadc19b7830bfaacd034a98a4a7f"
_KERNEL_TAR="kernel_xiaomi_angelican-$_KERNEL_COMMIT.tar.gz"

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
[ -d "$PORT/kernel" ] || { echo "port files not found in $PORT/kernel" >&2; exit 1; }
[ -d "$PORT/device" ] || { echo "port files not found in $PORT/device" >&2; exit 1; }

# 1. Downstream kernel package (linux-xiaomi-angelican)
rm -rf "$A/device/testing/linux-xiaomi-angelican"
mkdir -p "$A/device/testing/linux-xiaomi-angelican"
cp "$PORT/kernel/APKBUILD" "$PORT/kernel/config-xiaomi-angelican.aarch64" \
	"$PORT"/kernel/000*.patch "$A/device/testing/linux-xiaomi-angelican/"

# 2. postmarketOS device package (device-xiaomi-angelican)
rm -rf "$A/device/testing/device-xiaomi-angelican"
mkdir -p "$A/device/testing/device-xiaomi-angelican"
cp "$PORT/device/APKBUILD" "$PORT/device/deviceinfo" \
	"$PORT/device/kernel-cmdline.conf" "$A/device/testing/device-xiaomi-angelican/"

# 3. Cheip OS device package (cheip-device-xiaomi-angelican)
rm -rf "$A/cheip/cheip-device-xiaomi-angelican"
mkdir -p "$A/cheip"
cp -r "$PORT/pkg" "$A/cheip/cheip-device-xiaomi-angelican"

pmbootstrap checksum cheip-device-xiaomi-angelican linux-xiaomi-angelican device-xiaomi-angelican

# 4. Cheip OS core packages into pmaports (sets ui=cheip)
( cd "$REPO" && sh scripts/pmaports-cheip.sh "$A" )

pmbootstrap config device xiaomi-angelican

# 5. Build the packages for aarch64. --force rebuilds existing APK files when
# an APKBUILD or a source file changed.
pmbootstrap -y build --force --arch aarch64 \
	linux-xiaomi-angelican \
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
