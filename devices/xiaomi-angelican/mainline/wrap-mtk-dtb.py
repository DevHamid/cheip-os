#!/usr/bin/env python3
"""Wrap a raw FDT in the 64-byte MediaTek DTB container used by Xiaomi LK.

Usage: wrap-mtk-dtb.py <input.dtb> [output.dtb]

boot-deploy (header v2) passes the DTB file to mkbootimg unchanged, but the
Redmi 9C NFC bootloader expects the DTB inside a MediaTek dt_table: a
32-byte table header, one 32-byte entry (raw FDT at offset 64) and the raw
FDT itself. A raw FDT (magic d00dfeed) hangs at the Redmi logo with no USB.
Wrapping the raw DTB built from mainline/ gives the byte-identical DTB of
boot-mainline-v28.img (64 484 B, sha256
f9c9afb7aabe35ac4a29237b7122792206f0220a64d96bdc0dc90ce1702c5134).

Without an output path the input file is replaced in place.
"""
import struct
import sys

DT_TABLE_MAGIC = 0xD7B7AB1E
FDT_MAGIC = 0xD00DFEED
HEADER_SIZE = 32
ENTRY_SIZE = 32
ENTRY_OFFSET = 32
RAW_OFFSET = 64
PAGE_SIZE = 2048


def main() -> int:
    if len(sys.argv) not in (2, 3):
        print("usage: wrap-mtk-dtb.py <input.dtb> [output.dtb]", file=sys.stderr)
        return 2
    src = sys.argv[1]
    dst = sys.argv[2] if len(sys.argv) == 3 else src
    with open(src, "rb") as f:
        raw = f.read()
    if len(raw) < RAW_OFFSET or struct.unpack_from(">I", raw, 0)[0] != FDT_MAGIC:
        print(f"{src}: not a raw device tree blob (FDT magic d00dfeed)", file=sys.stderr)
        return 1
    total = struct.unpack_from(">I", raw, 4)[0]
    if total != len(raw):
        print(f"{src}: FDT totalsize {total} does not match file size {len(raw)}", file=sys.stderr)
        return 1
    header = struct.pack(">8I", DT_TABLE_MAGIC, RAW_OFFSET + len(raw),
                         HEADER_SIZE, ENTRY_SIZE, 1, ENTRY_OFFSET, PAGE_SIZE, 0)
    entry = struct.pack(">8I", len(raw), RAW_OFFSET, 0, 0, 0, 0, 0, 0)
    with open(dst, "wb") as f:
        f.write(header + entry + raw)
    return 0


if __name__ == "__main__":
    sys.exit(main())
