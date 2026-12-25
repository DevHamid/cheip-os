# Waydroid product fragment: GrapheneOS GmsCompat layer (Android 13 / lineage-20).
#
# Do not inherit this file from this path: it lives in the cheip-os repo, which
# is not part of the Android tree. ci/waydroid-gmscompat/integrate-product.sh
# copies it into the checkout as
#   device/waydroid/waydroid/gmscompat.mk
# and adds exactly one line to device/waydroid/waydroid/device.mk:
#   $(call inherit-product, $(LOCAL_PATH)/gmscompat.mk)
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
# Everything else the A14/A15 product has does not exist at this tag and would be
# an "Unknown module" failure in kati:
#   LogViewer            first tag 2025070301
#   AppCompatConfig      first tag 2023112900 (app and external)
#   AppStore             no such repository under GrapheneOS/
#   vanadium             Chromium build, no 2023 tag in platform_external_vanadium
# Do not re-add them to an Android 13 image.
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
