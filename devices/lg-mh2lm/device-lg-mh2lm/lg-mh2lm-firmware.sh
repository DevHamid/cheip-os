#!/bin/sh
# SPDX-License-Identifier: MIT
#
# The LG G8X keeps its firmware on its own partitions: modem_X (vfat) and
# vendor_X (ext4) of the slot it booted from. Mount them read-only, ext4
# without replaying its journal, link the blobs under the names the device
# tree asks for, point the kernel's firmware loader there and start the
# DSPs. Nothing is written to the phone's partitions. rmtfs starts the
# modem itself (-s), after this has run.

BASE=/run/lg-mh2lm-firmware
TARGET=$BASE/target
PREFIX=$TARGET/qcom/sm8150/LG/mh2lm

log() { echo "lg-mh2lm-firmware: $*" | tee /dev/kmsg >&2; }

slot=$(grep -o 'androidboot\.slot_suffix=_[ab]' /proc/cmdline | cut -d= -f2)

# /dev/disk/by-partlabel may not exist yet: look the name up in sysfs
partdev() {
	for p in /sys/class/block/*; do
		if grep -qx "PARTNAME=$1" "$p/uevent" 2>/dev/null; then
			echo "/dev/${p##*/}"
			return 0
		fi
	done
	return 1
}

# name fstype [extra options]
mount_ro() {
	dir=$BASE/$1
	mountpoint -q "$dir" && return 0
	if ! dev=$(partdev "$1"); then
		log "no $1 partition"
		return 1
	fi
	mkdir -p "$dir"
	mount -t "$2" -o "ro,nodev,noexec,nosuid${3:+,$3}" "$dev" "$dir" ||
		log "could not mount $1"
}

link() {
	[ -e "$1" ] || return 0
	mkdir -p "$(dirname "$2")"
	ln -sfn "$1" "$2"
}

# file stem in $1, links every part of it into $PREFIX, .mdt also as .mbn
link_split() {
	for f in "$1".*; do
		[ -e "$f" ] && link "$f" "$PREFIX/${f##*/}"
	done
	link "$1.mdt" "$PREFIX/${1##*/}.mbn"
}

link_all() {
	mountpoint -q "$BASE" ||
		{ mkdir -p "$BASE" && mount -t tmpfs -o mode=755,nodev,noexec,nosuid none "$BASE"; }

	mount_ro "modem$slot" vfat
	mount_ro "vendor$slot" ext4 noload

	img=$BASE/modem$slot/image
	for fw in adsp cdsp slpi modem venus ipa_fws; do
		link_split "$img/$fw"
	done
	link "$img/wlanmdsp.mbn" "$PREFIX/wlanmdsp.mbn"
	link "$img/modem_pr" "$PREFIX/modem_pr"

	vfw=$BASE/vendor$slot/firmware
	link_split "$vfw/a640_zap"

	# GPU microcode from firmware-qcom-adreno-a640, or else LG's copy
	for f in a630_sqe.fw a640_gmu.bin; do
		ls /lib/firmware/qcom/"$f"* >/dev/null 2>&1 ||
			link "$vfw/$f" "$TARGET/qcom/$f"
	done

	# Wi-Fi board data. ath10k uses board.bin when board-2.bin from
	# linux-firmware has no entry for this board.
	link "$img/bdwlan.bin" "$TARGET/ath10k/WCN3990/hw1.0/board.bin"

	# Bluetooth patch and NV data matched to this phone
	link "$vfw/crbtfw21.tlv" "$TARGET/qca/crbtfw21.tlv"
	link "$vfw/crnv21.bin" "$TARGET/qca/crnv21.bin"

	printf '%s' "$TARGET" > /sys/module/firmware_class/parameters/path
	log "firmware from modem$slot and vendor$slot"
}

start() {
	link_all

	# The DSPs tried to boot at probe, before the firmware was here
	for r in /sys/class/remoteproc/remoteproc*; do
		[ -e "$r/state" ] || continue
		case "$(cat "$r/name")" in
			modem) continue ;; # rmtfs starts it, once it serves the EFS
		esac
		if [ "$(cat "$r/state")" = offline ]; then
			echo start > "$r/state" 2>/dev/null ||
				log "$(cat "$r/name") did not start"
		fi
	done
}

case "${1:-start}" in
	start) start ;;
	link) link_all ;; # firmware in place, nothing started
	*) echo "usage: $0 [start|link]" >&2; exit 1 ;;
esac
