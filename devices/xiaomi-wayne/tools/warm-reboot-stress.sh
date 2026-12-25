#!/usr/bin/env bash
# warm-reboot-stress.sh - N controlled warm reboots on xiaomi-wayne, one JSON
# line per boot, so the wedge rate is a measurement instead of an anecdote.
#
# RUN ON THE BRIDGE PC (the machine that owns the USB-NCM link to 172.16.42.1).
# One ssh hop to the phone: a failed probe is a fact about the phone, not about
# a chain of hosts.
#
# Why this exists (card t_594206d4): a warm reboot wedged this phone in the
# initramfs 2 times out of 4 on 2026-12-21 and once on 2026-12-22 (~21 min,
# recovered only by a power-cycle). The bounded-probe patch (bd87777, notes/
# 2026-12-25-initramfs-bounded-mount.md) is supposed to turn that into a
# reachable debug shell with stage markers in ramoops. Proving it needs a
# repeatable loop, not hand-run reboots.
#
# Per iteration:
#   1. snapshot the boot that is about to die (boot_id, uptime, identity gate,
#      stage markers of that boot)
#   2. write a pmsg marker into the ramoops region - the NEXT boot exports it,
#      so every boot leaves one persistent trace even when nothing panics
#   3. set panic=60 and hung_task_panic=1 so a task stuck in D state dumps and
#      reboots by itself instead of needing a hand on the power button
#   4. warm `reboot`
#   5. poll for ssh until --boot-timeout, and probe telnet :23 (the initramfs
#      debug shell the patch is supposed to reach) so "wedged in stage 1" and
#      "sat in the debug shell" stay distinguishable
#   6. snapshot the new boot, read /sys/fs/pstore, append one JSON line
#
# Abort rules: two consecutive boots that never reach userspace stop the run
# cold - no reflash, no retry storm. Resumable with --start N.
#
# What it writes on the phone: /tmp (scratch, incl. a 0600 password file for
# sudo), /dev/pmsg0 (one line into the reserved ramoops region),
# /proc/sys/kernel/{panic,hung_task_panic}. It never touches a block device, a
# partition, /boot or the installed rootfs.
#
# Usage:
#   export WAYNE_PW=...                 # or WAYNE_ASKPASS=/path/to/helper
#   ./warm-reboot-stress.sh probe                   # read-only snapshot, no reboot
#   ./warm-reboot-stress.sh run --n 20 --label post --log run-post.jsonl
#   ./warm-reboot-stress.sh run --n 20 --start 5    # resume
#   ./warm-reboot-stress.sh report --log run-post.jsonl
#
# Options: --phone IP (172.16.42.1) --user cheip --boot-timeout 300
#          --wedge-wait 420 --log FILE --label pre|post --dry-run
#
# Exit: 0 every boot reached userspace, 1 at least one wedge, 2 aborted,
#       3 setup/usage error.

set -u

PHONE=172.16.42.1
PUSER=cheip
N=20
START=1
BOOT_TIMEOUT=300
WEDGE_WAIT=420
LABEL=unlabelled
LOG=""
DRY=0
MODE=${1:-}
[ $# -gt 0 ] && shift

while [ $# -gt 0 ]; do
	case "$1" in
	--n) N=$2; shift 2 ;;
	--start) START=$2; shift 2 ;;
	--phone) PHONE=$2; shift 2 ;;
	--user) PUSER=$2; shift 2 ;;
	--boot-timeout) BOOT_TIMEOUT=$2; shift 2 ;;
	--wedge-wait) WEDGE_WAIT=$2; shift 2 ;;
	--label) LABEL=$2; shift 2 ;;
	--log) LOG=$2; shift 2 ;;
	--dry-run) DRY=1; shift ;;
	*) echo "unknown option: $1" >&2; exit 3 ;;
	esac
done

die() { echo "warm-reboot-stress: $*" >&2; exit 3; }
say() { echo "[$(date -u +%H:%M:%S)] $*" >&2; }

# --- credentials ----------------------------------------------------------
# The password is used twice: as the ssh login (password auth is the only
# method this phone accepts) and as sudo's stdin. It is never put in argv and
# never written outside a 0600 file on the bridge and in the phone's /tmp.
ASKPASS=${WAYNE_ASKPASS:-}
if [ -z "$ASKPASS" ]; then
	[ -n "${WAYNE_PW:-}" ] || die "set WAYNE_PW (or WAYNE_ASKPASS=/path/to/helper)"
	ASKPASS=${TMPDIR:-/tmp}/wrs-askpass.$$
	umask 077
	printf '#!/bin/sh\nprintf "%%s\\n" "$WAYNE_PW"\n' >"$ASKPASS"
	chmod 700 "$ASKPASS"
	export WAYNE_PW
	trap 'rm -f "$ASKPASS"' EXIT
fi
[ -x "$ASKPASS" ] || die "WAYNE_ASKPASS is not executable: $ASKPASS"

ssh_phone() {
	SSH_ASKPASS="$ASKPASS" SSH_ASKPASS_REQUIRE=force setsid -w \
		ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
		-o PreferredAuthentications=password -o PubkeyAuthentication=no \
		-o LogLevel=ERROR -o ConnectTimeout=10 "$PUSER@$PHONE" "$@"
}

# root on the phone: the password is pushed once per boot into a 0600 file and
# fed to sudo -S from it, so no quoting of the secret ever reaches a shell.
push_pw() {
	ssh_phone 'cat > /tmp/wr-pw && chmod 600 /tmp/wr-pw' <"$ASKPASS"
}
phone_root() { # command (no single quotes inside)
	ssh_phone "sudo -S -k sh -c '$1' < /tmp/wr-pw" 2>/dev/null
}

port_open() { # port, seconds
	timeout "$2" bash -c "exec 3<>/dev/tcp/$PHONE/$1" 2>/dev/null
}

# --- phone-side probers ---------------------------------------------------
prober() {
	cat <<'PROBE'
echo "gate_model=$(tr -d '\0' < /proc/device-tree/model 2>/dev/null)"
echo "gate_serial=$(sed -n 's/.*androidboot.serialno=\([^ ]*\).*/\1/p' /proc/cmdline)"
echo "gate_hw=$(sed -n 's/.*androidboot.hwdevice=\([^ ]*\).*/\1/p' /proc/cmdline)"
echo "boot_id=$(cat /proc/sys/kernel/random/boot_id)"
echo "uptime=$(cut -d' ' -f1 /proc/uptime)"
echo "kernel=$(uname -r)"
echo "panic=$(cat /proc/sys/kernel/panic 2>/dev/null)"
echo "hung_task_panic=$(cat /proc/sys/kernel/hung_task_panic 2>/dev/null)"
echo "kmsg_size=$(stat -c %s /var/log/cheip-kmsg.log 2>/dev/null || echo none)"
echo "kmsg_prev_size=$(stat -c %s /var/log/cheip-kmsg-prev.log 2>/dev/null || echo none)"
echo "kmsg_prev_mtime=$(stat -c %y /var/log/cheip-kmsg-prev.log 2>/dev/null | cut -d. -f1 || echo none)"
PROBE
}

root_prober() {
	cat <<'RPROBE'
echo "pstore_ls=$(ls /sys/fs/pstore/ 2>/dev/null | tr '\n' ',')"
echo "pstore_bytes=$(cat /sys/fs/pstore/console-ramoops-0 2>/dev/null | wc -c)"
echo "stage_marks=$(dmesg 2>/dev/null | grep -c ' stage: ')"
echo "stage_last=$(dmesg 2>/dev/null | grep ' stage: ' | tail -n 1 | sed 's/^\[[^]]*\] //' | tr -d '\r')"
echo "panic_seen=$(dmesg 2>/dev/null | grep -c 'Kernel panic')"
RPROBE
}

kv() { sed -n "s/^$1=//p" "$2" | head -n 1; }

gate_ok() { # file -> 0 if the snapshot came from the right handset
	case "$(kv gate_model "$1")" in *"Mi 6X"*) ;; *) return 1 ;; esac
	[ "$(kv gate_serial "$1")" = "884402d" ] || return 1
	[ "$(kv gate_hw "$1")" = "wayne" ] || return 1
}

snapshot() { # outfile; 0 only if the phone answered AND passed the gate
	# /tmp is tmpfs on the phone: the sudo password file must be (re)push every
	# boot, including right after a reboot.
	push_pw || return 1
	prober | ssh_phone 'cat > /tmp/wr-probe.sh && sh /tmp/wr-probe.sh' >"$1" 2>/dev/null || return 1
	root_prober | ssh_phone 'cat > /tmp/wr-root.sh && sudo -S -k sh /tmp/wr-root.sh < /tmp/wr-pw' >>"$1" 2>/dev/null
	gate_ok "$1"
}

jesc() { printf '%s' "${1:-}" | tr -d '\000-\010\013\014\016-\037' | sed 's/\\/\\\\/g; s/"/\\"/g'; }

# --- modes ---------------------------------------------------------------
case "$MODE" in

probe)
	tmp=$(mktemp); trap 'rm -f "$tmp"' EXIT
	push_pw || die "cannot log in to the phone"
	snapshot "$tmp" || { echo "PROBE: phone down or wrong device" >&2; exit 1; }
	cat "$tmp"
	echo "port22=$(port_open 22 3 && echo open || echo closed)"
	echo "port23=$(port_open 23 3 && echo open || echo closed)"
	;;

run)
	[ "$DRY" -eq 1 ] || [ -n "$LOG" ] || die "--log FILE is required for run"
	LOG=${LOG:-/dev/null}
	push_pw || die "cannot log in to the phone"
	pre=$(mktemp); trap 'rm -f "$pre" "$ASKPASS"' EXIT
	snapshot "$pre" || die "preflight snapshot failed: phone down or wrong device"
	say "preflight: kernel=$(kv kernel "$pre") uptime=$(kv uptime "$pre")s boot_id=$(kv boot_id "$pre")"
	say "preflight: stage_mark_lines=$(kv stage_marks "$pre") pstore=[$(kv pstore_ls "$pre")] panic=$(kv panic "$pre") hung_task_panic=$(kv hung_task_panic "$pre")"
	[ "$(kv stage_marks "$pre")" = "0" ] && say "preflight: no stage markers in this boot - the bounded-probe initramfs is NOT deployed (this is a pre-patch measurement)"
	if [ "$DRY" -eq 1 ]; then
		say "dry run: would run boots $START..$((START + N - 1)), --boot-timeout $BOOT_TIMEOUT, --wedge-wait $WEDGE_WAIT, log $LOG"
		exit 0
	fi
	prev_boot=$(kv boot_id "$pre")
	prev_stage=$(kv stage_marks "$pre")
	consec_bad=0
	i=$START; end=$((START + N - 1))
	while [ "$i" -le "$end" ]; do
		snap=$(mktemp); start_utc=$(date -u +%Y-%m-%dT%H:%M:%SZ)
		if ! snapshot "$snap"; then
			say "iter $i: phone not answering before the reboot - aborting without issuing one"
			printf '{"iter":%d,"label":"%s","start_utc":"%s","verdict":"ABORT_NO_PHONE"}\n' "$i" "$LABEL" "$start_utc" >>"$LOG"
			rm -f "$snap"; exit 2
		fi
		# arm self-recovery + leave a marker the next boot must export
		arm=$(phone_root "echo 60 > /proc/sys/kernel/panic; echo 1 > /proc/sys/kernel/hung_task_panic; sync; printf \"wr-stress $LABEL iter $i $start_utc\n\" > /dev/pmsg0; echo ARMED")
		printf '%s' "$arm" | grep -q ARMED || { say "iter $i: could not arm panic/pmsg (sudo or /dev/pmsg0) - aborting"; rm -f "$snap"; exit 2; }
		t0=$(date +%s)
		ssh_phone 'sudo -S -k /sbin/reboot < /tmp/wr-pw' >/dev/null 2>&1 </dev/null
		rc=$?
		say "iter $i: reboot issued (rc=$rc), waiting up to ${BOOT_TIMEOUT}s for userspace"
		down=0; up_s=""; new_boot=""; p23=closed
		while [ $(( $(date +%s) - t0 )) -lt "$BOOT_TIMEOUT" ]; do
			if port_open 22 2; then
				nb=$(ssh_phone 'cat /proc/sys/kernel/random/boot_id' 2>/dev/null </dev/null)
				if [ -n "$nb" ] && [ "$nb" != "$prev_boot" ]; then
					up_s=$(( $(date +%s) - t0 )); new_boot=$nb; break
				fi
			else
				down=1
				port_open 23 1 && p23=open || p23=closed
			fi
			sleep 5
		done
		verdict=OK
		if [ -z "$up_s" ]; then
			port_open 23 2 && p23=open || p23=closed
			verdict=WEDGE_HUNG
			[ "$p23" = open ] && verdict=WEDGE_SHELL
			say "iter $i: no userspace in ${BOOT_TIMEOUT}s (port23=$p23) -> $verdict; giving a hung-task panic ${WEDGE_WAIT}s to reboot by itself"
			tw=$(date +%s)
			while [ $(( $(date +%s) - tw )) -lt "$WEDGE_WAIT" ]; do
				nb=$(ssh_phone 'cat /proc/sys/kernel/random/boot_id' 2>/dev/null </dev/null)
				if [ -n "$nb" ] && [ "$nb" != "$prev_boot" ]; then
					up_s=$(( $(date +%s) - t0 )); new_boot=$nb; verdict=PANIC_RECOVERED; break
				fi
				port_open 23 2 && p23=open || p23=closed
				sleep 10
			done
		fi
		nsnap=$(mktemp)
		[ -n "$new_boot" ] && snapshot "$nsnap" >/dev/null 2>&1
		# keep the console of the dying boot when pstore has one
		if [ "$(kv pstore_bytes "$nsnap" 2>/dev/null)" != "" ] && [ "$(kv pstore_bytes "$nsnap")" -gt 0 ] 2>/dev/null; then
			ev="${LOG%.jsonl}.iter$i-console-ramoops.txt"
			phone_root "cat /sys/fs/pstore/console-ramoops-0" >"$ev" 2>/dev/null
			say "iter $i: pstore console of the previous boot saved to $ev"
		fi
		printf '{"iter":%d,"label":"%s","start_utc":"%s","reboot_rc":%s,"went_down":%s,"time_to_shell_s":%s,"userspace":%s,"boot_id_prev":"%s","boot_id_new":"%s","port23":"%s","kernel":"%s","stage_marks_dying_boot":%s,"stage_last_dying_boot":"%s","panic_seen":%s,"pstore":"%s","pstore_bytes":%s,"kmsg_prev_size":"%s","verdict":"%s"}\n' \
			"$i" "$LABEL" "$start_utc" "$rc" "$down" \
			"${up_s:-null}" "$([ -n "$up_s" ] && echo true || echo false)" \
			"$prev_boot" "${new_boot:-}" "${p23:-closed}" \
			"$(jesc "$(kv kernel "$nsnap")")" \
			"${prev_stage:-0}" "$(jesc "$(kv stage_last "$snap")")" \
			"$(kv panic_seen "$nsnap" 2>/dev/null || echo 0)" \
			"$(jesc "$(kv pstore_ls "$nsnap")")" "$(kv pstore_bytes "$nsnap" 2>/dev/null || echo 0)" \
			"$(kv kmsg_prev_size "$nsnap" 2>/dev/null || echo none)" \
			"$verdict" >>"$LOG"
		say "iter $i: $verdict time_to_shell=${up_s:-none}s stage_marks(prev boot)=${prev_stage:-?} pstore=[$(kv pstore_ls "$nsnap" 2>/dev/null)]"
		[ "$verdict" = OK ] && consec_bad=0 || consec_bad=$((consec_bad + 1))
		prev_boot=${new_boot:-$prev_boot}
		prev_stage=$(kv stage_marks "$nsnap" 2>/dev/null || echo "$prev_stage")
		rm -f "$snap" "$nsnap"
		if [ "$consec_bad" -ge 2 ]; then
			say "two consecutive boots did not reach userspace - stopping cold (no reflash, no retry)."
			say "recover with the power button, then read /sys/fs/pstore and /var/log/cheip-kmsg*.log BEFORE rebooting again."
			exit 1
		fi
		[ "$i" -lt "$end" ] && sleep 10
		i=$((i + 1))
	done
	exit 0
	;;

report)
	[ -n "$LOG" ] && [ -f "$LOG" ] || die "--log FILE (existing) is required"
	awk '
	function g(k,   v) { v = $0; sub(".*\"" k "\":", "", v); sub("^\"" , "", v); sub("\"?[,}].*", "", v); return v }
	BEGIN { print "| # | prev boot id | userspace | time-to-shell (s) | stage markers (dying boot) | pstore of the dying boot | verdict |"
	        print "|---|---|---|---|---|---|---|" }
	{ n++; ok += ($0 ~ /"verdict":"OK"/); print "| " g("iter") " | " substr(g("boot_id_prev"),1,8) " | " g("userspace") " | " g("time_to_shell_s") " | " g("stage_marks_dying_boot") " | " g("pstore") " | " g("verdict") " |" }
	END { printf "\n%d boots, %d reached userspace, %d did not\n", n, ok, n - ok }
	' "$LOG"
	;;

*)
	sed -n '2,40p' "$0" | sed 's/^# \{0,1\}//'
	exit 3
	;;
esac
