## 2 January 2027 — the flashable zip of 0.6.51 is ready

`cheip-os-xiaomi-wayne-0.6.51.zip` is in the "wayne-rom" release (516 MB, sha256
5caef7ab…). It is the same build as the image announced earlier, packed for
flashing from recovery with `adb sideload`; it writes boot and system and leaves
the phone's data alone.

## 2 January 2027 — the 0.6.51 image is built

The image with all of today's fixes finished building (run 53274715338, 4 h 41
m). It is in the "ports" release: `xiaomi-wayne-boot.img` and
`xiaomi-wayne.img.xz` (plus their sha256 file). It has not been flashed to the
phone yet — that is the next step.

## 2 January 2027 — the camera package download was blocked, not broken

After the signing fix the build got further and stopped on the camera library:
its source download from the camera project's site came back as a "not a robot"
web page instead of the archive, and the build had been trusting it because it
re-calculated the checksum itself. The branch no longer re-calculates that
package's checksums (the correct ones are pinned in the repo), the archive is
now mirrored next to the kernel archive in our own release, and the build
checks it against the pinned checksum before using it.

## 2 January 2027 — image build blocked by a wrong signing key

The image build on the 0.6.51 branch failed after the packages compiled: the
branch was signing new packages with one key while telling the phone software
to trust a different one, so every package was rejected and the build stopped.
The branch now carries the same key the phone already trusts (the same fix as
on the 0.6.48 branch); the build is running again.

## 2 January 2027 — the waiting for the screen is fixed; now the drawing itself

Measured on the phone: the pause while the new picture waits for the screen
takes 0.4 ms per frame — basically nothing. The 18-23 ms that keeps the
quick-settings sheet around 40 fps is the drawing of the picture itself.

Two things were wrong in the code that draws it, both now fixed and waiting
for the next image:

- The home screen was redrawn from scratch on every frame while the
  quick-settings sheet slid over it. Its "remember this picture" setting was
  written so that it could never switch on. It now switches on when the
  sheet is moving, so the home is drawn once and reused.
- The camera's tuning files were missing two settings the camera software
  asks for, which is why the log kept complaining about colour gains and
  colour correction. Those settings are now in the files. This stops the
  complaints; whether the photos come out with proper colour still has to be
  checked on the phone.

The new build also reports, in the frame statistics, how much of the screen
was redrawn each frame and which EGL features this phone's driver offers, so
the next round can target the real cost instead of guessing.

## 2 January 2027 — measured: the frame loop is faster, not yet steady 60

The new shell from the 0.6.51 branch was installed on the phone without
flashing the image and measured against the old path on the same phone, same
animation. The median frame went from 33.1 ms (two screen refreshes) to
16.7 ms (one), and the share of frames that missed a refresh fell from 55 %
to 14-20 %. Average rate in the quick-settings animation is 38-44 fps: about
half the frames still skip one refresh, so the graphics work is next.

## 2 January 2027 — Bluetooth boot and saved toggle agree

The boot hook used to unblock Bluetooth and then the shell re-applied "off"
from the saved toggle a moment later, leaving the adapter soft-blocked. The
hook now reads the saved toggle and only unblocks when Bluetooth was left on
(or never toggled). Turning Bluetooth on once in the quick settings keeps it
on across reboots.

## 2 January 2027 — next test image: 0.6.51 base and a faster frame loop

The integration branch now sits on ChiepOS 0.6.51 (upstream round-0650) and
adds the split-out fixes: the data-up path with an APN guard (the shell only
replaces the mobile-data APN on a profile it created and nobody edited since),
the Skia partial-rendering change, and the wayne Wi-Fi MAC hook.

The graphics complaint (about 35 fps, frame every 28.5 ms) was traced by
arithmetic to the order of the waits: the shell waited for the GPU to finish
each frame before letting the CPU start the next one (12.5 ms CPU + ~16 ms
GPU wait). A new deferred-present path lets the CPU draw the next frame while
the GPU finishes the current one; it is enabled only for wayne and still needs
a build and a phone measurement before it counts as fixed.

# What's new — Cheip OS on the Xiaomi Mi 6X

Plain language, newest first. The technical record with run numbers and
measurements is in [PROGRESS.md](PROGRESS.md); this file is for whoever owns
the phone.

## 1 January 2027 - Bluetooth works when the switch is on; frames now read 11 ms of work for a 27 ms frame

- The Bluetooth radio was off because the phone's saved switch for it is
  "off" (`t_bt=0`), and the shell re-applies that at start, overriding the
  boot-time unblock. Turning it on through the helper (what the switch does)
  brought it up immediately: unblocked, powered, adapter UP at the same
  address. No radio fault — the switch state is what keeps it off.
- The shell's frame file on the phone reads `cpu 11.3 ms, interval 27.1 ms`
  (about 37 fps) with the GPU Skia renderer and partial rendering enabled.

## 1 January 2027 - camera: what the phone's own log says about the grainy / black-and-white photos

- The camera runs through the software image pipeline: the sensor data is
  debayered in software at about 28 ms per frame (the same cost as the slow
  frames), and the colour balancing (auto white balance) is only the simplest
  "grey world" mode, with no gains curve and no colour-correction offsets in
  the tuning files — the phone log warns about both.
- The photos taken today were measured: one is neutral grey (104/104/98 per
  channel, i.e. no colour at all), another is strongly green (75/127/75). So
  "grainy and black-and-white" is confirmed, and the next fix belongs in the
  camera tuning / software ISP, not in the JPEG saver.

## 1 January 2027 - the phone had lost its mobile signal and the self-repair skipped it

- Mobile data and the SIM were really down after the last start: the modem
  manager had given up on the SIM ("SIM missing") even though both cards were
  in and the modem could see them.
- The boot-time repair is meant to put the modem's SIM session back, but a
  small bug in it read "session doesn't exist" as if it said "slot t exist",
  decided everything was fine, and skipped the repair. Restarting the modem
  manager by hand brought the phone back: registered on the network
  (TELKOMSEL, signal 68) with its SIM.
- The repair script is fixed: it only believes a session when it reads a real
  slot number, picks the card that is ready first, reads the session back, and
  retries the modem manager once if it is still stuck.

## 31 December 2026 - Wi-Fi: the phone was getting a new MAC address on every boot; the fix is in

`wlan0` was showing a different MAC address every time the phone started
(`1e:91:95:56:ba:8a` one boot, something else the next), because the device
tree never told the Wi-Fi driver which address to use. The driver logs
"invalid MAC address; choosing random" and invents one — which breaks DHCP
leases, MAC-filtered routers and anything that expects the phone's real
address. The board's real MAC (`94:87:e0:43:64:e3`) is now given to the driver
at boot via a kernel patch.

Also, saved Wi-Fi passwords no longer vanish when the system partition is
reflashed: the connection store now lives on the userdata partition.

Neither is verified on hardware yet — the phone was read-only this session, so
a real connect (which needs a password) wasn't attempted. Needs one boot plus
one connect.

## 31 December 2026 - microphone: found why the mic records silence; the fix is in

The phone's microphone never recorded anything — audio apps got a silent file,
even though the speaker worked. We found the reason: the sound chip's internal
mic amplifier circuit never gets its "bias" power. A microphone needs a small
voltage across it to work; on this phone that voltage is supposed to come from
a resistor built into the audio chip, but the chip's software never switched
that resistor on, so the mic was left "listening" but unpowered — it picked up
nothing but background noise.

The fix is a small change to the audio chip's driver so that whenever the mic
is being recorded, its bias resistor is switched on. This only affects the
recording path; the speaker, earpiece and headphones are untouched. The change
is written and verified to apply cleanly, but it needs a new system image to
be built and flashed before the mic can be tested — we could not test
recording from this session, because testing requires flashing the phone
(and the recording test needs the owner to speak into the mic).
## 31 December 2026 - Bluetooth was left off after every boot; now the phone unblocks it

The Bluetooth radio was coming up "soft-blocked" at every boot and nothing
cleared it, so the phone could not find or be found by other Bluetooth devices
until someone toggled it by hand (this is the "Bluetooth does not work" report).
The boot script that gives this phone its own stable Bluetooth address now also
unblocks the radio first, so Bluetooth comes up on (with the right address)
right after boot instead of staying off. The on-phone proof is the next boot:
the radio must show "not blocked" and "UP RUNNING".

## 30 December 2026 (4) - SIM bug: the phone now keeps both SIMs alive, and heals itself

The "SIM 1 - no card found / SIM 2 - no registration" bug is gone at the root:
the modem was losing the SIM setup that the software must re-apply after every
boot (an unclean shutdown could wipe it, and nothing put it back). The phone now
runs a self-heal at every boot: it checks whether the modem still has a working
SIM session and, if not, re-creates it and restarts the modem manager, then
confirms the phone re-registers on LTE. It does nothing when everything is
already fine, and it only ever acts once per boot.

We also proved the modem itself genuinely supports both SIM cards at once — it
can hold a session for SIM 1 and SIM 2 at the same time, and the second card's
SIM app goes from "detected" to "ready". So the hardware is capable of DSDS;
what still needs work is getting the phone's software to *show* and *use* the
second card (that is a separate follow-up). The switch helper that picks which
SIM is active had a broken parser that made its read-only "status" command fail;
that is fixed and now prints both cards correctly.

As a safety net, the modem's own state partitions (SIM provisioning, settings,
persistent data) were backed up before the first write, so any experiment can
be rolled back.

## 30 December 2026 (5) - camera: the dark/grainy/black-and-white photos should get bright and colored

Your photos were very dark, grainy and looked black-and-white. The reason is
found: the phone's camera software has no entry for the two Sony sensors in it
(the 12 MP main lens and the two 20 MP ones), so its automatic brightness
control could not actually set the sensor gain — it asked for 2x brightness but
wrote a value the sensor reads as about 1x, so the picture stayed dark and the
noise washed the color out. The camera app itself is fine; the fix is a
camera-software package for this phone that teaches it the two sensors' gain
curves and their color-correcting tables (the main lens already got its color
table in the previous step).

After this builds and you flash it: the camera preview and saved photos should
be much brighter and colored, and these three lines should no longer appear in
the phone's log: "Failed to create camera sensor helper for imx486/imx376",
"No static properties available for 'imx486'/'imx376'", and "Configuration file
'imx486.yaml' not found". If photos still look off, say what color the main
lens leans toward — that is the next fix (a measured color table).


## 30 December 2026 (3) - camera: the flip is fixed, and the main lens gets its colors

The camera preview and photos used to come out upside down: the phone's
device tree says every sensor is mounted turned 270°, and the camera app was
turning them the wrong way around. The device now tells the camera app to add
180° to the turn, which puts every picture upright — both rear lenses and the
front one (the front view stays mirrored in the preview like a normal selfie
camera, and the photo itself is not mirrored). This was already in the image
you have; it needed the log to prove the phone really was running the
unflipped code.

The "quality is bad" part has one concrete cause: the **rear main lens** (the
12 MP one, the default when you open the camera) had no color correction at
all. The camera's software image processor applies a color-correction matrix
per sensor, but there was no tuning file for this sensor, so it fell back to
a blank profile — colors came out washed out with a cast. The two 20 MP
sensors already had their tuning files. The device now ships the missing
tuning file for the main sensor too, so all three lenses are treated the
same way. Heads-up: the color matrix in it is a good starting point, not a
measurement — if the main lens looks off-color after the next flash, say so
and it gets measured on a color checker next.

---

## 30 December 2026 - Wi-Fi and Bluetooth survive an update flash

A "dirty" flash (sideloading the new system image over the old one) used to wipe the
phone's settings that live on the system partition: after every flash the Wi-Fi
password had to be typed again and paired Bluetooth devices were forgotten.
The home folder was already safe on the big storage partition; now the saved
Wi-Fi networks and the Bluetooth pairings live there too. At every boot the
phone puts them back where the system looks for them, so after a flash the
Wi-Fi reconnects on its own and Bluetooth devices stay paired. If anything goes
wrong doing that, the phone simply falls back to its normal behaviour and asks
for the Wi-Fi password once — nothing else changes.

---

## 30 December 2026 (2) - mobile data: the real cause found; sleep made reachable

- **Mobile data**: the modem was not refusing data - the system that manages
  the modem (ModemManager) was asking for a kind of data channel
  ("multiplexed") that this phone's modem firmware does not accept. On the old
  setup the same modem worked because the channel was requested the plain way.
  A device-scoped ModemManager patch now asks for the plain channel. There is
  a one-line test on the phone (`mmcli ... multiplex=disabled`) that can
  confirm it before the next image is built.
- **Sleep**: the phone never even tried to sleep because the interface was
  waiting for a sleep helper this device did not ship. That helper is added
  now and it asks for the light sleep state the kernel offers (s2idle), with
  an alarm to wake up again; a diagnostic tool reports whether a cycle really
  happened. Real deep sleep is a separate kernel task.

---

## 30 December 2026 - the next update: Bluetooth fix, camera turn, smoother interface, mobile-data groundwork

This round is five fixes for what you reported on 0.6.47. They are in the
tree now and get built together as the next image.

- **Bluetooth**: the phone was announcing itself as an audio device (a TWS /
  headset) because the audio daemon was started with a "be a speaker" profile.
  It now only sends audio to your headphones and keeps file transfer, so
  other phones see a phone.
- **Camera**: pictures came out upside down; the phone now turns them the
  right way, and a photo uses the full size the camera actually delivers
  instead of silently dropping to half. Colours and corners are still limited
  by the software camera processor (no colour calibration yet).
- **Smoothness**: the interface was repainting the whole 1080x2160 screen
  every frame at about 24-30 fps. It now repaints only what changed, which is
  the route to the panel's 60 fps. Also, one accidental restart no longer
  drops the interface to the slow FemtoVG renderer for the rest of the boot.
- **Protect battery** was tested for real: at limit 95 the phone stopped
  charging (current went negative); setting the limit to 100 made it charge
  again; back to 95 works.
- **Mobile data**: the connection profile had a placeholder APN ("internet")
  instead of your SIM's own APN, and it never got fixed once created. That is
  corrected now. Starting the data call is still refused by the modem (it
  answers "no service" to the request the system sends), so mobile data is
  not working yet; the next step is to ask the modem for IPv4 only and read
  its answer. The SIM screen also no longer says "No SIM card found" while
  the modem is simply searching for the network.

---

## 29 December 2026 - the next update (0.6.47) is being built with all the fixes

The last update still showed old screens because the builder reused an old copy
of the interface; that is fixed now, and this build really carries the new one.
While building it I also fixed a build-only problem in the graphics library
settings (it wanted Rust on the build machine); the image is rebuilding now.

What 0.6.47 brings, on top of what you already have: rear flashlight from the
quick button too, working hotspot switch, Bluetooth file send and receive,
both SIM rows plus a "Use SIM 1/2 for calls & data" button (tested on the phone
in both directions), the camera helper (`libcamera-gstreamer`) and more memory
for full-size photos, and a quieter charger log. The smoothness/60 fps work is
the next item after this update is verified.

## 29 December 2026 - the second SIM can now be chosen for calls and data

The phone's modem sees both SIM cards, but the system that manages mobile
connections only ever exposes the first one, because this modem's firmware
rejects the command it uses to list slots. We checked the alternative the
firmware does accept - moving the "active SIM" to the other card - and the same
modem already proved it works and is reversible.

This fix adds a "Use SIM 1/2 for calls & data" button under Settings > Network
& internet, so you can pick which SIM carries calls, messages and mobile data.
The switch was tested on the phone in both directions (SIM 1 to SIM 2 and back) and the modem re-registered on the network each time; no reboot needed. Both SIMs cannot
be on two networks at the same time on this firmware; the second SIM's signal
bars are only an indicator until you switch to it.

## 29 December 2026 - the camera gets its picture-taking element, and room for full-size photos

The camera app uses a small helper ("element") from the GStreamer media
framework to talk to the phone's three cameras. That helper was never put
into this phone's software image, so the camera app reported "element
libcamerasrc missing" and could not open a camera at all. This fix adds the
helper package (`libcamera-gstreamer`) to the phone's package list — the same
thing the other Cheip OS phones already have.

The camera itself was tested live on the phone: it lists all three sensors
(the rear main 12 MP IMX486 and the two IMX376), and a real picture was taken
through it at 1280x960. Full-size (12 MP) pictures need a bigger chunk of
contiguous memory than the phone was reserving — the image reserved 32 MB and
a full-size photo needs about 50 MB just for one frame. This fix raises that
reservation to 256 MB (the phone has 4 GB), so full-size photos and videos
have room.

Waiting on the next image build to confirm on the phone.

## 29 December 2026 - why the update still felt old, and the phone data question

I found the reason several of the new features did not appear after the last
flash: the build reused an old copy of the on-screen app (the shell) from
26 December, because its version number had not changed between builds. The
kernel and device files were new, but the interface was the old one. That is
why the hotspot switch still showed the old message, the flashlight still lit
the front light, Bluetooth file sending was missing, and the second SIM row
did not show. The build has been fixed so the next update really carries all of
those. I also fixed the quick flashlight button, which had its own separate
copy of the "front LED first" bug.

About the phone data being reset: the previous version stored your home folder
on the system partition, and a recovery flash replaces that partition - like
flashing a new ROM over the old one. This version moves home to the 48 GB
userdata partition (that is why storage now reads 49 GB). From the next flash
on, your files, settings and SSH key will stay. You will need to add the SSH
key once more for this build.

Charging: while the phone is plugged into the computer's USB port it is limited
to slow USB charging on purpose (the port is too weak); the fast-charge settings
are in this build, and we still need one test on the wall charger to confirm the
phone steps up to the fast voltage. I also removed a charging log message that
was being written every 30 seconds.

Camera: the phone sees all three cameras now; the missing piece is a software
camera plugin that the distribution does not ship yet, and that fix is being
worked on. Dual SIM: the modem can switch the active SIM, and that switch is
being added to the phone interface.

## 28 December 2026 - the graphics chip gets its missing start-up file

The phone's graphics chip (the Adreno GPU) starts a tiny helper program
called the "zap shader" before it can draw. The software image that came with
the 0.6.46 build was missing that helper file, so the graphics chip refused to
start and the screen was redrawn by a slower fallback - the interface ran at
about 24 frames per second.

The file existed in the wrong folder, where the phone never looks. This fix
puts the correct file (taken from the phone maker's own vendor software, from
a pinned, checksum-verified copy) into the folder the graphics driver reads,
and also packs it into the early boot image so it is there when the chip asks
for it. The same repair worked on an earlier build before it was lost during
a history cleanup; this restores it, checked byte-for-byte against that
working copy. Waiting on the next image build to confirm on the phone.

## 27 December 2026 - the automatic image builder had a broken bookmark

The cloud builder was told to use one exact copy of the Linux distro it builds on, and that copy has since been removed from the internet, so the build stopped before it started. I pointed it at the current copy and checked that the phone's two boot-time fixes still fit it before pushing.



## 27 December 2026 — why the USB-C socket has no type information to read

The phone's Type-C driver is compiled into the kernel and loaded, but it has no
entry for the PM660 chip, so it never starts. The chip's cable detection is done
inside the charger instead, which is why the socket charges and passes data but
cannot report which way round the cable is, or how much current was negotiated
beyond the charger's own `usb_type` field. A driver for this chip was sent
upstream for review in September and is still being worked on, and there is a
draft in the SDM660 kernel project too.

Nothing on the phone was changed: the kernel configuration was already correct,
and a device-tree entry alone cannot make an unmatched driver load.

## 27 December 2026 — the flash-light patch was already fixed in the main line

The camera flash (torch) patch was reported stale because a later change added
a new CPU clock block where it expected the end of the phone's description
file. That repair was already merged on the main line two days earlier (the
commit that repaired the kernel patch chain, PR #62), which moved the flash
block below the new CPU clock block. I re-checked the whole numbered patch set
from the unmodified base: all 18 patches in the 0001–0018 range apply in order
without errors. Nothing was changed and nothing was flashed; the phone was not
touched.
## 27 December 2026 — a Wi-Fi address that stays the same

The Wi-Fi chip was given a fresh random address on every boot, so the router
saw the phone as a new device each time. The phone's real address is stored
with the modem; it is now written into the kernel's hardware description for
this phone (`94:87:e0:43:64:e3`), so `wlan0` comes up with the same address
every time. The value is specific to this handset — a phone built from the
same image would need its own. Waiting for the next image build to test.

## 27 December 2026 — what a full check of the phone found

One pass over the handset, and each check came back with a definite answer.

- **Video plays on the dedicated hardware.** The decoder is `/dev/video7` and
  the encoder `/dev/video6`. A clip played at 27.9 frames per second in
  clock-synced `gst-play` and decoded at 337 frames per second with
  `ffmpeg h264_v4l2m2m`; 699 hardware interrupts were counted.

- **The cause of the garbled letters is named.** The phone draws with the
  `linuxkms-femtovg` renderer. The garbled text is linked to the A512 blitter
  silently dropping a `CP_BLIT BLIT_OP_COPY` operation. The Mesa package on the
  phone (26.3.3-r100) carries upstream fix MR 45483.

- **Touch delay is 29 ms at the median.** Touch input and the GPU flush share
  one calloop event loop, so a touch waits for the current frame to finish.

- **The black screen after a reboot was a permissions bug.** The
  `/sys/class/graphics/fb0/blank` file was `root:root 0644`; the udev rule fix
  is in merged PR #104.

- **The modem fails gate 3.** ModemManager reports
  `Failed to find a net port in the QMI modem`. The SIM is readable on both
  slots, and the modem was sitting in `shutting-down`.

- **GPS opens a session but reports nothing.** The LOC session starts, with no
  position and no satellite (SV) reports.

- **Sleep is still untested.** Writing the suspend trigger needs root, and the
  suspend counter still reads `success=0`.

- **Vibration is proven working.** It appears as `event4` (`spmi_haptics`), and
  the accelerometer recorded the swing.

- **The IPA register write needs no change.** The `CNFG_BITS ~BIT(11)` write was
  verified correct against upstream `ipa2` v4, and patch 0014 skips it for
  2.6L.

- **Android apps are parked.** Upstream is removing Waydroid.

---

## 27 December 2026 — a checklist so each test of the garbled letters means something

The letters on the phone still garble. Testing guesses one after another only
helps if each test changes **one** thing, so there is now a fixed checklist of
six runs (text size 2x, 3x, a fractional size, a single fallback font, the
second renderer, and the patched version of it) plus the three control runs that
tell the three remaining causes apart: a panel that scans a half-drawn frame, a
graphics-driver upload bug, or a glyph cache that fills up over time.

A helper script does the mechanical part on the phone: it changes the one
setting, restarts the interface, proves the change actually reached the running
program, notes which build and driver are installed, and writes one line per
run to a log. It can put everything back the way it was. Two things came out of
reading the code while preparing it: the phone's normal text size already is 3x
(so "3x" is a control, not a variable), and a single fallback font cannot change
the normal labels because the interface names its own font — it can only fill
in the few symbols (the Calculator delete key, the alarm bell, the recording
dot) that the included font does not contain.

None of it has been run yet: the link to the phone's helper computer was down.

## 26 December 2026 — the CPU now obeys the requested speed (it never did)

The two processor clusters ignored the frequency the system asked for. A direct
measurement showed both stuck on the speed they booted with: the little cluster at
~1.38 GHz and the big cluster at ~0.6 GHz, whether the system asked for the floor
or the top speed. Neither speed is a real frequency the hardware knows, so the
frequency control was doing nothing.

The reason is the sequencer that actually changes the CPU clock — a small state
machine in the clock hardware — never got a clock to run on. On this phone the
TrustZone normally sets that up, and this build deliberately has no TrustZone, so
nothing did. A new kernel change maps the clock hardware and gives the sequencer its
200 MHz clock before any processor is enabled. If the boot already set it up, the
change does nothing, so the next boot's kernel log tells us the truth either way.

## 26 December 2026 — one command that says whether the modem and mobile data are really there

The modem can look alive and still be unable to send anything: the phone lists
it, the messages go out, and no data moves. Worse, the other way round is just as
easy to miss — every tool says "fine" while the part that carries the packets is
missing.

There is now one command that checks the whole chain in a fixed order: the
kernel was built with the modem driver, the phone's hardware description has the
modem and the data block, the firmware is where the modem looks for it, the
modem is running, the services it needs are up, the modem answers, the data
driver loaded and made its network interface, and ModemManager accepted it.
A second form of the command also opens a mobile-data connection, sends twenty
packets and counts what left and what came back.

It prints one verdict per step and a final code, so "it said OK" cannot be
mistaken for "it works": there is a separate code for the silent case where a
command succeeded and nothing actually moved. It refuses to load a driver built
for a different kernel, and it writes nothing outside the phone's temporary
directory.

This has not been run on the phone yet. The plan that comes with it explains
what every result means — including the results that look like nothing at all.

## 26 December 2026 - one check for everything the next flash has to prove

The next build carries nine separate changes at once: the boot fixes, the sound
routing, the Bluetooth name, the microphone analysis, the screen fix, the CPU
speed work, the sleep test, the alarm that lets the sleep test wake itself, and
the video check. Testing them one by one is how a
problem hides — every piece can look fine on its own while the phone is actually
running a different image from the one just flashed.

So there is now a single command that checks all of it, in one fixed order, and
prints one verdict per item:

- **It starts with the boot itself.** Which kernel line the phone booted with,
  and the little "stage" messages the boot system now stamps at every step — so a
  phone that stops halfway says where it stopped instead of just showing a black
  screen.
- **Then sound out and sound in.** It switches the speaker on, plays a short
  tone, then switches the recording lane on and confirms the speaker stayed on.
  That last part is the fix from earlier today: before it, turning the microphone
  on turned the speaker off.
- **Then the microphone level.** It records two seconds and measures the numbers,
  so "the recording lane works but the microphone itself is silent" is a
  separate, visible result instead of a guess.
- **Then the modem, the Bluetooth name, the CPU speed and the sleep test**, each
  with the exact value it expects — the Bluetooth name is the one this phone
  derives for itself, and the CPU check does not trust what the phone *says* its
  speed is, it times a fixed piece of work to see whether the speed actually
  changed.
- **Then the video decoder and the touchscreen.** For the video it says plainly
  whether the decoder chip did the work or the processor did. For the touchscreen
  it asks you to touch the screen and confirms the events arrived.

Each item is one of four things: fine, broken (which counts), "not fixed yet"
(the microphone bias and mobile data, which this build does not promise), or
"could not be tested here". The number the command returns is the number of
broken items, so zero means everything this build promised is working.

**Not tested on the phone yet** — the handset was not connected while this was
written. What was tested is the checking itself: the measurement code, the
parsing, and every path a fake phone can produce. That is how two false results
were caught and fixed before they could ever be reported as real ones.

## 26 December 2026 - the boot settings now target the right system (and stay there)

- **The boot-settings build failed again - this time for a clear reason.** The boot system on the build server is a *different* one than we fitted the changes to last time: there are two branches and the server uses the other one. The two small changes were re-fitted to the right branch.
- **The changes are still just two.** The third (the label fallback that got the phone booting on the 26th) is built into the boot system itself, so only the no-hang probe settings and the boot markers are ours.
- **The build server no longer moves the target.** We told it to keep using exactly the boot system version we fitted the changes to, so the next build can't quietly miss it while upstream changes underneath.
- **A new build runs next** to make the phone image with the correctly-fitted boot settings.
## 26 December 2026 - the boot settings are back in step with the system

- **The last build had one honest failure.** It stopped before the phone image was made, because the boot system (the part that starts the phone) has grown a new way of working and our three small changes no longer matched it. Nothing broke - the build is set up to refuse a half-fitted change rather than make a phone that quietly misses it.
- **The three changes were re-fitted to the new boot system.** The first keeps every disk probe from waiting forever, the second stamps the boot with a marker at every step so we can see where it got to, and the third turned out to be already built into the boot system now - the label-based fallback that got the phone booting on the 26th is part of the system itself, so our copy of it was removed rather than kept twice.
- **A new build is running now.** It makes the phone image again, this time with the re-fitted changes. It is the one we were waiting for before trying the modem, the microphone fix, the audio route and the Bluetooth address on the phone.
## 26 December 2026 — a video-playback check, ready for the next boot

The phone has a dedicated video decoder chip. It is wired up in the kernel, but
nothing has ever asked it to decode a frame, so nobody knows yet whether it
works — or whether video plays on the processor instead, which looks identical
from the outside.

This run wrote the check for that, ready to run after the next flash: one script
that reports what the decoder chip is doing (power, clocks, firmware, the video
device it offers), then plays a short test clip and says plainly whether the
chip did the work or the processor did. It also measures how many frames per
second come out, and compares that with the processor alone. The result fits in
one line, e.g. `RESULT node=/dev/video6 frames=60 fps_v4l2m2m=… irq_delta=…`,
and the full report is a text file on the phone.

**Not tested on the phone yet** — the handset was not connected while this was
written. If the chip turns out to be missing its firmware file, the report says
so in as many words instead of leaving a silent failure.

## 26 December 2026 — sound out and sound in no longer fight over one lane

The sound system has two lanes: one carries sound out, one carries sound in. The startup
script was sending the microphone down the *output* lane, and a lane can only carry one
thing at a time — so switching the mic on switched the speaker off. That is how the phone
ends up silent after boot.

I moved the microphone to its own lane (the second one, which the general audio config
already used) and made the script switch the speaker back on at the very end, so the order
can never leave you with no sound.

Tested on the phone: started with the speaker switched off, ran the corrected script, and it
ended with the speaker on and a tone playing — and the recording lane opened and wrote a
file. The microphone still records silence, because that is a separate problem on the
analog side; that is the next audio task.

---

## 26 December 2026 — the microphone: we now know exactly what is wrong with it

The microphone still records silence, but this run turned a vague "it doesn't work" into
a precise answer, measured on the phone.

- The phone's audio chip **is** listening and **is** measuring. A 3-second recording gave
  144,000 samples with 171 different values — a real (very quiet) hiss, not a frozen
  stream of zeros. So the recording path itself is fine.
- The audio chip **is** switching on the microphone's power supply while recording.
- The audio chip is **not** switching on the part that actually feeds power *into* the
  microphone — the tiny bias resistor. The phone sends voltage to the mic's power rail,
  but never through the mic. Result: a mic that is "powered" on paper and dead in
  practice, which is exactly the faint hiss we measured.
- I also tested all three microphone inputs the chip has, and the digital-microphone
  option. All three analog inputs gave the same hiss, and the digital option gave
  perfect silence — so this phone uses an analog mic and the problem is the same
  everywhere.

Nothing about the kernel driver is broken or customised — it matches upstream exactly, and
the device-tree wiring is correct.

Next: read the microphone wiring out of Xiaomi's own boot image (the authoritative
description of this board), then test two small fixes in the next build — one line
removing an inherited setting from the Mi A2, and one that explicitly connects the mic to
its bias resistor. Both are judged by measuring the recording again, not by ear.

Sound output was restored and verified after all this testing, so the phone is still
usable.

---

## 26 December 2026 — Bluetooth stopped lying about its name, and found your band

Every Mi 6X running this system used to introduce itself with the *same* made-up
Bluetooth address (`02:00:5D:5E:9C:D2`), because this phone's real factory address isn't
stored anywhere on it — I had it checked piece by piece, and the place it normally lives
is empty.

So the phone now builds its own permanent address from two things that never change on
your handset: the serial number of its storage chip, and its system identity file. It is
marked honestly as a locally-made address (never presented as a factory one), and it is
re-applied on every boot.

Result: the phone now reports `0A:84:40:2D:2B:75`, and a scan immediately found your
**Xiaomi Band 9** and another device nearby. Bluetooth has something to pair with now.

---

## 26 December 2026 — why the phone stopped at a text screen, and what it will take to fix it

- **What was happening:** the phone showed the postmarketOS "debug shell" — a black
  text screen instead of your home screen. That screen is the emergency console the
  installer drops into when it cannot find the operating system on the disk.
- **Why:** the phone's storage holds two things that must belong together: a small
  "starter" image that gets the phone going, and the operating system itself. Each
  build stamps both with the same serial number (a UUID). This time only the starter
  image was updated, from a newer build, while the operating system on the disk stayed
  from an older build. So the starter went looking for serial `d8222616…` and found
  `70fc6b79…`, and gave up. It is not a hardware fault and nothing is corrupted.
- **The proof:** from the emergency console we could open the operating system by hand —
  it mounted immediately and showed a complete system (`bin`, `etc`, `home`, and so on).
  Only the "which serial number are you" question was failing.
- **What it means for you:** nothing was wiped. Your personal files live inside the
  system partition on this OS, so the tempting fix — re-flashing the operating system
  image — would roll your files back to December 22. There is a gentler fix that just
  corrects the serial numbers in place and keeps everything.
- **What I need from you:** plug the phone back into the PC. The cable is currently
  serving your other phone (the ImmortalWrt one, `192.168.1.x`), and I will not touch
  that device. With our phone back on the cable I can fix it in about a minute, without
  a re-flash.
- **So it cannot happen again:** the build is being hardened so that when the serial
  number does not match, it falls back to the volume's name (`pmOS_root`) and boots
  anyway, with a warning in the log. And the rule is now written down: the starter image
  and the operating system are installed together, never one without the other.

---

## 25 December 2026 — touch works again, and we finally know why it still feels slow

- **What was done:** the phone was measured properly instead of guessed at. The
  touch panel is fine: the system sees it as a normal direct-touch screen, and it
  really is interrupting — about four times a second while nobody is touching, which
  is normal idle chatter and was never the problem. The real message is in the
  shell's own log: 87 times it admitted it was **late** reading the touch stream,
  the worst case by about a fifth of a second. The screen is drawn by the same loop
  that reads your finger, and one frame takes about 30 ms right now, so a slow frame
  becomes a missed swipe.
- **What it sounds like to you:** it is not the panel or the cable, it is the
  drawing. The faster renderer (Skia, 16.8 ms a frame) was switched off because it
  scrambled letters on the screen in December, so the phone fell back to the slower
  one — and the build that was installed did not even contain the fast one.
- **Why the letters looked "grable":** that was scrambling, not a missing font.
  Screenshots were always clean while the glass showed nonsense, which is the
  graphics chip handing over a frame before it finished drawing it. The slow
  renderer draws correctly, so text is readable today.
- **What changed in the code:** the phone's build now contains both renderers, the
  correct one stays the default, and the fast one is one switch away for testing
  (`echo skia > /var/lib/cheip/renderer`, then restart the shell; `echo femtovg`
  puts it back). No font and no letter spacing was touched.
- **Safety:** every flashing command now has to prove it is talking to your phone
  (serial `884402d` and product `wayne`) before it writes anything, and that check
  is itself tested — 50 cases, all passing.

## 25 December 2026 — a boot that gets stuck now says where it got stuck, and gives up loudly instead of hanging for half an hour

- **What was done:** the first moments of every boot (the part that finds and
  mounts the phone's storage, before the system itself starts) were written so
  that a single storage command that never answers hangs the boot forever. That
  is what happened on 22 December: the phone answered ping but nothing else for
  21 minutes until it was force-restarted, and because it never got far enough
  to write a log, nobody could say where it stopped. Every storage step in that
  phase now has a time limit, the search is retried once with a different
  method, and each step announces itself in a way that survives a crash, so the
  next boot can be read afterwards. If the storage really is unusable, the
  phone now drops into its repair screen (reachable over the USB cable and by
  `telnet` on the same address) in under two minutes.
- **What it sounds like to you:** a stuck boot should stop being a silent
  half-hour; worst case it is a minute or two and then a repair screen that can
  be talked to. Nothing on the phone was changed or restarted for this — the
  fix is in the source and in the build, and the 20-reboot stress test that
  proves it on the handset is still to come.
## 25 December 2026 — the video decoder is switched on in the build, and the reason it never worked is now known

- **What was done:** the phone's video hardware block (Venus) has been sitting in
  the device tree all along — the earlier note that it was missing was wrong — but
  nothing could start it: the firmware file the driver asks for is not shipped by
  anyone's public firmware collection for this chip, and the driver modules on the
  phone were built against a different kernel than the one running. The firmware
  now ships inside the build (taken from another phone with the same processor),
  and the modules are loaded automatically a few seconds after the screen comes up.
- **What it sounds like to you:** video playback is not fixed by this change
  alone — the phone needs one complete build flashed, because the driver has to
  match the kernel it runs on. After that flash, the decoder either appears as a
  video device or the log in `/var/log/wayne-venus.log` says exactly which step
  refused (missing firmware, or the phone's security processor rejecting it).
- **What is still unknown:** whether this firmware image is accepted by this
  phone's security processor. Nothing has been flashed or changed on the phone in
  this step; every check above was read-only.


## 25 December 2026 — the phone's CPU speed control moves the numbers, not the speed

- **What was done:** instead of asking the system what speed it had asked the
  CPU for, we measured the speed the CPU was actually running at. Two separate
  methods were used on the phone: the processor's own cycle counter, and a
  fixed amount of work timed with a stopwatch. Both agree, and both say the same
  thing — the two CPU groups never change speed. One group sits at about
  1380 MHz and the other at about 600 MHz, whether the system is told to run
  them at 300 MHz or at the maximum. Asking for the two highest speeds even
  succeeds and shows up in the settings, but the chip itself stays at 600 MHz:
  those two speeds exist in the phone's frequency table for a different chip
  revision, so the request is quietly rounded down and then ignored.
- **What it sounds like to you:** the phone's power saving and "turbo" settings
  currently do nothing real — they change what the system reports, not how fast
  the processor runs. That also means the earlier "the CPU speeds up and slows
  down correctly" note was wrong: it was reading the same settings, not the
  hardware. The rest of the port is unaffected, and nothing was flashed or
  changed on the phone beyond settings that were put back afterwards.

## 25 December 2026 — the piece mobile data needs can now be lifted out of the build, and one broken step that stopped every build is fixed

- **What was done:** the driver that lets the phone use mobile data is built as a
  loadable piece rather than baked into the kernel (baking it in once stopped the phone
  from starting). That means the piece has to match the exact build it is loaded into,
  and it has to be carried onto the phone by hand. A small tool now takes it straight
  out of the published build without downloading the whole two-gigabyte image — it reads
  only the small parts of the image where that file lives, and it prints the module's
  own "built for this kernel" stamp so a wrong one is caught before it is loaded.
  Separately, the last image build failed before compiling anything, because a newly
  added sound-profile folder could not be copied into the build tree; that is fixed and
  the build was started again.
- **What it sounds like to you:** the phone-side test is prepared down to a single
  command, but it still has not run. The phone connected to the PC is not the one
  running this system — it is the other handset, the one on the home network — so
  nothing could be flashed, loaded or measured. Nothing was written to any phone.
- **What is needed:** plug in the phone that runs this system, and this is the last
  hand-off before a data test.
- **What is still unproven:** everything past "the driver loads". No `rmnet_ipa0`
  interface has been seen on this kernel, the modem's own view of it has not been
  reached, and no packet has been sent or received over mobile data.

## 25 December 2026 — the video test is ready to run, but the phone in the cable is the wrong phone

- **What was done:** the test that proves the phone's video accelerator can play
  a video file is written and checked as far as it can be without the handset.
  It is now one command on the phone: it loads the video drivers, finds the
  decoder by its own name instead of a guessed device number, checks the driver
  firmware is present, makes a short ten-second test clip with the phone's own
  tools, plays it, and reports frames per second. It also reads the
  accelerator's own interrupt counter before and after, so the report can tell
  "the hardware really decoded this" from "the software did it instead".
- **What it sounds like to you:** the test exists and is ready, but it has not
  run, so there is still no frames-per-second number. The reason is simple:
  the phone plugged into the computer is the OpenWrt one. The Linux phone with
  the new system — the one this test is for — is not connected at all, and the
  computer was actually reaching the home router when it claimed to reach the
  phone. Earlier "the phone answers" readings have to be read with that in mind.
- **What is needed from you:** plug the Linux phone (the one running the new
  system) into the same USB port and leave it on. Then the test runs in one
  step and the result goes into the record.

---

## 25 December 2026 — the SIM and an SMS were read straight off the modem (no ModemManager needed), and ModemManager's "no net port" refusal is confirmed unfixable by settings

- **What was done:** the phone's modem was read directly over its own control
  channel, with no ModemManager in the way. The SIM in slot 2 answers as ready,
  the network says the line is registered on LTE (Telkomsel), signal reads
  −107 dBm, the SMS routing table answers, and ModemManager's own inbox shows
  six received text messages — one of them arrived during the session. Nothing
  was sent, nothing was dialled, no data was spent; every command was a read.
- **What it sounds like to you:** the phone's SIM and texting work. The phone
  was running the OpenWrt image for this check, which is the image that already
  has the modem's network device; the newer Linux image we are building still
  cannot show the modem in ModemManager.
- **Why the newer image is still stuck (now proven, not guessed):** ModemManager
  refuses any modem that has no network interface, and that check is hard-coded
  in its core at every version we use — there is no switch to turn it off. So
  the fix is not in ModemManager at all: the Linux kernel image has to bring up
  the modem's network device first. Our IPA patch does that, and its driver is
  named exactly what ModemManager expects, so once IPA probes the modem will
  appear in ModemManager without patching it.
- **What is not claimed:** the SIM was not read on the newer Linux image — only
  on the OpenWrt one, which was the image on the phone. Internet was not tested
  (that would spend data); the interface counters show about 1.1 GB received and
  113 MB sent since boot with nothing dropped, which is traffic observed, not a
  test. Calls still need the audio work.

---

## 25 December 2026 — Bluetooth can't be used yet: the phone is running two builds at once

- **The Bluetooth chip itself is healthy.** On the current boot the phone wakes the
  chip, checks it, sends it two firmware files taken from the phone's own
  Bluetooth partition and finishes the handshake — the system log ends with the
  driver's own "setup on UART is completed". That part is not in doubt.
- **But nothing can actually talk to it.** Every program that tries — the pairing
  service and the command-line tools — is killed by the system the moment it opens
  a Bluetooth connection, and the fault is inside the Bluetooth kernel code
  itself. So there is no Bluetooth address to show and no scan can start. The
  board item asking for a working scan therefore stays open; I am not calling it
  done.
- **Why: the phone is running two builds at once.** Its boot image was replaced on
  24 December with one from a debugging build, but the rest of the system is still
  the 22 December install — including its Bluetooth driver files. Nothing warns
  about this, because both builds present themselves with the same name and the
  same build number. Yesterday, with the 22 December boot image in place, the same
  system read the Bluetooth address fine (`02:00:5D:5E:9C:D2`); today it crashes.
  The boot image is the only thing that changed.
- **What it needs:** one coherent image — either put back the boot image that
  belongs with the 22 December system, or update both halves together. Both mean a
  flash, which needs you at the handset for fastboot. Your data partition is not
  touched by either. I did not flash or reboot anything: I only looked.
- **One thing worth knowing:** the boot image on the phone comes from a
  *debugging* branch, not from the main line, so the phone is not on a normal
  build right now.

---

## 25 December 2026 (later) — the phone came back for a few minutes, and the first real check found a broken piece

- **The Android helper program on the phone was the wrong version, and that is why the "Ready at start" switch still had nothing to do.** The interface asks the helper whether Android is running; the version on the phone did not understand that question at all, so it answered "no" every single time. The helper on the phone is now the matching version, and I checked it on the device: it says "running" when Android runs, "not running" when Android is asleep, and it no longer hangs when the container is frozen — it gives up in a few seconds instead of sitting there for hours.
- **The phone's own storage now tells the truth about installed apps.** It correctly reports "no Android app installed" on this unit, and it now also says so out loud when apps exist in the wrong one of the two data trees — that is the pattern behind "the app is installed but will not open".
- **The stopwatch is still not measured, and I want to be exact about why.** Three other tests were running on the same phone at the same time (a battery-current measurement that reboots it, a graphics flag matrix, an Android image job), and restarting the interface for the measurement would have ruined them. The phone also rebooted into a newer kernel in the middle of my session. So the number from a real boot — power-on to first Android app opening — is not claimed here.
- **One thing I learned that the next run needs:** installing an app on this phone from a command line takes minutes and keeps getting interrupted, because the interface puts Android to sleep as soon as nothing is on screen. Installing from the Store inside the interface does not have that problem. The test procedure for the next session is written down with that in mind.

---

## 25 December 2026 — a fix ready for the boot image that keeps the phone reachable after a warm reboot

- **The phone can now be brought back after a warm reboot without a forced power-cycle.** A boot script that checks the storage cards gives up on a card that does not answer within a fixed time, instead of waiting forever. When that happens the phone reaches a repair screen you can contact over its USB network link, so pulling the battery plug is no longer the only way back.
- **This fix is prepared and verified, but not yet installed on your phone.** It needs to be built into the boot image and flashed; nothing on the handset was changed this round. Once it is installed, repeated warm reboots will either come up normally or land in the repair screen within about 40 seconds instead of staying silent.

## 25 December 2026 — "Ready at start" now really starts Android while you are on the home screen

- **The Android side of the phone starts with the interface instead of two minutes after it.** Android needs about 100 seconds to come up on this hardware. Before, that wait began two minutes after the phone had finished booting, so the first Android app you tapped paid the whole two minutes. Now the wait begins as soon as the home screen has something on it, and Android boots behind you while you use the phone.
- **The setting had been doing nothing at all, and now I know why.** The phone asked the Android container "do I have any Android app installed?" — but after a reboot that container is not running yet, so the answer was always "no apps" and the phone gave up before starting anything. It now reads the answer from storage, which works whether Android is running or not.
- **A second bug of the same family:** a leftover Android process could make the phone believe Android was already up, so it never tried to start it again. "Up" now means the container is actually running.
- **Android is deliberately kept behind the interface.** While it boots it gets a smaller share of the processor than the shell, and it is the first thing the phone gives up when memory runs short — the interface never waits for it.
- **None of this was tested on the phone this time.** The handset is flat and does not charge from the PC's USB port, so I built a checker that runs the phone's own helper program on this machine with a fake container, including a container that hangs the way a frozen one does. On the old code it fails 11 of 14 checks (one of them takes 20 seconds and then answers "no apps" as if all were well); on the new code all 14 pass in a fraction of a second.
- **What is still missing, plainly:** the stopwatch number from a real boot (how long from power-on to the first Android app opening), the shell's smoothness while Android boots behind it, and — on this unit — an Android app at all: none is installed, so the feature correctly stays asleep until you install one from the Store.

---

## 25 December 2026 — Android apps open instantly at boot: prepared, not yet measured

- **Ready to measure.** Identity checked (serial 884402d, product wayne, kernel 7.2.15-sdm660) and the helper/shell pair matches the branch build. The shell's "Ready at start" setting correctly does nothing because there is no Android app on disk yet.
- **Fixed the missing startup step.** The Waydroid container service wasn't starting ahead of the shell's background Android start — once that step runs, the container is up in 18 seconds.
- **The phone reset while Android was booting** during the measured run. No crash was logged, nothing was flashed or written to your data, and nothing was lost. The number I was asked for (shell restart → first app window) is still not measured, because another test round is actively rebooting the handset right now (the garbled-letters fix on the screen).
- **State left on the phone:** Android session stopped, no app installed, nothing flashed, nothing in your data changed. Safe to continue from here once the handset settles.

## 24 December 2026 (late) — what the shipped phone image really contains for the cameras, and the one test still waiting

- **I checked the boot image the cloud build actually published, byte for byte, and it carries the whole camera setup.** The kernel inside it has both sensor drivers compiled in, and the phone's own boot description inside it names the camera block, the control bus and all three camera modules with the correct power lines, clocks and reset pins. A small checker now re-runs that proof on any future image: 33 checks, all passing on today's.
- **One thing that would have been a surprise: the autofocus motor and the calibration chips are switched off in the system.** They are separate small drivers, and without them the phone cannot focus a lens or read a module's factory calibration. Neither is needed for a plain fixed-focus picture, so this does not hold anything back — it just means autofocus is its own task later.
- **The phone was running an older system all evening.** Its own log says the software was built on 22 December, before the camera work went in, which is why the log shows no camera sensors at all. That is the old image, not a fault.
- **The phone disconnected from the PC at 21:14 UTC and has not come back**, so the test — one boot, one raw picture — is written down as a single script but has not run. No photograph is claimed. As soon as the phone is back on the cable and charged, it is one command and one frame.

---


## 24 December 2026 (night) — the cameras have their drivers, and the phone knows where they are wired

- **Both camera sensors now have drivers in the system, and the phone's own boot description names all three camera modules** — the 12-megapixel rear main, the 20-megapixel rear extra and the 20-megapixel front. Until today the camera hardware was switched on but nothing in the system knew a sensor existed, so no sensor could ever come up.
- **The rear main camera is the middle one, not the first.** The factory description lists the two 20-megapixel modules before the 12-megapixel one, so a "first camera = main" guess would have wired the wrong data lanes and the wrong clock. The wiring now follows the factory description: the first slot is the 20-megapixel rear extra, the middle slot is the 12-megapixel rear main, the third is the front.
- **The addresses, power rails, clocks and reset lines come from the factory description of this exact phone**, not from the lookalike model the drivers were first written for.
- **The build is green, and I checked the built boot image itself rather than just the build result:** the description inside it really carries the camera block, the control bus, all three sensor modules with their power lines, and both sensor drivers are compiled in.
- **What is still not proven: that a sensor actually answers.** That needs one look at the phone's own log after booting an image built from this change, and the phone's remote login stopped answering tonight, so I did not get that look. Until someone reads that log, the cameras are "wired and driven, not yet confirmed alive".
- **No photo is claimed.** One raw frame is the next milestone and a separate step from a working camera app.

## 25 December 2026 — the camera test itself was wrong; it is fixed and can now be checked without the phone

- **The script that was meant to take the first picture could not have taken one, and I found that out before spending another phone session on it.** It asked the camera for a picture size the camera does not have — this sensor offers only two — so the sensor and the rest of the chain ended up disagreeing, and the phone refuses to start a picture when they disagree. It also asked for the wrong image format, and it left the camera's internal wiring switched on in every possible direction instead of just one.
- **The phone's first camera slot is not the main camera.** The old test would have looked for a picture on the 20-megapixel rear extra — the first module in the phone's own wiring list — instead of the 12-megapixel rear main. The new test asks the wiring itself which module it is looking at.
- **The test now proves itself without a phone.** A small model of this phone's camera hardware runs the test on any computer and checks five things: exactly one path switched on, the picture size the sensor really offers, the right image format, a flat picture rejected, and a missing camera device reported. All of them pass. The same model run against the old script ends in "no frame", which is what the phone would have done.
- **What this is not: a photograph.** The model is a model. The phone ran the older system all day today, so no picture exists yet, and this does not change that.

## 25 December 2026 — the modem driver source is ready; the phone test waits

- **Mobile data driver, source only.** The kernel half of mobile data on the
  Mi 6X is now in source form: the IPA 2.6L driver the modem firmware needs
  (without it the modem gives up about two minutes after registering), the
  device-tree node that exposes it, and a watcher that keeps the modem's radio
  on. Ported from XerlB's Mi MAX 3 port — same chip (SDM660) — with the
  original author credited in every patch and in the commit message.
- **Not proven on a phone yet.** None of this was compiled here (no local
  builds — kernel builds run in GitHub Actions) and nothing was flashed.
  The next step lives on the blocked live-test card: a GitHub Actions image
  build for xiaomi-wayne (`Port images`, console), then on the phone
  `mmcli -L` must list the modem and `rmnet_ipa0` must appear so data can be
  pinged over it. The exact commands are in PROGRESS.md.
- Nothing on the phone was touched in this step; the data partition was never
  opened.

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

## 24 December 2026 - a one-tap way to switch the screen off, and a timeout that no longer waits for Android

- **There is now an obvious way to turn the screen off.** Pull the quick settings down and tap the new "Screen off" tile, or the new padlock button at the top of that panel. One tap and the screen goes dark and locks, exactly as if you had pressed the power button - so pressing power again, or the home key, wakes the phone the way it always did.
- **A tap cannot black the screen in the middle of a call.** If a call is up or the phone is ringing, the tile does nothing and says so instead of hiding the call.
- **The screen now turns off after your chosen time even when Android is stuck.** Before, opening an Android app that never finished starting could keep the screen awake for up to eight minutes; now only an Android app that is actually opening keeps it awake.
- **The project's own test run builds again.** One file had two test groups with the same name, which had been failing that run since this morning; it is fixed in the same pull request.
- **Not on your phone yet.** The screen program on the phone was installed before this change, so the tile and the padlock appear after the next build is put on. Nothing on the phone was touched for this work.

Later on 24 December: another batch of fixes from three porters (mas-ony, ariefwijaya and XerlB) was folded in: GPS and modem helper fixes for phones without a SIM, the screen lighting up when the shell starts, a paused song moving to newly connected headphones, and a faster display page-flip path that should help the last small stutters. Everything was taken with original credit via git cherry-pick -x; the merge failed on nothing and the next combined cloud build was started.

Offline check on the same day found the likely real reason letters still break: the Mesa package on the phone (26.3.2) lacks a graphics-driver fix from upstream (MR 45483) that makes Adreno 512 copy buffers properly instead of silently doing nothing; another SDM660 phone (Mi Pad 4) confirmed that fix works. A task was queued to build a patched Mesa package in the cloud, and the simpler debug-flag experiment (noblit) stays queued for the phone.


## 24 December 2026 — the Play layer's real target is Android 13, and the build needs a machine we do not have

- **A wrong turn was caught before it cost a build.** The Android that runs on this phone uses a vendor image Waydroid publishes itself, and that image is Android 13. Our own system image has to match it, so the sandboxed-Play layer must be built for Android 13 — not for the newer Android 16 line the plan had drifted to.
- **The patch set the plan named turned out to be the wrong one.** It is a 2021 experiment built for Android 11 and a different purpose. I checked it at the source instead of trusting the note, and stopped treating it as the answer.
- **The right source exists and the layer was derived from it.** The Android 13 code that makes sandboxed Play work is still published by the project that writes it. Of 579 files involved, 247 carry that code, 90 needed no change at all, and 12 need a decision by hand.
- **The remaining blocker is a computer, not code.** A full Android build wants a few hundred gigabytes and about eight hours. The free build machines here give 89 GB and cut a job off after six hours, and the bigger ones are not enabled on this account — I measured that rather than assuming it. The build job is written and waiting for a machine that can hold it.
- **Nothing was changed on the phone this round**, because there is no image to install yet. The next visible step is the image, then Play Store reaching its sign-in screen on the handset.

## 25 December 2026 - why the touchscreen stopped working, and the fix waiting for the next boot

- **Cause found.** After the 23:27 reboot the touch chip driver was loaded before the screen driver. The touch driver asks to follow the screen panel, gets a "not ready yet" answer once, and silently ignores it, so it never creates the touch input. The old log proves it: on a healthy boot the screen panel loads first (1.56 s) and touch registers right after (2.17 s, "input: nt36672a-ts"); on the 23:27 boot the touch driver ran at 11.75 s and the panel only appeared at 138 s, with no touch input created.
- **Fix.** Two safety nets: the touch driver now refuses to give up when the panel is not there yet and is retried once the panel registers (kernel patch 0018), and the boot module list now loads the screen panel before the touch driver. Device package pkgrel 13 -> 14.
- **Still to verify on the phone:** after a boot with this build, dmesg must show "on_novatek_panel_prepared" and "input: nt36672a-ts". SSH is currently key-gated (USB repair access), so that needs a reboot or the repair-access switch turned off.

More on 25 December: a new "Protect battery" charging-limit option from Felipe Santos' fork was taken with full credit, so the phone can stop charging at a chosen level (wayne supports this, as the wayne-openwrt project showed). Two related rotation fixes from the same fork were taken too: the tilt sensor now follows the phone's mounting matrix, and the camera level line does the same.

## 25 December 2026 - the charging port: what it can and cannot do, in plain words

- **The port is a simple one, and that is fine.** This build talks to the phone over USB 2.0 only: there is no fast SuperSpeed link, and the phone always appears to the computer as a device, never as a host. So the two ways round you can plug the cable cannot change how data behaves.
- **The cable is still read, for power.** A small chip in the charger circuit looks at which of the connector's two sense pins is in contact and uses that to tell a computer cable from a wall charger, so the phone charges at a safe current for either. That reading is why we can say the port is being detected at all.
- **A missing "USB-C role" page is expected, not a fault.** The list of port roles a newer phone exposes does not exist on this build, because nothing in the kernel owns the connector yet. What we read instead is the charger's own report, and that is the honest evidence for this item.
- **One check still needs your hands.** Plug the cable in, note the result, unplug it, turn it round, plug it in again: charging and file/network access have to work both times. There is a one-command snapshot to take at each step, so nothing has to be typed by hand. Until that is done this item counts as "the hardware is recognised" only, not as working.
- **A slow cable is the hub, not the phone.** The last time we watched the phone connect to the computer it came up at the slowest USB speed, because the hub it hangs off runs at that speed. Plug it straight into the computer for the flip test.


## 25 December 2026 - several fixes at once, and the phone answers again

- **We can talk to the phone again.** This time the connection was checked end to end before anything else: the phone identified itself as our Xiaomi Mi 6X running the new 7.x Linux kernel. Two phones can be plugged into the computer at the same time, so we always confirm which one is ours first - the other one is never touched.
- **Four improvements from a fellow porter are now in our main branch.** They let apps use the phone's video decoder, take the whole screen (with the screen rotated), keep a video playing in a small window, and set the volume slider's top level per device. Their author is credited on every commit.
- **Six helpers are working in parallel.** Each one owns a separate task: writing the plan for the Android build, a sleep/wake test kit, a battery-standby measuring guide, a timeline of the one bad boot from 22 December, a check of the Android-compatibility layer sources, and one combined build of the display and boot settings.
- **The board stays honest.** A task is only counted as done when its result is in the repo; the ones waiting on the phone or on a build are marked as such, not hidden.

### The SIM works - the modem is switching itself off

We looked at the phone while it was running. The SIM is fine: the modem can read the card, and
it says "card present". But the modem reports that it is **shutting down**, and while it is
shutting down it cannot register on the network - which means no mobile data, no calls and no
SMS, all from that one thing.

We asked the modem to switch back on. It said "ok", showed the network for a moment, and then
went back to shutting down on its own about 40 seconds later. The reason is that the modem needs
a piece of the phone called IPA (the part that carries mobile data) before it will stay up, and
that piece is missing from this build. The file that was supposed to add it was broken, which is
why the last images never had it.

So the modem is not damaged and the SIM is not the problem. Once we ship the fixed build with IPA
in it, the modem should stay on - and data, calls and SMS all become reachable.

## 25 December 2026 - A screen that stays responsive

- **The shell waits a short, fixed time for the screen, then carries on.** Before, when the display took
  longer than expected to accept a frame, the shell stopped handling touches until that frame came back -
  which is what a freeze looks like. Now it gives up after two screen refreshes, drops that one frame and
  keeps reading touches.
- **Touches are collected before the next picture is drawn.** A finger moving across the glass used to be
  read one tiny step at a time; now all the steps that arrived together are read at once and the newest
  position is the one drawn, so dragging is smoother.
- **Where it is now.** The change is a pull request against the shell, the part every Cheip OS phone runs.
  Changes like that go in with a release after the owner tests them on the phones already out there, so it
  is not on our phone yet. It is recorded in `PROGRESS.md` for 25 December.

Another reason the phone was using the processor instead of the graphics chip has
been found and fixed. The helper that starts Android only retried the graphics chip
if a kernel switch (that only exists on the older kernel) was present. On this
phone's mainline kernel the switch is absent, so once the phone fell back to
software drawing it stayed there forever. The fix uses the graphics render node to
decide instead, so Android will try the GPU again. This is a code fix in the repo
— the phone is offline charging, so the on-device proof is still open.

## 27 December 2026 — idle-state image booted from RAM, verified, phone restored

The CI image that carries the interim idle-state fix and drops `cpuidle.off=1`
from the kernel command line was booted from RAM only (nothing written to the
flash). Its kernel command line has no `cpuidle.off=1`, and the CPU retention
idle states are registered and actually entered, with the removed
power-collapse states absent. The phone was rebooted straight back into the
installed system afterwards, with the boot partition verified untouched.

## 27 December 2026 — five reboots and a 40-minute screen-off idle test, phone stayed up

The power-saving change for the phone's processor was put through a real endurance test on
the handset: five restarts in a row, then a long screen-off idle period.

All five restarts came back to the normal interface, with the deeper sleep states active and
the old "do not sleep" switch still gone from the boot settings. During the screen-off test
the phone stayed up for about 40 minutes, and the processor spent 86 to 99 percent of that
time in its sleep states - it was genuinely sleeping, not just advertised as able to.

One thing we did catch, and are not hiding: partway through the first attempt the phone
restarted on its own. Nothing was written to its flash and nothing on the phone crashed in a
way that left a log, so we cannot yet say what caused it. It came back up normally, the test
was repeated and passed, and the sensors on the phone did not come back after that restart -
a separate item that is being looked at now.

A later check confirms the phone stayed up after the test finished, until another debugging
task restarted it on purpose, and that the sensors came back after that restart. So the missing
sensors were a one-off from the unexplained restart, not something that happens on every restart.

## 27 December 2026 — the missing motion sensors came back, and the phone's own user can read them

After the unexplained restart, the phone's motion and light sensors had stopped answering. One
normal restart brought them back: the sensor stack loads again at boot, and a check as the
phone's normal user account reads a real gravity value (about 9.6 m/s²) from the accelerometer
and a near-zero still reading from the gyro.

Because a plain restart restored them, the loss was a one-off from that unexplained restart and
not something that happens on every restart - so no power-cycle or flash was needed. The
screen-rotation switch is still off; a fresh tilt test is queued as a separate item.

## 27 December 2026 — GPS: found why the phone's location helper never started, fix prepared

The phone's location helper asks the modem for a position over the same channel it uses for
everything else, but on this phone there is no helper program for that channel in the system,
and the helper was written to go through it. So every time the phone asked for a position the
request failed before it even started, and nothing was logged. A second gap: the modem was set
to send only diagnostic text, not the position sentences the phone reads.

The fix is prepared and ready to build: talk to the channel directly and turn on the position
sentences. Nothing on the phone was changed today. The modem was also still in its
shutting-down state during the earlier test; the next image sets it online at startup, and the
GPS test will run after that.

## 28 December 2026 - a fresh image with all of last night's fixes is ready

The cloud builder finished a new image (0.6.46) and packed it into one
sideloadable zip: `cheip-os-xiaomi-wayne-0.6.46.zip` on the `wayne-rom` release
page. It is the first image built from the 26-patch kernel, so it carries the
fixed Wi-Fi MAC address, the IPA node that lets ModemManager see the modem, the
camera sensors, the flash LED, and the permission fix that lets the screen
wake after a warm reboot.

I checked the finished boot image itself, not just the source tree: the Wi-Fi
MAC, IPA, camera and flash entries are all present inside the published file.

The zip replaces the boot and system images only. The data partition is never
written by a sideload, so nothing you have stored on the phone is touched. The
owner flashes it by hand this time.

## 28 December 2026 - the fast-charging fix is prepared (image 0.6.47 will carry it)

The phone was charging at about **1 A and 4.3 W** - the same as a slow USB
brick - even though your Quick Charge 3.0 wall charger is rated for ~18 W. I
proved why on the phone itself: the new mainline kernel never asks the charger
for the higher 9 V that Quick Charge uses. The PMIC's "high-voltage" mode
(HVDCP) is switched off by the upstream driver, so the wall charger just sits at
its default 5 V and the phone's safety limiter holds it at ~1 A. Raising the
limit by hand did nothing - I wrote 3 A into the charger and it kept drawing the
same 0.93 A, because at 5 V that is all the adapter will give. More power needs
more voltage, and more voltage needs the QC handshake the kernel was not
performing.

The fix (kernel patch 0027) turns Quick Charge back on: the charger now
negotiates 9 V with a QC adapter, and the current limits are raised to 3.0 A
into the battery and 2.0 A from the wall (9 V x 2 A = 18 W). Both are small
tuning knobs in the board file, so a later image can dial them down if the
phone ever gets warm while charging - the kernel driver has no thermal
throttling of its own yet. A plain 5 V charger is unaffected.

What I could not do from here is see the watts on a real charger: that needs
the new image flashed and the owner to plug in the QC charger. After the next
update, check the charging screen or run
`cat /sys/class/power_supply/pm660-charger/voltage_now` - it should read about
**9000000** (9 V) with a QC 3.0 wall charger, and the battery should visibly
fill several times faster.
## 28 December 2026 - rotation now turns the right way (in the next image)

Auto-rotate has been turning the screen the **opposite** way: tilt the phone
left and the interface rotated right. The culprit was in the kernel's sensor
code, not in the interface itself — the accelerometer's orientation matrix was
written as a mirror image (the mathematical way to say it: its determinant is
minus one), which is impossible for a sensor that is physically bolted to the
board. That mirror flipped the sign that decides "turn left" vs "turn right",
so every rotation came out backwards.

It also had the phone's flat-on-the-table reading backwards (face up read as
face down), which the level line in the camera would have shown too.

The fix is one matrix, in kernel patch 0028 (the one that describes the
sensors). It is in the tree and will be in the next image; this image still
has the old behavior, so the confirmation has to wait for the next flash.

## 2026-12-28 — camera wiring, storage, sound, buttons, hotspot, charging limit

Six more problems were traced to their cause and fixed in the tree. None of
them are in the image on the phone yet; they arrive with the next build.

- **Camera**: the three camera sensors were detected but never connected to
  the camera pipeline. The cause was a small focus-motor chip the sensors
  depend on, whose driver was switched off in the kernel config — so the
  sensors could never finish connecting. This is the first time the camera
  has a proven cause instead of a guess; whether the graph now completes
  shows up on the next boot.
- **Storage**: the phone reported only 5.2 GB. Two separate faults: the 48 GB
  userdata partition is formatted f2fs, but the boot script told the system
  it was ext4, so it was silently never mounted; and the file manager and the
  storage figure read your home folder, which sat on the small system
  partition. Both are fixed, so the big partition should finally appear and
  be usable.
- **Sound**: the audio setup file naming this phone's speaker was written as
  a plain text file holding a path, instead of a link to the real
  configuration, so the audio stack rejected it.
- **Flashlight**: the torch lit the front flash because the code picked the
  first LED it found. It now picks the rear one.
- **Volume buttons**: they changed the notification volume instead of the
  media volume. They now always change media volume.
- **Hotspot**: the switch always said "needs mobile data" even with data on.
  It now really turns the hotspot on and off, and the packages it needs are
  added to the image.
- **Charging limit**: the kernel now has the "Protect battery" limit, so
  charging can stop at a chosen percentage.


## 30 December 2026 — dual SIM: what is really possible, measured on the phone

The second SIM slot has always been "there but greyed out" in Settings. This
run asked the modem itself (read-only, nothing changed) why. Answer: **both
SIM cards are physically present and both are readable** — the modem reports
them. What is missing is a *second active subscription*: today only one SIM is
"in use" (you can already switch which one, see 29 December). The modem's
firmware does not answer the one question ModemManager uses to list SIM slots,
so ModemManager keeps showing one SIM. This is a software-stack limitation, not
a hardware or kernel one. Plan: a small read-only helper now lists both cards
(the shell can use it for the Settings page), and the active-SIM switch you
already have remains the way to pick which SIM is on the network. Truly using
two networks at once (dual standby) is not proven on this phone yet.


## 30 December 2026 — 0.6.49 flashed; the phone went silent on USB, so sleep is put on hold

The new build (0.6.49) was installed through recovery with a boot backup first; your data on
the phone was not touched. It contains the mobile-data modem fix, the Bluetooth no-longer-TWS
fix, the camera rotation fix, the smoother graphics path, the dual-SIM screen and the sleep
helper.

The phone started on the new build, then about a minute later it stopped appearing on the PC's
USB and stopped answering over the network. It needs a physical power-cycle to come back
(hold Power ~10-15 s). I could not collect its logs before it vanished, so the exact cause is
not proven yet.

The most likely suspect is the new automatic sleep: this phone has never actually been tested
suspending once, so 0.6.50 puts sleep on hold until a single timed cycle is proven on the
phone, and it refuses to sleep in the first 3 minutes after boot, while a USB cable is
attached, or while someone is connected over SSH. A rebuilt image (0.6.50) with those guards
is the next step once the phone is back on USB.
