#!/bin/sh
# Builds what the Mi 6X needs besides the shared system: its kernel (the
# postmarketOS sdm660 kernel plus the patches in kernel/) and device package.
#   build.sh <pmaports-dir> <repo-dir>
# pmbootstrap must be installed and initialised. Contains no vendor files.
set -eu
sh "$2/devices/xiaomi-wayne/build/prepare-aports.sh" "$1" "$2"
pmbootstrap config device xiaomi-wayne
WORKDIR=$(pmbootstrap config work)

# abuild runs as uid 12345 inside the chroot and writes the finished .apk into
# this host directory. The workflow owns it only inside the `ui != none` step,
# so in the console lane (ui: none) a restored package cache leaves it owned by
# the runner and the build dies on its last line after compiling everything:
#   /usr/bin/abuild: line 1789: can't create
#   .../packages/pmos/aarch64/device-xiaomi-wayne-0.1-r1.apk: Permission denied
# (run 49711145057). Own it before the build, the same way the workflow owns
# config_abuild. Not fatal-if-it-fails: let set -e stop us here, not 20 minutes
# later.
sudo mkdir -p "$WORKDIR/packages"
sudo chown -R 12345:12345 "$WORKDIR/packages"

# `abuild checksum` fetches the kernel tarball from codeload.github.com, and
# GitHub answers 429 Too Many Requests under load - twice today, killing runs
# 49709622880 and 49712022334 before the device package was even built. The
# download is the only network step in this script, and a rate limit is
# transient, so retry with backoff instead of losing the run.
for i in 1 2 3 4 5; do
	if pmbootstrap checksum linux-xiaomi-wayne device-xiaomi-wayne; then
		break
	fi
	echo "checksum attempt $i failed (codeload rate limit?), retrying"
	sleep $((i * 45))
	if [ "$i" = 5 ]; then
		echo "::error::checksum of linux-xiaomi-wayne keeps failing"
		exit 1
	fi
done
pmbootstrap -y build --arch aarch64 linux-xiaomi-wayne device-xiaomi-wayne

# Proof for the run log, because a green image is not proof on its own: the
# modem control plane is a dependency of the device package, and a dependency
# that silently does not land in the package the image installs would look
# exactly like a modem that does not answer. Print what the package carries.
APK=$(find "$WORKDIR/packages" -name 'device-xiaomi-wayne-*.apk' 2>/dev/null | head -n 1)
if [ -n "$APK" ]; then
	echo "== $APK"
	tar -xzOf "$APK" .PKGINFO | grep -E '^(depend|pkgver) ' || true
	tar -tzf "$APK" | grep -E 'post-install' || echo "::warning::no install hook in the device package"
else
	echo "::warning::device-xiaomi-wayne apk not found under $WORKDIR/packages"
fi
