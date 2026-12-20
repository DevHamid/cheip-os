#!/usr/bin/env python3
"""Inspect a remote ZIP's central directory without downloading the payload.

Uses HTTP range requests to read the ZIP end-of-central-directory record and
the central directory itself, so we can learn member names, compressed and
uncompressed sizes, and the compression method for a multi-hundred-MB image
archive on a host with no free disk space.

usage: zip-range.py URL
"""
import sys
import struct
import urllib.request

UA = {"User-Agent": "cheip-waydroid-research/1.0"}


def resolve(url):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.geturl(), r.headers.get("Content-Length")


def get_range(url, start, end):
    h = dict(UA)
    h["Range"] = "bytes=%d-%d" % (start, end)
    req = urllib.request.Request(url, headers=h)
    with urllib.request.urlopen(req, timeout=120) as r:
        data = r.read()
    return data


def read_tail(url, size, n=65557):
    start = max(0, size - n)
    return get_range(url, start, size - 1), start


def find_eocd(buf):
    i = buf.rfind(b"PK\x05\x06")
    if i < 0:
        raise SystemExit("no EOCD record found")
    return i


def main():
    url = sys.argv[1]
    real, clen = resolve(url)
    print("resolved:", real)
    size = int(clen)
    print("size:", size)
    tail, tail_start = read_tail(real, size)
    i = find_eocd(tail)
    (sig, disk, cd_disk, n_this, n_total, cd_size, cd_off, clen_field) = struct.unpack(
        "<IHHHHIIH", tail[i:i + 22])
    print("entries:", n_total, "cd_size:", cd_size, "cd_offset:", cd_off)
    if cd_off == 0xFFFFFFFF or n_total == 0xFFFF:
        print("ZIP64 central directory; falling back to full-tail scan")
        raise SystemExit("zip64 not handled")

    # central directory may be bigger than our tail window: fetch it exactly
    if cd_off >= tail_start:
        cd = tail[cd_off - tail_start:cd_off - tail_start + cd_size]
    else:
        cd = get_range(real, cd_off, cd_off + cd_size - 1)

    p = 0
    total_uncompressed = 0
    while p < len(cd) and cd[p:p + 4] == b"PK\x01\x02":
        (sig, vm, vn, flag, method, mtime, mdate, crc, csize, usize,
         nlen, elen, clen2, diskno, iattr, eattr, lho) = struct.unpack(
            "<IHHHHHHIIIHHHHHII", cd[p:p + 46])
        name = cd[p + 46:p + 46 + nlen].decode("utf-8", "replace")
        total_uncompressed += usize
        print("  %-60s method=%-2d csize=%-12d usize=%-12d crc=%08x"
              % (name, method, csize, usize, crc))
        p += 46 + nlen + elen + clen2
    print("total uncompressed: %d (%.2f GiB)"
          % (total_uncompressed, total_uncompressed / 2**30))


if __name__ == "__main__":
    main()
