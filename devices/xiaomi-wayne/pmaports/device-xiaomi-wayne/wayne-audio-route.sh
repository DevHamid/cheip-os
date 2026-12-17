#!/bin/sh
# Enable the speaker path on the Mi 6X mainline port.
#
# Why this is needed: the ASoC machine driver (qcom,sdm660-sndcard) has no
# default FE->BE route, so opening MultiMedia1 fails with
#   "ASoC: no backend DAIs enabled for MultiMedia1,
#    possibly missing ALSA mixer-based routing or UCM profile"
# until something turns on a backend. The speaker backend on this board is
# PRI_MI2S_RX (the internal PM660L/WCD codec path), and its route control is
# "PRI_MI2S_RX Audio Mixer MultiMedia1".
#
# Verified on device: after enabling it, aplay -D hw:0,0 plays, and the owner
# confirmed sound from the speaker. This script is what the image will run at
# boot until a proper UCM profile for the X6X card exists.

set -e

CARD="${1:-0}"

# Turn on every FE->BE route that targets the primary MI2S speaker path, for
# the front-end DAIs a desktop or console session will use.
for ctl in \
	"PRI_MI2S_RX Audio Mixer MultiMedia1" \
	"PRI_MI2S_RX Audio Mixer MultiMedia2" \
	"PRI_MI2S_RX Audio Mixer MultiMedia3"
do
	if amixer -c "$CARD" sget "$ctl" >/dev/null 2>&1; then
		amixer -c "$CARD" sset "$ctl" 1 >/dev/null 2>&1 || true
		echo "enabled: $ctl"
	fi
done

# The internal codec. spmi pm660 codec version 4 is reported in dmesg.
for ctl in \
	"RX1 Mix Digital Volume 80" \
	"RX2 Mix Digital Volume 80"
do
	set -- $ctl
	vol="$2"
	shift 2
	name="$*"
	if amixer -c "$CARD" sget "$name" >/dev/null 2>&1; then
		amixer -c "$CARD" sset "$name" "80" >/dev/null 2>&1 || true
	fi
done

echo "speaker route enabled on card $CARD"
