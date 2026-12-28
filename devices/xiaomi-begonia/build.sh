#!/bin/sh
# Xiaomi Redmi Note 8 Pro (begonia) - build script for Cheip OS.
#
# Model:
#   - devices/xiaomi-sky/build.sh (copies device/kernel packages into aports
#     and builds them with pmbootstrap)
#   - .github/workflows/port-images.yml (calls: sh devices/$DEV/build.sh "$APORTS" "$PWD")
#
# Environment flags (all optional):
#   BEGONIA_BUILD_SUPPORT=1   Stage and build begonia-support (systemd, A8).
#                             When =1, build.sh also injects begonia-support
#                             into the copied device-xiaomi-begonia depends=
#                             so `pmbootstrap install` (workflow) includes it.
#                             Default 1 (A13, Buffy 2026-12-27): the workflow calls
#                             this script with no environment, so a complete first-boot
#                             image must be the default. Set BEGONIA_BUILD_SUPPORT=0
#                             only for local kernel/device tests. Helpers need
#                             gcc-aarch64-linux-gnu on the host; without it they are
#                             skipped with a loud warning (never silently).
#   BEGONIA_BUILD_PATCHED=1   Copy and build patched userspace packages from
#                             sources/packages/ by INJECTION (copy over $APORTS/,
#                             pmbootstrap checksum + build; no --force). Default 1
#                             (A13): mesa modemmanager libcamera iio-sensor-proxy.
#                             Set =0 to skip. See README A10 notes.
#   BEGONIA_BUILD_LIBFPRINT=1 Include libfprint (begonia_fpc) in patched builds.
#   BEGONIA_BUILD_FIRMWARE=1  Copy firmware-xiaomi-begonia from sources/packages/
#                             into $APORTS/device/testing by INJECTION. It pins
#                             mt6785-mainline/firmware commit ea59e1c (pkgver
#                             20260617) and installs the Tianma blob under the
#                             CSOT filename the DTB asks for (the manual test
#                             that worked on the phone; patch 0132 was reverted).
#                             No blob is in this repo: abuild downloads it.
#                             Default 1. Set =0 to skip.
#   BEGONIA_FW_DIR=<dir>      Optional LOCAL folder (outside git!) with
#                             extracted MIUI firmware/chroots (see firmware/).
#                             Never set in public CI; CI images ship without
#                             proprietary blobs.
#
# Sources come from darkonline/nura-xiaomi-begonia: beta 0.109.128 was the
# base and 2026-12-28 merged tag v0.120.136 (kernel patches 0129-0136,
# extmod 20261228, libcamera r66, SCO/BTCVSD tools). Repo code MIT,
# kernel/modules GPL-2.0-only.
set -e

D=$(dirname "$(readlink -f "$0")")
APORTS=${1:-$(pmbootstrap config aports)}

# Kernel source pinned to tag 6.16.4-r0, commit 203a993f86cdd71d2936ee0f301f733f5a15afcd.
# The sha512 below must match pmaports/linux-postmarketos-mediatek-mt6785/APKBUILD.
KERNEL_COMMIT=203a993f86cdd71d2936ee0f301f733f5a15afcd
KERNEL_TARBALL="linux-$KERNEL_COMMIT.tar.gz"
KERNEL_SHA512=c54b865b4de21b44d056083f29b6023546a449ec26be84c085679d1a16f291a18a20e6bd483daa039e96cbe5e9faa78a30c777056b2df444da40a6c9d7d37f5b
KERNEL_URL="https://gitlab.postmarketos.org/mt6785-mainline/linux/-/archive/$KERNEL_COMMIT/$KERNEL_TARBALL"

verify_kernel_tarball() {
	cache="${WORK:-$HOME/.local/var/pmbootstrap}/cache_distfiles"
	mkdir -p "$cache"
	tb="$cache/$KERNEL_TARBALL"
	if [ ! -f "$tb" ]; then
		echo "Fetching kernel tarball $KERNEL_COMMIT" >&2
		part="$tb.part"
		rm -f "$part"
		if command -v curl >/dev/null 2>&1; then
			curl -fL --retry 3 -o "$part" "$KERNEL_URL"
		elif command -v wget >/dev/null 2>&1; then
			wget -O "$part" "$KERNEL_URL"
		else
			echo "::error::curl or wget is needed to verify the kernel tarball" >&2
			exit 1
		fi
		mv "$part" "$tb"
	fi
	got=$(sha512sum "$tb" | awk '{print $1}')
	if [ "$got" != "$KERNEL_SHA512" ]; then
		echo "::error::kernel tarball sha512 mismatch for $KERNEL_TARBALL" >&2
		echo "  expected $KERNEL_SHA512" >&2
		echo "  got      $got" >&2
		rm -f "$tb"
		exit 1
	fi
	echo "Kernel tarball sha512 OK ($KERNEL_COMMIT)" >&2
}
TESTING="$APORTS/device/testing"
MAIN="$APORTS/main"
K="$TESTING/linux-postmarketos-mediatek-mt6785"

mkdir -p "$TESTING" "$MAIN"

# 1. Device package (also copied by port-images.yml when present at devices/<dev>/device-<pmdev>)
if [ -d "$D/device-xiaomi-begonia" ]; then
	rm -rf "$TESTING/device-xiaomi-begonia"
	cp -r "$D/device-xiaomi-begonia" "$TESTING/"
fi

# 2. Kernel package (Linux 6.16.4 + 140 patch files (0001- to 0140-, consecutive;
#    0129-0136 from darkonline v0.120.136, 0137-0140 ours) + out-of-tree extmod tarball)
rm -rf "$K"
cp -r "$D/pmaports/linux-postmarketos-mediatek-mt6785" "$TESTING/"
cp "$D/kernel/config-postmarketos-mediatek-mt6785.aarch64" "$K/"
cp "$D"/kernel/*.patch "$K/"

BUILD_PKGS="linux-postmarketos-mediatek-mt6785 device-xiaomi-begonia"

# 3. (default on, A13) stage and build begonia-support (without firmware unless BEGONIA_FW_DIR is set)
if [ "${BEGONIA_BUILD_SUPPORT:-1}" = "1" ]; then
	BS_PKG="$TESTING/begonia-support"
	BS_VER=$(sed -n 's/^pkgver=//p' "$D/sources/begonia-support/APKBUILD" | head -n 1)
	STAGE_TMP=$(mktemp -d)
	trap 'rm -rf "$STAGE_TMP"' EXIT

	rm -rf "$BS_PKG"
	cp -r "$D/sources/begonia-support" "$BS_PKG"

	# Helpers need aarch64-linux-gnu-gcc on the host (not installed by the
	# workflow runner by default). Never fail silently: stage without
	# helpers and warn, so kernel/device still build; helpers can be
	# rebuilt locally where the compiler exists.
	SKIP_ARG=""
	if ! command -v aarch64-linux-gnu-gcc >/dev/null 2>&1; then
		echo "::warning::aarch64-linux-gnu-gcc not found: staging begonia-support WITHOUT C helpers (wmt_tool/bt_bridge/fm_tool/md_*/ccci_mdinit/at_chat)" >&2
		SKIP_ARG="--skip-helpers"
	fi
	if [ -n "${BEGONIA_FW_DIR:-}" ]; then
		sh "$D/scripts/stage-begonia-support.sh" "$STAGE_TMP/begonia-support-$BS_VER" --fw-dir "$BEGONIA_FW_DIR" $SKIP_ARG
	else
		sh "$D/scripts/stage-begonia-support.sh" "$STAGE_TMP/begonia-support-$BS_VER" $SKIP_ARG
	fi
	# Make the staged device package depend on begonia-support so the
	# workflow's `pmbootstrap install --add cheip-device-xiaomi-begonia`
	# (device package is always installed) pulls it into the image.
	# Only in the $APORTS copy; the in-repo APKBUILD stays buildable alone.
	if [ -f "$TESTING/device-xiaomi-begonia/APKBUILD" ] && ! grep -q 'begonia-support' "$TESTING/device-xiaomi-begonia/APKBUILD"; then
		python3 - "$TESTING/device-xiaomi-begonia/APKBUILD" <<'PY'
import re, sys
path = sys.argv[1]
text = open(path, encoding="utf-8").read()
text, n = re.subn(r'(depends="\n)', r'\1\tbegonia-support\n', text, count=1)
assert n == 1, "build.sh: could not inject begonia-support into depends="
# Overlay trap (documented in the begonia Tianma build logs, 2026-09-27):
# an overlaid APKBUILD at the SAME version as the published repo package
# is not rebuilt - apk installs the repo one and a changed depends= is
# silently lost (green build, image without the new dependency). Bump
# pkgrel in this $APORTS copy so the local package always wins.
text, n = re.subn(r'^pkgrel=(\d+)', lambda m: 'pkgrel=' + str(int(m.group(1)) + 1), text, count=1, flags=re.M)
assert n == 1, "build.sh: could not bump pkgrel in device-xiaomi-begonia copy"
open(path, "w", encoding="utf-8", newline="\n").write(text)
PY
	fi

	tar -C "$STAGE_TMP" -czf "$BS_PKG/begonia-support-$BS_VER.tar.gz" "begonia-support-$BS_VER"
	SUM=$(sha512sum "$BS_PKG/begonia-support-$BS_VER.tar.gz" | awk '{print $1}')
	python3 - "$BS_PKG/APKBUILD" "$SUM" "begonia-support-$BS_VER.tar.gz" <<'PY'
import re, sys
path, digest, fname = sys.argv[1], sys.argv[2], sys.argv[3]
text = open(path, "r", encoding="utf-8").read()
new_block = f'sha512sums="\n{digest}  {fname}\n"\n'
if re.search(r'^sha512sums=".*?"\s*$', text, flags=re.S | re.M):
    text = re.sub(r'^sha512sums=".*?"\s*$', new_block.rstrip("\n"), text, count=1, flags=re.S | re.M)
else:
    text = text.rstrip("\n") + "\n" + new_block
open(path, "w", encoding="utf-8", newline="\n").write(text)
PY
	rm -rf "$STAGE_TMP"
	trap - EXIT
	BUILD_PKGS="$BUILD_PKGS begonia-support"
fi

# 4. (default on, A13; injection, no --force) patched userspace packages from sources/packages/
# Excluded on purpose (Plasma Mobile / unrelated desktop apps):
#   plasma-mobile, plasma-keyboard, cosmic-ext-camera, discover, hunspell-ru
if [ "${BEGONIA_BUILD_PATCHED:-1}" = "1" ]; then
	for p in mesa modemmanager libcamera iio-sensor-proxy; do
		if [ -d "$D/sources/packages/$p" ]; then
			rm -rf "$MAIN/$p"
			cp -r "$D/sources/packages/$p" "$MAIN/"
			BUILD_PKGS="$BUILD_PKGS $p"
		fi
	done
	if [ "${BEGONIA_BUILD_LIBFPRINT:-0}" = "1" ] && [ -d "$D/sources/packages/libfprint" ]; then
		rm -rf "$MAIN/libfprint"
		cp -r "$D/sources/packages/libfprint" "$MAIN/"
		BUILD_PKGS="$BUILD_PKGS libfprint"
	fi
fi

# 4b. (default on) Tianma touch firmware overlay. Pins firmware-xiaomi-begonia to
# mt6785-mainline/firmware commit ea59e1c (the one with
# novatek/nt36672a_begonia_tianma.bin.zst) and installs the Tianma blob as
# nt36672a_begonia_csot.bin.zst (the filename the DTS asks for): this is the
# manual initramfs test that worked on the phone (touch went from ghosting /
# dead edges to working well). Patch 0132 (DTS asking for the Tianma name) was
# reverted because the packaged variant never made the touch work. The tarball
# is fetched by abuild and checked by sha512; no proprietary blob is stored here.
if [ "${BEGONIA_BUILD_FIRMWARE:-1}" = "1" ] && [ -d "$D/sources/packages/firmware-xiaomi-begonia" ]; then
	rm -rf "$TESTING/firmware-xiaomi-begonia"
	cp -r "$D/sources/packages/firmware-xiaomi-begonia" "$TESTING/firmware-xiaomi-begonia"
	BUILD_PKGS="$BUILD_PKGS firmware-xiaomi-begonia"
fi

# 5. Verify the pinned kernel tarball, checksums and build
verify_kernel_tarball
pmbootstrap checksum $BUILD_PKGS
pmbootstrap build --arch aarch64 $BUILD_PKGS
