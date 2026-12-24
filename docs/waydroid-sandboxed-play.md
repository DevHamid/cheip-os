# Waydroid on cheip-os: which Android image we run, and whether GrapheneOS-style
# sandboxed Play services can be adapted

Status: research + plan + offline prototype (no phone touched, no image built).
Branch: `waydroid-sandboxed-play`
Evidence: `docs/evidence/waydroid-image-pinned-17.1.txt`,
`docs/evidence/waydroid-image-newest-20.0.txt`

---

## In plain words

Our phone's Android runs an image from 2021, because the helper asks Waydroid's
update server for the *last* entry in a list that is sorted newest-first. So the
phone is on LineageOS 17.1 (Android 10) while the server has been publishing
LineageOS 20 (Android 13) builds. The image is the Google-free VANILLA one: no
Play services, no microG, nothing to sandbox yet.

GrapheneOS's "sandboxed Play services" is not an app you can install. It is a
compatibility layer that lives inside the operating system: about three dozen
patches to Android's own framework, plus a small privileged helper app that
takes over the privileged calls Play services would normally make. The Play
apps themselves stay ordinary, unprivileged, **Google-signed** apps — GrapheneOS
does not sign or modify them (verified against its own repository metadata
below), so there is no "GOS-signed Play" and no signature spoofing anywhere in
this design.

So the honest answer: to get GrapheneOS-style sandboxed Play in Waydroid we have
to build our own Waydroid system image from LineageOS source with that patch set
applied. That is a real ROM project, not a configuration change. The cheaper
alternatives (drop the Play APKs into the running image, or use microG) do not
give a sandbox and do not work as-is on this image either — details below.

Two measured constraints that decide the target version:

* the Play apps GrapheneOS publishes today need **Android 12 or newer**
  (`minSdk 31`; the newest need 35). Android 11 — the only version an existing
  GmsCompat port targets — fits **nothing**;
* the Play packages declare `staticDeps: app.grapheneos.gmscompat >= 1000`, so
  a port must build that app itself under its own platform key.

Therefore the port target is **LineageOS 20 / Android 13**, not 18.1.

---

## 1. Which image our build actually uses

### 1.1 The code path

`devices/xiaomi-beryllium/files/cheip-helper-beryllium`, `setup` action
(lines 105-152) — the beryllium (Mi 6X) helper:

```sh
case "$kind" in
  system) J=https://ota.waydro.id/system/lineage/waydroid_arm64/VANILLA.json ;;
  vendor) J=https://ota.waydro.id/vendor/waydroid_arm64/MAINLINE.json ;;
esac
set -- $(wget -qO- "$J" | python3 -c 'import json,sys; r=json.load(sys.stdin)["response"][-1]; print(r["url"], r["id"])' ...)
```

The same code exists in the generic `system/cheip-helper` (`setup`, lines
375-412) with **`waydroid_arm`** — the 32-bit ARM channel — instead of
`waydroid_arm64`. Both then call

```sh
waydroid init -f -i /var/lib/waydroid/images
```

i.e. no `-s` flag at all: the images are pre-downloaded and unpacked by the
helper, and `waydroid init` only wires them up.

What that means in Waydroid's vocabulary:

| flag | meaning | our value |
| --- | --- | --- |
| `-s` / `--system_type` | `VANILLA` (no Google), `FOSS` (microG), `GAPPS` (Play) | not passed → `VANILLA` by default, and the JSON says `VANILLA` explicitly |
| `-r` / `--rom_type` | `lineage` (default) or `bliss` | `lineage` |
| system channel | `ota.waydro.id/system/lineage/waydroid_arm64/<VARIANT>.json` | `VANILLA.json` |
| vendor channel | `ota.waydro.id/vendor/waydroid_arm64/MAINLINE.json` | vendor images have no variant; `MAINLINE` is the only one |

Channel inventory on 2026-12-20 (`curl` of the three JSONs):

| channel | builds | newest | oldest |
| --- | --- | --- | --- |
| `VANILLA` | 154 | `lineage-20.0-20260927` (912 MB) | `lineage-17.1-20210830` (673 MB) |
| `GAPPS` | 130 | `lineage-20.0-20260927` | — |
| `FOSS` | **0** | — | — |
| vendor `MAINLINE` | 150 | `lineage-20.0-20261022` | `lineage-17.1-20210831` |

`FOSS` is empty on the official server, so `waydroid init -s FOSS` fails with
"no images found" — microG would have to come from a community build anyway.

### 1.2 The picking bug

The channel JSON is sorted **newest first** (verified over all 154 system and
150 vendor entries; timestamps strictly descending). The helper takes
`response[-1]` — the **oldest build still on the server**, from August 2021.
Waydroid's own client takes the newest entry. So:

* system image installed: `lineage-17.1-20210830-VANILLA-waydroid_arm64-system.zip`
  (sha256 `4ed38c67…`, 673 134 096 B)
* vendor image installed: `lineage-17.1-20210831-MAINLINE-waydroid_arm64-vendor.zip`
  (sha256 `9381df60…`, 52 825 428 B)

The helper's sha256 check passes because it compares against the sha256 of that
same (old) entry — the download is correct, the *selection* is wrong. That also
explains why the pin never moved: the oldest entry is stable, so the hash never
changes and `$C/system.done` stays valid forever.

### 1.3 What is inside the installed image (verified, not assumed)

Both zips were streamed into RAM, hashed, and their single ext4 member parsed
directly (`tools/waydroid/waydroid-image-report.py`, no root, no debugfs):

```
== pinned (what the phone runs today) ==
filename:       lineage-17.1-20210830-VANILLA-waydroid_arm64-system.zip
zip sha256:     4ed38c67…  MATCHES OTA
ext4:           blocksize=4096 inodes=98304 label='/'
ro.build.version.sdk=29
ro.build.version.release=10
ro.build.date=Mon Aug 30 15:04:29 UTC 2021
ro.build.type=userdebug
ro.build.flavor=lineage_waydroid_arm64-userdebug
ro.lineage.version=17.1-20210830-VANILLA-waydroid_arm64
vendor:         ro.vendor.build.version.release=10
tree scan:      gms/gapps 0 · microG 0 · gmscompat 0 · signature spoofing 0
privapp files:  /system/etc/permissions/privapp-permissions-platform.xml (AOSP base only)

== newest (what a fixed pick would install) ==
filename:       lineage-20.0-20260927-VANILLA-waydroid_arm64-system.zip
zip sha256:     5fb8179e…  MATCHES OTA
ext4:           blocksize=4096 inodes=6480 label='/'
ro.build.version.sdk=33
ro.build.version.release=13
ro.build.date=Sun Sep 27 04:52:29 CEST 2026
ro.control_privapp_permissions=enforce
priv-app:       34 packages, none Google
tree scan:      gms/gapps 0 · microG 0 · gmscompat 0 · signature spoofing 0
```

So: **the phone runs LineageOS 17.1 = Android 10 (API 29)**, `userdebug`,
VANILLA. Android 13 (API 33) is what the channel now publishes; LineageOS 18.1
would be Android 11.

Consequences for Part 2 that are already visible in the image:

* there is no Play services, no microG, no signature spoofing and no
  compatibility layer to "switch on";
* `ro.control_privapp_permissions=enforce` on the modern image means a Play
  services APK dropped into `/system/priv-app` **without** matching
  `privapp-permissions-*.xml` entries makes the system refuse to boot
  (`PackageManager` throws `IllegalStateException` for the missing allowlist);
* a Play services APK installed as a normal user app gets no privileged
  permissions at all — which is the whole point, and also why it crash-loops
  without a compatibility layer.

---

## 2. How GrapheneOS's sandboxed Play actually works

From GrapheneOS's own documentation (`grapheneos.org/features`,
`grapheneos.org/usage`, `grapheneos.org/source`):

* Play services and Play Store are the **official, Google-signed releases**,
  installed as **ordinary apps in a user/work profile**. "Google Play receives
  absolutely no special access or privileges"; it is not a system app, not a
  shared UID with the OS, and the OS never uses it as a backend.
* What makes that work is **GmsCompat**, a compatibility layer *inside the OS*:
  a small privileged app (`app.grapheneos.gmscompat`, plus `GmsCompatConfig`)
  and framework changes that intercept the privileged calls Play services
  normally makes and answer them in an unprivileged way.
* Play is distributed to devices through the **GrapheneOS app repository**
  (their App Store), which mirrors Google Play — that is how the APKs arrive
  and update as ordinary app updates.
* It is the *opposite* of microG: no signature spoofing, no pretending to be
  Google, no privileged system install. The APKs are the real ones; only their
  environment is taught to behave.

### 2.1 What GrapheneOS actually ships (read from its own repository)

GrapheneOS distributes Play through **its own app repository**
(`apps.grapheneos.org`, served by `releases.grapheneos.org`), whose client is the
GrapheneOS App Store. Its metadata (`metadata.1.0.sjson`, 21 packages, JSON
followed by a 102-byte Ed25519 signature) says, verbatim:

| package | `source` | `staticDeps` | variants today |
| --- | --- | --- | --- |
| `com.google.android.gms` | **Google** | `app.grapheneos.gmscompat >= 1000` | 5; arm64 minSdk 31 (max 34) and 35 |
| `com.android.vending` | **Google** | `app.grapheneos.gmscompat >= 1000` | 5; arm64 minSdk 31/32/34 |
| `com.google.android.gsf` | **Google** | `app.grapheneos.gmscompat >= 1000, android < 35` | 3; minSdk 32/33/34 |
| `app.grapheneos.gmscompat.config` | GrapheneOS | `app.grapheneos.gmscompat >= 1000` | 1 (`179`) |

The APK descriptions are "Official release of Google Play services without
modifications" / "Official release of the Google Play Store without
modifications". **GrapheneOS does not sign Play services**: it mirrors Google's
own signed releases. That settles the question in the task — there is no
GOS-signed Play APK, and nothing here needs signature spoofing.

Reproduce (`tools/waydroid/gos-play-mirror.py`, evidence in
`docs/evidence/gos-play-mirror.txt`):

```sh
python3 tools/waydroid/gos-play-mirror.py --api 33 --abi arm64-v8a
python3 tools/waydroid/gos-play-mirror.py --api 30 --abi arm64-v8a   # 0 variants fit
```

A real download was verified end to end: GMS `244034029` (24.40.34, arm64-v8a,
minSdk 31, maxSdk 34, 151 492 258 B) — its SHA-256 matches the repository's
`apkHashes[0]`, and offline inspection (`apk-inspect.py`) shows the expected
package, SDK levels and a v2+v3 signing block. It requests **358 permissions**,
of which **24 are privileged-class** (`MANAGE_USERS`, `READ_PRIVILEGED_PHONE_STATE`,
`WRITE_SECURE_SETTINGS`, `INSTALL_PACKAGES`…). As an ordinary user app the
platform grants it none of those — which is exactly why the compat layer is
mandatory for it to be usable, and exactly the property we want to keep.

### 2.2 What the layer is made of (measured, not guessed)

The community port `sn-00-x/lineage-gmscompat` (GrapheneOS's patches applied to
LineageOS 18.1, used for the XDA "sandboxed Play in your ROM" guide) contains
**37 patch files** (plus 2 unrelated low-RAM build patches):

| tree | patches | what they do |
| --- | --- | --- |
| `frameworks/base` | 34 | the compat-change hook that activates for GMS packages, the privileged-call hooks (`AppOps`, `DeviceConfig`, `DropBox`, `getImei`, `isIccLockEnabled`, `requestCellInfoUpdate`, user restrictions), foreground-service survival + notification handling for GMS, Dynamite module loading, multi-user support, "force-queryable" for GMS packages |
| `libcore` | 2 | `ZipFile`/`ZipPath` support for opening APKs **by file descriptor** (Dynamite modules) + GMS hooks |
| `bionic` | 1 | linker support for the same fd-path APK loading |

The repository has not moved since **2021-09-24** — it is a dead snapshot of
Android 11, four years behind GrapheneOS's own code.

GrapheneOS's own `platform_packages_apps_GmsCompat` (branches `17`, `17-qpr2`)
is where the current implementation lives, and its structure explains why this
is not a drop-in:

* `Android.bp` builds the app with `platform_apis: true` and sources that
  `import com.android.internal.gmscompat.IGmsCompatLib` — the **framework's own
  hidden API**, which only exists after the framework patches above;
* the helper library (`GmsCompatLib`) is a second APK signed with its own key
  (`gmscompat_lib`) and *loaded into GMS processes* by those hooks;
* the manifest sets `android:versionCode="1011"` — above the `>= 1000` floor
  the Play packages declare — and declares
  `app.grapheneos.gmscompat.SHOW_UI` at `protectionLevel="signature|privileged"`,
  which works on GrapheneOS because the helper is built with the platform key;
* it also carries `gmscompat_config`, the per-module flag overrides that switch
  off Play features which cannot work unprivileged (NFC gesture exchange,
  privileged StatsManager, advanced protection, etc.).

So the port needs, in one build: the 37 patches (forward-ported to Android 13),
the GmsCompat app **and** GmsCompatLib compiled with `platform_apis` under the
build's platform key, and the SELinux policy for both.

Two facts follow directly:

1. **It is not installable.** No APK, no Magisk module, no overlay: the hooks
   live in `framework.jar`/`libcore`/`linker` of the OS image. Community
   attempts to package it as a module all conclude the same thing, and
   LineageOS upstream has refused to carry it.
2. **It is version-bound, and the version is now decided for us.** The patches
   are written against one Android release; the Play packages GrapheneOS
   publishes require **API 31+** (Android 12) and the newest require API 35.
   Android 11 (the existing port) fits none of them; Android 13 (LineageOS 20)
   fits GMS `24.40.34` and three Play Store builds. Android 13 is therefore the
   only sensible target.

### 2.3 What the sandbox still cannot give you

Even on GrapheneOS, functionality that is inherently privileged stays
unavailable, and anything that asks Google to attest the device fails. Inside
Waydroid that is worse: there is no verified boot, no hardware key attestation
and no Play certification, so **Play Integrity / SafetyNet device verdicts fail
regardless of the compat layer**. Banking apps, some games and DRM-protected
streaming will not work even after a successful port. Set expectations on that
before spending weeks on a ROM build.

### 2.4 Why microG is not the shortcut here

microG replaces Play services with a reimplementation that *pretends to be
Google*: it needs **signature spoofing** in the ROM (microG wiki, "Signature
Spoofing"; LineageOS only ships spoofing for microG's own signature in builds
from 2024-02-26), and for push/background behaviour it wants privileged
permissions. Our image (Android 10, 2021) has neither, so microG would also
require a rebuild — with a *worse* security property than GmsCompat, because
every app on the device is then told microG's signature is Google's.

---

## 3. Concrete plan

### Route A — build a Waydroid image with GmsCompat (the faithful adaptation)

Waydroid images are a plain LineageOS build (docs.waydro.id, "Compile Waydroid
— Lineage OS based images"):

```sh
repo init -u https://github.com/LineageOS/android.git -b lineage-20.0 --git-lfs
repo sync build/make
wget -O - https://raw.githubusercontent.com/waydroid/android_vendor_waydroid/lineage-20/manifest_scripts/generate-manifest.sh | bash
repo sync
. build/envsetup.sh && apply-waydroid-patches
lunch lineage_waydroid_arm64-userdebug
make systemimage vendorimage -j$(nproc)
```

So the work is: that tree **plus** the GmsCompat patch set, plus the GmsCompat
app built into it, plus Play APKs installed as user apps on first boot.

Steps, in order:

1. **Build box.** ~200 GB free, 8+ cores, ccache. This is a multi-hour build;
   do it on a runner, never on a phone (cheip-os rule).
2. **Baseline build** of `lineage-20.0` + Waydroid patches, unchanged. Boot it
   in a throwaway Waydroid on a PC to confirm the toolchain produces a working
   image before touching the framework.
3. **Forward-port the patch set** from the LOS 18.1 port to LOS 20:
   `frameworks/base` (34), `libcore` (2), `bionic` (1). Expect real conflicts —
   these touch `ActivityThread`, `PackageManagerService`, `AppOpsService`,
   `NotificationManagerService` and `TelephonyRegistry`, all of which changed
   between 11 and 13. Keep each patch separate; drop what upstream AOSP now
   does natively instead of force-applying it.
4. **Add the GmsCompat app and its library** (`platform_packages_apps_GmsCompat`,
   the branch whose tree matches the target Android — `17`/`17-qpr2` today, so a
   back-port to 13 is part of the work) to the build with the build's own
   platform key so it can hold its privileged permissions, together with
   `GmsCompatLib` (its own certificate, loaded into GMS processes); add both to
   `privapp-permissions-*.xml` (mandatory: `ro.control_privapp_permissions=enforce`
   is set in the image we inspected). Set the helper's `versionCode` above 1000 —
   the Play packages refuse to run below `app.grapheneos.gmscompat >= 1000`.
5. **SELinux**: the compat layer needs its own domain for the helper app; port
   the sepolicy additions from GrapheneOS or the LOS port. Missing policy =
   permission denials in the compat path = Play services crashes again.
6. **Play APKs as user apps.** Take the Google-signed split APKs (Play services
   + Play Store +, on Android < 35, GSF) and install them into `/data` on first
   boot. Nothing goes into `/system`. `tools/waydroid/play-sandbox.sh` already
   does this and audits the result; it needs the image to be Android 12+.
7. **Verify** with `tools/waydroid/sandbox-audit.sh` (below): GMS present,
   *not* in `/system`, zero `signature|privileged` grants, Play Store can log in,
   and a test app that uses FCM receives a push.
8. **Ship** as a new image variant + an OTA channel we control, so `cheip-helper`
   downloads ours instead of `ota.waydro.id` (see 4.1).

Effort: the baseline build is a day of environment work; the patch port is the
real cost (the 18.1→20 jump touches exactly the services these patches modify)
— budget weeks, not hours, and treat step 3 as the go/no-go gate.

### Route B — keep VANILLA (recommended default while Route A is not done)

Nothing to do: the phone already runs VANILLA. Apps that need Play are
installed as APKs from F-Droid or sideloaded and either work or degrade; no
Google code runs on the device at all. This is strictly more private than
sandboxed Play, less capable, and costs nothing.

**Recommendation:** fix the OTA pick (4.1) now, move the phone to Android 13
VANILLA when there is a maintenance window, and treat Route A as its own
project with its own card — not as a configuration change to the current setup.

---

## 4. What was changed on this branch

### 4.1 `tools/waydroid/` — inspection and picking, usable today

| tool | purpose |
| --- | --- |
| `zip-range.py URL` | read a remote zip's central directory over HTTP range requests: member names, compressed/uncompressed sizes, CRC — proves what a 700 MB image contains without downloading it |
| `zip-member.py URL MEMBER DEST` | stream one member out of a remote zip, so peak disk use is the image only |
| `ext4img.py IMAGE ls/cat/walk/stat PATH` | read a raw ext4 image with no root and no e2fsprogs (64bit, extents, htree directories) |
| `waydroid-image-report.py --kind system|vendor --variant … --pick newest|last` | end-to-end: pick a build from the channel JSON, verify the sha256, decompress in RAM, print build.prop identity, `ls`/`cat` inside the image and scan the tree for GMS/microG/GmsCompat/privapp/spoofing |
| `gos-play-mirror.py [--api N --abi ABI] [--local APK]` | read GrapheneOS's Play repository metadata: source, signing certs, `staticDeps`, and which variant fits a given API level/ABI; `--local` checks a downloaded APK's hash against the repository entry |
| `apk-inspect.py APK...` | read an APK with no aapt/apksigner: package, versionCode, min/target SDK, `sharedUserId`, ABIs, v1/v2/v3 signatures, and requested permissions split into dangerous / privileged / signature groups |
| `play-sandbox.sh --dir DIR [--dry-run]` | on the phone: install Play APKs as ordinary user apps inside the container (`pm install-create/write/commit`), then prove they landed in `/data/app` and hold no privileged grant |
| `ota-json.py` | write the OTA JSON cheip-helper reads (`url` + sha256 `id` + size) for a zip we host, and verify a published entry by downloading and hashing it |
| `sandbox-audit.sh` | on the phone (inside the container): which packages are present, where they live, and which privileged permissions they actually hold — the acceptance test for Route A |

Reproduce the two evidence files exactly:

```sh
python3 tools/waydroid/waydroid-image-report.py --kind system --variant VANILLA --pick last \
  > docs/evidence/waydroid-image-pinned-17.1.txt
python3 tools/waydroid/waydroid-image-report.py --kind system --variant VANILLA --pick newest \
  --ls /system/priv-app --ls /system/etc/permissions \
  --cat /system/etc/permissions/privapp-permissions-platform.xml \
  > docs/evidence/waydroid-image-newest-20.0.txt
```

(`--pick last` is cheip-helper's current behaviour; `--pick newest` is what the
helper should do.)

### 4.2 What the offline prototype actually proved

No phone and no Waydroid install were available on this machine (no root, no
`lxc-attach`, no `waydroid`), so the prototype ran against real data instead of
a running container. What was executed, and what came back:

| step | what ran | result |
| --- | --- | --- |
| image identity | `waydroid-image-report.py` on both channel ends | phone image = LOS 17.1 / Android 10 / VANILLA, no GMS; channel head = LOS 20 / Android 13 |
| Play availability | `gos-play-mirror.py --api 33 --abi arm64-v8a` | GMS `24.40.34` (minSdk 31, maxSdk 34) and 3 Play Store builds fit Android 13 arm64 |
| version floor | `gos-play-mirror.py --api 30 --abi arm64-v8a` | **0 variants fit** — Android 11 is dead for this approach |
| APK download | 151 MB GMS base APK from `apps.grapheneos.org` | SHA-256 matches the repository's `apkHashes[0]` exactly |
| APK content | `apk-inspect.py` | package/versionCode/SDK as published; v2+v3 signing block; 358 permissions, 24 privileged-class |
| install path | `play-sandbox.sh --dry-run` | the exact `pm install-create/write/commit` sequence, per package, with base-first ordering; exit 0 |

Not proven, because it needs hardware: that `pm install-commit` accepts these
APKs on a real Android 13 Waydroid image, and that Play services then behaves.
That is the first thing to run once an Android 13 image exists.

### 4.3 The one-line fix this research implies

In `devices/xiaomi-beryllium/files/cheip-helper-beryllium` and
`system/cheip-helper`, `["response"][-1]` → `["response"][0]`, and the cached
`$C/$kind.done` stamps need invalidating (they pin the old image forever).

Not applied here on purpose: switching the phone from Android 10 to Android 13
is a 900 MB download and a full data reset, which is the owner's call, and it
must be sequenced with the Waydroid data migration. Tracked as a follow-up card.

### 4.4 How the image would reach the phone: two integration routes

Both the generic helper (`system/cheip-helper`, lines 375-376, which uses the
**`waydroid_arm`** 32-bit channel) and the beryllium helper
(`waydroid_arm64`) only need two JSON URLs plus `waydroid init -f -i`. The
helper downloads, checks `sha256 == id`, unzips one member into
`/var/lib/waydroid/images`, runs `waydroid init`, then edits `waydroid.cfg`
properties. That narrows the shipping question to how a custom `system.img`
gets in.

| | Route A — host our own OTA | Route B — post-init injection |
| --- | --- | --- |
| mechanism | point the two `J=` URLs at our JSON; `system` comes from us, `vendor` stays `MAINLINE` | keep the stock download; after `waydroid init`, mount `system.img`, add files, repack |
| helper change | two URL constants (+ the `response[-1]` → `response[0]` fix) | a new post-init step, mount/repack tooling, and a re-run on every stock image update |
| user flow | identical to today: "Android apps → setup" | identical, but a much longer, riskier setup step on a 1 GB phone |
| image we serve | ~900 MB `system.img` zip, unchanged format | none |
| can it deliver sandboxed Play? | **yes** — the framework patches, GmsCompat, GmsCompatLib and SELinux policy are simply part of the build | **no** — see below |
| failure modes | we must publish and keep the JSON/zip; helper still works if our host is down only at first setup | repacking a 2 GB ext4 on-device (free space, partial writes), and stock-image updates silently revert it |

Route B's fatal problem is the premise: **GmsCompat is not an app that can be
injected into `/system`**. It is 37 patches inside `framework.jar`, `libcore`
and the linker, plus an app compiled against the framework's hidden API. Adding
the Play APKs to `/system/priv-app` in a stock image does the opposite of the
goal: it hands Play services the privileged permissions (`privapp-permissions`
allowlist + `ro.control_privapp_permissions=enforce` decides whether the image
boots at all), so the result is neither sandboxed nor functional.

Recommendation: **Route A**, and only after the Android 13 baseline image builds
and boots unmodified. `tools/waydroid/ota-json.py` already writes and verifies
the JSON half of the channel:

```sh
python3 tools/waydroid/ota-json.py --kind system --variant CHEIP --version 20.0 \
  --zip lineage-20.0-CHEIP-waydroid_arm64-system.zip \
  --url https://<host>/lineage-20.0-CHEIP-waydroid_arm64-system.zip \
  --out VANILLA.json          # then verify the published entry
python3 tools/waydroid/ota-json.py --check VANILLA.json
```

---

## 5. Owner decision (2026-12-20): the image is built in this repository's CI

Decision: **no `waydroid/waydroid` fork.** The modified system image is produced
by a workflow in this repository, which downloads the stock VANILLA system image,
injects the Play layer, repacks it, and publishes the zip **and** the OTA JSON on
a GitHub release tagged `waydroid-sandbox-<run>`. `cheip-helper` then points its
system-image URL at that release asset; the vendor image keeps coming from
`ota.waydro.id` (`MAINLINE`). A Waydroid fork stays reserved for container-runtime
changes, never image content.

### 5.1 The pipeline

| piece | file | what it does |
| --- | --- | --- |
| layer fetch | `tools/waydroid/gos-play-fetch.py` | picks the newest variant of each Play package that fits `--api`/`--abi` in GrapheneOS's repository, downloads every file (base APK + splits), verifies each SHA-256 against the repository metadata, writes `layer.json` |
| image build | `tools/waydroid/inject-play-layer.py` | channel JSON → newest build → download → sha256 vs OTA `id` → extract `system.img` → grow the ext4 (`resize2fs`) → inject the layer with `debugfs` (mode, uid/gid, `security.selinux`) → `e2fsck` → repack a single-member zip → OTA JSON → offline verification |
| CI | `.github/workflows/waydroid-sandbox-image.yml` | `workflow_dispatch` (channel, api, placement, grow, publish) on `ubuntu-24.04`; uploads the build log as an artifact and, when publishing, creates the release with `gh release create` |
| local test | `tools/waydroid/test-inject-local.sh` | builds a 160 MB ext4 that mimics a Waydroid `system.img`, runs both placements through the real builder, verifies the result, serves the zip over HTTP and runs the helper's own download + sha256 check |

The release asset **must stay under 2 GiB** (GitHub's per-asset cap). The stock
zip is 912 MB and the unpacked `system.img` 1.86 GiB, so the repacked zip lands
around 1.0–1.2 GB — the builder refuses to write an oversized asset rather than
fail at upload time. Runner disk budget for the job: source zip 0.9 GB +
`system.img` 1.86 GB + growth 0.8 GB + output zip ~1.2 GB ≈ 4.8 GB peak, which
is why the workflow frees the runner's preinstalled toolchains first.

### 5.2 The two placements, and the privilege each one buys

| | `--place user-app` (default) | `--place system-app` |
| --- | --- | --- |
| where the APKs live | `/system/etc/cheip-play/<package>/` — a path the package manager never scans | `/system/app/<package>/` |
| how they get installed | a one-shot init service (`/system/etc/init/cheip-play.rc` → `install.sh`) runs `pm install-create/write/commit` after `sys.boot_completed`, so they land in `/data/app` | scanned at boot, no install step |
| what the platform grants | exactly what an app the user installed from a store gets: no privileged permissions, no `privapp-permissions` entry, no shared UID | the same permission set, **but** as a *system* app: not uninstallable, exempt from some restrictions, updated in place |
| `privapp-permissions` written? | no | no |
| GrapheneOS's model? | yes — Play is an ordinary app in the user's data partition | no, closer to the GAPPS image |

Neither placement touches `/system/priv-app`, so the sandbox invariant is
mechanical and checkable offline: **no Google package appears in
`/system/priv-app`, and no allowlist entry names one**. That is what
`--verify` asserts on the built zip (plus: single `system.img` member, `e2fsck`
clean, payload present, installer present).

### 5.3 What was actually run

`docs/evidence/waydroid-image-build-local.txt` is the verbatim output of
`tools/waydroid/test-inject-local.sh` and of a real layer fetch:

| step | result |
| --- | --- |
| build `user-app` on a synthetic Waydroid-shaped ext4 | grow 168 MB → 252 MB, 3 APK files injected into `/system/etc/cheip-play`, installer + `init.rc` in place, `e2fsck` clean, zip repacked (single member), OTA JSON written, verify **PASS** |
| build `system-app` on the same stock image | 2 packages in `/system/app`, `/system/priv-app` untouched, verify **PASS** |
| injected file metadata | `debugfs ea_list` → `security.selinux = u:object_r:system_file:s0`; mode `100644`, uid/gid 0; directories `40755` |
| helper compatibility | zip served over HTTP, `ota-json.py --check` downloaded it, `size` and `sha256` matched the JSON entry the helper reads (`response[-1]`) |
| real layer fetch | `gos-play-fetch.py --api 33 --abi arm64-v8a --packages gsf` → GSF `33` (7 309 894 B), SHA-256 identical to the repository metadata |

Not run here, on purpose: the real 912 MB image (this host has 2 GB free and no
root) and a boot of the result (needs a Waydroid host). The workflow does the
first; the second is the on-device acceptance test in §4.2.

### 5.4 The honest limit: placement is not compatibility

The pipeline above gets two of the three properties right — the Play code is
Google's unmodified signed APK, and it holds no privilege the image grants. The
third property, the one that makes Play *run*, is the compatibility layer, and
that lives in `framework.jar`, `libcore` and the linker of the image. It is not
files; it cannot be injected into a stock image. So this release is a **delivery
vehicle with the correct privilege shape**, not a working Play stack: on a stock
LineageOS 20 image the sandboxed APKs will not be usable until the system image
itself is built from LineageOS source with the patch set applied (§3, Route A).

That is worth saying plainly because the alternative — dropping the same APKs
into `/system/priv-app` with an allowlist — is the one arrangement that *does*
work today (it is what the stock GAPPS channel is), and it is precisely the
privilege the sandbox exists to remove.

### 5.5 The source-build lane got much cheaper (evidence, 2026-12-20)

While this was being written, a maintained port of GrapheneOS's layer to a
current LineageOS tree appeared and is running on hardware:
`coffeegrind123/cancunf-lineage24-hardened` (LineageOS 24.0, AOSP
`android-17.0.0_r1`), whose `docs/06-gmscompat-port.md` records the whole port —
which commits, from which GrapheneOS branches, in which order, and what broke on
the way. As of build 68 (2026-12-20) its own status line reads: GmsCore runs
sandboxed, FCM registers, Play Store sign-in and installs work.

Three facts from it that change our plan:

* the layer is **not 37 patches in one tree** but ~80 commits in `frameworks/base`
  plus commits in 10+ other repos (AppSearch, Bluetooth, Connectivity, Nfc, StatsD,
  Wifi, DownloadProvider, TelephonyProvider, `system/tools/aidl`, …), found by
  blame-tracing and class-reference checks — a port is a cherry-pick exercise
  against a known list, not research from scratch;
* `GmsCompatConfig` (the flag set the Play packages expect) **names framework
  classes and methods it will stub**; on a `userdebug` build the config is parsed
  strictly, so one missing class means the layer refuses to start. This is another
  reason image injection cannot work: the config and the framework it names must
  ship in the same build;
* a package-parser-cache commit is mandatory: the layer keys on a package ID set
  while parsing the APK, and the parser cache does not carry it, so without the
  cache disabled Play works only on the first boot after an update.

Consequence for the source-build lane: the cost moves from "write the port" to
"choose the branch Waydroid can build". Waydroid's image scripts target
`lineage-20` (Android 13); the maintained port targets Android 17. The go/no-go
gate for that lane is therefore whether the Waydroid patches apply to a
`lineage-24` tree; if they do not, the port has to be walked back two Android
releases, which is the expensive direction. Tracked as its own card — it is a
ROM project, not a configuration change.

---

## 5.6 How the phone is told to use this image (implemented 2026-12-24)

The release note asks `cheip-helper` to point its system-image channel at the
release's `VANILLA.json`; the merged helper still hardcoded
`https://ota.waydro.id/system/lineage/$A/VANILLA.json`, so `android setup`
fetched upstream VANILLA no matter what the release published. Now:

| step | command | what it does |
| --- | --- | --- |
| choose the image | `cheip-helper waydroid-system <url of a VANILLA.json>` | writes `/etc/cheip/waydroid-system.json` |
| back to upstream | `cheip-helper waydroid-system upstream` | removes that file |
| install | `cheip-helper android setup` | downloads, checks `sha256 == id`, unpacks into `/var/lib/waydroid/images`, `waydroid init -f -i` |

`wd_system_json()` in `system/cheip-helper` reads the file (first line, CRLF and
surrounding spaces tolerated) and falls back to upstream when it is missing,
empty or not an http(s) URL, so a bad file cannot break the setup. The **vendor**
channel is deliberately not overridable: there is no CHEIP vendor build.
`android setup` logs `system image channel: <url>` into
`/run/cheip-android-setup.log`. `tools/waydroid/helper-channel-test.sh` runs 8
checks against the real function (extracted from the helper, not copied) and
pins the vendor line to upstream.

The on-device acceptance test is
`devices/xiaomi-wayne/tools/waydroid-live-test.sh`, run as root **on the phone**:
it verifies the zip against the JSON, refuses when the rootfs cannot hold both
images, installs, boots, proves `sys.boot_completed`, reads the active `GLES:`
renderer, opens the Store, installs one APK and writes one evidence file per
step under `/var/log/waydroid-live-test-<ts>/`. Sign-in is a human step and is
reported as UNPROVEN. **Not yet run on a phone** as of 2026-12-24 — the handset
was unreachable from the dev box; see `devices/xiaomi-wayne/PROGRESS.md`.

---

## 6. Evidence index

* `docs/evidence/waydroid-image-build-local.txt` — the CI pipeline's builder and
  verifier run end to end on a synthetic Waydroid-shaped ext4 (both placements,
  `e2fsck` clean, OTA JSON served over HTTP and hash-checked), the SELinux label
  on an injected APK, and a real Play-layer fetch from GrapheneOS's repository.
* `docs/evidence/waydroid-image-pinned-17.1.txt` — the image the phone runs:
  OTA entry, sha256 match, Android 10 / LineageOS 17.1, no GMS/microG/compat.
* `docs/evidence/waydroid-image-newest-20.0.txt` — the current channel head:
  Android 13, `privapp` enforcement on, 34 priv-apps, none Google.
* `docs/evidence/helper-image-pick.txt` — the helper code that chooses
  `response[-1]` and pre-downloads the images (the root cause of the pin).
* `docs/evidence/gos-play-mirror.txt` — GrapheneOS Play repository metadata:
  `source: Google`, `staticDeps: app.grapheneos.gmscompat >= 1000`, variant
  matrix for API 33 and the empty API 30 result.
* `docs/evidence/gos-play-local-apk.txt` — a real GMS APK checked against the
  repository (hash match) and inspected offline (SDK, signatures, permissions).
* `docs/evidence/gmscompat-patch-inventory.txt` — the 37-patch inventory of the
  community port, grouped by tree, with the repository's last-push date.
* Live channel JSONs: `https://ota.waydro.id/system/lineage/waydroid_arm64/{VANILLA,GAPPS,FOSS}.json`,
  `https://ota.waydro.id/vendor/waydroid_arm64/MAINLINE.json`.
* GrapheneOS Play repository: `https://apps.grapheneos.org/metadata.1.0.sjson`
  (JSON + 102-byte Ed25519 signature), client `github.com/GrapheneOS/AppStore`.
* GrapheneOS: `grapheneos.org/features#sandboxed-play-services`,
  `grapheneos.org/usage#sandboxed-google-play`, `grapheneos.org/source`.
* GmsCompat source: `github.com/GrapheneOS/platform_packages_apps_GmsCompat`;
  community port with the 37-patch inventory:
  `github.com/sn-00-x/lineage-gmscompat`.
* Waydroid build docs: `docs.waydro.id/development/compile-waydroid-lineage-os-based-images`.
* microG signature spoofing requirement: `github.com/microG/GmsCore/wiki/Signature-Spoofing`.
