#!/bin/sh
# venus-decode-probe.sh - dump qcom-venus state on wayne (Mi 6X), then decode a
# known H.264 stream through /dev/videoN and record a measured fps.
#
#   sudo sh venus-decode-probe.sh [clip.h264|clip.mp4]
#
# Refresh of the 56d7e9e9 probe for the post-bring-up-fix state (t_37d1163b
# venus-bringup): the sdm660 venus firmware is now shipped by the device
# package to /usr/lib/firmware/qcom/venus-4.4/ (ASUS X00QD vendor blob,
# pinned by commit) and /etc/local.d/wayne-venus.start inserts the modules at
# boot. This probe re-checks all of it, and adds two diagnosis the first run
# could not reach:
#
#   * a kernel/module CONFIG_MEDIA_CONTROLLER mismatch - the rootfs modules
#     (mc=m) cannot be inserted against a kernel built with mc=y; modprobe
#     fails with "Exec format error" and dmesg says "mc: exports duplicate
#     symbol __media_device_register (owned by kernel)". Nothing fixes this on
#     the phone: kernel and /lib/modules must come from ONE CI run. The probe
#     reports this as a distinct FAIL so it is not read as a venus bug.
#   * the boot-time autoload - /etc/local.d/wayne-venus.start and its log
#     /var/log/wayne-venus.log, which is the only record of whether the
#     modules were inserted at boot (a udev autoload is impossible: the
#     platform device registers before the rootfs exists).
#
# Runs ON THE PHONE. Root-safe: with no root it re-executes itself through
# passwordless doas/sudo and otherwise exits 2 (it never prompts). Idempotent:
# every run overwrites its report, modprobe is a no-op when the modules are
# loaded, and the trap removes everything it created in /tmp. The one exception
# is /tmp/venus-probe-report.txt, which is the point of the run; delete it
# yourself. It writes nothing outside /tmp, never touches a partition, and does
# not unload anything.
#
# With no clip argument it uses an embedded, byte-pinned H.264 MP4
# (320x240 baseline, 30 fps, 60 frames, 2.0 s, sha256 below), so the run needs
# neither a network nor an ffmpeg with libx264. If /tmp/venus-test.mp4 exists
# and matches the documented sha256, that longer clip is used instead.
#
# Report: /tmp/venus-probe-report.txt. Exit codes:
#   0  decode ran and the venus interrupt count moved (hardware decode)
#   2  not root and no non-interactive doas/sudo
#   3  venus decoder node missing (driver not bound / firmware missing /
#      module/kernel mismatch - see the report)
#   4  decode command failed (see the log tail in the report)
#   5  decode returned 0 but no venus interrupt fired (software path or a
#      silent failure - the interesting case, see VENUS-BRINGUP-PLAN.md)

REPORT=${VENUS_PROBE_REPORT:-/tmp/venus-probe-report.txt}
CLIP_ARG=${1:-}
KNOWN_SHA=3fabbb2e92a69f615cdd9b2f8df018d06080472dc3ee395a99b619a6eef450f2
MP4_SHA=47dce4bcde046da67df925fdf552ad6f03cdb77a470346b743b15ba79ccb537e

# ---------- root ------------------------------------------------------------
if [ "$(id -u)" != 0 ]; then
	SUDO=""
	for c in doas sudo; do
		if command -v "$c" >/dev/null 2>&1 && $c -n true 2>/dev/null; then
			SUDO=$c
			break
		fi
	done
	if [ -z "$SUDO" ]; then
		echo "venus-decode-probe: not root and no passwordless doas/sudo; rerun as root" >&2
		exit 2
	fi
	exec $SUDO sh "$0" "$@"
fi

TMP=/tmp/venus-probe.$$
mkdir -p "$TMP" || exit 1
MOUNTED_DEBUGFS=0
cleanup() {
	rm -rf "$TMP"
	[ "$MOUNTED_DEBUGFS" = 1 ] && umount /sys/kernel/debug 2>/dev/null
}
trap cleanup EXIT
trap 'cleanup; exit 1' INT TERM

: >"$REPORT"
say() { echo "$@" | tee -a "$REPORT"; }
pass() { say "PASS  $*"; }
fail() { say "FAIL  $*"; }
skip() { say "SKIP  $*"; }
note() { say "NOTE  $*"; }

now() { cut -d' ' -f1 /proc/uptime; }
elapsed() { awk -v a="$1" -v b="$2" 'BEGIN{d = b - a; if (d < 0) d = 0; printf "%.2f", d}'; }
have() { command -v "$1" >/dev/null 2>&1; }
debugfs_mounted() { grep -qs ' /sys/kernel/debug ' /proc/mounts; }
to() { # to SECONDS CMD...  - run CMD under timeout when timeout(1) exists
	t=$1; shift
	if have timeout; then timeout "$t" "$@"; else "$@"; fi
}

say "== wayne venus decode probe  $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
say "kernel : $(uname -r) / $(uname -v)"
say "cmdline: $(tr '\000' ' ' </proc/cmdline)"
say "uptime : $(now)s"

# ---------- 1. kernel config + modules --------------------------------------
say ""
say "-- 1. kernel config and modules --"
CFG=/boot/config-$(uname -r)
if [ -r "$CFG" ]; then
	if grep -q '^CONFIG_VIDEO_QCOM_VENUS=' "$CFG"; then
		pass "$CFG: $(grep '^CONFIG_VIDEO_QCOM_VENUS=' "$CFG")"
	else
		fail "$CFG has no CONFIG_VIDEO_QCOM_VENUS - this kernel cannot decode on venus"
	fi
elif [ -r /proc/config.gz ]; then
	if zcat /proc/config.gz 2>/dev/null | grep -q '^CONFIG_VIDEO_QCOM_VENUS='; then
		pass "/proc/config.gz: CONFIG_VIDEO_QCOM_VENUS set"
	else
		fail "/proc/config.gz has no CONFIG_VIDEO_QCOM_VENUS"
	fi
else
	skip "no $CFG and no /proc/config.gz - config not checkable on this image"
fi

if grep -q venus_core /proc/modules 2>/dev/null; then
	pass "venus_core already loaded"
else
	for m in venus-core venus-dec venus-enc; do
		if err=$(modprobe "$m" 2>&1); then
			pass "modprobe $m"
		else
			fail "modprobe $m: $err"
		fi
	done
	# A kernel/module CONFIG_MEDIA_CONTROLLER mismatch is the one failure the
	# phone cannot self-fix, so name it explicitly instead of leaving the
	# reader with a bare "Exec format error".
	if dmesg 2>/dev/null | grep -q 'exports duplicate symbol __media_device_register'; then
		fail "CONFIG_MEDIA_CONTROLLER mismatch: the running kernel has mc=y but the rootfs modules were built with mc=m (duplicate __media_device_register)"
		note "kernel and /lib/modules must come from ONE CI run; nothing on the phone fixes this"
	elif [ -r /var/log/wayne-venus.log ] && grep -q 'modprobe rc=' /var/log/wayne-venus.log; then
		note "boot autoload result: $(grep 'modprobe rc=' /var/log/wayne-venus.log | tail -1)"
	fi
fi
grep -E 'venus' /proc/modules 2>/dev/null | awk '{printf "%s %s bytes refs=%s by=%s\n", $1, $2, $3, $4}' | tee -a "$REPORT"
for p in /sys/module/venus_core/parameters/*; do
	[ -e "$p" ] && say "param $(basename "$p") = $(cat "$p" 2>/dev/null)"
done

# ---------- 2. device tree node --------------------------------------------
say ""
say "-- 2. device tree node (video-codec@cc00000) --"
DTN=""
for d in /proc/device-tree/soc*/video-codec@cc00000 /proc/device-tree/video-codec@cc00000; do
	[ -d "$d" ] && { DTN=$d; break; }
done
if [ -n "$DTN" ]; then
	pass "DT node: $DTN"
	say "  compatible   : $(tr -c '[:print:]\n' ' ' <"$DTN/compatible" 2>/dev/null)"
	[ -e "$DTN/firmware-name" ] && say "  firmware-name: $(tr -c '[:print:]\n' ' ' <"$DTN/firmware-name")" \
		|| say "  firmware-name: absent (driver default qcom/venus-4.4/venus.mdt)"
	for prop in clocks power-domains iommus interconnects; do
		[ -d "$DTN/$prop" ] && say "  $prop: $(ls "$DTN/$prop" 2>/dev/null | wc -l) cells (4 bytes each)"
	done
	[ -d "$DTN/video-decoder" ] && pass "  subnode video-decoder present" \
		|| fail "  subnode video-decoder missing - no decoder instance will appear"
else
	fail "no video-codec@cc00000 node under /proc/device-tree/soc* - wrong DTB"
fi

# ---------- 3. driver binding ----------------------------------------------
say ""
say "-- 3. driver binding (cc00000.video-codec) --"
PD=/sys/bus/platform/devices/cc00000.video-codec
if [ -d "$PD" ]; then
	pass "platform device exists"
	if [ -e "$PD/driver" ]; then
		pass "bound to $(basename "$(readlink "$PD/driver")")"
	else
		fail "platform device has no driver - probe never ran (firmware? deferred?)"
	fi
	for f in power/runtime_status power/control; do
		[ -r "$PD/$f" ] && say "  $f = $(cat "$PD/$f")"
	done
else
	fail "$PD missing - venus_core is not registered against this DT"
fi
say "venus-related platform devices:"
ls -d /sys/bus/platform/devices/*venus* /sys/bus/platform/devices/cc00000.video-codec 2>/dev/null | tee -a "$REPORT"

# ---------- 4. firmware -----------------------------------------------------
say ""
say "-- 4. firmware the driver asks for --"
FW=""
for d in /lib/firmware/qcom/venus-4.4 /usr/lib/firmware/qcom/venus-4.4; do
	if [ -d "$d" ]; then FW=$d; break; fi
done
if [ -n "$FW" ]; then
	pass "$FW present: $(ls "$FW" | tr '\n' ' ')"
	if [ -r "$FW/venus.mdt" ]; then
		pass "venus.mdt readable ($(wc -c <"$FW/venus.mdt") bytes)"
	else
		fail "venus.mdt missing in $FW - probe will fail with -2"
	fi
	n=$(ls "$FW"/venus.b* 2>/dev/null | wc -l)
	[ "$n" -ge 1 ] && pass "$n venus.b* segments" || fail "no venus.b* segments next to venus.mdt"
else
	fail "qcom/venus-4.4 absent (checked /lib and /usr/lib) - venus_core cannot load firmware"
	note "the device package ships it to /usr/lib/firmware/qcom/venus-4.4/ (ASUS X00QD blob, pinned by commit)"
fi
for d in /lib/firmware/qcom/venus-4.2 /usr/lib/firmware/qcom/venus-4.2 /lib/firmware/qcom/vpu-1.0 /usr/lib/firmware/qcom/vpu-1.0; do
	[ -d "$d" ] && note "also present: $d ($(ls "$d" | tr '\n' ' '))"
done
say "dmesg firmware/probe lines (silence here is normal on a bound driver):"
dmesg 2>/dev/null | grep -iE 'venus|cc00000.video-codec' | tail -20 | tee -a "$REPORT"

# ---------- 4b. boot autoload (venus-bringup) ------------------------------
say ""
say "-- 4b. boot-time autoload --"
if [ -e /etc/local.d/wayne-venus.start ]; then
	pass "/etc/local.d/wayne-venus.start present"
	if [ -r /var/log/wayne-venus.log ]; then
		say "log tail (the only record of the boot-time modprobe):"
		tail -15 /var/log/wayne-venus.log 2>/dev/null | tee -a "$REPORT"
		grep -q 'modprobe rc=0' /var/log/wayne-venus.log 2>/dev/null && \
			pass "boot modprobe returned 0" || note "boot modprobe did NOT return 0 (see the log tail)"
	else
		note "/var/log/wayne-venus.log missing - the boot-time load left no record (or never ran)"
	fi
else
	note "/etc/local.d/wayne-venus.start absent - modules must be inserted by hand (modprobe above)"
fi

# ---------- 5. clocks, power domains, interconnect -------------------------
say ""
say "-- 5. clocks / power rails --"
DBG=/sys/kernel/debug
if [ ! -d "$DBG" ]; then
	skip "no $DBG - CONFIG_DEBUG_FS off, clock/genpd dumps unavailable"
elif ! debugfs_mounted; then
	if mount -t debugfs none "$DBG" 2>/dev/null; then
		MOUNTED_DEBUGFS=1
		note "mounted debugfs for this run (unmounted on exit)"
	else
		skip "debugfs not mountable - clock/genpd/debugfs dumps unavailable"
	fi
fi
if debugfs_mounted; then
	if [ -r "$DBG/clk/clk_summary" ]; then
		say "clk_summary (venus clocks):"
		grep -iE 'venus|vcodec' "$DBG/clk/clk_summary" | tee -a "$REPORT"
		grep -qiE 'venus|vcodec' "$DBG/clk/clk_summary" || note "no venus clock rows - clock names differ, see full clk_summary"
	else
		skip "$DBG/clk/clk_summary absent"
	fi
	if [ -r "$DBG/pm_genpd/pm_genpd_summary" ]; then
		say "genpd (venus power domains):"
		grep -iE 'venus' "$DBG/pm_genpd/pm_genpd_summary" | tee -a "$REPORT"
	fi
	if [ -r "$DBG/regulator/regulator_summary" ]; then
		say "regulator consumers (venus):"
		grep -iE 'venus|video-codec' "$DBG/regulator/regulator_summary" | tee -a "$REPORT"
	fi
	if [ -r "$DBG/interconnect/interconnect_summary" ]; then
		say "interconnect (venus):"
		grep -iE 'venus' "$DBG/interconnect/interconnect_summary" | tee -a "$REPORT"
	fi
	say "venus debugfs:"
	if [ -d "$DBG/venus" ]; then
		ls -lR "$DBG/venus" | tee -a "$REPORT"
		for f in freq fw_version; do
			if [ -r "$DBG/venus/$f" ]; then
				say "  $f = $(to 5 cat "$DBG/venus/$f" 2>&1 | head -3)"
			fi
		done
	else
		skip "$DBG/venus absent (driver built without debugfs or not bound)"
	fi
fi

# ---------- 6. video4linux nodes -------------------------------------------
say ""
say "-- 6. v4l2 nodes --"
i=0
while [ "$i" -lt 64 ]; do
	nm=/sys/class/video4linux/video$i/name
	if [ -e "$nm" ]; then
		say "video$i : $(cat "$nm" 2>/dev/null)"
	fi
	i=$((i + 1))
done
VDEC=""
i=0
while [ "$i" -lt 64 ]; do
	nm=/sys/class/video4linux/video$i/name
	if [ -e "$nm" ] && grep -qi venus "$nm" 2>/dev/null && grep -qi dec "$nm" 2>/dev/null; then
		VDEC=/dev/video$i
		break
	fi
	i=$((i + 1))
done
if [ -z "$VDEC" ] && [ -e /dev/video6 ]; then
	VDEC=/dev/video6
	note "no sysfs name matched venus+dec; falling back to the documented /dev/video6 - confirm the caps below"
fi
if [ -z "$VDEC" ]; then
	fail "no venus decoder node - decode cannot be attempted"
	say ""
	say "RESULT: node=missing - see VENUS-BRINGUP-PLAN.md section 6"
	exit 3
fi
pass "decoder node: $VDEC ($(cat "/sys/class/video4linux/$(basename "$VDEC")/name" 2>/dev/null))"
ls -l "$VDEC" 2>/dev/null | tee -a "$REPORT"
if have v4l2-ctl; then
	say ""
	say "v4l2-ctl -d $VDEC --all (driver, caps, formats):"
	v4l2-ctl -d "$VDEC" --all 2>&1 | tee -a "$REPORT"
	say "list-formats-out (must advertise H.264):"
	v4l2-ctl -d "$VDEC" --list-formats-out 2>&1 | tee -a "$REPORT"
	say "list-formats (capture side):"
	v4l2-ctl -d "$VDEC" --list-formats 2>&1 | tee -a "$REPORT"
else
	skip "v4l2-ctl missing - caps not readable (install v4l-utils)"
fi
if [ -e /dev/media0 ] && have media-ctl; then
	say "media-ctl -p /dev/media0 (topology, venus lines):"
	to 10 media-ctl -p -d /dev/media0 2>&1 | grep -iE 'venus|video|entity' | head -20 | tee -a "$REPORT"
fi

# ---------- 7. clip ---------------------------------------------------------
say ""
say "-- 7. clip --"
CLIP=""
if [ -n "$CLIP_ARG" ] && [ -s "$CLIP_ARG" ]; then
	CLIP=$CLIP_ARG
	note "using the caller's clip $CLIP"
elif [ -s /tmp/venus-test.mp4 ] && have sha256sum && [ "$(sha256sum /tmp/venus-test.mp4 | cut -d' ' -f1)" = "$MP4_SHA" ]; then
	CLIP=/tmp/venus-test.mp4
	pass "using /tmp/venus-test.mp4 (sha256 matches the documented stream)"
else
	CLIP=$TMP/known.mp4
	base64 -d >"$CLIP" <<'B64'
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
B64
	if ! have sha256sum; then
		note "sha256sum missing - embedded clip used unverified"
	elif [ "$(sha256sum "$CLIP" | cut -d' ' -f1)" = "$KNOWN_SHA" ]; then
		pass "embedded known stream unpacked: $CLIP"
	else
		fail "embedded stream sha256 mismatch - the script was corrupted in transit"
		exit 4
	fi
fi
say "clip: $CLIP ($(wc -c <"$CLIP") bytes, sha256 $(sha256sum "$CLIP" | cut -d' ' -f1))"
FRAMES=""
if have ffprobe; then
	ffprobe -v error -select_streams v:0 -count_frames \
		-show_entries stream=codec_name,profile,width,height,pix_fmt,r_frame_rate,avg_frame_rate,duration,nb_read_frames \
		-of default=nw=1 "$CLIP" 2>&1 | tee -a "$REPORT"
	FRAMES=$(ffprobe -v error -select_streams v:0 -count_frames -show_entries stream=nb_read_frames \
		-of csv=p=0 "$CLIP" 2>/dev/null | tr -d ',')
fi
[ -n "$FRAMES" ] || { FRAMES=60; note "ffprobe unavailable - assuming the embedded stream's 60 frames"; }
say "frames: $FRAMES"

# ---------- 8. IRQ + dmesg baseline ----------------------------------------
say ""
say "-- 8. baseline --"
irqsum() {
	awk -F: 'tolower($0) ~ /venus|video-codec/ {n = split($2, a, " "); for (i = 1; i <= n; i++) if (a[i] ~ /^[0-9]+$/) s += a[i]} END {print s + 0}' /proc/interrupts
}
IRQ0=$(irqsum)
DMESG0=$(dmesg 2>/dev/null | wc -l)
say "venus IRQ count before: $IRQ0"
say "dmesg lines before   : $DMESG0"
grep -iE 'venus|video-codec' /proc/interrupts 2>/dev/null | tee -a "$REPORT"

# ---------- 9. decode -------------------------------------------------------
say ""
say "-- 9. decode --"
V4L2_RC=1
V4L2_FPS=""
if have ffmpeg && ffmpeg -hide_banner -decoders 2>/dev/null | grep -q h264_v4l2m2m; then
	say ">>> ffmpeg -c:v h264_v4l2m2m -benchmark (throughput, no clock sync)"
	T0=$(now)
	ffmpeg -hide_banner -nostdin -benchmark -c:v h264_v4l2m2m -i "$CLIP" -f null - >"$TMP/ffmpeg.log" 2>&1
	V4L2_RC=$?
	T1=$(now)
	EL=$(elapsed "$T0" "$T1")
	say "rc=$V4L2_RC elapsed=${EL}s"
	tail -15 "$TMP/ffmpeg.log" | tee -a "$REPORT"
	if [ "$V4L2_RC" = 0 ]; then
		V4L2_FPS=$(awk -v f="$FRAMES" -v e="$EL" 'BEGIN{if (e >= 0.01) printf "%.1f", f / e}')
		if [ -n "$V4L2_FPS" ]; then
			pass "v4l2m2m: $FRAMES frames / ${EL}s = $V4L2_FPS fps"
		else
			note "v4l2m2m: $FRAMES frames in ${EL}s - below the 10 ms clock resolution, no fps"
		fi
	else
		fail "v4l2m2m decode rc=$V4L2_RC - errno is in the log tail above"
	fi
else
	skip "ffmpeg with h264_v4l2m2m not installed - cannot force the venus decoder"
fi

SW_FPS=""
if have ffmpeg && ffmpeg -hide_banner -decoders 2>/dev/null | grep -q '^ *V.* h264 '; then
	say ">>> ffmpeg -c:v h264 (software reference on the same clip)"
	T0=$(now)
	ffmpeg -hide_banner -nostdin -c:v h264 -i "$CLIP" -f null - >"$TMP/sw.log" 2>&1
	SW_RC=$?
	T1=$(now)
	EL=$(elapsed "$T0" "$T1")
	if [ "$SW_RC" = 0 ]; then
		SW_FPS=$(awk -v f="$FRAMES" -v e="$EL" 'BEGIN{if (e >= 0.01) printf "%.1f", f / e}')
		say "software h264: $FRAMES frames / ${EL}s = ${SW_FPS:-n/a} fps (the number to beat)"
	else
		skip "software h264 decode rc=$SW_RC - no reference number"
	fi
fi

GST_RC=""
if have gst-play-1.0; then
	for sink in fpsdisplaysink fakesink kmssink; do
		say ">>> gst-play-1.0 --videosink=$sink (realtime)"
		T0=$(now)
		GST_DEBUG_NO_COLOR=1 GST_DEBUG='v4l2videodec:5' \
			to 120 gst-play-1.0 --videosink="$sink" --quiet "$CLIP" >"$TMP/gst-$sink.log" 2>&1
		GST_RC=$?
		T1=$(now)
		EL=$(elapsed "$T0" "$T1")
		say "rc=$GST_RC elapsed=${EL}s"
		grep -iE 'v4l2|venus|avdec|error|fps|dropped' "$TMP/gst-$sink.log" | tail -8 | tee -a "$REPORT"
		if [ "$GST_RC" = 0 ]; then
			if grep -qi 'avdec_h264' "$TMP/gst-$sink.log"; then
				note "gstreamer used avdec_h264 (software) - silence is not hardware decode"
			else
				pass "gst-play: $(awk -v f="$FRAMES" -v e="$EL" 'BEGIN{if (e > 0) printf "%.1f", f / e}') fps over ${EL}s (realtime pacing, sink $sink)"
			fi
			break
		fi
	done
else
	skip "gst-play-1.0 not installed (v4l2m2m above is the only decoder path)"
fi

# ---------- 10. hardware activity + faults ---------------------------------
say ""
say "-- 10. hardware activity --"
IRQ1=$(irqsum)
DELTA=$((IRQ1 - IRQ0))
say "venus IRQ count after : $IRQ1 (delta $DELTA)"
grep -iE 'venus|video-codec' /proc/interrupts 2>/dev/null | tee -a "$REPORT"
say ""
say "new dmesg lines mentioning venus / hfi / firmware / smmu:"
DMESG1=$(dmesg 2>/dev/null | wc -l)
if [ "$DMESG1" -ge "$DMESG0" ]; then
	dmesg 2>/dev/null | tail -n +$((DMESG0 + 1)) | grep -iE 'venus|hfi|firmware|iommu|smmu|timeout|fault' | tail -40 | tee -a "$REPORT"
else
	note "dmesg ring wrapped ($DMESG0 -> $DMESG1); showing matching lines from the whole buffer"
	dmesg 2>/dev/null | grep -iE 'venus|hfi|iommu.*fault|smmu.*fault' | tail -40 | tee -a "$REPORT"
fi

# ---------- verdict ---------------------------------------------------------
say ""
say "-- verdict --"
if [ "$V4L2_RC" = 0 ] && [ "$DELTA" -gt 0 ]; then
	pass "venus hardware decode: $FRAMES frames at ${V4L2_FPS:-?} fps, $DELTA interrupts"
	if [ -n "$SW_FPS" ] && [ -n "$V4L2_FPS" ]; then
		awk -v hw="$V4L2_FPS" -v sw="$SW_FPS" 'BEGIN{if (hw < sw * 1.5) printf "NOTE  hardware only %.2fx the software decoder (%.1f vs %.1f fps) - small clips are dominated by setup cost\n", hw / sw, hw, sw}' | tee -a "$REPORT"
	fi
	RC=0
elif [ "$V4L2_RC" = 0 ]; then
	note "decode reported success but no venus interrupt fired: software path or a silent no-op"
	note "see VENUS-BRINGUP-PLAN.md, 'silence vs error'"
	RC=5
else
	fail "decode did not complete through h264_v4l2m2m (rc=$V4L2_RC)"
	RC=4
fi
say "RESULT node=$VDEC frames=$FRAMES fps_v4l2m2m=${V4L2_FPS:-n/a} fps_software=${SW_FPS:-n/a} irq_delta=$DELTA rc=$RC"
say "report: $REPORT"
exit "$RC"
