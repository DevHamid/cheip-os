> **Retarget (2026-12-25, owner decision):** the target base for this lane is
> **Android 13 / LineageOS 20.0 (API 33)**, derived from GrapheneOS release tag
> `2023100300` (`TQ3A.230901.001`), AOSP `android-13.0.0_r75`. Sections below
> that mention Android 16 / A16 or A17 are the earlier investigation notes and
> are kept as history only. Android 16/17 would be picked only if a maintained
> GrapheneOS source lane for them were available; it is not today.

# GrapheneOS sandboxed Play on Waydroid: feasibility report

Status: **feasibility only - nothing was built.** Written 2026-12-21 by a
research worker, then spot-checked by the orchestrator against the live GitHub API
the same day: `GrapheneOS/platform_packages_apps_GmsCompat`, `platform_bionic` and
`platform_libcore` expose only the branches `17` and `17-qpr2` (no Android 13
lane), and `waydroid/android_vendor_waydroid` exposes `lineage-17.1`,
`lineage-18.1`, `lineage-20` and `dev/lineage-23.2` (no `lineage-24`).

Short version: the compatibility layer is not a file that can be dropped into the
Waydroid system image. It needs a full Android source build with framework hooks,
and no maintained GrapheneOS branch exists for the Android 13 base that Waydroid's
arm64 image uses.

# Feasibility: GrapheneOS sandboxed Play on Waydroid

**Decision:** a real sandboxed-Play port is a platform source build, not an APK injection. The Android 13/API 33 base is the more compatible starting point for this phone, but the required current, coherent GrapheneOS Android 13 source lane is not available: the current app/framework branches and the maintained community port are Android 17. Treat API 33 as a forward-port project with **no-go until a CI patch-apply + compile gate succeeds**. Do not call an injected APK image “sandboxed Play.”

This report uses upstream source and docs plus the repository's own line-numbered research. No build, device operation, commit, or push was performed.

## 1. What is the compatibility layer

GrapheneOS describes sandboxed Google Play as the official Play apps running as regular sandboxed apps, with an OS compatibility layer providing their missing platform behaviors; its guide says the layer supports Play Store installation and sign-in-based use.[GrapheneOS usage guide](https://grapheneos.org/usage#sandboxed-google-play) The Play apps themselves can be mirrored unmodified and checksum-verified: this repository's fetcher explicitly does so, and explicitly says `app.grapheneos.gmscompat` is a platform app that cannot be installed this way (`tools/waydroid/gos-play-fetch.py:4-20,39-48`). The injector likewise says framework/libcore/linker plus a platform-signed helper are not files that can be dropped into a stock image (`tools/waydroid/inject-play-layer.py:26-31`).

The user's device target is a stock Waydroid arm64 LineageOS 20 / Android 13 / API 33 image; local evidence and its API level are documented at `docs/waydroid-sandboxed-play.md:130-140`. The existing Play-layer injection workflow does not add compatibility hooks (`docs/waydroid-sandboxed-play.md:518-527`).

## 2. Repo inventory and API-33 branch status

“Required” below means required for the maintained port shape and platform build, not that every feature in each repo is needed for a minimal sign-in demo. The Android 17 community port lists these code and build dependencies explicitly in its port ledger.[Community port ledger](https://raw.githubusercontent.com/coffeegrind123/cancunf-lineage24-hardened/main/docs/06-gmscompat-port.md) GrapheneOS's manifest names the app/config repos and identifies the source-tree branch as `17` with AOSP `android-17.0.0_r1`.[GrapheneOS Android-17 manifest](https://github.com/GrapheneOS/platform_manifest/blob/17/default.xml)

| GrapheneOS repo / project | Contribution | API 33 status and recommendation |
|---|---|---|
| [`platform_packages_apps_GmsCompat`](https://github.com/GrapheneOS/platform_packages_apps_GmsCompat) | Platform app `app.grapheneos.gmscompat`, UI/service logic, `GmsCompatLib` helper library loaded into GMS processes, and source `gmscompat_config`. It is built with `platform_apis: true`; its `Android.bp` requires `GmsCompatConfig`, `GmsCompatLib`, default-permissions and sysconfig modules.[Android.bp](https://github.com/GrapheneOS/platform_packages_apps_GmsCompat/blob/17/Android.bp) | **No maintained API-33 branch found.** Current branch listing exposes `17` and `17-qpr2`, not `13`.[branches](https://github.com/GrapheneOS/platform_packages_apps_GmsCompat/branches/all) The project has historical Android-13-era commits, but using them means pinning a 2023 snapshot and backporting/fixing it, not using a supported current branch. |
| [`platform_external_GmsCompatConfig`](https://github.com/GrapheneOS/platform_external_GmsCompatConfig) | Prebuilt config APK built from GmsCompat's `config-holder` data; contains runtime compatibility configuration and a substantial portion of shims.[repo description](https://github.com/GrapheneOS/platform_external_GmsCompatConfig) | **No matching current API-33 branch evidenced.** Repo description points to `platform_packages_apps_GmsCompat/tree/15/config-holder`; current manifest tracks its `17` line. API 33 would need an old matching config artifact or a rebuilt config-holder from a pinned legacy snapshot. Config must match framework stubs/classes (port evidence below). |
| [`platform_packages_apps_AppCompatConfig`](https://github.com/GrapheneOS/platform_packages_apps_AppCompatConfig) | Source app/generator for GrapheneOS app-compatibility configuration (not GmsCompat's core Play shim). | **No API-33 match established.** Current release uses Android SDK/target 37 (Android 17), and its repository is listed in the 17 manifest.[releases](https://github.com/GrapheneOS/platform_packages_apps_AppCompatConfig/releases)[manifest](https://github.com/GrapheneOS/platform_manifest/blob/17/config.yml) Optional for first Play sign-in/install milestone; add only if ported app-compat settings/policies are wanted. |
| [`platform_external_AppCompatConfig`](https://github.com/GrapheneOS/platform_external_AppCompatConfig) | Prebuilt data/config APK counterpart to AppCompatConfig. | **No API-33 match established.** Current manifest uses the Android-17 tree; optional to core GmsCompat bootstrap. Do not bundle a newer artifact into API 33 without format/API compatibility validation. |
| [`platform_frameworks_base`](https://github.com/GrapheneOS/platform_frameworks_base) | Main hooks and hidden framework API (`com.android.internal.gmscompat.IGmsCompatLib` and many call interception, package, service, notification, install, etc. hooks). A GmsCompat commit introduces framework hooks; the modern port records a large dependency closure, not just the old 34 patch files.[initial GmsCompat framework commit](https://github.com/GrapheneOS/platform_frameworks_base/commit/13768a6a9ae4d41dc8c699d7c5c3ef9cc2622b6b)[port ledger](https://raw.githubusercontent.com/coffeegrind123/cancunf-lineage24-hardened/main/docs/06-gmscompat-port.md) | GrapheneOS historically had Android-13 commits (AOSP TQ2A-era history linked from the GmsCompat framework commit), but the maintained port source is now 17. **No single drop-in API-33 patch series**: forward port and resolve dependencies. |
| [`platform_libcore`](https://github.com/GrapheneOS/platform_libcore) | Java/core-library hooks and fd-based APK/Dynamite loading support. | **No current branch 13 exposed.** Branch listing has `17`, `17-qpr2`.[branches](https://github.com/GrapheneOS/platform_libcore/branches/all) Historical Android-13 patches exist in the older history; validate/adapt or use the newer community port's reviewed patch list. |
| [`platform_bionic`](https://github.com/GrapheneOS/platform_bionic) | Linker support for opening zip/APK paths through file descriptors, required for Dynamite modules without weakening the GMS SELinux sandbox.[commit rationale](https://github.com/GrapheneOS/platform_bionic/commit/17e9a9a86a2e3e64ebacdf14af7ca2a68e03eb4a) | **No current branch 13 exposed.** Branch listing has `17`, `17-qpr2`.[branches](https://github.com/GrapheneOS/platform_bionic/branches/all) Must port the behavior to API 33 if Dynamite compatibility is in scope. |
| [`platform_art`](https://github.com/GrapheneOS/platform_art) | ART integration for dex-from-fd and platform API access for GmsCompatLib; included in the modern port ledger (commit groups at `docs/06-gmscompat-port.md`, “Other repos”). | **No current API-33 lane demonstrated.** Android-17 port uses branch-matched changes; port only dependencies actually required by the selected API-33 GmsCompat code, but don't omit fd/ART path without test evidence. |
| [`platform_build`](https://github.com/GrapheneOS/platform_build) / AOSP `build/make` | Include the app in product, signing-key mapping for `gmscompat_lib`, and package build integration. Modern port cites explicit build/make changes in its “Other repos” section. | **Not a standalone app-only build.** Apply only compatible product/key changes to LOS20 build/make. Platform signing is generated/owned by this build; never reuse or claim GrapheneOS release signing. |
| [`platform_frameworks_native`](https://github.com/GrapheneOS/platform_frameworks_native) | A small native framework behavior change needed by ported layer (`doDump()` in modern port ledger). | Android-17 port change is known; API-33 need must be dependency-checked. Conditional, not a proven universal sign-in prerequisite. |
| [`platform_frameworks_opt_telephony`](https://github.com/GrapheneOS/platform_frameworks_opt_telephony) | OTP-SMS broadcast/API handling to GMS and exported package-based token API (modern port ledger). | API-33 equivalent need must be confirmed against target source. Include for broad GMS sign-in/OTP behavior, but SMS-dependent auth cannot be assumed to work in Waydroid. |
| `packages/modules/AppSearch` | SafeParcel build/API permission needed by GmsCompat app (modern port ledger). | Conditional on selected app branch/dependency versions; platform build may need compatibility work on API 33. |
| `packages/modules/Bluetooth` | GMS-facing shims/stubs. | Conditional for Bluetooth functionality, not minimum account sign-in. |
| `packages/modules/ConfigInfrastructure` | DeviceConfig hooks. | Likely part of broad compat closure; port only with matching target module source and tests. |
| `packages/modules/Connectivity` | ConnectivityManager/Nearby/NSD compatibility methods. | Broad compatibility, not proven minimum sign-in requirement. |
| `packages/modules/Nfc` | NFC enable shim. | Optional feature behavior; Waydroid NFC availability is device/host dependent. |
| `packages/modules/Permission` | Restart behavior after permission changes. | Broad behavior; Android-17 community port explicitly adapts out a GrapheneOS-only `OTHER_SENSORS` permission. API 33 port needs its own adaptation. |
| `packages/modules/StatsD` | `IStatsManagerService` stubs. | Include if the selected GmsCompat config requires these named hooks; strictly validate config-to-class/method match. |
| `packages/modules/Wifi` | Wi-Fi compatibility hooks (modern port includes its own and NetworkLocation-related commits). | Hardware/container Wi-Fi integrations differ; not a demonstrated sign-in blocker. |
| `packages/providers/DownloadProvider` | Harmless notification-class compatibility. | Include only if target GmsCompat flow needs the current hook. |
| `packages/providers/TelephonyProvider` | OTP-SMS access for GMS clients. | Conditional; container telephony often lacks a usable SIM/modem path. |
| `system/sepolicy` | SELinux integration; modern port sets GMS to `untrusted_app` (rather than a privileged `gmscore_app` domain). | Required. Port the compatible policy and validate denials; do not grant Play privileged/system privileges to bypass missing hooks. |
| `system/tools/aidl` | Exposes transaction constants/Stub.Proxy classes used across platform boundary. | Conditional build dependency; port if API-33 compilation demands it. |
| `tools/metalava` | API lint compatibility for unflagged GrapheneOS-specific APIs; modern port carries a small lint adjustment. | Conditional on exact API definitions and build failure. |
| `packages/apps/LogViewer` | GrapheneOS crash-detail UI invoked by GmsCompat's crash notification. | Optional for Play sign-in/install; omit or adapt its references/UI when porting. |
| `packages/apps/Settings` | Settings links/UI for GmsCompat settings and app compatibility. | Optional for a first sign-in/install demo; can add after core behavior works. |
| `packages/apps/AppCompatConfig` + `external/AppCompatConfig` | App behavior configuration distribution. | Optional for first Play milestone (see above). |
| `external/vanadium` (GitLab `platform_external_vanadium`) | Chromium browser, WebView, and library prebuilts, per GrapheneOS source list.[source list](https://grapheneos.org/source) | **Optional to the compatibility layer.** Not a GmsCompat framework dependency in the reviewed port inventory. Android 13-compatible WebView/browser integration would need a separately pinned Vanadium version/build lane. AOSP/Lineage WebView/browser may serve basic interactive login, but successful sign-in with that exact WebView on Waydroid is **unproven**; do not state Vanadium is required or guaranteed unnecessary. |
| `platform_external_AppStore` | GrapheneOS App Store client/prebuilt used to install/update GrapheneOS-hosted Play packages.[source list](https://grapheneos.org/source)[usage guide](https://grapheneos.org/usage#sandboxed-google-play) | **Optional.** The user’s `gos-play-fetch.py` can fetch APKs/splits from GrapheneOS metadata and verify hashes (`tools/waydroid/gos-play-fetch.py:4-20,91-126`). AppStore is distribution/update UX, not the framework compatibility engine. |

**Exactness caveat:** the full current port is not “~80 base commits + a few apps.” Its public ledger enumerates the framework infrastructure + GmsCompat commits, then at least 14 additional platform/module/provider/policy/tool repos, plus config projects; it also records extra location-provider work separately.[community port ledger](https://raw.githubusercontent.com/coffeegrind123/cancunf-lineage24-hardened/main/docs/06-gmscompat-port.md) That ledger is the defensible inventory for the Android-17 port. It is **not** a ready-made Android-13 patch series. The older `sn-00-x/lineage-gmscompat` snapshot counts 34 frameworks/base + 2 libcore + 1 bionic patches, per this repository's measured inventory (`docs/waydroid-sandboxed-play.md:217-230`); those 37 counts must not be substituted for the much larger modern dependency closure.

### API 33 branch finding

The target's exact upstream Waydroid manifest lane is `lineage-20` and selects patch/manifests by SDK 33 (`docs.waydroid.id` build guide; Waydroid's own `lineage-20` tree lists `base-patches-33` and `manifests-33`): [Waydroid compile guide](https://docs.waydro.id/development/compile-waydroid-lineage-os-based-images), [patch directory](https://github.com/waydroid/android_vendor_waydroid/tree/lineage-20/waydroid-patches), [manifest scripts](https://github.com/waydroid/android_vendor_waydroid/tree/lineage-20/manifest_scripts). This aligns with Android 13 but does **not** supply GmsCompat. In contrast, the live GrapheneOS GmsCompat, bionic, and libcore branch pages currently expose only Android 17 lines, and the app source `Android.bp` is branch 17.[GmsCompat branches](https://github.com/GrapheneOS/platform_packages_apps_GmsCompat/branches/all)[bionic branches](https://github.com/GrapheneOS/platform_bionic/branches/all)[libcore branches](https://github.com/GrapheneOS/platform_libcore/branches/all) GrapheneOS release notes say Android 13 stopped being actively developed upstream when Android 14 replaced it in October 2023.[GrapheneOS release history](https://grapheneos.org/releases) Therefore: no current coherent GrapheneOS API-33 branch matrix was found; a historical 2023 commit base is not an actively supported solution.

## 3. Can Waydroid's patches coexist with the Android-17 community target?

**Upstream Waydroid patch set: NO-GO / not established.** The official Waydroid compile guide initializes `LineageOS lineage-20.0`, downloads vendor manifests from `android_vendor_waydroid/lineage-20`, then runs `apply-waydroid-patches`; its corresponding patch tree contains SDK-specific `base-patches-33`, not an SDK-37/Android-17 series.[Waydroid compile guide](https://docs.waydro.id/development/compile-waydroid-lineage-os-based-images)[Waydroid SDK33 patch tree](https://github.com/waydroid/android_vendor_waydroid/tree/lineage-20/waydroid-patches) Its patch-resolution doc describes conflicts as a manual per-patch resolution task, not forward compatibility.[manual patch resolution](https://docs.waydro.id/development/manual-patch-resolution)

The community GmsCompat target is LineageOS 24 / AOSP `android-17.0.0_r1`; that is explicit in its port document and GrapheneOS manifest.[community port](https://raw.githubusercontent.com/coffeegrind123/cancunf-lineage24-hardened/main/docs/06-gmscompat-port.md)[GrapheneOS manifest](https://github.com/GrapheneOS/platform_manifest/blob/17/default.xml) Waydroid's own `android_vendor_waydroid` repository exposes `lineage-20` as the active branch in the checked page, not an upstream `lineage-24` branch.[Waydroid repo](https://github.com/waydroid/android_vendor_waydroid) The WayDroid-ATV fork reports a later `lineage-23.2` branch and SDK36 patch set, still not SDK37/API-17.[ATV fork](https://github.com/WayDroid-ATV/android_vendor_waydroid)[SDK36 patch evidence](https://github.com/minhmc2007/WayDroid_Patches)

**Decision: no-go for assuming the official Waydroid patch set applies to LOS24/Android17.** A different fork/build has working Waydroid integration in Android-17, but it is not evidence that the original `lineage-20` patch series applies cleanly. A17 is viable only after locating/pinning its exact Waydroid-ATV/other SDK37 manifest and patch series, then verifying every patch result and booting the image in a disposable host. The question of whether a complete SDK37 patch series applies cleanly was not tested here. For this device/repo, API33 is the grounded Waydroid lane; an A17 move adds both framework GmsCompat porting *and* Waydroid platform integration risk.

## 4. CI plan (source build; no local build)

### Acceptance objective and gates

The goal is an Android-13/arm64 Waydroid image whose Google APKs stay ordinary user apps, while the platform carries GmsCompat and its hooks. Success is **not** just “APK compiles”: required gates are (1) Waydroid baseline builds from LOS20, (2) patch inventory applies with no silently skipped patches, (3) all GmsCompat app/config references resolve and compile, (4) bootable image + SELinux audit, (5) disposable Waydroid host runtime test for GMS startup and Play Store sign-in/install. The last test cannot be proved by compile or offline ext4 inspection.

### Files to add in the cheip-os repository

1. **`ci/waydroid-gmscompat/manifest.xml`** — local manifest overlay pinned to LineageOS 20.0 + `waydroid/android_vendor_waydroid` `lineage-20`, then explicit GrapheneOS repo revisions for the API-33 historical snapshot. Prefer immutable commit hashes from the successful port review, not moving branch heads. Include all actual code dependencies found by dependency closure; do not copy every `17` branch into a 13 tree.
2. **`ci/waydroid-gmscompat/patches/series.yaml`** — ordered, per-project commit/patch list: GrapheneOS historical Android-13 patches first, Waydroid patches retained, then minimal conflict-resolution commits. Record source repo, source SHA, target project, expected touched paths, why included, API range, and whether manually adapted. Generate the initial GmsCompat portion using `git log --grep=gmscompat` plus the Android-13 GrapheneOS history; use the community port only as a dependency-discovery checklist, not as raw A17 patches. Explicitly include `frameworks/base`, `libcore`, `bionic`, ART, build/make, sepolicy and the selected modules/providers shown required by compile/config checks.
3. **`ci/waydroid-gmscompat/apply-series.sh`** — strict script: `set -euo pipefail`; assert all expected repo revisions; apply each series entry with `git cherry-pick -x` or `git am`; fail on any conflict; emit applied commit list and tree status. Never “continue anyway.”
4. **`ci/waydroid-gmscompat/check-config.py`** — parse the selected `GmsCompatConfig` and check every named framework class/method against generated API/source symbols, analogous to community `build/gmscompat-config-check.py`; fail closed on unknown stubs. Also assert package/version `app.grapheneos.gmscompat` meets Play metadata's `>=1000` dependency (`docs/waydroid-sandboxed-play.md:187-198,232-247`).
5. **`ci/waydroid-gmscompat/product.mk`** (or repo-local product fragment) — include `GmsCompat`, `GmsCompatConfig`, and helper `GmsCompatLib` in Waydroid product; add required default permissions/sysconfig and privapp permission declarations for **the helper only**; select platform signing for the GmsCompat app and the dedicated `gmscompat_lib` key for library. Do not promote GMS or Play Store to `priv-app`. Add product package integration for the GmsCompat build artifacts and omit unrelated LogViewer/Settings until core works.
6. **`.github/workflows/waydroid-gmscompat.yml`** — `workflow_dispatch` with `target=los20-api33`, `clean` boolean, and optional `run-runtime-smoke`; `permissions: contents: read`; run on a large GitHub-hosted Actions runner if the account offers one, otherwise a self-hosted ephemeral runner registered to GitHub Actions. Avoid normal `ubuntu-latest`: Android source checkout/build will exceed its default disk. Workflow stages: install repo/required host packages; `repo init`/sync; apply manifest + patches; run patch/config audits; build `lineage_waydroid_arm64-userdebug` `systemimage vendorimage`; package build metadata; run offline image checks; upload logs + images as artifacts. Publishing is a separate, explicit later workflow and is not part of the first feasibility gate.
7. **`ci/waydroid-gmscompat/verify-image.sh`** — verify image properties/API=33, GmsCompat and config APKs present, APK signatures/permissions/selabels, no Google package under `/system/priv-app`, no Google privapp allowlist grants, GMS process remains untrusted, and expected GmsCompat hooks present. Include image and repo/patch manifest hashes in report.
8. **`ci/waydroid-gmscompat/runtime-smoke.sh`** — optional only on a runner capable of nested virtualization/container LXC and Waydroid host dependencies. Install Google-signed APKs via existing tools; wait for GMS; use UI automation to sign in and install a harmless test app. Keep account secrets out of workflow and logs; do not use real credentials in CI. If secure test-account injection is unavailable, mark sign-in runtime gate manual/unproven, not green.

Existing repository tools to reuse, not rewrite: fetch verified APK layer with `tools/waydroid/gos-play-fetch.py --out play-layer --api 33 --abi arm64-v8a` (`:22-27,91-126`); its layer includes GMS, Store, GSF and GmsCompatConfig (`:39-48`). Use the injector only for delivery/package layout; its own doc says it does not add the compatibility layer (`tools/waydroid/inject-play-layer.py:26-31,33-57`).

### Build commands (copy/paste workflow run steps)

The exact local-manifest and patch filenames above are new work; the commands below are the intended Actions job body once they exist. Waydroid's documented LOS20 baseline uses these commands.[Waydroid compile guide](https://docs.waydro.id/development/compile-waydroid-lineage-os-based-images)

```bash
set -euxo pipefail
repo init -u https://github.com/LineageOS/android.git -b lineage-20.0 --git-lfs
mkdir -p .repo/local_manifests
cp ci/waydroid-gmscompat/manifest.xml .repo/local_manifests/gmscompat.xml
repo sync -c --no-clone-bundle --no-tags -j8
. build/envsetup.sh
apply-waydroid-patches
ci/waydroid-gmscompat/apply-series.sh
ci/waydroid-gmscompat/check-config.py
lunch lineage_waydroid_arm64-userdebug
m GmsCompat GmsCompatConfig GmsCompatLib
m systemimage vendorimage
ci/waydroid-gmscompat/verify-image.sh
```

Pin and validate repo/project names before treating this as executable: Soong module names and LOS20's packaging graph may differ from current GrapheneOS `Android.bp`; the modern `17/Android.bp` is evidence of dependencies and `platform_apis`, not a guaranteed API-33 build recipe.[Android.bp](https://github.com/GrapheneOS/platform_packages_apps_GmsCompat/blob/17/Android.bp)

### Artifacts, runner budget, and estimate

**Expected artifacts:** system/vendor image outputs; archive suitable for Waydroid (`system.img` and vendor image if rebuilt); `repos.lock`/manifest revisions; patch application log; config-to-framework audit; build log; offline image verification; optionally APK `layer.json` and fetched splits. Do not upload keys, account credentials, or signing private material. Use ephemeral test keys for CI-only builds and state that their builds are not OTA-compatible with production signing keys.

**Sizing (planning estimate, not measured):** allocate **500–700 GB free disk** and **64–128 GB RAM** for a full clean Android source sync + arm64 build; keep at least 8 vCPUs and preferably 16+. Baseline full build likely **4–10 hours** on that class of runner; initial sync can dominate depending on cache/network. Incremental build may be substantially shorter. These are conservative engineering estimates, not guarantees from a completed run. GitHub standard hosted runners are not suitable for this workload; use a large runner where the account has adequate disk/RAM or a GitHub Actions-registered ephemeral self-hosted build runner. First CI experiment should measure actual peak disk/time before enabling repeated scheduled builds.

## 5. Must-have vs optional for Play sign-in/install

### Must-have for a credible sandboxed Play attempt

- GmsCompat `platform_packages_apps_GmsCompat` plus its `GmsCompatLib` and platform-only `IGmsCompatLib` framework API. `platform_apis: true` plus required library/config modules are explicit in source `Android.bp`.[Android.bp](https://github.com/GrapheneOS/platform_packages_apps_GmsCompat/blob/17/Android.bp)
- Framework hooks and all compile/config dependency closure needed by the selected GmsCompat version; config must load strictly and every configured class/method must exist. The A17 port says one missing class makes config rejected on userdebug and GmsCompat will not start.[port ledger](https://raw.githubusercontent.com/coffeegrind123/cancunf-lineage24-hardened/main/docs/06-gmscompat-port.md)
- Matching GmsCompatConfig payload/APK; `GmsCompatLib`; signing-key/build integration and SELinux policy.
- `libcore`/ART/bionic fd-based Dynamite path for broad/current Play services behavior; GrapheneOS's bionic commit explicitly explains Dynamite's APK fd need and sandbox rationale.[bionic commit](https://github.com/GrapheneOS/platform_bionic/commit/17e9a9a86a2e3e64ebacdf14af7ca2a68e03eb4a)
- Google-signed Play Services + Play Store ordinary app installation, and matching GSF/config version for selected API. API33-compatible actual variants are documented in the repository evidence (`docs/waydroid-sandboxed-play.md:187-215`). Use the existing fetcher, not system-privileged installation.
- Waydroid SDK33 vendor/device tree and original Waydroid patch series; maintain separate patch records so GmsCompat doesn't silently replace Waydroid-specific behavior.

### Optional / defer

- AppCompatConfig app/prebuilt config for broad third-party app policies; not the GmsCompat config itself.
- Vanadium browser/WebView and AppStore client. Vanadium is a browser/WebView product, AppStore is install/update UX. Neither is listed as a core GmsCompat framework dependency in the modern port. Existing verified fetcher can deliver Play. However, no Waydroid sign-in test here proves AOSP WebView/browsers suffice, so WebView compatibility remains a runtime test item.
- LogViewer and Settings pages/UI, NetworkLocation provider (location re-routing service), special NFC/Wi-Fi/Bluetooth/telephony shims not implicated by a basic sign-in/install acceptance case. Some “optional” hooks may become compile/runtime dependencies for the exact chosen source/config, so remove only after config check + runtime tests.
- Existing `inject-play-layer.py` as a packaging step alone. It can transport APKs, not build framework changes (`:26-31`).

## 6. Impossible or unproven

1. **Not installable as a module/overlay:** the system framework, libcore, linker/ART behavior and platform API must be built into the image; existing injector deliberately only adds Play payload files (`tools/waydroid/inject-play-layer.py:10-31`).
2. **No supported turnkey API33 source combo identified.** Current GmsCompat/libcore/bionic source branches are Android17; the old API33 history is stale and the community port's patches are Android17-specific. No exact API33 successful port/build exists in evidence.
3. **Waydroid container cannot supply missing host/device platform capabilities:** it cannot confer verified boot, hardware-backed key attestation or Play certification. This repo's prior analysis records those as absent, so Play Integrity/SafetyNet device verdicts and apps requiring those attestations remain expected failures (`docs/waydroid-sandboxed-play.md:266-274`).
4. **GrapheneOS-only platform APIs must be ported, not assumed present.** The helper imports hidden `com.android.internal.gmscompat.IGmsCompatLib`; GrapheneOS-specific classes, permissions, system-server hooks and package state must exist in the matching built framework. Waydroid does not provide them merely by running an Android container. The Android17 port also requires extra GrapheneOS framework infrastructure before the core hook; its `docs/06-gmscompat-port.md` explicitly records this dependency closure.
5. **No confirmed runtime sign-in/install yet on Mi 6X/Waydroid.** Neither source claims nor offline image audits substitute for a real disposable Waydroid runtime test. User's real account credentials must never be put in CI. SMS/OTP, Play Integrity, hardware-backed attestation, DRM, banking apps, push delivery, host networking and nested-container behavior are unproven or environment-dependent.
6. **Vanadium optionality is not runtime-proven here.** Its source classification shows browser/WebView role, not a GmsCompat core hook; whether LOS20 WebView handles every Google sign-in flow is a test question, not a fact established by source inventory.
7. **AppCompatConfig optionality is for the first narrow milestone only.** It is a separate app-compat configuration system; if GmsCompat source/API33 code or the chosen Play release has a hard dependency, add it. Verify the exact Soong graph rather than inferring from package names.
8. **Build-time and disk figures are estimates.** No Android tree was synced and no workflow was run. CI feasibility requires a runner with enough actual disk/memory and a cold-run measurement.

## Sources / local evidence

- Waydroid source build method and LOS20 baseline: https://docs.waydro.id/development/compile-waydroid-lineage-os-based-images
- Waydroid SDK33 patch inventory and manifests: https://github.com/waydroid/android_vendor_waydroid/tree/lineage-20/waydroid-patches ; https://github.com/waydroid/android_vendor_waydroid/tree/lineage-20/manifest_scripts
- GrapheneOS usage and source lists: https://grapheneos.org/usage#sandboxed-google-play ; https://grapheneos.org/source
- GrapheneOS current platform manifest: https://github.com/GrapheneOS/platform_manifest/blob/17/default.xml
- Current GmsCompat app build recipe: https://github.com/GrapheneOS/platform_packages_apps_GmsCompat/blob/17/Android.bp
- Android-17 port commit ledger and runtime status: https://raw.githubusercontent.com/coffeegrind123/cancunf-lineage24-hardened/main/docs/06-gmscompat-port.md ; repository overview: https://github.com/coffeegrind123/cancunf-lineage24-hardened
- Branch evidence: https://github.com/GrapheneOS/platform_packages_apps_GmsCompat/branches/all ; https://github.com/GrapheneOS/platform_bionic/branches/all ; https://github.com/GrapheneOS/platform_libcore/branches/all
- Container's local target/build and prior measured 37-patch inventory: `/opt/data/cheip-os-work/docs-boot/docs/waydroid-sandboxed-play.md:130-140,217-264,292-344,518-566`
- Current source-fetch and image-injection boundaries: `/opt/data/cheip-os-work/docs-boot/tools/waydroid/gos-play-fetch.py:4-20,39-48,91-126` ; `/opt/data/cheip-os-work/docs-boot/tools/waydroid/inject-play-layer.py:10-31,33-57`
- Play user-flow prose and acceptance criteria: `/opt/data/cheip-os-work/docs-boot/docs/waydroid-play-user-guide.md:27-55,79-117`

---

# Update 2026-12-24: A16 target, and the questions answered

Owner decision: use Waydroid's newest line. Waydroid's live branches are
`lineage-17.1`, `lineage-18.1`, `lineage-20` and `dev/lineage-23.2` (checked
2026-12-24) - so the target is **`dev/lineage-23.2` = Android 16 / API 36**, not
the API-33 image used earlier. GrapheneOS's GmsCompat still exists only on
`17`/`17-qpr2` (Android 17), so this is a **one-release backport A17 -> A16**,
which is far smaller than the earlier A17 -> A13 question. The reference
implementation is the A17 LineageOS port by coffeegrind123
(`cancunf-lineage24-hardened`, pinned at `405b45ad09`): 504 patch files, of
which 292 across 33 AOSP repos are mapped into
`ci/waydroid-gmscompat/series.yaml`.

1. **Can the framework be rebuilt on GitHub Actions?** The *patch gate* - clone
   the needed LineageOS repos and apply the series to measure conflicts - fits a
   free runner and is implemented
   (`.github/workflows/waydroid-gmscompat-gate.yml`). The *full build* does not:
   an Android source sync plus arm64 build needs on the order of 300 GB of disk
   and hours of CPU, while a standard hosted runner offers a fraction of that.
   It is in the workflow behind `run_full_build` and needs a self-hosted or large
   runner. That is a budget limit, not a technical impossibility.
2. **Flashable like NikGApps?** The Play payload can be (that is what
   `tools/waydroid/inject-play-layer.py` already ships). The compatibility layer
   cannot: it is framework/libcore/linker code plus a platform-signed helper, so
   it must be inside the built Waydroid image. With the image built here, the
   user-facing delivery stays the existing OTA channel - flashable in the
   Waydroid sense, not an APK zip.
3. **Do it.** This run delivers the executable plan: series generator and
   inventory, strict applier with an offline self-test, patch-gate runner,
   pinned local manifest, product fragment, image verifier, and the CI workflow.
   A green full build cannot be produced on the available runners; the gate is
   what can run and what tells us how much work the backport is.
4. **Backport?** Yes, and A16 is the best base we have: one release behind the
   only available GrapheneOS source. RestlessOS (`cawilliamson/treble_restlessos`,
   a GrapheneOS fork packaged as a GSI, A17) is a working proof that the layer
   runs as an unprivileged-app companion on non-Pixel hardware; BestGSI is a
   smali-patched prebuilt of it with no source. Neither is a Waydroid image, but
   RestlessOS is a useful runtime reference. The measured sepolicy result from
   this run: the first GrapheneOS sepolicy patch already conflicts on A16, so
   the gate's per-repo report - not optimism - drives the porting order.
5. **Verdict.** Sandboxed Play in Waydroid is not impossible; it is a source
   build whose framework half is a real backport. The gate is the next step, and
   its output decides which repos need manual adaptation first.

CI gate result (run 51530858854, `lineage-23.2`, reference port `405b45ad09`):
independent applicability - `frameworks/base` 59/137, `bionic` 8/16, `art` 6/11,
`libcore` 2/4, `packages/apps/GmsCompat` 1/1. The sequential apply stops at
`frameworks/base` patch 2, `bionic` 8, `art` 4, `libcore` 2, while GmsCompat
applies clean. Read: the app half is already A16-compatible, and the framework
half is a real but bounded backport (roughly 4 in 10 framework patches apply
unchanged), not a rewrite.

Offline evidence in this run: `ci/waydroid-gmscompat/selftest.sh` passes
(conflict reported and aborted clean, clean series applies, missing tree
detected); `verify-image.py --self-test` passes all seven judgement cases;
`patch-gate.sh --repos system/sepolicy` on `lineage-23.2` reports the first
patch as CONFLICT, which is the expected shape for a cross-version sepolicy port.

## Discovery 2026-12-24: GrapheneOS A16 source still exists as release tags

GrapheneOS deletes old branches, but never its release tags. Probed by reading
`build_id.mk` from `GrapheneOS/platform_build` at 2026 tags: `2026061600` is the
last Android 16 release (`BP4A.251205.006`), `2026061800` is the first Android 17
one (`CP2A.260605.016`). So the layer can be derived from GrapheneOS's own
**A16** code instead of backporting A17 patches onto A16.

`ci/waydroid-gmscompat/extract-a16-layer.py` does that file by file: it reads the
file list from `series.yaml` (the reference A17 port as the map), fetches each
file from GrapheneOS at the A16 tag and from LineageOS at `lineage-23.2`, and
classifies it - `NEW` (copy the A16 file verbatim), `MERGE` (both exist and
differ; a unified diff is written), `SAME` (identical: the A17 patch is
unnecessary) or `A17_ONLY` (neither tree has it: keep the A17 patch).

Measured on the core repos (tag `2026061600` vs `lineage-23.2`):

| repo | files | NEW | MERGE | SAME | A17_ONLY |
|---|---|---|---|---|---|
| frameworks/base | 359 | 129 | 196 | 13 | 21 |
| art | 9 | 1 | 8 | - | - |
| bionic | 16 | 1 | 15 | - | - |
| libcore | 11 | - | 11 | - | - |

With `--materialize` the tool also performs a real 3-way merge per file
(ancestor = the AOSP tag GrapheneOS built on, ours = LineageOS, theirs =
GrapheneOS A16), so both sides' changes survive. The ancestor matters: with
`android-16.0.0_r1` frameworks/base had 62 conflicts; `GrapheneOS/platform_manifest`
at the A16 tag names `android-16.0.0_r4`, and with it the same run gives 129
copied, 47 clean merges, 126 take-upstream (LineageOS did not touch the file),
13 identical, only 7 conflicts, 16 without an ancestor and 21 A17-only - 315 of
359 files resolved automatically. `aosp-mirror` lacks some repos/tags, so the
tool falls back to `android.googlesource.com` (base64), which cleared all 19
art/libcore files that had no ancestor before.

This makes the A16-native layer the primary path: ~131 files can be copied as
is, ~230 need a per-file merge against LineageOS, 13 need nothing, and the
A17-only remainder keeps the patch series.


## Update 2026-12-24 (later): the base is Android 13, not A16 - measured

Three live checks moved the target back to the card's own base, and one of them
rules the A16 lane out for this phone.

1. **The vendor image is Android 13, and it is the part we do not build.**
   `ota.waydro.id/vendor/waydroid_arm64/MAINLINE.json` (read 2026-12-24) lists
   `lineage-20.0-20261022-MAINLINE-waydroid_arm64-vendor.zip` (147,676,229 B,
   2026-10-22) as its newest entry, and the system channels are `lineage-20.0`
   as well (`VANILLA`: `lineage-20.0-20260927`). MAINLINE is the LineageOS 20
   line, so a system image built on `lineage-23.2` cannot pair with the vendor
   image this phone runs: the card's constraint "the vendor image stays
   ota.waydro.id MAINLINE" fixes the system image at Android 13 / API 33.
2. **GrapheneOS's Android 13 source is still fetchable - as release tags.**
   `core/build_id.mk` at successive `GrapheneOS/platform_build` tags:
   `2023100300` = `TQ3A.230901.001` (last Android 13 release), `2023100800` =
   `UP1A.231005.007` (first Android 14). `GrapheneOS/platform_manifest` at
   `2023100300` names AOSP `refs/tags/android-13.0.0_r75`, which is the 3-way
   merge ancestor for the layer.
3. **`sn-00-x/lineage-gmscompat` is not an Android 13 port.** Its description
   reads "GrapheneOS's GMS compatibility layer for Lineage 18.1 (for microG)"
   and its last push was 2021-09-24. The 34 + 2 + 1 patch counts quoted in the
   card are that Android 11 / microG series; they are not a sandboxed-Play
   layer for API 33 and cannot be applied to a LineageOS 20 tree.

### Measured: the layer derived from GrapheneOS A13

`extract-a16-layer.py --tag 2023100300 --aosp-ref android-13.0.0_r75
--base lineage-20.0` (the reference A17 port supplies only the file map), 579
files:

| status | files | meaning |
|---|---|---|
| NEW:COPIED | 84 | GrapheneOS A13 has it, LineageOS 20 does not: copied verbatim |
| MERGE:TAKE_GOS | 106 | LineageOS did not touch it: GrapheneOS A13 version taken |
| MERGE:CLEAN_MERGE | 45 | both sides changed it, 3-way merge clean |
| MERGE:CONFLICT | 12 | needs a hand decision (list below) |
| MERGE:TAKE_LOS | 33 | GrapheneOS A13 did not change it: LineageOS kept |
| SAME | 90 | identical on both sides: no work |
| A17_ONLY | 209 | the A17 port touches it, neither A13 tree has it |

247 files carry GrapheneOS A13 code, 12 of them need a decision:
`bionic/libc/Android.bp`, `frameworks/base` `Notification.java`,
`permission/PermissionManager.java`, `core/res/res/values/config.xml`,
`core/res/res/values/symbols.xml`, `ExternalStorageProvider.java`,
`KeyguardPinBasedInputView.java`, `KeyguardViewMediator.java`,
`GnssLocationProvider.java`, `AppsFilterImpl.java`,
`PermissionController/GrantPermissionsActivity.java`, `DownloadProvider.java`.

The 209 `A17_ONLY` rows are this run's known limitation: the file map is the A17
port's, so it finds the files the layer touches *today*. Files the A13 layer
touched that were dropped before A17 are not in it. Deriving the A13 commit list
itself (compare each GrapheneOS repo at `2023100300` against
`android-13.0.0_r75`, keep the `gmscompat` commits) needs a blobless clone per
repo - the same big runner the build needs.

### Measured: the runners this account has

`ubuntu-24.04` answers in 9 s with **4 vCPU, 15 GB RAM, 145 GB disk of which
89 GB free**, and a 6 h job cap. Dispatching `ubuntu-latest-4-cores` and
`ubuntu-latest-8-cores` leaves the job queued indefinitely: this account has no
larger runners (free plan). A clean LineageOS platform build is planned at
>= 250 GB and >= 8 h, so `m systemimage` cannot run on a hosted runner here.
That is why `waydroid-gmscompat-build.yml` starts with `mode=sync-probe`: it
measures the tree (wall time, du, df) on the runner we do have, and that number
is what a runner request or a self-hosted machine has to answer.

### What is implemented and what is missing

| piece | state |
|---|---|
| layer derivation (GrapheneOS A16 and A13) | runs, measured (this document) |
| `make-layer.sh` + `apply-layer.sh` | run, self-tested (idempotent, refuses a missing repo) |
| `waydroid-gmscompat-layer.yml` | publishes the layer as a release asset |
| `waydroid-gmscompat-build.yml` | sync probe + full `m systemimage` job |
| the 12 A13 conflicts | **open** - hand resolutions go in `ci/waydroid-gmscompat/fixes/` |
| the A13-native commit list | **open** - needs a blobless clone per repo |
| a built, published system image | **missing** - needs a runner with >= 250 GB and >= 8 h |
| on-device proof (`pm path app.grapheneos.gmscompat`, Play sign-in) | **missing** - needs the image |


### Measured: the sync probe on lineage-20.0 (run 51669369526, 2026-12-24)

`mode=sync-probe` on `ubuntu-24.04` against `lineage-20.0` + Waydroid
`lineage-20` local manifests, shallow (`repo init --depth 1`, `repo sync -c`):

```
SYNC_WALL_SECONDS=615.00      # 10 min 15 s
26G   .repo
78G   .                       # the checkout
SYNC_DONE free_gb=3           # out of 145 GB
```

So the synced source tree alone leaves **3 GB free** on the only runner class
this account has, before a single object file is written. The build is disk
bound, not time bound: the sync that was assumed to take an hour took ten
minutes, and the machine ran out of disk at the end of it. That number, not the
estimate in the header of `waydroid-gmscompat-build.yml`, is what a self-hosted
runner or a paid larger runner has to beat: >= 78 GB for the tree plus room for
`out/`, i.e. >= 250 GB total is the conservative figure and it is now backed by a
measurement rather than a guess.


### Measured: GmsCompatLib does not exist at A13

The card lists `GmsCompatLib` ("the library loaded into Play processes; Play
services imports `com.android.internal.gmscompat.IGmsCompatLib`") as a required
piece. That is the A14+/A16 design. The repo trees at the two tags:

```
platform_packages_apps_GmsCompat @ 2023100300 (A13):
  .github Android.bp AndroidManifest.xml LICENSE config-holder
  gmscompat_config res src whitelist_app.grapheneos.gmscompat.xml
platform_packages_apps_GmsCompat @ 2026061600 (A16):
  ... etc jarjar-rules.txt lib/ res src
```

`lib/Android.bp` at A16 declares `android_app { name: "GmsCompatLib",
certificate: "gmscompat_lib" ... }`; there is no `lib/` directory at the A13
tag, and no `IGmsCompatLib` anywhere in `platform_frameworks_base` at any tag
under `core/java/android/internal/gmscompat/` (404 at 2023100300, 2023110100,
2024011600, 2024100100 and 2026061600 - the interface lives inside the library
package, not at that path).

What A13 has instead is the earlier design, and it is the one the published
layer carries: the GmsCompat app is itself the GCA
(`src/app/grapheneos/gmscompat/BinderGms2Gca.kt`,
`BinderClientOfGmsCore2Gca.kt`) and the framework side is
`com.android.internal.gmscompat.*` (`GmsHooks`, `GmsCompatConfig`,
`IGms2Gca`/`IGca2Gms`, `PlayStoreHooks`) - 27 framework files, plus the app and
its config APK as whole-repo copies (`gmscompat-layer-5`, 376 manifest rows).

Consequence, stated plainly: the A13 layer is a 2023 design. It cannot be
"upgraded" to the GmsCompatLib design without an A14+ framework, i.e. without an
A14+ vendor image, which the card forbids. Whether the 2026 Play services builds
from apps.grapheneos.org still work against the A13 hooks is unverified and can
only be answered by the on-device test - it is the first thing to check when the
image exists.
