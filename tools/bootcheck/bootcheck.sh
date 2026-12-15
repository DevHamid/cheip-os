#!/bin/sh
# wayne boot check - one shot, no arguments, safe to run on a broken boot.
#
#   sh bootcheck.sh [output-file]
#
# It collects everything the port needs to know about a real boot: what
# mounted, what the kernel complained about, and whether the hardware we care
# about actually bound. It writes a small file you can send back; every probe
# tolerates absence so a half-booted phone still produces useful output.
#
# Runs from the postmarketOS rootfs (ssh user@172.16.42.1, user/password 147147
# on first boot) or from the phone's console.

OUT="${1:-/tmp/wayne-bootcheck.txt}"
W="dmesg -l crit,err,warn"	# warnings and errors only; the noise goes to /dev/null

sec() { printf '\n===== %s =====\n' "$1"; }

{
  printf 'wayne boot check - %s\n' "$(date 2>/dev/null)"

  sec "system"
  uname -a
  cat /proc/device-tree/model 2>/dev/null && echo || echo '(no device-tree model)'
  grep -m1 PRETTY /etc/os-release 2>/dev/null
  cat /etc/alpine-release 2>/dev/null
  cat /proc/uptime

  sec "mounts"
  mount | grep -Ev '^(proc|sysfs|devpts|tmpfs|debugfs|cgroup|mqueue|configfs|bpf|tracefs|fusectl|pstore|binder|none)' || echo '(nothing mounted)'
  printf 'pmOS part by label: '
  for d in /dev/block/by-name/pmOS_* /dev/disk/by-label/pmOS_*; do
    [ -e "$d" ] && printf '%s ' "$d"
  done
  echo
  ls -l /dev/disk/by-partlabel /dev/disk/by-label 2>/dev/null | grep -i pmos || echo '(no pmOS partition by name)'

  sec "errors and warnings"
  $W 2>/dev/null | tail -n 60 || echo '(dmesg unavailable)'

  sec "firmware probed"
  dmesg 2>/dev/null | grep -iE 'firmware: (direct-)?load|failed to load|remoteproc|qcom_q6v5|rmtfs|wcnss|adsp|cdsp|slpi' | tail -n 30

  sec "graphics"
  dmesg 2>/dev/null | grep -iE 'drm|msm_d|a5xx|adreno|freedreno|vulkan|mesa' | tail -n 20
  ls /dev/dri 2>/dev/null || echo '(no /dev/dri yet)'

  sec "wifi and bluetooth"
  dmesg 2>/dev/null | grep -iE 'wcn|ath10k|ath11k|hci|bluetooth|btqca|serial0' | tail -n 20
  ip -br link 2>/dev/null || ip link 2>/dev/null || echo '(no ip tool)'
  command -v iwconfig >/dev/null && iwconfig 2>/dev/null

  sec "sound"
  dmesg 2>/dev/null | grep -iE 'wcd9|wsa88|q6a|asoc|sound|machine' | tail -n 15
  cat /proc/asound/cards 2>/dev/null || echo '(no sound cards yet)'

  sec "network over usb"
  ip -br addr 2>/dev/null || cat /proc/net/dev

  sec "power and battery"
  cat /sys/class/power_supply/*/type /sys/class/power_supply/*/present 2>/dev/null
  dmesg 2>/dev/null | grep -iE 'pmi8998_fg|smb|charg|thermal|tm-|cpu0:' | tail -n 15
  cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq 2>/dev/null || echo '(no cpufreq: fixed clocks, as documented)'
  cat /proc/cpuinfo | grep -c processor

  sec "memory"
  free -m 2>/dev/null || cat /proc/meminfo | head -n 4
  grep -E 'SwapTotal|SwapFree' /proc/meminfo

  sec "the mount the initramfs failed on"
  dmesg 2>/dev/null | grep -iE 'pmOS|subpartition|blkmap|mmcblk0p6|userdata' | tail -n 15
} > "$OUT" 2>&1

printf 'wrote %s (%s lines)\n' "$OUT" "$(wc -l < "$OUT")"