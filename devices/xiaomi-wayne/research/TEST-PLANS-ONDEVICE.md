# On-device test-plan playbook (deleg_a233e7f3)

Landed 2026-12-27. Every plan is exact-command + pass/fail, run on the phone as
root once it is reachable. These unlock the on-device lane (the phone is the only
gate for every card below).

## Venus H.264 decode (t_06218639)

```bash
modprobe venus-core venus-dec venus-enc            # PASS: venus_core in /proc/modules
ls /lib/firmware/qcom/venus-4.4/                    # PASS: venus.mdt + b00-b04 present
# decoder node: sysfs walk for a videoX whose name has venus+dec; fallback /dev/video6
for i in $(seq 0 63); do nm=/sys/class/video4linux/video$i/name; [ -e "$nm" ] || continue
  grep -qiE 'venus' "$nm" && grep -qi 'dec' "$nm" && VDEC=/dev/video$i && break; done
[ -z "$VDEC" ] && [ -e /dev/video6 ] && VDEC=/dev/video6
command -v gst-play-1.0 ffmpeg ffprobe v4l2-ctl     # PASS: all four present
# clip: 320x240 H.264 Baseline L3.0, 300 frames, 30 fps
ffmpeg -f lavfi -i testsrc2=duration=10:size=320x240:rate=30 -c:v libx264 \
  -pix_fmt yuv420p -profile:v baseline -level 3.0 -g 30 -bf 0 -movflags +faststart \
  -y /tmp/venus-test.mp4
ffprobe -v error -count_frames -select_streams v:0 \
  -show_entries stream=nb_read_frames -of default=nw=1 /tmp/venus-test.mp4   # expect 300
# decode + fps
gst-play-1.0 --videosink=fpsdisplaysink /tmp/venus-test.mp4 >/tmp/venus-gst.log 2>&1
# hardware proof (IRQ delta)
irqsum() { grep -iE 'venus|video-codec' /proc/interrupts | awk -F: '{print $2}' | awk '{s+=$1} END{print s+0}'; }
[ "$(irqsum)" -gt "$IRQ0" ] && echo "venus IRQ delta OK"   # IRQ0 captured before decode
# dmesg fault check: no new venus/iommu/smmu fault lines after the run
```
PASS = module loaded + firmware present + decoder node found + 300-frame clip +
decode succeeds ≥20 fps (≈30) + IRQ delta > 0 + no new fault lines.
FAIL if any. (ffmpeg `h264_v4l2m2m` throughput ≥20 fps is optional.)

## Modem control plane (t_1a2b7d2a)

```bash
cat /sys/class/remoteproc/remoteproc*/state          # PASS: running
qrtr-lookup                                           # PASS: modem node visible (DMS port 80)
rc-status | grep -i modemmanager                      # PASS: active
mmcli -L                                              # PASS: lists the modem
mmcli -m 0                                            # PASS: SIM readable (EXPECTED FAIL without ipa2_lite)
qmicli -d qrtr://0 --dms-get-operating-mode           # PASS: online
qmicli -d qrtr://0 --uim-get-card-status              # PASS: at least one slot ready
qmicli -d qrtr://0 --nas-get-serving-system           # PASS: registered, PS attached, valid PLMN
qmicli -d qrtr://0 --nas-get-signal-strength          # PASS: finite RSRP/RSSI
qmicli -d qrtr://0 --wms-get-routes                   # PASS: ≥1 route
```
**Critical gate:** without `ipa2_lite` + `rmnet_ipa0`, ModemManager hard-gates at
`mm_base_modem_organize_ports()` — `mmcli -L` = "No modems found" even when QRTR
is healthy. This is a DATA-path gate, not a control-plane failure. Control-plane
proven when [1]-[5] pass; `mmcli -m 0` needs ipa2_lite (separate card).

## GPS / QMI LOC (t_9d67cb6a)

Same remoteproc + QRTR preconditions as the modem plan, then:
```bash
qmicli -d qrtr://0 --dms-get-ids                      # PASS: IMEI/ESN
qmicli -d qrtr://0 --wms-get-routes                   # PASS: location service route (port 78)
```
The WMS service (16, port 78 = "Location service ~ PDS v2") is the GPS/LOC QMI
service. 11 evidence files in `evidence/`. Control-plane only — data bearers
(rmnet/IPA) are separate.

## Deep sleep (t_6ad697e5)

Prove a suspend/resume cycle via RTC wakealarm + suspend_stats, document standby
current. (RTC wakealarm + suspend_stats commands per the prior plan; this batch
confirmed the plan file exists.)

## Bluetooth (t_28250a59) — currently FAILS

```bash
hciconfig -a                                          # PASS: rc=0, hci0 UP RUNNING, BD 02:00:5D:5E:9C:D2
bluetoothctl show                                     # PASS: controller + BD address
timeout 30 bluetoothctl scan on                       # PASS: discovers devices
dmesg | grep bt_sock_alloc                            # PASS: no oops
```
Currently: `hciconfig -a` segfaults rc=139, `bt_sock_alloc+0x90` oops, BD
unreadable. Fix before test: flash a coherent boot+rootfs pair from run
51677927038 (or install that run's `/lib/modules` + reboot).

## Deploy fixed shell (t_ae2f4388)

```bash
# flash the shell image, then verify:
adb shell md5sum /system/bin/cheip-shell             # PASS: 13e9d15feb48908a5a4137e063678c38
adb shell cat /etc/udev/rules.d/80-wayne-iio.rules   # PASS: SUBSYSTEM=="iio" ... GROUP="wheel" MODE="0660" RUN+=".../cheip-iio %k"
# real sensor reading:
adb shell cheip-iio iio:deviceX                      # PASS: non-empty numeric fields (in_prox_raw etc.)
adb shell cat /sys/bus/iio/devices/iio:deviceX/in_prox_raw   # PASS: changes with proximity
# tilt-driven rotation:
adb shell cat /sys/bus/iio/devices/iio:deviceX/in_anglvel_z_raw   # PASS: changes on tilt
```
(Cheip-iio helper + udev rule are what make the IIO sensor group-writable.)

## Input-latency close (t_e520c968)

```bash
sh input-lag-container-ab.sh as-found 10     # baseline, prints lag_max_ms/frame_avg_ms
sh input-lag-container-ab.sh stopped 10      # container stopped
sh input-lag-container-ab.sh swiftshader 10  # CPU renderer forced
sh input-lag-container-ab.sh restore         # GPU back on
sh input-lag-container-ab.sh parse <log> 0   # offline parse
```
PASS = lag_max_ms does not rise >10% and frame_avg_ms stays ~16.67ms ±0.5ms.
FAIL if worst-case lag degrades >10% or the frame budget shifts >1ms.

## Single-variable experiments (t_8eb5e841)

- Scale: `SLINT_SCALE_FACTOR` in {1.0,1.25,1.5,1.75,2,2.5,3,4,6,8} → `rc-service cheip-shell restart && sleep 10`. PASS = no glyph corruption; FAIL = crash loop / software fallback.
- Font: `CHEIP_FONT_SCALE` / fontconfig / FreeType render mode. PASS = text clean, `skia-glyph-check.sh` passes.
- FemtoVG atlas: `printf 'femtovg\n' > /var/lib/cheip/renderer && chmod 644 /var/lib/cheip/renderer && rc-service cheip-shell restart`. PASS = log shows "Using FemtoVG OpenGL renderer"; FAIL = stays Skia/Software (cap alone is insufficient — needs the Mesa MR 45483 blitter fix or Skia A/B).
