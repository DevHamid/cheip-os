#!/bin/sh
# Builds the local package set for the Mi 6X inside a pmaports clone.
#   prepare-aports.sh <pmaports-dir> <repo-dir>
# - device-xiaomi-wayne: from this repo
# - linux-xiaomi-wayne: the pmOS sdm660 kernel package plus our patches
# Nothing here contains vendor files.
set -eu
PMA="$1"; REPO="$2"; DEV="$REPO/devices/xiaomi-wayne"
SRC="$PMA/device/testing/linux-postmarketos-qcom-sdm660"
DST="$PMA/device/testing/linux-xiaomi-wayne"

rm -rf "$DST"; cp -r "$SRC" "$DST"
mv "$DST/config-postmarketos-qcom-sdm660.aarch64" "$DST/config-xiaomi-wayne.aarch64"
cp "$DEV"/kernel/*.patch "$DST/"
# optional extra config lines for this device, one per line (CONFIG_X=y)
if [ -f "$DEV/kernel/config-additions" ]; then
	cat "$DEV/kernel/config-additions" >> "$DST/config-xiaomi-wayne.aarch64"
fi

A="$DST/APKBUILD"
sed -i 's|^_flavor=.*|_flavor="xiaomi-wayne"|' "$A"
sed -i '/pmb:kconfigcheck-community/d' "$A"
# The kernel source tarball comes from codeload.github.com, which answers
# anonymous downloads of this 254 MB tag archive with "429 Too Many Requests"
# and kills the build in `abuild checksum` (runs 51773730647 and its retry,
# 2026-12-25; also 49712022334 on 2026-12-16). Take it from the mirror in the
# "distfiles" release instead. When the tag changes, upload the new archive
# there first - and repack it so it unpacks to linux-<pkgver>-sdm660 (the web
# archive drops the leading "v", the API one names the directory after the
# commit), or the APKBUILD's builddir no longer matches. The check below fails
# loudly if the mirror line did not land.
MIRROR=https://github.com/DevHamid/cheip-os/releases/download/distfiles
sed -i "s|https://github.com/sdm660-mainline/linux/archive/refs/tags/|$MIRROR/|" "$A"
grep -q "$MIRROR" "$A" || {
	echo "prepare-aports: kernel source line does not point at $MIRROR" >&2
	echo "the pmaports APKBUILD changed shape; fix the sed, then re-run" >&2
	exit 1
}
# source list: the config file and our patches
PATCHES=$(cd "$DST" && ls *.patch | sed 's/^/\t/')
python3 - "$A" "$PATCHES" <<'PY'
import re, sys
a, patches = sys.argv[1], sys.argv[2]
t = open(a).read()
t = re.sub(r'(config-\$_flavor\.aarch64\n)', lambda m: m.group(1) + patches + "\n", t, count=1)
t = re.sub(r'sha512sums="[^"]*"', 'sha512sums=""', t, flags=re.S)
open(a, "w").write(t)
PY
mkdir -p "$PMA/device/testing/device-xiaomi-wayne"
cp "$DEV"/pmaports/device-xiaomi-wayne/* "$PMA/device/testing/device-xiaomi-wayne/"
echo "prepared: $DST"; grep -n -A8 '^source=' "$A"
