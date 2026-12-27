#!/bin/sh
# capture-garble-evidence.sh - image evidence of the garbled cheip-shell pages.
#
# Card: t_96e7c6a7 ("Capture framebuffer/screenshot evidence of the garbled
# pages"). Runs ON THE PHONE as root; writes only under /tmp (tmpfs).
#
#   sh capture-garble-evidence.sh init
#   sh capture-garble-evidence.sh grab <label> [navigation note]
#   sh capture-garble-evidence.sh scale 2|3|off
#   sh capture-garble-evidence.sh stats
#
# Output: /tmp/cheip-garble-evidence/
#   <label>-kmsgrab.png   the DRM scanout (PRIMARY evidence)
#   <label>-fb0.png       /dev/fb0 emulation (NEGATIVE control, not the UI)
#   <label>-shell.png     the shell's take_snapshot() re-render (control)
#   <label>-fb0.raw       the raw dump, with its geometry in README.md
#   README.md             per frame: exact command, geometry, renderer, scale
#   frames.tsv            the same rows, machine readable
#
# Nothing here changes the UI: no restart, no renderer switch, no panel write.
# "scale" is the one exception and it restores shell.env with "scale off".

set -u

OUT=${OUT:-/tmp/cheip-garble-evidence}
README=$OUT/README.md
TSV=$OUT/frames.tsv
R=${ROOT:-}          # test hook: run against a fake tree; empty on the phone
LOG=$R/var/log/cheip-shell.log
SHOTDIR=$R/home/cheip/Pictures/Screenshots
SHELL_BIN=${SHELL_BIN:-/usr/bin/cheip-shell}
SELF_DIR=$(cd "$(dirname "$0")" && pwd)

say() { printf '%s\n' "$*"; }
rec() { printf '%s\n' "$*" >>"$README"; }
have() { command -v "$1" >/dev/null 2>&1; }

need_root() {
	if [ "$(id -u)" != "0" ] && [ -z "${ROOT:-}" ]; then
		say "FATAL: run as root (reads $R/dev/fb0 and /proc/<pid>/environ)"
		exit 2
	fi
}

panel_state() {
	printf 'fb0/blank=%s bl_power=%s' \
		"$(cat $R/sys/class/graphics/fb0/blank 2>/dev/null)" \
		"$(cat $R/sys/class/backlight/*/bl_power 2>/dev/null | head -1)"
}

panel_on() {
	[ "$(cat $R/sys/class/graphics/fb0/blank 2>/dev/null)" = "0" ] || return 1
	[ "$(cat $R/sys/class/backlight/*/bl_power 2>/dev/null | head -1)" = "0" ] || return 1
	return 0
}

wake() {
	panel_on && return 0
	if pgrep -f gesture-driver >/dev/null 2>&1 && [ -w /tmp/gestures.cmd ]; then
		say "panel is off; sending Power through the gesture driver"
		echo power >>/tmp/gestures.cmd
		sleep 3
	fi
	panel_on
}

renderer_lines() {
	grep -a "Using .* renderer\|backend linuxkms" "$LOG" 2>/dev/null | tail -4
}

scale_live() {
	pid=$(pgrep -f "$SHELL_BIN" | head -1)
	[ -n "$pid" ] || { echo "(shell not running)"; return 0; }
	tr '\0' '\n' <$R/proc/"$pid"/environ 2>/dev/null \
		| grep -E '^(SLINT_SCALE_FACTOR|CHEIP_SCALE_BASE|SLINT_BACKEND|FD_MESA_DEBUG)=' \
		| tr '\n' ' '
	echo "pid=$pid"
}

png_info() {
	if have ffprobe; then
		ffprobe -v error -select_streams v:0 \
			-show_entries stream=width,height,pix_fmt -of csv=p=0 "$1" 2>/dev/null
	else
		python3 - "$1" <<'PY'
import struct, sys
d = open(sys.argv[1], 'rb').read(33)
if d[:8] != b'\x89PNG\r\n\x1a\n':
    print('not-a-png'); raise SystemExit
w, h = struct.unpack('>II', d[16:24])
print('%dx%d depth=%d color=%d' % (w, h, d[24], d[25]))
PY
	fi
}

yavg() {
	ffmpeg -hide_banner -loglevel info -i "$1" -vf signalstats,metadata=print \
		-frames:v 1 -f null - 2>&1 \
		| sed -n 's/.*lavfi\.signalstats\.YAVG=//p' | head -1
}

kmsgrab() { # $1 = output png
	src=$R/dev/dri/card1
	[ -e "$src" ] || src=$R/dev/dri/card0
	KSRC=$src
	# proven on this phone 2026-12-22 (dbg-ui, kmsgrab.sh in the t_aeb81065
	# workspace); "-" is ffmpeg's default card, not stdin
	timeout 30 ffmpeg -hide_banner -loglevel error -f kmsgrab -device "$src" -i "$src" \
		-vf 'hwdownload,format=bgr0' -frames:v 1 -y "$1" 2>"$1.err"
	rc=$?
	if [ "$rc" -ne 0 ] || [ ! -s "$1" ]; then
		timeout 30 ffmpeg -hide_banner -loglevel error -f kmsgrab -i - \
			-vf 'hwdownload,format=bgr0' -frames:v 1 -y "$1" 2>"$1.err"
		rc=$?
	fi
	return "$rc"
}

fb0_dump() { # $1 = label; echoes "mean=<n> nonzero_rows=<n>" or a reason
	label=$1
	vs=$(cat $R/sys/class/graphics/fb0/virtual_size 2>/dev/null) || { echo "no /dev/fb0"; return 0; }
	stride=$(cat $R/sys/class/graphics/fb0/stride 2>/dev/null)
	bpp=$(cat $R/sys/class/graphics/fb0/bits_per_pixel 2>/dev/null)
	[ -n "${stride:-}" ] && [ -n "${bpp:-}" ] || { echo "no stride/bpp in sysfs"; return 0; }
	yo=$(cat $R/sys/class/graphics/fb0/yoffset 2>/dev/null || echo 0)
	w=${vs%,*}
	vh=${vs#*,}
	mode=$(head -1 $R/sys/class/graphics/fb0/modes 2>/dev/null)
	h=$(echo "$mode" | sed -n 's/^U:[0-9]*x\([0-9]*\)p.*/\1/p')
	[ -n "${h:-}" ] || h=$((vh / 2))
	bytes=$(( (yo + h) * stride ))
	count=$(( bytes / 1048576 + 1 ))
	dd if="$R/dev/fb0" of="$OUT/$label-fb0.raw" bs=1M count="$count" 2>/dev/null
	if ! have python3 || [ ! -f "$SELF_DIR/fb0_to_png.py" ]; then
		echo "raw saved ($w x $h stride $stride bpp $bpp, virtual $vs); converter missing"
		return 0
	fi
	python3 "$SELF_DIR/fb0_to_png.py" "$OUT/$label-fb0.raw" "$OUT/$label-fb0.png" \
		"$w" "$h" "$stride" "$bpp" "$yo" 2>&1
}

shell_shot() { # $1 = label; echoes the file it copied, or a reason
	label=$1
	start=$(date +%s)
	if pgrep -f gesture-driver >/dev/null 2>&1 && [ -w /tmp/gestures.cmd ]; then
		echo shot >>/tmp/gestures.cmd
		sleep 4
	fi
	newest=$(ls -t "$SHOTDIR"/*.png 2>/dev/null | head -1)
	if [ -z "${newest:-}" ]; then
		echo "none: $SHOTDIR is empty (no gesture driver / no Power+Volume-Down)"
		return 0
	fi
	mt=$(stat -c %Y "$newest" 2>/dev/null || echo 0)
	if [ "$mt" -lt $((start - 5)) ]; then
		echo "stale: newest is $newest (mtime epoch $mt)"
		return 0
	fi
	cp "$newest" "$OUT/$label-shell.png" 2>/dev/null || true
	echo "$newest -> $label-shell.png ($(stat -c %s "$newest") bytes, mtime epoch $mt)"
}

cmd_init() {
	need_root
	mkdir -p "$OUT"
	[ -f "$TSV" ] || printf 'label\tkmsgrab_png\tbytes\tdims\tyavg\tfb0_mean\tshell_shot\n' >"$TSV"
	{
		echo "# Garbled-page image evidence (card t_96e7c6a7)"
		echo
		echo "Primary evidence is the DRM scanout (\`ffmpeg -f kmsgrab\`). Two controls are"
		echo "kept next to it: \`/dev/fb0\` is an emulation that does not carry the UI, and"
		echo "the shell's own screenshot is an offscreen \`take_snapshot()\` re-render, not"
		echo "what the panel scanned out. Every frame below names the exact command."
		echo
		echo "## Environment (this session)"
		echo
		echo '```'
		echo "captured: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
		echo "kernel:   $(uname -r) $(uname -v)"
		echo "model:    $(tr -d '\0' <$R/proc/device-tree/model 2>/dev/null)"
		echo "panel:    $(panel_state)"
		for c in $R/sys/class/drm/card*-DSI-*; do
			[ -e "$c" ] || continue
			echo "connector: $(basename "$c") status=$(cat "$c/status" 2>/dev/null) enabled=$(cat "$c/enabled" 2>/dev/null) modes=$(tr '\n' ' ' <"$c/modes" 2>/dev/null)"
		done
		echo "fb0:      virtual_size=$(cat $R/sys/class/graphics/fb0/virtual_size 2>/dev/null) stride=$(cat $R/sys/class/graphics/fb0/stride 2>/dev/null) bpp=$(cat $R/sys/class/graphics/fb0/bits_per_pixel 2>/dev/null) mode=$(head -1 $R/sys/class/graphics/fb0/modes 2>/dev/null)"
		echo "backlight: $(ls $R/sys/class/backlight/ 2>/dev/null) bl_power=$(cat $R/sys/class/backlight/*/bl_power 2>/dev/null | head -1) brightness=$(cat $R/sys/class/backlight/*/brightness 2>/dev/null | head -1)"
		echo "drm:      $(ls $R/dev/dri/ 2>/dev/null | tr '\n' ' ')"
		echo "ffmpeg:   $(ffmpeg -version 2>/dev/null | head -1)"
		echo "tools:    ffprobe=$(have ffprobe && echo yes || echo no) modetest=$(have modetest && echo yes || echo no) python3=$(have python3 && echo yes || echo no)"
		echo "shell:    $(ps -o pid,args 2>/dev/null | grep '[c]heip-shell' | head -1)"
		echo "renderer: $(renderer_lines | tr '\n' '|')"
		echo "scale:    $(scale_live)"
		echo '```'
		echo
		if have modetest; then
			echo "## DRM mode and plane formats (modetest, verbatim)"
			echo
			echo '```'
			modetest -M msm -c 2>&1 | head -30
			echo '--- planes ---'
			modetest -M msm -p 2>&1 | head -40
			echo '```'
			echo
		fi
		echo "## Frames"
	} >>"$README"
	say "init: $README"
	say "      $(panel_state)"
	say "      $(renderer_lines | tail -2 | tr '\n' ' ')"
}

cmd_grab() {
	need_root
	label=${1:-}
	note=${2:-"not recorded"}
	[ -n "$label" ] || { say "usage: grab <label> [navigation note]"; exit 2; }
	[ -d "$OUT" ] || { say "run 'init' first"; exit 2; }
	if ! panel_on; then
		wake || {
			say "FATAL: panel is off ($(panel_state)); a capture now is black."
			say "       Press Power, confirm the page is visible, then re-run."
			exit 3
		}
	fi
	free=$(df -k /tmp 2>/dev/null | awk 'NR==2 {print $4}')
	if [ -n "${free:-}" ] && [ "$free" -lt 20480 ]; then
		say "FATAL: /tmp has ${free}K free, need ~20M"
		exit 4
	fi

	png=$OUT/$label-kmsgrab.png
	if ! kmsgrab "$png"; then
		say "FATAL: kmsgrab failed ($(head -2 "$png.err" 2>/dev/null | tr '\n' ' '))"
		say "       No scanout, no evidence: report the card blocked, do not substitute a photo."
		exit 5
	fi
	kbytes=$(stat -c %s "$png" 2>/dev/null || echo 0)
	ky=$(yavg "$png")
	if [ "$kbytes" -lt 8000 ]; then
		sleep 1
		kmsgrab "$png" || true
		kbytes=$(stat -c %s "$png" 2>/dev/null || echo 0)
		ky=$(yavg "$png")
	fi
	kcmd="ffmpeg -hide_banner -loglevel error -f kmsgrab -device ${KSRC:-/dev/dri/card1} -i ${KSRC:-/dev/dri/card1} -vf hwdownload,format=bgr0 -frames:v 1 -y $png"
	kinfo=$(png_info "$png")

	fb0line=$(fb0_dump "$label" | sed 's/^fb0: //')
	fb0mean=$(echo "$fb0line" | sed -n 's/.*mean=\([0-9.]*\).*/\1/p')
	shot=$(shell_shot "$label")
	rend=$(renderer_lines | tail -2 | tr '\n' '|')
	sc=$(scale_live)

	{
		echo
		echo "### $label"
		echo
		echo "- captured: $(date -u +%Y-%m-%dT%H:%M:%SZ) — panel $(panel_state)"
		echo "- navigation: $note"
		echo "- renderer (last lines of $LOG): \`$rend\`"
		echo "- live process env: \`$sc\`"
		echo "- primary (scanout) command: \`$kcmd\`"
		echo "  result: \`$png\` — $kbytes bytes, $kinfo, YAVG=$ky"
		echo "- fb0 command: \`dd if=/dev/fb0 of=$OUT/$label-fb0.raw bs=1M\` then \`python3 fb0_to_png.py …\`"
		echo "  result: $fb0line  — **not the UI** (fbdev emulation; negative control)"
		echo "- shell screenshot: $shot"
	} >>"$README"

	printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
		"$label" "$png" "$kbytes" "$kinfo" "$ky" "${fb0mean:-}" "$shot" >>"$TSV"
	say "grab $label: $kbytes bytes, $kinfo, YAVG=$ky, fb0 mean=${fb0mean:-?}"
	say "  fb0: $fb0line"
	say "  shot: $shot"
	[ "$kbytes" -ge 8000 ] || { say "WARN: $kbytes bytes — a black or failed frame"; exit 6; }
	case "${ky:-}" in
	'' | *[!0-9.]*) ;;
	*)
		if awk "BEGIN{exit !($ky < 3)}"; then
			say "WARN: YAVG=$ky — the frame is black (panel off?)"
			exit 6
		fi
		;;
	esac
	return 0
}

cmd_scale() {
	need_root
	v=${1:-}
	case "$v" in
	2 | 3 | off) ;;
	*) say "usage: scale 2|3|off"; exit 2 ;;
	esac
	ENV=$R/var/lib/cheip/shell.env
	BAK=$R/var/lib/cheip/shell.env.bak-t_96e7c6a7
	[ -f "$ENV" ] || : >"$ENV"
	[ -f "$BAK" ] || cp -a "$ENV" "$BAK"
	tmp=/tmp/shell.env.$$
	if [ "$v" = off ]; then
		cp -a "$BAK" "$ENV"
		say "restored $ENV from $BAK"
	else
		grep -v '^[[:space:]]*export[[:space:]]*SLINT_SCALE_FACTOR=' "$ENV" >"$tmp" 2>/dev/null || :
		echo "export SLINT_SCALE_FACTOR=$v" >>"$tmp"
		cat "$tmp" >"$ENV"
		rm -f "$tmp"
		say "set SLINT_SCALE_FACTOR=$v in $ENV (backup $BAK)"
	fi
	have rc-service || { say "FATAL: no rc-service on this install (systemd?) - restart the shell by hand"; exit 5; }
	mkdir -p $R/run/user/10000 2>/dev/null || true
	touch $R/run/user/10000/gpu-ui-planned 2>/dev/null || true
	rc-service cheip-shell restart
	sleep 8
	renderer_lines | tail -2
	scale_live
	say "now: grab <label> with the page on screen"
}

cmd_stats() {
	[ -f "$TSV" ] || { say "no frames yet"; exit 2; }
	column -t -s "$(printf '\t')" "$TSV" 2>/dev/null || cat "$TSV"
}

case "${1:-}" in
init) shift; cmd_init ;;
grab) shift; cmd_grab "$@" ;;
scale) shift; cmd_scale "$@" ;;
stats) shift; cmd_stats ;;
*)
	sed -n '2,14p' "$0"
	exit 2
	;;
esac
