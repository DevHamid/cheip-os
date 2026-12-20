#!/usr/bin/env python3
"""Read a raw ext4 Android image with no root and no e2fsprogs.

Cheip OS ships Waydroid images as a zip holding one raw ext4 ``system.img`` /
``vendor.img``.  On a build box we usually have neither root nor debugfs nor
lpunpack, so this script parses ext4 (64bit, extents, htree dirs) directly and
can list a directory or dump a file out of the image.

usage:
  img-inspect.py IMAGE ls PATH
  img-inspect.py IMAGE cat PATH
  img-inspect.py IMAGE stat PATH
  img-inspect.py IMAGE grep PATH REGEX      # cat + filter lines
"""
import re
import struct
import sys

EXT4_MAGIC = 0xEF53
S_IFMT = 0o170000
S_IFDIR = 0o040000
S_IFLNK = 0o120000
EXTENTS_FL = 0x80000


class Ext4:
    def __init__(self, path):
        if hasattr(path, "read"):
            self.f = path
            self.path = getattr(path, "name", "<memory>")
        else:
            self.f = open(path, "rb")
            self.path = path
        sb = self._read(1024, 1024)
        if struct.unpack_from("<H", sb, 0x38)[0] != EXT4_MAGIC:
            raise SystemExit("%s: not an ext4 image (bad magic)" % path)
        self.inodes_count = struct.unpack_from("<I", sb, 0x00)[0]
        self.first_data_block = struct.unpack_from("<I", sb, 0x14)[0]
        self.log_block_size = struct.unpack_from("<I", sb, 0x18)[0]
        self.blocks_per_group = struct.unpack_from("<I", sb, 0x20)[0]
        self.inodes_per_group = struct.unpack_from("<I", sb, 0x28)[0]
        self.inode_size = struct.unpack_from("<H", sb, 0x58)[0]
        self.feature_incompat = struct.unpack_from("<I", sb, 0x60)[0]
        self.desc_size = struct.unpack_from("<H", sb, 0xFE)[0] or 32
        if self.inode_size < 128:
            self.inode_size = 128
        self.block_size = 1024 << self.log_block_size
        self.label = sb[0x78:0x88].split(b"\x00")[0].decode("utf-8", "replace")
        self.ngroups = (self.inodes_count + self.inodes_per_group - 1) // self.inodes_per_group
        gd_off = (self.first_data_block + 1) * self.block_size
        self.gd = self._read(gd_off, self.desc_size * self.ngroups)
        self._dir_cache = {}

    def _read(self, off, n):
        self.f.seek(off)
        d = self.f.read(n)
        if len(d) < n:
            d += b"\x00" * (n - len(d))
        return d

    def block(self, n, count=1):
        return self._read(n * self.block_size, count * self.block_size)

    def inode(self, ino):
        g, i = divmod(ino - 1, self.inodes_per_group)
        itable = struct.unpack_from("<I", self.gd, g * self.desc_size + 0x08)[0]
        off = itable * self.block_size + i * self.inode_size
        raw = self._read(off, self.inode_size)
        mode = struct.unpack_from("<H", raw, 0x00)[0]
        size = struct.unpack_from("<I", raw, 0x04)[0]
        size |= struct.unpack_from("<I", raw, 0x6C)[0] << 32  # i_size_high
        flags = struct.unpack_from("<I", raw, 0x20)[0]
        blocks = struct.unpack_from("<I", raw, 0x1C)[0]
        blocks |= struct.unpack_from("<H", raw, 0x74)[0] << 32
        return {
            "ino": ino, "mode": mode, "size": size, "flags": flags,
            "is_dir": (mode & S_IFMT) == S_IFDIR,
            "is_link": (mode & S_IFMT) == S_IFLNK,
            "blocks": blocks, "i_block": raw[0x28:0x28 + 60],
        }

    def extents(self, i_block):
        """Yield (logical_block, physical_block, length) from an extent tree."""
        magic, entries, _max, depth = struct.unpack_from("<HHHH", i_block, 0)
        if magic != 0xF30A:
            # fall back to direct blocks (small files, old images)
            for i in range(12):
                b = struct.unpack_from("<I", i_block, i * 4)[0]
                if b:
                    yield i, b, 1
            return
        for e in range(entries):
            off = 12 + e * 12
            if depth == 0:
                lb, ln, hi, lo = struct.unpack_from("<IHHI", i_block, off)
                length = ln & 0x7FFF          # high bit = uninitialized extent
                if length:
                    yield lb, (hi << 32) | lo, length
            else:
                # index node: recurse into the child block
                _lb, lo, hi = struct.unpack_from("<IIH", i_block, off)
                child = self.block((hi << 32) | lo)
                yield from self.extents(child)

    def read_data(self, ino, limit=None):
        n = ino["size"] if limit is None else min(ino["size"], limit)
        out = bytearray()
        for lb, pb, ln in self.extents(ino["i_block"]):
            if lb * self.block_size >= n:
                break
            chunk = self.block(pb, ln)
            skip = lb * self.block_size - len(out)
            if skip > 0:
                out += b"\x00" * skip
            out += chunk
            if len(out) >= n:
                break
        if ino["is_link"] and ino["size"] < 60:
            return ino["i_block"][:ino["size"]]
        return bytes(out[:n])

    def dirents(self, ino):
        if ino["ino"] in self._dir_cache:
            return self._dir_cache[ino["ino"]]
        names = {}
        bs = self.block_size
        for lb, pb, ln in self.extents(ino["i_block"]):
            for b in range(ln):
                blk = self.block(pb + b)
                p = 0
                while p + 8 <= bs:
                    ent_ino, rec_len, name_len, ftype = struct.unpack_from("<IHBB", blk, p)
                    if rec_len < 8 or p + rec_len > bs:
                        break
                    if ent_ino and name_len and name_len <= rec_len - 8:
                        nm = blk[p + 8:p + 8 + name_len].decode("utf-8", "replace")
                        if nm not in (".", ".."):
                            names[nm] = (ent_ino, ftype)
                    p += rec_len
                if p < bs:
                    break
        self._dir_cache[ino["ino"]] = names
        return names

    def resolve(self, path, follow_last=True):
        parts = [p for p in path.split("/") if p]
        ino = self.inode(2)
        depth = 0
        for idx, part in enumerate(parts):
            last = idx == len(parts) - 1
            names = self.dirents(ino)
            if part not in names:
                return None
            ino = self.inode(names[part][0])
            if ino["is_link"] and (depth < 8) and (not last or follow_last):
                target = self.read_data(ino).decode("utf-8", "replace")
                depth += 1
                base = "/" + "/".join(parts[:idx])
                if target.startswith("/"):
                    ino = self.resolve(target, follow_last)
                else:
                    ino = self.resolve((base + "/" + target).replace("//", "/"), follow_last)
                if ino is None:
                    return None
        return ino


def walk(img, root="/", rx=None, max_depth=6):
    """Yield (path, ino) for every entry under root, pruning with rx on names."""
    stack = [(root.rstrip("/") or "/", img.resolve(root), 0)]
    pat = re.compile(rx) if rx else None
    while stack:
        path, ino, depth = stack.pop()
        if ino is None:
            continue
        names = img.dirents(ino)
        for nm, (i, t) in sorted(names.items()):
            p = (path.rstrip("/") + "/" + nm)
            if pat and not pat.search(p):
                if t == 2 and depth < max_depth:      # keep descending through dirs
                    stack.append((p, img.inode(i), depth + 1))
                continue
            print(p)
            if t == 2 and depth < max_depth:
                stack.append((p, img.inode(i), depth + 1))


def main():
    if len(sys.argv) < 3:
        raise SystemExit(__doc__)
    cmd, path = sys.argv[1], sys.argv[2]
    img = Ext4(cmd)
    if path == "label":
        print("block_size=%d inodes=%d label=%r" % (img.block_size, img.inodes_count, img.label))
        return
    if path == "walk":
        rx = sys.argv[3] if len(sys.argv) > 3 else None
        root = sys.argv[4] if len(sys.argv) > 4 else "/"
        walk(img, root, rx)
        return
    ino = img.resolve(path)
    if ino is None:
        raise SystemExit("no such path: %s" % path)
    if ino["is_dir"]:
        for nm, (i, t) in sorted(img.dirents(ino).items()):
            print(nm)
    elif len(sys.argv) > 3 and sys.argv[3] == "grep":
        text = img.read_data(ino).decode("utf-8", "replace")
        rx = re.compile(sys.argv[4])
        for line in text.splitlines():
            if rx.search(line):
                print(line)
    elif len(sys.argv) > 3 and sys.argv[3] == "stat":
        print({k: v for k, v in ino.items() if k != "i_block"})
    else:
        sys.stdout.write(img.read_data(ino).decode("utf-8", "replace"))


if __name__ == "__main__":
    main()
