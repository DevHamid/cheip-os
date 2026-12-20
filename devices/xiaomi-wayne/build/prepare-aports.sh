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

# --- test/osm-pr239 probe branch only ---------------------------------------
# Build the kernel from the linux-sdm660 branch that already carries
# sdm660-mainline PR #239 (SDM660/636 CPU OSM clock driver, CPU DVFS) in-tree,
# instead of the released tag plus 0004. 0004 IS that PR as a patch
# (byte-identical to `gh pr diff 239`), so keeping both would apply it twice.
# Nothing here changes main: this file only exists on the probe branch.
sed -i 's|linux-$_tag.tar.gz::https://github.com/sdm660-mainline/linux/archive/refs/tags/$_tag.tar.gz|linux-osm-pr239-probe.tar.gz::https://github.com/DevHamid/linux-sdm660/archive/refs/heads/osm-pr239-probe.tar.gz|' "$A"
# the GitHub archive of a branch unpacks as <repo>-<branch>
sed -i 's|^builddir=.*|builddir="$srcdir/linux-sdm660-osm-pr239-probe"|' "$A"
rm -f "$DST/0004-clk-qcom-sdm660-cpu-osm-driver.patch"
# codeload.github.com answers 429 Too Many Requests for this archive on the
# runner IPs (runs 50695881523 attempts 1 and 2, both at `abuild checksum`),
# so materialise the distfile from a git clone instead of wget. git clone is
# a different service and is not rate limited the same way. The prefix must be
# exactly what the tarball would contain: <repo>-<branch>.
T="$WORK/cache_distfiles/linux-osm-pr239-probe.tar.gz"
if [ ! -s "$T" ]; then
	mkdir -p "$WORK/cache_distfiles"
	rm -rf /tmp/osm-src
	git clone --quiet --depth 1 --branch osm-pr239-probe https://github.com/DevHamid/linux-sdm660.git /tmp/osm-src
	git -C /tmp/osm-src archive --format=tar.gz \
		--prefix=linux-sdm660-osm-pr239-probe/ -o "$T" HEAD
	rm -rf /tmp/osm-src
fi
ls -la "$T"
python3 - "$A" <<'PY'
import sys
a = sys.argv[1]
t = open(a).read().replace("\t0004-clk-qcom-sdm660-cpu-osm-driver.patch\n", "")
open(a, "w").write(t)
PY
# ---------------------------------------------------------------------------
echo "prepared: $DST"; grep -n -A8 '^source=' "$A"
