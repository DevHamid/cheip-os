#!/bin/sh
# a512-fd-debug-ab.sh - one FD_MESA_DEBUG variable per invocation, verified on the
# live process, for the Adreno 512 (freedreno a5xx, "FD512") glyph-dropout matrix.
#
# Protocol + result table: devices/xiaomi-wayne/research/A512-MESA-FLAG-MATRIX.md
#
# Runs ON THE PHONE as root (it edits /var/lib/cheip/shell.env, restarts
# cheip-shell and reads /proc/<pid>/environ, which is root-only for cheip):
#
#   a512-fd-debug-ab.sh shell noblit          # one flag set, one restart
#   a512-fd-debug-ab.sh shell inorder,gmem
#   a512-fd-debug-ab.sh shell --revert        # control: no FD_MESA_DEBUG at all
#   a512-fd-debug-ab.sh shell --status        # live env + renderer + frames, no change
#   a512-fd-debug-ab.sh waydroid noblit       # Android layer (lxc.environment)
#   a512-fd-debug-ab.sh capture <label>       # 30 s scroll + screenshot of the screen
#
# The shell target is the one the 9-row matrix uses. It refuses to continue if the
# restarted process does not carry the requested flag, so a run can never silently
# re-measure the previous flag (a stale shell.env is the normal way that happens:
# cheip-session also honours /var/lib/cheip/renderer and gpu-ui-off).
#
# `capture` needs the long-lived uinput driver (scripts/gesture-driver.py) running
# as root and the shell restarted after it started, otherwise the shell never
# enumerates the virtual touchscreen and no screenshot key sequence is delivered.

set -u
TARGET=${1:-}
ARG=${2:-}

SHELL_ENV=/var/lib/cheip/shell.env
LOG=/var/log/cheip-shell.log
ABLOG=/var/log/a512-fd-ab.log
FRAMES=/run/user/10000/cheip-frames.txt
WD_CONF=/var/lib/waydroid/lxc/waydroid/config
GEST=/tmp/gestures.cmd
BL=/sys/class/backlight/backlight/bl_power
SHOTS=/home/cheip/Pictures/Screenshots

die() { echo "a512-fd-ab: $*" >&2; exit 1; }

need_root() {
    [ "$(id -u)" = 0 ] || die "must run as root on the phone (reads /proc/<pid>/environ, edits $SHELL_ENV)"
}

shell_pid() { pgrep -f /usr/bin/cheip-shell | head -1; }

env_has_flag() { # <pid> <flags> -> 0 if FD_MESA_DEBUG=<flags> is in the process env
    [ -r "/proc/$1/environ" ] || return 2
    tr '\0' '\n' < "/proc/$1/environ" | grep -qx "FD_MESA_DEBUG=$2"
}

env_has_any() { # <pid> -> 0 if FD_MESA_DEBUG is set at all
    tr '\0' '\n' < "/proc/$1/environ" | grep -q '^FD_MESA_DEBUG='
}

renderer_line() { # last backend line written since the log offset in $1
    if [ -n "${1:-}" ]; then
        tail -c +"$1" "$LOG" 2>/dev/null | grep -a 'backend linuxkms' | tail -1
    else
        grep -a 'backend linuxkms' "$LOG" 2>/dev/null | tail -1
    fi
}

using_line() {
    if [ -n "${1:-}" ]; then
        tail -c +"$1" "$LOG" 2>/dev/null | grep -a 'Using .* renderer' | tail -1
    else
        grep -a 'Using .* renderer' "$LOG" 2>/dev/null | tail -1
    fi
}

row() { # target flags pid renderer frames
    printf '%s | %s | %s | pid=%s | %s | %s\n' \
        "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "${2:-<none>}" "${3:--}" "${4:-?}" "${5:-?}" \
        >> "$ABLOG"
}

do_status() {
    P=$(shell_pid)
    echo "shell.env      : $SHELL_ENV"
    sed -n '1,40p' "$SHELL_ENV" 2>/dev/null | sed 's/^/  /'
    echo "gpu-ui-off     : $([ -e /var/lib/cheip/gpu-ui-off ] && echo PRESENT || echo absent)"
    echo "renderer file  : $(cat /var/lib/cheip/renderer 2>/dev/null || echo absent)"
    echo "shell pid      : ${P:-not running}"
    if [ -n "${P:-}" ]; then
        echo "live FD_MESA_DEBUG: $(tr '\0' '\n' < /proc/$P/environ 2>/dev/null | sed -n 's/^FD_MESA_DEBUG=//p' | head -1 || true)"
    fi
    echo "renderer       : $(renderer_line)"
    echo "using          : $(using_line)"
    echo "frames         : $(cat $FRAMES 2>/dev/null || echo '<no file>')"
    echo "backlight      : bl_power=$(cat $BL 2>/dev/null || echo '?')  fb0/blank=$(cat /sys/class/graphics/fb0/blank 2>/dev/null || echo '?')"
    echo "ab log tail    :"
    tail -3 "$ABLOG" 2>/dev/null | sed 's/^/  /'
}

do_shell() { # <flags|--revert>
    FLAGS=$1
    [ -f "$SHELL_ENV" ] || die "$SHELL_ENV missing - is this the cheip image?"
    BAK="$SHELL_ENV.bak-$(date +%Y%m%d-%H%M%S)"
    cp -a "$SHELL_ENV" "$BAK" || die "backup failed"

    # drop any previous FD_MESA_DEBUG, then append the one under test
    TMP=$(mktemp /tmp/shell.env.XXXXXX) || die "mktemp failed"
    grep -v '^[[:space:]]*\(export[[:space:]]\+\)\?FD_MESA_DEBUG=' "$SHELL_ENV" > "$TMP"
    if [ "$FLAGS" != "--revert" ]; then
        printf 'export FD_MESA_DEBUG=%s\n' "$FLAGS" >> "$TMP"
    fi
    cat "$TMP" > "$SHELL_ENV" || die "write $SHELL_ENV failed"
    rm -f "$TMP"
    chmod 644 "$SHELL_ENV"

    BEFORE=$(shell_pid)
    OFF=$(( $(stat -c %s "$LOG" 2>/dev/null || echo 0) + 1 ))
    # Mark the restart as planned so cheip-session's crash-fail counter does not
    # increment across our rapid row-to-row restarts (which would force the
    # software renderer and invalidate every row). gpu-ui-planned resets n=0 in
    # cheip-session lines 60-63 / 84-87.
    touch /run/user/10000/gpu-ui-planned 2>/dev/null || true
    echo "gpu-ui-fails-before: $(cat /run/user/10000/gpu-ui-fails 2>/dev/null || echo -)"
    rc-service cheip-shell restart >/dev/null 2>&1 || die "rc-service cheip-shell restart failed"

    P=""; i=0
    while [ $i -lt 40 ]; do
        P=$(shell_pid)
        if [ -n "$P" ] && [ "$P" != "$BEFORE" ] && [ -r "/proc/$P/environ" ]; then break; fi
        sleep 0.5; i=$((i + 1))
    done
    [ -n "${P:-}" ] || die "cheip-shell did not come back after restart (backup: $BAK)"

    if [ "$FLAGS" = "--revert" ]; then
        if env_has_any "$P"; then
            die "REFUSING: FD_MESA_DEBUG is still in the live env after --revert (pid $P, backup $BAK)"
        fi
        echo "verified: no FD_MESA_DEBUG in /proc/$P/environ (control run)"
    else
        # cheip-session sources shell.env and exports FD_MESA_DEBUG before
        # exec'ing cheip-shell, so once the new pid is up its environ should
        # already carry the flag. Re-detect the pid each iteration (supervise-daemon
        # may respawn with a new pid) and retry briefly to absorb any race.
        OK=0; i=0
        while [ $i -lt 80 ]; do
            NP=$(shell_pid)
            if [ -n "$NP" ] && [ "$NP" != "$BEFORE" ] && env_has_flag "$NP" "$FLAGS"; then
                P=$NP; OK=1; break
            fi
            sleep 0.25; i=$((i + 1))
        done
        case $OK in
            1) echo "verified: /proc/$P/environ carries FD_MESA_DEBUG=$FLAGS" ;;
            *) die "REFUSING: no cheip-shell pid carries FD_MESA_DEBUG=$FLAGS after restart (backup $BAK); check $SHELL_ENV and that cheip-session did not override the renderer" ;;
        esac
    fi

    # a second is not enough for the first frame; the renderer line is written at start
    sleep 3
    REND=$(renderer_line "$OFF")
    USING=$(using_line "$OFF")
    [ -n "$REND" ] || REND="<no backend line since restart>"
    echo "renderer : $REND"
    [ -n "$USING" ] && echo "using    : $USING"
    echo "frames   : $(cat $FRAMES 2>/dev/null || echo '<no file>')"
    echo "backup   : $BAK"
    row shell "$([ "$FLAGS" = "--revert" ] && echo none || echo "$FLAGS")" "$P" "$REND" "$(cat $FRAMES 2>/dev/null | tr -s ' ' | cut -c1-60)"
}

do_waydroid() { # <flags|--revert>
    FLAGS=$1
    [ -f "$WD_CONF" ] || die "$WD_CONF missing - Waydroid not initialised"
    BAK="$WD_CONF.bak-$(date +%Y%m%d-%H%M%S)"
    cp -a "$WD_CONF" "$BAK" || die "backup failed"
    TMP=$(mktemp /tmp/wdcfg.XXXXXX) || die "mktemp failed"
    grep -v '^[[:space:]]*lxc\.environment[[:space:]]*=[[:space:]]*FD_MESA_DEBUG=' "$WD_CONF" > "$TMP"
    if [ "$FLAGS" != "--revert" ]; then
        printf 'lxc.environment = FD_MESA_DEBUG=%s\n' "$FLAGS" >> "$TMP"
    fi
    cat "$TMP" > "$WD_CONF"; rm -f "$TMP"

    rc-service waydroid-container restart >/dev/null 2>&1 || die "waydroid-container restart failed"
    sleep 5
    if command -v lxc-attach >/dev/null 2>&1; then
        LIVE=$(lxc-attach -P /var/lib/waydroid/lxc -n waydroid -- cat /proc/1/environ 2>/dev/null | tr '\0' '\n' | sed -n 's/^FD_MESA_DEBUG=//p' | head -1)
    else
        die "lxc-attach missing; cannot verify the container env"
    fi
    if [ "$FLAGS" = "--revert" ]; then
        [ -z "$LIVE" ] || die "REFUSING: container /proc/1/environ still has FD_MESA_DEBUG=$LIVE"
        echo "verified: no FD_MESA_DEBUG inside the container"
    else
        [ "$LIVE" = "$FLAGS" ] || die "REFUSING: container /proc/1/environ has '${LIVE:-<unset>}', wanted $FLAGS (a session restart may be needed: waydroid session stop/start)"
        echo "verified: container /proc/1/environ carries FD_MESA_DEBUG=$FLAGS"
    fi
    row waydroid "$([ "$FLAGS" = "--revert" ] && echo none || echo "$FLAGS")" "-" "android" "-"
}

do_capture() { # <label>
    LBL=${1:-run}
    [ -w "$GEST" ] || die "$GEST not writable - is the uinput driver running as root?"
    [ "$(cat $BL 2>/dev/null)" = 0 ] || { echo power >> "$GEST"; sleep 3; }
    [ "$(cat $BL 2>/dev/null)" = 0 ] || die "panel still off (bl_power=$(cat $BL))"
    echo "swipe 540 1900 540 600 500" >> "$GEST"   # lock screen -> home
    sleep 2
    echo "shot" >> "$GEST"; sleep 4
    FIRST=$(ls -t $SHOTS 2>/dev/null | head -1)
    # 30 s of scrolling: one slow drag every 2.5 s, top -> bottom, repeated
    i=0
    while [ $i -lt 12 ]; do
        echo "swipe 540 1700 540 700 900" >> "$GEST"
        sleep 2.5
        i=$((i + 1))
    done
    echo "shot" >> "$GEST"; sleep 4
    LAST=$(ls -t $SHOTS 2>/dev/null | head -1)
    echo "capture: label=$LBL first=$FIRST last=$LAST dir=$SHOTS"
    ls -t $SHOTS 2>/dev/null | head -3
}

case "$TARGET" in
    shell)
        need_root
        case "$ARG" in
            --status) do_status ;;
            --revert|"") [ -n "$ARG" ] || die "usage: $0 shell <flags> | shell --revert | shell --status"; do_shell "$ARG" ;;
            *) do_shell "$ARG" ;;
        esac ;;
    waydroid)
        need_root
        case "$ARG" in
            --status) die "waydroid --status: use 'waydroid shell status' or read $WD_CONF" ;;
            "") die "usage: $0 waydroid <flags> | waydroid --revert" ;;
            *) do_waydroid "$ARG" ;;
        esac ;;
    capture) need_root; do_capture "${ARG:-run}" ;;
    ""|-h|--help) sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//' ;;
    *) die "unknown target '$TARGET' (shell | waydroid | capture)" ;;
esac
