# Google Play inside our Android container: what is possible, and in what order

This is the plain-language companion to `docs/waydroid-sandboxed-play.md`
(the technical research). It answers one question: **can we run Google Play as a
sandboxed layer, the way GrapheneOS does, instead of using microG?**

Short answer: yes, but only by building our own Android image with
GrapheneOS's compatibility layer inside it. Nothing that can be installed onto
the current image gets us there. Below is why, and the order to do it in.

---

## 1. What we run today

Our phone runs the Waydroid Android container with the **VANILLA** image — pure
LineageOS, no Google apps, no microG. Two surprises found while checking it:

* the image is **LineageOS 17.1, Android 10, from August 2021**, because the
  setup helper asks the update server for the *last* entry of a list that is
  sorted newest-first;
* the server has been offering **Android 13** builds since then, and the helper
  never picks them.

So the container is Google-free — and also four years behind. That matters for
this project: see step 2.

## 2. Two hard facts about GrapheneOS's sandboxed Play

GrapheneOS does not sign or rewrite Play services. It distributes **Google's own
signed APKs** and ships a compatibility layer inside its Android build that
teaches them to live without privileged access. We verified this in GrapheneOS's
own app repository: every Play entry there says `source: Google`, and each one
declares that it needs `app.grapheneos.gmscompat` version 1000 or newer.

Fact one: **there is no "GrapheneOS-signed Play" to borrow, and no signature
spoofing is involved.** The apps are ordinary apps. That part is easy.

Fact two: **the Play apps need Android 12 or newer** (the newest need Android
15). Android 11 — the only Android version anyone has ported the compatibility
layer to — fits *none* of them. Android 10 (ours) is out of the question.

So the target is **Android 13** (the LineageOS 20 image the server already
publishes), not Android 11.

## 3. Why the compatibility layer cannot be "installed"

It is not an app. It is about **37 patches inside Android itself** — the
framework, the core Java library and the linker — plus a helper app that is
compiled as part of the system, signed with the image's own key, and loaded into
Play's processes. The one existing port of those patches is a snapshot from
September 2021 for Android 11 and has not moved since.

Consequence: this is a **ROM project**, not a settings change. Days of build
environment work and weeks of patch porting, done on a build machine or CI —
never on the phone.

## 4. What we can already do, and what we built

Already done in this branch (usable now, no phone changes):

* `tools/waydroid/gos-play-mirror.py` — reads GrapheneOS's Play repository and
  tells you exactly which Play version fits a given Android version. Today:
  Android 13 → Play services 24.40.34; Android 11 → nothing.
* `tools/waydroid/apk-inspect.py` — reads any APK offline: package, Android
  version range, signature scheme, and the permissions it asks for, split into
  "normal", "dangerous" and "privileged".
* `tools/waydroid/play-sandbox.sh` — installs Play APKs into the container as
  **ordinary user apps** (never into the system), then proves they landed in
  `/data/app` and hold **no privileged permission**.
* `tools/waydroid/sandbox-audit.sh` — the same audit for whatever is already on
  the phone.

Proof it works on real files: we downloaded the real Play services APK
(151 MB, Android 12–14, arm64) from GrapheneOS's repository; its checksum
matches the repository, it is signed with Google's certificate chain, and it
asks for 24 privileged-class permissions that an ordinary app simply never gets.
That is the sandbox, measured.

## 5. The order to do things in

1. **Fix the image pick** in the setup helper (`response[-1]` → `response[0]`)
   and invalidate the cached image stamps. Without this every phone keeps
   getting the 2021 image forever.
2. **Move the container to Android 13 VANILLA** when there is a maintenance
   window. This is a ~900 MB download and a data reset, so it is the owner's
   call; nothing else in this plan works before it.
3. **Then, and only then, try installing Play as ordinary apps** with
   `play-sandbox.sh` on the Android 13 image. Expect Play services to start but
   misbehave — no privileged access, no compatibility layer. Record what fails;
   that list is the acceptance test for step 4.
4. **Port the compatibility layer to Android 13** in a build of the LineageOS 20
   Waydroid image: the 37 patches, the helper app and its library, the SELinux
   policy, and the helper's version number above 1000. Verify with
   `sandbox-audit.sh`: Play present, not in `/system`, zero privileged grants,
   Play Store login works, push notifications arrive.
5. **Only then decide about shipping** a custom image channel. Two ways:
   * **(A) host our own OTA** — the setup helper only needs two JSON files that
     point at a `system.img` zip we publish, with a checksum. The user flow does
     not change at all, and the vendor image stays the stock one. This is the
     clean route, and `tools/waydroid/ota-json.py` already writes and verifies
     that JSON.
   * **(B) keep the stock download and inject afterwards** — mount the stock
     image, add files, repack, on the phone. It saves hosting 900 MB, but it
     **cannot deliver sandboxed Play**: the compatibility layer is not files
     that can be added to an image, and adding Play to `/system/priv-app`
     actually gives it the privileged access we are trying to avoid. It also
     means repacking a 2 GB image on a 1 GB phone, and every stock image update
     undoes it.

   Recommendation: (A), after the plain Android 13 image builds and boots.

## 6. What this will not fix, even when it works

Play Integrity / SafetyNet device checks fail inside a container — there is no
verified boot and no hardware attestation. Banking apps, some games and
DRM-protected streaming will refuse to run regardless of the compatibility
layer. The sandbox gives compatibility, not certification.

## 7. Meanwhile

The container stays VANILLA. Apps from F-Droid or sideloaded APKs work or
degrade; no Google code runs on the phone at all. That is strictly more private
than sandboxed Play, just less capable — and it costs nothing to keep.

## 8. What changed on 2026-12-20: the image is built for us, in CI

The owner decided how this ships: **no Waydroid fork.** A workflow in our own
repository builds the Android image that carries the Play layer and publishes it
as a download the setup helper can point at. In plain words:

1. A maintainer opens *Actions → "Waydroid sandboxed-Play system image" → Run
   workflow* and picks:
   * `place`: `user-app` (recommended — Play lands in the normal app storage, with
     no special rights) or `system-app` (Play is a built-in app, still without
     privileged rights);
   * `api`: `33` — Android 13, which is what the current stock image is.
2. The job downloads the stock Google-free image, the official Google-signed Play
   apps, checks every checksum, puts the apps into the image in a place that
   grants them nothing, and re-packs it.
3. It publishes two files on a release: the image zip and a small JSON file. That
   JSON is the "channel" the setup helper reads instead of Waydroid's server. The
   phone keeps getting its vendor image from Waydroid, unchanged.
4. Point the helper's system-image channel at that JSON, then run *Settings →
   Android apps → set up* as usual. Same user flow, same button.

What this does **not** do, and why step 4 of §5 is still ahead of us: the apps
arrive without special rights, which is exactly right, but they still cannot
*run* without the compatibility layer that lives inside Android itself. Our image
delivers the apps and the correct permission shape; the layer needs a real
Android build (§5, step 3). Everything about the delivery — channel, checksums,
placement, the audit that proves nothing is privileged — is now automatic.

Two things to expect while testing, before the layer exists: Play services will
not stay running (that is the missing layer, not a broken image), and the install
step writes its progress to `/data/local/tmp/cheip-play-install.log` inside the
container.

The one-line version for the owner: **the plumbing is done and tested offline;
what is left is the ROM work, and there is now a maintained GrapheneOS-layer port
for a current LineageOS to start from instead of a four-year-old snapshot.**

## 9. What changed on 2026-12-25: the layer is a real, published build

The compatibility layer is no longer a plan. It is a published artifact,
`gmscompat-layer-7`, built by CI from GrapheneOS's own Android 13 source (its
last Android 13 release, tag `2023100300`) merged onto our LineageOS 20 base:

* **380 files**, including the GmsCompat app, the prebuilt config APK, and the
  framework hooks Play talks to (`GmsCompat`, `GmsHooks`,
  `ActivityThreadHooks`, the binder and instrumentation call sites).
* **the extra GrapheneOS files those hooks import** — five of them were missing
  from the first published layer and would have stopped the framework from
  compiling at all. CI now adds them every time and proves nothing is left
  unresolved (292 source files, 1024 types, 0 unresolved symbols).
* **13 checks that the layer is wired in, not just present**: every hook is
  present *and called* from the place Android actually calls it, and the config
  APK declares `app.grapheneos.gmscompat.config`.
* **the audit is a gate, not a report.** It runs before any image build, and it
  now fails the run when it should — that sounds obvious, but the first version
  of this pipeline could report green while its own checker had failed, and it
  died on a file-permission mistake instead. Both are fixed and re-tested.

What is still missing is a **machine**, not code: the full Android source build
needs at least 250 GB of disk and about eight hours, and GitHub's free runners
have 145 GB and six. Until we have a bigger runner (or a self-hosted one), no
system image exists, so the phone half — `pm path
app.grapheneos.gmscompat`, the version code and signature check, and a Play
Store that reaches its sign-in page — cannot start.

The one-line version this time: **the layer is built, audited and published;
the image is waiting for a runner big enough to build it.**
