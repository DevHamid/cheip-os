#!/bin/sh
# A/B FD_MESA_DEBUG on Adreno 512 (wayne), one variable per run.
#
# Why: on this A512 the freedreno 2D blitter silently ignores
# CP_BLIT(BLIT_OP_COPY) in Mesa 26.3.x (see
# devices/xiaomi-wayne/research/A512-MESA-FLAG-MATRIX.md).  FD_MESA_DEBUG=noblit
# routes copies around that path, so the flag matrix is the cheap way to find
# out which blit path the glyph dropouts actually come from.
#
# Runs ON the phone (root): it rewrites the env of the process that loads Mesa,
# restarts that process, and verifies the new environment through /proc, so a
# run cannot silently test the previous flag.
#
#   a512-fd-debug-ab.sh <shell|waydroid> <flags>   one run
#   a512-fd-debug-ab.sh <shell|waydroid> --revert  restore the newest backup
#   a512-fd-debug-ab.sh <shell|waydroid> --status  show what is live now
#
# <flags> is the FD_MESA_DEBUG value verbatim, e.g. noblit or noblit,inorder.
# Every run appends one row to /var/log/a512-fd-ab.log; the missing-letter
# count and the photo file name are added by hand (column 5 and 6) because
# nothing on this phone can capture the linuxkms scanout.
set -u

LOG=/var/log/a512-fd-ab.log
SHELL_ENV=/var/lib/cheip/shell.env
WD_LXC=/var/lib/waydroid/lxc/waydroid/config
TS=$(date -u +%Y%m%dT%H%M%SZ)

die() { echo "FAIL: $*" >&2; exit 1; }
say() { echo "== $*"; }

[ $# -ge 2 ] || die "usage: $0 <shell|waydroid> <flags|--revert|--status>"
target=$1
arg=$2

[ "$(id -u)" = 0 ] || die "must run as root (writes $SHELL_ENV / $WD_LXC)"

# --------------------------------------------------------------------------
# shell target: cheip-shell, started by cheip-session which sources shell.env
# --------------------------------------------------------------------------
shell_live_env() {
    pid=$(pidof cheip-shell 2>/dev/null | awk '{print $1}')
    [ -n "${pid:-}" ] || return 1
    tr '\0' '\n' < "/proc/$pid/environ" | grep '^FD_MESA_DEBUG=' || true
}

shell_restart() {
    # supervise-daemon respawns within ~2 s; sv is used when the service dir
    # exists, pkill otherwise (verified on this image, 2026-12-24).
    if [ -d /run/supervise/cheip-shell ] && command -v sv >/dev/null 2>&1; then
        sv restart cheip-shell >/dev/null 2>&1 || true
    else
        pkill -x cheip-shell 2>/dev/null || true
    fi
    i=0
    while [ $i -lt 20 ]; do
        sleep 1
        if pid=$(pidof cheip-shell 2>/dev/null); then
            # shellcheck disable=SC2086
            [ -n "$pid" ] && return 0
        fi
        i=$((i + 1))
    done
    return 1
}

shell_set() {
    want=$1
    [ -f "$SHELL_ENV" ] && cp -a "$SHELL_ENV" "$SHELL_ENV.bak-$TS" || : > "$SHELL_ENV"
    # drop every previous FD_MESA_DEBUG line, keep the rest of the file intact
    grep -v 'FD_MESA_DEBUG' "$SHELL_ENV" > "$SHELL_ENV.new" || :
    echo "export FD_MESA_DEBUG=$want" >> "$SHELL_ENV.new"
    mv "$SHELL_ENV.new" "$SHELL_ENV"
    shell_restart || die "cheip-shell did not come back within 20 s"
    live=$(shell_live_env)
    case "$live" in
        "FD_MESA_DEBUG=$want") say "live env OK: $live (pid $(pidof cheip-shell | awk '{print $1}'))" ;;
        *) die "shell.env has $want but the running process reports '${live:-<none>}'" ;;
    esac
}

# --------------------------------------------------------------------------
# waydroid target: the container gets its env from lxc.environment
# --------------------------------------------------------------------------
wd_live_env() {
    waydroid shell -- sh -c 'tr "\0" "\n" < /proc/1/environ' 2>/dev/null | grep '^FD_MESA_DEBUG=' || true
}

wd_set() {
    want=$1
    [ -f "$WD_LXC" ] || die "$WD_LXC not found - is waydroid installed?"
    cp -a "$WD_LXC" "$WD_LXC.bak-$TS"
    grep -v '^lxc.environment *= *FD_MESA_DEBUG' "$WD_LXC" > "$WD_LXC.new" || :
    echo "lxc.environment = FD_MESA_DEBUG=$want" >> "$WD_LXC.new"
    mv "$WD_LXC.new" "$WD_LXC"
    waydroid session stop >/dev/null 2>&1 || true
    sleep 3
    (waydroid session start >/dev/null 2>&1 &) || die "waydroid session start failed"
    i=0
    while [ $i -lt 60 ]; do
        sleep 2
        live=$(wd_live_env)
        if [ -n "$live" ]; then
            case "$live" in
                "FD_MESA_DEBUG=$want") say "container env OK: $live"; return 0 ;;
                *) die "container reports '$live', wanted $want" ;;
            esac
        fi
        i=$((i + 2))
    done
    die "container never came up with FD_MESA_DEBUG set (check: waydroid status)"
}

# --------------------------------------------------------------------------
revert() {
    case "$target" in
    shell)
        bak=$(ls -1t "$SHELL_ENV".bak-* 2>/dev/null | head -1)
        [ -n "${bak:-}" ] || die "no $SHELL_ENV.bak-* to restore"
        cp -a "$bak" "$SHELL_ENV" && say "restored $SHELL_ENV from $bak"
        shell_restart || die "cheip-shell did not come back within 20 s"
        say "live env now: $(shell_live_env)"
        ;;
    waydroid)
        bak=$(ls -1t "$WD_LXC".bak-* 2>/dev/null | head -1)
        [ -n "${bak:-}" ] || die "no $WD_LXC.bak-* to restore"
        cp -a "$bak" "$WD_LXC" && say "restored $WD_LXC from $bak"
        waydroid session stop >/dev/null 2>&1 || true
        say "restart the session to apply: waydroid session start"
        ;;
    *) die "unknown target '$target'" ;;
    esac
}

status() {
    case "$target" in
    shell)
        say "shell.env:"; grep 'FD_MESA_DEBUG' "$SHELL_ENV" 2>/dev/null || say "  (no FD_MESA_DEBUG in $SHELL_ENV)"
        say "running process: $(shell_live_env)"
        say "renderer: $(grep -a -m1 'renderer GPU\|renderer Software' /var/log/cheip-shell.log 2>/dev/null)"
        say "frames: $(cat /run/user/10000/cheip-frames.txt 2>/dev/null)"
        ;;
    waydroid)
        say "lxc config:"; grep 'FD_MESA_DEBUG' "$WD_LXC" 2>/dev/null || say "  (none)"
        say "container: $(wd_live_env)"
        ;;
    esac
}

case "$arg" in
--revert) revert; exit 0 ;;
--status) status; exit 0 ;;
esac

[ -f "$LOG" ] || echo "# ts target FD_MESA_DEBUG pid live_env fps missing_letters photo" > "$LOG"

case "$target" in
shell)
    shell_set "$arg"
    fps=$(cat /run/user/10000/cheip-frames.txt 2>/dev/null | tr '\n' ' ')
    printf '%s shell %s %s "%s" "%s" _ _\n' "$TS" "$arg" "$(pidof cheip-shell | awk '{print $1}')" "$(shell_live_env)" "$fps" >> "$LOG"
    say "frames: ${fps:-<no cheip-frames.txt>}"
    ;;
waydroid)
    wd_set "$arg"
    printf '%s waydroid %s - "%s" _ _ _\n' "$TS" "$arg" "$(wd_live_env)" >> "$LOG"
    ;;
*)
    die "unknown target '$target' (shell|waydroid)"
    ;;
esac

say "logged to $LOG - now: same screen, 30 s scroll, count missing letters,"
say "photo, then fill columns 6/7 of the last line."
case "$target" in
shell)    say "capture hint: nothing on this image can grab the linuxkms scanout; use a phone photo." ;;
waydroid) say "capture hint: waydroid shell screencap -p > /tmp/ab-$arg.png" ;;
esac
