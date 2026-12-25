# Android-parity matrix — `sdm660-mainline-research` parity-check, first run on the phone

First matrix from `sdm660-mainline-research2.zip` (`CHECKLIST.md`, `scripts/parity-check.sh`,
`scripts/android-baseline.sh`), executed against the wayne handset over the sanctioned SSH
path. This file is the report the checklist asks for in section F, plus the two things the
checklist assumes and this repo does not have: an Android baseline and an `adb` channel.

| | |
|---|---|
| date | 2026-12-24, 16:42 UTC (run0) and 17:21 UTC (run1) |
| kernel | `7.2.15-sdm660` `#3-xiaomi-wayne SMP PREEMPT Tue Dec 22 18:07:39 UTC 2026` |
| tree | cheip-os `main` at `9d813db` |
| device | Xiaomi Mi 6X, `xiaomi,wayne`/`qcom,sdm660` (`/proc/device-tree/model`) |
| identity gate | `androidboot.serialno=884402d` in `/proc/cmdline`, kernel `7.2.15-sdm660`, model `Xiaomi Mi 6X` — all three checked before any write |
| transport | `wayne-connect.sh ssh` only (PC hop `100.86.22.114` → `cheip@172.16.42.1`) |
| Android baseline | **not captured — no stock Android is installed on this handset** (see "Missing baseline") |
| run0 | `parity-check.sh` unmodified, `--baseline ./baseline` (empty) → `research/parity/run0/` |
| run1 | `parity-check-ssh.sh` (7 documented edits) → `research/parity/run1/` |

## Totals (from `summary.txt`, not by hand)

| run | script | PASS | FAIL | WARN | SKIP | MANUAL | automated parity |
|---|---|---|---|---|---|---|---|
| run0 | `parity-check.sh` (upstream, unmodified) | 27 | 16 | 4 | 3 | 7 | 62 % |
| run1 | `parity-check-ssh.sh` (adapted) | 39 | 13 | 6 | 4 | 8 | 75 % |

`Automated parity = PASS/(PASS+FAIL)`; MANUAL is never counted as PASS (parity-check.sh
lines 12, 322-329). run0 is kept as the "before" record the checklist asks for
(CHECKLIST.md line 18).

## How it was run (and what "adapting for SSH" actually meant)

`parity-check.sh` runs **on the phone**, not over `adb`: it only uses `adb` indirectly, via
the baseline directory that `android-baseline.sh` produces on the Android side
(`parity-check.sh` line 7, `bv()` line 38). So the transport adaptation is:

1. push the script over `wayne-connect.sh ssh` as base64 (`base64 -d` on the phone, then
   `md5sum` compared with the local file — both `b296459a…` for run0),
2. run it as root with a `SUDO_ASKPASS` file on the phone (dmesg and the sensor char
   devices are root-only),
3. pull the whole result directory back as `tar -czf - | base64` (34 KB), which is the only
   file channel that survives the two-hop link (`scp` does not exist on the phone).

Deliberate omissions: **no `--active`** (its `ping -I <wwan>` would start the mobile-data
path that asserts the modem firmware, and its tone/mic/torch tests need a human anyway —
`parity-check.sh` lines 8-9) and **no `--suspend`** (`rtcwake -m mem` can wedge this phone,
line 10).

```
# run0 (upstream script)
SUDO_ASKPASS=/tmp/ask.sh sudo -A sh /tmp/parity-check.sh --baseline /tmp/baseline --out /tmp/parity-run0
# run1 (adapted)
SUDO_ASKPASS=/tmp/ask.sh sudo -A sh /tmp/parity-check-ssh.sh --baseline /tmp/baseline --out /tmp/parity-run1
```

## The 20 tiles (CHECKLIST.md section B) — status and parity level

Levels are the CHECKLIST ones (section D): **A** = hardware recognised (script PASS),
**B** = A + human PASS, **C** = measured within Android-baseline tolerance,
**D** = costs like Android. Only run1 is quoted; `research/parity/run0/results.tsv` has the
unmodified result per id.

| # | Tile | Result IDs (run1) | Status | Level | Evidence / what is missing |
|---|---|---|---|---|---|
| 1 | Device Information | `device.model` `device.soc` `device.kernel` `device.ram` `device.storage` `device.cmdline` PASS | **PASS** | A | `Xiaomi Mi 6X`, `qcom,sdm660`, 3594 MiB, `mmcblk1`, no `cpuidle.off` |
| 2 | Wi-Fi | `wifi.iface` `wifi.scan` `wifi.regdom` PASS, `fw.load` WARN | **WARN** | A | `wlan0`, 1 SSID in scan; `country 00` (no `wireless-regdb`); no connect/download test |
| 3 | Bluetooth | `bt.adapter` PASS | **PASS** | A | `hci0`; pair + audio is a human step |
| 4 | Cellular | `cell.modem_fw` PASS; `cell.mm` FAIL; `cell.data_dev` FAIL | **FAIL** | A only on the firmware | modem remoteproc running, `mmcli -L` = "No modems were found", no `wwan/rmnet/ipa` netdev |
| 5 | VoLTE | `volte` MANUAL | **MANUAL** | — | no open IMS stack (CHECKLIST section E); modem does advertise the QMI IMS services (`evidence/qmi-control-plane-20261225/01-qrtr-lookup.txt:23,43`) — gap is userspace. **Waiver [W-2](WAIVERS.md#w-2--volteims-and-carrier-features-tile-5-unlikely), unsigned** |
| 6 | NFC | `nfc` SKIP | **N/A** | — | phone has no NFC (owner-confirmed). **Waiver [W-1](WAIVERS.md#w-1--nfc-tile-6-na), unsigned** |
| 7 | Charging port | `charge.supply` `charge.online` `usb.udc` PASS, `charge.typec` WARN | **WARN** | A | charger online at 3.66 V / −127 mA. The `typec` class is absent **by design**: `CONFIG_TYPEC=y` but no TCPM and no PM660 port driver, no `typec` node in the DT — CC detection lives inside the SMB2 charger, so `pm660-charger.usb_type` is the only userspace-visible trace of it. Data is USB2-only (`maximum-speed = "high-speed"`, no SS PHY) with the role from one ID GPIO (`extcon_usb`, tlmm 58). The handset enumerated on the PC as `1d6b:0104` "Cheip OS" / `cheip-735` with `cdc_acm`+`cdc_ether`, at 12 Mbps because of a 12 Mbps hub in the chain. **Both cable orientations still untested** — procedure, expectations and probe: `USB-PORT.md`, `tools/probe-usb-port.sh` |
| 8 | Battery health | `battery.node` `battery.sane` PASS, `battery.health` WARN | **WARN** | A | `qcom-battery` 6 %, 38.8 °C; `charge_full*` not exposed → no health %, nothing to compare to Android |
| 9 | Speaker & microphone | `audio.cards` `audio.playback` `audio.capture` PASS, `audio.ucm` WARN, `audio.active` SKIP | **WARN** | A | card 0 `X6X`, 2 playback + 2 capture devices; no usable UCM profile; tone/mic need `--active` + a human |
| 10 | Vibration | `vibra.node` PASS | **PASS** | A | input force-feedback device (`spmi_haptics`); "does it buzz" is a human step |
| 11 | Touch screen | `touch.device` PASS, `touch.multitouch` MANUAL | **PASS** | A | `nt36672a-ts` (event3, ABS) — the upstream regex missed this name, see adapt 3 |
| 12 | Colour & burn-in | `display.conn` `display.backlight` PASS, `display.colour` MANUAL | **PASS** | A | `card1-DSI-1` connected, 1080x2160, backlight 1069/4095 |
| 13 | Camera | `camera.sensor` FAIL, `camera.capture` SKIP, `camera.quality` MANUAL | **FAIL** | — | CAMSS up, media graph has no sensor entity (no IMX486/IMX376 driver); expected (CHECKLIST: Hard). Capture is an open fix card (`t_554e7930`), **quality is waived: [W-4](WAIVERS.md#w-4--camera-image-quality-tile-13-quality-half-unlikely), unsigned** |
| 14 | LED flash (rear **and** front) | `flash.rear` FAIL, `flash.front` FAIL | **FAIL** | — | `/sys/class/leds` holds only `mmc1::` — the PMIC flash channels are not exposed as LED class devices at all |
| 15 | Buttons | `buttons.devices` PASS, `buttons.press` MANUAL | **PASS** | A | `pm8941_pwrkey`, `pm8941_resin`, `gpio-keys` |
| 16 | Light & proximity | `sensor.light` FAIL, `sensor.proximity` FAIL, `sensor.proximity.hw` PASS, `sensor.proximity.measured` MANUAL, `sensor.light.hw` WARN | **WARN** | A (proximity) | proximity streams via the buffered path (constant 0.05 = nothing detected, near/far untested); **light is not exposed**: `qcom_smgr` enumerates the LiteOn LTR578 ALS half but no `in_illuminance` channel exists anywhere |
| 17 | Accelerometer | `sensor.accel` FAIL (no `*_raw`), `sensor.accel.hw` PASS, `sensor.accel.measured` PASS | **PASS** | A (+physical range) | `\|a\| = 9.648 m/s²` over 27 buffered samples (target 9.81) — matches the independent read in `PROGRESS.md` (9.635) |
| 18 | Gyroscope | `sensor.gyro` FAIL, `sensor.gyro.hw` PASS, `sensor.gyro.measured` PASS | **PASS** | A (+physical range) | `\|w\| = 0.00276 rad/s` (< 0.2). A run that samples while the handset is moving reports 0.36 — motion, not a sensor fault (`sensors-confirm.txt`) |
| 19 | Compass | `sensor.compass` FAIL, `sensor.compass.hw` PASS, `sensor.compass.measured` WARN | **PASS** (confirmed separately) | A (+physical range) | in-run sample missed the window; four separate reads give `\|B\| = 0.51 gauss` (0.25–0.65 expected) |
| 20a | Biometrics: fingerprint | `bio.fingerprint` FAIL | **FAIL** | — | no reader bound, no `fprintd`; sensor model unknown without an Android baseline; sensor is FPC (`run1/dmesg.txt:69`). **Waiver [W-5](WAIVERS.md#w-5--fingerprint-tile-20a-unlikely), unsigned** |
| 20b | Biometrics: face unlock | `bio.face_camera` `bio.face_stack` FAIL, `bio.face` MANUAL | **FAIL** | — | front camera does not work yet, `howdy` not installed. **Waiver [W-6](WAIVERS.md#w-6--face-unlock-tile-20b-hard-feature--unlikely-11-security), unsigned** |

## Non-1:1 items — waivers (CHECKLIST §E, WORKFLOW G3)

`CHECKLIST.md` §E (lines 84-90) and gate G3 (`WORKFLOW.md:101-105`) require every
item that cannot reach 1:1 to be listed explicitly with a signed waiver instead of
being dropped. The register is [`WAIVERS.md`](WAIVERS.md); this is the matrix-side
index. **All eight entries are unsigned, so G3 is not met** — the list exists, the
owner's signature does not.

| # | Item | CHECKLIST | Status | Where it bites |
|---|---|---|---|---|
| W-1 | NFC | tile 6, §E (no hardware) | **N/A** | tile 6 only |
| W-2 | VoLTE/IMS and carrier features | tile 5, §E:84 | **Unlikely** | tile 5, and "calls" in tile 4 |
| W-3 | Widevine L1/DRM, Play Integrity, banking apps | §E:85 | **Unlikely** | no tile; blocks real-world app use, incl. Waydroid Play |
| W-4 | Camera image quality | tile 13, §E:86 | **Unlikely** (capture stays Hard/open) | the quality half of tile 13 |
| W-5 | Fingerprint | tile 20a, §E:87 | **Unlikely** | tile 20a |
| W-6 | Face unlock | tile 20b, §E:88 | **Hard** (feature) / **Unlikely** (1:1 security) | tile 20b |
| W-7 | Battery life, last 20 % | §E:89, level D | **Hard** | level D column; no tile |
| W-8 | Xiaomi features (MIUI, FM radio, IR blaster) | §E:90 | **N/A** (MIUI) / out of scope pending hardware fact | none measured |

Two of the eight are N/A (nothing to lose), three are Unlikely with a named
proprietary dependency (IMS stack, CDM/attestation, FPC trusted app), two are Hard
but not equivalent (face, battery life), and one is a hardware question the owner can
settle in a sentence (FM/IR). Nothing in §E was silently dropped.

## Section C (system-level items)

| item | Result IDs | Status | Note |
|---|---|---|---|
| GPU | `gpu.node` `gpu.mesa` PASS | **PASS** | render node + Mesa freedreno; the 1.5 s `a530_pm4.fw` failure is retried at 53 s ("from new location") |
| GPU rendering (text, fps) | — | **not run** | needs `scripts/gfx-triage.sh` + eyes on the screen; shell renderer work is in `GFX-TRIAGE.md` |
| CPU frequency | `cpu.freq` PASS | **PASS** | 2 policies, 21 and 28 rates (`300000..1824000` / `..2342400`) |
| Idle | `cpu.idle` PASS | **PASS** | `cpu-sleep-0-0` usage 2 835 223, so deeper-than-WFI states are entered |
| Suspend/resume | `suspend.avail` PASS, `suspend.cycle` SKIP | **partial** | `[s2idle]` only; the 15 s cycle needs `--suspend` and is treated as risky on this handset |
| Thermal | `thermal.zones` PASS | **PASS** | 12 zones, hottest 52.1 °C at idle (no zone ≥ 90 °C) |
| Kernel log | `dmesg.errors` `probe.deferred` `rtc` PASS, `fw.load` WARN | **WARN** | 0 error-level lines, no deferred probes; 2 firmware load failures (below) |
| Standby power | — | **not measured** | needs screen off + charger unplugged for 10 min |
| Reboot loop / soak | — | **not run** | 5 cold boots and 30 min soak are outside this card |

## The seven edits that make the script correct on this board

Each edit is marked `[ssh-adapt N]` in place in `tools/parity/parity-check-ssh.sh`, and the
whole delta is `tools/parity/parity-check-ssh.patch`. Line numbers are the upstream script's.

| # | upstream line | what was wrong | fix |
|---|---|---|---|
| 1 | `parity-check.sh:51` | `grep -q '^mmcblk0$'` — this kernel numbers the eMMC **mmcblk1** (the bootloader cmdline still says `mmcblk0p61`) | accept `mmcblk[0-9]+`, report the real name |
| 2 | `:146` | `[ -s /proc/asound/cards ]` — procfs reports `st_size = 0`, so the test is always false and a working card is reported as "no ALSA cards" | `-r` + a real card-line match |
| 3 | `:170` | touch regex has `nvt`/`goodix`/… but the panel controller here is `nt36672a-ts` | add `nt[0-9]{3,5}` |
| 4 | `:281` | any `adreno` line containing `fail` is a WARN — but `a530_pm4.fw failed with error -2` at 1.5 s is retried and succeeds at 53 s | ignore the pre-rootfs attempt, report the `from new location` loads |
| 5 | `:249-263` | every sensor check reads `in_accel_x_raw` / `in_anglvel_x_raw` / `in_magn_x_raw` / `in_proximity`; the ADSP-backed `qcom-smgr-*` devices expose only `*_scale` + `scan_elements/*`, so present hardware is reported FAIL | record `sensor.*.hw` from the device `name` |
| 6 | `:249-263` | same root cause, but "recognised" is not a measurement | measure through the buffered char device with `tools/parity/iio-buffered-read.py` and record `sensor.*.measured` |
| 7 | `:150` | `alsaucm listcards \| grep -q .` — the failure output is the literal text `list is empty`, so a card with **no usable profile** reported PASS | filter that line; report the `snd_use_case_mgr_open … -2` error instead |

`iio-buffered-read.py` also carries two facts that cost a round each if rediscovered:

- the sample record is **24 B** for accel/gyro/mag (3 × `s32` + 4 B pad + 8 B timestamp at
  offset 16) and **16 B** for prox (`u32` + pad + timestamp) — verified on the wire with six
  24-byte reads (`x,y,z,0,ts_lo,ts_hi`). A cumulative-offset reader without the alignment
  hole reads garbage frames and still returns plausible-looking magnitudes, so the record
  layout must be proven, not assumed;
- `in_*_sampling_frequency` reads **0** until a session sets it; a buffer enabled at 0 Hz
  delivers no sample at all. The reader sets 20 Hz and restores the old value afterwards,
  together with `buffer/enable` and every `*_en` (checked after every run: all four back to 0).

## Missing baseline — why no tile reaches level C

`CHECKLIST.md` line 14 wants `android-baseline.sh` run on **stock Android** and pulled with
`adb pull`. Neither is possible on this handset any more:

- `adb devices` on the PC is empty; the phone boots ChiepOS, and `android-baseline.sh` is a
  `/system/bin/sh` script that reads `getprop`, `dumpsys`, `pm list features` and
  `/sys/class/power_supply/battery` (`android-baseline.sh:1-47`) — none of that exists here.
- Capturing it would mean flashing stock Android back over p61, i.e. destroying the install
  and the userdata path this card is explicitly forbidden to touch.
- A Waydroid/LineageOS container is **not** a substitute: it reports the host kernel's sysfs
  and a virtualised sensor/camera HAL, so it would fabricate the numbers it is supposed to
  measure.

Consequences, stated plainly: `baseline.env` is empty, so the baseline-dependent checks are
absent from both runs (`bv()` returns nothing at `parity-check.sh:38`; `battery.vs_android`,
`cpu.max_vs_android` and the `nfc` hardware gate never fire). **No tile is claimed at level
C**, and none at level B either — every human step in section B is still outstanding. The
measured sensor magnitudes are compared against the CHECKLIST's physical targets, not against
Android. The same absence is why several §E waivers rest on the phone's own boot description
and on owner-confirmed hardware facts instead of `features.txt` — see
[`WAIVERS.md`](WAIVERS.md) §"Baseline status".

## Findings worth their own card

1. **Flash LEDs are not exposed at all.** `/sys/class/leds` = `mmc1::` only. Both `flash.*`
   checks fail because there is no LED class device for the PMIC flash channels, not because
   detection is picky (`REAR_LED`/`FRONT_LED` overrides at `parity-check.sh:213-214` cannot
   help either).
2. **`qcom/sensors/sns.reg-xiaomi,wayne` is missing from the image** —
   `qcom_sns_reg … Direct firmware load for qcom/sensors/sns.reg-xiaomi,wayne failed with
   error -2` (dmesg, 18.8 s). This is the sensor-registry file; the ADSP still enumerates all
   seven sub-sensors, but the ALS half gets no IIO channel, which is exactly the
   `sensor.light` FAIL. Worth checking whether the file exists in the `firmware-qcom-sdm660`
   package under a different name.
3. **No usable UCM profile**: `alsaucm listcards` → `snd_use_case_mgr_open … failed to import
   hw:0 use case configuration -2`, `list is empty`, even though the card and its playback and
   capture devices are there. Upstream's false PASS is fixed (adapt 7); the gap is real.
4. **Modem**: remoteproc running, `mmcli` sees nothing (`No modems were found`) and there is
   no data netdev — unchanged from `MODEM.md`, and mobile data is still the known IPA 2.6L
   wall.
5. **Compass is flaky in a back-to-back run.** Four standalone reads succeed, the in-run
   sample (third sensor in sequence) misses its window 3 × 8 s. Recorded as WARN, not as a
   sensor fault, until someone reproduces it deliberately.

## Reproduce

```sh
# from the workspace, with wayne-connect.sh in $PWD
sh wayne-connect.sh ssh "$(cat cmd-push.txt)"     # base64 push + md5 check, both scripts
sh wayne-connect.sh ssh "$(cat cmd-run1.txt)"     # adapted run, ~90 s
sh wayne-connect.sh ssh 'cd /tmp && tar -czf - parity-run1 | base64' > run1.b64
```

## Files

| path | what |
|---|---|
| `tools/parity/parity-check-ssh.sh` | the adapted checker (7 edits, each marked in place) |
| `tools/parity/parity-check-ssh.patch` | the exact delta against `parity-check.sh` |
| `tools/parity/iio-buffered-read.py` | buffered IIO reader used by `sensor.*.measured` |
| `research/parity/run0/` | unmodified script: `results.tsv`, `summary.txt`, raw logs |
| `research/parity/run1/` | adapted script: `results.tsv`, `summary.txt`, `console.txt`, `dmesg.txt`, `iio-buffered-read.txt`, `sensors-confirm.txt`, raw logs |
| [`WAIVERS.md`](WAIVERS.md) | the §E register: one waiver per non-1:1 item, unsigned |
| [`STATUS.md`](STATUS.md) | tile levels + waiver ids, transcribed from this file (no re-measurement) |
