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
echo '=== fb devices (KPOC) ==='; ls -l /dev/fb* 2>&1 || true
echo '=== sound cards ==='; cat /proc/asound/cards 2>/dev/null || true
echo '=== lsmod ==='; lsmod 2>/dev/null || true
echo '=== service enablement (P109/P110: enable silencioso en build no aparece en --failed) ==='
for u in cheip-shell.service begonia-import-firmware.service begonia-wmt.service begonia-wifi.service begonia-bt.service begonia-modem.service begonia-import.service begonia-grow-root.service pstore-keep.service begonia-autosleep.service begonia-regdom.timer begonia-ap-pmf.path begonia-apn.timer plymouth-start.service; do printf '%s: ' "$u"; systemctl is-enabled "$u" 2>&1 || true; done
echo '=== failed units ==='; systemctl --failed --no-pager 2>&1 || true
echo '=== errors boot ==='; journalctl -b -p err --no-pager 2>/dev/null | head -n 50 || true
echo '=== done ==='
