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

# Fail fast, before any copy, if kernel/*.patch drifted from kernel/MANIFEST.md
# (unlisted patch, edited hash, numbering gap, duplicate content). The record of
# "tree, tag, commit" otherwise lives only in prose.
python3 "$DEV/tools/patch-manifest-check.py" "$DEV/kernel"
echo "pmaports: $(git -C "$PMA" rev-parse --short HEAD 2>/dev/null || echo 'not a git clone')"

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
