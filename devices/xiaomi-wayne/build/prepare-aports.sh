#!/bin/sh
# Builds the local package set for the Mi 6X inside a pmaports clone.
#   prepare-aports.sh <pmaports-dir> <repo-dir>
# - device-xiaomi-wayne: from this repo
# - linux-xiaomi-wayne: the pmOS sdm660 kernel package plus our patches
# Nothing here contains vendor files.
set -eu
PMA="$1"; REPO="$2"; DEV="$REPO/devices/xiaomi-wayne"
SRC="$PMA/device/testing/linux-postmarketos-qcom-sdm660"
DST="$PMA/device/testing/linux-xiaomi-wayne"

rm -rf "$DST"; cp -r "$SRC" "$DST"
mv "$DST/config-postmarketos-qcom-sdm660.aarch64" "$DST/config-xiaomi-wayne.aarch64"
cp "$DEV"/kernel/*.patch "$DST/"
# optional extra config lines for this device, one per line (CONFIG_X=y)
if [ -f "$DEV/kernel/config-additions" ]; then
	cat "$DEV/kernel/config-additions" >> "$DST/config-xiaomi-wayne.aarch64"
fi

A="$DST/APKBUILD"
sed -i 's|^_flavor=.*|_flavor="xiaomi-wayne"|' "$A"
sed -i '/pmb:kconfigcheck-community/d' "$A"
# source list: the config file and our patches
PATCHES=$(cd "$DST" && ls *.patch | sed 's/^/\t/')
python3 - "$A" "$PATCHES" <<'PY'
import re, sys
a, patches = sys.argv[1], sys.argv[2]
t = open(a).read()
t = re.sub(r'(config-\$_flavor\.aarch64\n)', lambda m: m.group(1) + patches + "\n", t, count=1)
t = re.sub(r'sha512sums="[^"]*"', 'sha512sums=""', t, flags=re.S)
open(a, "w").write(t)
PY
mkdir -p "$PMA/device/testing/device-xiaomi-wayne"
# -r: the package carries directories (ucm2/ for the codec routes), and a
# plain cp of a glob dies with "omitting directory" and fails the whole image
# build at the prepare step.
cp -r "$DEV"/pmaports/device-xiaomi-wayne/* "$PMA/device/testing/device-xiaomi-wayne/"

# --- mesa: MR 45483 (a512 CP_BLIT fix) ---------------------------------------
# Skia's glyph atlas is uploaded with glTexSubImage2D; a tiled texture upload
# on freedreno goes staging -> resource_copy_region -> fd5_blitter, and on the
# Adreno 512 the 2D blitter silently ignores CP_BLIT(BLIT_OP_COPY), so glyphs
# land as stale pixels. Mesa 26.3.x carries that bug; MR 45483 replaces the op
# with BLIT_OP_SCALE. The package is pkgrel 100 so it wins over Alpine's r0 of
# the same upstream version. See research/SKIA-GLYPH-ROOTCAUSE.md.
MESA="$DEV/pmaports/mesa"
[ -f "$MESA/APKBUILD" ] || { echo "mesa package missing: $MESA" >&2; exit 1; }
grep -q 'CP_BLIT_0_OP(BLIT_OP_SCALE)' "$MESA/mesa-mr45483.patch" \
	|| { echo "mesa-mr45483.patch does not carry the BLIT_OP_SCALE hunks" >&2; exit 1; }
rm -rf "$PMA/main/mesa"
cp -r "$MESA" "$PMA/main/mesa"

# --- modemmanager: wayne IPA non-mux data path -------------------------------
# Alpine's ModemManager (>= 1.24) forces QMAP multiplexing for a QMI data port
# whose kernel net driver is "ipa" (mm-bearer-qmi.c load_settings_from_bearer);
# wayne's rmnet_ipa0 from ipa2_lite has exactly that driver name, so MM
# connected with WDS_BIND_MUX_DATA_PORT and the SDM660 modem refused the muxed
# call with (cm,2001) no-service. The vendor 4.19 kernel install worked because
# its driver is named rmnet_ipa (-> generic RAW_IP, non-mux). The fork here
# (pkgrel 100, same Alpine source) drops the "ipa" special case.
# See pmaports/modemmanager/README.md.
MM="$DEV/pmaports/modemmanager"
if [ -f "$MM/APKBUILD" ]; then
	rm -rf "$PMA/main/modemmanager"
	cp -r "$MM" "$PMA/main/modemmanager"
fi

# --- libcamera: wayne imx486/imx376 camera sensor helpers --------------------
# pmaports temp/libcamera 99990.8.0-r1 has no CameraSensorHelper entry (and no
# CameraSensorProperties entry) for the two Sony sensors wayne uses, so
# IPASoftIsp logs "Failed to create camera sensor helper for imx486/imx376"
# and the AGC treats the analogue gain CODE as the gain value: a requested 2x
# gain is written as gain code 2 -> ~1.004x on these sensors, so the frame
# stays dark and noisy. The overlay adds the imx486 (512/(512-code), 0..480)
# and imx376 (1024/(1024-code), 0..960) gain models plus the static sensor
# properties; pkgrel 100 beats pmaports' r1 of the same pkgver.
# See pmaports/libcamera/README.md and research/camera-sensor-helper-2026-12-30.md.
LC="$DEV/pmaports/libcamera"
if [ -f "$LC/APKBUILD" ]; then
	grep -q 'REGISTER_CAMERA_SENSOR_HELPER("imx486"' "$LC/wayne-sensor-helper.patch" \
		|| { echo "wayne-sensor-helper.patch does not register imx486" >&2; exit 1; }
	grep -q 'REGISTER_CAMERA_SENSOR_HELPER("imx376"' "$LC/wayne-sensor-helper.patch" \
		|| { echo "wayne-sensor-helper.patch does not register imx376" >&2; exit 1; }
	rm -rf "$PMA/temp/libcamera"
	cp -r "$LC" "$PMA/temp/libcamera"
fi

# --- the initramfs: bounded stage-1 block probes and stage markers ----------
# wayne runs the stock postmarketos-initramfs. Two patches in ../initramfs add
# the wedge fix (a warm reboot could leave a block probe stuck in D state and
# hang stage 1 forever, see notes/2026-12-22-initramfs-wedge-analysis.md) and
# the stage markers that make the next wedge legible in ramoops.
#
# A patch that no longer applies means upstream moved. Fail the build HERE:
# publishing a boot image that silently lacks the fix is worse than a red run.
PMA_ABS="$(cd "$PMA" && pwd)"
I="$PMA_ABS/main/postmarketos-initramfs"
[ -f "$I/init_functions.sh" ] || { echo "postmarketos-initramfs not found in $PMA_ABS" >&2; exit 1; }
# git apply, from the aports root: GIT_CEILING_DIRECTORIES keeps it from
# walking up into the cheip-os checkout and skipping the paths as foreign.
apply() {
	( cd "$PMA_ABS" && GIT_CEILING_DIRECTORIES="$(dirname "$PMA_ABS")" git apply -p1 "$@" )
}
# The workflow calls this script twice in one job (once in the Cheip OS
# packages step and again via build.sh); a re-run or a reused pmaports cache
# has the same effect. Skip any patch that is already applied instead of
# failing with "no longer applies" on an already patched tree.
applied=0
for p in "$DEV"/initramfs/*.patch; do
	pabs="$(cd "$(dirname "$p")" && pwd)/$(basename "$p")"
	if apply --reverse --check "$pabs" 2>/dev/null; then
		echo "already applied: $pabs"
		continue
	fi
	apply --check "$pabs" || {
		echo "::error::$pabs no longer applies to $I: re-roll it against current pmaports" >&2
		exit 1
	}
	apply "$pabs"
	applied=1
done
grep -q 'timed_run()' "$I/init_functions.sh" || { echo "init_functions.sh patch did not land" >&2; exit 1; }
grep -q 'stage_mark "stage1: usb network up' "$I/init.sh" || { echo "init.sh patch did not land" >&2; exit 1; }
# pkgrel up: pmbootstrap skips a package whose pkgver-pkgrel it has already
# built, and the image would then carry the unpatched initramfs (the same
# silent-cache trap documented in build.sh). Bump once, not on every call.
if [ "$applied" -eq 1 ]; then
	r=$(sed -n 's/^pkgrel=//p' "$I/APKBUILD")
	sed -i "s/^pkgrel=.*/pkgrel=$((r + 100))/" "$I/APKBUILD"
fi
pmbootstrap checksum postmarketos-initramfs
# The patched code, exercised with a simulated block layer. Seconds, and it
# catches a broken or half-applied patch before the 40 minute image build.
# A failed sim is a hard error: silently shipping an unpatched initramfs is
# the exact silent-cache trap this script exists to prevent.
sh "$DEV/tools/initramfs-wedge-sim.sh" "$I/init_functions.sh" || {
	echo "ERROR: initramfs wedge-sim failed, not shipping this initramfs" >&2
	exit 1
}

echo "prepared: $DST"; grep -n -A8 '^source=' "$A"
