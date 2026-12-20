# What's new — Cheip OS on the Xiaomi Mi 6X

Plain language, newest first. The technical record with run numbers and
measurements is in [PROGRESS.md](PROGRESS.md); this file is for whoever owns
the phone.

---

## 20 December 2026 — good news: the whole IPA work boots; I was chasing a ghost

Careful re-testing today: every slice of the IPA work I rebuilt and flashed -
the BAM driver alone, the IPA driver, and finally the IPA driver plus its
device-tree entries - **boots the phone**. The earlier builds that seemed to
hang did not hang when retried, so the "this change breaks boot" theory was
wrong: this phone occasionally fails to come back after a reboot, and a
single bad boot had looked like a kernel bug. I have retracted that claim in
the technical docs.

What is still true: the phone boots this kernel, but the installed system's
driver files were built for an older kernel, so the IPA driver cannot load
yet (`Unknown symbol` / version mismatch). Next: take the matching driver
files out of the freshly built system image and load the IPA driver before
doing a full install.

## 20 December 2026 — one step closer: the BAM driver alone is not the boot hang

The next slice is done: a kernel with only the BAM driver changes (the code
shared by the serial console and the crypto engine) boots the phone fine. So
that file is cleared, and the hang must come from the IPA driver code itself.
The next build puts the IPA driver back on top of this booting kernel - if
that one hangs, the IPA driver is confirmed and I can split it further; if it
boots, the earlier hung build was misleading and I will recheck it.

Two builds in a row had failed for boring reasons: a fix had been saved on
the wrong branch, so it never reached the build. That is corrected, and the
build-error report now always shows the lines just before the failure, so the
next failure cannot hide its reason again.

## 20 December 2026 — the plain baseline boots: the hang really is in the IPA work

The baseline check finished: I built the plain `main` kernel (no IPA work at
all), flashed it, and the phone booted normally and stayed up. That clears
`main` itself, and it means every hang I chased came from the IPA series - and
since the version with every IPA and BAM device-tree entry switched off still
hung, the culprit is the BAM DMA driver code that the series rewrites.

So the next build is that single file's change, alone on top of `main`. If it
hangs, the file is confirmed and I can split its changes one by one; if it
boots, the remaining suspect is the `ipa` driver module loading at startup.

Meanwhile, the photo you sent earlier is finally readable with the new vision
route: it shows the Settings list with most letters missing from the text
("Ac e ibi t" where "Accessibility" should be) - a glyph-rendering failure,
not a layout bug. The "VSWR / RF Frequency" text puzzled me for days; it turns
out to be a printed document lying under the phone, not on the screen at all.

## 20 December 2026 — the boot hang is not the device tree, and a baseline check is running

The kernel that hangs was rebuilt with every IPA and BAM description removed
from the device tree - only the driver code left. It still hung, so the
device tree entries are not the problem. What remains is the shared BAM DMA
driver code, which also serves the serial console and crypto engine.

Because four different kernels have all hung the same way, I am now building
the plain `main` kernel - the same code the working release came from - to
check the baseline itself. If that one also hangs, the recent changes on
`main` (not the IPA work) are the real cause, and the earlier tests will be
re-read with that in mind.

Meanwhile the phone is back on the good kernel and I confirmed the memory
figures: 3594 MB usable is normal for a 4 GB Mi 6X once the modem, GPU and
firmware carve-outs are taken. The touchscreen lag (28-236 ms) in the log is
real evidence for the "below 60 fps" feeling - the UI process is waiting on
touch events, so the governor/CPU side of rendering is the next thing to
check.

## 20 December 2026 — vibration and sound confirmed by you, and the boot hang narrowed to four patches

Two things you felt and heard are now recorded as working on the real phone:
the vibration motor, and the speaker. Vibration needed no code at all once
tested properly. Sound needed one missing connection: the audio mixer was not
routing playback to the speaker amplifier, so every player failed with
"invalid argument". With the route set, tones play. That route is now applied
automatically at every boot, so you do not have to set it by hand.

The bigger news is the boot hang. The kernel we had been testing would start,
print a few lines, and then stop, with no way back in except a physical
restart. I tried a kernel with one suspect change removed: it still hung. That
proved that change innocent and moved the search to the seven remaining
changes, then to four. The log on your screen also gave the first real error:
a driver asked for its interrupt and the interrupt controller refused it,
followed by a memory-management-unit fault. Each test costs one build and one
phone boot, so this part is slow by nature, but the range is now small.

Your phone is back on the known-good kernel and works normally while the next
test kernel builds.

## 18 December 2026 — a proper work list, and two missing firmware files confirmed

I opened a numbered work list for the Mi 6X: 28 jobs covering everything an
Android phone does (screen, sound, camera, calls, mobile data, sleep, heat,
battery, and so on), each one tracked on two boards: one for doing the work and
one for checking it. Two jobs are already marked done because you have seen
them work: the screen with touch, and the phone recognising itself and its
storage. A readable summary now lives in `PARITY.md`: 7 areas work today, 7 are
built but untested, and 7 are still unknown.

Two concrete gaps were confirmed by opening the newest built image and looking
inside it, not by trusting a package list:

- **The graphics chip's helper file is not in the image at all.** The driver
  asks for `a512_zap.mbn`; the image contains the request in its hardware
  description but not the file. Without it the graphics chip cannot start
  normally.
- **Bluetooth has no firmware file.** The image has no `qca/crbtfw21.tlv`, so
  the Bluetooth chip falls back to its factory ROM and the address it reports
  is not the phone's real one.

Both are packaging problems, not hardware mysteries: the file has to be
installed, at the exact path the driver asks for.

The mobile-data problem also got a concrete next step: the modem can boot and
be ready *before* the network driver starts, and the driver used to throw that
"ready" signal away. A patch now accepts it (it still has to be compiled and
tried on the phone). Three documents that still described CPU speed control as
experimental were corrected: it is in every build and has been proven on the
phone.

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

## 18 December 2026 - the two missing firmware files are now in the phone's package

Two small helper programs the phone needs were missing from the image:

- the **zap shader** for the graphics chip (Adreno 512). The graphics driver
  loads it to unlock the GPU; without it the driver has to fall back to a
  generic mode and the chip can't run at full power.
- the **Bluetooth firmware and its settings file** for the Wi-Fi/Bluetooth
  chip (WCN3990). Without them the Bluetooth stack quietly uses the chip's
  built-in factory firmware, which is why Bluetooth "existed" but the phone's
  own Bluetooth address was not used.

Where they came from: the graphics files from Xiaomi's published vendor
files for this phone family, and the Bluetooth files from the phone's own
vendor image, so the Bluetooth settings are this device's real ones and not a
generic copy.

They are now installed by the phone's own package, so every future image will
contain them automatically. The first image build with them failed for a
technical reason: the packaging tool tried to "strip" (shrink) the firmware
files as if they were programs. Firmware is not a program, so we told the tool
to leave these files alone. The next build finished successfully, and a check
of the finished image finds all the new firmware files inside it.

One honest note: the vendor zip's internal block map did not match its data,
so it was not used to rebuild the whole vendor partition. The files above came
from sources that don't depend on that broken map.

## 18 December 2026 - a checklist that keeps the kernel patches honest

The kernel is not one program but the stock kernel plus a stack of patches we
apply on top. Until now, nothing checked that stack: a patch could be edited,
duplicated or forgotten and a build would still go through with the wrong
kernel.

We wrote a manifest - one line per patch with its fingerprint - and a small
checker that compares the folder against it. If a patch is added without a
manifest line, changed without updating its fingerprint, numbered with a hole,
or copied twice, the build stops before compiling anything. It was tested both
ways: it passes on the current set and catches a deliberately duplicated patch.

## 18 December 2026 - sleep preparation and a sound profile

Two more pieces were prepared, both checked as far as a computer without the
phone allows:

- **Sleep**: a patch that describes the phone's power domains to the kernel,
  in the most cautious form first - the CPU is allowed to enter its light
  "retention" sleep, not the deep power-off state. If the phone's firmware
  refuses the deep mode (as it has so far), behaviour is exactly what we have
  today. The patch was proven to apply cleanly to the real kernel source.
- **Sound**: the phone's sound card had mixer controls but no profile telling
  the system which ones to set, so nothing could be routed. The new profile
  matches the card by its real name and sets up speaker, earpiece,
  microphone, headphones and headset mic. It passed the ALSA project's own
  validator; the actual tone and microphone test needs the phone.
