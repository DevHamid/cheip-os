#!/bin/sh
# parity-check-ssh.sh : parity-check.sh adapted for the wayne SSH path (no adb).
# Generated from sdm660-mainline-research/scripts/parity-check.sh by applying the five
# [ssh-adapt N] edits below; every edit is marked in place with the original line number.
# Run ON the phone (pushed over wayne-connect.sh), not through adb.
# parity-check.sh : SDM660 Linux-vs-Android feature parity checker. POSIX sh, busybox-safe.
# Default mode is READ-ONLY. Run as root on the Linux phone (postmarketOS).
#
#   sh parity-check.sh [--baseline DIR] [--out DIR] [--active] [--suspend]
#
#   --baseline DIR  directory from android-baseline.sh (adds hardware-exists and number comparisons)
#   --active        brief, low-risk actions: Wi-Fi scan, 1 s tone, 2 s mic record, 0.3 s vibration,
#                   1 s torch, ping over mobile data, one camera frame
#   --suspend       also try 15 s suspend-to-RAM via rtcwake (may hang the phone: be ready to hard reboot)
# Results: OUT/results.tsv (ID<TAB>STATUS<TAB>detail), OUT/summary.txt, raw logs. Exit 1 if any FAIL.
# Statuses: PASS FAIL WARN SKIP MANUAL (MANUAL = needs a human; never counted as PASS).

ACTIVE=0; SUSPEND=0; BASE=""
OUT="./parity-$(date +%Y%m%d-%H%M%S 2>/dev/null || echo run)"
while [ $# -gt 0 ]; do
  case "$1" in
    --active) ACTIVE=1;;
    --suspend) SUSPEND=1;;
    --baseline) BASE="$2"; shift;;
    --out) OUT="$2"; shift;;
    -h|--help) sed -n '2,14p' "$0"; exit 0;;
  esac; shift
done
mkdir -p "$OUT" || exit 2
RES="$OUT/results.tsv"; : > "$RES"
P=0; F=0; S=0; M=0; W=0

rec() { # id status detail
  printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$RES"
  printf '[%-6s] %-20s %s\n' "$2" "$1" "$3"
  case "$2" in PASS) P=$((P+1));; FAIL) F=$((F+1));; SKIP) S=$((S+1));; MANUAL) M=$((M+1));; WARN) W=$((W+1));; esac
}
have() { command -v "$1" >/dev/null 2>&1; }
rd() { cat "$1" 2>/dev/null; }
dmesg > "$OUT/dmesg.txt" 2>/dev/null
dm() { grep -i -E "$1" "$OUT/dmesg.txt" 2>/dev/null; }
bv() { [ -n "$BASE" ] && grep "^$1=" "$BASE/baseline.env" 2>/dev/null | head -1 | cut -d= -f2-; }
first() { set -- $1; [ -e "$1" ] && echo "$1"; }   # first glob match that exists

[ "$(id -u)" = 0 ] || rec env.root WARN "not root: dmesg and some sysfs files may be incomplete"

# ---------- 1. Device information ----------
model=$(tr -d '\0' < /proc/device-tree/model 2>/dev/null)
compat=$(tr '\0' ' ' < /proc/device-tree/compatible 2>/dev/null)
[ -n "$model" ] && rec device.model PASS "$model" || rec device.model FAIL "no /proc/device-tree/model"
case "$compat" in *sdm660*|*sdm636*|*sdm630*) rec device.soc PASS "$compat";; *) rec device.soc WARN "compatible='$compat'";; esac
rec device.kernel PASS "$(uname -r)"
mem=$(awk '/MemTotal/{printf "%d MiB",$2/1024}' /proc/meminfo)
rec device.ram PASS "$mem"
# [ssh-adapt 1] L51: this kernel numbers the eMMC mmcblk1 (bootloader cmdline says mmcblk0p61)
sd=$(ls /sys/block 2>/dev/null | grep -m1 -E '^mmcblk[0-9]+$')
[ -n "$sd" ] && rec device.storage PASS "eMMC $sd present" || rec device.storage FAIL "no mmcblk* block device"
cmd=$(rd /proc/cmdline)
case "$cmd" in *cpuidle.off=1*) rec device.cmdline WARN "cpuidle.off=1 on cmdline (standby power penalty)";; *) rec device.cmdline PASS "no cpuidle.off";; esac

# ---------- 2. Wi-Fi ----------
wl=$(ls /sys/class/net 2>/dev/null | grep -E '^wl' | head -1)
if [ -z "$wl" ]; then
  e=$(dm 'ath10k.*(board|firmware|fetch|failed)' | tail -1)
  rec wifi.iface FAIL "no wlan interface. ${e:-no ath10k messages in dmesg (module/DT?)}"
else
  rec wifi.iface PASS "$wl"
  if have iw; then
    [ "$ACTIVE" = 1 ] && { ip link set "$wl" up 2>/dev/null; iw dev "$wl" scan trigger >/dev/null 2>&1; sleep 5; }
    n=$(iw dev "$wl" scan dump 2>/dev/null | grep -c 'SSID:')
    [ "${n:-0}" -gt 0 ] && rec wifi.scan PASS "$n SSIDs seen" || rec wifi.scan WARN "0 SSIDs (try --active, or radio off)"
    rec wifi.regdom PASS "$(iw reg get 2>/dev/null | grep -m1 country)"
  else rec wifi.scan SKIP "iw not installed"; fi
fi
dm 'Direct firmware load.*failed' > "$OUT/fw-load-failures.txt"
[ -s "$OUT/fw-load-failures.txt" ] && rec fw.load WARN "$(wc -l < "$OUT/fw-load-failures.txt") firmware load failures (see fw-load-failures.txt)" || rec fw.load PASS "no firmware load failures"

# ---------- 3. Bluetooth ----------
if [ -d /sys/class/bluetooth ] && [ -n "$(ls /sys/class/bluetooth 2>/dev/null)" ]; then
  rec bt.adapter PASS "$(ls /sys/class/bluetooth | tr '\n' ' ')"
else rec bt.adapter FAIL "no /sys/class/bluetooth/hci*"; fi

# ---------- 4. Cellular ----------
mss=""
for r in /sys/class/remoteproc/*; do
  [ -d "$r" ] || continue
  fw=$(rd "$r/firmware"); st=$(rd "$r/state")
  echo "$(basename $r) fw=$fw state=$st" >> "$OUT/remoteproc.txt"
  case "$fw" in *modem*|*mba*) mss="$st";; esac
done
[ "$mss" = running ] && rec cell.modem_fw PASS "modem remoteproc running" || rec cell.modem_fw FAIL "modem remoteproc state='${mss:-not found}'"
if have mmcli; then
  mmcli -L > "$OUT/mmcli-L.txt" 2>&1
  if grep -q '/Modem/' "$OUT/mmcli-L.txt"; then
    rec cell.mm PASS "ModemManager sees modem"
    mmcli -m any 2>/dev/null | grep -i -E 'state:|access tech|signal quality|operator name|imei' | sed 's/imei:.*/imei: (hidden)/' > "$OUT/mmcli-m.txt"
    grep -qi 'registered' "$OUT/mmcli-m.txt" && rec cell.registered PASS "$(grep -i -m1 'operator name' "$OUT/mmcli-m.txt" | tr -s ' ')" || rec cell.registered FAIL "not registered (SIM/APN/signal?) see mmcli-m.txt"
  else rec cell.mm FAIL "ModemManager running but no modem (rmtfs/tqftpserv/qrtr?)"; fi
else rec cell.mm FAIL "ModemManager (mmcli) not installed"; fi
dev=$(ls /sys/class/net 2>/dev/null | grep -E '^(wwan|rmnet|qmapmux|ipa)' | head -1)
if [ -z "$dev" ]; then rec cell.data_dev FAIL "no mobile-data netdev (IPA 2.6L not working)"
else
  rec cell.data_dev PASS "$dev"
  if [ "$ACTIVE" = 1 ] && have ping; then
    ping -c 3 -W 3 -I "$dev" 1.1.1.1 >"$OUT/ping-mobile.txt" 2>&1 && rec cell.data_ping PASS "ping over $dev ok" || rec cell.data_ping FAIL "no packets over $dev (uplink TX/IPA?)"
  else rec cell.data_ping SKIP "use --active"; fi
fi
dm 'ipa.*(bam|error|fail|fault)|BAD_SNOC|bus access' > "$OUT/ipa-errors.txt"
[ -s "$OUT/ipa-errors.txt" ] && rec cell.ipa_errors WARN "$(wc -l < "$OUT/ipa-errors.txt") IPA/BAM error lines (ipa-errors.txt)"

# ---------- 5. VoLTE ----------
rec volte MANUAL "VoLTE needs IMS registration; compare Android (baseline HAS_VOLTE_FEATURE=$(bv HAS_VOLTE_FEATURE)); no open IMS stack is known for this device (inference)"

# ---------- 6. NFC ----------
if [ "$(bv HAS_NFC)" = 1 ]; then
  [ -n "$(ls /dev/nfc* /sys/class/nfc 2>/dev/null)" ] && rec nfc PASS "nfc node present" || rec nfc FAIL "baseline says NFC exists but no node"
else rec nfc SKIP "N/A: this phone has no NFC hardware (owner-confirmed)"; fi

# ---------- 7. Charging port ----------
chg=0; onl=0
for ps in /sys/class/power_supply/*; do
  [ -d "$ps" ] || continue
  t=$(rd $ps/type)
  case "$t" in USB*|Mains) chg=1; [ "$(rd $ps/online)" = 1 ] && onl=1;; esac
done
[ $chg = 1 ] && rec charge.supply PASS "charger supply registered" || rec charge.supply FAIL "no USB/Mains power_supply (charger driver/DT)"
[ $onl = 1 ] && rec charge.online PASS "charger online" || rec charge.online WARN "no charger online (plug in to test)"
[ -n "$(first '/sys/class/typec/*')" ] && rec charge.typec PASS "typec: $(ls /sys/class/typec | tr '\n' ' ')" || rec charge.typec WARN "no typec class"
[ -n "$(first '/sys/class/udc/*')" ] && rec usb.udc PASS "udc: $(ls /sys/class/udc | tr '\n' ' ')" || rec usb.udc FAIL "no USB device controller"

# ---------- 8. Battery health ----------
bat=""
for ps in /sys/class/power_supply/*; do [ "$(rd $ps/type)" = Battery ] && bat=$ps && break; done
if [ -z "$bat" ]; then rec battery.node FAIL "no Battery power_supply (fuel gauge driver/DT)"
else
  cap=$(rd $bat/capacity); st=$(rd $bat/status); v=$(rd $bat/voltage_now); i=$(rd $bat/current_now)
  tmp=$(rd $bat/temp); fd=$(rd $bat/charge_full_design); ff=$(rd $bat/charge_full)
  rec battery.node PASS "$(basename $bat) cap=${cap}% status=$st v=${v}uV i=${i}uA temp=${tmp}"
  ok=1
  [ -n "$cap" ] && [ "$cap" -ge 0 ] 2>/dev/null && [ "$cap" -le 100 ] 2>/dev/null || ok=0
  [ -n "$v" ] && [ "$v" -ge 3000000 ] 2>/dev/null && [ "$v" -le 4500000 ] 2>/dev/null || ok=0
  [ $ok = 1 ] && rec battery.sane PASS "capacity/voltage in plausible range" || rec battery.sane FAIL "capacity or voltage implausible (wrong FG config?)"
  [ -n "$tmp" ] && [ "$tmp" -gt 450 ] 2>/dev/null && rec battery.temp WARN "battery > 45C"
  if [ -n "$fd" ] && [ -n "$ff" ] && [ "$fd" -gt 0 ] 2>/dev/null; then
    h=$(awk -v a="$ff" -v b="$fd" 'BEGIN{printf "%.0f",100*a/b}')
    rec battery.health PASS "full/design = ${h}% (design ${fd} uAh)"
    bd=$(bv BAT_DESIGN_UAH); [ -n "$bd" ] && { r=$(awk -v a="$fd" -v b="$bd" 'BEGIN{d=(a>b)?a-b:b-a; print (b>0 && d/b<0.1)?"ok":"bad"}'); [ "$r" = ok ] && rec battery.vs_android PASS "design capacity within 10% of Android ($bd)" || rec battery.vs_android FAIL "design $fd vs Android $bd uAh"; }
  else rec battery.health WARN "charge_full/charge_full_design not exposed (Android shows health %)"; fi
fi

# ---------- 9. Speaker & microphone ----------
# [ssh-adapt 2] L146: procfs reports st_size=0, so the original [ -s ... ] test always failed
if [ -r /proc/asound/cards ] && grep -qE '^ *[0-9]+ \[' /proc/asound/cards; then
  rec audio.cards PASS "$(grep -E '^ *[0-9]' /proc/asound/cards | tr -s ' ' | tr '\n' ';')"
  have aplay && { n=$(aplay -l 2>/dev/null | grep -c '^card'); [ "$n" -gt 0 ] && rec audio.playback PASS "$n playback devices" || rec audio.playback FAIL "no playback devices"; }
  have arecord && { n=$(arecord -l 2>/dev/null | grep -c '^card'); [ "$n" -gt 0 ] && rec audio.capture PASS "$n capture devices" || rec audio.capture FAIL "no capture devices"; }
  # [ssh-adapt 7] L150: alsaucm prints "list is empty" when the profile fails to import, so the
  # original `grep -q .` reported PASS for a card that has no usable UCM profile.
  ucm=$(alsaucm listcards 2>/dev/null | grep -v 'list is empty')
  have alsaucm && [ -n "$ucm" ] && rec audio.ucm PASS "UCM card config found: $ucm" \
    || rec audio.ucm WARN "no usable UCM profile (alsaucm listcards: $(alsaucm listcards 2>&1 | tr '\n' ' ' | cut -c1-140))"
  if [ "$ACTIVE" = 1 ]; then
    have speaker-test && { timeout 3 speaker-test -t sine -f 440 -l 1 >/dev/null 2>&1; rec audio.speaker MANUAL "tone played: did you hear it clearly? (y/n)"; }
    if have arecord; then
      arecord -q -d 2 -f S16_LE -r 48000 -c 1 "$OUT/mic.wav" 2>/dev/null
      pk=$(od -An -t d2 -v -j 44 "$OUT/mic.wav" 2>/dev/null | awk '{for(i=1;i<=NF;i++){a=($i<0)?-$i:$i; if(a>m)m=a}} END{print m+0}')
      [ "${pk:-0}" -gt 50 ] && rec audio.mic PASS "mic peak amplitude $pk (non-silent)" || rec audio.mic FAIL "mic silent (peak ${pk:-0}); check capture route/UCM"
    fi
  else rec audio.active SKIP "use --active for tone + mic test"; fi
else rec audio.cards FAIL "no ALSA cards (QDSP6/APR/LPI/codec/machine driver missing?)"; fi

# ---------- 10. Vibration ----------
vib=$(ls /sys/class/leds 2>/dev/null | grep -i vib | head -1)
if [ -n "$vib" ]; then
  rec vibra.node PASS "led:$vib"
  [ "$ACTIVE" = 1 ] && { echo 1 > /sys/class/leds/$vib/brightness 2>/dev/null; sleep 0.3; echo 0 > /sys/class/leds/$vib/brightness 2>/dev/null; rec vibra.feel MANUAL "did the phone vibrate? (y/n)"; }
elif grep -q '^B: FF=' /proc/bus/input/devices 2>/dev/null; then rec vibra.node PASS "input force-feedback device present"
else rec vibra.node FAIL "no vibrator (leds/*vib* or FF input)"; fi

# ---------- 11. Touch screen ----------
# [ssh-adapt 3] L170: wayne's panel touchscreen is nt36672a-ts, which the original regex missed
awk -v RS= 'tolower($0) ~ /touch|nvt|nt[0-9]{3,5}|goodix|fts|synaptics|himax|atmel|ft[0-9]/ && /ABS=/' /proc/bus/input/devices > "$OUT/touch-input.txt" 2>/dev/null
[ -s "$OUT/touch-input.txt" ] && rec touch.device PASS "$(grep -m1 '^N:' "$OUT/touch-input.txt")" || rec touch.device FAIL "no touchscreen input device"
rec touch.multitouch MANUAL "run: libinput debug-events (or evtest), touch 5 fingers + edges + corners; every point must track"

# ---------- 12. Colour & burn-in (display) ----------
dc=0
for c in /sys/class/drm/card*-*; do
  [ -d "$c" ] || continue
  [ "$(rd $c/status)" = connected ] && { dc=1; rec display.conn PASS "$(basename $c) $(head -1 $c/modes 2>/dev/null)"; }
done
[ $dc = 1 ] || rec display.conn FAIL "no connected DRM connector"
bl=$(ls /sys/class/backlight 2>/dev/null | head -1)
[ -n "$bl" ] && rec display.backlight PASS "$bl $(rd /sys/class/backlight/$bl/brightness)/$(rd /sys/class/backlight/$bl/max_brightness)" || rec display.backlight FAIL "no backlight device"
rec display.colour MANUAL "show full-screen R,G,B,W,K fills + gradient; compare with Android side by side. Burn-in/ghosting needs a human"

# ---------- 13. Camera ----------
vn=$(ls /dev/video* 2>/dev/null | wc -l); mn=$(ls /dev/media* 2>/dev/null | wc -l)
dm 'camss|cci|csiphy' > "$OUT/camera-dmesg.txt"
if [ "$mn" -gt 0 ] && have media-ctl; then
  media-ctl -p > "$OUT/media-topology.txt" 2>&1
  grep -i -E 'imx|ov[0-9]|s5k|gc[0-9]|hi[0-9]|sensor' "$OUT/media-topology.txt" | grep -qi 'entity' && rec camera.sensor PASS "sensor entity in media graph" || rec camera.sensor FAIL "CAMSS up but no sensor entity (CCI/sensor driver/DT)"
elif [ "$vn" -gt 0 ]; then rec camera.sensor WARN "$vn video nodes, media-ctl missing"
else rec camera.sensor FAIL "no /dev/video*, /dev/media* (camera not enabled)"; fi
if [ "$ACTIVE" = 1 ] && have cam; then
  cam -c 1 -C1 -F"$OUT/frame-#.bin" >"$OUT/cam.log" 2>&1
  ls "$OUT"/frame-*.bin >/dev/null 2>&1 && rec camera.capture PASS "frame captured" || rec camera.capture FAIL "libcamera captured nothing (cam.log)"
else rec camera.capture SKIP "needs --active and libcamera 'cam'"; fi
rec camera.quality MANUAL "compare focus, exposure, colour and flicker against Android photos of the same scene"

# ---------- 14. LED flash (this phone: rear flash AND front flash) ----------
# Override detection if LED names are unusual:  REAR_LED=name FRONT_LED=name sh parity-check.sh
ls /sys/class/leds 2>/dev/null > "$OUT/leds.txt"
rf=""; ff=""; assumed=0
for l in $(ls /sys/class/leds 2>/dev/null); do
  case "$l" in
    *front*|*selfie*|*flood*|*fill*) ff="$ff $l";;
    *flash*|*torch*) rf="$rf $l";;
  esac
done
nr=$(echo $rf | wc -w)
if [ -z "$ff" ] && [ "$nr" -ge 2 ]; then
  ff=$(echo $rf | awk '{print $NF}'); rf=$(echo $rf | awk '{$NF=""; print}'); assumed=1
fi
[ -n "$REAR_LED" ] && rf="$REAR_LED"
[ -n "$FRONT_LED" ] && { ff="$FRONT_LED"; assumed=0; }
[ -n "$rf" ] && rec flash.rear PASS "led:$rf" || rec flash.rear FAIL "no rear flash/torch LED (see leds.txt)"
if [ -z "$ff" ]; then rec flash.front FAIL "no front flash LED found (see leds.txt; set FRONT_LED=name if named differently)"
elif [ $assumed = 1 ]; then rec flash.front WARN "led:$ff chosen by order only; confirm which LED is front against Android leds.txt"
else rec flash.front PASS "led:$ff"; fi
if [ "$ACTIVE" = 1 ]; then
  for l in $rf $ff; do
    echo 1 > /sys/class/leds/$l/brightness 2>/dev/null; sleep 1; echo 0 > /sys/class/leds/$l/brightness 2>/dev/null
    rec "flash.light.$l" MANUAL "did '$l' light for 1 s, and was it the REAR or the FRONT? (rear/front/none)"
  done
fi

# ---------- 15. Buttons ----------
awk -v RS= 'tolower($0) ~ /pwrkey|power|gpio-keys|resin|volume|pm8941|qpnp/ && /KEY=/' /proc/bus/input/devices > "$OUT/buttons-input.txt" 2>/dev/null
[ -s "$OUT/buttons-input.txt" ] && rec buttons.devices PASS "$(grep '^N:' "$OUT/buttons-input.txt" | tr '\n' ';')" || rec buttons.devices FAIL "no key input devices"
rec buttons.press MANUAL "run evtest; press POWER, VOL+, VOL-: expect KEY_POWER(116) KEY_VOLUMEUP(115) KEY_VOLUMEDOWN(114)"

# ---------- IIO sensors ----------
iio_find() { for d in /sys/bus/iio/devices/iio:device*; do set -- $d/$1*; [ -e "$1" ] && { echo "$d"; return; }; done; }
iio_val() { d=$1; c=$2
  raw=$(rd $d/${c}_raw); [ -z "$raw" ] && raw=$(rd $d/${c}_input); [ -z "$raw" ] && return 1
  sc=$(rd $d/${c}_scale); [ -z "$sc" ] && sc=$(rd $d/$(echo $c | sed 's/_[xyz]$//')_scale); [ -z "$sc" ] && sc=1
  off=$(rd $d/${c}_offset); [ -z "$off" ] && off=0
  awk -v r="$raw" -v s="$sc" -v o="$off" 'BEGIN{printf "%.6f",(r+o)*s}'; }
mag3() { x=$(iio_val $1 $2_x); y=$(iio_val $1 $2_y); z=$(iio_val $1 $2_z)
  [ -z "$x$y$z" ] && return 1; awk -v x="$x" -v y="$y" -v z="$z" 'BEGIN{printf "%.3f",sqrt(x*x+y*y+z*z)}'; }
inrange() { awk -v v="$1" -v a="$2" -v b="$3" 'BEGIN{exit !(v>=a && v<=b)}'; }

# 16. Light & proximity
d=$(iio_find in_illuminance); [ -z "$d" ] && d=$(iio_find in_intensity)
[ -n "$d" ] && rec sensor.light PASS "$(rd $d/name) value=$(iio_val $d in_illuminance)" || rec sensor.light FAIL "no ambient light IIO sensor"
d=$(iio_find in_proximity)
[ -n "$d" ] && rec sensor.proximity PASS "$(rd $d/name) value=$(iio_val $d in_proximity)" || rec sensor.proximity FAIL "no proximity IIO sensor"
rec sensor.light_prox_manual MANUAL "cover the top of the screen: proximity must change; shine a light: illuminance must rise"

# 17. Accelerometer  (at rest: |a| ~ 9.81 m/s^2)
d=$(iio_find in_accel_x)
if [ -n "$d" ]; then m=$(mag3 $d in_accel)
  inrange "${m:-0}" 8.8 10.8 && rec sensor.accel PASS "|a|=$m m/s2 ($(rd $d/name))" || rec sensor.accel FAIL "|a|=${m:-?} m/s2, expected ~9.81 at rest (scale/axis config?)"
else rec sensor.accel FAIL "no accelerometer IIO device"; fi
# 18. Gyroscope (at rest: ~0 rad/s)
d=$(iio_find in_anglvel_x)
if [ -n "$d" ]; then m=$(mag3 $d in_anglvel)
  inrange "${m:-9}" 0 0.2 && rec sensor.gyro PASS "|w|=$m rad/s at rest ($(rd $d/name))" || rec sensor.gyro FAIL "|w|=${m:-?} rad/s at rest (keep phone still; check scale)"
else rec sensor.gyro FAIL "no gyroscope IIO device"; fi
# 19. Compass (Earth field 0.25-0.65 gauss; tolerate 0.15-0.9 indoors)
d=$(iio_find in_magn_x)
if [ -n "$d" ]; then m=$(mag3 $d in_magn)
  inrange "${m:-0}" 0.15 0.9 && rec sensor.compass PASS "|B|=$m gauss ($(rd $d/name))" || rec sensor.compass FAIL "|B|=${m:-?} gauss, expected 0.25-0.65 (calibration/scale/interference)"
else rec sensor.compass FAIL "no magnetometer IIO device"; fi
[ -z "$(ls /sys/bus/iio/devices 2>/dev/null)" ] && rec sensor.iio_hint WARN "no IIO devices: sensors on SDM660 may sit behind the ADSP (sensor framework), not a Linux IIO driver (inference; check Android baseline sensors.txt)"
# [ssh-adapt 5] L249-263 read in_accel_x_raw / in_anglvel_x_raw / in_magn_x_raw / in_proximity.
# On wayne the sensors are ADSP-backed buffered IIO (qcom-smgr-*): only <chan>_scale,
# <chan>_sampling_frequency and scan_elements/* exist, so the raw reads FAIL above even though
# qcom_smgr enumerates the hardware (BMI120 accel/gyro, AK09918 mag, LTR578 ALSPS).
# [ssh-adapt 6] measures the same quantities through the buffered char device
# (scripts/iio-buffered-read.py, pushed to /tmp/iio-read.py) and re-records them.
T=$(printf '\t')   # also defined later (L273); needed here for the grep below
bufdev() { for d in /sys/bus/iio/devices/iio:device*; do [ "$(rd $d/name)" = "$1" ] && { echo "$d"; return; }; done; }
IIOREAD=${IIOREAD:-/tmp/iio-read.py}
for pair in accel:qcom-smgr-accel gyro:qcom-smgr-gyro compass:qcom-smgr-mag proximity:qcom-smgr-prox; do
  id=${pair%%:*}; nm=${pair#*:}; d=$(bufdev "$nm")
  if [ -n "$d" ] && grep -q "^sensor.$id${T}FAIL" "$RES"; then
    rec "sensor.$id.hw" PASS "$nm present at $d (buffered IIO, no *_raw: read with scripts/iio-buffered-read.py)"
  fi
done
if [ -z "$(iio_find in_illuminance)$(iio_find in_intensity)" ] && dm 'LTR578'; then
  rec sensor.light.hw WARN "qcom_smgr enumerates LiteOn LTR578 ALSPS but no illuminance channel is exported to IIO"
fi
if have python3 && [ -r "$IIOREAD" ]; then
  for spec in "accel in_accel 8.8 10.8 m/s2" "gyro in_anglvel 0 0.2 rad/s" "compass in_magn 0.15 0.9 gauss"; do
    set -- $spec; id=$1; ch=$2; lo=$3; hi=$4; unit=$5
    out=""; m=""; n=""
    for try in 1 2 3; do   # the magnetometer misses the first sample window; retry
      out=$(python3 "$IIOREAD" "qcom-smgr-$id" "$ch" 12 2>/dev/null)
      m=$(echo "$out" | sed -n 's/.*mean=\([0-9.]*\).*/\1/p' | head -1)
      n=$(echo "$out" | sed -n 's/.* n=\([0-9]*\).*/\1/p' | head -1)
      [ -n "$m" ] && break
    done
    if [ -n "$m" ]; then
      inrange "$m" "$lo" "$hi" && rec "sensor.$id.measured" PASS "|x|=$m $unit over $n buffered samples ($ch)" \
        || rec "sensor.$id.measured" FAIL "|x|=$m $unit over $n buffered samples, expected $lo..$hi"
    else rec "sensor.$id.measured" WARN "buffered read of $ch returned no sample"; fi
  done
  out=$(python3 "$IIOREAD" qcom-smgr-prox in_proximity 12 2>/dev/null)
  m=$(echo "$out" | sed -n 's/.*mean=\([-0-9.]*\).*/\1/p' | head -1)
  [ -n "$m" ] && rec sensor.proximity.measured MANUAL "in_proximity=$m (buffered read); cover/uncover needs a human" \
    || rec sensor.proximity.measured WARN "buffered proximity read returned no sample"
else rec sensor.buffered SKIP "python3 or $IIOREAD not available; sysfs-only sensor results stand"; fi

# ---------- 20. Biometrics: fingerprint (hardware exists) + face unlock ----------
fpv=""; [ -n "$BASE" ] && fpv=$(grep -i -E 'fp\.|finger' "$BASE/getprop.txt" 2>/dev/null | head -3 | tr '\n' ' ')
ls /sys/bus/spi/devices /sys/bus/i2c/devices > "$OUT/spi-i2c-devices.txt" 2>/dev/null
fp=$(dm 'fingerprint|finger_print|fpc[0-9_-]|goodix[_-]fp|gf[0-9]{3,4}[^0-9a-z]|egistec|silead[_-]fp|elan[_-]fp' | tail -1)
if have fprintd-list && fprintd-list "$(id -un)" 2>/dev/null | grep -qi 'found'; then rec bio.fingerprint PASS "fprintd sees a reader"
elif [ -n "$fp" ]; then rec bio.fingerprint WARN "kernel mentions a sensor but fprintd sees no reader: $fp"
else rec bio.fingerprint FAIL "fingerprint sensor exists (owner-confirmed) but no driver/reader bound. Android props: ${fpv:-run android-baseline.sh}"; fi
T=$(printf '\t')
if grep -q "^camera.sensor${T}PASS" "$RES"; then rec bio.face_camera PASS "camera graph has a sensor (needed for face unlock)"
else rec bio.face_camera FAIL "face unlock needs the front camera working first (camera.sensor not PASS)"; fi
if have howdy; then rec bio.face_stack PASS "howdy installed"; else rec bio.face_stack FAIL "no face-auth stack (howdy + PAM) installed"; fi
rec bio.face MANUAL "enroll a face, lock, unlock; also test photo-spoof rejection. Android's 2D face unlock and a PAM face stack are not security-equivalent (inference)"

# ---------- System tier: GPU, CPU, idle, suspend, thermal ----------
if [ -n "$(first '/dev/dri/renderD*')" ]; then
  # [ssh-adapt 4] L281: the pre-rootfs "will try again later" is retried and later succeeds
  ge=$(dm 'adreno|a5xx|msm.*gpu|zap' | grep -i -E 'fail|error|timeout|-2\b|not found' \
        | grep -viE 'will try again later|Direct firmware load|using dummy regulator' | tail -1)
  late=$(dm 'adreno' | grep -c 'from new location')
  [ -z "$ge" ] && rec gpu.node PASS "render node present, no GPU errors ($late fw loads from new location)" \
    || rec gpu.node WARN "render node but errors: $ge"
  have eglinfo && eglinfo 2>/dev/null | grep -i -m1 'renderer' | grep -qi -E 'freedreno|FD5|adreno' && rec gpu.mesa PASS "Mesa freedreno renderer" || rec gpu.mesa WARN "could not confirm freedreno via eglinfo"
else rec gpu.node FAIL "no /dev/dri/renderD* (GPU not probed; zap shader path / firmware?)"; fi
np=0; fixed=0
for p in /sys/devices/system/cpu/cpufreq/policy*; do
  [ -d "$p" ] || continue; np=$((np+1))
  a=$(rd $p/scaling_available_frequencies | wc -w)
  echo "$(basename $p) drv=$(rd $p/scaling_driver) cur=$(rd $p/scaling_cur_freq) max=$(rd $p/cpuinfo_max_freq) steps=$a" >> "$OUT/cpufreq.txt"
  [ "$a" -le 1 ] && fixed=1
done
if [ $np = 0 ]; then rec cpu.freq FAIL "no cpufreq policy (fixed clocks)"
elif [ $fixed = 1 ]; then rec cpu.freq FAIL "cpufreq present but <=1 OPP (see cpufreq.txt)"
else rec cpu.freq PASS "$np policies with multiple OPPs"; fi
mx=0; for f in /sys/devices/system/cpu/cpu*/cpufreq/cpuinfo_max_freq; do v=$(rd $f); [ -n "$v" ] && [ "$v" -gt "$mx" ] 2>/dev/null && mx=$v; done
cb=$(bv CPU_MAX_KHZ); [ -n "$cb" ] && { [ "$mx" -ge "$cb" ] 2>/dev/null && rec cpu.max_vs_android PASS "max ${mx} kHz >= Android ${cb}" || rec cpu.max_vs_android FAIL "max ${mx} kHz < Android ${cb}"; }
deep=0
for s in /sys/devices/system/cpu/cpu0/cpuidle/state*; do
  [ -d "$s" ] || continue
  echo "$(basename $s) name=$(rd $s/name) usage=$(rd $s/usage) time=$(rd $s/time)" >> "$OUT/cpuidle.txt"
  [ "$(basename $s)" != state0 ] && [ "$(rd $s/usage)" -gt 0 ] 2>/dev/null && deep=1
done
[ $deep = 1 ] && rec cpu.idle PASS "deeper idle states entered (cpuidle.txt)" || rec cpu.idle FAIL "no idle state beyond WFI entered (standby will drain)"
rec thermal.zones "$( [ "$(ls /sys/class/thermal 2>/dev/null | grep -c thermal_zone)" -gt 0 ] && echo PASS || echo FAIL )" "$(ls /sys/class/thermal 2>/dev/null | grep -c thermal_zone) zones (Android: $(bv THERMAL_ZONES))"
for z in /sys/class/thermal/thermal_zone*; do [ -d "$z" ] && echo "$(rd $z/type) $(rd $z/temp)" >> "$OUT/thermal.txt"; done
grep -E ' (9[0-9]|1[0-9][0-9])[0-9]{3}$' "$OUT/thermal.txt" >/dev/null 2>&1 && rec thermal.hot WARN "a zone is >= 90C (thermal.txt)"
if grep -q mem /sys/power/state 2>/dev/null; then
  rec suspend.avail PASS "mem sleep: $(rd /sys/power/mem_sleep)"
  if [ "$SUSPEND" = 1 ] && have rtcwake; then
    rtcwake -m mem -s 15 >"$OUT/suspend.txt" 2>&1; sleep 2; dmesg | grep -q 'PM: suspend exit' && rec suspend.cycle PASS "suspend/resume completed" || rec suspend.cycle FAIL "no suspend exit in dmesg (hung or aborted)"
  else rec suspend.cycle SKIP "use --suspend (risky)"; fi
else rec suspend.avail FAIL "/sys/power/state lacks mem"; fi
[ -d /sys/class/rtc/rtc0 ] && rec rtc PASS "rtc0 present" || rec rtc WARN "no rtc0 (wake alarms unavailable)"

# ---------- Kernel log health ----------
ec=$(dmesg --level=err,crit,alert,emerg 2>/dev/null | wc -l); echo "$ec" > "$OUT/err-count.txt"
[ "${ec:-0}" -lt 40 ] && rec dmesg.errors PASS "$ec error-level lines" || rec dmesg.errors WARN "$ec error-level lines (review dmesg.txt)"
rd /sys/kernel/debug/devices_deferred > "$OUT/devices_deferred.txt"
[ -s "$OUT/devices_deferred.txt" ] && rec probe.deferred WARN "$(wc -l < "$OUT/devices_deferred.txt") devices stuck in deferred probe (devices_deferred.txt)" || rec probe.deferred PASS "no deferred probes (or debugfs not mounted)"

# ---------- Summary ----------
tot=$((P+F))
pct=0; [ $tot -gt 0 ] && pct=$((100*P/tot))
{
  echo "SDM660 parity summary  $(date 2>/dev/null)"
  echo "kernel: $(uname -r)   model: $model"
  echo "PASS=$P FAIL=$F WARN=$W SKIP=$S MANUAL=$M"
  echo "Automated parity (PASS/(PASS+FAIL)) = ${pct}%"
  echo "NOTE: this is NOT '1:1 with Android'. MANUAL items ($M) need a human, and quality/power/DRM parity is not measured here."
  echo; echo "FAILED checks:"; awk -F'\t' '$2=="FAIL"{print " - "$1": "$3}' "$RES"
} | tee "$OUT/summary.txt"
[ $F -eq 0 ] && exit 0 || exit 1
