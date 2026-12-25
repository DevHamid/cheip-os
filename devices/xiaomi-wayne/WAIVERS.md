# Waivers — the items that cannot reach 1:1 with Android

`CHECKLIST.md` section E (lines 84-90) lists what will probably never be 1:1, and
`WORKFLOW.md` gate **G3** (lines 101-105) says those items "must be listed explicitly
with a signed waiver; they are not silently dropped". This file is that list.

Each entry uses the five fields of `templates/waiver.md` (lines 1-6), plus a status
and a re-open trigger so a later worker can tell a closed decision from a stale one.

Status words are the checklist's own: **N/A** = nothing to do on this hardware,
**Unlikely** = no realistic 1:1 path, **Hard** = possible with open software but not
equivalent. Nothing in this file is *closed*: every signature line is blank, so G3
still needs the owner's hand. The job here is to stop the items disappearing.

## Baseline status — read this before the entries

The Android reference (`baseline.env`, `features.txt`, `HAS_*`) **does not exist**:
stock Android is not installed on this handset, `adb` is empty, and reflashing is
forbidden (`PARITY-MATRIX.md` §"Missing baseline"). Consequences used
throughout:

- the checklist's hardware facts are the **owner-confirmed** ones in
  `CHECKLIST.md:13` — no NFC, fingerprint present, face unlock present, two LED
  flashes — not `features.txt` values;
- every "what Android does" statement below is either a checklist inference
  (`CHECKLIST.md` section E) or read from Xiaomi's own boot description in
  `/proc/cmdline` (`research/parity/run1/dmesg.txt:69`);
- the on-device evidence is the adapted parity run (`research/parity/run1/results.tsv`,
  line numbers cited below) plus the read-only QMI probe in
  `evidence/qmi-control-plane-20261225/`.

## Register

| # | Item | CHECKLIST | Status | Entry | Signed |
|---|---|---|---|---|---|
| W-1 | NFC | tile 6 | **N/A** | below | no |
| W-2 | VoLTE/IMS and carrier features | tile 5, §E:84 | **Unlikely** | below | no |
| W-3 | Widevine L1/DRM video, Play Integrity, banking apps | §E:85 | **Unlikely** | below | no |
| W-4 | Camera image quality | tile 13, §E:86 | **Unlikely** (capture itself: Hard, open) | below | no |
| W-5 | Fingerprint | tile 20a, §E:87 | **Unlikely** | below | no |
| W-6 | Face unlock | tile 20b, §E:88 | **Hard** (feature) / **Unlikely** (1:1 security) | below | no |
| W-7 | Battery life, the last 20 % | §E:89, level D | **Hard** | below | no |
| W-8 | Xiaomi features (MIUI services, FM radio, IR blaster) | §E:90 | **N/A** (MIUI) / out of scope pending hardware fact | below | no |

Not waived here: every other FAIL/WARN tile in `PARITY-MATRIX.md` (camera capture,
flash LEDs, light sensor, modem data) is an **open fix card**, not a waiver. A waiver
means "we decided not to chase 1:1", never "we have not done it yet".

---

## W-1 — NFC (tile 6): N/A

- **Item and CHECKLIST tile**: 6, "this phone has no NFC hardware (owner-confirmed):
  mark N/A, nothing to test" (`CHECKLIST.md:31`).
- **Why parity cannot be reached (evidence)**: there is no hardware to reach it with.
  Owner-confirmed in the hardware facts (`CHECKLIST.md:13`); the checker skips it
  (`research/parity/run1/results.tsv:16`, `nfc SKIP`); no NFC node or driver exists
  in the images (`PARITY-MATRIX.md` tile 6). The baseline key `HAS_NFC`
  (`android-baseline.sh:29`) was never captured, but the hardware fact does not
  depend on it.
- **What the user loses compared with Android**: nothing this phone ever had — no
  tap-to-pay, no NFC tags, no NFC pairing.
- **Alternative offered, if any**: none needed.
- **Decision date and operator signature**: ____-__-__ ______________ (owner)

## W-2 — VoLTE/IMS and carrier features (tile 5): Unlikely

- **Item and CHECKLIST tile**: 5, "IMS registered like Android"; section E line 84.
- **Why parity cannot be reached (evidence)**:
  1. VoLTE is not a kernel feature: Android registers on IMS with Xiaomi's
     proprietary IMS client, which drives the modem's QMI IMS services with a
     carrier profile. No open Linux IMS client ships carrier profiles
     (`CHECKLIST.md:30` "Unlikely", `:84`).
  2. The transport does exist — the modem firmware advertises it: *IMS application
     service* (id 33), *IMS settings service* (id 18) and *Voice service* (id 9) in
     the read-only service dump `evidence/qmi-control-plane-20261225/01-qrtr-lookup.txt:23,29,43`.
     So the gap is userspace, not the modem.
  3. There is nothing on the Linux side that performs IMS registration: the checker
     leaves the tile MANUAL (`research/parity/run1/results.tsv:15`).
  4. On mainline the modem is not even stable yet: the firmware asserts ~185 s after
     boot (`FEATURES.md:115`, `ps_logging_helper.c:1043`; card `t_47ff0d44`), so the
     CS-registered state is proven only on the OpenWrt/vendor-4.19 image
     (`MODEM.md` §2026-12-25, and `evidence/qmi-control-plane-20261225/README.md`).
- **What the user loses compared with Android**: VoLTE calls and the carrier
  features that ride on IMS (VoWiFi, RCS, carrier aggregation control). Calls fall
  back to CS/3G/2G where the network still offers it; on an LTE-only network there
  would be no voice at all.
- **Alternative offered, if any**: CS voice through ModemManager once the mainline
  modem survives a normal session; keep the phone on the vendor ROM when VoLTE is
  required.
- **Re-open trigger**: an open IMS client with a carrier profile (e.g. libqmi/MM IMS
  support that registers, not only Gets) **and** a mainline modem that stays up for
  >30 min. Neither exists today.
- **Decision date and operator signature**: ____-__-__ ______________ (owner)

## W-3 — Widevine L1/DRM video, Play Integrity, banking apps (§E:85): Unlikely

- **Item and CHECKLIST tile**: section E line 85 — "Android security stack, not
  hardware". Not a tile; it gates tiles 1-20 only through "can I run this app".
- **Why parity cannot be reached (evidence)**:
  1. The handset is not in a verified-boot state: its own boot description says
     `androidboot.verifiedbootstate=orange` (`research/parity/run1/dmesg.txt:69`).
     Hardware key attestation therefore cannot produce a certified verdict.
  2. Inside Waydroid there is no verified boot, no hardware key attestation and no
     Play certification, so **Play Integrity / SafetyNet device verdicts fail
     regardless of the compatibility layer**
     (`docs/waydroid-sandboxed-play.md:270-275`, `docs/waydroid-play-user-guide.md:114-118`,
     `WAYDROID.md:138`).
  3. No Widevine CDM is implemented in this project at any level: the only mention
     in the tree is the unlock guide's cost list
     (`docs/guides/UNLOCK-BOOTLOADER.md:35,103`). L1 needs both a CDM and a
     hardware-backed keybox that a custom OS cannot obtain.
- **What the user loses compared with Android**: DRM streaming at HD (Netflix,
  Prime, Disney+), Play-certified apps, most banking/payment apps and Google Pay.
- **Alternative offered, if any**: non-DRM playback of local media, F-Droid and
  sideloaded apps, browser-based access to the same services at the quality the
  browser allows. Banking through the web UI.
- **Re-open trigger**: a Google-certified non-Android OS image for this device —
  not on any roadmap. Do not spend time on "fixes" here.
- **Decision date and operator signature**: ____-__-__ ______________ (owner)

## W-4 — Camera image quality (tile 13, quality half): Unlikely

- **Item and CHECKLIST tile**: 13, the `camera.quality` half — "Android uses the
  vendor ISP pipeline and tuning; open software ISP will look different"
  (`CHECKLIST.md:86`).
- **Why parity cannot be reached (evidence)**:
  1. Today there is no frame at all, so quality is not even measurable: the CAMSS
     write master never completes a frame — "the camera stack is up and the pipeline
     streams, but the CAMSS write master never completes a frame"
     (`evidence/camera-capture-2026-12-25/README.md:3-6`; open card `t_554e7930`).
  2. The three sensors are identified — IMX486 rear main (slot 1), IMX376 rear aux
     (slot 0), IMX376 front (slot 2) — with rails, MCLK and reset GPIOs
     (`CAMERA.md:7-16`), but autofocus (DW9763) and the EEPROM calibration chips are
     still disabled (`CAMERA.md:89`), and per-module tuning data is vendor-only.
  3. `camera.quality` is MANUAL in the checker precisely because it needs a human
     comparison against Android photos (`research/parity/run1/results.tsv:37`).
- **What the user loses compared with Android**: focus speed, exposure and colour
  tuning, HDR and low-light behaviour. A *working* camera is the realistic goal;
  pixel-level parity is not.
- **Alternative offered, if any**: open capture path (libcamera/`cam` + CAMSS/VFE),
  side-by-side photo comparison recorded as a measurement rather than a parity
  claim. Re-open only after the first frame.
- **Re-open trigger**: first non-empty frame (`t_554e7930` → `t_4062c74f`), then a
  deliberate tuning comparison. Capture itself stays Hard, not waived.
- **Decision date and operator signature**: ____-__-__ ______________ (owner)

## W-5 — Fingerprint (tile 20a): Unlikely

- **Item and CHECKLIST tile**: 20a — "Unlikely (vendor trusted app; sensor model
  unknown until baseline)" (`CHECKLIST.md:45`).
- **Why parity cannot be reached (evidence)**:
  1. The sensor is **FPC** — `androidboot.fpsensor=fpc` in the phone's own kernel
     command line (`research/parity/run1/dmesg.txt:69`).
  2. Nothing is bound on Linux: `bio.fingerprint` FAIL, "fingerprint sensor exists
     (owner-confirmed) but no driver/reader bound"
     (`research/parity/run1/results.tsv:57`).
  3. The exact model and protocol are unknown — no Android `biometrics.txt` exists
     (baseline never captured, §"Baseline status"), and the vendor trusted
     application is proprietary, so it only becomes possible if the sensor speaks a
     libfprint-compatible protocol (`CHECKLIST.md:87`).
- **What the user loses compared with Android**: fingerprint unlock. PIN/password
  remains, plus face (W-6) if it ever lands.
- **Alternative offered, if any**: none functional today. If someone wants to
  chase it, the cheap first step is to enumerate the sensor and read its ID (SPI
  device / vendor dmesg on the stock ROM) and check it against libfprint's
  supported FPC list **before** any driver work.
- **Re-open trigger**: sensor enumerated with a readable ID, or an Android baseline
  that names the part. Until then this is a research question, not a fix card.
- **Decision date and operator signature**: ____-__-__ ______________ (owner)

## W-6 — Face unlock (tile 20b): Hard (feature) / Unlikely (1:1 security)

- **Item and CHECKLIST tile**: 20b — "Hard (depends on camera, then userspace such
  as howdy+PAM; not security-equivalent to Android)" (`CHECKLIST.md:46`).
- **Why parity cannot be reached (evidence)**:
  1. Open dependency on the front camera: IMX376 is slot 2 (`CAMERA.md:16`) and no
     frame exists yet (W-4). The checker says it plainly:
     `bio.face_camera` FAIL "face unlock needs the front camera working first"
     (`research/parity/run1/results.tsv:58`).
  2. No userspace face stack is installed: `bio.face_stack` FAIL, "no face-auth
     stack (howdy + PAM) installed" (`run1/results.tsv:59`).
  3. Even when both land, a 2D camera + howdy is not the same security class as
     Android's face unlock: no IR/depth, no TEE, and photo spoofing must be tested
     and reported (`CHECKLIST.md:88`; `run1/results.tsv:60`).
- **What the user loses compared with Android**: face unlock as a convenience login
  is reachable; Android's secure face unlock is not. This entry waives **1:1
  security**, not the feature.
- **Alternative offered, if any**: howdy + PAM as a convenience unlock, claimed at
  level B at most, with PIN kept as the real credential and the spoof result
  reported. Work is already carded as `t_107175ce` (blocked on front capture) and
  `t_6dfe7891` (front/aux capture).
- **Re-open trigger**: front-camera frame proven. Do not start howdy work before it.
- **Decision date and operator signature**: ____-__-__ ______________ (owner)

## W-7 — Battery life, the last 20 % (§E:89, level D): Hard

- **Item and CHECKLIST tile**: section E line 89 — "depends on every idle/power item
  above; the last 20 percent is the hardest". Gates level D in section D.
- **Why parity cannot be reached (evidence)**:
  1. Measured today: standby **≈330 mA mean** with the screen off (`SUSPEND.md:118-130`),
     against the SDM630 reference point in the same file (Moto X4: 277 mA → ~117 mA
     once cluster states were dropped). The draw is dominated by the panel still
     scanning out and by missing cluster power-collapse (PSCI power domains).
  2. The remaining gap is known and owned, not mysterious: PSCI CPU power domains
     (cards `t_267ccbb2`, `t_e24fc862`, `t_460b9bca`) plus suspend, which today
     offers `s2idle` only.
  3. Level D is defined as "costs like Android", i.e. measured **next to** an Android
     baseline (`CHECKLIST.md:76`). That baseline does not exist (§"Baseline status"),
     so even a perfect result cannot be claimed as parity — only as an absolute
     number.
- **What the user loses compared with Android**: standby endurance. At ~330 mA
  screen-off the phone is far from the reference, so "charge it every night" stays
  true for now.
- **Alternative offered, if any**: report absolute mA and idle temperature; compare
  against the SDM630 reference and against Android **only when a stock unit can be
  measured**. Never claim level D from an absolute number alone.
- **Re-open trigger**: PSCI domains + a proven suspend cycle, and an Android standby
  measurement from a stock device (owner decision needed for that — no reflash of
  this handset).
- **Decision date and operator signature**: ____-__-__ ______________ (owner)

## W-8 — Xiaomi features: MIUI services, FM radio, IR blaster (§E:90): N/A / out of scope

- **Item and CHECKLIST tile**: section E line 90 — "out of scope".
- **Why parity cannot be reached (evidence)**:
  1. **MIUI services** (cloud sync, MI account, MIUI apps) are part of MIUI. This
     device runs CheipOS, so they do not exist — N/A, nothing to port.
  2. **FM radio** and **IR blaster**: no file in this repo establishes either as
     present. The owner-confirmed hardware list names NFC, fingerprint, face and the
     two LED flashes only (`CHECKLIST.md:13`), and the Android `features.txt` that
     would answer it was never captured (§"Baseline status"). So these are
     *unknown hardware, out of scope* — not "present but waived".
  3. Nothing in the parity run tests them: the checker has no FM/IR id at all
     (`research/parity/run1/results.tsv`, 60 ids, none matching).
- **What the user loses compared with Android**: MIUI cloud services (already gone
  with the OS), FM radio if a tuner exists, IR remote if an emitter existed.
- **Alternative offered, if any**: internet radio in place of FM; no IR alternative.
- **Re-open trigger**: an Android `features.txt` capture, or a vendor-DTS node that
  proves FM/IR hardware. The owner can also settle it by answering one question:
  does this unit have an FM tuner or an IR emitter? Until then, out of scope.
- **Decision date and operator signature**: ____-__-__ ______________ (owner)

---

## How this maps onto G3

`WORKFLOW.md:101-105` asks for two things at the line gate:

1. "N/A items listed with evidence" — done here for tile 6 (W-1) and for the
   out-of-scope Xiaomi items (W-8).
2. "Items that cannot reach 1:1 ... listed explicitly with a signed waiver" — the
   listing is done (W-2 … W-7); the **signatures are not**, so **G3 is still open**.
   An unsigned waiver is a recorded decision, not an approval.

The orchestrator needs one owner pass over the eight signature lines (type the
name), and then `STATUS.md` can carry the waiver ids next to the affected tiles.
