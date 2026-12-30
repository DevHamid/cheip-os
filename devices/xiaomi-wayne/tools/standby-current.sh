#!/bin/sh
# Standby-current measurement for wayne (Xiaomi Mi 6X).
#
# Measures battery current while the phone sits idle with the screen off
# and the charger unplugged, to quantify what idle/sleep actually costs.
#
# Preconditions (set up by hand before running; the script only checks
# what it can see in sysfs):
#   * root shell on the phone,
#   * screen off (bl_power=4 on the backlight device, /run/cheip-screen-off;
#     the backlight path is board-specific so the script does not touch it),
#   * charger unplugged (pm660-charger/online = 0; the script refuses to
#     start otherwise — charging current would hide the drain),
#   * qcom-battery present (kernel/config-additions enables
#     CONFIG_BATTERY_PMI8998_FG; without it only the charger's current_now
#     exists and there is nothing to measure).
#
# usage: sh devices/xiaomi-wayne/tools/standby-current.sh [outdir]
#   outdir  directory for the log; default /var/log/standby-current
#           (created if missing)
#
# It samples /sys/class/power_supply/qcom-battery/current_now every 30 s
# for 10 min (20 samples) and writes one log line per sample:
#   epoch_s  elapsed_s  current_now_uA  voltage_now_uV  capacity_pct
# suspend_stats and /proc/uptime are logged before and after the run, so a
# suspend that was attempted (or blocked by a wedged device) shows up in
# the log, and min / max / average current are printed at the end.
#
# This script only measures. It does not attempt suspend: on the current
# image /sys/power/mem_sleep shows [s2idle] with no `deep`, so the
# suspend/resume proof is a separate live-card step — see SUSPEND.md for
# the exact commands (RTC wakealarm, echo mem, suspend_stats).

set -u

INTERVAL=30
SAMPLES=20
SUPPLY=/sys/class/power_supply/qcom-battery
CHARGER=/sys/class/power_supply/pm660-charger
OUTDIR=${1:-/var/log/standby-current}

[ "$(id -u)" = "0" ] || {
    echo "standby-current: must run as root" >&2
    exit 1
}

get() { # get <file> <default-if-missing>
    if [ -r "$1" ]; then
        cat "$1" 2>/dev/null || printf '%s' "$2"
    else
        printf '%s' "$2"
    fi
}

mkdir -p "$OUTDIR" || {
    echo "standby-current: cannot create $OUTDIR" >&2
    exit 1
}

TS=$(date +%Y%m%d-%H%M%S)
LOG="$OUTDIR/standby-current-$TS.log"

online=$(get "$CHARGER/online" unknown)
if [ "$online" = "1" ]; then
    echo "standby-current: charger is plugged in (pm660-charger/online=1);" \
         "unplug it first" >&2
    exit 1
fi

{
    echo "standby-current wayne $(uname -r) $TS"
    echo "interval_s=$INTERVAL samples=$SAMPLES supply=$SUPPLY"
    echo "mem_sleep=$(get /sys/power/mem_sleep unknown)"
    echo "charger_online=$online"
    echo "battery_present=$(get "$SUPPLY/present" unknown)"
    echo "--- suspend_stats before ---"
    cat /sys/kernel/debug/suspend_stats 2>/dev/null \
        || echo "(debugfs/suspend_stats not readable)"
    echo "--- uptime before ---"
    cat /proc/uptime
    echo "--- samples (epoch_s elapsed_s current_now_uA voltage_now_uV capacity_pct) ---"
} > "$LOG"

i=0
while [ "$i" -lt "$SAMPLES" ]; do
    elapsed=$((i * INTERVAL))
    cur=$(get "$SUPPLY/current_now" NA)
    volt=$(get "$SUPPLY/voltage_now" NA)
    cap=$(get "$SUPPLY/capacity" NA)
    echo "$(date +%s) $elapsed $cur $volt $cap" >> "$LOG"
    i=$((i + 1))
    if [ "$i" -lt "$SAMPLES" ]; then
        sleep "$INTERVAL"
    fi
done

{
    echo "--- samples done ---"
    echo "--- uptime after ---"
    cat /proc/uptime
    echo "--- suspend_stats after ---"
    cat /sys/kernel/debug/suspend_stats 2>/dev/null \
        || echo "(debugfs/suspend_stats not readable)"
} >> "$LOG"

awk '
    $3 != "NA" {
        cur = $3 + 0
        if (n == 0 || cur < lo) lo = cur
        if (n == 0 || cur > hi) hi = cur
        sum += cur; n++
    }
    END {
        if (n == 0) {
            print "standby-current: no usable current_now samples" > "/dev/stderr"
            exit 1
        }
        printf "standby-current: %d samples, current_now uA min=%d max=%d avg=%.1f\n", n, lo, hi, sum / n
    }
' "$LOG"

exit 0
