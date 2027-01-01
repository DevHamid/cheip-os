#!/usr/bin/env python3
"""What a published image really contains, without a phone and without root.

    scan-image.py xiaomi-wayne.img.xz [string ...]

Streams the decompressed image and reports the offset of the first hit for each
string (a built-in list when none is given). Nothing is written to disk, so an
845 MB image costs one pass of I/O and no space - which matters on the build
box. Used on 2026-12-16 to prove that ModemManager reached the rootfs and that
its init scripts had *not*, which a green run does not tell you.
"""
import lzma
import sys

DEFAULT = [
    "mm-qrtr-bus-watcher.c",          # /usr/sbin/ModemManager
    "qrtr services ready for node",   # its QRTR path
    "mmcli",                          # the CLI
    "ModemManager Daemon",            # /etc/init.d/modemmanager
    "supervise-daemon",               # any openrc init script
    "/etc/init.d/dbus",
    "/etc/init.d/polkit",
    "org.freedesktop.ModemManager1",
]


def scan(path, patterns):
    found = {}
    overlap = 4096
    tail = b""
    off = 0
    with lzma.open(path, "rb") as f:
        while True:
            chunk = f.read(1 << 22)
            if not chunk:
                break
            buf = tail + chunk
            base = off - len(tail)
            for p in patterns:
                if p not in found:
                    i = buf.find(p)
                    if i >= 0:
                        found[p] = base + i
            off += len(chunk)
            tail = buf[-overlap:]
    return off, found


def main():
    if len(sys.argv) < 2:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    patterns = [a.encode() for a in sys.argv[2:]] or [p.encode() for p in DEFAULT]
    total, found = scan(sys.argv[1], patterns)
    print("decompressed bytes:", total)
    for p in patterns:
        print("%-34s %s" % (p.decode(), found.get(p, "NOT FOUND")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
