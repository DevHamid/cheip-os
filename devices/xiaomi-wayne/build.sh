#!/bin/sh
# Builds what the Mi 6X needs besides the shared system: its kernel (the
# postmarketOS sdm660 kernel plus the patches in kernel/) and device package.
#   build.sh <pmaports-dir> <repo-dir>
# pmbootstrap must be installed and initialised. Contains no vendor files.
set -eu
sh "$2/devices/xiaomi-wayne/build/prepare-aports.sh" "$1" "$2"
pmbootstrap config device xiaomi-wayne
# libcamera is deliberately NOT in the checksum list. Its APKBUILD in this repo
# already pins the sha512 of every source (the remote libcamera-v0.8.0.tar.gz
# included). `pmbootstrap checksum` re-hashes the files it finds in the
# distfile cache and overwrites that pin: a rate-limited download (gitlab.
# freedesktop.org answers with an HTML page) then becomes the expected hash,
# the fetch check prints OK, and the build dies at unpack with
# "unpigz: skipping ... unrecognized format" (run 53264707813). Keeping the pin
# makes a bad download fail the sha512sum check instead of replacing it.
pmbootstrap checksum linux-xiaomi-wayne device-xiaomi-wayne mesa modemmanager
# --force, and why it is not optional here.
#
# pmbootstrap skips a package when its pkgver-pkgrel is unchanged. Editing
# deviceinfo, kernel/config-additions, or any file under kernel/ does NOT bump
# pkgrel, so the build step prints "Package 'device-xiaomi-wayne' is up to
# date" and returns an image containing the PREVIOUS package. That failure is
# silent: CI is green, the boot image is published, and the change is simply
# absent from it. This is not hypothetical - on 2026-12-16 removing
# cpuidle.off=1 from deviceinfo produced exactly such a run (action run
# 49722000137 published boot image c0fb1cc8, whose command line still
# contained cpuidle.off=1, because the device package was served from cache).
#
# Bumping pkgrel by hand is worse than --force: a miss produces the same silent
# run, and a non-monotonic pkgrel can confuse the package manager. Forcing the
# packages this repo actually touches costs minutes and is always correct.
# postmarketos-initramfs is here because prepare-aports.sh patches it (the
# bounded stage-1 probes and the stage markers); --force makes sure the image
# carries the patched build even if pkgrel handling ever goes wrong.
#
# mesa is here for the same reason: prepare-aports.sh drops in the wayne copy
# with Mesa MR 45483 (the Adreno 512 CP_BLIT fix the Skia glyphs need). A
# cached 26.3.x binary from Alpine has pkgrel 0-9, our package pkgrel 100, so
# apk would prefer ours anyway - --force only removes the doubt, and the
# package is big enough that a stale build would be expensive to debug.
# modemmanager is here for the wayne IPA non-mux data path fix (see
# pmaports/modemmanager/README.md): pkgrel 100 beats Alpine's r0 of the same
# version, and --force removes the doubt that a cached binary is reused.
# libcamera is here for the wayne imx486/imx376 camera sensor helpers (see
# pmaports/libcamera/README.md): pkgrel 100 beats pmaports' r1 of the same
# pkgver, and --force removes the doubt that a cached binary is reused.
pmbootstrap -y build --force --arch aarch64 linux-xiaomi-wayne device-xiaomi-wayne postmarketos-initramfs mesa modemmanager libcamera
