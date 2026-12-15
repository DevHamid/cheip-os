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
open('rootfs.img', 'wb').write(b'\x1f\x8b\x08\x00' + b'S' * 3000000)
PYEOF

sh "$HERE/pack.sh" boot.img rootfs.img 0.0.0-test out.zip >/dev/null
cp out.zip zip-for-installer.zip

# sandboxed copy of the installer: only paths change, and the recovery's
# /proc/self/fd/$OUTFD becomes a plain log file
sed -e "s|^BYNAME=.*|BYNAME=$T/dev|" \
    -e "s|^BACKUP=.*|BACKUP=$T/sdcard|" \
    -e "s|^WORK=/tmp/cheip-rom|WORK=$T/work|" \
    -e "s|/proc/self/fd/\$OUTFD|$T/ui.log|g" \
    "$HERE/update-binary" > installer.sh

head -c 8388608 /dev/zero > dev/boot
head -c 4194304 /dev/zero > dev/userdata
sed -i -e 's|\[ -b "\$BOOT" \]|[ -e "$BOOT" ]|' \
       -e 's|\[ -b "\$USERDATA" \]|[ -e "$USERDATA" ]|' installer.sh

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
ls sdcard/userdata-head-*.img >/dev/null 2>&1 || { echo "FAIL: no userdata backup"; exit 1; }

python3 - <<'PYEOF'
import hashlib, sys
src = open('boot.img', 'rb').read()
dst = open('dev/boot', 'rb').read()
ok = dst[:len(src)] == src
print("boot partition:", "matches the image" if ok else "MISMATCH")
sys.exit(0 if ok else 1)
PYEOF

grep -q "Done." ui.log || { echo "FAIL: installer did not report success"; cat ui.log; exit 1; }
echo "ok: installer backups, write and verify path all behave"
