#!/bin/sh
# run-phone.sh - run a script on the wayne phone (cheip-os) through the PC hop.
#   ssh pc "PHONE_SCRIPT=<b64> [PHONE_ROOT=1] sh -s" < run-phone.sh
# Phone: USB-ECM gadget 172.16.42.1 (PC side 172.16.42.7), password auth only.
# Names are per-caller ($$) because other workers share /tmp on the PC and on
# the phone; a shared askpass path fails with "Text file busy".
set -eu
S="ssh -4 -o PubkeyAuthentication=no -o PreferredAuthentications=password \
 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
 -o ConnectTimeout=10 -o NumberOfPasswordPrompts=1 cheip@172.16.42.1"
ASK=/tmp/ask-dbgk.$$.sh
REM=/tmp/ph-dbgk.$$.sh
printf '#!/bin/sh\necho 147147\n' > "$ASK"
chmod 700 "$ASK"
trap 'rm -f "$ASK"' EXIT
export SSH_ASKPASS=$ASK SSH_ASKPASS_REQUIRE=force DISPLAY=:0
: "${PHONE_SCRIPT:?PHONE_SCRIPT (base64) not set}"
WANT=$(printf '%s' "$PHONE_SCRIPT" | base64 -d | sha256sum | cut -d' ' -f1)
timeout 60 $S "echo $PHONE_SCRIPT | base64 -d > $REM; chmod 700 $REM; sha256sum $REM" 2>&1 \
	| grep -v 'Warning: Permanently' | tee /tmp/stage.$$.out >&2
GOT=$(tr -d '\r' < /tmp/stage.$$.out | grep -oE '^[0-9a-f]{64}' || true)
rm -f /tmp/stage.$$.out
[ "$GOT" = "$WANT" ] || { echo "STAGE FAILED (got '$GOT' want '$WANT')" >&2; exit 3; }
if [ "${PHONE_ROOT:-0}" = 1 ]; then
	timeout 300 $S "printf '147147\n' | sudo -S -p '' sh $REM 2>&1" 2>&1 | grep -v 'Warning: Permanently'
else
	timeout 300 $S "sh $REM 2>&1" 2>&1 | grep -v 'Warning: Permanently'
fi
