#!/bin/sh
# Audio card and UCM2 check for begonia (read-only by default).
# Usage on the phone: sudo sh /var/tmp/ucm-check.sh [--tone]
#   --tone  enables HiFi/Speaker through UCM and plays 2 s of 1 kHz on hw:0,0
#
# Card names in mainline (mt6785-mt6359.c):
#   CARD_NAME   "mt6785-mt6359"  -> longname "mt6785-mt6359"
#   DRIVER_NAME "mt6785_mt6359"  -> ALSA driver "mt6785_mt6359"
#   ALSA id is the shortname with non alnum chars dropped: "mt6785mt6359"
# UCM2 lookup (ucm.conf): conf.d/<driver>/<longname>.conf, then
# conf.d/<driver>/<driver>.conf  ->  conf.d/mt6785_mt6359/*.conf
# All routes come from the begonia-support package (sources/begonia-audio/ucm2).
# Also checks the amplifier chain (Buffy round 27): only
# /lib/firmware/tfa98xx.cnt is needed (the GPL driver tfa98xx.c only requests
# fw_name, default "tfa98xx.cnt"; mono.cnt is not loaded by anyone), the
# snd_soc_tfa98xx module and its fw_name / speaker_att parameters (module
# default 10, stock Android container 4) and a bounded dmesg excerpt.
# Controls are checked with "amixer controls" (ctl API, full kcontrol names),
# not with "amixer scontrols": the simple mixer strips the " Volume"/" Switch"
# suffix ("Headset Volume" would show up as "Headset") and only lists
# iface=MIXER controls, while the snd_jack kctls are iface=CARD read-only
# booleans (Headphone Jack, Headset Mic Jack). Values are read with "cget".
CARD=0
TONE=0
[ "${1:-}" = "--tone" ] && TONE=1
fail=0
ok() { printf 'ok   %s\n' "$*"; }
bad() { printf 'FAIL %s\n' "$*"; fail=1; }
skip() { printf 'skip %s\n' "$*"; }

echo '=== /proc/asound/cards ==='
cat /proc/asound/cards 2>/dev/null || true
echo '=== /proc/asound/pcm ==='
cat /proc/asound/pcm 2>/dev/null | head -n 20
ID=$(sed -n 's/^ *[0-9][0-9]* \[\([^ ]*\).*/\1/p' /proc/asound/cards 2>/dev/null | head -n 1)
[ -n "$ID" ] || ID=mt6785mt6359
echo "card id: $ID"
if [ "$ID" = "mt6785mt6359" ]; then ok "card id"; else bad "card id is $ID, expected mt6785mt6359"; fi
[ -r /sys/class/sound/card$CARD ] || bad "no /sys/class/sound/card$CARD"
if [ -r /proc/asound/card$CARD/id ]; then
	echo "card$CARD/id: $(cat /proc/asound/card$CARD/id)"
fi

echo '=== amplifier (TFA9874 on I2C6) ==='
FW=/lib/firmware/tfa98xx.cnt
if [ -r "$FW" ]; then
	sz=$(wc -c < "$FW" 2>/dev/null | tr -d ' ')
	if [ "${sz:-0}" -gt 0 ]; then
		ok "firmware $FW ($sz bytes)"
	else
		bad "firmware $FW is empty (begonia-import-firmware.service copies it)"
	fi
else
	bad "firmware missing: $FW (begonia-import-firmware.service copies it from vendor on first boot)"
fi
if grep -q '^snd_soc_tfa98xx' /proc/modules 2>/dev/null || [ -d /sys/module/snd_soc_tfa98xx ]; then
	ok "module snd_soc_tfa98xx loaded"
else
	bad "module snd_soc_tfa98xx not loaded (lsmod | grep tfa)"
fi
if [ -d /sys/module/snd_soc_tfa98xx/parameters ]; then
	for p in fw_name speaker_att; do
		if [ -r "/sys/module/snd_soc_tfa98xx/parameters/$p" ]; then
			v=$(cat "/sys/module/snd_soc_tfa98xx/parameters/$p" 2>/dev/null)
			case "$p:$v" in
				fw_name:tfa98xx.cnt) ok "fw_name=$v" ;;
				fw_name:*) bad "fw_name=$v (expected tfa98xx.cnt; driver default is tfa98xx.cnt)" ;;
				speaker_att:4) ok "speaker_att=$v (stock Android value)" ;;
				speaker_att:*) ok "speaker_att=$v (module default is 10; stock Android uses 4)" ;;
			esac
		else
			skip "no /sys/module/snd_soc_tfa98xx/parameters/$p"
		fi
	done
else
	skip 'module parameters not readable (/sys/module/snd_soc_tfa98xx/parameters)'
fi
if command -v dmesg >/dev/null 2>&1; then
	dm=$(dmesg 2>/dev/null)
	if [ -z "$dm" ]; then
		skip 'dmesg not readable (dmesg_restrict?); run as root: dmesg | grep -iE "tfa98|mt6359|mt6785|asoc"'
	else
		lines=$(printf '%s\n' "$dm" | grep -iE 'tfa98|mt6359|mt6785|asoc' | tail -n 15)
		if [ -n "$lines" ]; then
			printf '%s\n' "$lines"
		fi
		if printf '%s\n' "$lines" | grep -qiE 'Failed to read Revision register|Unsupported device revision'; then
			bad "TFA9874 does not answer on I2C6 (Revision register); check GPIO45/46 and reset GPIO24"
		elif [ -z "$lines" ]; then
			skip 'no tfa98/mt6359/mt6785/asoc lines in dmesg (ring buffer rotated?)'
		else
			ok "dmesg has amplifier/SoC lines (see above)"
		fi
	fi
else
	skip 'dmesg not installed'
fi

echo '=== UCM2 files ==='
for f in /usr/share/alsa/ucm2/MediaTek/mt6785/HiFi.conf \
	/usr/share/alsa/ucm2/MediaTek/mt6785/init.conf \
	/usr/share/alsa/ucm2/MediaTek/mt6785/mt6785-mt6359.conf \
	/usr/share/alsa/ucm2/conf.d/mt6785_mt6359/mt6785-mt6359.conf \
	/usr/share/alsa/ucm2/conf.d/mt6785_mt6359/mt6785_mt6359.conf; do
	if [ -r "$f" ]; then ok "UCM $f"; else bad "UCM missing: $f (begonia-support not installed?)"; fi
done

UCM_OK=0
if command -v alsaucm >/dev/null 2>&1; then
	for C in "$ID" "hw:$CARD"; do
		if [ "$UCM_OK" = 1 ]; then break; fi
		out=$(alsaucm -c "$C" list _verbs 2>&1)
		case "$out" in
			*HiFi*) UCM_CARD=$C; UCM_OK=1; printf 'alsaucm -c %s list _verbs:\n%s\n' "$C" "$out" ;;
		esac
	done
	[ "$UCM_OK" = 1 ] || bad "alsaucm could not open the UCM for $ID or hw:$CARD"
else
	skip 'alsaucm not installed (alsa-utils)'
fi

echo '=== mixer controls ==='
CTL=$(amixer -c$CARD controls 2>/dev/null)
if [ -z "$CTL" ]; then
	bad "amixer -c$CARD controls returned no controls"
else
	LIST='ADDA_DL_CH1 DL1_CH1
ADDA_DL_CH2 DL1_CH2
DAC In Mux
I2S3_CH1 DL1_CH1
I2S3_CH1 DL1_CH2
I2S3_CH1 Shift
RCV Mux
HP Mux
MISO0_MUX
MISO1_MUX
UL_SRC_MUX
UL1_CH1 ADDA_UL_CH1
UL1_CH2 ADDA_UL_CH1
UL1_CH1 ADDA_UL_CH2
UL1_CH2 ADDA_UL_CH2
ADC_L_Mux
PGA_L_Mux
Handset Volume
Headset Volume
PGA1 Volume
Headphone Jack
Headset Mic Jack'
	OLDIFS=$IFS
	IFS='
'
	for c in $LIST; do
		if printf '%s\n' "$CTL" | grep -Fq ",name='$c'"; then ok "control $c"; else bad "control missing: $c"; fi
	done
	IFS=$OLDIFS
fi

echo '=== current values ==='
show_val() {
	label=$1
	shift
	out=$(amixer -c$CARD cget "$@" 2>&1)
	v=$(printf '%s\n' "$out" | sed -n 's/^ *: values=/values=/p' | head -n 1)
	[ -n "$v" ] || v=$(printf '%s\n' "$out" | tr '\n' ' ' | cut -c1-140)
	printf '%s: %s\n' "$label" "$v"
}
for c in 'ADDA_DL_CH1 DL1_CH1' 'I2S3_CH1 DL1_CH1' 'I2S3_CH1 DL1_CH2' 'I2S3_CH1 Shift' 'RCV Mux' 'HP Mux' 'DAC In Mux' 'MISO0_MUX' 'ADC_L_Mux' 'PGA_L_Mux' 'Handset Volume' 'Headset Volume' 'PGA1 Volume'; do
	show_val "$c" "name='$c'"
done
for c in 'Headphone Jack' 'Headset Mic Jack'; do
	show_val "$c" "iface=CARD,name='$c'"
done

if [ "$TONE" = 1 ]; then
	echo '=== tone (HiFi/Speaker via UCM, 1 kHz, hw:'"$CARD"',0) ==='
	if [ "$UCM_OK" = 1 ]; then
		alsaucm -c "$UCM_CARD" set _verb HiFi set _enadev Speaker 2>&1
		if [ -r /var/tmp/tone1k-m20.wav ]; then
			aplay -q -D hw:$CARD,0 /var/tmp/tone1k-m20.wav || bad 'aplay failed'
		else
			speaker-test -D hw:$CARD,0 -c 2 -t sine -f 1000 -l 1 -p 2000000 >/dev/null 2>&1 || bad 'speaker-test failed'
		fi
		alsaucm -c "$UCM_CARD" reset >/dev/null 2>&1 || true
	else
		skip 'UCM not available, no tone'
	fi
fi

if [ "$fail" = 0 ]; then echo 'RESULT: ok'; else echo 'RESULT: FAIL'; fi
exit "$fail"
