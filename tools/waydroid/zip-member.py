#!/usr/bin/env python3
"""Stream one member out of a remote ZIP to disk without keeping the ZIP.

Waydroid images are a 52-673 MB zip holding a single raw ext4 image.  On a
box with a nearly full disk we can decompress the member straight to the
destination, so peak usage is the image only, not the image plus the zip.

usage: zip-member.py URL MEMBER DEST
"""
import sys
import urllib.request
import zipfile

UA = {"User-Agent": "cheip-waydroid-research/1.0"}


class HttpFile:
    """Minimal seekable reader over HTTP range requests."""

    def __init__(self, url):
        self.url = url
        req = urllib.request.Request(url, headers=UA)
        with urllib.request.urlopen(req, timeout=60) as r:
            self.url = r.geturl()
            self.size = int(r.headers["Content-Length"])
        self.pos = 0

    def seek(self, off, whence=0):
        if whence == 0:
            self.pos = off
        elif whence == 1:
            self.pos += off
        else:
            self.pos = self.size + off
        return self.pos

    def tell(self):
        return self.pos

    def seekable(self):
        return True

    def read(self, n=-1):
        if n is None or n < 0:
            n = self.size - self.pos
        if n == 0:
            return b""
        end = min(self.size, self.pos + n) - 1
        h = dict(UA)
        h["Range"] = "bytes=%d-%d" % (self.pos, end)
        req = urllib.request.Request(self.url, headers=h)
        with urllib.request.urlopen(req, timeout=120) as r:
            data = r.read()
        self.pos += len(data)
        return data


def main():
    url, member, dest = sys.argv[1], sys.argv[2], sys.argv[3]
    hf = HttpFile(url)
    zf = zipfile.ZipFile(hf)
    info = zf.getinfo(member)
    print("member %s: %d bytes uncompressed -> %s" % (member, info.file_size, dest))
    done = 0
    with zf.open(info) as src, open(dest, "wb") as out:
        while True:
            chunk = src.read(4 << 20)
            if not chunk:
                break
            out.write(chunk)
            done += len(chunk)
            print("  %6.1f%% %d/%d" % (100.0 * done / info.file_size, done, info.file_size),
                  flush=True)
    print("done:", dest, done, "bytes")


if __name__ == "__main__":
    main()
