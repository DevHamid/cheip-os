# Waydroid product fragment: GrapheneOS GmsCompat layer.
#
# Include from the Waydroid product makefile (or the vendor makefile that
# inherits it):
#   $(call inherit-product, ci/waydroid-gmscompat/product-fragment.mk)
#
# Mirrors the reference port's build/make change ("add GmsCompat app"): the
# GmsCompat app is a product package. Its Android.bp declares the config and the
# helper library as required modules, so they come with it - verify that against
# the pinned Android.bp before adding them here by hand.

PRODUCT_PACKAGES += \
    GmsCompat

# Crash/log detail UI that GmsCompat's crash notification opens.
PRODUCT_PACKAGES += \
    LogViewer

# NOT here on purpose:
#  - com.google.android.gms / com.android.vending / com.google.android.gsf:
#    Google-signed Play packages are installed as ordinary user apps by
#    tools/waydroid/gos-play-fetch.py + inject-play-layer.py, never as product
#    packages and never in priv-app.
#  - GmsCompatConfig: prebuilt data APK pulled by GmsCompat's Android.bp.
#  - AppCompatConfig: optional app-compat policies, not needed for the first
#    Play sign-in milestone.
#
# Signing: GmsCompat uses the platform key; GmsCompatLib uses the dedicated
# gmscompat_lib key (the reference port's build/make patches add a dev key and
# its mapping in sign_target_files_apks.py). Generated test keys are fine for
# CI images and are not OTA-compatible with production signing keys.
