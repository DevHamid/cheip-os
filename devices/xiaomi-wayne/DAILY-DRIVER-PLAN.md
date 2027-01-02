# Daily-driver plan — Xiaomi Mi 6X (`wayne`), 2027-01-02

What is left before this phone can replace an Android phone day to day, in the
order the work should be done. Every "state" line is a phone observation from
`PROGRESS.md`; every "done when" line is a command whose output is the proof.

Legend: **[small]** a package/script change, rebuild one package or the shell;
**[medium]** kernel patch or a new service, needs a full image;
**[hard]** needs research or hardware work.

---

## Already proven on the phone (do not re-litigate)

Display 1080x2160 @ 60 Hz through Skia OpenGL on Adreno 512, touch, GPU
freedreno, CPU/GPU DVFS, battery + charging, Wi-Fi association, Bluetooth
controller, speaker playback, camera capture through libcamera softisp,
Venus H.264 decode, vibration, LED flash, modem registered with both SIMs
read, calls/SMS control plane. Deferred DRM present fixed the present wait
(0.4 ms/frame); the remaining frame cost is the draw.

---

## 1. Frame pacing — the sheet animation at 60 fps  [small -> medium]

- **State**: `skia frames: cpu 18.7 ms, interval 26.7 ms, draw 18.2 ms,
  present 0.4 ms`; vblank p50 16.7 ms, p95 50.0, mean 24.2 ms, missed 18.6 %.
- **Root cause**: the draw, not the present. The sheet's `clip: true` container
  changes height every frame, so i-slint-core's partial renderer marks the whole
  1080x2160 dirty (`partial_renderer.rs:584-612`, `must_refresh_children`). The
  home's layer cache was also never on (`cache-rendering-hint` evaluated false
  by construction).
- **Done in this build**: home layer cache rebound to an `app-animating`
  property; `cheip-frames.txt` now reports `age N, repaint P%` and the EGL
  display extensions are logged once at startup.
- **Next**: read `age` and `repaint` from the new binary. If `repaint` is ~100 %
  for the sheet, the lever is upstream i-slint-core (dirty region for a clipped
  container); if `age` is 0 the partial path is off and `EGL_EXT_buffer_age` is
  the thing to check. Idle frames (clock tick) tell whether partial rendering
  works at all outside the sheet.
- **Done when**: sheet animation mean >= 55 fps over 2 cycles with `repaint` < 30 %.

## 2. Mobile data — IPA v2.6L  [hard]

- **State**: modem registered (IND TELKOMSEL), packet service attached, SIM
  read, bearers created (APN `www.xlgprs.net`), but `rmnet_ipa0` and `ipa_lan0`
  both DOWN; default route goes out `wlan0`. `ipa2_lite` loaded with refcount 0.
- **Root cause hypothesis**: IPA endpoint/QMAP mux setup is never completed, and
  an MM bearer connect crashes the modem (see `IPA-DATA.md`).
- **Next**: `ip link set rmnet_ipa0 up` and watch `dmesg | grep -i ipa`; check
  the mux id against the QMI bearer profile; confirm `ipa2_lite` gets a client
  refcount. Do this with Wi-Fi off so the default route is unambiguous.
- **Done when**: `ping -I rmnet_ipa0 8.8.8.8` succeeds and `ip route` shows a
  wwan default.

## 3. Modem stability over a long uptime  [medium]

- **State**: firmware assert after roughly 32 minutes of uptime
  (`ps_logging_helper.c:1043`), kernel then blocked in IPA crash recovery.
- **Next**: a soak run with `dmesg -w` captured to a file and
  `/sys/kernel/debug/remoteproc/remoteproc1` state sampled every minute.
- **Done when**: 24 h uptime with the modem still `registered` and no assert.

## 4. Deep sleep  [hard]

- **State**: `/sys/power/mem_sleep` = `[s2idle]`; `suspend_stats` never
  incremented; `/var/lib/cheip/suspend-ok` absent, so the shell refuses to
  sleep and logs the refusal.
- **Next**: `wayne-suspend-probe.sh --freeze 30` with USB detached and SSH not
  connected, then read `suspend_stats` (success/fail counts).
- **Done when**: `success > 0` and `suspend-ok` is written.

## 5. Microphone capture  [medium]

- **State**: speaker playback proven; capture returns noise floor because no
  DAPM route powers `MIC BIAS Internal*`.
- **Fix staged**: `kernel/0032-asoc-msm8916-wcd-analog-power-internal-micbias.patch`
  (AMIC1/2/3 -> MIC BIAS Internal1/2/3), capture-only, not built.
- **Done when**: `arecord -D hw:0,1 -f S16_LE -r 48000 -d 3 | sox - -n stat`
  shows RMS above -60 dBFS while speaking.

## 6. Camera colour  [small -> medium]

- **State**: capture works; log warns about missing `colourGains` and `offsets`;
  software debayer costs 28 ms/frame so preview is slow.
- **Done in this build**: `Awb.colourGains` and `Ccm.ccms[*].offsets` added to
  `imx486.yaml` and `imx376.yaml` (schema from libcamera v0.8.0). Caveat: the
  software ISP never applies Ccm offsets and auto AWB is grey-world, so this
  silences the warnings but does not prove colour.
- **Next**: capture a still outdoors in daylight and compare against a grey
  card; if the cast remains, the fix is in softisp's AWB/CCM application, not
  the tuning file.
- **Done when**: a daylight still is neutral (no green/magenta cast) and the
  warnings are gone from the log.

## 7. Calls and SMS live test  [small]

- **State**: control plane present (MM registered, SIM read, messaging path);
  no live call or SMS has been placed from the phone.
- **Next**: `mmcli -m 0 --voice-create-call` / a real call, and send one SMS.
- **Done when**: one call connects with audio and one SMS is delivered.

## 8. Ambient light sensor  [medium]

- **State**: no ALS IIO channel; proximity/accel/gyro/mag present. Suspected
  missing `sns.reg-xiaomi,wayne` firmware file so the ADSP sensor half never
  enumerates.
- **Next**: check the ADSP firmware file list in the initramfs/rootfs and the
  sensor registry name in the DT.
- **Done when**: `iio:device` for ALS exists and `values` track a flashlight.

## 9. GPS position  [medium]

- **State**: `/dev/gnss` present, LOC session starts, no position/SV reports.
- **Next**: `gpsd`/`mmcli --location-get` with a clear sky view; check the
  modem's LOC service and antenna supply.
- **Done when**: a fix within 2 minutes outdoors.

## 10. Fingerprint  [hard]

- **State**: no device node; sensor model not identified.
- **Next**: identify the part from the downstream DT/Android config, then find
  or write a mainline driver.

## 11. Waydroid  [medium]

- **State**: not initialised on this handset; the upstream image no longer
  ships it.
- **Next**: build an image with the waydroid package and run the wayne script.

## 12. Thermal cooling maps  [small]

- **State**: `pwr-cluster-thermal` has no cooling device, so its 70 C trip is
  inert; CPU cooling maps exist (patches 0004/0006).
- **Next**: bind the GPU/CPU cooling devices to the remaining zones.

---

## Order of work

1. Frame pacing measurement on the build that just landed (cheap, closes a
   named complaint).
2. Microphone (one staged kernel patch, clear pass/fail).
3. Mobile data (the single biggest daily-driver gap).
4. Modem soak, deep sleep, calls/SMS.
5. Camera colour, sensors, GPS, Waydroid, fingerprint.
