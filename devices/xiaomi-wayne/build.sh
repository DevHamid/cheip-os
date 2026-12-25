#!/bin/sh
# Builds what the Mi 6X needs besides the shared system: its kernel (the
# postmarketOS sdm660 kernel plus the patches in kernel/) and device package.
#   build.sh <pmaports-dir> <repo-dir>
# pmbootstrap must be installed and initialised. Contains no vendor files.
set -eu
sh "$2/devices/xiaomi-wayne/build/prepare-aports.sh" "$1" "$2"
pmbootstrap config device xiaomi-wayne
# `abuild checksum` fetches the kernel tarball from codeload.github.com, and
# GitHub answers 429 Too Many Requests under load - twice on 2026-12-25
# (runs 51766212848 and 51767879003) it killed the image before the device
# package was even built. The download is the only network step in this
# script and a rate limit is transient, so retry with backoff instead of
# losing the run.
for i in 1 2 3 4 5; do
	if pmbootstrap checksum linux-xiaomi-wayne device-xiaomi-wayne; then
		break
	fi
	echo "::warning::checksum attempt $i failed (codeload rate limit?), retrying"
	if [ "$i" = 5 ]; then
		echo "::error::checksum of linux-xiaomi-wayne keeps failing"
		exit 1
	fi
	sleep $((i * 45))
done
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
# two packages this repo actually owns costs minutes and is always correct.
pmbootstrap -y build --force --arch aarch64 linux-xiaomi-wayne device-xiaomi-wayne
