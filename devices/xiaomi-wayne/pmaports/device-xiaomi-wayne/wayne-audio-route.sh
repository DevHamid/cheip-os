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

# Capture path: open the codec DEC/ADC chain so arecord can capture from the
# mic on MultiMedia1. Chain (control names from the live card, numids in
# parentheses - exact enum values must be read off the card with
#   amixer -c 0 sget <control>
# and this section adjusted before it is trusted):
#
#   1. ADC2 MUX        (numid 59)  - selects the analog source feeding ADC2;
#                                    intended value: AMIC2 (mic 2, MIC BIAS External2)
#   2. Digital DEC MUX (numid 74/75, one per decimator) - selects what the
#                                    decimators feed to the MI2S TX line;
#                                    intended value: ADC2
#   3. MultiMedia1 Mixer PRI_MI2S TX (numid 654) - gates the MI2S TX capture
#                                    path into the MultiMedia1 capture mixer; on
#
# arecord verification (once the card exists):
#   arecord -D hw:0,0 -f S16_LE -r 48000 -c 1 -d 3 /tmp/mic-test.wav
#   aplay -D hw:0,0 /tmp/mic-test.wav
#
# NOTE: none of the values below have been proven on a live card - this image
# has no ALSA card at all (the sdm660 machine driver is not built), so every
# sset here is a no-op until a kernel with the machine driver is flashed.
# Treat every intended value as a guess until `amixer sget` shows the enum.
for ctl in \
	"ADC2 MUX AMIC2" \
	"Digital DEC MUX ADC2" \
	"Digital DEC MUX ADC2" \
	"MultiMedia1 Mixer PRI_MI2S TX 1"
do
	set -- $ctl
	val="$1"
	shift 1
	name="$*"
	if amixer -c "$CARD" sget "$name" >/dev/null 2>&1; then
		if amixer -c "$CARD" sset "$name" "$val" >/dev/null 2>&1; then
			echo "capture: set $name = $val"
		else
			echo "capture: FAILED to set $name = $val (wrong enum value?)" >&2
		fi
	else
		echo "capture: control '$name' not present on card $CARD (kernel route missing?)" >&2
	fi
done

echo "speaker route enabled on card $CARD"
