#!/bin/sh
# Packs a recovery-flashable Cheip OS zip for the Mi 6X.
#   pack.sh <boot.img> <rootfs.img> <version> <out.zip>
# The zip is flashed with "adb sideload" from TWRP (see tools/romzip/README.md).
set -eu
BOOT=$1; ROOT=$2; VER=$3; OUT=$4
HERE=$(dirname "$(readlink -f "$0")")

command -v zip >/dev/null || { echo "zip is missing"; exit 1; }
[ "$(head -c 8 "$BOOT")" = "ANDROID!" ] || { echo "$BOOT is not an Android boot image"; exit 1; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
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

( cd "$T" && zip -q -r -X "$OUT" . -x '.*' )

echo "packed: $OUT"
echo "  boot.img      $(stat -c%s "$T/boot.img") bytes"
echo "  rootfs.img.gz $(stat -c%s "$T/rootfs.img.gz") bytes"
echo "  zip           $(stat -c%s "$OUT") bytes"
sha256sum "$OUT"
