#!/bin/sh
# extract-from-miui.sh: LOCAL build-time helper to extract proprietary firmware
# from a MIUI vendor image (ext4 raw image from fastboot ROM or mtkclient backup)
# into a staging directory OUTSIDE the git repository.
#
# NEVER point OUT_DIR inside cheip-os/ or commit the extracted files.
# Pass OUT_DIR to build.sh via:
#   BEGONIA_BUILD_SUPPORT=1 BEGONIA_FW_DIR=/path/outside/git sh build.sh
#
# Usage: extract-from-miui.sh <vendor.img|vendor.bin> <OUT_DIR_OUTSIDE_GIT>
#
# Verified paths (A9 scan 2026-12-27 on EEA V12.5.7.0.RGGEUXM vendor.img):
#   All 11 firmware files are in /firmware/<name>; fingerprint TA in
#   /thh/ta/7778c03fc30c4dd0a319ea29643d4d4b.ta. found=12, missing=0.
#   Scanner: scripts/scan-vendor-firmware.py (read-only, sparse+ext4).
#
# NOTE on sparse images: the fastboot-ROM vendor.img is an Android *sparse*
# image (magic 3aff26ed). debugfs/simg2img need a raw ext4 image. Convert
# first, e.g.:  simg2img vendor.img vendor.raw.img
# or use a mtkclient partition dump (vendor.bin, already raw). This script
# expects a raw ext4 image; if given a sparse image it refuses to guess.
set -eu

VENDOR_IMG=${1:?usage: extract-from-miui.sh <vendor.img|vendor.bin> <OUT_DIR>}
OUT_DIR=${2:?usage: extract-from-miui.sh <vendor.img|vendor.bin> <OUT_DIR>}

if [ ! -f "$VENDOR_IMG" ]; then
	echo "extract-from-miui: image not found: $VENDOR_IMG" >&2
	exit 1
fi
if [ "$(head -c 4 "$VENDOR_IMG" | od -An -tx1 | tr -d ' \n')" = "3aff26ed" ]; then
	echo "extract-from-miui: '$VENDOR_IMG' is an Android sparse image." >&2
	echo "Convert it to raw ext4 first (simg2img vendor.img vendor.raw.img)" >&2
	echo "or use a mtkclient raw partition dump. Refusing to guess." >&2
	exit 1
fi
if ! command -v debugfs >/dev/null 2>&1; then
	echo "extract-from-miui: debugfs (e2fsprogs) is required" >&2
	exit 1
fi

case "$(readlink -f "$OUT_DIR")" in
	*/cheip-os/*)
		echo "extract-from-miui: REFUSING to write firmware inside cheip-os/ repo" >&2
		exit 1
		;;
esac

mkdir -p "$OUT_DIR/lib/firmware"

FW_FILES="
WMT_SOC.cfg
soc1_0_patch_mcu_2a_1_hdr.bin
soc1_0_ram_mcu_2a_1_hdr.bin
soc1_0_ram_wifi_2a_1_hdr.bin
soc1_0_ram_bt_2a_1_hdr.bin
WIFI_RAM_CODE_soc1_0_2a_1.bin
wifi.cfg
fm_cust.cfg
mt6631_fm_v1_patch.bin
mt6631_fm_v1_coeff.bin
tfa98xx.cnt
"

FOUND=0
MISSING=0

for name in $FW_FILES; do
	dst="$OUT_DIR/lib/firmware/$name"
	ok=0
	for dir in /firmware /etc/firmware /etc; do
		if debugfs -R "dump $dir/$name $dst" "$VENDOR_IMG" >/dev/null 2>&1 && [ -s "$dst" ]; then
			chmod 644 "$dst"
			echo "extracted $name from $dir/$name"
			ok=1
			FOUND=$((FOUND + 1))
			break
		fi
		rm -f "$dst"
	done
	if [ "$ok" -eq 0 ]; then
		echo "MISSING: $name" >&2
		MISSING=$((MISSING + 1))
	fi
done

echo "Done: found=$FOUND, missing=$MISSING (output: $OUT_DIR/lib/firmware)"
echo "For GNSS/vpud chroots, run sources/begonia-gps/make-root.sh and"
echo "sources/begonia-vcodec/make-vpud-root.sh separately from your backup."
