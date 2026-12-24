#!/bin/sh
# perf-frames.sh - measure the cheip shell's frame pacing on wayne (1080x2160, 60 Hz)
#
# Prints, for one scripted animation run:
#   - the shell's own render stats (the file the "Skia - N fps - cpu N ms" overlay parses)
#   - per-frame presentation intervals from the DRM vblank tracepoint: p50/p95/p99,
#     max, and how many frames missed the 16.7 ms panel period
#   - GPU / CPU clocks sampled every 100 ms so a clock ramp can be lined up with the frames
#
# Runs on the phone as root (tracefs and /tmp/gestures.cmd need it), driven over
# wayne-connect.sh:
#   b64=$(base64 -w0 perf-frames.sh)
#   wayne-connect.sh ssh "echo $b64 | base64 -d > /tmp/perf-frames.sh; sh /tmp/perf-frames.sh <label>"
#
# Needs the long-lived uinput driver (scripts/gesture-driver.py) running as root and
# the shell restarted once after it started, otherwise the shell never sees the
# virtual touchscreen. /tmp/gestures.cmd is written by this script.
#
# The animations used are the ones the home screen actually has: the quick-settings
# sheet pulled down and pushed up (a full-screen sheet over the wallpaper) and an
# unlock swipe. A page-turn swipe is NOT usable: with 4 apps and 4 dock icons the
# home screen has pages = 1, so there is nothing to turn.

LABEL=${1:-run}
CYCLES=${2:-3}
GEST=/tmp/gestures.cmd
FRAMES=/run/user/10000/cheip-frames.txt
TRACE=/sys/kernel/tracing/trace
GPU=/sys/class/devfreq/5000000.gpu
P0=/sys/devices/system/cpu/cpufreq/policy0
P1=/sys/devices/system/cpu/cpufreq/policy1
BL=/sys/class/backlight/backlight/bl_power

[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }

# The screen sleeps after 60 s idle and a blanked screen ignores touches: wake it.
if [ "$(cat $BL)" != 0 ]; then echo power >> $GEST; sleep 3; fi
[ "$(cat $BL)" = 0 ] || { echo "ABORT: panel still off ($BL=$(cat $BL))" >&2; exit 1; }
# land on the home screen, not the lock screen
echo swipe 540 1900 540 600 500 >> $GEST
sleep 3

PID=$(pgrep cheip-shell | head -1)
[ -n "$PID" ] || { echo "ABORT: cheip-shell not running" >&2; exit 1; }

echo "== $LABEL =="
echo "renderer : $(grep -a 'backend linuxkms' /var/log/cheip-shell.log | tail -1)"
echo "shell    : pid=$PID env_md5=$(md5sum /var/lib/cheip/shell.env | cut -d' ' -f1) scale=$(tr '\0' '\n' < /proc/$PID/environ | sed -n 's/^SLINT_SCALE_FACTOR=//p')"
echo "gpu      : gov=$(cat $GPU/governor) cur=$(cat $GPU/cur_freq) min=$(cat $GPU/min_freq) max=$(cat $GPU/max_freq)"
echo "cpu      : p0=$(cat $P0/scaling_governor)/$(cat $P0/scaling_cur_freq) p1=$(cat $P1/scaling_governor)/$(cat $P1/scaling_cur_freq)"
echo "loadavg  : $(cut -d' ' -f1-3 /proc/loadavg)"
echo "before   : $(cat $FRAMES 2>/dev/null)"

echo 0 > /sys/kernel/tracing/tracing_on 2>/dev/null
echo > $TRACE
echo 1 > /sys/kernel/tracing/events/drm/drm_vblank_event_delivered/enable
echo 1 > /sys/kernel/tracing/tracing_on

rm -f /tmp/freq-$LABEL.log
( i=0
  while [ $i -lt $((CYCLES * 30)) ]; do
    echo "$(cut -d' ' -f1 /proc/uptime) $(cat $GPU/cur_freq) $(cat $P0/scaling_cur_freq) $(cat $P1/scaling_cur_freq) $(awk '{print $14+$15}' /proc/$PID/stat) $(cut -d' ' -f1 /proc/loadavg)" >> /tmp/freq-$LABEL.log
    sleep 0.1; i=$((i + 1))
  done ) &

i=0
while [ $i -lt $CYCLES ]; do
  echo 'swipe 540 8 540 1500 350' >> $GEST      # quick settings sheet down
  sleep 1.5
  echo 'swipe 540 1500 540 8 350' >> $GEST     # and back up
  sleep 1.5
  i=$((i + 1))
done
wait

echo 0 > /sys/kernel/tracing/tracing_on
cp $TRACE /tmp/trace-$LABEL.txt
echo "after    : $(cat $FRAMES 2>/dev/null)"

# Per-frame presentation intervals: the trace timestamp is seconds.microseconds of
# CLOCK_MONOTONIC, one line per delivered vblank (one per page flip).
awk '
  {
    # the timestamp is the token before the event name: "<task>-<pid> [cpu] flags <ts>: drm_vblank_event_delivered: ..."
    for (i = 1; i <= NF; i++) if ($i == "drm_vblank_event_delivered:") break
    if (i > NF) next
    ts = $(i - 1); sub(/:$/, "", ts); ts = ts + 0
    if (prev > 0) {
      d = (ts - prev) * 1000.0
      if (d > 0 && d < 250) { n++; v[n] = d; sum += d }
    }
    prev = ts
  }
  END {
    if (n == 0) { print "frames   : no vblank events (nothing was drawn)"; exit }
    # insertion sort: n is a few hundred
    for (i = 2; i <= n; i++) { k = v[i]; j = i - 1; while (j > 0 && v[j] > k) { v[j+1] = v[j]; j-- } v[j+1] = k }
    over = 0; for (i = 1; i <= n; i++) if (v[i] > 16.7) over++
    drop = 0; for (i = 1; i <= n; i++) if (v[i] > 25.0) drop++
    printf "frames   : n=%d  p50=%.1f ms  p95=%.1f ms  p99=%.1f ms  max=%.1f ms  mean=%.1f ms  over16.7=%d (%.0f%%)  missed_vblank=%d (%.1f%%)\n", n, v[int(n*0.50)], v[int(n*0.95)], v[int(n*0.99)], v[n], sum/n, over, 100*over/n, drop, 100*drop/n
    printf "           fps_mean=%.1f\n", 1000.0/(sum/n)
  }' /tmp/trace-$LABEL.txt

gzip -1 -c /tmp/trace-$LABEL.txt > /tmp/trace-$LABEL.txt.gz
gzip -1 -c /tmp/freq-$LABEL.log > /tmp/freq-$LABEL.log.gz
echo "files    : /tmp/trace-$LABEL.txt.gz /tmp/freq-$LABEL.log.gz"
