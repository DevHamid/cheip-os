#!/bin/sh
# capture-frame.sh v3 - one raw Bayer frame from the wayne rear MAIN sensor
# (imx486 1-0010), with the media topology saved before and after.
#
# Run as root on the phone.  Writes everything to $OUT (default /tmp/cam).
# Nothing here writes a partition, clears the ring buffer, or reboots.
#
# Path (fixed by the wayne DTS, verified in media-ctl -p):
#   imx486 1-0010 -> msm_csiphy1 -> msm_csid1 -> msm_ispif1 -> msm_vfe0_rdi0
#   -> msm_vfe0_video0 (/dev/video0)
#
# v3: propagate the mbus code the SENSOR actually reports, not the one asked
# for.  imx486_set_pad_format() overwrites fmt->format.code with
# imx486_get_format_code() (the flip-derived entry of codes[]), so a request
# for SBGGR10_1X10 is silently replaced by SRGGB10_1X10; the pipeline then
# disagrees with the sensor and v4l2_subdev_link_validate() makes
# VIDIOC_STREAMON return EPIPE ("Failed to start media pipeline: -32").
# The matching VFE RDI pixel format comes from the same table
# (formats_rdi_8x96: SRGGB10_1X10 -> V4L2_PIX_FMT_SRGGB10P = 'pRAA').
set -u
OUT=${1:-/tmp/cam}
MDEV=/dev/media0
SENSOR="imx486 1-0010"
PHY=msm_csiphy1
CSID=msm_csid1
ISPIF=msm_ispif1
RDI=msm_vfe0_rdi0
VID=/dev/video0

mkdir -p "$OUT" || { echo "cannot create $OUT"; exit 1; }
say() { printf '\n=== %s\n' "$*"; }

edges() {
	media-ctl -d "$MDEV" -p 2>/dev/null | awk '
	/^- entity [0-9]+: / {
		e = $0
		sub(/^- entity [0-9]+: /, "", e)
		sub(/ \([0-9]+ pads?, [0-9]+ links?(, [0-9]+ routes?)?\)$/, "", e)
		next
	}
	/^[ \t]*pad[0-9]+:/ { p = $1; gsub(/[^0-9]/, "", p); next }
	/^[ \t]*(->|<-)/ {
		t = $0
		sub(/^[^"]*"/, "", t)
		sub(/".*/, "", t)
		q = $0
		sub(/.*":/, "", q)
		sub(/[^0-9].*/, "", q)
		f = ($0 ~ /\[ENABLED/) ? 1 : 0
		imm = ($0 ~ /IMMUTABLE/) ? 2 : 0
		if ($0 ~ /^[ \t]*->/)
			printf "%s:%s|%s:%s|%d\n", e, p, t, q, f + imm
		else
			printf "%s:%s|%s:%s|%d\n", t, q, e, p, f + imm
	}' | sort -u
}

# fmt_on ENTITY PAD -> "CODE/WxH" from the last media-ctl -p dump
fmt_on() {
	awk -v e="$1" -v p="$2" '
	/^- entity [0-9]+: / {
		cur = $0
		sub(/^- entity [0-9]+: /, "", cur)
		sub(/ \([0-9]+ pads?.*/, "", cur)
		pad = -1
		next
	}
	/^[ \t]*pad[0-9]+:/ { pad = $1; gsub(/[^0-9]/, "", pad); next }
	/\[stream:0 fmt:/ && cur == e && pad == p {
		l = $0
		sub(/.*\[stream:0 fmt:/, "", l)
		sub(/[^A-Za-z0-9_\/x].*/, "", l)
		print l
		exit
	}'
}

say kernel
uname -a; cat /proc/uptime

say "dmesg: camera stack"
dmesg | grep -iE 'camss|csiphy|csid|ispif|vfe|imx486|imx376|cci|dw976|eeprom' \
	| tee "$OUT/dmesg-cam.txt" | tail -30
echo "deferral lines: $(dmesg | grep -ciE 'deferred|-517')"

say "media topology (before)"
media-ctl -d "$MDEV" -p > "$OUT/media-ctl-boot.txt" 2>&1
edges > "$OUT/edges-boot.txt"
echo "entities: $(grep -c '^- entity' "$OUT/media-ctl-boot.txt")  edges: $(grep -c . "$OUT/edges-boot.txt")"

say "cam -l (libcamera)"
cam -l > "$OUT/cam-l.txt" 2>&1
sed -n '/Available cameras:/,$p' "$OUT/cam-l.txt"
grep -q 'imx486' "$OUT/cam-l.txt" || echo "NOTE: imx486 not in cam -l output"

# ------------------------------------------------------------- link control --
say "links: exactly one path on"
{
	printf '%s:0|%s:0\n' "$SENSOR" "$PHY"
	printf '%s:1|%s:0\n' "$PHY" "$CSID"
	printf '%s:1|%s:0\n' "$CSID" "$ISPIF"
	printf '%s:1|%s:0\n' "$ISPIF" "$RDI"
} > "$OUT/path.txt"

edges > "$OUT/edges-now.txt"
awk -F'|' -v pf="$OUT/path.txt" '
	BEGIN { while ((getline l < pf) > 0) want[l] = 1 }
	{
		key = $1 "|" $2
		flags = $3 + 0
		imm = int(flags / 2)
		cur = flags % 2
		if (imm) next
		w = (key in want) ? 1 : 0
		if (w == cur) next
		s = $1; sp = $1
		sub(/^.*:/, "", sp); sub(/:[0-9]+$/, "", s)
		d = $2; dp = $2
		sub(/^.*:/, "", dp); sub(/:[0-9]+$/, "", d)
		printf "\"%s\":%s->\"%s\":%s[%d]\n", s, sp, d, dp, w
	}' "$OUT/edges-now.txt" > "$OUT/links.cmds"

echo "link commands: $(grep -c . "$OUT/links.cmds" || true)"
while IFS= read -r l; do
	[ -n "$l" ] || continue
	out=$(media-ctl -d "$MDEV" --link "$l" 2>&1)
	[ -n "$out" ] && printf '  %s -> %s\n' "$l" "$out"
done < "$OUT/links.cmds"

edges > "$OUT/edges-after-links.txt"
echo "non-immutable enabled links: $(awk -F'|' '($3+0)%2==1 && ($3+0)<2' "$OUT/edges-after-links.txt" | wc -l)"
awk -F'|' '($3+0)%2==1 && ($3+0)<2 { print "  " $0 }' "$OUT/edges-after-links.txt"

# ------------------------------------------------------------------ formats --
say "formats: ask, then propagate what the sensor really reports"
media-ctl -d "$MDEV" --set-v4l2 "\"$SENSOR\":0[fmt:SRGGB10_1X10/4032x3016]" 2>&1 | sed 's/^/  sensor /'
media-ctl -d "$MDEV" -p > "$OUT/.fmt-probe.txt" 2>&1
SFMT=$(fmt_on "$SENSOR" 0 < "$OUT/.fmt-probe.txt")
[ -n "$SFMT" ] || { echo "cannot read the sensor format back"; exit 1; }
CODE=${SFMT%/*}
SIZE=${SFMT#*/}
case "$CODE" in
	SRGGB10_1X10) FOURCC=pRAA ;;
	SGRBG10_1X10) FOURCC=pgAA ;;
	SGBRG10_1X10) FOURCC=pGBA ;;
	SBGGR10_1X10) FOURCC=pBAA ;;
	*) echo "unexpected mbus code $CODE"; exit 1 ;;
esac
echo "sensor reports: $CODE/$SIZE  -> v4l2 fourcc $FOURCC"
for e in "$PHY" "$CSID" "$ISPIF" "$RDI"; do
	for pad in 0 1; do
		out=$(media-ctl -d "$MDEV" --set-v4l2 "\"$e\":$pad[fmt:$CODE/$SIZE]" 2>&1)
		[ -n "$out" ] && printf '  %s:%s %s\n' "$e" "$pad" "$out"
	done
done

say "media topology (after)"
media-ctl -d "$MDEV" -p > "$OUT/media-ctl-after.txt" 2>&1
awk '
	/^- entity/ { e = $0; sub(/^- entity [0-9]+: /, "", e); sub(/ \([0-9]+ pads?.*/, "", e); next }
	/\[stream:0 fmt:/ {
		l = $0; sub(/.*\[stream:0 fmt:/, "", l); sub(/[ \t].*/, "", l)
		printf "  %-18s %s\n", e, l
	}' "$OUT/media-ctl-after.txt" | grep -E "imx486|msm_csiphy1|msm_csid1|msm_ispif1|msm_vfe0_rdi0"

# ------------------------------------------------------------------ capture --
say capture
W=${SIZE%x*}; H=${SIZE#*x}
v4l2-ctl -d "$VID" --get-fmt-video > "$OUT/fmt-video-before.txt" 2>&1
timeout 60 v4l2-ctl -d "$VID" \
	--set-fmt-video=width=$W,height=$H,pixelformat=$FOURCC \
	--stream-mmap=1 --stream-skip=3 --stream-count=1 \
	--stream-to="$OUT/frame.raw" > "$OUT/capture.txt" 2>&1
rc=$?
echo "v4l2-ctl rc=$rc (${W}x${H} $FOURCC)"
cat "$OUT/capture.txt"
dmesg | tail -20 | tee "$OUT/dmesg-capture.txt"

say result
ls -l "$OUT"
[ -s "$OUT/frame.raw" ] || { echo "NO FRAME: $OUT/frame.raw missing or empty (rc=$rc)"; exit 1; }
bytes=$(wc -c < "$OUT/frame.raw")
echo "frame.raw bytes=$bytes"
sha256sum "$OUT/frame.raw"
set -- $(od -An -tu1 -N 262144 "$OUT/frame.raw" | awk '{for(i=1;i<=NF;i++){v=$i;n++;s+=v;if(n==1||v<mn)mn=v;if(n==1||v>mx)mx=v}} END{printf "%d %d %d %d",mn,mx,s/n,n}')
echo "first 256KiB: min=$1 max=$2 mean=$3 samples=$4"
[ "$2" -gt "$1" ] && echo "FRAME CAPTURED: $OUT/frame.raw ($bytes bytes)" || { echo "FRAME IS FLAT (min=max=$1)"; exit 1; }
