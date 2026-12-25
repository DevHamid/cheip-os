#!/bin/sh
# cam-bringup.sh - prove the camera stack on a running wayne (Mi 6X) kernel.
#
# Card t_45f80fdb. Run as root on the phone. Nothing here writes a partition.
#   sh cam-bringup.sh [outdir]          default /tmp/cam
#   WANT=2016x1508 sh cam-bringup.sh    pick a smaller mode
#
# What it proves, in order:
#   1. camss and cci bound, and the sensors answered on the CCI bus
#   2. the media graph, saved to disk (boot state and after setup)
#   3. exactly one path enabled sensor -> csiphy -> csid -> ispif -> vfe/RDI,
#      every entity on it carrying one agreed format
#   4. one raw Bayer frame streamed from that path and saved to disk
#
# Why it does not just call v4l2-ctl:
#
#   camss_link_entities() (drivers/media/platform/qcom/camss/camss.c) creates
#   EVERY csiphy->csid, csid->ispif and ispif->vfe link, and
#   camss_parse_ports() only ever links a sensor to the csiphy its endpoint
#   names. So after boot the graph is cross-linked: csiphy1 reaches csid0..3,
#   each csid reaches ispif0..3, each ispif line reaches every VFE RDI. A
#   stream with all of them enabled is ambiguous, and camss resolves upstream
#   by the first enabled remote pad, so it can pick the wrong CSID.
#
#   The sensor also clamps whatever size it is asked for to one of its own
#   modes (imx486: 4032x3016 or 2016x1508). Asking the sensor for 1280x960 and
#   the rest of the pipeline for 1280x960 leaves the link formats disagreeing
#   and link_validate() refuses the stream. This script therefore reads the
#   format back from the sensor and propagates THAT.
#
#   Entity and pad names used here are from the 7.2.15-sdm660 tree:
#     msm_csiphy<N>   pads 0 sink / 1 source   camss-csiphy.c:795
#     msm_csid<N>     pads 0 sink / 1 source   camss-csid.c:1370
#     msm_ispif<N>    pads 0 sink / 1 source   camss-ispif.c:1398, 4 lines on
#                                              CAMSS_660 (camss-ispif.c:1119)
#     msm_vfe0_rdi<N> pads 0 sink / 1 source   camss-vfe.c:2077 (i=0..2),
#                                              msm_vfe0_pix is i=3
#     msm_vfe0_video<N>                        camss-vfe.c:2121
#     sensor          "imx486 3-0010" etc.     v4l2_i2c_subdev_init: name is
#                                              "<driver> <bus>-<addr>"

set -u

OUT=${1:-/tmp/cam}
MDEV=${MDEV:-/dev/media0}
WANT=${WANT:-4032x3016}
CODE=${CODE:-SBGGR10_1X10}
WANT_W=${WANT%x*}
WANT_H=${WANT#*x}

say() { printf '\n=== %s\n' "$*"; }
die() { printf '\nFAIL: %s\n' "$*" >&2; exit "${2:-1}"; }

mkdir -p "$OUT" || die "cannot create $OUT"

# ---------------------------------------------------------------- preflight --
say "preflight"
for t in media-ctl v4l2-ctl; do
	command -v "$t" >/dev/null 2>&1 || die "$t missing (v4l-utils)"
	printf '%s: %s\n' "$t" "$(command -v "$t")"
done
[ -e "$MDEV" ] || die "no $MDEV - camss did not register a media device"

say "kernel"
uname -a
cat /proc/version 2>/dev/null

say "dmesg: camera stack"
dmesg 2>/dev/null | grep -iE 'camss|csiphy|csid|ispif|vfe|imx376|imx486|cci|dw976|eeprom|v4l2' | tail -60 \
	| tee "$OUT/dmesg-cam.txt"
dmesg 2>/dev/null | grep -iqE 'probe.*(-517|EPROBE_DEFER)' \
	&& echo "WARNING: -EPROBE_DEFER in dmesg - a supplier never arrived"

say "i2c: CCI buses and clients"
ls -l /sys/bus/i2c/devices/ 2>&1 | tee "$OUT/i2c.txt"
for d in imx486 imx376 dw9768; do
	printf '%s: ' "$d"
	ls /sys/bus/i2c/drivers/"$d"/ 2>/dev/null | tr '\n' ' '
	echo
done

say "v4l2 devices"
v4l2-ctl --list-devices 2>&1 | tee "$OUT/v4l2-devices.txt"

# ----------------------------------------------------------------- topology --
# media-ctl -p gives entities as "- entity N: NAME (X pads, Y links)", pads as
# "\tpadP: Sink|Source" and links as "\t\t-> \"target\":pad [ENABLED]".
# Edges are normalised to "src:pad|dst:pad|enabled" (IMMUTABLE links are
# dropped: media-ctl cannot change them and they need no change).

edges() {
	awk '
	/^- entity [0-9]+: / {
		e = $0
		sub(/^- entity [0-9]+: /, "", e)
		sub(/ \([0-9]+ pads?, [0-9]+ links?\)$/, "", e)
		next
	}
	/^[ 	]*pad[0-9]+:/ { p = $1; gsub(/[^0-9]/, "", p); next }
	/^[ 	]*->/ {
		# every link is printed on its source side, so this side alone
		# gives each edge exactly once, with its real flags.
		if ($0 ~ /IMMUTABLE/) next
		t = $0
		sub(/^[^"]*"/, "", t)
		sub(/".*/, "", t)
		q = $0
		sub(/.*":/, "", q)
		sub(/[^0-9].*/, "", q)
		f = ($0 ~ /\[ENABLED\]/) ? 1 : 0
		printf "%s:%s|%s:%s|%d\n", e, p, t, q, f
	}
	'
}

# format printed on a given pad of a given entity: "CODE/WxH" or empty
fmt_on() {
	awk -v e="$1" -v p="$2" '
	/^- entity [0-9]+: / {
		cur = $0
		sub(/^- entity [0-9]+: /, "", cur)
		sub(/ \([0-9]+ pads?, [0-9]+ links?\)$/, "", cur)
		pad = -1
		next
	}
	/^[ \t]*pad[0-9]+:/ { pad = $1; gsub(/[^0-9]/, "", pad); next }
	/\[fmt:/ && cur == e && pad == p {
		l = $0
		sub(/.*\[fmt:/, "", l)
		sub(/[^A-Za-z0-9_x\/].*/, "", l)
		print l
		exit
	}
	'
}

say "media topology (boot state)"
media-ctl -d "$MDEV" -p 2>&1 | tee "$OUT/media-ctl-boot.txt"
media-ctl -d "$MDEV" -p 2>/dev/null | edges > "$OUT/edges-boot.txt" \
	|| die "cannot parse the media graph"

# ------------------------------------------------------------------- sensor --
# Rear MAIN first (imx486 on cci_i2c1), then any imx376 (rear aux / front).
SENSOR=$(sed -n 's/^- entity [0-9]*: \(imx486 [0-9]*-[0-9a-f]*\).*/\1/p' \
	"$OUT/media-ctl-boot.txt" | head -1)
[ -n "$SENSOR" ] || SENSOR=$(sed -n 's/^- entity [0-9]*: \(imx376 [0-9]*-[0-9a-f]*\).*/\1/p' \
	"$OUT/media-ctl-boot.txt" | head -1)
[ -n "$SENSOR" ] || die "no imx486/imx376 entity in the media graph - sensor driver did not bind"
echo "SENSOR=$SENSOR"

# Which csiphy does the sensor actually feed? Ask the graph, do not assume.
PHY=$(awk -F'|' -v s="$SENSOR:0" '$1 == s { print $2; exit }' "$OUT/edges-boot.txt" \
	| sed 's/:.*//')
[ -n "$PHY" ] || die "$SENSOR:0 has no link to a csiphy - camss endpoint parsing failed"
echo "CSIPHY=$PHY"

# CSID and ISPIF line index follow the CSIPHY index (csiphyN -> csidN ->
# ispif line N); both are cross-linked in the graph, so pick them explicitly.
IDX=$(printf '%s' "$PHY" | sed 's/^msm_csiphy//')
CSID="msm_csid$IDX"
ISPIF="msm_ispif$IDX"
grep -q "^- entity [0-9]*: $CSID " "$OUT/media-ctl-boot.txt" || die "no entity $CSID"
grep -q "^- entity [0-9]*: $ISPIF " "$OUT/media-ctl-boot.txt" || die "no entity $ISPIF"
# RDI0 of VFE0 is the capture line; every ISPIF line can reach it.
RDI=msm_vfe0_rdi0
grep -q "^- entity [0-9]*: $RDI " "$OUT/media-ctl-boot.txt" \
	|| RDI=$(sed -n 's/^- entity [0-9]*: \(msm_vfe[0-9]*_rdi[0-9]\).*/\1/p' \
		"$OUT/media-ctl-boot.txt" | head -1)
[ -n "$RDI" ] || die "no msm_vfe*_rdi* entity"

RDIIDX=$(printf '%s' "$RDI" | sed 's/.*rdi//')
VIDENT="msm_vfe0_video$RDIIDX"
VID=$(awk -v e="$VIDENT" '
	/^- entity [0-9]+: / {
		cur = $0
		sub(/^- entity [0-9]+: /, "", cur)
		sub(/ \([0-9]+ pads?, [0-9]+ links?\)$/, "", cur)
		next
	}
	cur == e && /device node name/ { print $NF; exit }
	' "$OUT/media-ctl-boot.txt")
[ -n "$VID" ] || die "no video node for $VIDENT"

echo "PATH=$SENSOR -> $PHY -> $CSID -> $ISPIF -> $RDI -> $VIDENT ($VID)"

# ------------------------------------------------------- enable one path only --
# Turn every edge off except the four that make up the path above.
say "links: one path on, everything else off"
{
	printf '%s:0|%s:0\n' "$SENSOR" "$PHY"
	printf '%s:1|%s:0\n' "$PHY" "$CSID"
	printf '%s:1|%s:0\n' "$CSID" "$ISPIF"
	printf '%s:1|%s:0\n' "$ISPIF" "$RDI"
} > "$OUT/path.txt"

awk -F'|' -v pf="$OUT/path.txt" '
	BEGIN { while ((getline l < pf) > 0) want[l] = 1 }
	{
		key = $1 "|" $2
		on = (key in want) ? 1 : 0
		s = $1; sp = $1
		sub(/^.*:/, "", sp); sub(/:[0-9]+$/, "", s)
		d = $2; dp = $2
		sub(/^.*:/, "", dp); sub(/:[0-9]+$/, "", d)
		printf "\"%s\":%s->\"%s\":%s[%d]\n", s, sp, d, dp, on
	}
	' "$OUT/edges-boot.txt" > "$OUT/links.cmds"

nlinks=0
while IFS= read -r l; do
	media-ctl -d "$MDEV" --link "$l" >/dev/null 2>&1 || echo "link refused: $l"
	nlinks=$((nlinks + 1))
done < "$OUT/links.cmds"
echo "$nlinks link(s) set"

on=$(media-ctl -d "$MDEV" -p 2>/dev/null | edges | awk -F'|' '$3 == 1' | wc -l)
echo "enabled edges now: $on"

# ------------------------------------------------------------------ formats --
# Set the sensor first, then read back what it actually accepted.
say "formats: sensor $CODE/${WANT_W}x${WANT_H}, then read back"
media-ctl -d "$MDEV" --set-v4l2 "\"$SENSOR\":0[fmt:$CODE/${WANT_W}x${WANT_H}]" \
	|| echo "WARN: sensor refused ${WANT_W}x${WANT_H}"

SFMT=$(media-ctl -d "$MDEV" -p 2>/dev/null | fmt_on "$SENSOR" 0)
[ -n "$SFMT" ] || die "cannot read the format back from $SENSOR:0"
CODE=${SFMT%/*}
SIZE=${SFMT#*/}
W=${SIZE%x*}
H=${SIZE#*x}
echo "sensor accepted: $CODE/${W}x${H} (asked for ${WANT_W}x${WANT_H})"

for e in "$PHY" "$CSID" "$ISPIF" "$RDI"; do
	for pad in 0 1; do
		media-ctl -d "$MDEV" --set-v4l2 "\"$e\":$pad[fmt:$CODE/${W}x${H}]" 2>/dev/null \
			|| echo "  note: $e:$pad did not take a format"
	done
done

media-ctl -d "$MDEV" -p 2>&1 | tee "$OUT/media-ctl-after.txt" >/dev/null

# The RDI sink pad is the format the capture will really use.
RFMT=$(fmt_on "$RDI" 0 < "$OUT/media-ctl-after.txt")
[ -n "$RFMT" ] || die "no format on $RDI:0"
[ "$RFMT" = "$CODE/${W}x${H}" ] || \
	echo "WARN: $RDI:0 carries $RFMT, sensor carries $CODE/${W}x${H}"
echo "path format: $RFMT"

# ------------------------------------------------------------------ capture --
say "capture: one frame from $VID"
FMT=$(v4l2-ctl -d "$VID" --get-fmt-video 2>&1 | tee "$OUT/fmt-video.txt")
PW=$(printf '%s\n' "$FMT" | sed -n 's/.*Width\/Height *: *\([0-9]*\)\/.*/\1/p' | head -1)
PH=$(printf '%s\n' "$FMT" | sed -n 's/.*Width\/Height *: *[0-9]*\/\([0-9]*\).*/\1/p' | head -1)
PF=$(printf '%s\n' "$FMT" | sed -n "s/.*Pixel Format *: *'\(....\)'.*/\1/p" | head -1)
[ -n "$PW" ] && [ -n "$PH" ] && [ -n "$PF" ] || die "cannot read $VID format back"
echo "capture: ${PW}x${PH} fourcc '$PF'"

dmesg -C 2>/dev/null || true
v4l2-ctl -d "$VID" \
	--set-fmt-video=width=$PW,height=$PH,pixelformat=$PF \
	--stream-mmap=1 --stream-skip=3 --stream-count=1 \
	--stream-to="$OUT/frame.raw" 2>&1 | tee "$OUT/capture.txt"
rc=$?
dmesg 2>/dev/null | tail -30 | tee "$OUT/dmesg-capture.txt"

say "result"
ls -l "$OUT"
[ -s "$OUT/frame.raw" ] || die "NO FRAME ($OUT/frame.raw empty or missing), capture rc=$rc"

bytes=$(wc -c < "$OUT/frame.raw")
echo "frame.raw: $bytes bytes, ${PW}x${PH}"
sha256sum "$OUT/frame.raw" 2>/dev/null || md5sum "$OUT/frame.raw"

# A frame that is all zeroes or a single value is not a picture of anything.
# Sample the first 256 KiB: min, max, mean.
set -- $(od -An -tu1 -N 262144 "$OUT/frame.raw" \
	| awk '{ for (i = 1; i <= NF; i++) { v = $i; n++; s += v; if (n == 1 || v < mn) mn = v; if (n == 1 || v > mx) mx = v } }
	       END { if (n) printf "%d %d %d", mn, mx, s / n; else printf "0 0 0" }')
echo "first 256 KiB: min=$1 max=$2 mean=$3"
[ "$2" -gt "$1" ] || die "frame is flat (min=max=$1): no signal on the CSI line"

echo "FRAME CAPTURED: $OUT/frame.raw"
exit 0
