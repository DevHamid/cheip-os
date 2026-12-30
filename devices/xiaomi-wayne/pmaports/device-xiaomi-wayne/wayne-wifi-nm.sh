#!/bin/sh
# Give NetworkManager the Wi-Fi credentials the standalone supplicant already has.
#
# Two things own wlan0 on this image. /etc/wpa_supplicant/wpa_supplicant-wlan0.conf
# associates at boot and it works - 18714 beacons, 3.8 MB received. NetworkManager
# comes up later, takes the device over, finds no profile of its own and asks the
# station to leave. Read on the phone, 2026-12-22, t=2129 (~35 min after boot):
#
#   wlan0: deauthenticating from 94:83:c4:15:13:9a by local choice (Reason: 3=DEAUTH_LEAVING)
#   wlan0: failed to remove key (0, ...) from hardware (-5)
#   ath10k_snoc 18800000.wifi: failed to send qmi config: -110
#   ath10k_snoc 18800000.wifi: failed to enable wcn3990: -110
#   ath10k_snoc 18800000.wifi: Could not init hif: -110
#
# From then on every WLAN_CE interrupt stays frozen, the station's inactive time
# grows to hours and any WMI command times out: on WCN3990 one down/up is
# unrecoverable until a reboot. So the takeover does not just drop the link, it
# kills Wi-Fi for the rest of the boot.
#
# The shell talks to NetworkManager (nmcli) for Wi-Fi, so NM has to be the owner.
# This copies the PSK into an NM profile once and stops the standalone supplicant
# so the two cannot fight. The secret stays on the phone: nothing here prints it
# and nothing here writes it anywhere but NM's own keyfile.
set -e
CONF=/etc/wpa_supplicant/wpa_supplicant-wlan0.conf
[ -f "$CONF" ] || { echo "wayne-wifi: no $CONF, nothing to migrate"; exit 0; }
# local.d runs early; NetworkManager's D-Bus name may not be up yet. Wait for it
# rather than fail, because a boot where this did not run is the boot where the
# takeover kills the radio.
i=0
while [ "$i" -lt 30 ] && ! nmcli -t general status >/dev/null 2>&1; do
	sleep 1
	i=$((i + 1))
done
# NetworkManager persists the wifi radio off (NetworkManager.state), and the
# rfkill soft-block it applied at shutdown survives into the next boot, so the
# radio came up blocked before any association and NM reported WIFI disabled.
# Unblock it and turn the NM radio on before anything else (do not let set -e
# abort the rest if NM is still starting).
rfkill unblock wifi 2>/dev/null || rfkill unblock all 2>/dev/null || true
nmcli radio wifi on >/dev/null 2>&1 || true
# One owner first: remove the standalone supplicant from the default runlevel
# even if there are no credentials to migrate (fresh boot), and do not rely on
# rc-update alone (it is missing from the PATH of some scripts): drop the
# runlevel link too.
rc-update del wpa_supplicant default >/dev/null 2>&1 || true
rm -f /etc/runlevels/default/wpa_supplicant
rc-service wpa_supplicant stop >/dev/null 2>&1 || true
ssid=$(sed -n 's/^[[:space:]]*ssid="\(.*\)"/\1/p' "$CONF" | head -1)
psk=$(sed -n 's/^[[:space:]]*psk="\(.*\)"/\1/p' "$CONF" | head -1)
if [ -z "$ssid" ] || [ -z "$psk" ]; then
	echo "wayne-wifi: no ssid/psk in $CONF, nothing to migrate"; exit 0
fi
if nmcli -t -f NAME connection show 2>/dev/null | grep -qxF "$ssid"; then
	echo "wayne-wifi: NetworkManager already has '$ssid'"
else
	nmcli connection add type wifi ifname wlan0 con-name "$ssid" ssid "$ssid" >/dev/null
	nmcli connection modify "$ssid" wifi-sec.key-mgmt wpa-psk wifi-sec.psk "$psk" >/dev/null
	nmcli connection modify "$ssid" connection.autoconnect yes >/dev/null
	echo "wayne-wifi: NetworkManager now owns '$ssid'"
fi
echo "wayne-wifi: standalone supplicant stopped (NetworkManager starts its own)"
