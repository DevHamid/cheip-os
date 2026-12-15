#!/bin/sh
# Packs a recovery-flashable Cheip OS zip for the Mi 6X.
#   pack.sh <boot.img> <rootfs.img> <version> <out.zip>
# The zip is flashed with "adb sideload" from TWRP (see tools/romzip/README.md).
set -eu
BOOT=$1; ROOT=$2; VER=$3; OUT=$4
HERE=$(dirname "$(readlink -f "$0")")

# absolute output path: the zip branch runs inside the staging directory, so a
# relative $OUT would be created there and then removed with it
case "$OUT" in
	/*) ;;
	*) OUT="$PWD/$OUT" ;;
esac

command -v zip >/dev/null || command -v python3 >/dev/null || { echo "need zip or python3"; exit 1; }
[ "$(head -c 8 "$BOOT")" = "ANDROID!" ] || { echo "$BOOT is not an Android boot image"; exit 1; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

# A sparse image (Android's simg format) is a container, not a filesystem: the
# bytes start with the simg header, so a partition written with it has no
# partition table and the initramfs stops at "failed to mount subpartitions"
# (seen on the Mi 6X, 2026-12-15). Expand it, or refuse.
if [ "$(python3 -c 'import sys;print(open(sys.argv[1],"rb").read(4).hex())' "$ROOT")" = "3aff26ed" ]; then
	echo "$ROOT is a sparse image (Android simg), not a disk image"
	if command -v simg2img >/dev/null 2>&1; then
		echo "  expanding it before packing"
		simg2img "$ROOT" "$T/rootfs.raw" && ROOT="$T/rootfs.raw"
	else
		echo "  refusing: written raw it would not boot (no partition table)"
		echo "  install android-sdk-libsparse-utils for simg2img, or build without deviceinfo_flash_sparse"
		exit 1
	fi
fi
mkdir -p "$T/META-INF/com/google/android"
cp "$BOOT" "$T/boot.img"
gzip -9 -c "$ROOT" > "$T/rootfs.img.gz"
cp "$HERE/update-binary" "$T/META-INF/com/google/android/update-binary"
chmod 755 "$T/META-INF/com/google/android/update-binary"
cat > "$T/META-INF/com/google/android/updater-script" <<'EOF'
# The real work is in update-binary (a shell script, as in AnyKernel3).
ui_print("Cheip OS");
EOF
cat > "$T/version" <<EOF
$VER
EOF

if [ -z "${ROMZIP_NO_ZIP:-}" ] && command -v zip >/dev/null; then
	( cd "$T" && zip -q -r -X "$OUT" . -x '.*' )
else
	# same result without the zip tool (minimal containers, some distros)
	python3 - "$T" "$OUT" <<'PY'
import os, sys, zipfile
root, out = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for d, _, files in os.walk(root):
        for f in sorted(files):
            p = os.path.join(d, f)
            z.write(p, os.path.relpath(p, root))
PY
fi

echo "packed: $OUT"
echo "  boot.img      $(stat -c%s "$T/boot.img") bytes"
echo "  rootfs.img.gz $(stat -c%s "$T/rootfs.img.gz") bytes"
echo "  zip           $(stat -c%s "$OUT") bytes"
sha256sum "$OUT"
