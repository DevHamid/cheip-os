#!/bin/sh
# Give the wcn3990 a stable, per-unit Bluetooth address.
#
# Why this exists: this unit has no factory BD address anywhere.
# /persist/bluetooth is empty, the `bluetooth` partition holds only QCA
# firmware/NV, the device tree's `bluetooth` node has no local-bd-address and
# no nvmem-cells, and no Xiaomi OUI appears in cust/devinfo/misc/frp/persistbak.
# So the controller comes up with the locally-administered default
# 02:00:5D:5E:9C:D2 - the same on every unit of this model - and pairing and
# re-connection need one that does not change.
#
# This is NOT the factory address and must never be described as one. It is
# derived from the eMMC serial plus /etc/machine-id (both persistent per unit),
# with the locally-administered bit set and the multicast bit cleared.
#
# Verified on the phone 2026-12-26: after applying, `hciconfig hci0` read
# `BD Address: 0A:84:40:2D:2B:75` and `btmgmt find` discovered a real device.
#
# Usage: wayne-bt-addr.sh [hci0]
# Exits 0 when the address is already correct or has been applied.

set -u

HCI="${1:-hci0}"
IDX="${HCI#hci}"

# The wcn3990 can be soft-blocked (the shell re-applies the saved Bluetooth
# state through rfkill), which makes `btmgmt power on` a silent no-op and
# leaves hci0 DOWN after the address is applied. Unblock first so the
# power-on below actually takes effect. No-op (and harmless) if rfkill is
# already clear or the tool is absent.
rfkill unblock bluetooth 2>/dev/null || true

if ! command -v btmgmt >/dev/null 2>&1; then
	echo "wayne-bt-addr: btmgmt not installed, leaving the address alone" >&2
	exit 0
fi

if [ ! -e "/sys/class/bluetooth/$HCI" ]; then
	echo "wayne-bt-addr: $HCI does not exist" >&2
	exit 0
fi

serial=$(cat /sys/class/mmc_host/mmc1/mmc1:0001/serial 2>/dev/null || true)
mid=$(cat /etc/machine-id 2>/dev/null || true)

if [ -z "$serial" ] || [ -z "$mid" ]; then
	echo "wayne-bt-addr: no eMMC serial or machine-id, leaving the address alone" >&2
	exit 0
fi

# 32-bit eMMC serial as 8 hex digits + two bytes of machine-id = six bytes.
s=$(printf '%08x' "$((serial))")
m1=$(printf '%s' "$mid" | cut -c1-2)
m2=$(printf '%s' "$mid" | cut -c3-4)

b1=$(printf '%s' "$s" | cut -c1-2)
b2=$(printf '%s' "$s" | cut -c3-4)
b3=$(printf '%s' "$s" | cut -c5-6)
b4=$(printf '%s' "$s" | cut -c7-8)
# Locally administered (0x02), unicast (clear 0x01).
b1=$(printf '%02x' $(( (0x$b1 | 0x02) & 0xfe )))

want=$(printf '%s:%s:%s:%s:%s:%s' "$b1" "$b2" "$b3" "$b4" "$m1" "$m2")

have=$(hciconfig "$HCI" 2>/dev/null | awk '/BD Address/{print tolower($3)}')
if [ "$have" = "$(printf '%s' "$want" | tr 'A-F' 'a-f')" ]; then
	echo "wayne-bt-addr: $HCI already at $want"
	exit 0
fi

# btmgmt only accepts a public address while the controller is down, and the
# controller must be brought back up afterwards or Bluetooth is left dead.
btmgmt -i "$IDX" power off >/dev/null 2>&1 || true
if ! btmgmt -i "$IDX" public-addr "$want" 2>&1 | grep -q "Set Public Address complete"; then
	echo "wayne-bt-addr: controller rejected $want, powering back on unchanged" >&2
	btmgmt -i "$IDX" power on >/dev/null 2>&1 || true
	exit 1
fi
btmgmt -i "$IDX" power on >/dev/null 2>&1 || true

# The power-on can return "Invalid Index" while the controller is resetting;
# retry once, then judge by the address actually reported. hciconfig prints
# the address in upper case, so normalise before comparing.
readback() {
	hciconfig "$HCI" 2>/dev/null | awk '/BD Address/{print tolower($3)}'
}

have=$(readback)
if [ "$have" != "$(printf '%s' "$want" | tr 'A-F' 'a-f')" ]; then
	btmgmt -i "$IDX" power on >/dev/null 2>&1 || true
	sleep 1
	have=$(readback)
fi

if [ "$have" = "$(printf '%s' "$want" | tr 'A-F' 'a-f')" ]; then
	echo "wayne-bt-addr: $HCI set to $want (derived, not a factory address)"
	exit 0
fi

echo "wayne-bt-addr: wanted $want, controller reports '$have'" >&2
exit 1
