#!/usr/bin/env python3
"""Rewrite pmos_boot_uuid / pmos_root_uuid (and loglevel) in a boot image.

A boot-only flash (boot partition replaced, installed rootfs kept) almost
always fails at boot: the freshly built boot image carries the UUIDs of the
rootfs image built alongside it, not the ones on the phone.  The initramfs
then cannot find its root partition -- mount_subpartitions() retries for 10
seconds and drops to the debug shell:

    Trying to mount subpartitions for 10 seconds...
    Mount subpartitions of /dev/mmcblk1p61
    ERROR: failed to mount subpartitions!

The fix is a 36-byte in-place string swap in the boot header, which is what
this tool does (same-length replacement keeps every other offset intact).

Examples:
    # match the phone's installed partitions
    patch-boot-cmdline.py boot.img -o boot-fixed.img \
        --root-uuid f8131399-982d-4200-b793-c89d6dd6c5dd \
        --boot-uuid d1cf7615-3d57-49f9-8904-992430266d9a

    # read what the image currently wants
    patch-boot-cmdline.py boot.img --show

Get the phone's real UUIDs from the initramfs debug shell:
    L=$(losetup -fP --show /dev/mmcblk1p61); blkid ${L}p1 ${L}p2
"""
import argparse
import struct
import sys

HEADER_MAGIC = b"ANDROID!"
CMDLINE_OFF = 64          # cmdline sits at header offset 64 in v0-v2 headers
CMDLINE_LEN = 512


def load_header(path):
    with open(path, "rb") as f:
        head = f.read(4096)
    if head[:8] != HEADER_MAGIC:
        sys.exit(f"{path}: not an Android boot image (no ANDROID! magic)")
    page_size = struct.unpack("<I", head[36:40])[0]
    return bytearray(head), page_size


def get_cmdline(header):
    return bytes(header[CMDLINE_OFF:CMDLINE_OFF + CMDLINE_LEN])


def set_field(cmdline, key, value):
    """Replace '<key><36-char uuid>' in place; value must be the same length."""
    marker = key.encode() + b"="
    i = cmdline.find(marker)
    if i < 0:
        return cmdline, False
    start = i + len(marker)
    old = cmdline[start:start + len(value)]
    if old == value.encode():
        return cmdline, False
    if len(value) != 36:
        sys.exit(f"{key}: expected a 36-char UUID, got {len(value)}")
    return cmdline[:start] + value.encode() + cmdline[start + 36:], True


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("image")
    ap.add_argument("-o", "--output")
    ap.add_argument("--root-uuid")
    ap.add_argument("--boot-uuid")
    ap.add_argument("--loglevel", type=int)
    ap.add_argument("--show", action="store_true", help="print the cmdline and exit")
    a = ap.parse_args()

    header, page_size = load_header(a.image)
    cmdline = get_cmdline(header)

    if a.show or not any((a.root_uuid, a.boot_uuid, a.loglevel is not None)):
        print(cmdline.split(b"\0")[0].decode(errors="replace"))
        return

    changed = False
    for key, val in (("pmos_boot_uuid", a.boot_uuid), ("pmos_root_uuid", a.root_uuid)):
        if val:
            cmdline, did = set_field(cmdline, key, val)
            print(f"{key}: {'patched' if did else 'already ' + val}")
            changed |= did
    if a.loglevel is not None:
        old = b"loglevel=7"
        new = b"loglevel=%d" % a.loglevel
        if old in cmdline and a.loglevel != 7:
            cmdline = cmdline.replace(old, new)
            print(f"loglevel: {old.decode()} -> {new.decode()}")
            changed = True

    if not changed:
        print("nothing to change")
        return

    header[CMDLINE_OFF:CMDLINE_OFF + CMDLINE_LEN] = cmdline
    out = a.output or (a.image + ".patched")
    with open(a.image, "rb") as src, open(out, "wb") as dst:
        src.seek(0)
        data = bytearray(src.read())
    data[:page_size] = header[:page_size]
    with open(out, "wb") as f:
        f.write(data)
    print(f"wrote {out}")
    print("new cmdline:", bytes(header[CMDLINE_OFF:CMDLINE_OFF + CMDLINE_LEN]).split(b"\0")[0].decode(errors="replace"))


if __name__ == "__main__":
    main()
