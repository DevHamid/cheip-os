#!/usr/bin/env python3
"""Read-only scanner for firmware files inside a MIUI vendor.img (sparse or raw ext4).

Never modifies vendor.img and never copies blobs to disk.
Usage:
    python3 scan-vendor-firmware.py <vendor.img> [name ...]
"""
import os
import struct
import sys

TARGET_FILES = [
    "WMT_SOC.cfg",
    "soc1_0_patch_mcu_2a_1_hdr.bin",
    "soc1_0_ram_mcu_2a_1_hdr.bin",
    "soc1_0_ram_wifi_2a_1_hdr.bin",
    "soc1_0_ram_bt_2a_1_hdr.bin",
    "WIFI_RAM_CODE_soc1_0_2a_1.bin",
    "wifi.cfg",
    "fm_cust.cfg",
    "mt6631_fm_v1_patch.bin",
    "mt6631_fm_v1_coeff.bin",
    "tfa98xx.cnt",
    # Also check fingerprint TA referenced by begonia-import.sh
    "7778c03fc30c4dd0a319ea29643d4d4b.ta",
]


class SparseReader:
    """Read-only virtual byte reader over an Android sparse image or raw file."""

    def __init__(self, path):
        self.f = open(path, "rb")
        magic = self.f.read(4)
        self.f.seek(0)
        self.is_sparse = magic == b"\x3a\xff\x26\xed"
        self.chunks = []  # (v_start, v_end, ctype, file_off, fill_bytes)
        if self.is_sparse:
            hdr = self.f.read(28)
            _, _, _, fhdr_sz, chdr_sz, blk_sz, total_blks, total_chunks, _ = struct.unpack(
                "<IHHHHIIII", hdr
            )
            self.blk_sz = blk_sz
            self.size = total_blks * blk_sz
            pos = fhdr_sz
            vpos = 0
            for _ in range(total_chunks):
                self.f.seek(pos)
                chdr = self.f.read(12)
                ctype, _, cblks, csz = struct.unpack("<HHII", chdr)
                vlen = cblks * blk_sz
                data_off = pos + chdr_sz
                fill = b""
                if ctype == 0xCAC2:  # FILL
                    self.f.seek(data_off)
                    fill = self.f.read(4)
                self.chunks.append((vpos, vpos + vlen, ctype, data_off, fill))
                vpos += vlen
                pos += csz
        else:
            self.f.seek(0, 2)
            self.size = self.f.tell()

    def read(self, offset, length):
        if not self.is_sparse:
            self.f.seek(offset)
            return self.f.read(length)
        out = bytearray()
        cur = offset
        end = offset + length
        for v_start, v_end, ctype, data_off, fill in self.chunks:
            if v_end <= cur:
                continue
            if v_start >= end:
                break
            lo = max(cur, v_start)
            hi = min(end, v_end)
            n = hi - lo
            if ctype == 0xCAC1:  # RAW
                self.f.seek(data_off + (lo - v_start))
                out.extend(self.f.read(n))
            elif ctype == 0xCAC2:  # FILL
                tile = (fill * ((n // 4) + 2))
                s = (lo - v_start) % 4
                out.extend(tile[s : s + n])
            else:  # DONT_CARE (0xCAC3) or CRC32
                out.extend(b"\x00" * n)
            cur = hi
        return bytes(out)

    def close(self):
        self.f.close()


class Ext4Reader:
    """Minimal read-only ext4 directory/file walker."""

    def __init__(self, sr):
        self.sr = sr
        sb = sr.read(1024, 1024)
        magic = struct.unpack_from("<H", sb, 0x38)[0]
        if magic != 0xEF53:
            raise ValueError(f"Not an ext4 filesystem (magic={magic:#x})")
        self.inodes_count = struct.unpack_from("<I", sb, 0x00)[0]
        log_blk = struct.unpack_from("<I", sb, 0x18)[0]
        self.blk_sz = 1024 << log_blk
        self.blocks_per_group = struct.unpack_from("<I", sb, 0x20)[0]
        self.inodes_per_group = struct.unpack_from("<I", sb, 0x28)[0]
        self.inode_size = struct.unpack_from("<H", sb, 0x58)[0]
        incompat = struct.unpack_from("<I", sb, 0x60)[0]
        self.is_64bit = bool(incompat & 0x80)
        self.desc_size = struct.unpack_from("<H", sb, 0xFE)[0] if self.is_64bit else 32
        if self.desc_size < 32:
            self.desc_size = 32
        self.gdt_off = 2048 if self.blk_sz == 1024 else self.blk_sz

    def read_inode(self, ino):
        grp = (ino - 1) // self.inodes_per_group
        idx = (ino - 1) % self.inodes_per_group
        gd = self.sr.read(self.gdt_off + grp * self.desc_size, self.desc_size)
        itable_lo = struct.unpack_from("<I", gd, 0x08)[0]
        itable_hi = struct.unpack_from("<I", gd, 0x28)[0] if self.desc_size >= 44 else 0
        itable = (itable_hi << 32) | itable_lo
        off = itable * self.blk_sz + idx * self.inode_size
        return self.sr.read(off, self.inode_size)

    def _extent_blocks(self, buf):
        eh_magic, eh_entries, _, eh_depth = struct.unpack_from("<HHHH", buf, 0)
        if eh_magic != 0xF30A:
            return []
        out = []
        if eh_depth == 0:
            for i in range(eh_entries):
                ee_block, ee_len, ee_start_hi, ee_start_lo = struct.unpack_from(
                    "<IHHI", buf, 12 + i * 12
                )
                ee_len &= 0x7FFF  # ignore uninit bit
                start = (ee_start_hi << 32) | ee_start_lo
                out.append((ee_block, ee_len, start))
        else:
            for i in range(eh_entries):
                _, ei_leaf_lo, ei_leaf_hi = struct.unpack_from("<IIH", buf, 12 + i * 12)
                leaf = (ei_leaf_hi << 32) | ei_leaf_lo
                child = self.sr.read(leaf * self.blk_sz, self.blk_sz)
                out.extend(self._extent_blocks(child))
        return out

    def read_dir(self, ino):
        inode = self.read_inode(ino)
        mode = struct.unpack_from("<H", inode, 0x00)[0]
        if (mode & 0xF000) != 0x4000:
            return []
        size_lo = struct.unpack_from("<I", inode, 0x04)[0]
        flags = struct.unpack_from("<I", inode, 0x20)[0]
        i_block = inode[0x28 : 0x28 + 60]
        data = bytearray()
        if flags & 0x80000:  # EXT4_EXTENTS_FL
            for _, cnt, start in sorted(self._extent_blocks(i_block)):
                data.extend(self.sr.read(start * self.blk_sz, cnt * self.blk_sz))
        else:
            for i in range(12):
                blk = struct.unpack_from("<I", i_block, i * 4)[0]
                if blk == 0:
                    break
                data.extend(self.sr.read(blk * self.blk_sz, self.blk_sz))
        data = bytes(data[:size_lo])
        entries = []
        pos = 0
        while pos + 8 <= len(data):
            d_ino, rec_len, name_len, ftype = struct.unpack_from("<IHBB", data, pos)
            if rec_len == 0:
                break
            if d_ino != 0 and name_len > 0:
                name = data[pos + 8 : pos + 8 + name_len].decode("utf-8", errors="replace")
                if name not in (".", ".."):
                    entries.append((name, d_ino, ftype))
            pos += rec_len
        return entries

    def inode_size_bytes(self, ino):
        inode = self.read_inode(ino)
        size_lo = struct.unpack_from("<I", inode, 0x04)[0]
        size_hi = struct.unpack_from("<I", inode, 0x6C)[0]
        mode = struct.unpack_from("<H", inode, 0x00)[0]
        if (mode & 0xF000) == 0x8000:
            return (size_hi << 32) | size_lo
        return size_lo

    def walk(self, start_ino=2, prefix=""):
        for name, ino, ftype in self.read_dir(start_ino):
            full = f"{prefix}/{name}"
            if ftype == 2:
                yield from self.walk(ino, full)
            else:
                yield (full, ino, ftype)


def main():
    if len(sys.argv) < 2:
        print("usage: scan-vendor-firmware.py <vendor.img> [filename ...]", file=sys.stderr)
        sys.exit(2)
    img = sys.argv[1]
    targets = set(sys.argv[2:] or TARGET_FILES)
    sr = SparseReader(img)
    try:
        fs = Ext4Reader(sr)
        found = {}
        for path, ino, ftype in fs.walk():
            base = os.path.basename(path)
            if base in targets:
                found.setdefault(base, []).append((path, fs.inode_size_bytes(ino)))
        print(f"Scanned {img} (sparse={sr.is_sparse}, block_size={fs.blk_sz})")
        missing = []
        for t in sorted(targets):
            if t in found:
                for p, sz in found[t]:
                    print(f"FOUND  {t}  ->  {p}  ({sz} bytes)")
            else:
                print(f"MISSING  {t}")
                missing.append(t)
        print(f"Summary: found={len(targets) - len(missing)}, missing={len(missing)}")
    finally:
        sr.close()


if __name__ == "__main__":
    main()
