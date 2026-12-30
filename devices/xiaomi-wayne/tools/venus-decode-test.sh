#!/bin/sh
# venus-decode-test.sh - prove qcom-venus H.264 decode on wayne (Mi 6X) and
# measure fps. Runs ON THE PHONE. Usage:
#
#   sudo sh /tmp/venus-decode-test.sh [clip.h264]
#
# With no clip argument it generates a 320x240 yuv420p H.264 baseline clip in
# /tmp with the phone's own ffmpeg (needs libx264). Every step prints PASS /
# FAIL / SKIP so the report is unambiguous without the panel.
#
# Evidence produced:
#   - /dev/videoN bound to the venus decoder (name from sysfs, not guessed)
#   - firmware file the driver actually asks for
#   - venus IRQ delta across the decode (hardware, not software fallback)
#   - gst-play-1.0 wall clock + frame count  (fps = frames / elapsed)
#   - ffmpeg h264_v4l2m2m -benchmark decode throughput
#   - dmesg | grep -i venus since the marker
# Report file: /tmp/venus-report.txt (also printed at the end).

CLIP=${1:-/tmp/venus-test.mp4}
REPORT=/tmp/venus-report.txt
: >"$REPORT"
say() { echo "$@" | tee -a "$REPORT"; }
pass() { say "PASS  $*"; }
fail() { say "FAIL  $*"; }
skip() { say "SKIP  $*"; }

SUDO=""
if [ "$(id -u)" != 0 ]; then
	for c in doas sudo; do
		if command -v "$c" >/dev/null 2>&1 && $c -n true 2>/dev/null; then
			SUDO="$c"
			break
		fi
	done
	if [ -z "$SUDO" ]; then
		say "FAIL  not root and no passwordless doas/sudo - rerun as: sudo sh $0 $*"
		exit 2
	fi
fi

say "== wayne venus decode test  $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
say "kernel : $(uname -r) / $(uname -v)"
say "uptime : $(cat /proc/uptime | cut -d' ' -f1)s"

# ---------- 1. drivers ------------------------------------------------------
say ""
say "-- drivers --"
if grep -q venus_core /proc/modules 2>/dev/null; then
	pass "venus_core already loaded"
else
	for m in venus-core venus-dec venus-enc; do
		if $SUDO modprobe "$m" 2>>"$REPORT"; then
			pass "modprobe $m"
		else
			fail "modprobe $m (see error above)"
		fi
	done
fi
grep -E 'venus|v4l2_mem2mem' /proc/modules | cut -d' ' -f1,3 | tee -a "$REPORT"

# ---------- 2. firmware -----------------------------------------------------
say ""
say "-- firmware the driver asks for --"
for d in /lib/firmware/qcom/venus-4.4 /lib/firmware/qcom/venus-4.2 /lib/firmware/qcom/vpu-1.0; do
	if [ -d "$d" ]; then
		pass "present: $d ($(ls "$d" | tr '\n' ' '))"
	else
		skip "absent: $d"
	fi
done
dmesg 2>/dev/null | grep -iE 'venus.*(firmware|mdt)|Direct firmware load for qcom/venus' | tail -5 | tee -a "$REPORT"

# ---------- 3. the decoder node --------------------------------------------
say ""
say "-- video nodes --"
i=0
while [ "$i" -lt 64 ]; do
	nm=/sys/class/video4linux/video$i/name
	[ -e "$nm" ] || { i=$((i + 1)); continue; }
	say "video$i : $(cat "$nm" 2>/dev/null)"
	i=$((i + 1))
done
VDEC=""
i=0
while [ "$i" -lt 64 ]; do
	nm=/sys/class/video4linux/video$i/name
	if [ -e "$nm" ] && grep -qiE 'venus' "$nm" 2>/dev/null && grep -qi 'dec' "$nm" 2>/dev/null; then
		VDEC=/dev/video$i
		break
	fi
	i=$((i + 1))
done
if [ -z "$VDEC" ] && [ -e /dev/video6 ]; then
	VDEC=/dev/video6
	say "note: no sysfs name matched venus/dec, falling back to the documented /dev/video6"
fi
if [ -n "$VDEC" ]; then
	pass "venus decoder node: $VDEC ($(cat /sys/class/video4linux/$(basename "$VDEC")/name 2>/dev/null))"
	ls -l "$VDEC" | tee -a "$REPORT"
	[ -r "$VDEC" ] && pass "$VDEC readable by uid $(id -u)" || fail "$VDEC not readable by uid $(id -u)"
	if command -v v4l2-ctl >/dev/null 2>&1; then
		say "v4l2-ctl -d $VDEC --list-formats-out (must advertise H.264):"
		v4l2-ctl -d "$VDEC" --list-formats-out 2>&1 | tee -a "$REPORT"
	fi
else
	fail "no venus decoder node found - stop here, decode cannot be proven"
fi

# ---------- 4. tooling ------------------------------------------------------
say ""
say "-- tooling --"
for t in gst-play-1.0 gst-inspect-1.0 ffmpeg ffprobe v4l2-ctl; do
	command -v $t >/dev/null 2>&1 && pass "$t -> $(command -v $t)" || skip "$t missing"
done
if command -v gst-inspect-1.0 >/dev/null 2>&1; then
	say "v4l2 video decoders offered by gstreamer:"
	gst-inspect-1.0 2>/dev/null | grep -iE '^v4l2video[0-9]*dec|v4l2.*decode|h264' | tee -a "$REPORT"
fi

# ---------- 5. clip ---------------------------------------------------------
say ""
say "-- clip --"
if [ ! -s "$CLIP" ]; then
	say "no clip at $CLIP - generating with the phone's ffmpeg"
	if ffmpeg -hide_banner -encoders 2>/dev/null | grep -q libx264; then
		ffmpeg -hide_banner -loglevel error -f lavfi -i testsrc2=duration=10:size=320x240:rate=30 \
			-c:v libx264 -pix_fmt yuv420p -profile:v baseline -level 3.0 -g 30 -bf 0 \
			-movflags +faststart -y "$CLIP" \
			>>"$REPORT" 2>&1 && pass "generated $CLIP" || fail "ffmpeg generation failed"
	else
		fail "phone ffmpeg has no libx264 - push a clip: ssh 'cat > /tmp/venus-test.mp4' < clip"
	fi
fi
if [ -s "$CLIP" ]; then
	pass "clip $CLIP ($(wc -c <"$CLIP") bytes)"
	ffprobe -v error -select_streams v:0 -count_frames \
		-show_entries stream=codec_name,profile,width,height,pix_fmt,r_frame_rate,nb_read_frames \
		-of default=nw=1 "$CLIP" 2>&1 | tee -a "$REPORT"
	FRAMES=$(ffprobe -v error -select_streams v:0 -count_frames -show_entries stream=nb_read_frames \
		-of csv=p=0 "$CLIP" 2>/dev/null | tr -d ',')
	say "frames: ${FRAMES:-unknown}"
else
	fail "no clip - nothing to decode"
	exit 1
fi

# ---------- 6. dmesg marker + IRQ baseline ---------------------------------
say ""
say "-- baseline --"
dmesg 2>/dev/null >/tmp/venus-dmesg-before.txt
say "dmesg lines before: $(wc -l </tmp/venus-dmesg-before.txt)"
irqsum() { grep -iE 'venus|video-codec' /proc/interrupts 2>/dev/null | awk -F: '{print $2}' | awk '{s+=$1} END{print s+0}'; }
IRQ0=$(irqsum)
say "venus IRQ count before: $IRQ0"
grep -iE 'venus|video-codec' /proc/interrupts 2>/dev/null | tee -a "$REPORT"

# ---------- 7. gst-play-1.0 ------------------------------------------------
now() { cut -d' ' -f1 /proc/uptime; }
say ""
say "-- gst-play-1.0 --"
if command -v gst-play-1.0 >/dev/null 2>&1; then
	for sink in kmssink fpsdisplaysink fakesink; do
		say ">>> gst-play-1.0 --videosink=$sink $CLIP"
		T0=$(now)
		GST_DEBUG_NO_COLOR=1 GST_DEBUG='v4l2videodec:5' \
			gst-play-1.0 --videosink=$sink "$CLIP" >/tmp/venus-gst-$sink.log 2>&1
		rc=$?
		T1=$(now)
		el=$(awk -v a="$T0" -v b="$T1" 'BEGIN{printf "%.2f", b-a}')
		say "sink=$sink rc=$rc elapsed=${el}s"
		grep -iE 'v4l2|venus|error|fps|dropped' /tmp/venus-gst-$sink.log | tail -8 | tee -a "$REPORT"
		if [ "$rc" = 0 ] && [ -n "$FRAMES" ]; then
			awk -v f="$FRAMES" -v e="$el" 'BEGIN{if(e>0)printf "PASS  gst-play fps = %d frames / %.2f s = %.1f fps (sink %s, clock-synced to realtime)\n", f, e, f/e, "'"$sink"'"}' | tee -a "$REPORT"
			GST_OK=$sink
			break
		fi
	done
else
	fail "gst-play-1.0 not installed"
fi

# ---------- 8. ffmpeg v4l2m2m throughput -----------------------------------
say ""
say "-- ffmpeg (decoder throughput, no clock sync) --"
if ffmpeg -hide_banner -decoders 2>/dev/null | grep -q h264_v4l2m2m; then
	T0=$(now)
	ffmpeg -hide_banner -benchmark -c:v h264_v4l2m2m -i "$CLIP" -f null - >/tmp/venus-ffmpeg.log 2>&1
	rc=$?
	T1=$(now)
	el=$(awk -v a="$T0" -v b="$T1" 'BEGIN{printf "%.2f", b-a}')
	say "ffmpeg h264_v4l2m2m rc=$rc elapsed=${el}s"
	tail -12 /tmp/venus-ffmpeg.log | tee -a "$REPORT"
	if [ "$rc" = 0 ] && [ -n "$FRAMES" ]; then
		awk -v f="$FRAMES" -v e="$el" 'BEGIN{if(e>0)printf "PASS  ffmpeg venus decode fps = %d frames / %.2f s = %.1f fps\n", f, e, f/e}' | tee -a "$REPORT"
	else
		fail "ffmpeg h264_v4l2m2m decode failed (rc=$rc) - see the log above for the errno"
	fi
else
	skip "ffmpeg has no h264_v4l2m2m decoder (software baseline only)"
fi

# ---------- 9. proof the hardware ran --------------------------------------
say ""
say "-- hardware activity --"
IRQ1=$(irqsum)
say "venus IRQ count after: $IRQ1 (delta $((IRQ1 - IRQ0)))"
[ "$IRQ1" -gt "$IRQ0" ] && pass "venus interrupt fired $((IRQ1 - IRQ0)) times during decode" \
	|| fail "no venus interrupt - decode did not reach the hardware"
say ""
say "-- dmesg new lines mentioning venus / iommu / smmu faults --"
dmesg 2>/dev/null | grep -iE 'venus|iommu.*(fault|unhandled)|smmu.*(fault|unhandled)|arm-smmu' | tail -30 | tee -a "$REPORT"
say ""
say "-- report written to $REPORT --"
