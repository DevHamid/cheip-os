#!/bin/sh
# t_2753c374 - wayne (Mi 6X, sdm660, Adreno 512) FemtoVG prefs plan.
# Goal: put the phone into a clean, reproducible FemtoVG baseline (the default
# renderer that shows the glyph bug) so the reproduce/capture/experiment cards
# (t_a12b67f9, t_3cba90cf, t_96e7c6a7, t_8dd0101b, t_8eb5e841) run against a
# known state, and Skia (the target) can later be A/B'd against it.
# Run as root on the phone (adb shell or ssh root@wayne). Busybox-sh safe.
# Written offline from source; executed when phone access returns.
set -u
LOG=/var/log/cheip-shell.log
SVC=cheip-shell

# 0. The shell runs as the non-root wheel user (cheip-shell.initd resolves it
#    the same way). Its renderer crash counter lives in /run/user/<uid>/.
U=$(getent group wheel | cut -d: -f4 | tr ',' '\n' | grep -v '^root$' | head -n1)
U=${U:-user}
UIDS=$(id -u "$U" 2>/dev/null || echo 10000)
RUNDIR=/run/user/$UIDS
export XDG_RUNTIME_DIR=$RUNDIR

# 1. Snapshot the current renderer prefs (rollback material), before any change.
TS=$(date +%Y%m%d-%H%M%S)
SNAP=/home/$U/renderer-prefs-$TS.tar.gz
tar -C / -czf "$SNAP" \
  var/lib/cheip/shell.env var/lib/cheip/renderer var/lib/cheip/gpu-ui-off \
  run/user/$UIDS/gpu-ui-fails run/user/$UIDS/gpu-ui-started 2>/dev/null
echo "snapshot: $SNAP"

# 2. Restore prefs to the repo-canonical default: the wayne device package's
#    shell.env, no renderer override, GPU enabled, crash counter cleared.
#    This also wipes any experiment residue a previous run left in shell.env
#    (FD_MESA_DEBUG, CHEIP_SHELL_BIN) so the baseline is deterministic.
cat > /var/lib/cheip/shell.env <<'CHEIPEOF'
# Xiaomi Mi 6X (wayne, SDM660, Adreno 512), read by
# /usr/libexec/cheip/cheip-session. The panel is a DSI connector on the msm DRM
# card, so the Lumia *-mdp backends do not apply here.
#
# Skia OpenGL (Ganesh on freedreno) when the shell has it: the same 8-byte
# renderer name check as devices/xiaomi-rolex/pkg/shell.env, where the porter
# measured 16.8 ms between frames (60 fps) against FemtoVG's ~30 ms at equal CPU
# time. On wayne FemtoVG also *misplaces glyphs* on freedreno - Store and
# Settings showed scrambled text with correct letter shapes, 2026-12-22 - so
# Skia is not only faster here, it is the renderer that draws text correctly.
#
# FemtoVG when the shell has no Skia, after one GPU failure, or when
# /var/lib/cheip/renderer says femtovg; the CPU renderer after two.
#
# The CPU renderer is a fallback, not a default: it draws text correctly but
# cannot fill 1080x2160 at the panel rate, and the log shows the input thread
# starving behind it (libinput: "event processing lagging behind by 22..158 ms").
# With the CPU renderer also keep SLINT_DRM_FLIP=1: without it the backend moves
# to a single on-screen buffer and writes dirty rectangles into the scanout,
# which tears while scrolling (display/swdisplay/dumbbuffer.rs present()).
#
# The Skia marker is the Skia renderer's start message: "skia-mdp", which
# cheip-session looks for, is not in an aarch64 binary as text (the 8-byte name
# is compared as one number).
_n=$(cat "$XDG_RUNTIME_DIR/gpu-ui-fails" 2>/dev/null || echo 0)
_r=$(cat /var/lib/cheip/renderer 2>/dev/null)
if [ -e /var/lib/cheip/gpu-ui-off ] || [ ! -e /dev/dri/renderD128 ] || [ "$_n" -ge 2 ]; then
    SLINT_BACKEND=linuxkms-software
    SLINT_DRM_FLIP=1
elif [ "$_n" -ge 1 ] || [ "$_r" = femtovg ] || ! grep -qa 'Using Skia OpenGL renderer' /usr/bin/cheip-shell 2>/dev/null; then
    SLINT_BACKEND=linuxkms-femtovg
else
    SLINT_BACKEND=linuxkms-skia-opengl
fi
unset CHEIP_FORCE_SW _n _r
export SLINT_BACKEND SLINT_DRM_FLIP
CHEIPEOF
chmod 644 /var/lib/cheip/shell.env
rm -f /var/lib/cheip/renderer /var/lib/cheip/gpu-ui-off
rm -f "$RUNDIR/gpu-ui-fails" "$RUNDIR/gpu-ui-started"

# 3. Spaced restart: the gpu-ui-planned marker makes the next start a PLANNED
#    restart (cheip-session resets the crash counter to 0 and removes the
#    marker), so the renderer is chosen by the prefs and not by a crash count.
touch "$RUNDIR/gpu-ui-planned" && chown "$U" "$RUNDIR/gpu-ui-planned"
rc-service "$SVC" restart
sleep 10

# 4. Confirm: the renderer now active is the LAST renderer/backend line in the
#    log (the log is append-only and the shell prints one per start).
lr=$(grep -E 'Using (FemtoVG|Skia) OpenGL renderer|Using Software renderer' "$LOG" 2>/dev/null | tail -n1)
lb=$(grep 'cheip-shell: backend' "$LOG" 2>/dev/null | tail -n1)
alive=$(pgrep -x cheip-shell >/dev/null && echo 1 || echo 0)
echo "last renderer: $lr"
echo "last backend : $lb"
echo "shell alive  : $alive"

fem=0
case "$lr" in *"Using FemtoVG OpenGL renderer"*) fem=1 ;; esac
case "$lb" in *linuxkms-femtovg*) ;; *) fem=0 ;; esac

# 5. If the restored default is not FemtoVG (the installed binary carries the
#    Skia marker, so the default is Skia - premise stale), force FemtoVG the
#    documented way (/var/lib/cheip/renderer=femtovg) and retry once.
if [ "$fem" -ne 1 ]; then
    echo "default renderer is not FemtoVG; forcing via /var/lib/cheip/renderer=femtovg"
    printf 'femtovg\n' > /var/lib/cheip/renderer
    chmod 644 /var/lib/cheip/renderer
    touch "$RUNDIR/gpu-ui-planned" && chown "$U" "$RUNDIR/gpu-ui-planned"
    rc-service "$SVC" restart
    sleep 10
    lr=$(grep -E 'Using (FemtoVG|Skia) OpenGL renderer|Using Software renderer' "$LOG" 2>/dev/null | tail -n1)
    lb=$(grep 'cheip-shell: backend' "$LOG" 2>/dev/null | tail -n1)
    alive=$(pgrep -x cheip-shell >/dev/null && echo 1 || echo 0)
    case "$lr" in *"Using FemtoVG OpenGL renderer"*) fem=1 ;; *) fem=0 ;; esac
    case "$lb" in *linuxkms-femtovg*) ;; *) fem=0 ;; esac
    echo "after force: last renderer=$lr last backend=$lb alive=$alive"
fi

# 6. Result / rollback.
if [ "$fem" -eq 1 ] && [ "$alive" -eq 1 ]; then
    echo "PASS: shell is on FemtoVG (backend linuxkms-femtovg, renderer GPU); prefs restored; snapshot at $SNAP"
    exit 0
fi
echo "FAIL: shell not confirmed on FemtoVG (renderer=$lr backend=$lb alive=$alive); rolling back"
tar -C / -xzf "$SNAP" 2>/dev/null
touch "$RUNDIR/gpu-ui-planned" && chown "$U" "$RUNDIR/gpu-ui-planned"
rc-service "$SVC" restart
exit 1
