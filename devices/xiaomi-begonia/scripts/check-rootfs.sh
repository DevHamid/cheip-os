#!/bin/sh
# check-rootfs.sh - smoke test for a built xiaomi-begonia rootfs (no phone needed).
#
# Usage: sh scripts/check-rootfs.sh [--strict-firmware] <rootfs-dir>
#
# Reads <rootfs-dir>/lib/apk/db/installed and checks what the port needs on
# first boot: begonia-support (UCM2, units, helpers), PipeWire/ALSA tools,
# kernel modules and modalias entries, touch firmware, the libcamera GStreamer
# plugin and cheip units and symlinks.
#
# Proprietary amplifier firmware (/lib/firmware/tfa98xx.cnt, the only container
# the driver loads) is a WARN by default: blob-free CI images do not ship it
# and begonia-import-firmware.service copies it from the phone vendor partition
# on first boot. Pass --strict-firmware (local image built with BEGONIA_FW_DIR)
# to turn that WARN into a FAIL.
#
# Exit status: 0 if there is no FAIL, 1 if any check failed, 2 on usage error.
# Only reads the rootfs; no root, no phone and no pmbootstrap needed.

set -u

usage() {
	cat <<'EOF'
Usage: sh scripts/check-rootfs.sh [--strict-firmware] <rootfs-dir>

  <rootfs-dir>       extracted pmOS rootfs, for example
                     ~/.local/var/pmbootstrap/chroot_rootfs_xiaomi-begonia
                     or a rootfs directory produced by pmbootstrap install --split
  --strict-firmware  fail instead of warn when tfa98xx.cnt is absent

Prints PASS / FAIL / WARN per check and a summary. Exit 0 only without FAIL.
EOF
}

STRICT_FW=0
ROOT=""
for arg in "$@"; do
	case "$arg" in
		--strict-firmware) STRICT_FW=1 ;;
		-h|--help) usage; exit 0 ;;
		-*) echo "check-rootfs: unknown option: $arg" >&2; usage >&2; exit 2 ;;
		*)
			if [ -n "$ROOT" ]; then
				echo "check-rootfs: only one rootfs directory is accepted" >&2
				exit 2
			fi
			ROOT=$arg
			;;
	esac
done

if [ -z "$ROOT" ]; then
	usage >&2
	exit 2
fi
if [ ! -d "$ROOT" ]; then
	echo "check-rootfs: rootfs directory not found: $ROOT" >&2
	exit 2
fi
ROOT=$(cd "$ROOT" && pwd)
APK_DB="$ROOT/lib/apk/db/installed"
if [ ! -f "$APK_DB" ]; then
	echo "check-rootfs: no apk database at $APK_DB (not a pmOS rootfs?)" >&2
	exit 2
fi

PASS=0
FAIL=0
WARN=0

ok() { PASS=$((PASS + 1)); printf 'PASS  %s\n' "$*"; }
bad() { FAIL=$((FAIL + 1)); printf 'FAIL  %s\n' "$*"; }
warn() { WARN=$((WARN + 1)); printf 'WARN  %s\n' "$*"; }
section() { printf '\n== %s ==\n' "$*"; }

check_pkg() {
	if grep -Fqx "P:$1" "$APK_DB"; then
		ok "package $1"
	else
		bad "package missing: $1"
	fi
}

# kind: f = regular file, x = executable, l = live symlink
check_file() {
	kind=$1
	path=$2
	label=$3
	case "$kind" in
		f)
			if [ -f "$ROOT$path" ]; then
				ok "$label: $path"
			else
				bad "missing $label: $path"
			fi
			;;
		x)
			if [ -x "$ROOT$path" ]; then
				ok "$label: $path"
			else
				bad "missing or not executable: $path"
			fi
			;;
		l)
			if [ -L "$ROOT$path" ] && link_target_exists "$ROOT$path"; then
				ok "$label: $path"
			else
				bad "missing or broken symlink: $path"
			fi
			;;
	esac
}

# True when the symlink target exists after resolving it inside the rootfs,
# even if the link is absolute (/usr/...) or relative (../unit).
link_target_exists() {
	_lte_link=$1
	_lte_target=$(readlink "$_lte_link" 2>/dev/null) || return 1
	case "$_lte_target" in
		/*) _lte_resolved="$ROOT$_lte_target" ;;
		*) _lte_resolved="$(dirname "$_lte_link")/$_lte_target" ;;
	esac
	[ -e "$_lte_resolved" ]
}

# True when <path> contains the fixed string <text>.
check_contains() {
	path=$1
	text=$2
	label=$3
	if [ -f "$ROOT$path" ] && grep -Fq -- "$text" "$ROOT$path"; then
		ok "$label"
	else
		bad "$label ($path does not contain '$text')"
	fi
}

# Negative version: fails when the file is missing or still contains <text>.
check_not_contains() {
	path=$1
	text=$2
	label=$3
	if [ ! -e "$ROOT$path" ]; then
		bad "$label (missing $path)"
	elif grep -Fq -- "$text" "$ROOT$path"; then
		bad "$label ($path contains '$text')"
	else
		ok "$label"
	fi
}

# True when <unit> is enabled for <target>.wants in /etc or /usr/lib.
check_enabled() {
	unit=$1
	target=$2
	for base in "$ROOT/etc/systemd/system" "$ROOT/usr/lib/systemd/system"; do
		link="$base/$target.wants/$unit"
		if [ -L "$link" ] && link_target_exists "$link"; then
			ok "enabled $unit ($target.wants)"
			return
		fi
	done
	bad "not enabled: $unit (no live symlink in $target.wants)"
}

# Find a module by file name in /lib/modules/* and set MOD_PATH / MOD_DIR.
find_module() {
	MOD_PATH=""
	MOD_DIR=""
	for dir in "$ROOT"/lib/modules/*; do
		[ -d "$dir" ] || continue
		found=$(find "$dir" -type f \( -name "$1" -o -name "$1.xz" -o -name "$1.zst" \) 2>/dev/null | head -n 1)
		if [ -n "$found" ]; then
			MOD_PATH=$found
			MOD_DIR=$dir
			return 0
		fi
	done
	return 1
}

check_firmware() {
	path=$1
	if [ -s "$ROOT$path" ]; then
		ok "firmware: $path"
	elif [ "$STRICT_FW" = 1 ]; then
		bad "firmware missing or empty: $path (--strict-firmware)"
	else
		warn "firmware $path not in rootfs (proprietary; first-boot import from vendor, or blob-free CI image)"
	fi
}

echo "check-rootfs: $ROOT"
echo "strict firmware: $STRICT_FW"

section "Packages"
for p in \
	device-xiaomi-begonia \
	linux-postmarketos-mediatek-mt6785 \
	firmware-xiaomi-begonia-touchscreen \
	begonia-support \
	begonia-support-firmware \
	cheip-shell \
	postmarketos-ui-cheip \
	cheip-device-xiaomi-begonia \
	e2fsprogs-extra \
	alsa-lib \
	alsa-ucm-conf \
	alsa-utils \
	pulseaudio-utils \
	pipewire \
	pipewire-pulse \
	wireplumber \
	postmarketos-base-ui-audio-backend-pipewire \
	libcamera \
	libcamera-gstreamer \
	libcamera-ipa \
	gstreamer
do
	check_pkg "$p"
done

section "Audio userspace"
for b in alsaucm amixer aplay speaker-test parecord paplay pactl; do
	check_file x "/usr/bin/$b" "audio tool"
done
for b in pipewire wireplumber pipewire-pulse setsid; do
	check_file x "/usr/bin/$b" "PipeWire/session tool"
done
# pgrep is a busybox applet: an absolute symlink to /bin/busybox, so test it
# through link_target_exists() instead of [ -x ] (which would look on the host).
if [ -x "$ROOT/usr/bin/pgrep" ] || { [ -L "$ROOT/usr/bin/pgrep" ] && link_target_exists "$ROOT/usr/bin/pgrep"; }; then
	ok "PipeWire/session tool: /usr/bin/pgrep"
else
	bad "missing or not executable: /usr/bin/pgrep"
fi
check_file f /usr/share/alsa/ucm2/lib/card-init.conf "UCM2 library"
check_file f /usr/share/alsa/ucm2/lib/ctl-remap.conf "UCM2 library"
for f in mt6785-mt6359.conf HiFi.conf init.conf; do
	check_file f "/usr/share/alsa/ucm2/MediaTek/mt6785/$f" "UCM2 mt6785 file"
done
check_file l /usr/share/alsa/ucm2/conf.d/mt6785_mt6359/mt6785-mt6359.conf "UCM2 conf.d link"
check_file l /usr/share/alsa/ucm2/conf.d/mt6785_mt6359/mt6785_mt6359.conf "UCM2 conf.d link"
check_file f /usr/lib/gstreamer-1.0/libgstlibcamera.so "GStreamer libcamera plugin"

section "Firmware importer"
check_file x /usr/libexec/cheip/begonia-import-firmware.sh "firmware importer"
check_contains /usr/libexec/cheip/begonia-import-firmware.sh tfa98xx.cnt "importer lists tfa98xx.cnt"
if [ -f "$ROOT/usr/libexec/cheip/begonia-import-firmware.sh" ]; then
	if grep -qx 'mono.cnt' "$ROOT/usr/libexec/cheip/begonia-import-firmware.sh"; then
		bad "importer still lists mono.cnt in FW_FILES (the driver only loads tfa98xx.cnt)"
	else
		ok "importer does not list mono.cnt (not loaded by the driver)"
	fi
fi

section "begonia-support helpers"
for b in wmt_tool bt_bridge fm_tool; do
	check_file x "/usr/lib/begonia-wifi/$b" "Wi-Fi/BT/FM helper"
done
for b in md_fsd md_rpcd ccci_mdinit at_chat; do
	check_file x "/usr/lib/begonia-modem/$b" "modem helper"
done
for f in \
	/usr/lib/begonia-wifi/begonia-wifi.sh \
	/usr/lib/begonia-wifi/begonia-regdom.sh \
	/usr/lib/begonia-modem/begonia-modem.sh \
	/usr/lib/begonia-gps/begonia-mnld.sh \
	/usr/lib/begonia-vpud/begonia-vpud.sh \
	/usr/lib/begonia-fp/begonia-fpcd.sh \
	/usr/bin/fm-radio \
	/usr/bin/nfc-poll
do
	check_file x "$f" "support script or binary"
done
if [ -x "$ROOT/usr/bin/vpuctl" ]; then
	ok "video decoder helper: /usr/bin/vpuctl"
else
	warn "optional helper missing: /usr/bin/vpuctl (needs mt6785_vpu_uapi.h at build time)"
fi
if [ -x "$ROOT/usr/lib/begonia-fp/fpcd" ]; then
	ok "fingerprint helper: /usr/lib/begonia-fp/fpcd"
else
	warn "optional helper missing: /usr/lib/begonia-fp/fpcd (needs arm-linux-gnueabihf-gcc at build time)"
fi

section "begonia-support units"
check_file f /usr/share/begonia-support/units "enabled units list"
for u in \
	begonia-wmt.service \
	begonia-wifi.service \
	begonia-bt.service \
	begonia-regdom.service \
	begonia-regdom.timer \
	begonia-modem-load.service \
	begonia-modem-fsd.service \
	begonia-modem-rpcd.service \
	begonia-modem.service \
	begonia-gnss.service \
	begonia-mnld.service \
	begonia-vpud.service \
	begonia-fpcd.service \
	pstore-keep.service \
	begonia-autosleep.service \
	begonia-ap-pmf.path \
	begonia-import.service \
	begonia-grow-root.service \
	begonia-apn.timer
do
	check_file f "/etc/systemd/system/$u" "begonia unit"
done
for pair in \
	begonia-wmt.service:multi-user.target \
	begonia-wifi.service:multi-user.target \
	begonia-bt.service:multi-user.target \
	begonia-modem.service:multi-user.target \
	pstore-keep.service:multi-user.target \
	begonia-autosleep.service:multi-user.target \
	begonia-regdom.timer:timers.target \
	begonia-ap-pmf.path:multi-user.target \
	begonia-import.service:multi-user.target \
	begonia-grow-root.service:multi-user.target \
	begonia-apn.timer:timers.target
do
	check_enabled "${pair%%:*}" "${pair#*:}"
done

section "Kernel modules and firmware"
if find_module snd-soc-tfa98xx.ko; then
	ok "module snd-soc-tfa98xx.ko: ${MOD_PATH#$ROOT}"
	TFA_DIR=$MOD_DIR
else
	bad "kernel module missing: snd-soc-tfa98xx.ko"
	TFA_DIR=""
fi
if [ -n "$TFA_DIR" ] && [ -f "$TFA_DIR/modules.alias" ] && \
	grep -Fq 'nxp,tfa9874' "$TFA_DIR/modules.alias" && \
	grep -Fq 'nxp,tfa98xx' "$TFA_DIR/modules.alias"; then
	ok "modules.alias has nxp,tfa9874 and nxp,tfa98xx"
else
	bad "modules.alias lacks nxp,tfa9874 / nxp,tfa98xx (udev will not autoload the amplifier)"
fi
if find_module mt6785-mt6359.ko; then
	ok "module mt6785-mt6359.ko: ${MOD_PATH#$ROOT}"
	MACH_DIR=$MOD_DIR
else
	bad "kernel module missing: mt6785-mt6359.ko"
	MACH_DIR=""
fi
if [ -n "$MACH_DIR" ] && [ -f "$MACH_DIR/modules.alias" ] && \
	grep -Fq 'mediatek,mt6785-mt6359-sound' "$MACH_DIR/modules.alias"; then
	ok "modules.alias has mediatek,mt6785-mt6359-sound"
else
	bad "modules.alias lacks mediatek,mt6785-mt6359-sound (sound card will not autoload)"
fi
if find_module snd-soc-mt6785-afe.ko; then
	ok "module snd-soc-mt6785-afe.ko: ${MOD_PATH#$ROOT}"
else
	bad "kernel module missing: snd-soc-mt6785-afe.ko"
fi
if find_module snd-soc-mt6359.ko; then
	ok "module snd-soc-mt6359.ko: ${MOD_PATH#$ROOT}"
else
	bad "kernel module missing: snd-soc-mt6359.ko"
fi
check_firmware /lib/firmware/tfa98xx.cnt
check_file f /lib/firmware/novatek/nt36672a_begonia_csot.bin.zst "touch firmware (CSOT panel)"
check_file f /lib/firmware/novatek/nt36672a_begonia_tianma.bin.zst "touch firmware (Tianma panel)"
check_file f /usr/share/mkinitfs/files/10-touch-firmware.files "mkinitfs touch firmware list"

section "cheip units and files"
check_file f /usr/lib/systemd/system/cheip-shell.service "cheip unit"
check_file f /usr/lib/systemd/system/begonia-import-firmware.service "cheip unit"
check_file l /usr/lib/systemd/system/graphical.target.wants/cheip-shell.service "cheip wants link"
check_file l /usr/lib/systemd/system/multi-user.target.wants/begonia-import-firmware.service "cheip wants link"
check_contains /usr/lib/systemd/system/cheip-shell.service XDG_RUNTIME_DIR=/run/user/ "cheip-shell.service sets XDG_RUNTIME_DIR=/run/user/..."
check_contains /usr/lib/systemd/system/cheip-shell.service ExecStart=/usr/libexec/cheip/cheip-session-begonia "cheip-shell.service runs cheip-session-begonia"
for f in \
	/usr/libexec/cheip/cheip-session-begonia \
	/usr/libexec/cheip/cheip-pre-begonia
do
	check_file x "$f" "cheip executable"
done
check_contains /usr/libexec/cheip/cheip-session-begonia 'pgrep -u "$UID_NUM" -x pipewire' "cheip-session-begonia checks whether pipewire is already running"
check_contains /usr/libexec/cheip/cheip-session-begonia 'setsid pipewire ' "cheip-session-begonia starts pipewire with setsid without systemd --user (A25)"
check_contains /usr/libexec/cheip/cheip-session-begonia 'setsid wireplumber ' "cheip-session-begonia starts wireplumber with setsid without systemd --user (A25)"
check_contains /usr/libexec/cheip/cheip-session-begonia 'setsid pipewire-pulse ' "cheip-session-begonia starts pipewire-pulse with setsid without systemd --user (A25)"
check_not_contains /usr/libexec/cheip/cheip-session-begonia ': > "$XDG_RUNTIME_DIR/pulse/native"' "cheip-session-begonia never creates pulse/native as a regular file (A25)"
check_file f /var/lib/cheip/shell.env "cheip environment file"
check_file f /usr/lib/udev/rules.d/90-cheip-begonia.rules "cheip udev rules"

printf '\n== Summary ==\n'
printf 'PASS=%d FAIL=%d WARN=%d (%s)\n' "$PASS" "$FAIL" "$WARN" "$ROOT"
if [ "$FAIL" -gt 0 ]; then
	echo "RESULT: FAIL"
	exit 1
fi
echo "RESULT: OK"
exit 0
