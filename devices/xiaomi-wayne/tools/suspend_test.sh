#!/bin/sh
# Suspend/resume test harness for the wayne phone (Xiaomi Mi 6X).
#
# Without root it only reports what the kernel advertises (read-only):
#   /sys/power/state, /sys/power/mem_sleep, /sys/class/rtc/rtc0/wakealarm.
#
# With root it arms the RTC wakealarm, enters `mem` suspend, and after the
# wakealarm fires dumps suspend_stats and the last 200 dmesg lines to a log.
# Run it from a local console/serial, never over SSH: if the phone does not
# wake, it needs a physical power-button cycle.
#
# usage:
#   sh tools/suspend_test.sh                 # read-only capability report
#   sudo sh tools/suspend_test.sh [delay_s] [outdir]
#       delay_s  RTC wakealarm offset in seconds (default 60)
#       outdir   log directory (default /var/log/suspend-test)
#   The full dump is written to <outdir>/suspend-test-<timestamp>.log.

set -u

WAKE_SEC=${1:-60}
OUTDIR=${2:-/var/log/suspend-test}
STATE=/sys/power/state
MEM_SLEEP=/sys/power/mem_sleep
WAKEALARM=/sys/class/rtc/rtc0/wakealarm
STATS=/sys/kernel/debug/suspend_stats

read_one() { # read_one <file>
    if [ -r "$1" ]; then
        cat "$1" 2>/dev/null || printf 'unknown'
    else
        printf 'unavailable'
    fi
}

dump_stats() {
    if [ -r "$STATS" ]; then
        cat "$STATS"
    else
        echo "(suspend_stats not readable; is debugfs mounted?)"
    fi
}

if [ "$(id -u)" != "0" ]; then
    echo "suspend_test: not root, read-only capability report"
    echo "power_state=$(read_one "$STATE")"
    echo "mem_sleep=$(read_one "$MEM_SLEEP")"
    echo "wakealarm=$(read_one "$WAKEALARM")"
    echo "--- suspend_stats ---"
    dump_stats
    echo "suspend_test: run with sudo to arm the RTC wakealarm and suspend"
    exit 0
fi

case "$WAKE_SEC" in
    ''|*[!0-9]*|0)
        echo "suspend_test: delay_s must be a positive integer" >&2
        exit 1
        ;;
esac

state=$(read_one "$STATE")
case " $state " in
    *" mem "*) ;;
    *)
        echo "suspend_test: /sys/power/state has no 'mem' ($state)" >&2
        exit 1
        ;;
esac

if [ ! -r "$STATS" ]; then
    mount -t debugfs none /sys/kernel/debug 2>/dev/null || true
fi

mkdir -p "$OUTDIR" 2>/dev/null || {
    echo "suspend_test: cannot create $OUTDIR" >&2
    exit 1
}
TS=$(date +%Y%m%d-%H%M%S)
LOG="$OUTDIR/suspend-test-$TS.log"
{
    echo "suspend_test wayne $(uname -r) $TS"
    echo "power_state=$state"
    echo "mem_sleep=$(read_one "$MEM_SLEEP")"
    echo "--- suspend_stats before ---"
    dump_stats
    echo "--- uptime before ---"
    cat /proc/uptime
} > "$LOG"

# Arm the RTC alarm relative to the RTC's own clock, then enter suspend.
if [ ! -w "$WAKEALARM" ]; then
    echo "suspend_test: cannot write $WAKEALARM" >&2
    exit 1
fi
echo 0 > "$WAKEALARM" 2>/dev/null || true
if ! echo "+$WAKE_SEC" > "$WAKEALARM"; then
    echo "suspend_test: failed to set wakealarm (+$WAKE_SEC)" >&2
    exit 1
fi
alarm=$(cat "$WAKEALARM" 2>/dev/null || printf '')
if [ -z "$alarm" ] || [ "$alarm" = "0" ]; then
    echo "suspend_test: wakealarm is not armed after write" >&2
    exit 1
fi
echo "suspend_test: wakealarm=$alarm, entering mem suspend for ${WAKE_SEC}s" >&2

{
    echo "wakealarm=$alarm"
    echo "--- suspend ---"
    echo "echo mem > $STATE"
} >> "$LOG"

sync
start=$(date +%s)
if ! echo mem > "$STATE"; then
    echo "suspend_test: writing mem to $STATE failed" >&2
    echo "suspend_test: writing mem to $STATE failed" >> "$LOG"
    exit 1
fi
end=$(date +%s)

{
    echo "--- resumed after $((end - start))s wall ---"
    echo "--- uptime after ---"
    cat /proc/uptime
    echo "--- wakealarm after ---"
    cat "$WAKEALARM" 2>/dev/null || printf 'unavailable\n'
    echo "--- suspend_stats after ---"
    dump_stats
    echo "--- dmesg (last 200 lines) ---"
    dmesg 2>/dev/null | tail -n 200
} >> "$LOG"

echo "suspend_test: resumed, log written to $LOG"
cat "$LOG"
exit 0
