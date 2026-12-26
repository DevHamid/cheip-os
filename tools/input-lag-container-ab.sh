#!/bin/sh
# input-lag-container-ab.sh - does the Waydroid container (SwiftShader vs GPU vs
# stopped) change cheip-shell's input latency? Runs ON the phone as root.
#
#   sh input-lag-container-ab.sh as-found      # measure the boot as it is
#   sh input-lag-container-ab.sh stopped       # stop the container, measure
#   sh input-lag-container-ab.sh swiftshader   # force the CPU renderer, measure
#   sh input-lag-container-ab.sh restore       # put the renderer back, verify
#   sh input-lag-container-ab.sh parse <log> <byte-offset>   # offline: parse only
#
# Every arm prints one machine-readable block of KEY=VALUE lines (arm=... to
# frame_max_ms=...) so the delta is computed from output, not from reading logs.
#
# Why each arm restarts the shell: libinput rate-limits its own "lagging behind"
# warnings to 5 per 60 min per client (the log even says so: "WARNING: log rate
# limit exceeded (5 msgs per 60min)"). A restarted cheip-shell is a new libinput
# client, so each arm gets a fresh 5-line window; the log byte offset taken at
# arm start is what separates one arm's lines from the previous arm's.
#
# Nothing here flashes or reboots. The only writes are the renderer gate file
# /var/lib/cheip/android-soft (removed again by `restore`) and the container's
# own service state.

LOG=/var/log/cheip-shell.log
GATE=/var/lib/cheip/android-soft
ARM=$1
SECS=${2:-10}

die() { echo "input-lag-ab: $*" >&2; exit 2; }

# --- parser: one arm's worth of log lines -> numbers -------------------------
# usage: parse <logfile> <byte-offset-before-arm>
# Prints lag_n/lag_max_ms/lag_min_ms, the frame-time lines and the renderer.
parse() {
	p=$1; off=$2
	[ -r "$p" ] || die "log $p unreadable"
	off=${off:-0}
	tail -c +$((off + 1)) "$p" > /tmp/ia-seg.$$ 2>/dev/null || : > /tmp/ia-seg.$$
	# libinput lines: "event processing lagging behind by NNms"
	awk '
		/lagging behind by [0-9]+ms/ {
			n++
			s = $0
			sub(/.*lagging behind by /, "", s); sub(/ms.*/, "", s)
			v = s + 0
			if (n == 1 || v > max) max = v
			if (n == 1 || v < min) min = v
			sum += v
		}
		END {
			if (n > 0) printf "lag_n=%d\nlag_max_ms=%d\nlag_min_ms=%d\nlag_avg_ms=%.1f\n", n, max, min, sum / n
			else print "lag_n=0\nlag_max_ms=\nlag_min_ms=\nlag_avg_ms="
		}' /tmp/ia-seg.$$
	# the shipped 0.6.42 shell has no perf counter; if a shell with the
	# instrumentation is deployed (CHEIP_PERF=1) these lines carry frame time.
	awk '
		/perf: / {
			if (match($0, /frame avg [0-9.]+ms/)) { s = substr($0, RSTART, RLENGTH); sub(/frame avg /, "", s); sub(/ms/, "", s); fa = s + 0 }
			if (match($0, /frame max [0-9.]+ms/)) { s = substr($0, RSTART, RLENGTH); sub(/frame max /, "", s); sub(/ms/, "", s); fm = s + 0 }
			if (match($0, /input lag max [0-9.]+ms/)) { s = substr($0, RSTART, RLENGTH); sub(/input lag max /, "", s); sub(/ms/, "", s); il = s + 0 }
			n++
		}
		END {
			if (n > 0) printf "perf_lines=%d\nframe_avg_ms=%s\nframe_max_ms=%s\nperf_input_lag_max_ms=%s\n", n, (fa == "" ? "" : fa), (fm == "" ? "" : fm), (il == "" ? "" : il)
			else print "perf_lines=0\nframe_avg_ms=\nframe_max_ms=\nperf_input_lag_max_ms="
		}' /tmp/ia-seg.$$
	# frame rate the shell reports at start: fixed 60 on the 60 Hz panel
	HZ=$(awk '/fps: fixed [0-9]+/ { sub(/.*fps: fixed /, ""); sub(/[^0-9].*/, ""); print; exit }' /tmp/ia-seg.$$)
	echo "frame_fixed_hz=${HZ:-}"
	if [ -n "$HZ" ] && [ "$HZ" != 0 ]; then
		awk -v h="$HZ" 'BEGIN { printf "frame_budget_ms=%.2f\n", 1000 / h }'
	else
		echo "frame_budget_ms="
	fi
	echo "renderer_shell=$(awk '/backend .*renderer/ { print; exit }' /tmp/ia-seg.$$ | sed 's/^.*backend //')"
	echo "lag_ratelimited=$(grep -c 'log rate limit exceeded' /tmp/ia-seg.$$ 2>/dev/null || echo 0)"
	rm -f /tmp/ia-seg.$$
}

# --- per-thread CPU from busybox `top -H -b` on stdin ------------------------
# columns: PID PPID USER STAT VSZ %VSZ %CPU COMMAND  (COMMAND = thread name)
cpu_top() {
	awk '
		/touch-watch|cheip/ {
			c = $(NF - 1) + 0
			nm = $NF
			if (c > mx[nm]) mx[nm] = c
		}
		END {
			s = ""; t = ""
			for (n in mx) {
				if (n ~ /touch-watch/) { if (mx[n] > t) t = mx[n] }
				else if (n ~ /cheip/) { if (mx[n] > s) s = mx[n] }
			}
			printf "cpu_shell_thread_max_pct=%s\ncpu_touchwatch_max_pct=%s\n", (s == "" ? "" : s), (t == "" ? "" : t)
		}'
}

if [ "$ARM" = parse-top ]; then
	cpu_top
	exit $?
fi

if [ "$ARM" = parse ]; then
	# offline use: parse a copy of the log at a byte offset, no device needed
	parse "$2" "${3:-0}"
	exit $?
fi

# --- environment gate: this must be the Cheip OS phone, not the OpenWrt unit ---
command -v cheip-helper >/dev/null 2>&1 || [ -d /etc/cheip ] || die "not a Cheip OS system (no cheip-helper, no /etc/cheip)"
[ "$(id -u)" = 0 ] || die "run as root"
K=$(uname -r)
case "$K" in 7.*) : ;; *) die "kernel '$K' is not a 7.x mainline build" ;; esac

# --- container / renderer state ---------------------------------------------
container_state() {
	st=$(waydroid status 2>/dev/null | tr '\n' ' ')
	echo "$st" | sed 's/  */ /g'
}
android_gles() {
	$TO lxc-attach -P /var/lib/waydroid/lxc -n waydroid --clear-env -- \
		/system/bin/dumpsys SurfaceFlinger 2>/dev/null | grep -m1 'GLES:' | sed 's/^ *//'
}

arm_label=$ARM
before=$(container_state)
gate_before=$( [ -e "$GATE" ] && echo present || echo absent )

case "$ARM" in
as-found)
	echo "arm_action=none (measured as found)"
	;;
stopped)
	echo "arm_action=cheip-helper android stop"
	cheip-helper android stop 2>&1 || rc-service waydroid-container stop 2>&1
	sleep 5
	;;
swiftshader)
	echo "arm_action=force the CPU renderer (touch $GATE, restart container)"
	: > "$GATE"
	cheip-helper android stop 2>&1 || rc-service waydroid-container stop 2>&1
	sleep 5
	cheip-helper android start 2>&1
	# the GPU watchdog starts in the background; the container answers boot_completed
	# 50-55 s after the start on this board (PROGRESS.md 2026-12-22).
	i=0
	while [ $i -lt 30 ]; do
		b=$($TO lxc-attach -P /var/lib/waydroid/lxc -n waydroid --clear-env -- \
			/system/bin/getprop sys.boot_completed 2>/dev/null | tr -d '\r\n ')
		[ "$b" = 1 ] && break
		sleep 5; i=$((i + 1))
	done
	echo "android_boot_completed=${b:-0} after_s=$((i * 5))"
	;;
restore)
	echo "arm_action=restore (GPU renderer back on, container running)"
	rm -f "$GATE"
	cheip-helper android stop 2>&1 || rc-service waydroid-container stop 2>&1
	sleep 5
	cheip-helper android start 2>&1
	i=0
	while [ $i -lt 30 ]; do
		b=$($TO lxc-attach -P /var/lib/waydroid/lxc -n waydroid --clear-env -- \
			/system/bin/getprop sys.boot_completed 2>/dev/null | tr -d '\r\n ')
		[ "$b" = 1 ] && break
		sleep 5; i=$((i + 1))
	done
	echo "android_boot_completed=${b:-0} after_s=$((i * 5))"
	[ -e "$GATE" ] && echo "RESTORE=FAIL gate file still present" || echo "RESTORE=ok gate file gone"
	echo "android_gles=$(android_gles)"
	case "$(android_gles)" in
	*SwiftShader*) echo "RESTORE=FAIL Android still on SwiftShader" ;;
	*) echo "RESTORE=ok Android renderer is not SwiftShader" ;;
	esac
	exit 0
	;;
*) die "usage: $0 as-found|stopped|swiftshader|restore [seconds]" ;;
esac

# --- measurement ------------------------------------------------------------
# fresh libinput client => fresh 5-line warning window for this arm only
OFF=$(wc -c < "$LOG" 2>/dev/null || echo 0)
rc-service cheip-shell restart >/dev/null 2>&1
i=0
while [ $i -lt 20 ]; do
	sleep 1; i=$((i + 1))
	grep -q 'fps: fixed' "$LOG" && break
done
sleep 2

# input: the synthetic uinput device can be driven headlessly; otherwise the
# operator must tap/swipe on the panel for $SECS seconds (printed as DRIVE=manual).
DEV=$(grep -l 'cheip-drive-touch' /sys/class/input/event*/device/name 2>/dev/null | head -n 1)
if [ -n "$DEV" ]; then
	echo "DRIVE=uinput $(dirname "$DEV") - drive it for ${SECS}s now"
else
	echo "DRIVE=manual - tap and swipe the panel for ${SECS}s now (or attach a driver on event6)"
fi

# per-thread CPU: busybox ps has no tid/pcpu on this board, top -H does
top -H -b -n 2 -d "$SECS" 2>/dev/null | cpu_top
idle=$(top -b -n 1 2>/dev/null | awk '/^CPU:/ { for (i = 1; i <= NF; i++) if ($i ~ /idle/) { print $(i - 1); exit } }')
echo "system_idle_pct=${idle:-}"

echo "arm=$arm_label"
echo "container_before=$(echo "$before" | sed 's/ /|/g')"
echo "container_after=$(container_state | sed 's/ /|/g')"
echo "gate_file_before=$gate_before"
echo "gate_file_now=$( [ -e "$GATE" ] && echo present || echo absent )"
echo "android_gles=$(android_gles)"
echo "log_offset=$OFF"
parse "$LOG" "$OFF"
echo "arm_end=$arm_label"

if [ "$ARM" = swiftshader ]; then
	echo "NOTE: renderer is CPU for this arm - run '$0 restore' when done"
fi
