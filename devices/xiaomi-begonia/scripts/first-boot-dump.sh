#!/bin/sh
# First-boot dump helper for begonia (read-only, for Buffy B4/B5)
# Run on the phone (Linux booted) or via adb shell. Prints everything
# the B5 checklist needs, verbatim, so Buffy can paste it into 11.
set -u
echo '=== uname ==='; uname -a
echo '=== cmdline ==='; cat /proc/cmdline 2>/dev/null || true
echo '=== dmesg panel/drm/backlight ==='; dmesg 2>/dev/null | grep -iE 'panel|drm|backlight' | head -n 80 || true
echo '=== drm class ==='; ls -l /sys/class/drm/ 2>/dev/null || true
echo '=== dri dev ==='; ls -l /dev/dri/ 2>/dev/null || true
echo '=== cheip-shell ==='; systemctl status cheip-shell.service --no-pager 2>&1 | head -n 40 || true
echo '=== cheip-shell journal ==='; journalctl -u cheip-shell.service -b --no-pager 2>/dev/null | tail -n 100 || true
echo '=== firmware import ==='; systemctl status begonia-import-firmware.service --no-pager 2>&1 | head -n 30 || true
echo '=== firmware files ==='; ls -l /lib/firmware/soc1_0_ram_wifi_2a_1_hdr.bin /lib/firmware/WMT_SOC.cfg /lib/firmware/wifi.cfg 2>&1 || true
echo '=== connectivity ==='; systemctl status begonia-wmt begonia-wifi begonia-bt begonia-modem --no-pager 2>&1 | head -n 80 || true
echo '=== connectivity journal ==='; journalctl -u begonia-wmt -u begonia-wifi -u begonia-modem -b --no-pager 2>/dev/null | tail -n 100 || true
echo '=== user pipewire ==='; systemctl --user status pipewire pipewire-pulse wireplumber --no-pager 2>&1 | head -n 40 || true
echo '=== user manager (unidad de sistema user@10000) ==='; systemctl status user@10000.service --no-pager 2>&1 | head -n 20 || true
echo '=== modemmanager ==='; systemctl status ModemManager --no-pager 2>&1 | head -n 30 || true; mmcli -L 2>&1 || true
echo '=== touchscreen (root: nvt/firmware/input) ==='; dmesg 2>/dev/null | grep -iE 'nvt|novatek|spi2|touch|nt36672a' | head -n 80 || true; ls -l /lib/firmware/novatek/ 2>&1 || true; ls -l /dev/input/by-path/ 2>&1 || true; cat /proc/bus/input/devices 2>/dev/null | grep -A3 -iE 'novatek|nt36672a|spi2' || true; command -v libinput >/dev/null && libinput list-devices 2>&1 | head -n 80 || true
echo '=== pmic (mt6397/mt6359/mtk-rtc) ==='; dmesg 2>/dev/null | grep -iE 'mt6397|mt6359|mtk-rtc' | head -n 80 || true
echo '=== regmap devices ==='; ls /sys/kernel/debug/regmap/ 2>&1 || true; for r in /sys/kernel/debug/regmap/*/name; do [ -r "$r" ] && printf '%s: %s\n' "$r" "$(cat "$r" 2>/dev/null)"; done 2>/dev/null || true
echo '=== power off log previous boot (mt6397/PPCCTL0/PSEQ_ELR1) ==='; journalctl -b -1 --no-pager 2>/dev/null | grep -iE 'mt6397|PPCCTL0|PSEQ_ELR1|Power down' | tail -n 40 || true
echo '=== fb devices (KPOC) ==='; ls -l /dev/fb* 2>&1 || true
echo '=== sound cards ==='; cat /proc/asound/cards 2>/dev/null || true
echo '=== audio pcm ==='; cat /proc/asound/pcm 2>/dev/null || true; aplay -l 2>&1 | head -n 30 || true
echo '=== audio packages ==='; for p in begonia-support alsa-ucm-conf alsa-utils pipewire pipewire-pulse wireplumber; do printf '%s: ' "$p"; apk info -e "$p" 2>&1 || true; done
echo '=== audio ucm files ==='; ls -l /usr/share/alsa/ucm2/MediaTek/mt6785/ /usr/share/alsa/ucm2/conf.d/mt6785_mt6359/ 2>&1 || true
echo '=== audio controls ==='; amixer -c0 scontrols 2>&1 | head -n 100 || true
for c in 'ADDA_DL_CH1 DL1_CH1' 'ADDA_DL_CH2 DL1_CH2' 'I2S3_CH1 DL1_CH1' 'I2S3_CH1 DL1_CH2' 'I2S3_CH1 Shift' 'RCV Mux' 'HP Mux' 'DAC In Mux' 'MISO0_MUX' 'MISO1_MUX' 'UL_SRC_MUX' 'ADC_L_Mux' 'PGA_L_Mux' 'Handset Volume' 'Headset Volume' 'PGA1 Volume' 'Headphone Jack' 'Headset Mic Jack'; do printf '%s: ' "$c"; amixer -c0 sget name="$c" 2>&1 | tr '\n' ' ' | cut -c1-140; echo; done
echo '=== audio firmware ==='; ls -l /lib/firmware/tfa98xx.cnt 2>&1 || true
echo '=== audio dmesg ==='; dmesg 2>/dev/null | grep -iE 'tfa98|mt6359|mt6785|asoc|alsa|snd' | head -n 100 || true
echo '=== audio modules ==='; lsmod 2>/dev/null | grep -iE 'tfa|mt6359|mt6785|snd' || true
echo '=== audio journal ==='; journalctl -b --no-pager 2>/dev/null | grep -iE 'pipewire|wireplumber|alsa|ucm|mt6785|tfa98' | tail -n 60 || true
echo '=== lsmod ==='; lsmod 2>/dev/null || true
echo '=== service enablement (P109/P110: enable silencioso en build no aparece en --failed) ==='
for u in cheip-shell.service begonia-import-firmware.service begonia-wmt.service begonia-wifi.service begonia-bt.service begonia-modem.service begonia-import.service begonia-grow-root.service pstore-keep.service begonia-autosleep.service begonia-regdom.timer begonia-ap-pmf.path begonia-apn.timer plymouth-start.service; do printf '%s: ' "$u"; systemctl is-enabled "$u" 2>&1 || true; done
echo '=== failed units ==='; systemctl --failed --no-pager 2>&1 || true
echo '=== errors boot ==='; journalctl -b -p err --no-pager 2>/dev/null | head -n 50 || true
echo '=== done ==='
