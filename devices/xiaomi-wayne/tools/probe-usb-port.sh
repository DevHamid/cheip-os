#!/bin/sh
# probe-usb-port.sh - read-only USB-C / charger / UDC snapshot for wayne (Mi 6X).
#
# Run it once per cable orientation (unplugged, normal, flipped) and keep the
# four blocks together: the per-orientation comparison is the evidence, not any
# single block. Nothing here writes to the phone.
#
#   sh probe-usb-port.sh            # snapshot
#   sh probe-usb-port.sh label-a    # same, tagged so the blocks are separable
#
# Unprivileged as `cheip` works for everything except a live `dmesg`; the shell
# republishes the kernel log at /run/cheip-www/log.txt, which is used instead.

TAG=${1:-snap}

printf '== run %s at %s (uptime %ss, %s)\n' \
	"$TAG" "$(date -u '+%Y-%m-%dT%H:%M:%SZ')" \
	"$(cut -d' ' -f1 /proc/uptime)" "$(uname -r)"

# --- the charger block (PM660 SMB2). This is where CC detection lives on this
# port: usb_type changing SDP<->DCP<->CDP is the only userspace-visible sign
# that the cable's CC pins were read.
C=/sys/class/power_supply/pm660-charger
if [ -d "$C" ]; then
	echo "-- charger $C"
	for f in online status usb_type current_max current_now voltage_now \
		 charge_behaviour health model_name manufacturer; do
		[ -f "$C/$f" ] && echo "   $f=$(cat "$C/$f" 2>/dev/null)"
	done
else
	echo "-- charger $C: MISSING (list: $(ls /sys/class/power_supply 2>/dev/null | tr '\n' ' '))"
fi

# --- the pack, for a mA-in vs mA-out comparison
B=/sys/class/power_supply/battery
if [ -d "$B" ]; then
	echo "-- pack $B"
	for f in capacity status current_now voltage_now temp; do
		[ -f "$B/$f" ] && echo "   $f=$(cat "$B/$f" 2>/dev/null)"
	done
fi

# --- the controller: state=configured means the gadget is bound and the host
# has enumerated it (data path up).
echo "-- udc"
for u in /sys/class/udc/*; do
	[ -e "$u" ] || { echo "   (none)"; break; }
	echo "   $(basename "$u") state=$(cat "$u/state" 2>/dev/null)" \
	     "speed=$(cat "$u/current_speed" 2>/dev/null)" \
	     "max=$(cat "$u/maximum_speed" 2>/dev/null)"
done

echo "-- gadget"
for g in /sys/kernel/config/usb_gadget/*; do
	[ -d "$g" ] || continue
	echo "   $(basename "$g") UDC=$(cat "$g/UDC" 2>/dev/null)" \
	     "id=$(cat "$g/idVendor" 2>/dev/null):$(cat "$g/idProduct" 2>/dev/null)" \
	     "funcs=$(ls "$g/functions" 2>/dev/null | tr '\n' ',')"
done

echo "-- usb0"
N=/sys/class/net/usb0
if [ -d "$N" ]; then
	echo "   operstate=$(cat "$N/operstate" 2>/dev/null)" \
	     "carrier=$(cat "$N/carrier" 2>/dev/null)" \
	     "rx=$(cat "$N/statistics/rx_packets" 2>/dev/null)" \
	     "tx=$(cat "$N/statistics/tx_packets" 2>/dev/null)"
else
	echo "   (no usb0)"
fi

# --- expected to be EMPTY on this port: no Type-C port controller driver.
echo "-- typec class: $(ls /sys/class/typec/ 2>/dev/null | tr '\n' ' ')(empty or absent is the expected result)"

# --- kernel log lines that matter, from the republished ring buffer
L=/var/log/cheip-kmsg.log
[ -r "$L" ] || L=/run/cheip-www/log.txt
echo "-- kmsg ($L)"
if [ -r "$L" ]; then
	grep -aiE 'smb|pm660-charger|typec|dwc3|qusb2|extcon|usb-plugin' "$L" 2>/dev/null \
		| tail -12 | cut -c1-150
else
	echo "   (kernel log not readable)"
fi
echo "== end $TAG"
