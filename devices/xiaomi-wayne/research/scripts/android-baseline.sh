#!/system/bin/sh
# android-baseline.sh : READ-ONLY capture of what stock Android reports for this phone.
# Run on STOCK ANDROID (root optional; more data with root):
#   adb push android-baseline.sh /data/local/tmp/ && adb shell sh /data/local/tmp/android-baseline.sh
#   adb pull /sdcard/sdm660-baseline ./baseline
# The Linux checker (parity-check.sh --baseline ./baseline) compares against baseline.env.

OUT="${1:-/sdcard/sdm660-baseline}"
mkdir -p "$OUT" || exit 2
ENV="$OUT/baseline.env"; : > "$ENV"
kv() { echo "$1=$2" >> "$ENV"; }
rd() { cat "$1" 2>/dev/null; }

kv MODEL "$(getprop ro.product.model)"
kv DEVICE "$(getprop ro.product.device)"
kv PLATFORM "$(getprop ro.board.platform)"
kv ANDROID "$(getprop ro.build.version.release)"
kv KERNEL "$(uname -r)"
kv BASEBAND "$(getprop gsm.version.baseband)"
getprop > "$OUT/getprop.txt" 2>/dev/null
rd /proc/cmdline > "$OUT/cmdline.txt"
rd /proc/bus/input/devices > "$OUT/input-devices.txt"
rd /proc/asound/cards > "$OUT/asound-cards.txt"
rd /proc/meminfo | head -3 > "$OUT/meminfo.txt"

# --- features advertised by Android (tells you which hardware really exists)
pm list features > "$OUT/features.txt" 2>/dev/null
has() { grep -q -i "$1" "$OUT/features.txt" 2>/dev/null && echo 1 || echo 0; }
kv HAS_NFC "$(has 'android.hardware.nfc$')"
kv HAS_FP "$(has 'fingerprint')"
kv HAS_FLASH "$(has 'camera.flash')"
kv HAS_BT "$(has 'android.hardware.bluetooth$')"
kv HAS_WIFI "$(has 'android.hardware.wifi$')"
kv HAS_TELEPHONY "$(has 'android.hardware.telephony$')"
kv HAS_VOLTE_FEATURE "$(has 'telephony.ims')"
kv HAS_GYRO "$(has 'sensor.gyroscope')"
kv HAS_COMPASS "$(has 'sensor.compass')"
kv HAS_ACCEL "$(has 'sensor.accelerometer')"
kv HAS_LIGHT "$(has 'sensor.light')"
kv HAS_PROX "$(has 'sensor.proximity')"

# --- battery
B=/sys/class/power_supply/battery
for f in charge_full_design charge_full capacity status health temp voltage_now current_now technology cycle_count; do
  kv "BAT_$(echo $f | tr a-z A-Z)" "$(rd $B/$f)"
done
kv BAT_DESIGN_UAH "$(rd $B/charge_full_design)"
dumpsys battery > "$OUT/dumpsys-battery.txt" 2>/dev/null

# --- CPU: frequencies, governors, idle
n=0
for p in /sys/devices/system/cpu/cpufreq/policy*; do
  [ -d "$p" ] || continue
  n=$((n+1))
  echo "$p max=$(rd $p/cpuinfo_max_freq) min=$(rd $p/cpuinfo_min_freq) gov=$(rd $p/scaling_governor) avail=$(rd $p/scaling_available_frequencies)" >> "$OUT/cpufreq.txt"
done
kv CPUFREQ_POLICIES "$n"
mx=0
for f in /sys/devices/system/cpu/cpu*/cpufreq/cpuinfo_max_freq; do
  v=$(rd $f); [ -n "$v" ] && [ "$v" -gt "$mx" ] 2>/dev/null && mx=$v
done
kv CPU_MAX_KHZ "$mx"
for s in /sys/devices/system/cpu/cpu0/cpuidle/state*; do
  [ -d "$s" ] && echo "$(basename $s) name=$(rd $s/name) usage=$(rd $s/usage) time=$(rd $s/time)" >> "$OUT/cpuidle.txt"
done

# --- thermal
t=0
for z in /sys/class/thermal/thermal_zone*; do
  [ -d "$z" ] || continue; t=$((t+1))
  echo "$(rd $z/type) $(rd $z/temp)" >> "$OUT/thermal.txt"
done
kv THERMAL_ZONES "$t"

# --- sensors (Android HAL list)
dumpsys sensorservice > "$OUT/sensors-raw.txt" 2>/dev/null
grep -E "^0x[0-9a-f]+\)" "$OUT/sensors-raw.txt" > "$OUT/sensors.txt" 2>/dev/null

# --- camera, audio, wifi, telephony, display (raw for human/agent diffing)
dumpsys media.camera > "$OUT/camera-raw.txt" 2>/dev/null
dumpsys audio 2>/dev/null | head -400 > "$OUT/audio-raw.txt"
dumpsys wifi 2>/dev/null | grep -i -E "Wi-Fi is|supplicant|frequency|rssi|link speed|wifiinfo" | head -40 > "$OUT/wifi.txt"
dumpsys telephony.registry 2>/dev/null | grep -i -E "servicestate|volte|ims|signalstrength|datastate" | head -40 > "$OUT/telephony.txt"
dumpsys telephony_ims 2>/dev/null | head -80 > "$OUT/ims.txt"
wm size > "$OUT/display.txt" 2>/dev/null; wm density >> "$OUT/display.txt" 2>/dev/null
dumpsys display 2>/dev/null | grep -i -E "DisplayDeviceInfo|refreshRate|mBrightness" | head -10 >> "$OUT/display.txt"
ls /dev/video* /dev/media* /dev/snd 2>/dev/null > "$OUT/dev-nodes.txt"
kv CAMERA_IDS "$(grep -c -i 'Camera ID' "$OUT/camera-raw.txt" 2>/dev/null)"
# --- LEDs (names of flash LEDs: which is rear, which is front) and biometrics
ls /sys/class/leds > "$OUT/leds.txt" 2>/dev/null
for l in /sys/class/leds/*; do [ -d "$l" ] && echo "$(basename $l) max=$(rd $l/max_brightness)" >> "$OUT/leds-max.txt"; done
dumpsys media.camera 2>/dev/null | grep -i -E 'camera id|facing|flash' | head -40 > "$OUT/camera-flash.txt"
getprop 2>/dev/null | grep -i -E 'fp|finger|face|biometric' > "$OUT/biometrics.txt"
dumpsys fingerprint 2>/dev/null | head -60 >> "$OUT/biometrics.txt"
dumpsys face 2>/dev/null | head -60 >> "$OUT/biometrics.txt"
kv HAS_FLASH_LED_COUNT "$(grep -c -i -E 'flash|torch' "$OUT/leds.txt" 2>/dev/null)"
dmesg > "$OUT/dmesg.txt" 2>/dev/null

echo "Baseline written to $OUT  (pull with: adb pull $OUT ./baseline)"
echo "Keys:"; cat "$ENV"
