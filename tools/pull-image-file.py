#!/usr/bin/env python3
"""Pull one file out of a chunked cheip image release, without downloading the image.

The `ports` release ships each device image as 1 MiB chunks
(`xiaomi-wayne-NNNN.gz`) plus a manifest that records every chunk's offset,
length and sha256 (see `xiaomi-wayne-manifest.json`). That makes the image
randomly accessible at 1 MiB granularity, so a 2.1 GB image can be read for a
single file by fetching only the chunks that file's metadata and data live in
(a few MB of gzip).

Usage:
  pull-image-file.py --manifest xiaomi-wayne-manifest.json \
                     --partition-scan /lib/modules/7.2.15-sdm660/kernel/drivers/net/ipa2-lite/ipa2_lite.ko \
                     --out ipa2_lite.ko [--repo DevHamid/cheip-os] [--release ports]

  # print the image's own view of a path instead of writing it
  pull-image-file.py --manifest ... --ls /lib/modules

Why not `xz -dc img.xz | debugfs`: the image decompresses to ~2.1 GB and this
box has ~1 GB free; the chunk manifest avoids that entirely.

Exit codes: 0 ok, 2 manifest/usage error, 3 file not found in image.
"""

import argparse
import gzip
import hashlib
import json
import os
import subprocess
import sys
import tempfile

BLOCK = 1 << 20  # manifest chunk granularity


class Chunks:
    """Random-access reader over a manifest-described chunked image."""

    def __init__(self, manifest, cache_dir, repo=None, release=None, fetch=True):
        self.m = manifest
        self.size = manifest["size"]
        self.block = manifest.get("block", BLOCK)
        self.cache = cache_dir
        os.makedirs(self.cache, exist_ok=True)
        self.repo = repo
        self.release = release
        self.fetch = fetch
        self.stats = {"chunks_fetched": 0, "gz_bytes": 0, "cache_hits": 0}
        # file -> (offset, length)
        self.index = {c["file"]: (c["offset"], c["length"]) for c in manifest["chunks"]}

    def _chunk_for(self, off):
        for c in self.m["chunks"]:
            if c["offset"] <= off < c["offset"] + c["length"]:
                return c
        raise IndexError("offset %d outside image (size %d)" % (off, self.size))

    def _load(self, chunk):
        path = os.path.join(self.cache, chunk["file"])
        if not os.path.exists(path):
            if not self.fetch:
                raise FileNotFoundError(path)
            subprocess.run(
                ["gh", "release", "download", self.release, "--repo", self.repo,
                 "-p", chunk["file"], "-D", self.cache, "--clobber"],
                check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
            self.stats["chunks_fetched"] += 1
            self.stats["gz_bytes"] += os.path.getsize(path)
        else:
            self.stats["cache_hits"] += 1
        with gzip.open(path, "rb") as f:
            data = f.read()
        if len(data) != chunk["length"]:
            raise ValueError("%s: %d bytes decompressed, manifest says %d"
                             % (chunk["file"], len(data), chunk["length"]))
        want = chunk.get("sha256")
        if want and hashlib.sha256(data).hexdigest() != want:
            raise ValueError("%s: sha256 mismatch" % chunk["file"])
        return data

    def read(self, off, n):
        out = b""
        while n > 0:
            c = self._chunk_for(off)
            data = self._load(c)
            rel = off - c["offset"]
            take = min(n, c["length"] - rel)
            out += data[rel:rel + take]
            off += take
            n -= take
        return out

    def read_all(self, off, n):
        return self.read(off, n)


# ---------------------------------------------------------------- ext4 (read-only)

EXT4_MAGIC = 0xEF53
EXT4_EXTENTS_FL = 0x80000
EXT4_EXTENT_MAGIC = 0xF30A
EXT4_INCOMPAT_64BIT = 0x80


class Ext4:
    def __init__(self, img, base):
        self.img = img
        self.base = base
        sb = img.read(base + 1024, 1024)
        if int.from_bytes(sb[56:58], "little") != EXT4_MAGIC:
            raise ValueError("no ext4 superblock at %d" % (base + 1024))
        self.inodes_count = int.from_bytes(sb[0:4], "little")
        self.first_data_block = int.from_bytes(sb[20:24], "little")
        log_bs = int.from_bytes(sb[24:28], "little")
        self.bs = 1024 << log_bs
        self.blocks_per_group = int.from_bytes(sb[32:36], "little")
        self.inodes_per_group = int.from_bytes(sb[40:44], "little")
        rev = int.from_bytes(sb[76:80], "little")
        self.inode_size = int.from_bytes(sb[88:90], "little") if rev else 128
        if self.inode_size == 0:
            self.inode_size = 128
        self.incompat = int.from_bytes(sb[96:100], "little")
        self.desc_size = 32
        if self.incompat & EXT4_INCOMPAT_64BIT:
            self.desc_size = int.from_bytes(sb[254:256], "little") or 64

    def _inode_table_block(self, group):
        gd_off = self.base + (self.first_data_block + 1) * self.bs + group * self.desc_size
        gd = self.img.read(gd_off, self.desc_size)
        lo = int.from_bytes(gd[8:12], "little")
        hi = 0
        if self.desc_size >= 64:
            hi = int.from_bytes(gd[40:44], "little")
        return lo | (hi << 32)

    def inode(self, n):
        group, idx = divmod(n - 1, self.inodes_per_group)
        table = self._inode_table_block(group)
        off = self.base + table * self.bs + idx * self.inode_size
        return self.img.read(off, self.inode_size)

    def _extents(self, node, out, depth):
        if depth > 6:
            raise ValueError("extent tree too deep")
        magic, entries, _max, level = (int.from_bytes(node[0:2], "little"),
                                      int.from_bytes(node[2:4], "little"),
                                      int.from_bytes(node[4:6], "little"),
                                      int.from_bytes(node[6:8], "little"))
        if magic != EXT4_EXTENT_MAGIC:
            raise ValueError("bad extent magic 0x%x" % magic)
        for i in range(entries):
            e = node[12 + i * 12: 12 + (i + 1) * 12]
            lblk = int.from_bytes(e[0:4], "little")
            if level == 0:
                length = int.from_bytes(e[4:6], "little") & 0x7FFF
                start = (int.from_bytes(e[6:8], "little") << 32) | int.from_bytes(e[8:12], "little")
                for k in range(length):
                    out.append((lblk + k, start + k))
            else:
                # index node: ei_block(4), ei_leaf_lo(4), ei_leaf_hi(2), unused(2)
                child_blk = int.from_bytes(e[4:8], "little") | (int.from_bytes(e[8:10], "little") << 32)
                child = self.img.read(self.base + child_blk * self.bs, self.bs)
                self._extents(child, out, depth + 1)

    def _blockmap(self, ino):
        """Old-style i_block[] mapping: 12 direct, then 1/2/3-level indirect."""
        bs = self.bs
        ptrs = [int.from_bytes(ino[40 + 4 * i: 44 + 4 * i], "little") for i in range(15)]
        out = []
        for i, p in enumerate(ptrs[:12]):
            out.append((i, p or None))

        def walk(blk, level, first_lblk, span):
            if not blk:
                return
            data = self.img.read(self.base + blk * bs, bs)
            per = bs // 4
            for i in range(per):
                v = int.from_bytes(data[i * 4:i * 4 + 4], "little")
                lblk = first_lblk + i * span
                if level == 1:
                    out.append((lblk, v or None))
                else:
                    walk(v, level - 1, lblk, span // per)

        per = bs // 4
        walk(ptrs[12], 1, 12, 1)
        walk(ptrs[13], 2, 12 + per, per)
        walk(ptrs[14], 3, 12 + per + per * per, per * per)
        return out

    def file_blocks(self, ino):
        if int.from_bytes(ino[32:36], "little") & EXT4_EXTENTS_FL:
            out = []
            self._extents(ino[40:100], out, 0)
            return out
        return self._blockmap(ino)

    def read_file(self, ino):
        size = int.from_bytes(ino[4:8], "little") | (int.from_bytes(ino[108:112], "little") << 32)
        data = bytearray(size)
        for lblk, pblk in self.file_blocks(ino):
            if pblk is None or lblk * self.bs >= size:
                continue
            n = min(self.bs, size - lblk * self.bs)
            data[lblk * self.bs: lblk * self.bs + n] = \
                self.img.read(self.base + pblk * self.bs, n)
        return bytes(data)

    def listdir(self, ino):
        data = self.read_file(ino)
        out = []
        pos = 0
        while pos < len(data):
            rec = data[pos:pos + 8]
            if len(rec) < 8:
                break
            inum = int.from_bytes(rec[0:4], "little")
            rec_len = int.from_bytes(rec[4:6], "little")
            name_len = rec[6]
            name = data[pos + 8: pos + 8 + name_len].decode("utf-8", "replace")
            if rec_len == 0:
                break
            if inum and name not in (".", ".."):
                out.append((name, inum, rec[7]))
            pos += rec_len
        return out

    def _read_inode_data(self, ino):
        """File bytes; for a fast symlink (size <= 60) the target is inline."""
        mode = int.from_bytes(ino[0:2], "little")
        size = int.from_bytes(ino[4:8], "little")
        if (mode & 0xF000) == 0xA000 and size <= 60 and not (
                int.from_bytes(ino[32:36], "little") & EXT4_EXTENTS_FL):
            return ino[40:40 + size]
        return self.read_file(ino)

    def lookup(self, path, depth=0):
        if depth > 16:
            raise ValueError("symlink loop at %s" % path)
        parts = [p for p in path.split("/") if p]
        ino = self.inode(2)  # root
        cur = []
        while parts:
            p = parts.pop(0)
            if p == ".":
                continue
            if p == "..":
                if cur:
                    cur.pop()
                    ino = self.lookup("/" + "/".join(cur), depth + 1) if cur else self.inode(2)
                continue
            found = None
            for name, num, _t in self.listdir(ino):
                if name == p:
                    found = num
                    break
            if found is None:
                raise FileNotFoundError("/".join(cur + [p]))
            ino = self.inode(found)
            if (int.from_bytes(ino[0:2], "little") & 0xF000) == 0xA000:
                target = self._read_inode_data(ino).decode("utf-8", "replace")
                base = target.split("/") if target.startswith("/") else cur + target.split("/")
                return self.lookup("/" + "/".join(base + parts), depth + 1)
            cur.append(p)
        return ino


def find_ext4s(img, size):
    """Return [(offset, name, nbytes)] for every ext4 filesystem in the image."""
    out = []
    head = img.read(0, 1024)
    if head[510:512] == b"\x55\xaa" and head[512:520] == b"EFI PART":
        hdr = img.read(512, 92)
        lba = int.from_bytes(hdr[72:80], "little")
        count = int.from_bytes(hdr[80:84], "little")
        ent = int.from_bytes(hdr[84:88], "little")
        table = img.read(lba * 512, count * ent)
        for i in range(count):
            e = table[i * ent:(i + 1) * ent]
            if e[0:16] == b"\x00" * 16:
                continue
            first = int.from_bytes(e[32:40], "little")
            last = int.from_bytes(e[40:48], "little")
            name = e[56:128].decode("utf-16-le").rstrip("\x00")
            off = first * 512
            if off < size and img.read(off + 1024 + 56, 2) == b"\x53\xef":
                out.append((off, name or "p%d" % i, (last - first + 1) * 512))
        if out:
            return out
    # not a disk image: ext4 at 0 or a superblock at 1024
    if img.read(1024 + 56, 2) == b"\x53\xef":
        return [(0, "ext4-at-0", size)]
    raise ValueError("no ext4 filesystem found (no GPT table, no superblock at +1024)")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--manifest", required=True)
    ap.add_argument("--repo", default="DevHamid/cheip-os")
    ap.add_argument("--release", default="ports")
    ap.add_argument("--cache", default=os.path.join(tempfile.gettempdir(), "cheip-img-chunks"))
    ap.add_argument("--partition-scan", metavar="PATH", help="file inside the image")
    ap.add_argument("--ls", metavar="DIR", help="list a directory inside the image")
    ap.add_argument("--out", help="where to write the extracted file")
    ap.add_argument("--no-fetch", action="store_true", help="use the local chunk cache only")
    ap.add_argument("--modinfo", action="store_true",
                    help="print vermagic/name from the extracted module (decompresses .ko.zst)")
    ap.add_argument("--partition", help="partition name or index (default: the largest ext4)")
    a = ap.parse_args()

    with open(a.manifest) as f:
        manifest = json.load(f)
    img = Chunks(manifest, a.cache, a.repo, a.release, fetch=not a.no_fetch)
    parts = find_ext4s(img, img.size)
    for i, (off, name, n) in enumerate(parts):
        print("partition %d: %-10s ext4 at %d (%d MiB)" % (i, name, off, n >> 20), file=sys.stderr)
    if a.partition:
        sel = [p for p in parts
               if str(parts.index(p)) == a.partition or p[1] == a.partition]
        if not sel:
            raise SystemExit("no such partition: %s" % a.partition)
        base, label, _n = sel[0]
    else:
        base, label, _n = max(parts, key=lambda p: p[2])
    fs = Ext4(img, base)
    print("using %s: ext4 at %d, %d KiB blocks, inode size %d"
          % (label, base, fs.bs // 1024, fs.inode_size), file=sys.stderr)

    if a.ls:
        ino = fs.lookup(a.ls)
        for name, num, typ in sorted(fs.listdir(ino)):
            print("%-45s ino=%-8d type=%d" % (name, num, typ))
    if a.partition_scan:
        ino = fs.lookup(a.partition_scan)
        data = fs._read_inode_data(ino)
        print("found %s: %d bytes" % (a.partition_scan, len(data)), file=sys.stderr)
        if a.out:
            with open(a.out, "wb") as f:
                f.write(data)
            print("wrote %s" % a.out, file=sys.stderr)
        else:
            sys.stdout.buffer.write(data)
        if a.modinfo:
            if data[:4] == b"\x28\xb5\x2f\xfd":
                from compression import zstd  # Python 3.14+
                data = zstd.decompress(data)
            import re
            for key in (b"vermagic", b"name", b"srcversion"):
                m = re.search(key + rb"=[^\x00]+", data)
                if m:
                    print(m.group(0).decode("ascii", "replace"))
    print("chunks fetched: %d (%d bytes gz), cache hits: %d"
          % (img.stats["chunks_fetched"], img.stats["gz_bytes"], img.stats["cache_hits"]),
          file=sys.stderr)


if __name__ == "__main__":
    sys.exit(main())
