#!/bin/sh
# Builds the packages for the Xiaomi Redmi 9C NFC (M2006C3MNG,
# xiaomi-angelican): the mainline Linux 7.4 kernel, the postmarketOS device
# package and the Cheip OS device package.
#
# Usage: build.sh <pmaports-dir> <cheip-os-repo-dir> [image]
#
# The image step also needs:
#   CHEIP_INSTALL_PASSWORD  password for the cheip user in the image
#   STOCK_BOOT              boot.img from the official MIUI fastboot ROM
#                           (V12.0.14.0.QCSEUXM, angelican_eea); its AVB
#                           tail is copied into the Cheip OS boot image.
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
_TFW_SRC="chipone-tddi-truly.bin"
_TFW_NAME="chipone_firmware.bin"
_TFW_SHA512="9932caa19defb288b1d19d3bc03d9b2d3bc0b8e185f1abe59d4a369ebb7ea12c8a95f39de01fdcdf4d517505f2f7c7fc63dcdea8b6ca970c5f4e0d23e7cc7df1"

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

# CONNSYS init and wifi-fwdl embed five MT6765 firmware blobs with .incbin
# (CONFIG_CONSYS_INIT_MT6765=y). They are not redistributable and not in git
# either; they sit in the firmware/ directory next to powervr/.
if [ "$(basename "$(dirname "$FW_FILE")")" = "powervr" ]; then
	CNS_DIR="$(dirname "$(dirname "$FW_FILE")")"
else
	CNS_DIR="$(dirname "$FW_FILE")"
fi

_copy_cns() {
	# $1 = blob name, $2 = SHA-512. Copied next to the APKBUILD, where
	# prepare() looks for it and moves it to firmware/ or firmware/wifi/.
	_b="$1"; _s="$2"
	if [ ! -f "$CNS_DIR/$_b" ]; then
		echo "firmware blob not found: $CNS_DIR/$_b" >&2
		exit 1
	fi
	echo "$_s  $CNS_DIR/$_b" | sha512sum -c - || {
		echo "wrong SHA-512 for $CNS_DIR/$_b" >&2
		exit 1
	}
	mkdir -p "$ML"
	cp "$CNS_DIR/$_b" "$ML/$_b"
}

ML="$A/device/testing/linux-xiaomi-angelican-mainline"
rm -rf "$ML"
mkdir -p "$ML"
cp "$PORT/mainline/APKBUILD" "$PORT/mainline/config-xiaomi-angelican-mainline.aarch64" \
	"$PORT/mainline/wrap-mtk-dtb.py" "$PORT"/mainline/[0-9][0-9][0-9][0-9]-*.patch "$ML/"
cp "$FW_FILE" "$ML/$_FW_NAME"

# CONNSYS / wifi-fwdl blobs (layout expected by the .incbin lines).
_copy_cns soc1_0_ram_bt_1_1_hdr.bin 00a58a28cd83c77f0b54290c7f4aa4eb2569cf87c77805083a05909ea78e8e974cc2aa422a765b121d5721d6021ec69c6da5b7b4aeeaafcc1f6a19e14d5d84da
_copy_cns soc1_0_ram_wifi_1_1_hdr.bin ff05c50e10b44d83085e1ed3b2cd48d941b821fa7a2ebf6827b63e02e1204e330bf02d18792bcea522778018987076b8a2f1badf73acea29b61bdd4bda088c6e
_copy_cns soc1_0_ram_mcu_1_1_hdr.bin 374fd2fd65c81748a004b0e90c3310035f64ad092a01715eb8e054f58cc9eba7d64052698b857f25b9a80426b57cda797a27995010a62b292ebc1cf75d1245ed
_copy_cns soc1_0_patch_mcu_1_1_hdr.bin 85ddeb22ed43d77ea5dcd574a0e9db12a9fd43aace40de3196f4b435b3673f6261f8704400c1bca063e16de9668bc2970620d1dd5ebdf311248a06cf77936783
_copy_cns WIFI_RAM_CODE_soc1_0_1_1.bin 83f8738f5166cf30778772efaa9c74d3f8df07d6bce98ed4f2244b98be23444878cf171c7805a8c8841390158a426f666b1269855c07ada1e32b4d7f2113e15e

# Touch firmware: stock chipone-tddi-truly.bin, copied as
# chipone_firmware.bin so CONFIG_EXTRA_FIRMWARE embeds it and the
# initramfs probe loads it without the root filesystem.
if [ -f "$CNS_DIR/$_TFW_SRC" ]; then
	TFW_FILE="$CNS_DIR/$_TFW_SRC"
elif [ -f "$HOME/CheipOS/angelican/firmware-stock/$_TFW_SRC" ]; then
	TFW_FILE="$HOME/CheipOS/angelican/firmware-stock/$_TFW_SRC"
else
	echo "firmware not found: $_TFW_SRC (expected in $CNS_DIR or ~/CheipOS/angelican/firmware-stock)" >&2
	exit 1
fi
echo "$_TFW_SHA512  $TFW_FILE" | sha512sum -c - || {
	echo "wrong SHA-512 for $TFW_FILE" >&2
	exit 1
}
cp "$TFW_FILE" "$ML/$_TFW_NAME"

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

# 6. Boot image for this LK. The raw pmbootstrap boot.img has no AVB tail
# and the phone loops at the Redmi logo. Copy vbmeta, the AVB footer and
# the os_version field from the stock boot image and pad to the 64 MiB
# boot partition. Same layout as the test image in PROGRESS.md (v35).
if [ -n "${STOCK_BOOT:-}" ] && [ -f "$STOCK_BOOT" ]; then
	python3 - "$OUT/boot.img" "$STOCK_BOOT" "$OUT/boot-cheip.img" <<'PYEOF'
import struct, sys

raw, stock, out_path = sys.argv[1:4]
data = bytearray(open(raw, "rb").read())
assert data[:8] == b"ANDROID!", "raw boot.img is not an Android boot image"
avb = open(stock, "rb").read()
size = len(avb)

# os_version / security patch level from the stock header.
data[44:48] = avb[44:48]

# Header cmdline field (Android boot image v2 header, offsets 64..576).
cmd = bytes(data[64:576]).split(b"\0")[0].decode()
flag = "watchdog.handle_boot_enabled=1"
if flag not in cmd.split():
	cmd = (cmd + " " + flag).strip()
data[64:576] = cmd.encode()[:511].ljust(512, b"\0")

foot = avb[-64:]
assert foot[:4] == b"AVBf", "stock boot image has no AVB footer"
v_off, v_sz = struct.unpack(">QQ", foot[20:36])
vb = avb[v_off:v_off + v_sz]
assert vb[:4] == b"AVB0", "vbmeta unreadable in the stock boot image"

out = bytearray(data)
orig_sz = len(out)
out += b"\0" * ((-len(out)) % 4096)
new_v_off = len(out)
out += vb
if len(out) < size:
	out += b"\0" * (size - len(out))
assert len(out) == size
foot = bytearray(foot)
struct.pack_into(">Q", foot, 12, orig_sz)
struct.pack_into(">Q", foot, 20, new_v_off)
out[-64:] = foot
open(out_path, "wb").write(out)
print(f"{out_path}: {len(out)} B, image {orig_sz} B, vbmeta @{new_v_off:#x} ({len(vb)} B)")
PYEOF
	echo "Cheip OS boot image: $OUT/boot-cheip.img (flash to boot)"
else
	echo "STOCK_BOOT is not set or not found: $OUT/boot.img is the raw pmbootstrap image and does not boot on this LK." >&2
	echo "Set STOCK_BOOT to the boot.img from the MIUI fastboot ROM and rerun the image step." >&2
fi
