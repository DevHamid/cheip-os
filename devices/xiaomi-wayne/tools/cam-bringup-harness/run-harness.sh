#!/bin/sh
# Run cam-bringup.sh against a model of the SDM660 camss media graph.
#
# No phone, no kernel, no root: python3 models what
# drivers/media/platform/qcom/camss creates in 7.2.15-sdm660 (three csiphys,
# four csids, four ispif lines, two VFEs x three RDIs + pix, and every
# cross-link camss_link_entities() makes), plus the two behaviours that decide
# whether a capture works:
#   * a sensor clamps whatever size it is asked for to one of its own modes
#   * camss refuses to stream when the two ends of an enabled link disagree
#
# usage: sh run-harness.sh [path/to/cam-bringup.sh]
#
# Exit 0 only when every case behaves.

set -u
here=$(cd "$(dirname "$0")" && pwd)
script=${1:-$(dirname "$here")/cam-bringup.sh}
[ -f "$script" ] || { echo "no such script: $script" >&2; exit 2; }

PATH="$here/bin:$PATH"
export PATH
tmp=$(mktemp -d) || exit 2
trap 'rm -rf "$tmp"' EXIT
touch "$tmp/media0"
fails=0

case_run() { # $1 = case name, $2.. = VAR=value
	name=$1; shift
	env HARNESS_STATE="$tmp/$name.state" MDEV="$tmp/media0" "$@" \
		sh "$script" "$tmp/$name" > "$tmp/$name.log" 2>&1
}

expect() { # $1 = case, $2 = grep pattern, $3 = what
	if grep -q "$2" "$tmp/$1.log"; then
		echo "PASS $1: $3"
	else
		echo "FAIL $1: $3 (no match for $2)"
		fails=$((fails + 1))
	fi
}

expect_not() { # $1 = case, $2 = pattern that must NOT appear
	if grep -q "$2" "$tmp/$1.log"; then
		echo "FAIL $1: must not contain $2"
		fails=$((fails + 1))
	else
		echo "PASS $1: no $2"
	fi
}

# 1. graph fully cross-linked at boot (the real default: every csiphy reaches
#    every csid). The script must cut it down to one path.
case_run boot-on HARNESS_BOOT=on
expect boot-on '^PATH=imx486 3-0010 -> msm_csiphy1 -> msm_csid1 -> msm_ispif1 -> msm_vfe0_rdi0' \
	'rear main imx486 takes csiphy1/csid1/ispif1/rdi0'
expect boot-on '^enabled edges now: 4$' 'exactly one 4-link path left enabled'
expect boot-on '^FRAME CAPTURED' 'a frame was written'

# 2. graph starts with nothing enabled - same result, no reliance on defaults
case_run boot-off HARNESS_BOOT=off
expect boot-off '^enabled edges now: 4$' 'exactly one 4-link path enabled'
expect boot-off '^FRAME CAPTURED' 'a frame was written'

# 3. a size the sensor does not have is clamped by the driver and the rest of
#    the pipeline must follow, not stay at the requested size
case_run clamp HARNESS_BOOT=on WANT=1280x960
expect clamp '^sensor accepted: SBGGR10_1X10/2016x1508' 'sensor clamped 1280x960 to 2016x1508'
expect clamp '^path format: SBGGR10_1X10/2016x1508' 'pipeline took the clamped size'
expect clamp '^capture: 2016x1508 fourcc .pBAA.' 'capture used the clamped size and packed 10-bit'

# 4. a flat frame is not a picture: the script must refuse it
case_run flat HARNESS_BOOT=on HARNESS_FLAT=1
expect flat '^FAIL: frame is flat' 'flat frame rejected'
expect_not flat '^FRAME CAPTURED' 'no frame claimed'

# 5. no camss media device at all
case_run nomdev HARNESS_BOOT=on MDEV="$tmp/absent"
expect nomdev 'camss did not register a media device' 'missing /dev/mediaN reported'

echo
if [ "$fails" -ne 0 ]; then
	echo "$fails case(s) FAILED"
	exit 1
fi
echo "all harness cases passed"
