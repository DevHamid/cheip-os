#!/bin/sh
# Stop the Mi 6X from presenting itself as a Bluetooth audio device.
#
# Why this exists (owner report, 0.6.47): "Bluetooth works. Yeah can send files,
# but still detect as audio devices. So when connect to other devices. Is like
# tws." The phone's Class of Device is already Phone/Smartphone (0x5a020c), and
# OBEX file transfer works (bluetoothd activates /usr/lib/bluetooth/obexd on
# demand). What makes another phone show it as headphones is the A2DP *Sink*
# profile: Alpine's bluez-alsa-openrc ships
#     BLUEALSA_CONF="-S -p a2dp-source -p a2dp-sink --all-codecs"
# so bluealsad registers a Sink media endpoint, bluez turns that into the
# Audio Sink SDP record (UUID 0x110b) and the remote draws a headset/TWS icon.
# An Android phone is an A2DP *Source* (it sends audio to headphones, 0x110a);
# it never receives audio over A2DP. Dropping `-p a2dp-sink` keeps sending
# audio to headphones/TWS and removes the "I am a speaker" advertisement.
#
# /etc/conf.d/bluealsa is owned by bluez-alsa-openrc, so the device package
# cannot ship its own copy (apk would report a file conflict). It is edited in
# place at boot, idempotently, and bluealsa is restarted only when the file
# actually changed or the daemon still runs with the sink profile.
set -u

CONF=/etc/conf.d/bluealsa
WANT_LINE='BLUEALSA_CONF="-S -p a2dp-source --all-codecs"'

[ -f "$CONF" ] || { echo "wayne-bt-profile: $CONF missing, nothing to do"; exit 0; }

cur=$(sed -n 's/^[[:space:]]*BLUEALSA_CONF=//p' "$CONF" | tail -n 1)
case "$cur" in
*a2dp-sink*)
	echo "wayne-bt-profile: dropping the A2DP Sink profile (was: BLUEALSA_CONF=$cur)"
	# replace the first uncommented BLUEALSA_CONF= line, keep everything else
	sed -i "s|^[[:space:]]*BLUEALSA_CONF=.*|$WANT_LINE|" "$CONF"
	;;
esac

# bluealsa logs its command line; restart it when it still runs with the sink
# profile (the conf edit above is not noticed by an already running daemon).
if pid=$(cat /run/bluealsa.pid 2>/dev/null) && [ -n "$pid" ] && [ -d "/proc/$pid" ]; then
	cmdline=$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null)
	case "$cmdline" in
	*a2dp-sink*)
		echo "wayne-bt-profile: restarting bluealsa to drop a2dp-sink"
		rc-service bluealsa restart >/dev/null 2>&1 || {
			kill "$pid" 2>/dev/null
			sleep 1
			rc-service bluealsa start >/dev/null 2>&1
		}
		;;
	esac
fi

# report the result so the boot log shows the profile actually in use
if pid=$(cat /run/bluealsa.pid 2>/dev/null) && [ -n "$pid" ] && [ -d "/proc/$pid" ]; then
	echo "wayne-bt-profile: bluealsa now: $(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null)"
else
	echo "wayne-bt-profile: bluealsa is not running (starts on demand)"
fi
