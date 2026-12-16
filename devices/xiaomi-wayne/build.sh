#!/bin/sh
# Builds what the Mi 6X needs besides the shared system: its kernel (the
# postmarketOS sdm660 kernel plus the patches in kernel/) and device package.
#   build.sh <pmaports-dir> <repo-dir>
# pmbootstrap must be installed and initialised. Contains no vendor files.
set -eu
sh "$2/devices/xiaomi-wayne/build/prepare-aports.sh" "$1" "$2"
pmbootstrap config device xiaomi-wayne
pmbootstrap checksum linux-xiaomi-wayne device-xiaomi-wayne
pmbootstrap -y build --arch aarch64 linux-xiaomi-wayne device-xiaomi-wayne

# Proof for the run log, because a green image is not proof on its own: the
# modem control plane is a dependency of the device package, and a dependency
# that silently does not land in the package the image installs would look
# exactly like a modem that does not answer. Print what the package carries.
WORKDIR=$(pmbootstrap config work)
APK=$(find "$WORKDIR/packages" -name 'device-xiaomi-wayne-*.apk' 2>/dev/null | head -n 1)
if [ -n "$APK" ]; then
	echo "== $APK"
	tar -xzOf "$APK" .PKGINFO | grep -E '^(depend|pkgver) ' || true
	tar -tzf "$APK" | grep -E 'post-install' || echo "::warning::no install hook in the device package"
else
	echo "::warning::device-xiaomi-wayne apk not found under $WORKDIR/packages"
fi

