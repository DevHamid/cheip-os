# Waydroid product fragment: GrapheneOS GmsCompat layer (Android 13 / lineage-20).
#
# Do not inherit this file from this path: it lives in the cheip-os repo, which
# is not part of the Android tree. ci/waydroid-gmscompat/integrate-product.sh
# copies it into the checkout as
#   device/waydroid/waydroid/gmscompat.mk
# and adds exactly one line to device/waydroid/waydroid/device.mk:
#   $(call inherit-product, device/waydroid/waydroid/gmscompat.mk)
# device.mk is what every Waydroid product inherits, so the fragment reaches
# lineage_waydroid_arm64 without touching the product mk itself.
#
# Why only these two modules
# --------------------------
# The base is the last GrapheneOS Android 13 release, tag 2023100300
# (TQ3A.230901.001), because Waydroid's MAINLINE vendor image is lineage-20.0 and
# every Play package on apps.grapheneos.org is minSdk 31. At that tag the
# GrapheneOS product carries exactly:
#   GmsCompat          packages/apps/GmsCompat (platform app; the compat hooks
#                      themselves are in frameworks/base, see the layer)
#   GmsCompatConfig    external/GmsCompatConfig/prebuilt/GmsCompatConfig.apk,
#                      pulled in by GmsCompat's own `required:` list
# The A14/A15 product additions that genuinely post-date A13 stay excluded:
#   LogViewer            first tag 2025070301 - post-A13, keep excluded.
#   AppCompatConfig      first tag 2023112900 (app + external) - after the
#                        A13 tag 2023100300, so absent at A13; keep excluded.
# AppStore, platform_external_AppStore and Vanadium DO exist at GrapheneOS with
# A13-era tags (AppStore tags 10-19, tag 13 = 2023-01-21;
# platform_external_AppStore tag 2023062300; Vanadium version tags 116-119,
# Chromium 116-118 spanning Aug-Nov 2023). They are NOT added to this A13
# product fragment because no >=250 GB runner is available to build-verify them
# (see waydroid-gmscompat-build.yml) - an owner-visible deviation, not a claim
# they don't exist. Play Store sign-in is a WebView flow, so Vanadium is on the
# critical path once a build can run.
# To carry them: add whole-repo copy steps to waydroid-gmscompat-layer.yml
# (mirroring the GmsCompat/GmsCompatConfig copy), list the modules here, then
# re-run audit-layer.py --strict to prove glue before any systemimage build.
PRODUCT_PACKAGES += \
    GmsCompat

# NOT here on purpose:
#  - com.google.android.gms / com.android.vending / com.google.android.gsf:
#    Google-signed Play packages are installed as ordinary user apps by
#    tools/waydroid/gos-play-fetch.py + inject-play-layer.py, never as product
#    packages and never in priv-app. Play stays a normal app with normal
#    permissions; the shim is what makes it work, not extra privileges.
#  - GmsCompatLib: does not exist at tag 2023100300. On Android 13 the whole
#    compat implementation is framework code (android.app.compat.gms.GmsCompat,
#    com.android.internal.gmscompat.*), which is why the layer has to be built
#    into the image at all. The GmsCompatLib / IGmsCompatLib split is A14+.
#
# Signing: GmsCompat is `platform_apis: true`, so it must be signed with the
# platform key - a testkey build is fine for a CI image that is not OTA-compatible
# with a production key. GmsCompatConfig is `LOCAL_CERTIFICATE := PRESIGNED` and
# must keep GrapheneOS's signature: the framework identifies it by package name
# and treats its content as the flag set, so re-signing it is not an option.
