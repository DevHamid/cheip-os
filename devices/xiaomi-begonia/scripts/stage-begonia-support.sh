#!/bin/sh
# Wrapper that stages begonia-support from devices/xiaomi-begonia/sources/
# WITHOUT modifying the upstream darkonline sources/begonia-config/deploy.sh.
#
# Differences from upstream deploy.sh:
#   - Uses <device>/sources/ instead of $HOME/src.
#   - Finds modem sources in sources/begonia-modem/ (no tools/ subdir in clone).
#   - Strips Plasma Mobile / greetd / nopasswd sudo files for Cheip OS.
#   - Never copies private NVRAM or phone data.
#   - Leaves firmware/ empty unless --fw-dir DIR is explicitly provided
#     (proprietary blobs are NOT in git).
#
# Static cross-compilers needed when building C helpers:
#   - aarch64-linux-gnu-gcc  (wmt_tool, bt_bridge, fm_tool, md_fsd, md_rpcd,
#                             ccci_mdinit, at_chat, vpuctl)
#   - arm-linux-gnueabihf-gcc (fpcd, built with -marm -static
#                              -Wl,-Ttext-segment=0x40000000)
#
# Usage: stage-begonia-support.sh <OUT_DIR> [--fw-dir <LOCAL_FW_DIR>] [--skip-helpers]
set -eu

OUT=${1:?usage: stage-begonia-support.sh <OUT_DIR> [--fw-dir <DIR>] [--skip-helpers]}
shift
FW_DIR=""
SKIP_HELPERS=0
while [ $# -gt 0 ]; do
	case "$1" in
		--fw-dir) FW_DIR=${2:?missing dir}; shift 2 ;;
		--skip-helpers) SKIP_HELPERS=1; shift ;;
		*) echo "unknown arg: $1" >&2; exit 1 ;;
	esac
done

SCRIPT_DIR=$(dirname "$(readlink -f "$0")")
DEV_DIR=$(dirname "$SCRIPT_DIR")
S="$DEV_DIR/sources"
HERE="$S/begonia-config"

rm -rf "$OUT"
R="$OUT/rootfs"
F="$OUT/firmware"
mkdir -p "$R" "$F"

put() {
	install -D -m "$1" "$2" "$R$3/${4:-$(basename "$2")}"
}

build_aarch64() {
	local src="$1" dst="$2"
	shift 2
	if [ "$SKIP_HELPERS" -eq 1 ]; then
		echo "stage: skipping helper $(basename "$dst")"
		return 0
	fi
	if ! command -v aarch64-linux-gnu-gcc >/dev/null 2>&1; then
		echo "stage: error: aarch64-linux-gnu-gcc not found (needed for $src)" >&2
		exit 1
	fi
	mkdir -p "$(dirname "$dst")"
	# Extra sources (bt_bridge pulls in sco_bridge.c and cvsd.c) and the
	# upstream deploy.sh flags: SCO audio needs libm, the HCI mutex pthread.
	aarch64-linux-gnu-gcc -static -O2 -Wall -pthread -o "$dst" "$src" "$@" -lm
}

cp -a "$HERE/rootfs/." "$R/"

# Remove files that belong only to Plasma Mobile / greetd / developer phone
rm -f "$R/etc/sudoers.d/90-user-nopasswd" \
      "$R/etc/default_user" \
      "$R/etc/greetd/begonia.toml" \
      "$R/etc/systemd/system/display-manager.service" \
      "$R/etc/xdg/powerdevilrc"
# user@ drop-in only grants CAP_WAKE_ALARM to powerdevil/KClock (Plasma):
# without Plasma it would give wake-alarm capability to the whole user manager.
rm -rf "$R/etc/systemd/system/user@.service.d"
# Plasma leftovers that must not ship on Cheip OS: Waydroid MPRIS bridge
# (Cheip handles Waydroid via its own portal/helper), Plasma quicksettings
# apps (Compass/Level/Torch/UsbMode QML+desktop+icons), dev crashlog helper.
rm -f "$R/etc/systemd/user/begonia-waydroid-mpris.service" \
      "$R/usr/lib/begonia-waydroid/waydroid-mpris.py" \
      "$R/usr/local/sbin/crashlog-verbose.sh"
rm -rf "$R/usr/share/begonia-compass" "$R/usr/share/begonia-level" "$R/usr/share/begonia-torch"
rm -f "$R/usr/share/applications/org.begonia.Compass.desktop" \
      "$R/usr/share/applications/org.begonia.Level.desktop" \
      "$R/usr/share/applications/org.begonia.Torch.desktop" \
      "$R/usr/share/applications/org.begonia.UsbMode.desktop" \
      "$R/usr/share/icons/hicolor/scalable/apps/org.begonia.Compass.svg" \
      "$R/usr/bin/begonia-torch" "$R/usr/bin/begonia-usb-mode" \
      "$R/usr/bin/begonia-autobrightness"
rm -rf "$R/etc/systemd/system/greetd.service.d" \
       "$R/etc/systemd/user/plasma-powerdevil.service.d" \
       "$R/usr/local/share/plasma"
find "$R" -name __pycache__ -prune -exec rm -rf {} +

# Wi-Fi / Bluetooth / FM (MediaTek CONNSYS)
W="$S/begonia-wifi"
put 755 "$W/dist/begonia-wifi.sh" /usr/lib/begonia-wifi
put 755 "$W/dist/begonia-regdom.sh" /usr/lib/begonia-wifi
put 755 "$W/dist/50-begonia-wifi-powersave" /etc/NetworkManager/dispatcher.d
put 755 "$W/dist/52-begonia-wifi-prefer" /etc/NetworkManager/dispatcher.d
put 755 "$W/dist/fm-radio" /usr/bin
put 755 "$W/fmapp/begonia-fm-radio" /usr/bin
put 644 "$W/fmapp/org.begonia.FmRadio.desktop" /usr/share/applications
put 644 "$W/fmapp/org.begonia.FmRadio.svg" /usr/share/icons/hicolor/scalable/apps
put 644 "$W/dist/70-begonia-fm.rules" /etc/udev/rules.d
for u in begonia-wmt begonia-wifi begonia-bt begonia-regdom; do
	put 644 "$W/dist/$u.service" /etc/systemd/system
done
put 644 "$W/dist/begonia-regdom.timer" /etc/systemd/system
build_aarch64 "$W/tools/wmt_tool.c" "$R/usr/lib/begonia-wifi/wmt_tool"
# bt_bridge now carries the SCO/BTCVSD bridge: link sco_bridge.c and cvsd.c
build_aarch64 "$W/tools/bt_bridge.c" "$R/usr/lib/begonia-wifi/bt_bridge" \
	"$W/tools/sco_bridge.c" "$W/tools/cvsd.c"
build_aarch64 "$W/tools/fm_tool.c" "$R/usr/lib/begonia-wifi/fm_tool"

# Modem (CCCI) - note: in this clone, sources are in begonia-modem/, not begonia-modem/tools/
M="$S/begonia-modem"
put 755 "$M/dist/begonia-modem.sh" /usr/lib/begonia-modem
for b in md_fsd md_rpcd ccci_mdinit at_chat; do
	build_aarch64 "$M/$b.c" "$R/usr/lib/begonia-modem/$b"
done
for u in begonia-modem-load begonia-modem-fsd begonia-modem-rpcd begonia-modem; do
	put 644 "$M/dist/$u.service" /etc/systemd/system
done
put 644 "$M/dist/ModemManager.service.d/50-begonia-modem.conf" /etc/systemd/system/ModemManager.service.d

# GNSS (scripts only; chroot template belongs in firmware/)
G="$S/begonia-gps"
put 755 "$G/dist/begonia-mnld.sh" /usr/lib/begonia-gps
put 755 "$G/logdw.py" /usr/lib/begonia-gps
put 755 "$G/begonia-gnssd.py" /usr/lib/begonia-gps
for u in begonia-mnld.service begonia-gnss.service; do
	put 644 "$G/dist/$u" /etc/systemd/system
done
put 644 "$G/dist/90-begonia-gnss.conf" /etc/geoclue/conf.d

# Video decoder (service only; vpud chroot belongs in firmware/)
V="$S/begonia-vcodec"
put 755 "$V/dist/begonia-vpud.sh" /usr/lib/begonia-vpud
put 644 "$V/dist/begonia-vpud.service" /etc/systemd/system

# Fingerprint (FPC1511) - optional ARM32 static helper
P="$S/begonia-fp"
put 755 "$P/dist/begonia-fpcd.sh" /usr/lib/begonia-fp
put 644 "$P/dist/begonia-fpcd.service" /etc/systemd/system
put 644 "$P/dist/begonia-fp.conf" /etc/modprobe.d
put 644 "$P/dist/fprintd-begonia-fpc.conf" /etc/systemd/system/fprintd.service.d begonia-fpc.conf
if [ "$SKIP_HELPERS" -eq 0 ] && command -v arm-linux-gnueabihf-gcc >/dev/null 2>&1; then
	mkdir -p "$R/usr/lib/begonia-fp"
	arm-linux-gnueabihf-gcc -O2 -marm -static -Wall -Wno-unused-result \
		-Wno-unused-function -Wno-unused-variable -Wl,-Ttext-segment=0x40000000 \
		-o "$R/usr/lib/begonia-fp/fpcd" "$P/fpcd.c"
elif [ "$SKIP_HELPERS" -eq 0 ]; then
	echo "stage: warning: arm-linux-gnueabihf-gcc not found, skipping fpcd" >&2
fi

# VPU udev rule + vpuctl (needs mt6785_vpu_uapi.h from the kernel extmod
# tarball: <top>/vpu/mt6785_vpu_uapi.h). The tarball lives in
# pmaports/linux-postmarketos-mediatek-mt6785/ next to the kernel APKBUILD
# (older checkouts kept a copy at the device root). Look in both places,
# extract with --strip-components=1 so the header lands at
# $VPUINC/vpu/mt6785_vpu_uapi.h, and only warn if it is truly absent:
# a normal build with the tarball present compiles vpuctl silently.
put 644 "$S/begonia-vpu/driver/dist/90-begonia-vpu.rules" /etc/udev/rules.d
if [ "$SKIP_HELPERS" -eq 0 ] && command -v aarch64-linux-gnu-gcc >/dev/null 2>&1; then
	EXTMOD=$(ls "$DEV_DIR"/pmaports/linux-postmarketos-mediatek-mt6785/begonia-extmod-*.tar.xz 2>/dev/null | head -n 1)
	if [ -z "$EXTMOD" ]; then
		EXTMOD=$(ls "$DEV_DIR"/begonia-extmod-*.tar.xz 2>/dev/null | head -n 1)
	fi
	VPUINC=$(mktemp -d)
	VPU_HDR=""
	if [ -n "$EXTMOD" ]; then
		tar -xJf "$EXTMOD" -C "$VPUINC" --wildcards --strip-components=1 '*/vpu/mt6785_vpu_uapi.h' 2>/dev/null || true
		if [ -f "$VPUINC/vpu/mt6785_vpu_uapi.h" ]; then
			VPU_HDR="$VPUINC/vpu/mt6785_vpu_uapi.h"
		else
			# Fallback: extract without stripping and locate the header.
			tar -xJf "$EXTMOD" -C "$VPUINC" --wildcards '*/vpu/mt6785_vpu_uapi.h' 2>/dev/null || true
			VPU_HDR=$(find "$VPUINC" -name mt6785_vpu_uapi.h -print -quit 2>/dev/null)
		fi
	fi
	if [ -n "$VPU_HDR" ] && [ -f "$VPU_HDR" ]; then
		mkdir -p "$R/usr/bin"
		aarch64-linux-gnu-gcc -static -O2 -Wall -I"$(dirname "$VPU_HDR")" -o "$R/usr/bin/vpuctl" "$S/begonia-vpu/driver/vpuctl.c"
	else
		echo "stage: warning: mt6785_vpu_uapi.h not found in extmod tarball (looked in pmaports/linux-postmarketos-mediatek-mt6785/ and device root), skipping vpuctl" >&2
	fi
	rm -rf "$VPUINC"
fi

# Audio UCM (open config only; tfa98xx.cnt is proprietary firmware)
A="$S/begonia-audio"
for f in "$A"/ucm2/MediaTek/mt6785/*; do
	put 644 "$f" /usr/share/alsa/ucm2/MediaTek/mt6785
done
mkdir -p "$R/usr/share/alsa/ucm2/conf.d/mt6785_mt6359"
for l in mt6785-mt6359.conf mt6785_mt6359.conf; do
	ln -sfn ../../MediaTek/mt6785/mt6785-mt6359.conf "$R/usr/share/alsa/ucm2/conf.d/mt6785_mt6359/$l"
done

# NFC / IR tools (non-Plasma)
put 755 "$HERE/tools/nfc-poll" /usr/bin
put 644 "$HERE/irapp/70-begonia-ir.rules" /etc/udev/rules.d
for f in "$HERE"/irapp/remotes/*.toml; do
	put 644 "$f" /usr/share/begonia-ir-remote/remotes
done

# Units list (Plasma-free)
# Deferred on purpose (first milestone): gnss/vpud/fpcd units are staged as
# files but NOT enabled by the post-install loop, because their 32-bit
# chroots (mnld/vpud) and the fpcd helper are built locally out of git.
# Enabling them without chroots would leave failed units on first boot.
echo "begonia-wmt.service begonia-wifi.service begonia-bt.service begonia-modem.service pstore-keep.service begonia-autosleep.service begonia-regdom.timer begonia-ap-pmf.path begonia-import.service begonia-grow-root.service begonia-apn.timer" > "$OUT/units"

# Proprietary firmware: ONLY copied if a local directory outside git is supplied
if [ -n "$FW_DIR" ]; then
	[ -d "$FW_DIR" ] || { echo "stage: fw dir not found: $FW_DIR" >&2; exit 1; }
	cp -a "$FW_DIR/." "$F/"
	echo "stage: copied local firmware from $FW_DIR (DO NOT commit)"
else
	echo "stage: firmware/ left empty (blob-free CI build)"
fi

echo "stage: done in $OUT"
