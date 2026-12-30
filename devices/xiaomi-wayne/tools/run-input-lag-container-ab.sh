#!/bin/sh
# run-input-lag-container-ab.sh - run the container A/B on the cheip phone from
# the bridge PC (100.86.22.114) via two SSH hops.
#
#   sh run-input-lag-container-ab.sh [--swiftshader]   # as-found -> stopped -> restore
#
# The probe is copied over as a base64 argument: a pipe through the two hops
# arrives as 0 bytes with rc=0 (wayne-connect.sh ssh + stdin), confirmed on the
# board (PROGRESS.md 2026-12-22, Wi-Fi board-fetch run).
#
# Prints each arm's KEY=VALUE block and writes a combined capture to
# /tmp/input-lag-container-ab-<date>.txt on the PC and to the workspace.

PC=100.86.22.114
PCKEY=/opt/data/profiles/shifu/home/.ssh/id_ed25519
PCSSH="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o IdentitiesOnly=yes -i $PCKEY devhamid@$PC"
OUT=/tmp/input-lag-container-ab-$(date -u +%Y%m%d-%H%M%S).txt
PROBE=$(cd "$(dirname "$0")" && pwd)/input-lag-container-ab.sh
[ -r "$PROBE" ] || { echo "run: $PROBE not found" >&2; exit 2; }
SWIFT=0
[ "$1" = "--swiftshader" ] && SWIFT=1

B64=$(base64 -w0 "$PROBE")
$PCSSH "echo '$B64' | base64 -d > /tmp/input-lag-container-ab.sh && chmod +x /tmp/input-lag-container-ab.sh" \
    || { echo "run: could not stage probe on PC hop" >&2; exit 2; }

run_arm() { # arm label
	$PCSSH "timeout 300 sh /tmp/input-lag-container-ab.sh '$1'" \
	    || echo "run: arm $1 failed"
}

{
echo "== input-lag container A/B: phone cheip@172.16.42.1 via PC $PC"
echo "== started $(date -u)  probe=$PROBE"
echo "== gate: only runs if cheip-helper exists / kernel 7.x; refuses the OpenWrt unit (192.168.1.1)"
echo
run_arm as-found
echo
run_arm stopped
echo
if [ "$SWIFT" = 1 ]; then
	run_arm swiftshader
	echo
fi
run_arm restore
echo
echo "== finished $(date -u)"
} | tee "$OUT"

echo "run: capture written to $OUT"
