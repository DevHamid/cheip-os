# SDM660 Android-Parity Checklist

Based on the 20 tiles of the "Manual Test" app you showed, plus the system-level items from the research.
"Parity" means: it does what stock Android on the **same phone** does. The reference is the Android
baseline you capture with `scripts/android-baseline.sh`, not my memory of the spec.

Legend for "Expected today" (my inference from research, NOT measured on your phone):
**Likely** works or close; **Possible** needs DT/firmware/userspace work; **Hard** missing driver or deep work;
**Unlikely** probably never 1:1; **Unknown** depends on hardware facts not in the files.

## A. Before anything else

- [ ] Hardware facts (owner-confirmed): no NFC; fingerprint sensor present; face unlock present; two LED flashes (rear and front). Baseline `leds.txt` must name both flash LEDs
- [ ] Capture Android baseline on stock Android: `sh scripts/android-baseline.sh`, then `adb pull /sdcard/sdm660-baseline ./baseline`
- [ ] Back up `modemst1`, `modemst2`, `fsg`, `persist` (HOWTO-AND-CAVEATS.md section 1)
- [ ] Confirm tree and version (use pmaports `main`, kernel 7.2.15 tag, not the 6.14.6 snapshot)
- [ ] Boot with `fastboot boot` only; keep a known-good boot image
- [ ] Run `sh scripts/parity-check.sh --baseline ./baseline --out run0` and keep `run0/` as the "before" record

## B. The 20 tiles

Script IDs are the first column in `results.tsv`. "Pass criteria" are what the script checks plus the human step.

| # | Tile | Pass criteria (Linux) | Script ID | Expected today |
|---|---|---|---|---|
| 1 | Device Information | model, SoC compatible, RAM, eMMC visible | `device.*` | Likely |
| 2 | Wi-Fi | `wlan0` exists, scan sees SSIDs, regdomain set, no firmware load errors; human: connect and run a download | `wifi.*`, `fw.load` | Possible (BDF for your board) |
| 3 | Bluetooth | `hci0` exists; human: pair a device, play audio | `bt.adapter` | Possible (BT_QCA built; needs DT/firmware) |
| 4 | Cellular | modem remoteproc `running`, ModemManager sees modem, registered, mobile netdev exists, ping over it | `cell.*` | Control plane Likely; data Hard (IPA 2.6L) |
| 5 | VoLTE | IMS registered like Android | `volte` | Unlikely |
| 6 | NFC | this phone has no NFC hardware (owner-confirmed): mark N/A, nothing to test | `nfc` | N/A |
| 7 | Charging Port | USB/Mains supply, typec role, UDC; human: charge and data both work, both cable orientations | `charge.*`, `usb.udc` | Possible |
| 8 | Battery Health | Battery node, capacity/voltage plausible, full/design %, design within 10% of Android | `battery.*` | Possible (jasmine has FG drivers; Wayne DT unverified) |
| 9 | Speaker & Microphone | ALSA card, playback + capture devices, UCM, mic non-silent; human hears tone; also earpiece, headset jack, call routing | `audio.*` | Possible (machine driver under review) |
| 10 | Vibration | vibrator LED or FF device; human feels it | `vibra.*` | Unknown |
| 11 | Touch Screen | touch input device with ABS; human: multitouch, edges, corners | `touch.*` | Likely (jasmine uses novatek-nvt-ts; Wayne IC unverified) |
| 12 | Colour & Burn-in | connector connected, backlight present; human: colour fills vs Android, no ghosting | `display.*` | Likely (panel for Wayne unverified) |
| 13 | Camera | media graph has a sensor, `cam` captures a frame; human: image quality, focus, front+rear | `camera.*` | Hard (CCI off, no sensor drivers in config) |
| 14 | LED Flash (rear **and** front) | two flash/torch LEDs found; each one lights and the human confirms which is rear and which is front | `flash.rear`, `flash.front`, `flash.light.*` | Unknown (two PMIC flash channels; front may need its own DT node) |
| 15 | Buttons | key input devices; human: POWER, VOL+, VOL- events | `buttons.*` | Likely |
| 16 | Light & Proximity | IIO illuminance and proximity; human: cover/uncover | `sensor.light`, `sensor.proximity` | Unknown (may be behind ADSP) |
| 17 | Accelerometer | `|a|` about 9.81 m/s2 at rest | `sensor.accel` | Unknown |
| 18 | Gyroscope | `|w|` under 0.2 rad/s at rest | `sensor.gyro` | Unknown |
| 19 | Compass | `|B|` about 0.25 to 0.65 gauss | `sensor.compass` | Unknown |
| 20a | Biometrics: fingerprint (hardware exists) | fprintd sees a reader; enroll, verify, reject a wrong finger | `bio.fingerprint` | Unlikely (vendor trusted app; sensor model unknown until baseline) |
| 20b | Biometrics: face unlock (exists on Android) | front camera works first, face-auth stack installed, enroll and unlock, photo-spoof rejected | `bio.face_camera`, `bio.face_stack`, `bio.face` | Hard (depends on camera, then userspace such as howdy+PAM; not security-equivalent to Android) |

Checklist per tile (copy once per tile and tick):

- [ ] Hardware exists on this phone (baseline `features.txt`/`HAS_*`). If not, mark N/A with evidence
- [ ] Script check PASS
- [ ] Human check PASS (date, who, what was tested)
- [ ] Behaviour compared with Android baseline within tolerance
- [ ] Regression re-run after the next kernel/DT change

## C. System-level items (not in the app, but Android needs them)

- [ ] **GPU**: `/dev/dri/renderD*`, freedreno renderer, no zap-shader errors, compositor runs at display refresh (`gpu.*`)
- [ ] **CPU frequency**: more than one OPP per policy, max matches Android baseline (`cpu.freq`, `cpu.max_vs_android`)
- [ ] **Idle**: deeper states than WFI are entered; `cpuidle.off=1` removed (`cpu.idle`, `device.cmdline`)
- [ ] **Suspend/resume**: 15 s suspend returns, Wi-Fi/modem/touch recover (`suspend.cycle`, needs `--suspend`)
- [ ] **Thermal**: zones present, no zone at or above 90 C at idle (`thermal.*`)
- [ ] **Kernel log**: error-level lines reviewed, no deferred probes, no firmware load failures (`dmesg.errors`, `probe.deferred`, `fw.load`)
- [ ] **Standby power**: screen off, charger unplugged, 10 minutes, record `current_now`; compare with Android's value
- [ ] **Reboot loop**: 5 cold boots, all checks identical each time (catches probe-order bugs)
- [ ] **Soak**: 30 minutes idle and 30 minutes load without a hang or thermal runaway

## D. Parity levels (what you may claim)

| Level | Meaning | Evidence needed |
|---|---|---|
| A | Hardware recognised | script PASS |
| B | Works | script PASS and human PASS |
| C | Behaves like Android | measured values within tolerance of baseline (battery capacity, CPU max, sensor magnitudes, audio routes) |
| D | Costs like Android | standby current, idle temperature, boot-to-UI time measured and reported next to Android |

"1:1" may be claimed for a feature only at level C or higher, and for the whole phone only when every
applicable tile is C and D is measured. Tolerance numbers are yours to set; I suggest starting at:
battery design within 10%, CPU max at least equal, standby current within 1.5x of Android (a proposed target, not evidence).

## E. Things that will probably never be 1:1 (be honest in reports)

- **VoLTE/IMS and carrier features**: depend on Qualcomm/Xiaomi IMS stack and carrier profiles (inference).
- **Widevine L1 / DRM video, Play Integrity, banking apps**: Android security stack, not hardware.
- **Camera image quality**: Android uses the vendor ISP pipeline and tuning; open software ISP will look different.
- **Fingerprint**: the sensor exists, but the vendor trusted application is proprietary (inference); it only becomes possible if the sensor has a libfprint-compatible protocol, which the baseline `biometrics.txt` will help identify.
- **Face unlock**: a Linux PAM face stack (for example howdy) runs on a working front camera but is not the same security class as Android's implementation (inference).
- **Battery life**: depends on every idle/power item above; the last 20 percent is the hardest.
- **Xiaomi features** (MIUI services, FM radio, IR blaster if present): out of scope.

## F. Report template (one per run)

```
Run: <date> kernel <uname -r> tree <commit> baseline <dir>
Totals: PASS x / FAIL y / WARN z / MANUAL n  (automated parity p%)
Changed since last run: <patch/config/DT>
Newly passing: <ids>   Regressions: <ids>
Human checks done: <tile: result>
Open blockers (with evidence IDs): <...>
Parity level reached per tile: A/B/C/D table
```
