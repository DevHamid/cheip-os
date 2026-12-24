# What's new — Cheip OS on the Xiaomi Mi 6X

Plain language, newest first. The technical record with run numbers and
measurements is in [PROGRESS.md](PROGRESS.md); this file is for whoever owns
the phone.

---



## 24 December 2026 (evening) — the tilt sensor is finally reachable; the program on the phone still has to be replaced

- **The phone's tilt sensor can now be read by the normal user account.** Until today it was locked to the system account only, so the interface program — which does not run as the system account, on purpose — was refused. That lock is gone, and I checked it on the phone itself, not on paper: the normal account can open the sensor and switch its measuring on.
- **There was a second fault behind the first, and it would have hidden the fix.** The sensor sends its three numbers as larger values than the program was written to accept, so even with the lock gone the program would have thrown every reading away without saying a word. Both faults are fixed in the source.
- **The program now complains instead of pretending.** If it cannot get a reading, it writes one line saying so, and one more when readings come back. The silence is what made this take a whole evening to find.
- **What I measured, as the normal account, three times in a row:** three real readings of about **9.6 metres per second squared** — the strength of gravity — with the phone lying flat on the desk. That is the same number the sensor measurements gave earlier, so the values are right, not just present.
- **Not proven yet, and I am not going to call it done:** the program that is running on the phone is the old one, so it cannot use the fix until it is replaced (that is a separate, quick step, and the old program is kept beside it so going back is one command). Auto-rotate is also switched **off** in this phone's settings, and a real rotation needs someone to physically tilt the phone — neither is something I can do from here.
- **The light sensor is a different job** and is untouched by this: the phone's sensor chip does report brightness, but the driver never declares it, so the system has no brightness reading to show.

## 24 December 2026 (evening) — the fast drawing engine is on the phone; the broken letters are a separate problem

- **The smoother drawing engine is running on the phone, and the system was not reinstalled to get it.** The new interface program was copied in over the old one and the phone restarted; the old program is kept beside it, so going back is one command.
- **It really is the new engine, not a setting that claims to be.** The phone's own log says it picked the Skia renderer and the graphics chip, and the frame counter on the screen now reads **37 to 51 frames a second** — it was well under 30 before.
- **Your finger no longer waits behind the drawing.** The phone's log used to complain 27 times in a session that input was arriving late, up to 154 milliseconds late. With the new engine there are 5 such lines and the worst is 114 ms: better, not gone, and I am not claiming zero.
- **The broken letters are not the old engine's fault, which is what we hoped to learn.** Your three screenshots settle it: Notes, Calculator and the About phone list still show letters broken into the wrong strokes, while the blue button, the clock and the layout on those same screens are correct. So this is not the drawing engine we replaced — the same fault is present on the engine Android itself uses.
- **Where it goes next:** the letters are being chased as a text-drawing fault in the graphics driver and library underneath, not in the interface program. It is now the top graphics item on the board, and the next tests change one driver setting at a time so each result actually means something.
- **The honest limit of this entry:** I could not look at the phone again while writing it — its USB link was not present on the PC this evening. The frame numbers above come from the earlier session and the letters from your screenshots.

## 24 December 2026 (evening) — GPS: the receiver is real, it lives inside the modem, and it is not reachable yet

- **The phone does have a satellite receiver; nothing was missing in hardware.** It is not a separate chip we can switch on from the kernel — it runs inside the modem's own firmware, and the system talks to it over the same internal channel the modem uses for everything else.
- **There is no GPS device file and there never will be.** The kernel's GPS support is compiled in, but it only has drivers for add-on serial and USB receivers. For this phone's built-in receiver there is no such driver, so looking for the device file is a dead end.
- **The good news: the receiver answers questions right now.** Asked politely over that channel, it reports it is in standalone mode, what its engine lock is, and which NMEA sentences it is set to emit. The tools to read it are already installed on the phone.
- **The bad news: it dies with the modem.** Because the receiver runs inside the modem's firmware, the modem crash that keeps coming back takes GPS with it, and only a restart brings it back. Fixing the modem's stability is a prerequisite for GPS, not a separate task.
- **One honest gap:** we have not yet made it produce a position. Starting the receiver is a state change on a modem that is currently misbehaving — it reports it is "shutting down" even though the phone's own bookkeeping says it is up — so that step was deliberately left for a run where the modem is known healthy.
- **The system settings app will not show GPS either way yet.** The connection manager does not recognise this modem at all (the same missing piece that blocks mobile data), so its location panel cannot offer a GPS source until that is solved.
- **Nothing on the phone was changed to produce these findings**, and the feature list still lists GPS as missing — which is correct until a position is actually seen.

## 24 December 2026 (evening) — the phone can buzz on command, and both camera flashes are one line away

- **Vibration already worked; now it is proven.** Nothing needed fixing: the motor's driver ships inside the image and the phone lists it as a haptics device. This session made it buzz for exactly one second on command and read the kernel's own log, which shows the motor switched on, the driver handling the motor's status signal about fifty times, and the motor switched off one second later.
- **The only thing left is your hand.** The checklist item asks whether it feels right; that part cannot be answered from a shell, so it stays open until you hold the phone.
- **The two camera flashes are the same chip, and the phone was simply told to ignore it.** The description the kernel boots from marks the flash controller "off", so there is no torch at all — this was never a missing driver. The driver and its setting are already in the image; only the device description was missing.
- **Both LEDs are now described properly in that description.** The rear flash is the twin lamp driven by two channels together, the front flash is the third channel on its own. Brightness limits are copied from the phone maker's own settings, not guessed.
- **Not built or booted yet.** The change is a one-file patch waiting for the next build. The first thing to look at afterwards is whether the flash chip reports the type the driver knows; if it reports another one, the driver needs one more entry, not a different description.
- **What will still be missing afterwards:** apps asking for the torch through the camera API. That needs one more kernel option (and flash support in the camera drivers) which we have deliberately not enabled, so for now the LEDs are driven directly by the system.

---

## 24 December 2026 — the first full scorecard for the phone

- **The phone has now been measured against a written checklist, all at once, instead of one feature at a time.** The checklist has 20 tiles — the same ones the "Manual Test" app on Android walks you through — plus a handful of system-level items. The run took about a minute and left a recorded result for every line.
- **39 of the 52 automated checks pass**, up from 27 when the same script was run unmodified (the first run measured the script as much as the phone). Everything below is measured, not estimated.
- **Working:** the phone identifies itself correctly, the screen is driven at its real resolution with working brightness, touch responds, the buttons exist, vibration exists, the battery gauge reads sensibly, the charger is detected, the speaker and microphone hardware are both present, Bluetooth's controller is up, Wi-Fi sees networks, the graphics chip runs on real drivers, the processor scales its frequency, deeper sleep states are used, twelve temperature sensors report, and the motion sensors measure gravity, rotation and the Earth's magnetic field within the ranges a phone should.
- **Not working, and this is the honest list:** the whole cellular side (the modem firmware runs but the system sees no modem and no data connection), the camera (the camera hardware block is up but no image sensor is recognised), **both flash lights** (the phone's flash channels are not exposed to the system at all, so nothing can switch them), the fingerprint reader, face unlock, and the light sensor.
- **The light sensor has a concrete cause now.** The sensor processor knows about the light-and-proximity chip, but the file that tells it how to register the light channel is missing from the installed firmware set. That is a packaging gap, not a hardware one.
- **One thing cannot be claimed: "same as Android".** The reference for that would be a recording taken on the phone while it still ran Android. It does not run Android any more, and taking that recording would mean wiping the phone back to Android first. So every result here is measured against the checklist's own physical targets, not against Android's numbers, and nothing is marked as Android-equivalent.
- **Nothing on the phone was changed to produce this.** The checker is read-only; the only writes were switching sensor channels on and off to read them, and those were put back.

---

## 24 December 2026 — the phone's motion sensors work; the light sensor still does not

- **Tilting and turning are measured properly.** The accelerometer read 9.64 m/s² of gravity at rest against the 9.81 m/s² expected — within 2 %, the usual difference for a phone lying on a surface. The gyroscope sat at 0.009 rad/s, far under the 0.2 rad/s that counts as still. The compass read 0.45 gauss, comfortably inside the 0.25–0.65 gauss of the Earth's field in a room.
- **The sensors themselves are three chips behind the phone's audio/modem processor**: a Bosch BMI120 for movement, an AKM AK09918 for the compass, and a LiteOn LTR578 that does both light and proximity. All four sensor channels are readable, but only by the system account, not by the desktop shell.
- **So auto-rotate still cannot work, and this time the reason is permissions, not hardware.** The sensor device files are readable only by the system, while the desktop shell runs as an ordinary user. Nothing in the system grants it access, and nothing logs the refusal, so the failure is completely silent.
- **The light sensor is the one piece that is genuinely missing — but the reading is already arriving.** The phone has one, the processor that drives the sensors knows about it, and its brightness value comes down the wire every time the proximity sensor reports: about 144 in the test, which is ordinary room light. What is missing is the label: the kernel never declares a brightness channel for it, so nothing in the system can read it, and the small helper that would translate it into a standard reading is not installed either. Adaptive brightness therefore still follows the clock: bright by day, dim at night.
- **Proximity is half-proven.** Its channel streams and reports "nothing detected", but whether it flips when you put a hand over the top of the phone has not been tested — that needs a person and a hand, not a remote read. It also delivers about 12 readings a second, not the rate the settings file claims, and changing that setting changes nothing: the kernel always asks the sensor for its own top rate and reports what comes back.
- **Nothing was changed on the phone to find this out** beyond switching the sensor channels on and off to take a reading. They are off again and the stream setting is back to zero, which is the kernel's normal resting value — it re-reads the sensor's own rate the next time a reading is asked for.
- **What would move this forward:** a rule that lets the desktop shell read the sensor devices (fixes auto-rotate), and installing that small sensor helper plus exposing the light channel (fixes adaptive brightness). Both are changes to the system image, not to the kernel.
- **Correction to the scorecard entry above, measured after it was written:** the missing sensor-registry file is a real gap, but it is not what hides the brightness reading. The reading is already coming through with the proximity sensor and the kernel just never labels it as brightness — so the fix is a small kernel change plus the sensor helper, not only a firmware file.

---

## 24 December 2026 — the Mi 6X port has been sent to Cheip OS itself

- **The port is no longer only in our copy of the project.** To become an official device, the work has to be offered to the main Cheip OS repository, not only kept in ours. That has now happened.
- **An issue asking for the phone was opened** on the official repo (#406), labelled for a port in progress by the project owner — our account is not allowed to set the labels itself.
- **A pull request with only this phone's folder was opened** (#407), built on top of the latest official code rather than on our copy, so it contains nothing but the Mi 6X folder — not our other experiments.
- **Two small things were tidied for the project's rules.** The install steps were rewritten in the shape the official installer expects (both the fastboot way and the recovery-zip way), and the camera patch now states in its header what was tested and what was not.
- **The project's own checker says the folder is complete** — the same check the pull request bot runs.
- **Waiting on the owner now.** Because this is the first pull request from our account to the official repo, the automated checks need a maintainer to press approve before they run. After the merge the phone becomes a *testing* device: built with every release. It becomes *ready* — in the installer and stable — only once it actually boots the full system.
- **Nothing of ours changes in the meantime.** Our own copy keeps every custom thing: the release automation, the Waydroid tools, the diagnostic scripts and these notes.

---

## 23 December 2026 (late evening) — the camera work that was sitting unsaved on the build machine is now a real pull request

- **Camera support existed but had never been sent anywhere.** A previous session had written the camera changes — three kernel patches and a config change — and committed them on the build machine, but never pushed them to GitHub. If that machine had been wiped, the work would have been gone. It is now **PR #19** on the cheip-os repo.
- **It had gone stale, and would have undone newer fixes.** The branch it sat on was 15 commits behind the main line, and merging it as-is would have silently reverted the Wi-Fi fixes and the installer fix that stopped your ROM flashing from failing. I rebased it onto the current main line, so the only thing it now changes is camera files.
- **A real bug was found while doing that.** The camera config file switched one setting on twice, in two different ways — once as a loadable module, once built in. When a setting appears twice with different values, which one wins depends on the order things get merged, which is exactly the kind of thing that makes a build work one day and break the next. The stale line is removed, with a note left in place so nobody adds it back.
- **The patches were re-checked from scratch.** Starting from a clean checkout of the exact kernel version we use, all six camera-related patches apply in order without conflict. The build was also green in CI earlier (run 51100950609, 45 minutes 36 seconds for the wayne image), and the two automated checks on the new pull request pass.
- **What is still not proven, plainly: no photograph has been taken.** A successful build is not a working camera. Nothing has confirmed that the sensor is detected when the phone boots, because the battery went flat before that test could run. The exact commands to prove it are written in the pull request so they can be run the moment the phone has power again.

---

## 23 December 2026 (evening) — Android's system images are on the phone again, no download needed

- **Android is set up again.** The container no longer says "not initialized": `waydroid init` completed and wrote its config pointing at the images already on the phone. It did **not** download anything — it found the system and vendor images on the phone and used them.
- **How the download problem was beaten.** The earlier attempts stalled because the phone has no direct internet: everything went through your PC as a relay, and SourceForge throttled that relay. This time the two images were downloaded **on your PC** (912,267,974 and 147,676,229 bytes, both verified as intact zip archives), then copied to the phone over the USB cable, where they are unpacked onto the big 48 GB partition — not the small system one. The system image is 1.99 GB and the vendor image 422 MB.
- **The images are registered so Android uses them directly.** They sit on the data partition and are exposed at the standard place Waydroid looks for pre-installed images, so this survives without any network at all.
- **Charging is the open problem, and it is real.** The phone said "Charging" while the battery went 21% → 8% during the copy, and by the end it had fallen to **7% and stopped even claiming to charge — it reported Discharging**. It draws about 185 mA while the USB connection supplies only 100 mA, so it loses power even while idle with the screen off. That is why I stopped here rather than booting Android, which is the most power-hungry step of all.
- **What this means for you:** the phone needs a real charger (wall socket, not the PC's USB port) before Android's first boot. Nothing is lost and nothing needs re-downloading — the images are already on the phone and will still be there after it charges.

## 23 December 2026 — the installer was wrong about your storage, not the image

- **The update refused to install, and it was the installer's fault.** Flashing 0.6.42 from recovery stopped with "the image (1990 MB) does not fit in system (1968 MB)". Your system partition is actually **6.06 GB**, and the image is 1.99 GB — it fits with room to spare. The installer added the partition up in a way that wraps around on the recovery's small shell, so a 6 GB partition came out as 1.9 GB. Nothing had been written when it stopped; your data was untouched.
- **Fixed properly, not worked around.** The size is now compared in the recovery's native units (512-byte sectors), where nothing overflows, and the installer prints the real size — it read **6064 MB** on your phone. A regression test now installs into a fake 6 GB partition and fails if the number ever wraps again.
- **Your phone is flashed and running.** Boot and system were written, boot was read back and matched its checksum, and the root filesystem's partition table was verified after writing. The phone booted straight into the new image (kernel `7.2.15-sdm660`).
- **Your data was not touched.** The installer only writes boot and system. The old boot partition was saved on the phone at `/sdcard/wayne-backup/boot-p58-20261222-234815.img` before anything was written.
- **After a fresh install, Android needs setting up again.** The Android container reports "not initialized" — its image lives on system, which this update replaces, so `waydroid init` has to run once. Your files on userdata are still there.
- **The app you installed on 22 December went with the update, and that is not a bug in it.** It had been written into a part of Android's storage that lives on the system side of the phone, and a system update rewrites exactly that. The big 48 GB data partition was never touched, but it holds no apps of its own. Nothing is lost from your files, and the phone is not bricked — the app just has to be installed once more after Android is set up again.
- **Getting Android back is quick because nothing has to be downloaded.** The Android system images are already sitting on your PC from the last time; they need to be copied over and registered once, and then Android and its apps work again. That step writes to the phone, so it waits for your go-ahead rather than happening in the background.

## 22 December 2026 — the Wi-Fi stops pretending to be in China

- **Your Wi-Fi was stuck on China's radio rules.** The small calibration file the Wi-Fi chip loads on every boot carries a "which country is this phone" number, and the one matching this phone said China — so the phone used Chinese channel and power limits wherever you are, and setting the country by hand could not override it. I rewrote that single number in the file to the neutral "world" setting that a phone without a fixed country should use.
- **Proven on the phone, not assumed.** The Wi-Fi chip reports its hardware identity as `0x140 / 0x4002 / board 0xff` — exactly what this chipset should report — the calibration file loads at boot, and after the change the country readout is no longer China: it is the neutral world set, and setting a country by hand now sticks.
- **One thing to know: this cannot be changed by reloading the driver on this phone.** Asking the system to unload the Wi-Fi driver hangs inside the kernel and stays stuck until the phone restarts, so the file is a boot-time thing. The phone was restarted once for this; nothing else on it was touched, and Wi-Fi still connects to your network afterwards.
- **The calibration file now ships in the image.** The image build rewrites the pinned stock calibration file itself and fails if the bytes ever differ, and the device package installs it — so a fresh flash keeps the world setting, no manual file push needed. **Proven:** CI run `51137823362` built image `0.6.42` with the file at `/usr/share/wayne/ath10k/board-2.bin` (sha256 `f19dc430…`), and the radio test itself was already done live on the phone (§8 of WIFI.md).
- **If anything ever looks wrong:** the original file is saved on the phone at `/root/board-2.bin.stock` and the new one at `/root/board-2.bin.patched`.

## 22 December 2026 (late night) — Android runs at full speed on the graphics chip

- **Android was drawing every picture with the processor.** The Android container had been left on its built-in software graphics setting, so every frame of every app was painted on the CPU. That is what made Android feel like it was running through treacle, and part of why the phone warmed up while Android was on screen.
- **Android now uses the phone's graphics chip.** Measured on the phone, the same way before and after: the home screen went from **8 pictures a second with three quarters of them late** to **60 a second with about 3 in 100 late**, and the time to draw one picture dropped from 125 to 13 milliseconds.
- **The setting is stored in the two places the phone actually reads**, so stopping and starting Android no longer throws it away, and a freshly installed image gets the same result.
- **The processor is left alone:** with Android showing, the phone sits at about 96% idle. Nothing was rebooted or re-flashed to prove this, and Android's storage was not touched.

## 22 December 2026 (night) — Android apps start again after a reboot, and get the 48 GB storage

- **Why Android stopped booting after the phone restarted.** The phone's bootloader had added `androidboot.mode=charger` to the boot line, and the Android container reads the same boot line as the phone. Android's startup script saw "charger mode" and only starts the battery-charging screen — it never starts the rest of Android. Nothing was broken in the images or the container: the phone simply had to be started differently. The container now gets its own copy of the boot line with "charger" changed to "normal", so Android always boots normally.
- **The 48 GB storage really stays now.** Android's storage had silently slipped back to the tiny 5.6 GB system area: every time Android is stopped, the Waydroid program unmounts whatever is mounted on its `/data` folder. The 48 GB user-data area is now mounted at a different place that Waydroid does not unmount, and the script that sets up Android at boot writes this into both places Waydroid reads from.
- **Proven on the phone:** Android starts to the home screen in about 50 seconds, the Settings app opens, `/data` reports 48 GB with only 1% used, and a screenshot of the home screen is a normal Android 13 launcher. The Android screen is drawn by the graphics chip.
- **Also in this fix:** the boot script for Android on the Mi 6X (`waydroid-wayne.sh`) now carries all of this, so a fresh image gets the same result (device package version 9 → 10).
- **Still open:** SystemUI crashed once during startup and restarted; touch, sound, camera and sensors inside Android, and Play Store sign-in, are not tested yet.

## 22 December 2026 — the 70 °C CPU trips now actually slow the phone down

- **Before, the hot-CPU protection only reached half the phone.** The four CPU temperature zones were wired to throttle one CPU cluster, and the power-cluster zone throttled nothing at all — its 70 °C trip did nothing.
- **Now both CPU clusters get throttled when the silicon hits 70 °C.** Verified on the phone: under an 8-core load, the temperature crossed 70 °C and the big cluster's allowed top speed stepped down (2.34 GHz → 2.27 → 2.19 GHz) and back up as it cooled. The GPU still throttles on its own, independently.
- **One thing is still open:** the full ten-minute all-core heat soak could not be run because the phone is at 3% battery on a low-power USB port and won't hold charge under load (the one attempt ended in a power loss, not a crash). The throttling is proven; the "stays under 75 °C for ten minutes" duration needs a charged phone.

## 22 December 2026 — the screen is drawn by the graphics chip now

- **The interface finally runs on the GPU.** Your phone was drawing every pixel with the processor, which is why touching and scrolling felt like dragging through mud. Measured, not guessed: with the old drawing path the phone's own log complained **22 times** that it was starving your finger input; with the new one, **zero**.
- **"6 GB of RAM" was a fib.** It was 3.5 GB of memory with 3 GB of swap added on top and shown as one number. It now says which is which. I also removed a 1 GB swap file that had been parked on the phone's storage — that one is known to make this phone stall.
- **Three things that silently never worked:**
  - the speaker setting was never applied when the phone started — only if someone ran it by hand;
  - Android's graphics settings were never re-applied at start-up either, so they only existed because I had typed them in once;
  - auto-rotate never got a single reading from the motion sensor, because this sensor answers a different way than the code expected. It reads it properly now.
- **A dialogs bug that would have hidden Android's own questions** (permission prompts, menus) is fixed too — borrowed from another porter, with credit kept.
- **Nothing on your phone was wiped for any of this.** The old screen program is saved at `/usr/bin/cheip-shell.bak-software` if we ever need it back.
- **Next:** the build with all of these is compiling now. When it's green, the next step is flashing it and putting Android through its paces on it.

## 21 December 2026 — the phone boots its system again; one button hold left

The phone was stuck because the last boot experiment left an image that could
not start the system. What happened today:

- **Tested before writing.** A saved good image was started in RAM first -
  nothing on the phone was touched - and the system came up fully.
- **Then copied it back** to the boot slot and checked it byte for byte.
- **Cold start now reaches the USB network but not the login prompt**, so the
  phone still needs a Volume-Down hold at power-on to finish. Your apps and
  data were never touched - the userdata area is not written, ever.

While investigating I also found that the PC's serial console belonged to
*your other Mi 6X* (the ImmortalWrt one) all along - that's why the console
looked silent. Rules for which phone is which are now written down (AGENTS.md)
and enforced by a wrapper script, so a write can no longer land on the wrong
device.

## 20 December 2026 (evening) — sound plays, the battery can be read, and an honest map of what's left

Checked live on the phone this evening:

- **Sound now plays.** A test tone came out of the speaker cleanly. I also
  proved it wasn't a coincidence: with the speaker route switched off the same
  tone is rejected, and with it on it plays. Recording from the microphone is
  still open - the tool for it isn't even installed yet.
- **The battery is readable now.** The phone reports its charge current and
  voltage, so we can finally measure how much power it uses. While sitting
  idle with the screen on it draws roughly 50-130 mW on battery. A proper
  deep-sleep measurement still needs the screen off.
- **The camera's receiving hardware is all there** - every stage from the
  sensor connector to the video device is detected - but there is still no
  driver for the two camera sensors themselves in the mainline kernel. That,
  not the device tree, is what stands between us and one captured photo.
- **The modem needs a restart before we test mobile data.** It reports as
  running, but it doesn't answer its control channel, so a data test from
  here would only confuse things.
- **About the bootloop:** the system's own log from the previous boot ends
  without any kernel error - no crash message, no out-of-memory, no stuck
  driver. That points at something in userspace or a power-off, and there is
  nothing saved in the crash storage to read afterwards. The phone booted
  normally the next time.

A fresh image built from the current project state is downloaded and ready
for the next install.

## 20 December 2026 — Adreno 512 rendered a real frame; boot path needs attention

On the running Cheip OS kernel, the GPU rendered a small test image and the
pixels read back correctly from Mesa's `FD512` renderer. This proves more than
"the driver is present": the Adreno 512 actually executed graphics work.

The graphics firmware list was rebuilt into the initramfs and the phone was
rebooted once. It came back to ImmortalWrt on an older 4.19 kernel instead of
the tested Cheip OS kernel, so that regenerated image still needs a safe
boot-path check before calling the change verified across reboot. No personal
data partition was touched, and no second reboot or flash was attempted.

## 20 December 2026 - Android apps can download a Play-services image (Play itself still needs work)

The "Android apps" download in Settings used to pull the plain AOSP image
from Waydroid's own server - no Google services at all. Today the pipeline
that builds our OWN version of that image ran for the first time and
published a real release (`waydroid-sandbox-1`, about 930 MB). The Settings
button now downloads from that release instead, still checking the checksum
before installing.

What that image does carry: the official Google-signed Play Store, Play
services and Google Services Framework apps, plus GrapheneOS's
`gmscompat.config` module, placed as ordinary unprivileged apps - no
privileged-permission allowlist anywhere in it.

What it does NOT carry, and why the Play Store will not work yet: the
compatibility layer itself. GrapheneOS's `app.grapheneos.gmscompat`, its
`GmsCompatLib`, the AppCompat/GmsCompat config packages and the ~37
framework patches (frameworks/base, libcore, bionic) that give Play services
a private shim instead of system privileges. Those are platform code, not
files you can drop into a stock image, so a working sandboxed Play needs a
source-built Android 13 image. Every Play package declares
`staticDeps: app.grapheneos.gmscompat >= 1000` and Play services imports
`com.android.internal.gmscompat.IGmsCompatLib`; without it, Play services
cannot start.

And nothing has been booted on the phone yet - the image is packaged and
downloadable, not proven.

## 20 December 2026 - the graphics engine we wanted finally compiles

For months the phone's interface has been drawn with femtovg, a small
renderer, while Skia — the engine Android itself uses for drawing, and the
one most likely to reach a smooth 60 frames per second on this hardware —
could not be built for the phone at all. Its build pulls in the wrong
compiler headers from the build machine instead of the phone's own, and it
failed every time with a confusing error about a missing type.

That is fixed. Today the build finally produced a working Skia version of
the interface program. It is sitting on the phone, checksum-verified, and
will be switched in for a side-by-side test as soon as the current
long-running text test with the old renderer finishes. If the screen looks
smoother and the text stops dropping letters, we keep it; if not, we go back
in one command.

Same day, two more honesty notes: the earlier fix to the old renderer's
text-dropping did **not** cure it (letters still vanish), and the modem
crashed on its own during testing and needs a reboot to come back.
## 20 December 2026 (later) — the fix was in the wrong place

The Skia build failed twice with the same error, and the second failure was not a
new problem: the fix from earlier today never reached the branch the build machine
reads, so it built the old code again. That is now confirmed from both sides — the
GitHub branch still points at the commit before the fix, and the failed run's log
shows none of the flags the fix adds.

The fix itself is unchanged, and it is now harder to lose quietly: the build
stops immediately, with a clear message, if the phone's C++ headers are missing
from the cross-build environment or if the compiler it is about to use is the
build machine's own. It also prints which headers it chose, so the next log says
it outright instead of leaving it to be guessed. Reproducing the old mix still
fails on the same line; the new one compiles.

Nothing changes for the phone yet: the Skia binary has to come out of a real
build before it can be compared with FemtoVG.

## 20 December 2026 — the second drawing engine, unblocked at the build

The shell can paint the screen two ways. Today's build uses FemtoVG; a second,
faster engine called **Skia** is already in the code and was never actually
compiled into the phone's binary, so it could not be compared. Turning it on
made the build fail.

The cause was not Skia and not the phone: the build machine has one set of C++
system headers (version 13, made for the *build* machine) and the cross-build
environment has another (version 15, made for the *phone*). Skia's build helper
asked the machine for its own version, then pointed the compiler at those
build-machine headers while the rest of the compilation came from the phone
headers. Two different versions of the same standard library in one file — it
stopped on the first thing that had changed between them.

Now the compiler is given exactly one set of headers: the phone's, taken from
the build environment. Verified here by reproducing the old mix, which fails on
the same line, and the new one, which compiles. **Not yet proven in CI**: the
next full image build is what will say whether the Skia binary comes out, and
only then can it be A/B compared with FemtoVG on the phone.

## 17 December 2026 (late) — a download link that stays still

Until now the only downloadable images were the rolling ones: every build
replaced them, so the link always pointed at whatever was newest and never at
"the build where the sound started working". Now a build that proves something
gets its own page, its own notes and its own boot image attached, and the link
never changes afterwards. The rolling links are still there for whoever wants
the newest image. First one: **m1**, the build with sound and the verified
display.

## 17 December 2026 (night) — the phone makes sound

**You heard it. That's the headline.** The phone can now play audio out of its
speaker, and the fix is built into the image so it survives every reflash.

Why it was silent: not broken hardware. The sound system on this chip needs to
be told which internal wire to use for the speaker, and nothing was telling it
— the ready-made profiles that ship with Linux only cover *other* Xiaomi phones
(the Mi A2, Redmi Note 7 and so on). Ours identifies itself as "X6X", which none
of them match, so the routing never happened and playback refused to start. I
found the right wire (`PRI_MI2S_RX`), switched it on, and sound came out. Now a
small service does that automatically at every boot.

**The screen is also fully proven now.** Linux reports the panel's real
specification — 1080x2160 at 60 Hz — and I set that mode explicitly; the display
kept working with the login prompt afterwards. So it is not just "a picture
appears": the graphics hardware is driving your actual screen at its proper
resolution and refresh rate.

**Faster builds, and honest error messages.** Two things were wasting time:

- Every build recompiled the whole kernel from scratch, because nothing was
  being remembered between runs. I turned on the compiler cache that the other
  build lane already used. The kernel still rebuilds fully (that safety rail
  stays — it once caught an image quietly shipping with an old setting), but now
  only the files that actually changed are recompiled.
- When a build failed, the useful error was cut off before anyone could read it,
  so failures were guesswork. I added a small tool that prints just the error,
  the file and the line that broke. First use found the real cause in one line.

**Mobile data — real progress but not done.** I found a working driver for the
missing piece (IPA), written for exactly this chip generation and this kernel
version, and someone has already proven it works on an SDM660 Xiaomi with
internet access. I have ported it into our tree and I am iterating on getting it
to compile — two bugs down, next one building now. This is on a side branch; the
main image is untouched until it builds clean.

---

## 17 December 2026 (evening) — a new flashable image with five more fixes

The recovery zip in the downloads area is rebuilt and now contains everything
found during today's live debugging. Flash it the same way as before
(`adb sideload cheip-os-xiaomi-wayne-0.6.42.zip` from TWRP). I verified each
fix is actually inside the built image, not just in the source.

What is in this build that was not before:

- **The screen shows a login prompt.** Last build left it black because the
  program that draws text was missing. Fixed and confirmed present in the image.
- **Wi-Fi can connect now.** The radio always worked — it can see your
  networks (`Dev Hamid` at full strength, plus 5 GHz). What was broken was the
  helper that manages the connection: it was running in a mode that ignores the
  Wi-Fi chip. Fixed, so Wi-Fi can actually join a network.
- **Wi-Fi knows which channels are legal.** A small database of country rules
  was missing; added it, so the radio respects local channel/power limits
  instead of guessing.
- **Bluetooth works.** The Bluetooth program itself was missing from the build
  (the chip was detected but nothing could use it). Added.
- **The phone now throttles when it gets hot.** This is new: the phone can slow
  its CPU down. It had temperature sensors and warning points at 70 °C, but
  nothing was wired to actually act on them. I connected them, so at 70 °C the
  little cores will now reduce their speed instead of just getting hotter. This
  only became possible once CPU speed control worked, which it now does.
- **The modem service starts itself** instead of relying on a startup system
  the phone does not use.

Still not working, and why:

- **Mobile data (internet over the phone network).** The modem powers up and I
  can read its IMEI, so the modem itself is fine. The piece that carries
  internet traffic (called IPA) has no driver for this chip in the mainline
  kernel at all — not a config problem, a missing driver. This is the one big
  piece left.
- **Camera pictures.** The camera engine runs, but there is no driver for your
  specific camera sensors in the mainline kernel yet.
- **Sound out of the speaker.** The sound card and all its controls are there;
  I could not finish a speaker test before your PC went offline.

---

## 17 December 2026 — it boots, and almost everything works

**The phone now actually starts up and runs — not a black screen, a real
system.** I flashed it and debugged it live over the cable from my machine. Here
is the plain-language state.

**Fixed today — the black screen.** Your phone was not broken. It started up,
the screen hardware was on (the panel was powered, the backlight was on), but
the thing that prints the login text was crashing on startup, so nothing was
ever shown — just black. The reason was silly and real: the system expected one
program to show the text (`agetty`) and that program was not installed; the
phone only had a different one built in. I pointed it at the one it has. The
screen immediately came alive with a login prompt. That fix is now baked into
the build.

**What works now, tested on your phone:**

- **CPU speed control (the big one).** The processor can finally change its own
  speed — from 300 MHz up to 1.82 GHz on the small cores and 2.34 GHz on the big
  ones — and it does, on demand, with the standard `schedutil` governor. I
  watched it move between speeds live. **This was the "ghost" I could not
  prove before.** It is now proven on your hardware. This is the root of the
  heat problem: the phone can slow itself down now.
- **Wi-Fi.** The wireless chip came up, its firmware loaded, and it made a
  `wlan0` interface.
- **Camera engine.** The camera system is running (a `/dev/media0` device with
  19 parts, and 8 video devices). A photo still needs a driver for your specific
  sensor, but the engine underneath is alive.
- **Sound.** The sound card "Xiaomi Mi 6X" is detected.
- **Screen and GPU.** The display controller and GPU both bound; the screen
  draws. One small GPU firmware file is missing (not fatal).
- **Modem — the important surprise.** The modem really powers up: it loads its
  firmware, starts, and I read the phone's real **IMEI**. So the modem works at
  the control level.
- **Temperature sensors** all read sensible values (43–44 °C warm-ish at idle).
- **Storage / filesystem** mounts correctly — the old "didn't mount" problem is
  gone.

**What does not work yet, honestly:**

- **Mobile data (internet over the phone network).** The modem runs and answers
  queries, but the system that carries the actual data traffic (called IPA) has
  no driver in mainline Linux for this chip generation. So: modem yes, data no.
  This is the one genuinely hard piece, unchanged.
- **Bluetooth.** The Bluetooth chip is there and detected, but the program that
  uses it was missing from the build. I added it; it needs the next build to
  take effect.
- A couple of firmware files (GPU + Wi-Fi region table) are missing — small,
  fixable, not blocking.

**In one line:** the phone boots, the screen works, the CPU can control its own
speed (so heat is now addressable), Wi-Fi/camera/sound/modern GPU are alive, and
the modem runs. What is left is mobile *data*, Bluetooth packaging, and a few
firmware files.

---

## 17 December 2026 — the heat problem has a name now, and a candidate fix

**Why the phone runs warm and there is no thermal throttling: the CPU has no
speed control at all.** This was suspected; today it was measured down to the
exact missing pieces, by reading the kernel tree, not guessing:

- The four little CPU cores (and the four big ones) in the phone's hardware
  description have **no table of speeds to choose from** and **no link to a
  clock** — so nothing can ever change their frequency.
- The kernel's standard speed driver for this chip family has **no entry for
  this chip** at all.
- There is **no driver for the chip's CPU clock** ("OSM") in the kernel.

The community patch that fixes all three exists (an open pull request, unchanged
since we last looked). It adds the clock driver, the speed tables, and the
links. There is a **second small patch** that tells the kernel "the phone's
firmware does not set this clock up, so do it yourself" — which is exactly this
phone's situation, and is the difference between the patch doing nothing and it
actually working.

**What I did about it today:** put both patches on a throwaway build branch (the
real one stays clean) and started a cloud build to answer the one question that
does not need the phone — *does the driver even compile on our kernel version?*
If it compiles, the only thing left is a flash, and this phone could finally get
real CPU speed control, which is the root of the heat and the missing thermal
throttling.

---

## 16 December 2026 — the desktop image exists

**The full graphical build now comes out of the cloud build, complete.**

Until today the automated build could only produce the small text-mode image
(115 MB); the graphical one kept dying while it was still collecting the
packages it needs. That is fixed, and the last build produced the whole desktop
image: **360 MB compressed, about 1.3 GB on the phone, with the desktop shell
compiled in.** It is sitting in the pre-release download area next to the boot
image that belongs to it.

What that does and does not mean:

- It means "can we build the desktop" is answered: **yes, it builds**.
- It does **not** mean the phone has run it. Nothing has been flashed. The
  screen, the touch screen, the cable and the kernel are proven on your phone
  from yesterday; the desktop on top of them is not. That is the next test, and
  it needs you and the cable.

**One correction, in plain words.** The summary at the bottom of this page used
to say the camera was unlikely to ever work. That was wrong, and it is fixed
below: the camera is switched *off* in the phone's hardware description, and
turning it on plus a driver for your particular camera sensor is ordinary work.
Sound is the same kind of thing. Mobile data really is the hard one.

---

## 16 December 2026 — the worker lane proves the kernel, and I fixed the bug that was blocking it
The desktop image built and landed in the release (`49690148922`, all green). When
the board's workers started proving the kernel on console (`ui=none`) CI runs,
they hit a bug: the package-folder permission fix only ever ran for the desktop
build, so the console builds died at the very last step with "Permission denied"
on the device package. Fixed — the permission is now set for every build type
(`b842758`). Run 49711145057 was the proof: console build, skipped-shell, device
package `Permission denied` on the same line the shell used to fail on.

**We found out we had been wrong about the camera — in a good way.**

The notes said the camera would never work, because the software to drive it
"does not exist". It does. It has existed since 2020, it is in the kernel we
already build, and the phone's own hardware description already points at it.
What is missing is two lines that turn it on and a driver for the specific
camera sensor in your phone. That is a week of work, not an impossible one.

We corrected two other claims the same way — by opening the actual files instead
of trusting a summary. One of them had us looking at the wrong settings file
entirely. Being wrong in writing is cheap; being wrong in a decision is
expensive, so the correction is written into the notes with the file and line
where you can check it yourself.

**Where your phone's heat actually comes from, in one sentence:** the chip has
sensors that say "too hot, slow down" at 70 °C, but nothing on the CPU side is
listening — because the CPU cannot change its speed yet. The only things that
react are the graphics chip and a safety circuit inside the phone's firmware.

**And a promise written down instead of forgotten:** some features fight each
other — you cannot have two drivers for the same network chip, or two audio
codecs on one sound card. Where that happens, we pick one, say which, and say
what it costs. That list is in [CONFLICTS.md](CONFLICTS.md), and the honest cost
is: no mobile data, no sound, no camera and a warm phone until those specific
pieces land.

The first real desktop image is one fixed permission away from building — the
arm64 build now compiles the shell and only fails on saving the file it made.
That is a one-line fix and it is already in.

## 15 December 2026 — your data survives an install

**Installing Cheip OS no longer touches your photos, apps or messages.**

The old installer put the whole system into the phone's *data* partition, which
is why going back to Android meant formatting it: Android came back to a
partition it could not read and could only offer to erase. The system now goes
into the `system` partition instead — 5.7 GB of the phone that Android used for
its own system image — and `userdata` is left completely alone.

- **Going back to Android is now two flashes, no wipe**: `fastboot flash boot`
  and `fastboot flash system` from the stock ROM, and your data is still there.
- The boot backup the installer makes now survives the install, because it is
  saved on a partition that is no longer erased.
- The installer checks the image fits in `system` *before* writing anything, and
  reads the partition back afterwards to prove a filesystem actually landed
  there instead of trusting that the copy worked.
- The trade-off, plainly: Android's own system image is replaced, so Android
  will not start until you flash the stock system back. Your data is unaffected
  either way.

## 15 December 2026 — it boots

**The phone starts Linux by itself.**

- The screen comes on and shows the boot log — that means the kernel, the
  display and the cable connection all work on real hardware.
- Touch works. The on-screen keyboard runs on it.
- The computer can see the phone over the USB cable.

**One thing went wrong, and it is fixed.** The system image was packed in a
special compressed format meant for a different flashing tool. The installer
copied it as it was, so the phone booted but could not find its own filesystem
and stopped at a rescue prompt. The image is now packed in the plain format,
and the packer refuses to ship the wrong one again.

**Also fixed:** the automated build had started refusing its own saved work
because each build was signing with a different throwaway key. It now uses one
stable key, and it throws away saved work it cannot trust instead of failing.

**Modem: closer than we thought.** Three of the four things that were missing
are already in place — the device tree entry, the firmware loading, and the
helper services. Comparing with the same phone running OpenWrt (where the modem
works) confirmed the approach and caught a trap: without the `rmtfs` service the
modem dies seconds after it starts. We have it.

**Still not working:** Wi-Fi, Bluetooth, sound, camera, sensors, battery
reporting, SIM/modem, and the desktop itself.

---

## Earlier — what was built before the first boot

- The port exists as a proper device folder: build recipe, kernel patches,
  device tree for this exact phone, installer description, documentation.
- Everything builds in the cloud (GitHub Actions) — no toolchain needed on your
  own computer.
- A recovery-flashable zip is produced automatically: it backs up your boot
  partition first, writes the new one, checks it, and only then touches the
  system partition.
- A full desktop build is blocked by a package problem upstream in Alpine
  (hundreds of packages waiting on a library rebuild). The port builds a
  console image instead, which is what a first boot needs anyway.

---

## What this phone will and will not do

Will, once finished: a real Linux desktop on the phone's own screen, Wi-Fi,
Bluetooth, sound, and — if the modem work succeeds — calls and SMS.

Will not, without someone writing a driver for it: **mobile data.** The chip's
data path is an older generation than Linux has support for, and that driver
does not exist in Linux; it would have to be written and ported. This is the one
honest "no" on the list.

The rest are **work, not walls**: the camera is switched off in the phone's
hardware description and needs a driver for the sensor in your unit; sound needs
a small piece of kernel code written for this chip. Both are weeks, not
impossibilities.

CPU frequency scaling does not exist for this chip in Linux yet, so the phone
runs at fixed clocks and will feel warm. That is a kernel project, not a
setting.
## 17 December 2026 — the worker runs are green, the console image builds
The console (no-desktop) build — the one that proves the kernel boots — now
finishes. It used to die at the last second on a file-permission bug; that's
fixed and verified. The modem worker's package builds too, and the phone's
image in the release checks out clean (right board name, matching checksum).
The multiple worker builds no longer trip GitHub's download rate limit
either — the kernel source is now cached between runs.

## 17 December 2026 — the phone can stop disabling its own sleep
Two things changed in the kernel, one visible to you:
- **The "cpuidle off" workaround is gone.** It was there because the phone's
  sleep states used to stall on this board. The device tree now keeps only the
  sleep state that remembers its context, so there is nothing left to stall —
  and the workaround is no longer needed.
- **The battery gauge now has a driver.** That means the phone can report how
  much power it is actually drawing. Until now, the only power number the phone
  could show was the charger's, which is not the same thing.

Both are one firmware update, but they have only been *built*, never *run*. The
first flash is the real test. This is also the first image that boots without
the workaround, so it is the one worth watching on the phone.

## 17 December 2026 — the update that kept not arriving, and why

For a while, every time we changed something on the phone's side, the build
said "success" and the new image did not contain the change. It turned out the
builder keeps a cache and only rebuilds when a version number changes — and
changing the device's files does not change that number. So the builder looked
at the cache, said "already done", and packaged the *old* version. Nothing
failed, so nothing looked wrong.

That is now fixed: the two parts we actually own are always rebuilt. In the
process it also turned out the kernel had been failing to build for a reason
nobody could see, because the cache kept handing back an older kernel instead of
building a new one. It was a compiler error in a part of the kernel that phones
never use (BTF, for tracing tools), and it is now switched off — which also
makes every build a little faster.

One more change that matters for trust: the images we test were a single
"latest" slot that every build overwrote. If two builds ran at once, checking
"the image" could quietly check the wrong one. Each build now keeps its own copy,
so we can always prove which image we actually looked at.

## 17 December 2026 — proof, for the first time

Today's image is the first one where we could show that a change we made is
actually inside it. The check used to be "the build was green"; now it is a
number: the command line the phone boots with no longer contains the switch
that used to turn off its sleep states. Same board, same check, one week ago,
the switch was still there in a build that reported success.

So: the phone's next image genuinely sleeps differently. Whether it *wakes* is
still the open question, and only the phone can answer it.

## 17 December 2026 — the modem app is switched on, and we can show it

The phone's image now contains ModemManager, the program that talks to the
mobile network, and — this is the part that usually goes wrong — it is actually
switched on at boot. Installing a service and forgetting to enable it is a very
common way to end up with a phone that says "no modem found" while the modem is
sitting there powered up.

We know it is switched on because the setup step writes a small note inside the
image, and we read that note back out of the image: the automatic "enable"
command refused, so it made the links by hand and checked them. Everything it
needs (the daemon, its start script, dbus, polkit) is in there.

The phone's next step is to see whether it finds the network. That needs the
phone, not the builder.

## 17 December 2026 — the camera hardware is switched on, honestly short of working

The camera's two pieces of hardware are now enabled in the phone's device
description: the capture engine and the little control bus every camera sensor
sits on. Without the bus, no sensor can be talked to at all, so this was the
necessary first step.

It is not a working camera, and we are not going to pretend it is. The two
sensors this phone has do not have drivers in the mainline kernel yet, and
adding a fake entry for them would just make the system look like it has a
camera while nothing works. So: hardware on, sensor driver still to write. The
next step after that is one captured frame.

## 21 December 2026 - the Skia test needs a code fix, not a file swap

We swapped the interface program for its Skia build on the phone. It starts, but
the screen layer refuses it access, so it falls back to drawing with the CPU -
at this resolution that is unusably slow. The original program was restored
right away (verified running on the GPU). So this one is not the "one root
swap" it looked like: it needs a real fix in the Skia screen code.

Also today: the phone sometimes gets stuck during a restart and works after a
power cycle, sometimes the reverse - it is intermittent, not a rule. Recorded
with the evidence we have; the phone screen is the only place that shows where
it stops, so a photo of a stuck boot is the next clue we need.

## 21 December 2026 - the modem starts, then stops itself

The phone's mobile modem now starts up successfully when the phone boots - the
firmware loads and the modem reports itself running. About two and a half
minutes later it stops with an internal error from its own firmware, and the
network interface behind it stops answering. That means mobile data, calls and
messages still do not work, but the failure is now a specific one inside the
modem, not a missing piece.

## 21 December 2026 - Wi-Fi: it already connects

Wi-Fi on the phone works when the phone starts: it joins the network and gets
an address. Two real problems were found and written down: the phone invents a
random hardware address instead of reading the real one, and switching Wi-Fi
off and on again breaks it until the phone restarts - so leave it alone once
it is up.

## 21 December 2026 - cellular disappears, and its recovery stalls

A fresh read-only check found the modem reporting an internal firmware assertion
about 32 minutes after boot. The kernel noticed the crash and tried to recover,
but a worker got stuck waiting in the IPA data-path cleanup. The modem is now
absent from the phone's modem list, matching the disappearing-cellular symptom.
Wi-Fi is still connected. We did not try sleep while the stuck worker was there,
and did not manually restart the modem. A source check of the exact kernel confirms
that this recovery step uses an unbounded wait for a tagged IPA completion. The
expected completion is emitted only when a valid status packet is received from
the AP command endpoint; the live trace shows the worker remained blocked, but
does not yet show why that status failed to arrive. The modem's original firmware
assertion and the kernel's stuck recovery wait are separate failures. A
source-only review also found that a timeout must abort the remaining recovery
steps: otherwise the code would continue to stop the modem and zero modem-owned
IPA memory without knowing the pipeline had cleared. The reason the expected
completion did not arrive is still unknown, so no code change is being claimed
as a fix yet. We also found an older upstream proposal for a 1-second timeout,
but its maintainer said a timeout needs a safe recovery path because IPA hardware
state may be unclear after expiry; that proposal was dropped after another fix.
It is not evidence that one second is a safe bound here:
https://lists.openwall.net/netdev/2021/10/18/207.

A low-volume diagnostic trace is now staged separately from the kernel patch
series. It caps markers to one per event category during a pipeline-clear attempt
so the trace itself cannot flood logs if the wait stays stuck. It has passed
source patch-application checks but has not been built or run on the phone; this
is evidence collection, not a modem fix.

## 21 December 2026 - CPU speed control is now measured working

The phone's processors no longer just look configured - they were caught
actually changing speed. With the phone's own limits held at the lowest step,
both processor groups stayed at 300 MHz even with four busy loops running. The
moment the limit was released, the big group climbed all the way to 2.34 GHz
while the little group moved to 1.17 GHz, and both dropped back down when the
load stopped. Every one of the 25 big-core speed steps was used during the run,
including the top one. The phone's temperatures during the test were normal
(cpu3 48 C, GPU 47 C), and the test put the phone's own limits back when it
finished.

What this does not cover: the voltages that go with each speed step are still
fixed values copied from the device tree rather than measured, long runs pinned
at the top speed have not been tried, and the 70 C slowdown path is still open.

Raw measurement: `/opt/data/cheip-os-work/t_8ff2141a/dvfs-live-20261221.txt`

## 21 December 2026 - the Skia question is not a file swap, and the notes live in the right folder

Two small corrections today. First, the Skia test: swapping in the Skia build and
forcing its display backend now fails one step later than before. The phone says
"operation not permitted" on `/dev/mem`, which is the phone's memory device, and
giving the desktop user access to that device did not help - the kernel itself
refuses the mapping. So the two "mdp" display backends, which read display
registers straight out of memory, cannot work on this kernel at all; the one that
does work is the normal path, and it runs the GPU. The phone is back on the GPU
renderer and was checked after the change. One untried option remains before
touching the kernel: ask the Skia build for the normal display path instead of
the memory one.

Second, a Waydroid note had been dropped into the POCO F1 folder by mistake -
that phone is someone else's port that ships with cheip-os, not ours. The line is
removed, and the Waydroid page now sits with the Mi 6X, at
`devices/xiaomi-wayne/WAYDROID.md`, with what the kernel already provides
(binder, pressure stall information, memory accounting - all present), which
image to use, and what is still unproven. That page also records the honest state:
Waydroid 1.6.3 is installed but has never been set up on this phone, and no
container has run yet.

## 21 December 2026 - why the Skia test cannot be finished, and the phone is back to normal

We tried the last two simple options for the Skia drawing engine and both are
closed for a clear reason. Asking this version of the program for Skia over the
normal display path is not supported at all - it says so and falls back. The only
Skia path it has reads display registers straight out of memory, and the phone's
kernel refuses that on purpose: the setting `STRICT_DEVMEM` blocks raw memory
access, and it blocks it even for the desktop user. Turning that protection off
would mean rebuilding the kernel with a weaker memory guard on the phone you use
every day, just to compare two drawing engines - a bad trade. So the phone keeps
the working engine (GPU through the normal display path), and the Skia card can
be closed as blocked by design rather than left waiting.

The phone was restored and checked after every one of these tests: the original
program is back, the setting is back, and the log says GPU again.

## 21 December 2026 - what it would really take to get Play Store, and why we are not doing it yet

A research pass answered the question properly. Play services cannot be switched
on by adding files to the image: the missing piece is a compatibility layer built
into the operating system itself, and the people who wrote it only maintain it for
the newest Android version. Our container runs Android 13, and the last
Android 13 version of that layer is a snapshot from 2023 that would have to be
carried forward by hand. The alternative - moving the container to Android 17 -
needs a matching Waydroid patch set that upstream does not publish.

So the honest state is: the Play files we already mirror and ship are real and
verified, but they will not sign in until that layer exists, and building it is a
multi-hour Android build on a very large machine, with Play Integrity checks still
failing afterwards because a container cannot fake hardware attestation. The
report is in `docs/waydroid-gmscompat-feasibility.md`, and the phone-specific page
now links to it. Decision left open on purpose: get ordinary Android apps running
first, then decide whether Play is worth that build.

## 21 December 2026 - the phone's Wi-Fi can see the router but cannot talk to it

This corrects something we said earlier. We had assumed the Wi-Fi problem might
be the router going quiet. It is not. While the phone could not reach anything,
your PC on the same network was downloading files at normal speed - so the router
was fine the whole time.

What the phone shows: it is connected to the Wi-Fi, the signal is good, and it
hears the router's beacons thousands of times. But nothing goes through: it cannot
even reach your PC sitting on the same network, and it has not received a single
data frame from the router since it connected. Power saving was already off.
The evidence points at the phone's own wireless data path after the encryption
handshake, not at the router, not at the address setup.

Practical rule until this is fixed: treat Wi-Fi on this phone as "connected, but
no internet". Do not plan any download on the phone. Also, never switch Wi-Fi off
and on again - the wireless chip only starts once per boot, and after a toggle it
stays dead until the phone is restarted.

For the Android-apps test we worked around it: the two required images are about
one gigabyte in total, they are being downloaded on your PC, and they will be
copied to the phone over the USB cable, which works fine.

## 22 December 2026 - Android apps now start on the phone, and what was killing them

Waydroid (the Android-in-a-box) now boots on the Mi 6X: Android 13 reaches its
"boot finished" flag, the launcher is running, and 94 Android processes are alive
inside it. Getting there needed three fixes, and the last one is the interesting
one.

First, the container's own settings mounted its memory accounting read-only, so
Android could not start its system services. Second, the Android session died
whenever the remote connection that started it went away - it now starts fully
detached. Third, and this is the bug worth telling you about: forty-five seconds
after Android finished booting, the phone's own desktop shell shut it down, saying
graphics memory had dropped to zero.

It had not. The shell assumes the graphics chip has 64 megabytes to work with and
subtracts what the driver reports in use. On this phone's mainline kernel there is
no fixed 64-megabyte reserve - every buffer comes from general memory - so the
driver honestly reported 70 megabytes in use at idle, and 64 minus 70 became
"zero left". The shell has a safety check meant to prevent exactly this false
alarm, but it only works on kernels built with a special option that this one does
not have, so the alarm fired every time. The fix is three lines and is now in
review (PR #1); until a new image ships, a small boot script on the phone sets the
same value the shell already reads, and the phone keeps Android alive.

Where it stands: Android boots and runs, but its system UI shows an
"application not responding" dialog - the next thing to chase. There is also a
storage catch worth knowing: the two Android images take 2.25 GB of a 5.6 GB
system partition, so after boot there is only about half a gigabyte left for
apps. That is enough to prove the thing works, not enough for daily use.

One more finding that explains a mystery from earlier: when the modem crashed, a
single stuck kernel worker froze module loading for the whole phone. That is why
the container's network setup hung and why firewall commands did nothing - the
same root cause as the modem deadlock we have been chasing.

## 22 December 2026 (evening) - Android went from 8 frames to 60 frames a second

Android on the phone had been drawing everything on the processor. The way to see
it: ask Android what it renders with. It answered "SwiftShader" - Google's software
renderer, made for machines without a graphics chip. Our phone has a graphics chip;
Waydroid was simply told not to use it. Two settings in Waydroid's own config said
"use the software one", so we changed them to the GPU and restarted.

The difference, measured the same way before and after: 8 pictures per second
became 60, and the share of frames that arrive late fell from 76% to 5%. Same
launcher, same command, no wishful thinking. Android now draws with the Adreno GPU
the way it should.

Two things still stand between this and "usable".

The first is space. Android's storage is not a separate area - it is the same 5.6
gigabyte system partition the phone boots from, and after the two Android images
about 800 megabytes are left. That is why nothing installs: there is nowhere to put
it. Fixing that means giving Android its own data area, which is a repartitioning
decision, not a setting.

The second is the phone's own interface. The scrambled text you photographed is
ChiepOS's own apps, not Android - we checked, and there is not a single third-party
app inside Android yet. The letters are sharp but land in the wrong places. Capping
and resetting the font cache was already tried once and did not help. So the next
step is the honest one: draw the interface on the processor instead, where there is
nothing to get wrong, and see whether the text comes out clean. That test is running
now - open Settings and the Store app and tell me whether the text is readable.

## 22 December 2026 (night) - the text is readable now; scrolling still stutters

Good news first, and it is the news that matters: with the processor doing the
drawing, the text comes out correctly. That also tells us the two problems are
different problems. On the graphics chip the letters are sharp but land in the wrong
places; on the processor the letters are right but the screen tears when you scroll.

The tearing has a cause I could point at in the code. To save work, the shell keeps
one picture on the screen and tells the display "only this little rectangle changed"
- and then writes into that rectangle while the screen is reading it. On a phone
panel that shows up as exactly what you saw: strips of the old picture mixed into the
new one while scrolling. The same file has a switch that turns that shortcut off and
goes back to drawing into a spare picture and swapping it at the moment the screen
refreshes. I have turned it on and restarted the shell. Please scroll again - if the
stutter is gone, we keep the processor for now and go after the graphics-chip text
bug as a separate, slower job.

About the frame rate: the shell is set to 60 and says so in its log, but the
processor cannot fill a 1080x2160 screen 60 times a second. So the honest answer to
"why is it not 60" is that 60 lives on the graphics chip, and the graphics chip is
where the text is broken. Correct first, then fast.

## 22 December 2026 (late) - Android has real storage now: 807 MB became 48 GB

You said to use the userdata partition for Android's storage and to format it if
needed, so I did. Android's storage was never its own area: it was a folder on the
5.6 gigabyte system partition the phone boots from, with about 800 megabytes left
after the two Android images. That is the whole reason nothing would install.

The userdata partition is 49 gigabytes and was sitting there unused. I formatted
it, mounted it where Android expects its storage, told the container to use it, and
booted Android again. It came up, formatted the space itself, and now reports 48
gigabytes free. The system partition is back to holding only the system, and there
is room for apps.

The other thing you asked for is done too: every fix from tonight is now in the
repository instead of living on one phone. That includes the graphics-chip renderer
that was misplacing text, the Waydroid settings that made Android draw on the
processor, and the storage change above. The project splits device work and
shared-system work into separate pull requests, so it is two: one for the Mi 6X
folder, one for the shell build.

Credit where it is due: the trick of using Skia on the graphics chip, and building
the shell with it, came from the porter of the Redmi 4A. His commits are credited in
both of ours.

Still true: the phone is not a daily driver yet. Next on the list is proving the new
shell build boots and draws correctly, then the long list you gave me - modem, calls,
camera, sensors, deep sleep.


## 22 December 2026 — flashable Sandboxed Play Services packages now exist

There is now a new project: SandboxedPS (`sandboxed-ps-gos`). It builds flashable packages that put Google's official Play apps — Play Store, Google Play Services, and Google Services Framework — onto a custom ROM, packaged the way NikGapps does: a zip you flash.

What you get, per release:
- A flashable recovery zip and a Magisk/KernelSU module zip, for Android 13 through 17 (API 33–37) on 64-bit ARM.
- Every APK is downloaded directly from GrapheneOS's own app repository and checked against its digital fingerprint — nothing is modified or re-signed.
- Each zip carries a manifest listing every version and fingerprint, plus a clear "unofficial — not made by GrapheneOS or Google" notice.

The one hard limit, stated plainly: GrapheneOS's Play works because the whole operating system is built with a hidden compatibility layer (GmsCompat) deep inside it. That layer cannot fit inside a flashable zip — it has to be part of the ROM itself. So this package only works on a custom ROM that already has GmsCompat built in. The installer checks for it and refuses to install otherwise, so it will never silently break your phone.

This is the starting point, not the end: the packages are built automatically on GitHub Actions and published as a release. Whether Play actually starts on your ROM depends on that ROM already shipping GmsCompat.

Read more: https://github.com/DevHamid/sandboxed-ps-gos


## 23 December 2026 — Sandboxed Play: the packages were fine, the installers were not

We finally opened our own released packages instead of trusting that a green
build means a working one. The Google files inside were perfect — all 96 matched
their fingerprints exactly. But the small scripts that put them on the phone had
real faults that would have wasted your time:

- Play Store and Play Services were only half installed. Google splits those two
  into 80 and 14 separate pieces; we only placed the first piece, which by itself
  is exactly the "Play opens and dies" symptom. They now go in as one transaction.
- The Magisk/KernelSU version would have installed nothing, because two parts of
  the script looked in different folders.
- The automatic install at first boot never triggered after a recovery flash.
- Nothing checked whether your phone already had a newer Play, so it would have
  reinstalled for no reason.

Every one of those is now covered by 30 automatic checks that run before a
release is allowed to publish, so they cannot quietly come back.

We also answered the bigger question — can the hidden layer be taken out of a
ready-made system image and dropped into another ROM? No. The part that does the
real work sits in the core of the system, it is signed with a key only that ROM's
builder has, and moving it across simply stops the phone from booting.

What does work: two ready-made system images already contain the layer, and we
confirmed both by reading the images directly — BestGSI 17QPR0 (which ships
without Google apps, so it is the ideal base) and RestlessOS 17.0.0. Flash one of
those, install our package, and Play runs sandboxed.

To check any image yourself, one command now gives a yes or no without unpacking
anything: `./tools/scan-image.sh your-image.img.xz`.

## 24 December 2026 - why the screen still stutters and drops letters, and the fixes lined up for the next build

The phone is alive and was checked properly, without touching its storage. The
short version: the phone is running an **older shell** (0.6.42) that only has the
slow text renderer in it. The newer code already builds the faster, correct-text
renderer (Skia), and the graphics driver on the phone already contains the fix
for letters going missing. Nothing about the CPU or GPU speeds is wrong - both
scale up and down as they should.

So the <30 fps and the missing letters come from the shell build that is on the
phone, not from the phone's hardware or the kernel.

Nine fixes made by Ydnerr for other phones were taken into our tree with their
credit kept. They include: Android dialogs and its keyboard now show on top,
apps installed inside Android show up on the Home screen, shared folders keep
the right owner, the frame-rate counter works on our screen, the notification
light blinks, the player card follows music from other apps, and files can be
sent over Bluetooth.

Next: one single cloud build with all of this together, then the new shell goes
onto the phone and the screen is checked again with the owner's eyes.

## 24 December 2026 - the newer screen program is on the phone; touch is better but not perfect yet

- **The phone now runs the newer screen program with the faster Skia drawing.** The old copy was saved on the phone first, so it can be put back. The phone's own log confirms the new drawing path is active and the screen is set to refresh 60 times a second.
- **Touch feels better, but it is not completely smooth yet.** In the check after the swap the phone logged 5 late-input events, between 21 and 114 milliseconds. That is fewer than before, but the earlier "zero late inputs" claim was too optimistic and is corrected here.
- **Whether the letters still drop has not been checked by your eyes yet.** The different drawing path is running now; the missing-letter check still needs you to look at the Settings pages and tell us what you see. The old program was not removed, so switching back is one step.
- **Android is stopped for now.** Its settings are intact and point at the Android images already on the phone, and the 48 GB storage area has 42.9 GB free.
- **The port is still waiting on the official project.** Pull request #407 is open and mergeable, changes only this phone's folder, and passes the project's folder check. Bringing in the newest fixes from the other porters is in progress and is not merged yet. On our own board, 39 items are done and 36 remain open.

Update later the same day: Android was started again and its screen now draws
through the phone's own graphics chip (freedreno FD512, not the slow software
fallback). Wi-Fi is still disconnected and the microphone is still off; those
stay on the to-do list. The README and the device's public "what works" list
were corrected to match what the phone actually shows today.

Still on 24 December: the phone's build was run with the newest fixes from the other porters folded in (Bluetooth file receiving, better Bluetooth sound routing, browser graphics retry, screen staying on while a video plays). The build first stopped because a compiler was too old for the newest system libraries; the fix from Ydnerr's branch is now in and the build was started again. The official pull request #407 was refreshed and marked ready for the project owner to review. The Kanban board also gained six new blocked cards for work that was missing (Android's graphics library version, a full feature parity test matrix, sensors, vibration and flash, GPS, and one video branch to inspect).

Owner check on 24 December: with the new screen program the animations finally feel smooth (37 to 51 frames per second, processor time 9 to 13 ms per frame), but letters on screen are still scrambled, so the problem was never only the old screen program - it is in the graphics driver's text drawing path. Single-change tests with the driver debug flags are queued as the next worker job.

## 24 December 2026 - a one-tap way to switch the screen off, and a timeout that no longer waits for Android

- **There is now an obvious way to turn the screen off.** Pull the quick settings down and tap the new "Screen off" tile, or the new padlock button at the top of that panel. One tap and the screen goes dark and locks, exactly as if you had pressed the power button - so pressing power again, or the home key, wakes the phone the way it always did.
- **A tap cannot black the screen in the middle of a call.** If a call is up or the phone is ringing, the tile does nothing and says so instead of hiding the call.
- **The screen now turns off after your chosen time even when Android is stuck.** Before, opening an Android app that never finished starting could keep the screen awake for up to eight minutes; now only an Android app that is actually opening keeps it awake.
- **The project's own test run builds again.** One file had two test groups with the same name, which had been failing that run since this morning; it is fixed in the same pull request.
- **Not on your phone yet.** The screen program on the phone was installed before this change, so the tile and the padlock appear after the next build is put on. Nothing on the phone was touched for this work.

Later on 24 December: another batch of fixes from three porters (mas-ony, ariefwijaya and XerlB) was folded in: GPS and modem helper fixes for phones without a SIM, the screen lighting up when the shell starts, a paused song moving to newly connected headphones, and a faster display page-flip path that should help the last small stutters. Everything was taken with original credit via git cherry-pick -x; the merge failed on nothing and the next combined cloud build was started.


## 24 December 2026 (late) — the phone's own status page gives us the baseline, and it caught a graphics warning

- **We did not need to reinstall anything to prove the system partition works.** The phone's own boot record for the 18:38 start shows it found the boot and system files inside the system partition, checked them, mounted them, and switched over to them. That answers the "does it really mount?" question from the phone's own log instead of a guess — the old "falls back to a debug shell" failure is not happening on this install.
- **A warning nobody had noticed showed up in that log.** As the screen driver starts, it asks the display chip's clock for a rate and the clock refuses the setting. The phone carries on and the screen works, so nothing is broken that you can see today — but the display chip then runs at a rate it did not ask for, which is exactly the kind of thing that shows up later as stutter or tearing. It is written down as its own item.
- **The graphics chip is being fed its firmware properly now.** The log shows it missing at 1.6 seconds (before the system files exist) and then loading at 34 seconds from the real location — that is the fix we made working as intended.
- **The phone is healthy in every other way the status page can see.** Wi-Fi joined the network, the modem firmware booted and came up, the sound card and headset jack are there, the camera hardware is up with the expected "no sensor driver yet" note, both battery gauges report, and nothing is waiting on a missing driver.
- **What the status page cannot see is clock and temperature detail** — that needs a command line, and the command line is still locked behind a key we do not have. The exact commands are written down in the repo so whoever gets access first can fill in the blanks in one pass.
- **The full reading is saved in the repo** (plain text, plus the raw page it came from), so the rest of the work on the board is no longer guessing.

## 24 December 2026 (evening) — the light sensor now has a kernel channel

- The LiteOn LTR578 does light and proximity as two data types of one sensor processor channel. The kernel only declared proximity, so adaptive brightness had nothing to read even though the light value arrived with every proximity report.
- Patch 0010 adds the missing illuminance channel and asks the sensor processor for both data types. The value comes through as before (~144 in room light); only the label (`in_illuminance_*`) is new.
- Built in CI (run 51644042508); the rebuilt modules are in the image. On-device verification still needs the phone running the cheip image (it is currently on the ImmortalWrt ROM).

## 24 December 2026 — the modem runs and answers, but ModemManager still shows none

- **The modem itself is proven.** On a live phone the modem processor starts
  with its firmware, reports itself running, and answers its control channel:
  `qmicli` over QRTR reads its real IMEI and ESN. So the modem works at the
  control level — QRTR, not MBIM.
- **ModemManager is installed and starts at boot** — dbus, polkit and
  ModemManager all run from boot, and ModemManager owns its bus name.
- **But `mmcli -L` still shows no modem.** ModemManager probes the modem over
  QRTR, opens its QMI port, picks its plugin — then throws it away with
  `Failed to find a net port in the QMI modem`. The phone has no `rmnet_ipa0`
  network device yet: carrying internet traffic needs an IPA v2.6 driver that
  mainline Linux does not have for this chip. That is the separate data task,
  not part of this one, and this card waits on it.
- Once the data net port exists, `mmcli -L` is expected to list the modem and
  `mmcli -m 0` to read the SIM — nothing in the control plane is missing; QRTR
  itself is proven. Calls still need audio (a separate task).
- Nothing was flashed, rebooted or written on the phone for this check; every
  line came from read-only probes over the USB cable.

## 24 December 2026 (evening) — Android is asleep on the phone, and the phone will not let us in

- **The phone is fine. Our way in is not.** It is on the cable, it answers, and its own status page (served over the USB connection) shows it running the image built this afternoon. But it now accepts **only a key, never a password**, and the key it trusts is not one we have. That single fact is what blocks the Google Play test today — nothing is wrong with the handset.
- **Android on the phone is not running at the moment.** Its own log shows the last session shutting down at 18:10, so the "Android is frozen" line on the status page is old bookkeeping from the 13:01 session, not a live container. Nothing was started or stopped by us; the phone is simply idle.
- **The Play image had never been installed — and the phone could not have installed it on its own.** The installer inside the phone was still pointed at the public, Google-free Android image, so "Android apps → setup" would have downloaded that one again even though our own image with the Play layer is published. That is fixed now: the phone can be told which image to fetch with one command, and one command puts it back on the public image. The vendor part stays on the public channel, because there is no version of it from us.
- **The Play test itself is written and waiting.** One command now runs the whole check on the phone: verify the image file, install it, start Android, confirm it really finished booting, read which graphics driver Android is using, open the Store, install one app and prove it is on screen. It writes down its own evidence for every step, and it refuses to run on anything that is not the phone (I checked that part).
- **Signing in to Play still needs you.** The check stops at a signed-out Store on purpose: the account is yours and it needs a finger on the glass. It marks that step "not proven" instead of pretending.
- **What we need from you — one tap, or one key.** Either turn on *Settings → Developer options → USB repair access* on the phone and tell us where the matching key is kept, or add our key to the phone's own account. Until then this test cannot start, and no one should say it passed.

---

## 24 December 2026 (evening) — the tilt sensor is finally reachable; the program on the phone still has to be replaced

- **The phone's tilt sensor can now be read by the normal user account.** Until today it was locked to the system account only, so the interface program — which does not run as the system account, on purpose — was refused. That lock is gone, and I checked it on the phone itself, not on paper: the normal account can open the sensor and switch its measuring on.
- **There was a second fault behind the first, and it would have hidden the fix.** The sensor sends its three numbers as larger values than the program was written to accept, so even with the lock gone the program would have thrown every reading away without saying a word. Both faults are fixed in the source.
- **The program now complains instead of pretending.** If it cannot get a reading, it writes one line saying so, and one more when readings come back. The silence is what made this take a whole evening to find.
- **What I measured, as the normal account, three times in a row:** three real readings of about **9.6 metres per second squared** — the strength of gravity — with the phone lying flat on the desk. That is the same number the sensor measurements gave earlier, so the values are right, not just present.
- **Not proven yet, and I am not going to call it done:** the program that is running on the phone is the old one, so it cannot use the fix until it is replaced (that is a separate, quick step, and the old program is kept beside it so going back is one command). Auto-rotate is also switched **off** in this phone's settings, and a real rotation needs someone to physically tilt the phone — neither is something I can do from here.
- **The light sensor is a different job** and is untouched by this: the phone's sensor chip does report brightness, but the driver never declares it, so the system has no brightness reading to show.

## 24 December 2026 (evening) — the fast drawing engine is on the phone; the broken letters are a separate problem

- **The smoother drawing engine is running on the phone, and the system was not reinstalled to get it.** The new interface program was copied in over the old one and the phone restarted; the old program is kept beside it, so going back is one command.
- **It really is the new engine, not a setting that claims to be.** The phone's own log says it picked the Skia renderer and the graphics chip, and the frame counter on the screen now reads **37 to 51 frames a second** — it was well under 30 before.
- **Your finger no longer waits behind the drawing.** The phone's log used to complain 27 times in a session that input was arriving late, up to 154 milliseconds late. With the new engine there are 5 such lines and the worst is 114 ms: better, not gone, and I am not claiming zero.
- **The broken letters are not the old engine's fault, which is what we hoped to learn.** Your three screenshots settle it: Notes, Calculator and the About phone list still show letters broken into the wrong strokes, while the blue button, the clock and the layout on those same screens are correct. So this is not the drawing engine we replaced — the same fault is present on the engine Android itself uses.
- **Where it goes next:** the letters are being chased as a text-drawing fault in the graphics driver and library underneath, not in the interface program. It is now the top graphics item on the board, and the next tests change one driver setting at a time so each result actually means something.
- **The honest limit of this entry:** I could not look at the phone again while writing it — its USB link was not present on the PC this evening. The frame numbers above come from the earlier session and the letters from your screenshots.

## 24 December 2026 (evening) — GPS: the receiver is real, it lives inside the modem, and it is not reachable yet

- **The phone does have a satellite receiver; nothing was missing in hardware.** It is not a separate chip we can switch on from the kernel — it runs inside the modem's own firmware, and the system talks to it over the same internal channel the modem uses for everything else.
- **There is no GPS device file and there never will be.** The kernel's GPS support is compiled in, but it only has drivers for add-on serial and USB receivers. For this phone's built-in receiver there is no such driver, so looking for the device file is a dead end.
- **The good news: the receiver answers questions right now.** Asked politely over that channel, it reports it is in standalone mode, what its engine lock is, and which NMEA sentences it is set to emit. The tools to read it are already installed on the phone.
- **The bad news: it dies with the modem.** Because the receiver runs inside the modem's firmware, the modem crash that keeps coming back takes GPS with it, and only a restart brings it back. Fixing the modem's stability is a prerequisite for GPS, not a separate task.
- **One honest gap:** we have not yet made it produce a position. Starting the receiver is a state change on a modem that is currently misbehaving — it reports it is "shutting down" even though the phone's own bookkeeping says it is up — so that step was deliberately left for a run where the modem is known healthy.
- **The system settings app will not show GPS either way yet.** The connection manager does not recognise this modem at all (the same missing piece that blocks mobile data), so its location panel cannot offer a GPS source until that is solved.
- **Nothing on the phone was changed to produce these findings**, and the feature list still lists GPS as missing — which is correct until a position is actually seen.

## 24 December 2026 (evening) — the phone can buzz on command, and both camera flashes are one line away

- **Vibration already worked; now it is proven.** Nothing needed fixing: the motor's driver ships inside the image and the phone lists it as a haptics device. This session made it buzz for exactly one second on command and read the kernel's own log, which shows the motor switched on, the driver handling the motor's status signal about fifty times, and the motor switched off one second later.
- **The only thing left is your hand.** The checklist item asks whether it feels right; that part cannot be answered from a shell, so it stays open until you hold the phone.
- **The two camera flashes are the same chip, and the phone was simply told to ignore it.** The description the kernel boots from marks the flash controller "off", so there is no torch at all — this was never a missing driver. The driver and its setting are already in the image; only the device description was missing.
- **Both LEDs are now described properly in that description.** The rear flash is the twin lamp driven by two channels together, the front flash is the third channel on its own. Brightness limits are copied from the phone maker's own settings, not guessed.
- **Not built or booted yet.** The change is a one-file patch waiting for the next build. The first thing to look at afterwards is whether the flash chip reports the type the driver knows; if it reports another one, the driver needs one more entry, not a different description.
- **What will still be missing afterwards:** apps asking for the torch through the camera API. That needs one more kernel option (and flash support in the camera drivers) which we have deliberately not enabled, so for now the LEDs are driven directly by the system.

---

## 24 December 2026 — the first full scorecard for the phone

- **The phone has now been measured against a written checklist, all at once, instead of one feature at a time.** The checklist has 20 tiles — the same ones the "Manual Test" app on Android walks you through — plus a handful of system-level items. The run took about a minute and left a recorded result for every line.
- **39 of the 52 automated checks pass**, up from 27 when the same script was run unmodified (the first run measured the script as much as the phone). Everything below is measured, not estimated.
- **Working:** the phone identifies itself correctly, the screen is driven at its real resolution with working brightness, touch responds, the buttons exist, vibration exists, the battery gauge reads sensibly, the charger is detected, the speaker and microphone hardware are both present, Bluetooth's controller is up, Wi-Fi sees networks, the graphics chip runs on real drivers, the processor scales its frequency, deeper sleep states are used, twelve temperature sensors report, and the motion sensors measure gravity, rotation and the Earth's magnetic field within the ranges a phone should.
- **Not working, and this is the honest list:** the whole cellular side (the modem firmware runs but the system sees no modem and no data connection), the camera (the camera hardware block is up but no image sensor is recognised), **both flash lights** (the phone's flash channels are not exposed to the system at all, so nothing can switch them), the fingerprint reader, face unlock, and the light sensor.
- **The light sensor has a concrete cause now.** The sensor processor knows about the light-and-proximity chip, but the file that tells it how to register the light channel is missing from the installed firmware set. That is a packaging gap, not a hardware one.
- **One thing cannot be claimed: "same as Android".** The reference for that would be a recording taken on the phone while it still ran Android. It does not run Android any more, and taking that recording would mean wiping the phone back to Android first. So every result here is measured against the checklist's own physical targets, not against Android's numbers, and nothing is marked as Android-equivalent.
- **Nothing on the phone was changed to produce this.** The checker is read-only; the only writes were switching sensor channels on and off to read them, and those were put back.

---

## 24 December 2026 — the phone's motion sensors work; the light sensor still does not

- **Tilting and turning are measured properly.** The accelerometer read 9.64 m/s² of gravity at rest against the 9.81 m/s² expected — within 2 %, the usual difference for a phone lying on a surface. The gyroscope sat at 0.009 rad/s, far under the 0.2 rad/s that counts as still. The compass read 0.45 gauss, comfortably inside the 0.25–0.65 gauss of the Earth's field in a room.
- **The sensors themselves are three chips behind the phone's audio/modem processor**: a Bosch BMI120 for movement, an AKM AK09918 for the compass, and a LiteOn LTR578 that does both light and proximity. All four sensor channels are readable, but only by the system account, not by the desktop shell.
- **So auto-rotate still cannot work, and this time the reason is permissions, not hardware.** The sensor device files are readable only by the system, while the desktop shell runs as an ordinary user. Nothing in the system grants it access, and nothing logs the refusal, so the failure is completely silent.
- **The light sensor is the one piece that is genuinely missing — but the reading is already arriving.** The phone has one, the processor that drives the sensors knows about it, and its brightness value comes down the wire every time the proximity sensor reports: about 144 in the test, which is ordinary room light. What is missing is the label: the kernel never declares a brightness channel for it, so nothing in the system can read it, and the small helper that would translate it into a standard reading is not installed either. Adaptive brightness therefore still follows the clock: bright by day, dim at night.
- **Proximity is half-proven.** Its channel streams and reports "nothing detected", but whether it flips when you put a hand over the top of the phone has not been tested — that needs a person and a hand, not a remote read. It also delivers about 12 readings a second, not the rate the settings file claims, and changing that setting changes nothing: the kernel always asks the sensor for its own top rate and reports what comes back.
- **Nothing was changed on the phone to find this out** beyond switching the sensor channels on and off to take a reading. They are off again and the stream setting is back to zero, which is the kernel's normal resting value — it re-reads the sensor's own rate the next time a reading is asked for.
- **What would move this forward:** a rule that lets the desktop shell read the sensor devices (fixes auto-rotate), and installing that small sensor helper plus exposing the light channel (fixes adaptive brightness). Both are changes to the system image, not to the kernel.
- **Correction to the scorecard entry above, measured after it was written:** the missing sensor-registry file is a real gap, but it is not what hides the brightness reading. The reading is already coming through with the proximity sensor and the kernel just never labels it as brightness — so the fix is a small kernel change plus the sensor helper, not only a firmware file.

---

## 24 December 2026 — the Mi 6X port has been sent to Cheip OS itself

- **The port is no longer only in our copy of the project.** To become an official device, the work has to be offered to the main Cheip OS repository, not only kept in ours. That has now happened.
- **An issue asking for the phone was opened** on the official repo (#406), labelled for a port in progress by the project owner — our account is not allowed to set the labels itself.
- **A pull request with only this phone's folder was opened** (#407), built on top of the latest official code rather than on our copy, so it contains nothing but the Mi 6X folder — not our other experiments.
- **Two small things were tidied for the project's rules.** The install steps were rewritten in the shape the official installer expects (both the fastboot way and the recovery-zip way), and the camera patch now states in its header what was tested and what was not.
- **The project's own checker says the folder is complete** — the same check the pull request bot runs.
- **Waiting on the owner now.** Because this is the first pull request from our account to the official repo, the automated checks need a maintainer to press approve before they run. After the merge the phone becomes a *testing* device: built with every release. It becomes *ready* — in the installer and stable — only once it actually boots the full system.
- **Nothing of ours changes in the meantime.** Our own copy keeps every custom thing: the release automation, the Waydroid tools, the diagnostic scripts and these notes.

---

## 23 December 2026 (late evening) — the camera work that was sitting unsaved on the build machine is now a real pull request

- **Camera support existed but had never been sent anywhere.** A previous session had written the camera changes — three kernel patches and a config change — and committed them on the build machine, but never pushed them to GitHub. If that machine had been wiped, the work would have been gone. It is now **PR #19** on the cheip-os repo.
- **It had gone stale, and would have undone newer fixes.** The branch it sat on was 15 commits behind the main line, and merging it as-is would have silently reverted the Wi-Fi fixes and the installer fix that stopped your ROM flashing from failing. I rebased it onto the current main line, so the only thing it now changes is camera files.
- **A real bug was found while doing that.** The camera config file switched one setting on twice, in two different ways — once as a loadable module, once built in. When a setting appears twice with different values, which one wins depends on the order things get merged, which is exactly the kind of thing that makes a build work one day and break the next. The stale line is removed, with a note left in place so nobody adds it back.
- **The patches were re-checked from scratch.** Starting from a clean checkout of the exact kernel version we use, all six camera-related patches apply in order without conflict. The build was also green in CI earlier (run 51100950609, 45 minutes 36 seconds for the wayne image), and the two automated checks on the new pull request pass.
- **What is still not proven, plainly: no photograph has been taken.** A successful build is not a working camera. Nothing has confirmed that the sensor is detected when the phone boots, because the battery went flat before that test could run. The exact commands to prove it are written in the pull request so they can be run the moment the phone has power again.

---

## 23 December 2026 (evening) — Android's system images are on the phone again, no download needed

- **Android is set up again.** The container no longer says "not initialized": `waydroid init` completed and wrote its config pointing at the images already on the phone. It did **not** download anything — it found the system and vendor images on the phone and used them.
- **How the download problem was beaten.** The earlier attempts stalled because the phone has no direct internet: everything went through your PC as a relay, and SourceForge throttled that relay. This time the two images were downloaded **on your PC** (912,267,974 and 147,676,229 bytes, both verified as intact zip archives), then copied to the phone over the USB cable, where they are unpacked onto the big 48 GB partition — not the small system one. The system image is 1.99 GB and the vendor image 422 MB.
- **The images are registered so Android uses them directly.** They sit on the data partition and are exposed at the standard place Waydroid looks for pre-installed images, so this survives without any network at all.
- **Charging is the open problem, and it is real.** The phone said "Charging" while the battery went 21% → 8% during the copy, and by the end it had fallen to **7% and stopped even claiming to charge — it reported Discharging**. It draws about 185 mA while the USB connection supplies only 100 mA, so it loses power even while idle with the screen off. That is why I stopped here rather than booting Android, which is the most power-hungry step of all.
- **What this means for you:** the phone needs a real charger (wall socket, not the PC's USB port) before Android's first boot. Nothing is lost and nothing needs re-downloading — the images are already on the phone and will still be there after it charges.

## 23 December 2026 — the installer was wrong about your storage, not the image

- **The update refused to install, and it was the installer's fault.** Flashing 0.6.42 from recovery stopped with "the image (1990 MB) does not fit in system (1968 MB)". Your system partition is actually **6.06 GB**, and the image is 1.99 GB — it fits with room to spare. The installer added the partition up in a way that wraps around on the recovery's small shell, so a 6 GB partition came out as 1.9 GB. Nothing had been written when it stopped; your data was untouched.
- **Fixed properly, not worked around.** The size is now compared in the recovery's native units (512-byte sectors), where nothing overflows, and the installer prints the real size — it read **6064 MB** on your phone. A regression test now installs into a fake 6 GB partition and fails if the number ever wraps again.
- **Your phone is flashed and running.** Boot and system were written, boot was read back and matched its checksum, and the root filesystem's partition table was verified after writing. The phone booted straight into the new image (kernel `7.2.15-sdm660`).
- **Your data was not touched.** The installer only writes boot and system. The old boot partition was saved on the phone at `/sdcard/wayne-backup/boot-p58-20261222-234815.img` before anything was written.
- **After a fresh install, Android needs setting up again.** The Android container reports "not initialized" — its image lives on system, which this update replaces, so `waydroid init` has to run once. Your files on userdata are still there.
- **The app you installed on 22 December went with the update, and that is not a bug in it.** It had been written into a part of Android's storage that lives on the system side of the phone, and a system update rewrites exactly that. The big 48 GB data partition was never touched, but it holds no apps of its own. Nothing is lost from your files, and the phone is not bricked — the app just has to be installed once more after Android is set up again.
- **Getting Android back is quick because nothing has to be downloaded.** The Android system images are already sitting on your PC from the last time; they need to be copied over and registered once, and then Android and its apps work again. That step writes to the phone, so it waits for your go-ahead rather than happening in the background.

## 22 December 2026 — the Wi-Fi stops pretending to be in China

- **Your Wi-Fi was stuck on China's radio rules.** The small calibration file the Wi-Fi chip loads on every boot carries a "which country is this phone" number, and the one matching this phone said China — so the phone used Chinese channel and power limits wherever you are, and setting the country by hand could not override it. I rewrote that single number in the file to the neutral "world" setting that a phone without a fixed country should use.
- **Proven on the phone, not assumed.** The Wi-Fi chip reports its hardware identity as `0x140 / 0x4002 / board 0xff` — exactly what this chipset should report — the calibration file loads at boot, and after the change the country readout is no longer China: it is the neutral world set, and setting a country by hand now sticks.
- **One thing to know: this cannot be changed by reloading the driver on this phone.** Asking the system to unload the Wi-Fi driver hangs inside the kernel and stays stuck until the phone restarts, so the file is a boot-time thing. The phone was restarted once for this; nothing else on it was touched, and Wi-Fi still connects to your network afterwards.
- **The calibration file now ships in the image.** The image build rewrites the pinned stock calibration file itself and fails if the bytes ever differ, and the device package installs it — so a fresh flash keeps the world setting, no manual file push needed. **Proven:** CI run `51137823362` built image `0.6.42` with the file at `/usr/share/wayne/ath10k/board-2.bin` (sha256 `f19dc430…`), and the radio test itself was already done live on the phone (§8 of WIFI.md).
- **If anything ever looks wrong:** the original file is saved on the phone at `/root/board-2.bin.stock` and the new one at `/root/board-2.bin.patched`.

## 22 December 2026 (late night) — Android runs at full speed on the graphics chip

- **Android was drawing every picture with the processor.** The Android container had been left on its built-in software graphics setting, so every frame of every app was painted on the CPU. That is what made Android feel like it was running through treacle, and part of why the phone warmed up while Android was on screen.
- **Android now uses the phone's graphics chip.** Measured on the phone, the same way before and after: the home screen went from **8 pictures a second with three quarters of them late** to **60 a second with about 3 in 100 late**, and the time to draw one picture dropped from 125 to 13 milliseconds.
- **The setting is stored in the two places the phone actually reads**, so stopping and starting Android no longer throws it away, and a freshly installed image gets the same result.
- **The processor is left alone:** with Android showing, the phone sits at about 96% idle. Nothing was rebooted or re-flashed to prove this, and Android's storage was not touched.

## 22 December 2026 (night) — Android apps start again after a reboot, and get the 48 GB storage

- **Why Android stopped booting after the phone restarted.** The phone's bootloader had added `androidboot.mode=charger` to the boot line, and the Android container reads the same boot line as the phone. Android's startup script saw "charger mode" and only starts the battery-charging screen — it never starts the rest of Android. Nothing was broken in the images or the container: the phone simply had to be started differently. The container now gets its own copy of the boot line with "charger" changed to "normal", so Android always boots normally.
- **The 48 GB storage really stays now.** Android's storage had silently slipped back to the tiny 5.6 GB system area: every time Android is stopped, the Waydroid program unmounts whatever is mounted on its `/data` folder. The 48 GB user-data area is now mounted at a different place that Waydroid does not unmount, and the script that sets up Android at boot writes this into both places Waydroid reads from.
- **Proven on the phone:** Android starts to the home screen in about 50 seconds, the Settings app opens, `/data` reports 48 GB with only 1% used, and a screenshot of the home screen is a normal Android 13 launcher. The Android screen is drawn by the graphics chip.
- **Also in this fix:** the boot script for Android on the Mi 6X (`waydroid-wayne.sh`) now carries all of this, so a fresh image gets the same result (device package version 9 → 10).
- **Still open:** SystemUI crashed once during startup and restarted; touch, sound, camera and sensors inside Android, and Play Store sign-in, are not tested yet.

## 22 December 2026 — the 70 °C CPU trips now actually slow the phone down

- **Before, the hot-CPU protection only reached half the phone.** The four CPU temperature zones were wired to throttle one CPU cluster, and the power-cluster zone throttled nothing at all — its 70 °C trip did nothing.
- **Now both CPU clusters get throttled when the silicon hits 70 °C.** Verified on the phone: under an 8-core load, the temperature crossed 70 °C and the big cluster's allowed top speed stepped down (2.34 GHz → 2.27 → 2.19 GHz) and back up as it cooled. The GPU still throttles on its own, independently.
- **One thing is still open:** the full ten-minute all-core heat soak could not be run because the phone is at 3% battery on a low-power USB port and won't hold charge under load (the one attempt ended in a power loss, not a crash). The throttling is proven; the "stays under 75 °C for ten minutes" duration needs a charged phone.

## 22 December 2026 — the screen is drawn by the graphics chip now

- **The interface finally runs on the GPU.** Your phone was drawing every pixel with the processor, which is why touching and scrolling felt like dragging through mud. Measured, not guessed: with the old drawing path the phone's own log complained **22 times** that it was starving your finger input; with the new one, **zero**.
- **"6 GB of RAM" was a fib.** It was 3.5 GB of memory with 3 GB of swap added on top and shown as one number. It now says which is which. I also removed a 1 GB swap file that had been parked on the phone's storage — that one is known to make this phone stall.
- **Three things that silently never worked:**
  - the speaker setting was never applied when the phone started — only if someone ran it by hand;
  - Android's graphics settings were never re-applied at start-up either, so they only existed because I had typed them in once;
  - auto-rotate never got a single reading from the motion sensor, because this sensor answers a different way than the code expected. It reads it properly now.
- **A dialogs bug that would have hidden Android's own questions** (permission prompts, menus) is fixed too — borrowed from another porter, with credit kept.
- **Nothing on your phone was wiped for any of this.** The old screen program is saved at `/usr/bin/cheip-shell.bak-software` if we ever need it back.
- **Next:** the build with all of these is compiling now. When it's green, the next step is flashing it and putting Android through its paces on it.

## 21 December 2026 — the phone boots its system again; one button hold left

The phone was stuck because the last boot experiment left an image that could
not start the system. What happened today:

- **Tested before writing.** A saved good image was started in RAM first -
  nothing on the phone was touched - and the system came up fully.
- **Then copied it back** to the boot slot and checked it byte for byte.
- **Cold start now reaches the USB network but not the login prompt**, so the
  phone still needs a Volume-Down hold at power-on to finish. Your apps and
  data were never touched - the userdata area is not written, ever.

While investigating I also found that the PC's serial console belonged to
*your other Mi 6X* (the ImmortalWrt one) all along - that's why the console
looked silent. Rules for which phone is which are now written down (AGENTS.md)
and enforced by a wrapper script, so a write can no longer land on the wrong
device.

## 20 December 2026 (evening) — sound plays, the battery can be read, and an honest map of what's left

Checked live on the phone this evening:

- **Sound now plays.** A test tone came out of the speaker cleanly. I also
  proved it wasn't a coincidence: with the speaker route switched off the same
  tone is rejected, and with it on it plays. Recording from the microphone is
  still open - the tool for it isn't even installed yet.
- **The battery is readable now.** The phone reports its charge current and
  voltage, so we can finally measure how much power it uses. While sitting
  idle with the screen on it draws roughly 50-130 mW on battery. A proper
  deep-sleep measurement still needs the screen off.
- **The camera's receiving hardware is all there** - every stage from the
  sensor connector to the video device is detected - but there is still no
  driver for the two camera sensors themselves in the mainline kernel. That,
  not the device tree, is what stands between us and one captured photo.
- **The modem needs a restart before we test mobile data.** It reports as
  running, but it doesn't answer its control channel, so a data test from
  here would only confuse things.
- **About the bootloop:** the system's own log from the previous boot ends
  without any kernel error - no crash message, no out-of-memory, no stuck
  driver. That points at something in userspace or a power-off, and there is
  nothing saved in the crash storage to read afterwards. The phone booted
  normally the next time.

A fresh image built from the current project state is downloaded and ready
for the next install.

## 20 December 2026 — Adreno 512 rendered a real frame; boot path needs attention

On the running Cheip OS kernel, the GPU rendered a small test image and the
pixels read back correctly from Mesa's `FD512` renderer. This proves more than
"the driver is present": the Adreno 512 actually executed graphics work.

The graphics firmware list was rebuilt into the initramfs and the phone was
rebooted once. It came back to ImmortalWrt on an older 4.19 kernel instead of
the tested Cheip OS kernel, so that regenerated image still needs a safe
boot-path check before calling the change verified across reboot. No personal
data partition was touched, and no second reboot or flash was attempted.

## 20 December 2026 - Android apps can download a Play-services image (Play itself still needs work)

The "Android apps" download in Settings used to pull the plain AOSP image
from Waydroid's own server - no Google services at all. Today the pipeline
that builds our OWN version of that image ran for the first time and
published a real release (`waydroid-sandbox-1`, about 930 MB). The Settings
button now downloads from that release instead, still checking the checksum
before installing.

What that image does carry: the official Google-signed Play Store, Play
services and Google Services Framework apps, plus GrapheneOS's
`gmscompat.config` module, placed as ordinary unprivileged apps - no
privileged-permission allowlist anywhere in it.

What it does NOT carry, and why the Play Store will not work yet: the
compatibility layer itself. GrapheneOS's `app.grapheneos.gmscompat`, its
`GmsCompatLib`, the AppCompat/GmsCompat config packages and the ~37
framework patches (frameworks/base, libcore, bionic) that give Play services
a private shim instead of system privileges. Those are platform code, not
files you can drop into a stock image, so a working sandboxed Play needs a
source-built Android 13 image. Every Play package declares
`staticDeps: app.grapheneos.gmscompat >= 1000` and Play services imports
`com.android.internal.gmscompat.IGmsCompatLib`; without it, Play services
cannot start.

And nothing has been booted on the phone yet - the image is packaged and
downloadable, not proven.

## 20 December 2026 - the graphics engine we wanted finally compiles

For months the phone's interface has been drawn with femtovg, a small
renderer, while Skia — the engine Android itself uses for drawing, and the
one most likely to reach a smooth 60 frames per second on this hardware —
could not be built for the phone at all. Its build pulls in the wrong
compiler headers from the build machine instead of the phone's own, and it
failed every time with a confusing error about a missing type.

That is fixed. Today the build finally produced a working Skia version of
the interface program. It is sitting on the phone, checksum-verified, and
will be switched in for a side-by-side test as soon as the current
long-running text test with the old renderer finishes. If the screen looks
smoother and the text stops dropping letters, we keep it; if not, we go back
in one command.

Same day, two more honesty notes: the earlier fix to the old renderer's
text-dropping did **not** cure it (letters still vanish), and the modem
crashed on its own during testing and needs a reboot to come back.
## 20 December 2026 (later) — the fix was in the wrong place

The Skia build failed twice with the same error, and the second failure was not a
new problem: the fix from earlier today never reached the branch the build machine
reads, so it built the old code again. That is now confirmed from both sides — the
GitHub branch still points at the commit before the fix, and the failed run's log
shows none of the flags the fix adds.

The fix itself is unchanged, and it is now harder to lose quietly: the build
stops immediately, with a clear message, if the phone's C++ headers are missing
from the cross-build environment or if the compiler it is about to use is the
build machine's own. It also prints which headers it chose, so the next log says
it outright instead of leaving it to be guessed. Reproducing the old mix still
fails on the same line; the new one compiles.

Nothing changes for the phone yet: the Skia binary has to come out of a real
build before it can be compared with FemtoVG.

## 20 December 2026 — the second drawing engine, unblocked at the build

The shell can paint the screen two ways. Today's build uses FemtoVG; a second,
faster engine called **Skia** is already in the code and was never actually
compiled into the phone's binary, so it could not be compared. Turning it on
made the build fail.

The cause was not Skia and not the phone: the build machine has one set of C++
system headers (version 13, made for the *build* machine) and the cross-build
environment has another (version 15, made for the *phone*). Skia's build helper
asked the machine for its own version, then pointed the compiler at those
build-machine headers while the rest of the compilation came from the phone
headers. Two different versions of the same standard library in one file — it
stopped on the first thing that had changed between them.

Now the compiler is given exactly one set of headers: the phone's, taken from
the build environment. Verified here by reproducing the old mix, which fails on
the same line, and the new one, which compiles. **Not yet proven in CI**: the
next full image build is what will say whether the Skia binary comes out, and
only then can it be A/B compared with FemtoVG on the phone.

## 17 December 2026 (late) — a download link that stays still

Until now the only downloadable images were the rolling ones: every build
replaced them, so the link always pointed at whatever was newest and never at
"the build where the sound started working". Now a build that proves something
gets its own page, its own notes and its own boot image attached, and the link
never changes afterwards. The rolling links are still there for whoever wants
the newest image. First one: **m1**, the build with sound and the verified
display.

## 17 December 2026 (night) — the phone makes sound

**You heard it. That's the headline.** The phone can now play audio out of its
speaker, and the fix is built into the image so it survives every reflash.

Why it was silent: not broken hardware. The sound system on this chip needs to
be told which internal wire to use for the speaker, and nothing was telling it
— the ready-made profiles that ship with Linux only cover *other* Xiaomi phones
(the Mi A2, Redmi Note 7 and so on). Ours identifies itself as "X6X", which none
of them match, so the routing never happened and playback refused to start. I
found the right wire (`PRI_MI2S_RX`), switched it on, and sound came out. Now a
small service does that automatically at every boot.

**The screen is also fully proven now.** Linux reports the panel's real
specification — 1080x2160 at 60 Hz — and I set that mode explicitly; the display
kept working with the login prompt afterwards. So it is not just "a picture
appears": the graphics hardware is driving your actual screen at its proper
resolution and refresh rate.

**Faster builds, and honest error messages.** Two things were wasting time:

- Every build recompiled the whole kernel from scratch, because nothing was
  being remembered between runs. I turned on the compiler cache that the other
  build lane already used. The kernel still rebuilds fully (that safety rail
  stays — it once caught an image quietly shipping with an old setting), but now
  only the files that actually changed are recompiled.
- When a build failed, the useful error was cut off before anyone could read it,
  so failures were guesswork. I added a small tool that prints just the error,
  the file and the line that broke. First use found the real cause in one line.

**Mobile data — real progress but not done.** I found a working driver for the
missing piece (IPA), written for exactly this chip generation and this kernel
version, and someone has already proven it works on an SDM660 Xiaomi with
internet access. I have ported it into our tree and I am iterating on getting it
to compile — two bugs down, next one building now. This is on a side branch; the
main image is untouched until it builds clean.

---

## 17 December 2026 (evening) — a new flashable image with five more fixes

The recovery zip in the downloads area is rebuilt and now contains everything
found during today's live debugging. Flash it the same way as before
(`adb sideload cheip-os-xiaomi-wayne-0.6.42.zip` from TWRP). I verified each
fix is actually inside the built image, not just in the source.

What is in this build that was not before:

- **The screen shows a login prompt.** Last build left it black because the
  program that draws text was missing. Fixed and confirmed present in the image.
- **Wi-Fi can connect now.** The radio always worked — it can see your
  networks (`Dev Hamid` at full strength, plus 5 GHz). What was broken was the
  helper that manages the connection: it was running in a mode that ignores the
  Wi-Fi chip. Fixed, so Wi-Fi can actually join a network.
- **Wi-Fi knows which channels are legal.** A small database of country rules
  was missing; added it, so the radio respects local channel/power limits
  instead of guessing.
- **Bluetooth works.** The Bluetooth program itself was missing from the build
  (the chip was detected but nothing could use it). Added.
- **The phone now throttles when it gets hot.** This is new: the phone can slow
  its CPU down. It had temperature sensors and warning points at 70 °C, but
  nothing was wired to actually act on them. I connected them, so at 70 °C the
  little cores will now reduce their speed instead of just getting hotter. This
  only became possible once CPU speed control worked, which it now does.
- **The modem service starts itself** instead of relying on a startup system
  the phone does not use.

Still not working, and why:

- **Mobile data (internet over the phone network).** The modem powers up and I
  can read its IMEI, so the modem itself is fine. The piece that carries
  internet traffic (called IPA) has no driver for this chip in the mainline
  kernel at all — not a config problem, a missing driver. This is the one big
  piece left.
- **Camera pictures.** The camera engine runs, but there is no driver for your
  specific camera sensors in the mainline kernel yet.
- **Sound out of the speaker.** The sound card and all its controls are there;
  I could not finish a speaker test before your PC went offline.

---

## 17 December 2026 — it boots, and almost everything works

**The phone now actually starts up and runs — not a black screen, a real
system.** I flashed it and debugged it live over the cable from my machine. Here
is the plain-language state.

**Fixed today — the black screen.** Your phone was not broken. It started up,
the screen hardware was on (the panel was powered, the backlight was on), but
the thing that prints the login text was crashing on startup, so nothing was
ever shown — just black. The reason was silly and real: the system expected one
program to show the text (`agetty`) and that program was not installed; the
phone only had a different one built in. I pointed it at the one it has. The
screen immediately came alive with a login prompt. That fix is now baked into
the build.

**What works now, tested on your phone:**

- **CPU speed control (the big one).** The processor can finally change its own
  speed — from 300 MHz up to 1.82 GHz on the small cores and 2.34 GHz on the big
  ones — and it does, on demand, with the standard `schedutil` governor. I
  watched it move between speeds live. **This was the "ghost" I could not
  prove before.** It is now proven on your hardware. This is the root of the
  heat problem: the phone can slow itself down now.
- **Wi-Fi.** The wireless chip came up, its firmware loaded, and it made a
  `wlan0` interface.
- **Camera engine.** The camera system is running (a `/dev/media0` device with
  19 parts, and 8 video devices). A photo still needs a driver for your specific
  sensor, but the engine underneath is alive.
- **Sound.** The sound card "Xiaomi Mi 6X" is detected.
- **Screen and GPU.** The display controller and GPU both bound; the screen
  draws. One small GPU firmware file is missing (not fatal).
- **Modem — the important surprise.** The modem really powers up: it loads its
  firmware, starts, and I read the phone's real **IMEI**. So the modem works at
  the control level.
- **Temperature sensors** all read sensible values (43–44 °C warm-ish at idle).
- **Storage / filesystem** mounts correctly — the old "didn't mount" problem is
  gone.

**What does not work yet, honestly:**

- **Mobile data (internet over the phone network).** The modem runs and answers
  queries, but the system that carries the actual data traffic (called IPA) has
  no driver in mainline Linux for this chip generation. So: modem yes, data no.
  This is the one genuinely hard piece, unchanged.
- **Bluetooth.** The Bluetooth chip is there and detected, but the program that
  uses it was missing from the build. I added it; it needs the next build to
  take effect.
- A couple of firmware files (GPU + Wi-Fi region table) are missing — small,
  fixable, not blocking.

**In one line:** the phone boots, the screen works, the CPU can control its own
speed (so heat is now addressable), Wi-Fi/camera/sound/modern GPU are alive, and
the modem runs. What is left is mobile *data*, Bluetooth packaging, and a few
firmware files.

---

## 17 December 2026 — the heat problem has a name now, and a candidate fix

**Why the phone runs warm and there is no thermal throttling: the CPU has no
speed control at all.** This was suspected; today it was measured down to the
exact missing pieces, by reading the kernel tree, not guessing:

- The four little CPU cores (and the four big ones) in the phone's hardware
  description have **no table of speeds to choose from** and **no link to a
  clock** — so nothing can ever change their frequency.
- The kernel's standard speed driver for this chip family has **no entry for
  this chip** at all.
- There is **no driver for the chip's CPU clock** ("OSM") in the kernel.

The community patch that fixes all three exists (an open pull request, unchanged
since we last looked). It adds the clock driver, the speed tables, and the
links. There is a **second small patch** that tells the kernel "the phone's
firmware does not set this clock up, so do it yourself" — which is exactly this
phone's situation, and is the difference between the patch doing nothing and it
actually working.

**What I did about it today:** put both patches on a throwaway build branch (the
real one stays clean) and started a cloud build to answer the one question that
does not need the phone — *does the driver even compile on our kernel version?*
If it compiles, the only thing left is a flash, and this phone could finally get
real CPU speed control, which is the root of the heat and the missing thermal
throttling.

---

## 16 December 2026 — the desktop image exists

**The full graphical build now comes out of the cloud build, complete.**

Until today the automated build could only produce the small text-mode image
(115 MB); the graphical one kept dying while it was still collecting the
packages it needs. That is fixed, and the last build produced the whole desktop
image: **360 MB compressed, about 1.3 GB on the phone, with the desktop shell
compiled in.** It is sitting in the pre-release download area next to the boot
image that belongs to it.

What that does and does not mean:

- It means "can we build the desktop" is answered: **yes, it builds**.
- It does **not** mean the phone has run it. Nothing has been flashed. The
  screen, the touch screen, the cable and the kernel are proven on your phone
  from yesterday; the desktop on top of them is not. That is the next test, and
  it needs you and the cable.

**One correction, in plain words.** The summary at the bottom of this page used
to say the camera was unlikely to ever work. That was wrong, and it is fixed
below: the camera is switched *off* in the phone's hardware description, and
turning it on plus a driver for your particular camera sensor is ordinary work.
Sound is the same kind of thing. Mobile data really is the hard one.

---

## 16 December 2026 — the worker lane proves the kernel, and I fixed the bug that was blocking it
The desktop image built and landed in the release (`49690148922`, all green). When
the board's workers started proving the kernel on console (`ui=none`) CI runs,
they hit a bug: the package-folder permission fix only ever ran for the desktop
build, so the console builds died at the very last step with "Permission denied"
on the device package. Fixed — the permission is now set for every build type
(`b842758`). Run 49711145057 was the proof: console build, skipped-shell, device
package `Permission denied` on the same line the shell used to fail on.

**We found out we had been wrong about the camera — in a good way.**

The notes said the camera would never work, because the software to drive it
"does not exist". It does. It has existed since 2020, it is in the kernel we
already build, and the phone's own hardware description already points at it.
What is missing is two lines that turn it on and a driver for the specific
camera sensor in your phone. That is a week of work, not an impossible one.

We corrected two other claims the same way — by opening the actual files instead
of trusting a summary. One of them had us looking at the wrong settings file
entirely. Being wrong in writing is cheap; being wrong in a decision is
expensive, so the correction is written into the notes with the file and line
where you can check it yourself.

**Where your phone's heat actually comes from, in one sentence:** the chip has
sensors that say "too hot, slow down" at 70 °C, but nothing on the CPU side is
listening — because the CPU cannot change its speed yet. The only things that
react are the graphics chip and a safety circuit inside the phone's firmware.

**And a promise written down instead of forgotten:** some features fight each
other — you cannot have two drivers for the same network chip, or two audio
codecs on one sound card. Where that happens, we pick one, say which, and say
what it costs. That list is in [CONFLICTS.md](CONFLICTS.md), and the honest cost
is: no mobile data, no sound, no camera and a warm phone until those specific
pieces land.

The first real desktop image is one fixed permission away from building — the
arm64 build now compiles the shell and only fails on saving the file it made.
That is a one-line fix and it is already in.

## 15 December 2026 — your data survives an install

**Installing Cheip OS no longer touches your photos, apps or messages.**

The old installer put the whole system into the phone's *data* partition, which
is why going back to Android meant formatting it: Android came back to a
partition it could not read and could only offer to erase. The system now goes
into the `system` partition instead — 5.7 GB of the phone that Android used for
its own system image — and `userdata` is left completely alone.

- **Going back to Android is now two flashes, no wipe**: `fastboot flash boot`
  and `fastboot flash system` from the stock ROM, and your data is still there.
- The boot backup the installer makes now survives the install, because it is
  saved on a partition that is no longer erased.
- The installer checks the image fits in `system` *before* writing anything, and
  reads the partition back afterwards to prove a filesystem actually landed
  there instead of trusting that the copy worked.
- The trade-off, plainly: Android's own system image is replaced, so Android
  will not start until you flash the stock system back. Your data is unaffected
  either way.

## 15 December 2026 — it boots

**The phone starts Linux by itself.**

- The screen comes on and shows the boot log — that means the kernel, the
  display and the cable connection all work on real hardware.
- Touch works. The on-screen keyboard runs on it.
- The computer can see the phone over the USB cable.

**One thing went wrong, and it is fixed.** The system image was packed in a
special compressed format meant for a different flashing tool. The installer
copied it as it was, so the phone booted but could not find its own filesystem
and stopped at a rescue prompt. The image is now packed in the plain format,
and the packer refuses to ship the wrong one again.

**Also fixed:** the automated build had started refusing its own saved work
because each build was signing with a different throwaway key. It now uses one
stable key, and it throws away saved work it cannot trust instead of failing.

**Modem: closer than we thought.** Three of the four things that were missing
are already in place — the device tree entry, the firmware loading, and the
helper services. Comparing with the same phone running OpenWrt (where the modem
works) confirmed the approach and caught a trap: without the `rmtfs` service the
modem dies seconds after it starts. We have it.

**Still not working:** Wi-Fi, Bluetooth, sound, camera, sensors, battery
reporting, SIM/modem, and the desktop itself.

---

## Earlier — what was built before the first boot

- The port exists as a proper device folder: build recipe, kernel patches,
  device tree for this exact phone, installer description, documentation.
- Everything builds in the cloud (GitHub Actions) — no toolchain needed on your
  own computer.
- A recovery-flashable zip is produced automatically: it backs up your boot
  partition first, writes the new one, checks it, and only then touches the
  system partition.
- A full desktop build is blocked by a package problem upstream in Alpine
  (hundreds of packages waiting on a library rebuild). The port builds a
  console image instead, which is what a first boot needs anyway.

---

## What this phone will and will not do

Will, once finished: a real Linux desktop on the phone's own screen, Wi-Fi,
Bluetooth, sound, and — if the modem work succeeds — calls and SMS.

Will not, without someone writing a driver for it: **mobile data.** The chip's
data path is an older generation than Linux has support for, and that driver
does not exist in Linux; it would have to be written and ported. This is the one
honest "no" on the list.

The rest are **work, not walls**: the camera is switched off in the phone's
hardware description and needs a driver for the sensor in your unit; sound needs
a small piece of kernel code written for this chip. Both are weeks, not
impossibilities.

CPU frequency scaling does not exist for this chip in Linux yet, so the phone
runs at fixed clocks and will feel warm. That is a kernel project, not a
setting.
## 17 December 2026 — the worker runs are green, the console image builds
The console (no-desktop) build — the one that proves the kernel boots — now
finishes. It used to die at the last second on a file-permission bug; that's
fixed and verified. The modem worker's package builds too, and the phone's
image in the release checks out clean (right board name, matching checksum).
The multiple worker builds no longer trip GitHub's download rate limit
either — the kernel source is now cached between runs.

## 17 December 2026 — the phone can stop disabling its own sleep
Two things changed in the kernel, one visible to you:
- **The "cpuidle off" workaround is gone.** It was there because the phone's
  sleep states used to stall on this board. The device tree now keeps only the
  sleep state that remembers its context, so there is nothing left to stall —
  and the workaround is no longer needed.
- **The battery gauge now has a driver.** That means the phone can report how
  much power it is actually drawing. Until now, the only power number the phone
  could show was the charger's, which is not the same thing.

Both are one firmware update, but they have only been *built*, never *run*. The
first flash is the real test. This is also the first image that boots without
the workaround, so it is the one worth watching on the phone.

## 17 December 2026 — the update that kept not arriving, and why

For a while, every time we changed something on the phone's side, the build
said "success" and the new image did not contain the change. It turned out the
builder keeps a cache and only rebuilds when a version number changes — and
changing the device's files does not change that number. So the builder looked
at the cache, said "already done", and packaged the *old* version. Nothing
failed, so nothing looked wrong.

That is now fixed: the two parts we actually own are always rebuilt. In the
process it also turned out the kernel had been failing to build for a reason
nobody could see, because the cache kept handing back an older kernel instead of
building a new one. It was a compiler error in a part of the kernel that phones
never use (BTF, for tracing tools), and it is now switched off — which also
makes every build a little faster.

One more change that matters for trust: the images we test were a single
"latest" slot that every build overwrote. If two builds ran at once, checking
"the image" could quietly check the wrong one. Each build now keeps its own copy,
so we can always prove which image we actually looked at.

## 17 December 2026 — proof, for the first time

Today's image is the first one where we could show that a change we made is
actually inside it. The check used to be "the build was green"; now it is a
number: the command line the phone boots with no longer contains the switch
that used to turn off its sleep states. Same board, same check, one week ago,
the switch was still there in a build that reported success.

So: the phone's next image genuinely sleeps differently. Whether it *wakes* is
still the open question, and only the phone can answer it.

## 17 December 2026 — the modem app is switched on, and we can show it

The phone's image now contains ModemManager, the program that talks to the
mobile network, and — this is the part that usually goes wrong — it is actually
switched on at boot. Installing a service and forgetting to enable it is a very
common way to end up with a phone that says "no modem found" while the modem is
sitting there powered up.

We know it is switched on because the setup step writes a small note inside the
image, and we read that note back out of the image: the automatic "enable"
command refused, so it made the links by hand and checked them. Everything it
needs (the daemon, its start script, dbus, polkit) is in there.

The phone's next step is to see whether it finds the network. That needs the
phone, not the builder.

## 17 December 2026 — the camera hardware is switched on, honestly short of working

The camera's two pieces of hardware are now enabled in the phone's device
description: the capture engine and the little control bus every camera sensor
sits on. Without the bus, no sensor can be talked to at all, so this was the
necessary first step.

It is not a working camera, and we are not going to pretend it is. The two
sensors this phone has do not have drivers in the mainline kernel yet, and
adding a fake entry for them would just make the system look like it has a
camera while nothing works. So: hardware on, sensor driver still to write. The
next step after that is one captured frame.

## 21 December 2026 - the Skia test needs a code fix, not a file swap

We swapped the interface program for its Skia build on the phone. It starts, but
the screen layer refuses it access, so it falls back to drawing with the CPU -
at this resolution that is unusably slow. The original program was restored
right away (verified running on the GPU). So this one is not the "one root
swap" it looked like: it needs a real fix in the Skia screen code.

Also today: the phone sometimes gets stuck during a restart and works after a
power cycle, sometimes the reverse - it is intermittent, not a rule. Recorded
with the evidence we have; the phone screen is the only place that shows where
it stops, so a photo of a stuck boot is the next clue we need.

## 21 December 2026 - the modem starts, then stops itself

The phone's mobile modem now starts up successfully when the phone boots - the
firmware loads and the modem reports itself running. About two and a half
minutes later it stops with an internal error from its own firmware, and the
network interface behind it stops answering. That means mobile data, calls and
messages still do not work, but the failure is now a specific one inside the
modem, not a missing piece.

## 21 December 2026 - Wi-Fi: it already connects

Wi-Fi on the phone works when the phone starts: it joins the network and gets
an address. Two real problems were found and written down: the phone invents a
random hardware address instead of reading the real one, and switching Wi-Fi
off and on again breaks it until the phone restarts - so leave it alone once
it is up.

## 21 December 2026 - cellular disappears, and its recovery stalls

A fresh read-only check found the modem reporting an internal firmware assertion
about 32 minutes after boot. The kernel noticed the crash and tried to recover,
but a worker got stuck waiting in the IPA data-path cleanup. The modem is now
absent from the phone's modem list, matching the disappearing-cellular symptom.
Wi-Fi is still connected. We did not try sleep while the stuck worker was there,
and did not manually restart the modem. A source check of the exact kernel confirms
that this recovery step uses an unbounded wait for a tagged IPA completion. The
expected completion is emitted only when a valid status packet is received from
the AP command endpoint; the live trace shows the worker remained blocked, but
does not yet show why that status failed to arrive. The modem's original firmware
assertion and the kernel's stuck recovery wait are separate failures. A
source-only review also found that a timeout must abort the remaining recovery
steps: otherwise the code would continue to stop the modem and zero modem-owned
IPA memory without knowing the pipeline had cleared. The reason the expected
completion did not arrive is still unknown, so no code change is being claimed
as a fix yet. We also found an older upstream proposal for a 1-second timeout,
but its maintainer said a timeout needs a safe recovery path because IPA hardware
state may be unclear after expiry; that proposal was dropped after another fix.
It is not evidence that one second is a safe bound here:
https://lists.openwall.net/netdev/2021/10/18/207.

A low-volume diagnostic trace is now staged separately from the kernel patch
series. It caps markers to one per event category during a pipeline-clear attempt
so the trace itself cannot flood logs if the wait stays stuck. It has passed
source patch-application checks but has not been built or run on the phone; this
is evidence collection, not a modem fix.

## 21 December 2026 - CPU speed control is now measured working

The phone's processors no longer just look configured - they were caught
actually changing speed. With the phone's own limits held at the lowest step,
both processor groups stayed at 300 MHz even with four busy loops running. The
moment the limit was released, the big group climbed all the way to 2.34 GHz
while the little group moved to 1.17 GHz, and both dropped back down when the
load stopped. Every one of the 25 big-core speed steps was used during the run,
including the top one. The phone's temperatures during the test were normal
(cpu3 48 C, GPU 47 C), and the test put the phone's own limits back when it
finished.

What this does not cover: the voltages that go with each speed step are still
fixed values copied from the device tree rather than measured, long runs pinned
at the top speed have not been tried, and the 70 C slowdown path is still open.

Raw measurement: `/opt/data/cheip-os-work/t_8ff2141a/dvfs-live-20261221.txt`

## 21 December 2026 - the Skia question is not a file swap, and the notes live in the right folder

Two small corrections today. First, the Skia test: swapping in the Skia build and
forcing its display backend now fails one step later than before. The phone says
"operation not permitted" on `/dev/mem`, which is the phone's memory device, and
giving the desktop user access to that device did not help - the kernel itself
refuses the mapping. So the two "mdp" display backends, which read display
registers straight out of memory, cannot work on this kernel at all; the one that
does work is the normal path, and it runs the GPU. The phone is back on the GPU
renderer and was checked after the change. One untried option remains before
touching the kernel: ask the Skia build for the normal display path instead of
the memory one.

Second, a Waydroid note had been dropped into the POCO F1 folder by mistake -
that phone is someone else's port that ships with cheip-os, not ours. The line is
removed, and the Waydroid page now sits with the Mi 6X, at
`devices/xiaomi-wayne/WAYDROID.md`, with what the kernel already provides
(binder, pressure stall information, memory accounting - all present), which
image to use, and what is still unproven. That page also records the honest state:
Waydroid 1.6.3 is installed but has never been set up on this phone, and no
container has run yet.

## 21 December 2026 - why the Skia test cannot be finished, and the phone is back to normal

We tried the last two simple options for the Skia drawing engine and both are
closed for a clear reason. Asking this version of the program for Skia over the
normal display path is not supported at all - it says so and falls back. The only
Skia path it has reads display registers straight out of memory, and the phone's
kernel refuses that on purpose: the setting `STRICT_DEVMEM` blocks raw memory
access, and it blocks it even for the desktop user. Turning that protection off
would mean rebuilding the kernel with a weaker memory guard on the phone you use
every day, just to compare two drawing engines - a bad trade. So the phone keeps
the working engine (GPU through the normal display path), and the Skia card can
be closed as blocked by design rather than left waiting.

The phone was restored and checked after every one of these tests: the original
program is back, the setting is back, and the log says GPU again.

## 21 December 2026 - what it would really take to get Play Store, and why we are not doing it yet

A research pass answered the question properly. Play services cannot be switched
on by adding files to the image: the missing piece is a compatibility layer built
into the operating system itself, and the people who wrote it only maintain it for
the newest Android version. Our container runs Android 13, and the last
Android 13 version of that layer is a snapshot from 2023 that would have to be
carried forward by hand. The alternative - moving the container to Android 17 -
needs a matching Waydroid patch set that upstream does not publish.

So the honest state is: the Play files we already mirror and ship are real and
verified, but they will not sign in until that layer exists, and building it is a
multi-hour Android build on a very large machine, with Play Integrity checks still
failing afterwards because a container cannot fake hardware attestation. The
report is in `docs/waydroid-gmscompat-feasibility.md`, and the phone-specific page
now links to it. Decision left open on purpose: get ordinary Android apps running
first, then decide whether Play is worth that build.

## 21 December 2026 - the phone's Wi-Fi can see the router but cannot talk to it

This corrects something we said earlier. We had assumed the Wi-Fi problem might
be the router going quiet. It is not. While the phone could not reach anything,
your PC on the same network was downloading files at normal speed - so the router
was fine the whole time.

What the phone shows: it is connected to the Wi-Fi, the signal is good, and it
hears the router's beacons thousands of times. But nothing goes through: it cannot
even reach your PC sitting on the same network, and it has not received a single
data frame from the router since it connected. Power saving was already off.
The evidence points at the phone's own wireless data path after the encryption
handshake, not at the router, not at the address setup.

Practical rule until this is fixed: treat Wi-Fi on this phone as "connected, but
no internet". Do not plan any download on the phone. Also, never switch Wi-Fi off
and on again - the wireless chip only starts once per boot, and after a toggle it
stays dead until the phone is restarted.

For the Android-apps test we worked around it: the two required images are about
one gigabyte in total, they are being downloaded on your PC, and they will be
copied to the phone over the USB cable, which works fine.

## 22 December 2026 - Android apps now start on the phone, and what was killing them

Waydroid (the Android-in-a-box) now boots on the Mi 6X: Android 13 reaches its
"boot finished" flag, the launcher is running, and 94 Android processes are alive
inside it. Getting there needed three fixes, and the last one is the interesting
one.

First, the container's own settings mounted its memory accounting read-only, so
Android could not start its system services. Second, the Android session died
whenever the remote connection that started it went away - it now starts fully
detached. Third, and this is the bug worth telling you about: forty-five seconds
after Android finished booting, the phone's own desktop shell shut it down, saying
graphics memory had dropped to zero.

It had not. The shell assumes the graphics chip has 64 megabytes to work with and
subtracts what the driver reports in use. On this phone's mainline kernel there is
no fixed 64-megabyte reserve - every buffer comes from general memory - so the
driver honestly reported 70 megabytes in use at idle, and 64 minus 70 became
"zero left". The shell has a safety check meant to prevent exactly this false
alarm, but it only works on kernels built with a special option that this one does
not have, so the alarm fired every time. The fix is three lines and is now in
review (PR #1); until a new image ships, a small boot script on the phone sets the
same value the shell already reads, and the phone keeps Android alive.

Where it stands: Android boots and runs, but its system UI shows an
"application not responding" dialog - the next thing to chase. There is also a
storage catch worth knowing: the two Android images take 2.25 GB of a 5.6 GB
system partition, so after boot there is only about half a gigabyte left for
apps. That is enough to prove the thing works, not enough for daily use.

One more finding that explains a mystery from earlier: when the modem crashed, a
single stuck kernel worker froze module loading for the whole phone. That is why
the container's network setup hung and why firewall commands did nothing - the
same root cause as the modem deadlock we have been chasing.

## 22 December 2026 (evening) - Android went from 8 frames to 60 frames a second

Android on the phone had been drawing everything on the processor. The way to see
it: ask Android what it renders with. It answered "SwiftShader" - Google's software
renderer, made for machines without a graphics chip. Our phone has a graphics chip;
Waydroid was simply told not to use it. Two settings in Waydroid's own config said
"use the software one", so we changed them to the GPU and restarted.

The difference, measured the same way before and after: 8 pictures per second
became 60, and the share of frames that arrive late fell from 76% to 5%. Same
launcher, same command, no wishful thinking. Android now draws with the Adreno GPU
the way it should.

Two things still stand between this and "usable".

The first is space. Android's storage is not a separate area - it is the same 5.6
gigabyte system partition the phone boots from, and after the two Android images
about 800 megabytes are left. That is why nothing installs: there is nowhere to put
it. Fixing that means giving Android its own data area, which is a repartitioning
decision, not a setting.

The second is the phone's own interface. The scrambled text you photographed is
ChiepOS's own apps, not Android - we checked, and there is not a single third-party
app inside Android yet. The letters are sharp but land in the wrong places. Capping
and resetting the font cache was already tried once and did not help. So the next
step is the honest one: draw the interface on the processor instead, where there is
nothing to get wrong, and see whether the text comes out clean. That test is running
now - open Settings and the Store app and tell me whether the text is readable.

## 22 December 2026 (night) - the text is readable now; scrolling still stutters

Good news first, and it is the news that matters: with the processor doing the
drawing, the text comes out correctly. That also tells us the two problems are
different problems. On the graphics chip the letters are sharp but land in the wrong
places; on the processor the letters are right but the screen tears when you scroll.

The tearing has a cause I could point at in the code. To save work, the shell keeps
one picture on the screen and tells the display "only this little rectangle changed"
- and then writes into that rectangle while the screen is reading it. On a phone
panel that shows up as exactly what you saw: strips of the old picture mixed into the
new one while scrolling. The same file has a switch that turns that shortcut off and
goes back to drawing into a spare picture and swapping it at the moment the screen
refreshes. I have turned it on and restarted the shell. Please scroll again - if the
stutter is gone, we keep the processor for now and go after the graphics-chip text
bug as a separate, slower job.

About the frame rate: the shell is set to 60 and says so in its log, but the
processor cannot fill a 1080x2160 screen 60 times a second. So the honest answer to
"why is it not 60" is that 60 lives on the graphics chip, and the graphics chip is
where the text is broken. Correct first, then fast.

## 22 December 2026 (late) - Android has real storage now: 807 MB became 48 GB

You said to use the userdata partition for Android's storage and to format it if
needed, so I did. Android's storage was never its own area: it was a folder on the
5.6 gigabyte system partition the phone boots from, with about 800 megabytes left
after the two Android images. That is the whole reason nothing would install.

The userdata partition is 49 gigabytes and was sitting there unused. I formatted
it, mounted it where Android expects its storage, told the container to use it, and
booted Android again. It came up, formatted the space itself, and now reports 48
gigabytes free. The system partition is back to holding only the system, and there
is room for apps.

The other thing you asked for is done too: every fix from tonight is now in the
repository instead of living on one phone. That includes the graphics-chip renderer
that was misplacing text, the Waydroid settings that made Android draw on the
processor, and the storage change above. The project splits device work and
shared-system work into separate pull requests, so it is two: one for the Mi 6X
folder, one for the shell build.

Credit where it is due: the trick of using Skia on the graphics chip, and building
the shell with it, came from the porter of the Redmi 4A. His commits are credited in
both of ours.

Still true: the phone is not a daily driver yet. Next on the list is proving the new
shell build boots and draws correctly, then the long list you gave me - modem, calls,
camera, sensors, deep sleep.


## 22 December 2026 — flashable Sandboxed Play Services packages now exist

There is now a new project: SandboxedPS (`sandboxed-ps-gos`). It builds flashable packages that put Google's official Play apps — Play Store, Google Play Services, and Google Services Framework — onto a custom ROM, packaged the way NikGapps does: a zip you flash.

What you get, per release:
- A flashable recovery zip and a Magisk/KernelSU module zip, for Android 13 through 17 (API 33–37) on 64-bit ARM.
- Every APK is downloaded directly from GrapheneOS's own app repository and checked against its digital fingerprint — nothing is modified or re-signed.
- Each zip carries a manifest listing every version and fingerprint, plus a clear "unofficial — not made by GrapheneOS or Google" notice.

The one hard limit, stated plainly: GrapheneOS's Play works because the whole operating system is built with a hidden compatibility layer (GmsCompat) deep inside it. That layer cannot fit inside a flashable zip — it has to be part of the ROM itself. So this package only works on a custom ROM that already has GmsCompat built in. The installer checks for it and refuses to install otherwise, so it will never silently break your phone.

This is the starting point, not the end: the packages are built automatically on GitHub Actions and published as a release. Whether Play actually starts on your ROM depends on that ROM already shipping GmsCompat.

Read more: https://github.com/DevHamid/sandboxed-ps-gos


## 23 December 2026 — Sandboxed Play: the packages were fine, the installers were not

We finally opened our own released packages instead of trusting that a green
build means a working one. The Google files inside were perfect — all 96 matched
their fingerprints exactly. But the small scripts that put them on the phone had
real faults that would have wasted your time:

- Play Store and Play Services were only half installed. Google splits those two
  into 80 and 14 separate pieces; we only placed the first piece, which by itself
  is exactly the "Play opens and dies" symptom. They now go in as one transaction.
- The Magisk/KernelSU version would have installed nothing, because two parts of
  the script looked in different folders.
- The automatic install at first boot never triggered after a recovery flash.
- Nothing checked whether your phone already had a newer Play, so it would have
  reinstalled for no reason.

Every one of those is now covered by 30 automatic checks that run before a
release is allowed to publish, so they cannot quietly come back.

We also answered the bigger question — can the hidden layer be taken out of a
ready-made system image and dropped into another ROM? No. The part that does the
real work sits in the core of the system, it is signed with a key only that ROM's
builder has, and moving it across simply stops the phone from booting.

What does work: two ready-made system images already contain the layer, and we
confirmed both by reading the images directly — BestGSI 17QPR0 (which ships
without Google apps, so it is the ideal base) and RestlessOS 17.0.0. Flash one of
those, install our package, and Play runs sandboxed.

To check any image yourself, one command now gives a yes or no without unpacking
anything: `./tools/scan-image.sh your-image.img.xz`.

## 24 December 2026 - why the screen still stutters and drops letters, and the fixes lined up for the next build

The phone is alive and was checked properly, without touching its storage. The
short version: the phone is running an **older shell** (0.6.42) that only has the
slow text renderer in it. The newer code already builds the faster, correct-text
renderer (Skia), and the graphics driver on the phone already contains the fix
for letters going missing. Nothing about the CPU or GPU speeds is wrong - both
scale up and down as they should.

So the <30 fps and the missing letters come from the shell build that is on the
phone, not from the phone's hardware or the kernel.

Nine fixes made by Ydnerr for other phones were taken into our tree with their
credit kept. They include: Android dialogs and its keyboard now show on top,
apps installed inside Android show up on the Home screen, shared folders keep
the right owner, the frame-rate counter works on our screen, the notification
light blinks, the player card follows music from other apps, and files can be
sent over Bluetooth.

Next: one single cloud build with all of this together, then the new shell goes
onto the phone and the screen is checked again with the owner's eyes.

## 24 December 2026 - the newer screen program is on the phone; touch is better but not perfect yet

- **The phone now runs the newer screen program with the faster Skia drawing.** The old copy was saved on the phone first, so it can be put back. The phone's own log confirms the new drawing path is active and the screen is set to refresh 60 times a second.
- **Touch feels better, but it is not completely smooth yet.** In the check after the swap the phone logged 5 late-input events, between 21 and 114 milliseconds. That is fewer than before, but the earlier "zero late inputs" claim was too optimistic and is corrected here.
- **Whether the letters still drop has not been checked by your eyes yet.** The different drawing path is running now; the missing-letter check still needs you to look at the Settings pages and tell us what you see. The old program was not removed, so switching back is one step.
- **Android is stopped for now.** Its settings are intact and point at the Android images already on the phone, and the 48 GB storage area has 42.9 GB free.
- **The port is still waiting on the official project.** Pull request #407 is open and mergeable, changes only this phone's folder, and passes the project's folder check. Bringing in the newest fixes from the other porters is in progress and is not merged yet. On our own board, 39 items are done and 36 remain open.

Update later the same day: Android was started again and its screen now draws
through the phone's own graphics chip (freedreno FD512, not the slow software
fallback). Wi-Fi is still disconnected and the microphone is still off; those
stay on the to-do list. The README and the device's public "what works" list
were corrected to match what the phone actually shows today.

Still on 24 December: the phone's build was run with the newest fixes from the other porters folded in (Bluetooth file receiving, better Bluetooth sound routing, browser graphics retry, screen staying on while a video plays). The build first stopped because a compiler was too old for the newest system libraries; the fix from Ydnerr's branch is now in and the build was started again. The official pull request #407 was refreshed and marked ready for the project owner to review. The Kanban board also gained six new blocked cards for work that was missing (Android's graphics library version, a full feature parity test matrix, sensors, vibration and flash, GPS, and one video branch to inspect).

Owner check on 24 December: with the new screen program the animations finally feel smooth (37 to 51 frames per second, processor time 9 to 13 ms per frame), but letters on screen are still scrambled, so the problem was never only the old screen program - it is in the graphics driver's text drawing path. Single-change tests with the driver debug flags are queued as the next worker job.

## 24 December 2026 - a one-tap way to switch the screen off, and a timeout that no longer waits for Android

- **There is now an obvious way to turn the screen off.** Pull the quick settings down and tap the new "Screen off" tile, or the new padlock button at the top of that panel. One tap and the screen goes dark and locks, exactly as if you had pressed the power button - so pressing power again, or the home key, wakes the phone the way it always did.
- **A tap cannot black the screen in the middle of a call.** If a call is up or the phone is ringing, the tile does nothing and says so instead of hiding the call.
- **The screen now turns off after your chosen time even when Android is stuck.** Before, opening an Android app that never finished starting could keep the screen awake for up to eight minutes; now only an Android app that is actually opening keeps it awake.
- **The project's own test run builds again.** One file had two test groups with the same name, which had been failing that run since this morning; it is fixed in the same pull request.
- **Not on your phone yet.** The screen program on the phone was installed before this change, so the tile and the padlock appear after the next build is put on. Nothing on the phone was touched for this work.

Later on 24 December: another batch of fixes from three porters (mas-ony, ariefwijaya and XerlB) was folded in: GPS and modem helper fixes for phones without a SIM, the screen lighting up when the shell starts, a paused song moving to newly connected headphones, and a faster display page-flip path that should help the last small stutters. Everything was taken with original credit via git cherry-pick -x; the merge failed on nothing and the next combined cloud build was started.

Offline check on the same day found the likely real reason letters still break: the Mesa package on the phone (26.3.2) lacks a graphics-driver fix from upstream (MR 45483) that makes Adreno 512 copy buffers properly instead of silently doing nothing; another SDM660 phone (Mi Pad 4) confirmed that fix works. A task was queued to build a patched Mesa package in the cloud, and the simpler debug-flag experiment (noblit) stays queued for the phone.
