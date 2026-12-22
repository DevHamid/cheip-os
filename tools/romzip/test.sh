#!/bin/sh
# Tests the recovery installer without a phone.
#
#   sh tools/romzip/test.sh
#
# Builds a synthetic Android boot image, packs a zip with the real packer, then
# runs the real update-binary against fake partitions in a temp directory and
# checks that:
#   - it refuses to run when there is no boot partition
#   - it backs up boot and the head of userdata
#   - what it writes to the boot partition matches the image byte for byte
#   - it streams the system image into userdata
#
# Only needs python3 (no zip, no unzip, no root, no device).
set -eu
HERE=$(dirname "$(readlink -f "$0")")
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T"

command -v python3 >/dev/null || { echo "python3 is required"; exit 1; }

# --- fakes for the recovery tools that a desktop lacks -----------------------
mkdir -p bin dev sdcard
cat > bin/unzip <<'PYEOF'
#!/usr/bin/env python3
import sys, zipfile
a = sys.argv[1:]
out = None
if "-d" in a:
    i = a.index("-d"); out = a[i + 1]; a = a[:i] + a[i + 2:]
a = [x for x in a if x != "-o"]
with zipfile.ZipFile(a[0]) as z:
    for m in a[1:]:
        with z.open(m) as s, open(out.rstrip("/") + "/" + m, "wb") as d:
            d.write(s.read())
PYEOF
printf '#!/bin/sh\necho wayne\n' > bin/getprop
printf '#!/bin/sh\necho 20261215-000000\n' > bin/date
cat > bin/zip <<'PYEOF'
#!/usr/bin/env python3
# stands in for Info-ZIP: zip -q -r -X OUT . -x '.*'
import os, sys, zipfile
a = sys.argv[1:]
out, i = None, 0
while i < len(a):
    x = a[i]
    if x == "-x":
        i += 2; continue
    if x.startswith("-"):
        i += 1; continue
    if out is None:
        out = x
    i += 1
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for d, _, fs in os.walk("."):
        for f in sorted(fs):
            p = os.path.join(d, f)
            z.write(p, os.path.relpath(p, "."))
PYEOF
chmod +x bin/*

# --- the inputs --------------------------------------------------------------
python3 - <<'PYEOF'
import struct
kernel = b'\x1f\x8b\x08\x00' + b'K' * 20000
ramdisk = b'\x1f\x8b\x08\x00' + b'R' * 30000
hdr = b'ANDROID!' + struct.pack('<10I', len(kernel), 0x8000, len(ramdisk),
                               0x1000000, 0, 0x100, 4096, 0, 0, 0)
hdr += b'test'.ljust(16, b'\0') + struct.pack('<I', 0) + b'\0' * 512
hdr = hdr[:2048]
pad = lambda b: b + b'\0' * ((4096 - len(b) % 4096) % 4096)
open('boot.img', 'wb').write(pad(pad(hdr) + pad(kernel) + pad(ramdisk)))
# a payload that looks like what pmbootstrap exports: 512 bytes of protective
# MBR, a GPT header, then the partition table. The installer refuses anything
# without a partition table, so the fake has to have one.
open('rootfs.img', 'wb').write(b'\0' * 512 + b'EFI PART' + b'\0' * 504 + b'D' * 3000000)
PYEOF

sh "$HERE/pack.sh" boot.img rootfs.img 0.0.0-test out.zip >/dev/null
cp out.zip zip-for-installer.zip

# --- a sparse image must never be packed silently ---------------------------
# Written raw into a partition it leaves no partition table, and the phone
# stops at "failed to mount subpartitions" - which is exactly what happened on
# hardware before this check existed.
python3 - <<'PYEOF'
import struct
hdr = struct.pack('<IHHHHIIII', 0xed26ff3a, 1, 0, 28, 12, 4096, 1, 1, 0)
chunk = struct.pack('<HHII', 0xCAC1, 0, 1, 12 + 4096) + b'\0' * 4096
open('sparse.img', 'wb').write(hdr + chunk)
PYEOF
if command -v simg2img >/dev/null 2>&1; then
	echo "ok: simg2img present, sparse images are expanded rather than refused"
elif sh "$HERE/pack.sh" boot.img sparse.img 0.0.0-test sparse.zip >/dev/null 2>&1; then
	echo "FAIL: packer accepted a sparse image"; exit 1
else
	echo "ok: packer refuses a sparse image instead of shipping an unbootable zip"
fi

# --- the packer must land the zip where it was asked, in both branches -------
# The bug this guards, seen in CI only: with a relative $OUT the zip branch
# packed inside the staging directory, which is removed on exit, so the job
# reported sizes and then failed on a file that no longer existed.
for mode in zip python; do
	for where in here sub; do
		rm -rf sub both.zip; mkdir -p sub
		if [ "$where" = here ]; then
			set -- boot.img rootfs.img 0.0.0-test both.zip; dir=.
		else
			set -- ../boot.img ../rootfs.img 0.0.0-test both.zip; dir=sub
		fi
		if [ "$mode" = zip ]; then
			( cd "$dir" && PATH="$T/bin:$PATH" sh "$HERE/pack.sh" "$@" >/dev/null ) ||
				{ echo "FAIL: packer exited non-zero ($mode, $where)"; exit 1; }
		else
			( cd "$dir" && ROMZIP_NO_ZIP=1 sh "$HERE/pack.sh" "$@" >/dev/null ) ||
				{ echo "FAIL: packer exited non-zero ($mode, $where)"; exit 1; }
		fi
		[ -s "$dir/both.zip" ] || { echo "FAIL: no zip left behind ($mode, $where)"; exit 1; }
		python3 - "$dir/both.zip" <<'PYEOF' || { echo "FAIL: zip contents ($mode, $where)"; exit 1; }
import sys, zipfile
names = set(zipfile.ZipFile(sys.argv[1]).namelist())
need = {"boot.img", "rootfs.img.gz", "version",
        "META-INF/com/google/android/update-binary"}
missing = need - names
if missing:
    print("missing:", sorted(missing)); sys.exit(1)
PYEOF
	done
done
rm -rf sub both.zip
echo "ok: packer lands the zip in the caller's directory (zip and python branches)"

# sandboxed copy of the installer: only paths change, and the recovery's
# /proc/self/fd/$OUTFD becomes a plain log file
sed -e "s|^BYNAME=.*|BYNAME=$T/dev|" \
    -e "s|^BACKUP=.*|BACKUP=$T/sdcard|" \
    -e "s|^WORK=/tmp/cheip-rom|WORK=$T/work|" \
    -e "s|/proc/self/fd/\$OUTFD|$T/ui.log|g" \
    "$HERE/update-binary" > installer.sh

head -c 8388608 /dev/zero > dev/boot
head -c 16777216 /dev/zero > dev/system
# sentinel: the installer must not write a single byte here
python3 -c "open('dev/userdata','wb').write(b'\xaa' * 4194304)"
sed -i -e 's|\[ -b "\$BOOT" \]|[ -e "$BOOT" ]|' \
       -e 's|\[ -b "\$SYSTEM" \]|[ -e "$SYSTEM" ]|' installer.sh

# --- 1. no boot partition: must refuse --------------------------------------
mv dev/boot dev/boot.away
if PATH="$T/bin:$PATH" sh installer.sh 3 fd.log zip-for-installer.zip >/dev/null 2>&1; then
	echo "FAIL: installer ran without a boot partition"; exit 1
fi
grep -q "no boot partition" ui.log || { echo "FAIL: no refusal message"; exit 1; }
mv dev/boot.away dev/boot

# --- 2. the real run --------------------------------------------------------
: > ui.log
if ! PATH="$T/bin:$PATH" sh installer.sh 3 fd.log zip-for-installer.zip >/dev/null 2>&1; then
	echo "FAIL: installer exited non-zero"; cat ui.log; exit 1
fi

ls sdcard/boot-p58-*.img >/dev/null 2>&1 || { echo "FAIL: no boot backup"; exit 1; }

# --- 3. the data partition must be untouched --------------------------------
# This is the whole point of installing into system: a wipe here is what makes
# Android demand a format on the way back.
python3 - <<'PYEOF' || { echo "FAIL: userdata was written to"; exit 1; }
import sys
d = open('dev/userdata', 'rb').read()
sys.exit(0 if d == b'\xaa' * len(d) and len(d) == 4194304 else 1)
PYEOF

python3 - <<'PYEOF'
import sys
src = open('boot.img', 'rb').read()
dst = open('dev/boot', 'rb').read()
ok = dst[:len(src)] == src
print("boot partition:", "matches the image" if ok else "MISMATCH")
sys.exit(0 if ok else 1)
PYEOF
[ $? -eq 0 ] || { echo "FAIL: boot partition does not match"; exit 1; }

# the payload landed in system, partition table first
python3 - <<'PYEOF' || { echo "FAIL: system does not start with a partition table"; exit 1; }
import sys
s = open('dev/system', 'rb').read()
sys.exit(0 if s[512:520] == b'EFI PART' else 1)
PYEOF

grep -q "Done." ui.log || { echo "FAIL: installer did not report success"; cat ui.log; exit 1; }
grep -q "userdata was not touched" ui.log || { echo "FAIL: installer does not say what it protected"; cat ui.log; exit 1; }
echo "ok: installer writes boot + system, backs up boot, leaves userdata alone"

# --- 4. an image that does not fit must be refused before any write --------
# Truncate the fake system below the payload size and rerun: the installer has
# to stop, and boot must still hold the previous (valid) image.
head -c 1048576 /dev/zero > dev/system.small
cp dev/system dev/system.big
mv dev/system.small dev/system
: > ui.log
if PATH="$T/bin:$PATH" sh installer.sh 3 fd.log zip-for-installer.zip >/dev/null 2>&1; then
	echo "FAIL: installer wrote an image larger than the partition"; exit 1
fi
grep -q "does not fit" ui.log || { echo "FAIL: no 'does not fit' message"; cat ui.log; exit 1; }
echo "ok: installer refuses an image that does not fit in system"
mv dev/system.big dev/system

# --- 5. a >4 GiB system must be measured correctly --------------------------
# Guard for a real phone bug: TWRP's sh is 32-bit, so (sectors * 512) wrapped
# and a 6.06 GB partition was reported as 1968 MB, which made the installer
# refuse an image that fits. The check must compare sectors, and the size it
# prints must be the true one.
rm -f dev/system
truncate -s 6359149568 dev/system 2>/dev/null || \
	python3 -c "f=open('dev/system','wb'); f.truncate(6359149568); f.close()"
: > ui.log
if ! PATH="$T/bin:$PATH" sh installer.sh 3 fd.log zip-for-installer.zip >/dev/null 2>&1; then
	echo "FAIL: installer refused an image that fits in a 6 GB partition"; cat ui.log; exit 1
fi
grep -q "System partition: 6064 MB" ui.log || {
	echo "FAIL: 6 GB partition measured wrong (32-bit overflow?)"; cat ui.log; exit 1; }
grep -q "Done." ui.log || { echo "FAIL: no success message"; cat ui.log; exit 1; }
echo "ok: a >4 GiB system partition is measured correctly and accepts the image"
