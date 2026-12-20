#!/bin/sh
# test-inject-local.sh - end-to-end test of inject-play-layer.py with no phone,
# no Waydroid and no 900 MB download.
#
# It builds a small ext4 image that mimics a Waydroid system.img (/system/build.prop,
# /system/app, /system/priv-app, /system/etc/permissions), wraps it in a zip the
# way Waydroid ships it, fabricates a Play layer with a couple of APK-sized files
# plus their real sha256 values, then runs the real builder against it and the
# offline verifier on the result.
#
# usage: tools/waydroid/test-inject-local.sh [work-dir]
# needs: e2fsprogs (mke2fs, debugfs, e2fsck, resize2fs), python3, zip/unzip optional
set -e
WORK=${1:-/tmp/cheip-play-test}
HERE=$(cd "$(dirname "$0")" && pwd)
rm -rf "$WORK"
mkdir -p "$WORK/stage/system/app" "$WORK/stage/system/priv-app/Shell" \
         "$WORK/stage/system/etc/permissions" "$WORK/layer/com.google.android.gsf" \
         "$WORK/layer/com.android.vending" "$WORK/out" "$WORK/stock"

echo "== building a 160 MB ext4 image that looks like a Waydroid system.img"
mke2fs -q -t ext4 -d "$WORK/stage" -L / -b 4096 "$WORK/stock/system.img" 160M
printf 'ro.build.version.sdk=33\nro.build.version.release=13\nro.build.type=userdebug\nro.control_privapp_permissions=enforce\n' \
    > "$WORK/build.prop"
printf 'Shell.apk\n' > "$WORK/shell.txt"
cat > "$WORK/privapp.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<permissions><privapp-permissions package="com.android.shell"><permission name="android.permission.INTERACT_ACROSS_USERS"/></privapp-permissions></permissions>
EOF
cat > "$WORK/dbg" <<EOF
mkdir /system/priv-app
write $WORK/shell.txt /system/priv-app/Shell/Shell.apk
write $WORK/build.prop /system/build.prop
write $WORK/privapp.xml /system/etc/permissions/privapp-permissions-platform.xml
EOF
debugfs -w -f "$WORK/dbg" "$WORK/stock/system.img" >/dev/null 2>&1 || true
rm -f "$WORK/dbg"
e2fsck -fy "$WORK/stock/system.img" >/dev/null 2>&1 || true

echo "== wrapping it as the OTA zip cheip-helper would download"
python3 - "$WORK" <<'PY'
import sys, zipfile, os
w = sys.argv[1]
with zipfile.ZipFile(os.path.join(w, 'stock', 'lineage-20.0-TEST-VANILLA-waydroid_arm64-system.zip'),
                     'w', zipfile.ZIP_DEFLATED) as z:
    z.write(os.path.join(w, 'stock', 'system.img'), 'system.img')
PY

echo "== fabricating a Play layer (2 packages, real sha256, APK-sized payload)"
head -c 7000000 /dev/urandom > "$WORK/layer/com.google.android.gsf/base.apk"
head -c 1200000 /dev/urandom > "$WORK/layer/com.android.vending/base.apk"
head -c 300000  /dev/urandom > "$WORK/layer/com.android.vending/split_config.arm64_v8a.apk"
python3 - "$WORK" <<'PY'
import sys, os, json, hashlib
w = sys.argv[1]
layer = {'api': 33, 'abi': 'arm64-v8a', 'metadataUrl': 'local-test', 'packages': {}}
for pkg, ver in (('com.google.android.gsf', 33), ('com.android.vending', 85202230)):
    d = os.path.join(w, 'layer', pkg)
    files = []
    for name in sorted(os.listdir(d)):
        blob = open(os.path.join(d, name), 'rb').read()
        files.append({'name': name, 'sha256': hashlib.sha256(blob).hexdigest(),
                      'size': len(blob), 'url': 'local-test'})
    layer['packages'][pkg] = {'package': pkg, 'versionCode': ver, 'versionName': 'test',
                              'minSdk': 31, 'maxSdk': None, 'abis': ['arm64-v8a'],
                              'files': files, 'bytes': sum(f['size'] for f in files)}
json.dump(layer, open(os.path.join(w, 'layer', 'layer.json'), 'w'), indent=1)
PY

echo
echo "== running the real builder (place=user-app)"
python3 "$HERE/inject-play-layer.py" \
    --src "$WORK/stock/lineage-20.0-TEST-VANILLA-waydroid_arm64-system.zip" \
    --layer "$WORK/layer" --place user-app --out "$WORK/out" \
    --url https://example.invalid/lineage-20.0-TEST-CHEIP-waydroid_arm64-system.zip

echo
echo "== running the real builder (place=system-app) on the same stock image"
python3 "$HERE/inject-play-layer.py" \
    --src "$WORK/stock/lineage-20.0-TEST-VANILLA-waydroid_arm64-system.zip" \
    --layer "$WORK/layer" --place system-app --out "$WORK/out2" \
    --url https://example.invalid/lineage-20.0-TEST2-CHEIP-waydroid_arm64-system.zip \
    > "$WORK/out2.log" 2>&1
tail -n 25 "$WORK/out2.log"

echo
echo "== serving out/ and running the helper's own download+sha256 path"
python3 - "$WORK" <<'PY'
import json, os, sys
w = sys.argv[1]
p = os.path.join(w, 'out', 'VANILLA.json')
doc = json.load(open(p))
e = doc['response'][0]
e['url'] = 'http://127.0.0.1:8731/' + e['filename']
json.dump(doc, open(p, 'w'), indent=1)
print(e['url'])
PY
( cd "$WORK/out" && exec python3 -m http.server 8731 --bind 127.0.0.1 >/dev/null 2>&1 ) &
srv=$!
sleep 2
python3 "$HERE/ota-json.py" --check "$WORK/out/VANILLA.json"
rc=$?
kill $srv 2>/dev/null
echo "ota-json --check exit: $rc"
exit $rc
