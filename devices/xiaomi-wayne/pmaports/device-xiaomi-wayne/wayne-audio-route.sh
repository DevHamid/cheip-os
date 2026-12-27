#!/bin/sh
# Apply the Mi 6X (wayne) ASoC routes at boot, for images that do not run a
# UCM session.
#
# Why this exists: the sdm660 machine driver (sound/soc/qcom/sm8250.c,
# compatible qcom,sdm660-sndcard, gated by CONFIG_SND_SOC_SM8250) has no
# default FE->BE route, so opening a PCM fails with
#   "ASoC: no backend DAIs enabled for MultiMedia1, possibly missing ALSA
#    mixer-based routing or UCM profile"
# until something turns a backend on.
#
# Hardware paths on this board (the wayne DTS is the jasmine DTS plus three
# lines, so the links are identical):
#
#   speaker      PRI_MI2S_RX  -> tas2557 (external amp, &blsp_i2c6 @0x4c)
#   earpiece     LPI_MI2S_RX_0 -> pm660l analog codec (EAR) + digital codec
#   headphones   LPI_MI2S_RX_0 -> same, HPHL/HPHR
#   microphone   LPI_MI2S_TX_3 -> pm660l analog codec ADC -> digital DEC
#
# Front ends: MultiMedia1 is playback (hw:0,0) and MultiMedia2 is capture
# (hw:0,1). A front end carries ONE backend at a time, so the TX route must
# never be written on MultiMedia1 - it would displace the speaker route and
# leave the phone silent after boot.
#
# The speaker is NOT on the internal codec: PRI_MI2S_RX feeds the TAS2557.
# An earlier version of this script said otherwise and used control names that
# do not exist on the X6X card ("ADC2 MUX AMIC2", "Digital DEC MUX",
# "MultiMedia1 Mixer PRI_MI2S TX"). Every amixer call was therefore a silent
# no-op. The names and enum values below are taken from the drivers
# (q6routing.c, msm8916-wcd-digital.c, msm8916-wcd-analog.c) and from the UCM
# profiles sdm660-mainline ships for the same codec family; see
# research/AUDIO-ROUTES.md. None of it has been observed on a live X6X card
# yet (the phone currently boots ImmortalWrt, not this image).
#
# Usage: wayne-audio-route.sh [card] [all|playback|capture]
# Exits 1 when a control is missing or rejected, or when the card is absent,
# so a route that did not apply is visible instead of silently "enabled".
# /etc/local.d/wayne-audio-route.start guards on /proc/asound/card0.

CARD="${1:-0}"
MODE="${2:-all}"

if [ ! -e "/proc/asound/card$CARD" ]; then
	echo "wayne-audio-route: no /proc/asound/card$CARD (machine driver not loaded)" >&2
	exit 1
fi

applied=0
failed=0

# setc <control name> <value>
setc() {
	if amixer -c "$CARD" cset "name=$1" "$2" >/dev/null 2>&1; then
		echo "wayne-audio-route: $1 = $2"
		applied=$((applied + 1))
	else
		echo "wayne-audio-route: MISSING or rejected: $1 = $2" >&2
		failed=$((failed + 1))
	fi
}

case "$MODE" in
all|playback)
	# Speaker: FE mixer -> PRI_MI2S_RX -> TAS2557. Proven audible on
	# 2026-12-20 with this one control. This is a pswitch control: the value
	# must be "on", not 1 (amixer rejects 1 on a pswitch and the route stays off).
	setc "PRI_MI2S_RX Audio Mixer MultiMedia1" on
	# 0..15 maps to -28..+2 dB on the TAS2557 (2 dB steps); 14 is 0 dB.
	# 9 is -10 dB and is the ceiling: at 14 a full-scale tone from the phone
	# speaker is painful, and nothing upstream attenuates it (the shell's
	# volume slider is built for the Lumia's RX3 codec and does not reach this
	# control), so the mixer has to be the limit. Verified on the phone
	# 2026-12-26: cset to 9 reads back values=9 and -10 dB on card X6X.
	setc "Speaker Playback Volume" 9
	# Internal codec output stage, used by earpiece and headphones.
	setc "Digital RX1 Digital Volume" 84
	;;
esac

case "$MODE" in
all|capture)
	# Internal mic: analog ADC -> digital decimator -> LPI MI2S TX3.
	# ADC1/AMIC is the built-in mic on jasmine's shipped profile; if the
	# recording is silent, the wired source may instead be AMIC2 (then:
	# ADC2 MUX INP2 + Digital DEC1 MUX ADC2).
	#
	# The TX route MUST land on MultiMedia2, never MultiMedia1. A front end
	# carries one backend at a time, so "MultiMedia1 Mixer LPI_MI2S_TX_3"
	# switches "PRI_MI2S_RX Audio Mixer MultiMedia1" back off - measured on
	# the phone 2026-12-26: values=on before, values=off after - which
	# silently kills the speaker on every boot in the default `all` mode.
	# MultiMedia1 is the playback front end (hw:0,0); capture is the second
	# PCM, hw:0,1.
	setc "MultiMedia2 Mixer LPI_MI2S_TX_3" on
	setc "Digital CIC1 MUX" AMIC
	setc "Digital DEC1 MUX" ADC1
	;;
esac

# Re-assert the speaker route last, so no ordering can leave it off. This is
# idempotent and costs one mixer write when playback mode already did it.
case "$MODE" in
all|playback)
	setc "PRI_MI2S_RX Audio Mixer MultiMedia1" on
	;;
esac

echo "wayne-audio-route: card $CARD, mode $MODE, $applied applied, $failed failed"
[ "$failed" -eq 0 ] || exit 1
exit 0
