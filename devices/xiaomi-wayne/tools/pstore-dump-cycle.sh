#!/bin/sh
# pstore-dump-cycle.sh - make a dying boot leave its log behind (ramoops/pstore).
#
# RUN ON THE PHONE AS ROOT. /sys/fs/pstore is 0750 dev:1007 and
# /proc/sysrq-trigger is root-only, so both phases need root.
#
# Why the phases are separate: the middle one kills the machine. The panic is
# recorded in the ramoops reserved region (0xa0000000, 4 MiB, see
# ../notes/2026-12-25-pstore-ramoops.md) and the phone comes back on its own
# only if /proc/sys/kernel/panic > 0 - the shipped value is -1, which hangs the
# kernel after the dump and needs a hand on the power button.
#
#   sh pstore-dump-cycle.sh arm      before the reboot: identity gate, remember
#                                    this boot's id, set panic=20
#   sh pstore-dump-cycle.sh trigger  the panic; the phone reboots ~20 s later
#   sh pstore-dump-cycle.sh collect  after the phone is back: read the records
#                                    and say whether they came from another boot
#
# Exit status: 0 when the requested phase did what it promises, 1 otherwise.
# Nothing outside the reserved RAM region and /tmp/pstore-cycle is written.

set -u
DIR=/tmp/pstore-cycle
PANIC_WAIT=${PANIC_WAIT:-20}

die() { echo "pstore-dump-cycle: $*" >&2; exit 1; }

identity_gate() {
	model=$(tr -d '\0' < /proc/device-tree/model 2>/dev/null)
	serial=$(sed -n 's/.*androidboot.serialno=\([^ ]*\).*/\1/p' /proc/cmdline)
	hw=$(sed -n 's/.*androidboot.hwdevice=\([^ ]*\).*/\1/p' /proc/cmdline)
	echo "model : $model"
	echo "serial: $serial   hwdevice: $hw"
	case "$model" in
	*"Mi 6X"*) ;;
	*) die "not a Mi 6X (model '$model') - refusing to continue" ;;
	esac
	[ "$serial" = "884402d" ] || die "serial is '$serial', expected 884402d - refusing to continue"
	[ "$hw" = "wayne" ] || die "hwdevice is '$hw', expected wayne - refusing to continue"
	[ -d /sys/module/ramoops ] || die "ramoops is not loaded - nothing would capture the panic"
	grep -q ' /sys/fs/pstore ' /proc/mounts || die "/sys/fs/pstore is not mounted"
	echo "identity OK"
}

case "${1:-}" in

arm)
	identity_gate
	mkdir -p "$DIR"
	uname -a > "$DIR/before-uname.txt"
	cat /proc/sys/kernel/random/boot_id > "$DIR/before-bootid.txt"
	cat /proc/uptime > "$DIR/before-uptime.txt"
	ls -la /sys/fs/pstore/ > "$DIR/before-pstore-ls.txt" 2>&1
	echo "=== /sys/fs/pstore before the panic"
	cat "$DIR/before-pstore-ls.txt"

	old_panic=$(cat /proc/sys/kernel/panic)
	echo "$old_panic" > "$DIR/before-panic.txt"
	echo "$old_panic" | grep -qx -- '-1' || echo "note: panic was $old_panic, not -1"
	echo "$PANIC_WAIT" > /proc/sys/kernel/panic || die "cannot set /proc/sys/kernel/panic"
	echo "panic timeout: $old_panic -> $(cat /proc/sys/kernel/panic) s"
	echo "hung_task_panic=$(cat /proc/sys/kernel/hung_task_panic 2>/dev/null) hung_task_timeout_secs=$(cat /proc/sys/kernel/hung_task_timeout_secs 2>/dev/null)"
	echo "armed. next: sh $0 trigger"
	;;

trigger)
	identity_gate
	[ -f "$DIR/before-bootid.txt" ] || die "run 'arm' first (no boot id recorded)"
	sync
	echo "about to panic; the phone should be back in ~$PANIC_WAIT s"
	# sysrq-c = crash_kexec/panic. The panic handler writes console-ramoops
	# and dmesg-ramoops into the reserved region, then waits panic seconds
	# and reboots.
	echo c > /proc/sysrq-trigger
	# Only reached if the panic did not happen (e.g. sysrq disabled).
	die "panic did not trigger"
	;;

collect)
	identity_gate
	mkdir -p "$DIR"
	now_boot=$(cat /proc/sys/kernel/random/boot_id)
	prev_boot=$(cat "$DIR/before-bootid.txt" 2>/dev/null || echo none)
	echo "boot id now      : $now_boot"
	echo "boot id at arm   : $prev_boot"
	echo
	echo "=== /sys/fs/pstore"
	ls -la /sys/fs/pstore/
	echo
	found=0
	for f in /sys/fs/pstore/*; do
		[ -f "$f" ] || continue
		found=1
		out="$DIR/$(basename "$f").txt"
		cat "$f" > "$out" 2>/dev/null
		echo "--- $f ($(wc -c < "$out") B) saved to $out"
		sha256sum "$out"
	done
	echo
	if [ "$found" -eq 0 ]; then
		die "no records in /sys/fs/pstore: either nothing panicked or the region did not survive"
	fi
	if [ "$now_boot" = "$prev_boot" ]; then
		echo "VERDICT: same boot as 'arm' - these records are not from a previous boot"
		exit 1
	fi
	echo "VERDICT: different boot, records below are from the boot that died"
	grep -l -a -e 'Kernel panic' -e 'sysrq' /sys/fs/pstore/* 2>/dev/null | sed 's/^/  panic marker in: /'
	echo "VERDICT: PASS"
	;;

*)
	echo "usage: sh $0 {arm|trigger|collect}" >&2
	exit 1
	;;
esac
