#!/bin/sh
# begonia-import-firmware.sh: read-only first-boot extractor of proprietary
# MediaTek firmware from the phone's untouched MIUI 'vendor' partition.
#
# Why this exists:
#   Public CI images (GitHub Actions "Port images") MUST NOT ship proprietary
#   firmware blobs. Installing Cheip OS only writes boot, userdata and vbmeta,
#   so MIUI's vendor partition stays on the phone. This script reads it with
#   debugfs (read-only) and copies the needed firmware files to /lib/firmware.
#
# Verified paths (A9 scan, 2026-12-27, read-only scan of the EEA
# V12.5.7.0.RGGEUXM vendor.img with scripts/scan-vendor-firmware.py):
#   found=12, missing=0. All 11 Wi-Fi/BT/WMT/FM/speaker files live directly
#   in /firmware/<name>; the fingerprint TA lives in /thh/ta/<name>.
#   /firmware/WMT_SOC.cfg (166), /firmware/soc1_0_patch_mcu_2a_1_hdr.bin (22366),
#   /firmware/soc1_0_ram_mcu_2a_1_hdr.bin (122904),
#   /firmware/soc1_0_ram_wifi_2a_1_hdr.bin (197756),
#   /firmware/soc1_0_ram_bt_2a_1_hdr.bin (571025),
#   /firmware/WIFI_RAM_CODE_soc1_0_2a_1.bin (631016), /firmware/wifi.cfg (244),
#   /firmware/fm_cust.cfg (304), /firmware/mt6631_fm_v1_patch.bin (1028),
#   /firmware/mt6631_fm_v1_coeff.bin (1092), /firmware/tfa98xx.cnt (646),
#   /thh/ta/7778c03fc30c4dd0a319ea29643d4d4b.ta (1582965)
#   The fingerprint TA is NOT imported here: begonia-fp reads it itself.
#   tfa98xx.cnt is the only container the amplifier driver loads: fw_name,
#   default "tfa98xx.cnt" (Xiaomi GPL tree begonia-r-oss,
#   sound/soc/codecs/tfa98xx/src/tfa98xx.c:86 and :2266). /firmware/mono.cnt
#   is NOT needed: that source tree never names it, and /vendor has the name
#   only as its own directory entry.
# Note: the fastboot-ROM vendor.img is an Android *sparse* image; debugfs
# needs the raw ext4 image. On the phone this script reads the real
# partition (already raw ext4), so no conversion is needed there. For
# local extraction from a sparse vendor.img use extract-from-miui.sh
# (which handles sparse via simg2img/manual conversion or scan-vendor-firmware.py).
#
# Usage: begonia-import-firmware.sh [--force] [DEST_ROOT]
set -eu

FORCE=0
[ "${1:-}" = "--force" ] && { FORCE=1; shift; }
DEST=${1:-}
OUT="$DEST/lib/firmware"
PART_LABEL="vendor"
PART=$(readlink -f "/dev/disk/by-partlabel/$PART_LABEL" 2>/dev/null || true)

if [ -z "$PART" ] || [ ! -b "$PART" ]; then
	echo "begonia-import-firmware: partition '$PART_LABEL' not found" >&2
	exit 1
fi
if ! command -v debugfs >/dev/null 2>&1; then
	echo "begonia-import-firmware: debugfs (e2fsprogs-extra) not installed" >&2
	exit 1
fi

mkdir -p "$OUT"

# Verified on EEA V12.5.7.0.RGGEUXM (A9): all firmware files are in /firmware/.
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

dump_one() {
	local name="$1"
	local dst="$OUT/$name"
	if [ "$FORCE" -eq 0 ] && [ -s "$dst" ]; then
		FOUND=$((FOUND + 1))
		return 0
	fi
	# Primary verified path: /firmware/<name>. Fallbacks kept for other
	# MIUI builds (CN/global) where the layout may differ.
	for dir in /firmware /etc/firmware /etc; do
		if debugfs -R "dump $dir/$name $dst" "$PART" >/dev/null 2>&1 && [ -s "$dst" ]; then
			chmod 644 "$dst"
			echo "begonia-import-firmware: copied $name from vendor:$dir/$name"
			FOUND=$((FOUND + 1))
			return 0
		fi
		rm -f "$dst"
	done
	echo "begonia-import-firmware: MISSING $name in vendor" >&2
	MISSING=$((MISSING + 1))
	return 0
}

for f in $FW_FILES; do
	dump_one "$f"
done

echo "begonia-import-firmware: done (found=$FOUND, missing=$MISSING)"
[ "$MISSING" -eq 0 ]
