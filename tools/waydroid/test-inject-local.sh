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
echo "== checking the publish directory: exactly one zip, named by build.json"
n=$(ls "$WORK/out"/*.zip | wc -l)
[ "$n" -eq 1 ] || { echo "FAIL: out/ holds $n zip(s), expected 1"; exit 1; }
python3 - "$WORK" <<'PY'
import json, os, sys
w = sys.argv[1]
m = json.load(open(os.path.join(w, 'out', 'build.json')))
assert os.path.isfile(m['zip']), m['zip']
assert os.path.basename(m['zip']).endswith('-CHEIP-waydroid_arm64-system.zip'), m['zip']
assert m['sha256'] and m['size'] > 0 and m['place'] == 'user-app', m
print('build.json: %s, sha256 %s, %d bytes' % (os.path.basename(m['zip']), m['sha256'][:16], m['size']))
PY

echo
echo "== ext4_read() tells 'image unreadable' apart from 'path missing'"
head -c 3000000 /dev/urandom > "$WORK/not-ext4.bin"
python3 - "$HERE" "$WORK" <<'PY'
import sys
from importlib.machinery import SourceFileLoader
here, w = sys.argv[1], sys.argv[2]
m = SourceFileLoader('inj', here + '/inject-play-layer.py').load_module()
for path, want in ((w + '/not-ext4.bin', 'error'),
                   (w + '/stock/system.img', 'missing'),
                   (w + '/stock/system.img', 'ok')):
    probe = '/system/priv-app' if want == 'ok' else (
        '/system/nope' if want == 'missing' else '/system/priv-app')
    kind, _ = m.ext4_read(path, probe)
    assert kind == want, (path, probe, kind, want)
print('ext4_read: error / missing / ok classified correctly')
PY

echo
echo "== negative test: a clean but empty system image must FAIL, not pass vacuously"
mkdir -p "$WORK/emptystage" "$WORK/empty"
mke2fs -q -t ext4 -d "$WORK/emptystage" -L / -b 4096 "$WORK/empty/system.img" 64M
python3 - "$WORK" <<'PY'
import sys, zipfile, os
w = sys.argv[1]
with zipfile.ZipFile(os.path.join(w, 'empty', 'lineage-20.0-EMPTY-VANILLA-waydroid_arm64-system.zip'),
                     'w', zipfile.ZIP_DEFLATED) as z:
    z.write(os.path.join(w, 'empty', 'system.img'), 'system.img')
PY
set +e
python3 "$HERE/inject-play-layer.py" \
    --verify "$WORK/empty/lineage-20.0-EMPTY-VANILLA-waydroid_arm64-system.zip" \
    --place system-app --layer "$WORK/layer" > "$WORK/neg-verify.log" 2>&1
rc=$?
set -e
tail -n 14 "$WORK/neg-verify.log"
[ "$rc" -eq 1 ] || { echo "FAIL: empty image verified as PASS (rc=$rc)"; exit 1; }
grep -q 'VERDICT: FAIL' "$WORK/neg-verify.log" || { echo "FAIL: no 'VERDICT: FAIL'"; exit 1; }
grep -q 'layer package(s) absent' "$WORK/neg-verify.log" || { echo "FAIL: layer packages not reported missing"; exit 1; }
echo "negative test OK: empty image -> VERDICT: FAIL (rc=1)"

echo
echo "== negative test: a zip whose system.img is not ext4 exits non-zero"
mkdir -p "$WORK/neg"
python3 - "$WORK" <<'PY'
import sys, zipfile, os
w = sys.argv[1]
with zipfile.ZipFile(os.path.join(w, 'neg', 'lineage-20.0-NEG-VANILLA-waydroid_arm64-system.zip'), 'w') as z:
    z.write(os.path.join(w, 'not-ext4.bin'), 'system.img')
PY
set +e
python3 "$HERE/inject-play-layer.py" \
    --verify "$WORK/neg/lineage-20.0-NEG-VANILLA-waydroid_arm64-system.zip" \
    --place system-app --layer "$WORK/layer" > "$WORK/neg2.log" 2>&1
rc=$?
set -e
tail -n 3 "$WORK/neg2.log"
[ "$rc" -ne 0 ] || { echo "FAIL: a non-ext4 image verified as PASS"; exit 1; }
echo "negative test OK: non-ext4 image -> rc=$rc"

echo
echo "== negative test: a privapp allowlist naming a Google package must FAIL"
mkdir -p "$WORK/badstage/system/app/com.google.android.gsf" \
         "$WORK/badstage/system/priv-app/Shell" \
         "$WORK/badstage/system/etc/permissions" "$WORK/bad"
printf 'ro.build.version.sdk=33\nro.build.type=userdebug\n' > "$WORK/badstage/system/build.prop"
printf 'x\n' > "$WORK/badstage/system/app/com.google.android.gsf/base.apk"
printf 'x\n' > "$WORK/badstage/system/priv-app/Shell/Shell.apk"
cat > "$WORK/badstage/system/etc/permissions/privapp-permissions-gms.xml" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<permissions><privapp-permissions package="com.google.android.gms"><permission name="android.permission.INSTALL_PACKAGES"/></privapp-permissions></permissions>
EOF
mke2fs -q -t ext4 -d "$WORK/badstage" -L / -b 4096 "$WORK/bad/system.img" 64M
python3 - "$WORK" <<'PY'
import sys, zipfile, os
w = sys.argv[1]
with zipfile.ZipFile(os.path.join(w, 'bad', 'lineage-20.0-BAD-VANILLA-waydroid_arm64-system.zip'),
                     'w', zipfile.ZIP_DEFLATED) as z:
    z.write(os.path.join(w, 'bad', 'system.img'), 'system.img')
PY
set +e
python3 "$HERE/inject-play-layer.py" \
    --verify "$WORK/bad/lineage-20.0-BAD-VANILLA-waydroid_arm64-system.zip" \
    --place system-app --layer "$WORK/layer" > "$WORK/bad.log" 2>&1
rc=$?
set -e
grep -E 'FAIL|invariant|VERDICT' "$WORK/bad.log"
[ "$rc" -eq 1 ] || { echo "FAIL: an image with a Google privapp allowlist verified as PASS"; exit 1; }
grep -q 'allowlist names a Google package' "$WORK/bad.log" \
    || { echo "FAIL: the allowlist check did not fire"; exit 1; }
echo "negative test OK: Google privapp allowlist -> VERDICT: FAIL (rc=1)"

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
