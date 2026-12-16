#!/bin/sh
# SDM660 feature triage. Run on the device (root recommended). Read-only.
# Usage: sh triage-dmesg.sh > triage.txt

sec() { printf '\n===== %s =====\n' "$1"; }
g()   { dmesg 2>/dev/null | grep -i -E "$1" | tail -n 40; }

sec "Kernel"
uname -a
cat /proc/cmdline

sec "CPU frequency / OSM"
for p in /sys/devices/system/cpu/cpufreq/policy*; do
  [ -d "$p" ] && { echo "$p"; cat "$p/scaling_driver" "$p/scaling_cur_freq" "$p/scaling_max_freq" 2>/dev/null; }
done
g "osm|cprh|cpufreq|clk-cpu"

sec "Idle / PSCI"
g "psci|cpuidle"
for s in /sys/devices/system/cpu/cpu0/cpuidle/state*; do
  [ -d "$s" ] && echo "$s name=$(cat $s/name) usage=$(cat $s/usage) time=$(cat $s/time)"
done

sec "GPU"
g "adreno|a5xx|msm_dpu|drm|zap|mdt"
ls /dev/dri 2>/dev/null
ls /lib/firmware/qcom 2>/dev/null | head -n 40

sec "Wi-Fi"
g "ath10k|wcn3990|board-2|bdf"
ls /lib/firmware/ath10k 2>/dev/null
iw reg get 2>/dev/null

sec "Modem / remoteproc"
for r in /sys/class/remoteproc/*; do
  [ -d "$r" ] && echo "$r name=$(cat $r/name) state=$(cat $r/state)"
done
g "remoteproc|q6v5|mba|modem|qrtr|rmtfs|ipa"
command -v mmcli >/dev/null 2>&1 && mmcli -L

sec "Power supply"
for ps in /sys/class/power_supply/*; do
  [ -d "$ps" ] && { echo "$ps"; for f in type status capacity current_now voltage_now temp; do [ -f "$ps/$f" ] && echo "  $f=$(cat $ps/$f)"; done; }
done
g "smb2|pmi8998|pm660|fg|charger|battery"

sec "Audio"
cat /proc/asound/cards 2>/dev/null
g "asoc|snd|q6|apr|wcd|lpass|codec"

sec "Camera"
g "camss|cci|csiphy|vfe|imx|ov[0-9]|s5k"
ls /dev/media* /dev/video* 2>/dev/null

sec "Thermal"
for t in /sys/class/thermal/thermal_zone*; do
  [ -d "$t" ] && echo "$(cat $t/type) $(cat $t/temp)"
done

sec "Probe deferrals and errors"
cat /sys/kernel/debug/devices_deferred 2>/dev/null
g "failed|error|deferred|-517"
