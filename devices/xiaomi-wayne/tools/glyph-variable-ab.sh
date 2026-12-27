#!/bin/sh
# glyph-variable-ab.sh - one variable per run for the wayne garbled-text matrix.
#
# Matrix and rationale: devices/xiaomi-wayne/research/GLYPH-EXPERIMENT-MATRIX.md
#
# Runs ON the phone as root. Each run changes exactly ONE thing in
# /var/lib/cheip/shell.env (plus the renderer marker for `renderer`, or the
# test binary for `binary`), restarts cheip-shell, and then proves the value
# through /proc/<pid>/environ so a run can never silently test the previous
# setting. Every run appends one row to /var/log/glyph-matrix.log; the last two
# columns (screenshot / panel photo + verdict) are filled in by the person
# looking at the phone - nothing on this image can capture the linuxkms panel.
#
#   glyph-variable-ab.sh clear                 baseline: no experiment variable
#   glyph-variable-ab.sh scale <factor>        SLINT_SCALE_FACTOR (e.g. 2, 3, 2.625)
#   glyph-variable-ab.sh font <file.ttf>       SLINT_DEFAULT_FONT (fallback face)
#   glyph-variable-ab.sh nowait 1              CHEIP_SKIA_NO_GLFINISH=1 (fence wait off)
#   glyph-variable-ab.sh renderer <femtovg|skia>   /var/lib/cheip/renderer marker
#   glyph-variable-ab.sh binary <path> [md5]   stage a CI shell as CHEIP_SHELL_BIN
#   glyph-variable-ab.sh --status              what is live now (no change)
#   glyph-variable-ab.sh --revert              restore the pre-matrix state
#
# --revert restores shell.env, the renderer marker and ~/.config/cheip/display-size
# from /var/lib/cheip/glyph-ab-backup/orig (taken once, before the first run),
# removes the staged test binary and its one-try-per-boot marker, and restarts
# the shell.
set -u

LOG=/var/log/glyph-matrix.log
SHELL_ENV=/var/lib/cheip/shell.env
RENDERER_FILE=/var/lib/cheip/renderer
TEST_BIN=/var/lib/cheip/cheip-shell-test
BAK=/var/lib/cheip/glyph-ab-backup
TS=$(date -u +%Y%m%dT%H%M%SZ)

die() { echo "FAIL: $*" >&2; exit 1; }
say() { echo "== $*"; }

[ $# -ge 1 ] || die "usage: $0 <clear|scale|font|nowait|renderer|binary> <value> | --status | --revert"
[ "$(id -u)" = 0 ] || die "must run as root (writes $SHELL_ENV and $RENDERER_FILE)"

pid_of() { pidof cheip-shell 2>/dev/null | awk '{print $1}'; }

live_env() {
    p=$(pid_of)
    [ -n "${p:-}" ] || return 0
    tr '\0' '\n' < "/proc/$p/environ" 2>/dev/null
}

live_get() {  # $1 = var name, on the running shell
    p=$(pid_of)
    [ -n "${p:-}" ] || return 1
    tr '\0' '\n' < "/proc/$p/environ" 2>/dev/null | sed -n "s/^$1=//p" | head -1
}

shell_home() {
    h=$(live_get HOME)
    [ -n "${h:-}" ] || h=/home/cheip
    echo "$h"
}

rt_dir() {
    d=$(live_get XDG_RUNTIME_DIR)
    [ -n "${d:-}" ] || d=/run/user/10000
    echo "$d"
}

ds_file() { echo "$(shell_home)/.config/cheip/display-size"; }

shell_restart() {
    old=$(pid_of)
    if [ -d /run/supervise/cheip-shell ] && command -v sv >/dev/null 2>&1; then
        sv restart cheip-shell >/dev/null 2>&1 || true
    else
        pkill -x cheip-shell 2>/dev/null || true
    fi
    i=0
    while [ $i -lt 25 ]; do
        sleep 1
        new=$(pid_of)
        if [ -n "${new:-}" ] && [ "$new" != "${old:-}" ]; then
            return 0
        fi
        i=$((i + 1))
    done
    return 1
}

backup_orig() {  # taken once, before the first run of the sweep
    [ -d "$BAK/orig" ] && return 0
    mkdir -p "$BAK/orig"
    if [ -f "$SHELL_ENV" ]; then cp -a "$SHELL_ENV" "$BAK/orig/shell.env"; else : > "$BAK/orig/shell.env.absent"; fi
    if [ -f "$RENDERER_FILE" ]; then cp -a "$RENDERER_FILE" "$BAK/orig/renderer"; else : > "$BAK/orig/renderer.absent"; fi
    f=$(ds_file)
    if [ -f "$f" ]; then cp -a "$f" "$BAK/orig/display-size"; else : > "$BAK/orig/display-size.absent"; fi
    say "pre-matrix backup taken in $BAK/orig"
}

strip_vars() {  # drop experiment lines, keep the rest of shell.env byte for byte
    grep -Ev '^[[:space:]]*(export[[:space:]]+)?(SLINT_SCALE_FACTOR|SLINT_DEFAULT_FONT|CHEIP_SKIA_NO_GLFINISH|CHEIP_SHELL_BIN)=' \
        "$SHELL_ENV" > "$SHELL_ENV.new" || : > "$SHELL_ENV.new"
}

# ---------------------------------------------------------------------------
# status / revert
# ---------------------------------------------------------------------------
status() {
    p=$(pid_of)
    say "shell pid: ${p:-<not running>}"
    [ -n "${p:-}" ] || exit 0
    say "exe: $(readlink -f "/proc/$p/exe" 2>/dev/null)  md5 $(md5sum /usr/bin/cheip-shell 2>/dev/null | awk '{print $1}')"
    say "mesa: $(apk info -v 2>/dev/null | grep '^mesa' | sort | tr '\n' ' ')"
    say "live env: $(live_env | grep -E '^(SLINT_BACKEND|SLINT_SCALE_FACTOR|SLINT_DEFAULT_FONT|CHEIP_SKIA_NO_GLFINISH|CHEIP_SHELL_BIN|FD_MESA_DEBUG)=' | tr '\n' ' ')"
    say "display-size: $(cat "$(ds_file)" 2>/dev/null || echo '<absent>')"
    say "renderer marker: $(cat "$RENDERER_FILE" 2>/dev/null || echo '<absent>')"
    say "log: $(grep -aE 'Using .* renderer|backend linuxkms|renderer GPU|renderer Software' /var/log/cheip-shell.log 2>/dev/null | tail -2 | tr '\n' '|')"
}

revert() {
    d="$BAK/orig"
    [ -d "$d" ] || die "no $d to restore"
    if [ -f "$d/shell.env" ]; then cp -a "$d/shell.env" "$SHELL_ENV"; else rm -f "$SHELL_ENV"; fi
    if [ -f "$d/renderer" ]; then cp -a "$d/renderer" "$RENDERER_FILE"; else rm -f "$RENDERER_FILE"; fi
    f=$(ds_file); mkdir -p "$(dirname "$f")"
    if [ -f "$d/display-size" ]; then cp -a "$d/display-size" "$f"; else rm -f "$f"; fi
    rm -f "$TEST_BIN" "$(rt_dir)/test-shell-tried"
    shell_restart || die "cheip-shell did not come back within 25 s"
    say "restored pre-matrix state; live env now: $(live_env | grep -E '^(SLINT_BACKEND|SLINT_SCALE_FACTOR|SLINT_DEFAULT_FONT|CHEIP_SKIA_NO_GLFINISH|CHEIP_SHELL_BIN)=' | tr '\n' ' ')"
}

# ---------------------------------------------------------------------------
# entry
# ---------------------------------------------------------------------------
mode=$1
arg=${2:-}

case "$mode" in
--status) status; exit 0 ;;
--revert) revert; exit 0 ;;
clear|scale|font|nowait|renderer|binary) ;;
*) die "unknown run '$mode' (clear|scale|font|nowait|renderer|binary|--status|--revert)" ;;
esac

backup_orig

# Value checks before touching anything.
case "$mode" in
scale)    echo "$arg" | grep -Eq '^[0-9]+(\.[0-9]+)?$' || die "scale needs a number (0.5..8), got '$arg'" ;;
font)     [ -n "$arg" ] && [ -r "$arg" ] || die "font needs a readable .ttf path, got '$arg'" ;;
nowait)   [ "${arg:-1}" = 1 ] || die "nowait takes 1 (or use 'clear' to drop it)" ;;
renderer) [ "$arg" = femtovg ] || [ "$arg" = skia ] || die "renderer takes femtovg or skia" ;;
binary)   [ -n "$arg" ] && [ -f "$arg" ] || die "binary needs the path of the staged shell binary" ;;
esac

# -- display-size is forced to 1 for the whole sweep: display_size_env() would
# otherwise multiply the factor by 0.875 / 1.08 (controller.rs:3021-3027).
f=$(ds_file)
ds_before=$(cat "$f" 2>/dev/null || echo absent)
mkdir -p "$(dirname "$f")"
echo 1 > "$f"

# -- the single variable ----------------------------------------------------
export_line=
case "$mode" in
scale)    export_line="export SLINT_SCALE_FACTOR=$arg" ;;
font)     export_line="export SLINT_DEFAULT_FONT=$arg" ;;
nowait)   export_line="export CHEIP_SKIA_NO_GLFINISH=1" ;;
binary)
    want_md5=${3:-}
    got_md5=$(md5sum "$arg" | awk '{print $1}')
    if [ -n "$want_md5" ] && [ "$want_md5" != "$got_md5" ]; then
        die "md5 mismatch for $arg: got $got_md5, wanted $want_md5"
    fi
    cp "$arg" "$TEST_BIN.new" || die "cannot copy $arg"
    mv "$TEST_BIN.new" "$TEST_BIN" && chmod 755 "$TEST_BIN" || die "cannot install $TEST_BIN"
    [ "$(md5sum "$TEST_BIN" | awk '{print $1}')" = "$got_md5" ] || die "copy of $TEST_BIN is corrupt"
    rm -f "$(rt_dir)/test-shell-tried"   # cheip-session tries it once per boot
    export_line="export CHEIP_SHELL_BIN=$TEST_BIN"
    ;;
esac

if [ "$mode" = renderer ]; then
    if [ "$arg" = femtovg ]; then echo femtovg > "$RENDERER_FILE"; else rm -f "$RENDERER_FILE"; fi
else
    rm -f "$RENDERER_FILE"   # keep the shipped Skia default for every non-renderer run
fi

strip_vars
[ -n "$export_line" ] && echo "$export_line" >> "$SHELL_ENV.new"
mv "$SHELL_ENV.new" "$SHELL_ENV"

shell_restart || die "cheip-shell did not come back within 25 s"
p=$(pid_of)

# -- prove the running process has exactly this one variable -----------------
case "$mode" in
scale)    exp="SLINT_SCALE_FACTOR=$arg" ;;
font)     exp="SLINT_DEFAULT_FONT=$arg" ;;
nowait)   exp="CHEIP_SKIA_NO_GLFINISH=1" ;;
renderer) exp="SLINT_BACKEND=linuxkms-femtovg" ;;
binary)   exp="CHEIP_SHELL_BIN=$TEST_BIN" ;;
clear)    exp="" ;;
esac

live_all=$(live_env | grep -E '^(SLINT_BACKEND|SLINT_SCALE_FACTOR|SLINT_DEFAULT_FONT|CHEIP_SKIA_NO_GLFINISH|CHEIP_SHELL_BIN|FD_MESA_DEBUG)=' | tr '\n' ' ')
if [ "$mode" = renderer ] && [ "$arg" = femtovg ]; then
    echo "$live_all" | grep -q 'SLINT_BACKEND=linuxkms-femtovg' || die "asked for femtovg but live env is: ${live_all:-<none>}"
elif [ "$mode" = renderer ]; then
    echo "$live_all" | grep -q 'SLINT_BACKEND=linuxkms-skia-opengl' || die "asked for skia but live env is: ${live_all:-<none>}"
elif [ "$mode" = clear ]; then
    echo "$live_all" | grep -Eq '(SLINT_SCALE_FACTOR|SLINT_DEFAULT_FONT|CHEIP_SKIA_NO_GLFINISH|CHEIP_SHELL_BIN)=' \
        && die "clear run still has an experiment variable live: $live_all"
elif [ "$mode" = binary ]; then
    [ "$(readlink -f "/proc/$p/exe" 2>/dev/null)" = "$TEST_BIN" ] || die "shell is not running $TEST_BIN: $(readlink -f "/proc/$p/exe" 2>/dev/null)"
else
    echo "$live_all" | grep -q -- "$exp" || die "shell.env asked for '$exp' but the running process reports: ${live_all:-<none>}"
fi

# -- record -----------------------------------------------------------------
mesa=$(apk info -v 2>/dev/null | grep '^mesa' | sort | tr '\n' ' ')
md5=$(md5sum /usr/bin/cheip-shell 2>/dev/null | awk '{print $1}')
exe=$(readlink -f "/proc/$p/exe" 2>/dev/null)
logline=$(grep -aE 'Using .* renderer|backend linuxkms|renderer GPU|renderer Software' /var/log/cheip-shell.log 2>/dev/null | tail -2 | tr '\n' '|')
shot=$(ls -1t "$(shell_home)"/Pictures/Screenshots/Screenshot_*.png 2>/dev/null | head -1)

[ -f "$LOG" ] || echo "# ts mode value pid exe_md5 mesa live_env ds_before log_lines screenshot  | fill: screenshot_ok panel_ok strings verdict" > "$LOG"
printf '%s %s %s %s %s "%s" "%s" "%s" "%s" "%s"  | _ _ _ _\n' \
    "$TS" "$mode" "${arg:--}" "$p" "$md5" "$mesa" "$live_all" "$ds_before" "$logline" "${shot:--}" >> "$LOG"

say "run logged: $mode ${arg:-} (pid $p)"
say "live env: ${live_all:-<no experiment variable>}"
say "log lines: ${logline:-<none>}"
say "screenshot: ${shot:--}"
say "now on the phone: open Settings > About phone and Notes, scroll 10 s;"
say "  take a take_snapshot screenshot and a photo of the panel on the same page;"
say "  append the two booleans + affected strings to the last row of $LOG"
say "  and copy the row into the table in research/GLYPH-EXPERIMENT-MATRIX.md."
[ "$ds_before" != 1 ] && say "note: display-size was '$ds_before', forced to 1 for this sweep (restored by --revert)"
exit 0
