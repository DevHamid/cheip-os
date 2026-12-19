# Where the Mi 6X stands

A plain-language progress page for whoever owns the phone. Updated 2026-12-19.
Nothing here is a promise; it is what has actually been seen or built.

## What works today

- **The screen and the touch screen.** The display shows text and the touch
  panel responds, including an on-screen keyboard.
- **The USB cable connection.** The phone appears to a computer over USB and
  can be reached from it. After the most recent test flash the phone answered
  ping but would not accept a remote login, so this needs one more check.
- **Storage and the phone's identity.** The system starts from its own
  partition, and the model, chip, memory and storage are all recognised.
- **Wi-Fi.** The radio comes up, sees networks on both the 2.4 and 5 GHz bands,
  and the helper that manages connections has been fixed in the newest build.
  Joining a network and downloading something has not been re-tested yet.
- **The modem at the control level.** It powers up, loads its firmware, and
  answers queries: the phone's own IMEI and the SIM can be read. It registers
  on the mobile network (seen: Telkomsel, LTE, 70% signal).
- **Sound.** The speaker plays a test tone once its mixer setting is enabled
  (heard on the phone). The microphone is still unchecked.
- **The graphics chip, up to "ready".** Its firmware now loads at boot (it was
  being asked for before the filesystem with the files existed - fixed), the
  graphics device appears and no error is logged. No 3D program has been run
  through it yet, so "draws properly" is still unproven.
- **CPU speed control.** The processor now changes speed on demand, from
  300 MHz up to 1.82 GHz on the small cores and 2.34 GHz on the big ones. This
  was the root of the heat problem.

## What is built but not tested

- **Bluetooth.** The chip was always detected; the program that uses it was
  missing and has now been added. Pairing a headset is still to be tried.
- **Sleep and power saving.** The old workaround that disabled sleep has been
  removed and the phone boots without it. Whether it sleeps, wakes and saves
  power has not been measured.
- **Heat throttling.** The phone now has a way to slow the processor when it
  reaches 70 C, but nobody has watched it happen yet.
- **Battery gauge.** The driver is built and switched on, but its readings have
  never been looked at.
- **Firmware files.** A few small files are still missing; the list is being
  worked through.

## What needs a real driver

- **Mobile internet.** The modem runs and registers, but the moment a data
  connection is switched on, the modem's own firmware stops itself. The
  internet-carrying driver is an experimental one we ported; a deep comparison
  with the vendor's driver showed the piece that prepares the shared data
  channels is incomplete. Next step: log the chip's channel registers during
  the attempt (a diagnostic build). The phone also has no Android-style logging
  service for the modem, because that driver does not exist in Linux at all.
- **Camera.** The camera engine and its control bus run, but there is no
  software for the two camera sensors in this phone. That is per-sensor work.

## What is blocked or may never match Android

- **Calls and SMS.** They need a fully registered modem and working audio.
  **VoLTE** depends on the carrier and vendor software and will probably never
  match Android exactly.
- **Face unlock.** It needs the front camera first, and even then a Linux face
  login is a different (weaker) security class than Android's.
- **Fingerprint.** The reader exists, but its maker's software is proprietary.
  It only becomes possible if the sensor speaks a protocol open software can use.
- **Measuring standby power.** It needs sleep, a working battery gauge and a
  charger reading; none of those is ready together yet.
- **Not looked at yet:** the volume buttons, vibration, the motion and light
  sensors, the flash LEDs, the clock, charging details and the fingerprint
  reader. These are unknown, not broken.

## Count

**7 of 26 areas working.** Seven work, seven are built but untested, two need a
real driver, three are blocked, seven are still unchecked, and none is ruled
impossible.
