#!/bin/sh
# Give wlan0 a stable, per-unit MAC address at start.
#
# Why this exists: ath10k_snoc picks a random wlan0 MAC on every boot
# (kernel log "invalid MAC address; choosing random", addr_assign_type=3)
# when the Wi-Fi node in the device tree carries no local-mac-address.
# A single value in the shared DTS would give every Mi 6X the same address,
# so the address is taken from the phone itself at start instead:
#
#   1. the modem's own board MAC (qmicli --dms-get-mac-address=wlan): the
#      factory address of this unit. Once read, it is saved in
#      /var/lib/cheip/wlan-mac so later boots do not depend on the modem
#      being up yet.
#   2. when the modem does not answer in time and nothing is saved, an
#      address derived from the eMMC serial + /etc/machine-id (the same
#      inputs wayne-bt-addr.sh uses, different bytes), with the
#      locally-administered bit set. This is NOT the factory address and
#      must not be called one; it only keeps the unit's address stable.
#
# Verified on the phone 2027-01-01: ip link set dev wlan0 address is accepted
# while wlan0 is up (ath10k_snoc), and the derived/board value reads back in
# /sys/class/net/wlan0/address.
#
# Usage: wayne-wifi-mac.sh [wlan0]
# Exits 0 when the interface already carries the wanted address, or when it
# has been applied.

set -u

IFACE="${1:-wlan0}"
CACHE=/var/lib/cheip/wlan-mac
LOG=/var/log/wayne-wifi-mac.log
QMI_DEV="qrtr://0"

log() { echo "$(date '+%F %T') $*" >> "$LOG" 2>/dev/null || echo "wayne-wifi-mac: $*" >&2; }

# A MAC the kernel will accept for a unicast interface: 6 hex pairs, not all
# zero, not multicast.
valid_mac() {
	printf '%s' "$1" | grep -qiE '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' || return 1
	case "$1" in
		00:00:00:00:00:00|01:00:5e:*|33:33:*) return 1 ;;
	esac
	# the multicast bit is the low bit of the first octet (an odd last
	# hex digit of the first pair)
	case "$(printf '%s' "$1" | cut -c2)" in
		0|2|4|6|8|a|c|e) return 0 ;;   # multicast bit clear
	esac
	return 1
}

# The factory Wi-Fi MAC as the modem reports it (DMS, no SIM needed).
qmi_mac() {
	timeout 8 qmicli -d "$QMI_DEV" --dms-get-mac-address=wlan 2>/dev/null \
		| grep -oE '([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}' | head -1 \
		| tr 'A-F' 'a-f'
}

# Locally-administered address from persistent per-unit inputs: the 32-bit
# eMMC serial (4 bytes) + two bytes of machine-id (chars 5-8, distinct from
# the chars 1-4 wayne-bt-addr.sh uses so the two radios never share a MAC).
derived_mac() {
	serial=$(cat /sys/class/mmc_host/mmc*/mmc*:0001/serial 2>/dev/null | head -1)
	mid=$(cat /etc/machine-id 2>/dev/null)
	[ -n "$serial" ] && [ -n "$mid" ] || return 1
	s=$(printf '%08x' "$((serial))")
	m1=$(printf '%s' "$mid" | cut -c5-6)
	m2=$(printf '%s' "$mid" | cut -c7-8)
	[ ${#s} -eq 8 ] && [ ${#m1} -eq 2 ] && [ ${#m2} -eq 2 ] || return 1
	b1=$(printf '%s' "$s" | cut -c1-2)
	b2=$(printf '%s' "$s" | cut -c3-4)
	b3=$(printf '%s' "$s" | cut -c5-6)
	b4=$(printf '%s' "$s" | cut -c7-8)
	# Locally administered (0x02), unicast (clear 0x01).
	b1=$(printf '%02x' $(( (0x$b1 | 0x02) & 0xfe )))
	printf '%s:%s:%s:%s:%s:%s' "$b1" "$b2" "$b3" "$b4" "$m1" "$m2"
}

want=""
if [ -r "$CACHE" ]; then
	c=$(tr -d ' \r\n' < "$CACHE" | tr 'A-F' 'a-f')
	valid_mac "$c" && want="$c"
fi
if [ -z "$want" ]; then
	c=$(qmi_mac || true)
	if valid_mac "$c"; then
		want="$c"
		mkdir -p "${CACHE%/*}" 2>/dev/null
		printf '%s\n' "$want" > "$CACHE" 2>/dev/null || true
		log "factory board MAC from modem: $want"
	fi
fi
if [ -z "$want" ]; then
	c=$(derived_mac || true)
	if valid_mac "$c"; then
		want="$c"
		log "modem gave no MAC; using serial-derived address $want (not factory)"
	fi
fi
if [ -z "$want" ]; then
	log "no board MAC from modem and no serial/machine-id to derive one; leaving wlan0 alone"
	exit 1
fi

# wlan0 appears once ath10k_snoc has loaded; wait for it (bounded).
i=0
while [ "$i" -lt 30 ] && [ ! -e "/sys/class/net/$IFACE" ]; do
	sleep 1
	i=$((i + 1))
done
if [ ! -e "/sys/class/net/$IFACE" ]; then
	log "$IFACE did not appear within 30s; address $want not applied"
	exit 1
fi

have=$(cat "/sys/class/net/$IFACE/address" 2>/dev/null | tr 'A-F' 'a-f')
if [ "$have" = "$want" ]; then
	log "$IFACE already at $want"
	exit 0
fi

# mac80211 refuses a MAC change while the netdev is administratively up
# (EBUSY). At boot, before anything associated, a down/set/up is safe (the
# same transition NetworkManager will make when it brings the link up).
# Never do it on a connected link: on WCN3990 a down/up after association is
# not recoverable (wayne-wifi-nm.sh).
if ! ip link set dev "$IFACE" address "$want" 2>>"$LOG"; then
	if [ "$(cat "/sys/class/net/$IFACE/carrier" 2>/dev/null)" = "1" ]; then
		log "$IFACE is connected and refused a live MAC change; leaving it at $have"
		exit 1
	fi
	ip link set dev "$IFACE" down 2>>"$LOG" || exit 1
	if ! ip link set dev "$IFACE" address "$want" 2>>"$LOG"; then
		ip link set dev "$IFACE" up 2>>"$LOG" || true
		log "ip link set $IFACE address $want failed even while down (was $have)"
		exit 1
	fi
	ip link set dev "$IFACE" up 2>>"$LOG" || exit 1
fi

now=$(cat "/sys/class/net/$IFACE/address" 2>/dev/null | tr 'A-F' 'a-f')
if [ "$now" = "$want" ]; then
	log "$IFACE address set: $have -> $want"
	exit 0
fi
log "the address did not take: wanted $want, reads ${now:-empty} (was $have)"
exit 1
