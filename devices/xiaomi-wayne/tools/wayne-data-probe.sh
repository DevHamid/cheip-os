#!/bin/sh
# wayne-data-probe.sh — one read-only pass over the mobile-data path of the
# Xiaomi Mi 6X (wayne), to run ON THE PHONE (or via the owner's PC hop).
#
#   sh wayne-data-probe.sh            read-only: everything the data path
#                                     depends on, plus the modem's current
#                                     data call and where the packets are
#   sh wayne-data-probe.sh up         apply the modem's current WDS call to
#                                     rmnet_ipa0 (via wayne-data-up if present,
#                                     else by hand), then ping
#
# Read-only mode never writes to the modem or the network; it does not need
# root (qmicli/mmcli/ip read and /sys read as the user). `up` needs root for
# the ip/route step and re-executes through passwordless doas/sudo, exactly
# like the other device probes. It never runs mmcli --simple-connect (that
# asserts this modem's firmware) and never touches a partition or userdata.
#
# Output: /tmp/wayne-data-probe.txt. Exit codes:
#   0  everything present and consistent (and, with `up`, a ping answered)
#   1  a gate failed (no modem, no netdev, no address, ping failed)
#   2  not root for `up` and no passwordless doas/sudo, or usage error
#   3  could not read the modem over QMI (qmicli refused or timed out)
#
# Env: IFACE=rmnet_ipa0 QMI_DEV=qrtr://0 APN=<apn> PING_TARGET=8.8.8.8
#      PING_COUNT=10 REPORT=/tmp/wayne-data-probe.txt

IFACE="${IFACE:-rmnet_ipa0}"
QMI_DEV="${QMI_DEV:-qrtr://0}"
PING_TARGET="${PING_TARGET:-8.8.8.8}"
PING_COUNT="${PING_COUNT:-10}"
REPORT="${REPORT:-/tmp/wayne-data-probe.txt}"
MODE=probe
for a in "$@"; do
	case $a in
		probe) MODE=probe ;;
		up) MODE=up ;;
		*) echo "usage: $0 [probe|up]" >&2; exit 2 ;;
	esac
done

# ---------- root for `up` ---------------------------------------------------
if [ "$MODE" = up ] && [ "$(id -u)" != 0 ]; then
	SUDO=""
	for c in doas sudo; do
		if command -v "$c" >/dev/null 2>&1 && $c -n true 2>/dev/null; then
			SUDO=$c
			break
		fi
	done
	[ -n "$SUDO" ] || { echo "wayne-data-probe: not root and no passwordless doas/sudo" >&2; exit 2; }
	exec $SUDO sh "$0" "$@"
fi

have() { command -v "$1" >/dev/null 2>&1; }
to() { t=$1; shift; if have timeout; then timeout "$t" "$@"; else "$@"; fi }
: > "$REPORT" || { echo "cannot write $REPORT" >&2; exit 2; }
say() { printf '%s\n' "$*" | tee -a "$REPORT"; }
pass() { say "PASS  $*"; }
fail() { say "FAIL  $*"; }
note() { say "NOTE  $*"; }
FAILED=0

say "== wayne data probe $(date -u '+%Y-%m-%dT%H:%M:%SZ') mode=$MODE =="
say "identity: $(uname -r)  $(cat /proc/device-tree/model 2>/dev/null | tr -d '\0')"

# 1. ModemManager's view of the modem and the SIM's own bearer
say "== ModemManager =="
if have mmcli && mmcli -L >/dev/null 2>&1; then
	mmcli -m 0 -K 2>/dev/null | grep -E \
		'^modem\.(generic\.(state|signal-quality\.value|access-technologies\.value\[1\]|sim)|3gpp\.(operator-name|operator-code)|3gpp\.eps\.initial-bearer\.settings\.(apn|username|password))' |
		sed 's/^/  /' >> "$REPORT"
	note "mmcli -m 0 lists the modem (state/operator/sim above)"
else
	fail "mmcli -L shows no modem (or mmcli is missing)"
	FAILED=1
fi

# 2. The modem's own current data call, straight over QMI
say "== modem data call (qmicli --wds-get-current-settings) =="
if have qmicli; then
	cur=$(to 20 qmicli -d "$QMI_DEV" --wds-get-current-settings 2>&1) || { fail "qmicli WDS did not answer ($QMI_DEV)"; FAILED=1; cur=""; }
	[ -n "$cur" ] && printf '%s\n' "$cur" | sed 's/^/  /' >> "$REPORT"
	addr=$(printf '%s\n' "$cur" | sed -n 's/.*[Ii][Pp][Vv]4 address: *//p')
	mask=$(printf '%s\n' "$cur" | sed -n 's/.*[Ii][Pp][Vv]4 subnet mask: *//p')
	if [ -n "$addr" ] && [ "$addr" != "0.0.0.0" ]; then
		note "the modem has an ACTIVE data call ($addr$mask)"
		CALL_UP=1
	else
		fail "the modem reports no active IPv4 call (it is attached but has no call to apply; try 'wayne-data-up start')"
		FAILED=1
		CALL_UP=0
	fi
else
	fail "qmicli not installed"
	FAILED=1
fi

# 3. The data netdev
say "== data netdev $IFACE =="
if [ -e "/sys/class/net/$IFACE" ]; then
	drv=$(readlink "/sys/class/net/$IFACE/device/driver" 2>/dev/null | sed 's/.*\///')
	say "  driver : ${drv:-none}"
	say "  state  : $(cat "/sys/class/net/$IFACE/operstate" 2>/dev/null || echo unknown)"
	say "  mtu    : $(cat "/sys/class/net/$IFACE/mtu" 2>/dev/null || echo unknown)"
	say "  addr   : $(ip -4 -o addr show dev "$IFACE" 2>/dev/null | awk '{print $4}' | head -n1 || echo none)"
	say "  tx_packets: $(cat "/sys/class/net/$IFACE/statistics/tx_packets" 2>/dev/null || echo 0)"
	say "  rx_packets: $(cat "/sys/class/net/$IFACE/statistics/rx_packets" 2>/dev/null || echo 0)"
	[ "$drv" = ipa ] || { fail "netdev driver is '$drv' (ModemManager needs 'ipa')"; FAILED=1; }
else
	fail "$IFACE does not exist (ipa2_lite not bound?)"
	FAILED=1
fi

# 4. Routing and NetworkManager's profile APN
say "== routing / profile =="
d=$(ip -4 route show default 2>/dev/null | head -n1)
say "  default : ${d:-none}"
rs=$(ip -4 route show 2>/dev/null | head -n5 | tr '\n' ' ')
say "  routes  : ${rs:-none}"
if have nmcli; then
	apn=$(nmcli -t -f gsm.apn connection show "Mobile data" 2>/dev/null | sed 's/^gsm\.apn://')
	simapn=$(mmcli -m 0 -K 2>/dev/null | sed -n 's/^modem\.3gpp\.eps\.initial-bearer\.settings\.apn  *: *//p' | tr -d ' ')
	say "  profile APN : ${apn:-<none>}"
	say "  SIM APN     : ${simapn:-<none>}"
	if [ -n "$simapn" ] && [ "$apn" != "$simapn" ]; then
		fail "profile APN '$apn' differs from the SIM's '$simapn' (run the shell's Mobile data toggle once, or:)"
		fail "  nmcli connection modify \"Mobile data\" gsm.apn \"$simapn\""
		FAILED=1
	fi
fi

# 5. Kernel evidence
say "== dmesg (ipa / rmnet / assert) =="
dmesg 2>/dev/null | grep -iE 'ipa2|ipa-lite|14780000\.ipa|rmnet|q6v5|assert|BAM pipe' | tail -n 20 | sed 's/^/  /' >> "$REPORT"

# ---------- `up`: apply the modem's call and ping ---------------------------
if [ "$MODE" = up ]; then
	say "== apply + ping =="
	if [ -x /usr/libexec/cheip/wayne-data-up ]; then
		note "using the installed helper"
		/usr/libexec/cheip/wayne-data-up up 2>&1 | sed 's/^/  /' >> "$REPORT"
	else
		note "helper not installed; applying by hand"
		[ "$CALL_UP" = 1 ] || { fail "no call to apply (run 'wayne-data-up start')"; exit 1; }
		cidr="${addr}${mask}"
		gw=$(printf '%s\n' "$cur" | sed -n 's/.*[Ii][Pp][Vv]4 gateway: *//p')
		ip -4 -o addr show dev "$IFACE" 2>/dev/null | grep -q "inet $cidr " || ip addr add "$cidr" dev "$IFACE" 2>&1 | sed 's/^/  /' >> "$REPORT"
		ip link set "$IFACE" up 2>/dev/null
		[ -n "$gw" ] && [ "$gw" != "0.0.0.0" ] && ip route replace default via "$gw" dev "$IFACE" 2>&1 | sed 's/^/  /' >> "$REPORT"
	fi
	say "  addr now : $(ip -4 -o addr show dev "$IFACE" 2>/dev/null | awk '{print $4}' | head -n1)"
	tx0=$(cat "/sys/class/net/$IFACE/statistics/tx_packets" 2>/dev/null || echo 0)
	rx0=$(cat "/sys/class/net/$IFACE/statistics/rx_packets" 2>/dev/null || echo 0)
	if have ping; then
		if ping -c "$PING_COUNT" -W 5 "$PING_TARGET" >/dev/null 2>&1; then
			pass "ping $PING_TARGET ($PING_COUNT) answered"
		else
			fail "ping $PING_TARGET did not answer"
			FAILED=1
		fi
	else
		fail "ping not installed"
		FAILED=1
	fi
	tx1=$(cat "/sys/class/net/$IFACE/statistics/tx_packets" 2>/dev/null || echo 0)
	rx1=$(cat "/sys/class/net/$IFACE/statistics/rx_packets" 2>/dev/null || echo 0)
	say "  tx delta: $((tx1 - tx0))   rx delta: $((rx1 - rx0))"
	[ "$tx1" -gt "$tx0" ] && pass "tx_packets moved (data left on $IFACE)" || { fail "tx_packets did not move"; FAILED=1; }
	[ "$rx1" -gt "$rx0" ] && pass "rx_packets moved (data came back on $IFACE)" || note "rx_packets did not move (upstream may not reply, not an IPA fault)"
fi

say "== result: $([ "$FAILED" = 0 ] && echo PASS || echo FAIL) =="
[ "$FAILED" = 0 ] && exit 0 || exit 1
