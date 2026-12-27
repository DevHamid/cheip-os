#!/usr/bin/env python3
"""Convert a /dev/fb0 dump into a PNG, recording the exact geometry used.

The fbdev node on wayne is an emulation of the DRM scanout, not the UI:
1080x2160 visible inside a 1080x4320 virtual buffer, stride 4352, 32 bpp
XRGB8888 (little-endian bytes B,G,R,X). This tool exists so the framebuffer
dump the card asks for can be turned into an image with its geometry written
down, and so the dump can be compared against the real scanout (kmsgrab).

usage:
  fb0_to_png.py RAW OUT.png WIDTH HEIGHT STRIDE BPP [YOFFSET]

prints one line of metadata on stdout:
  fb0: 1080x2160 stride=4352 bpp=32 yoffset=0 bytes=9400320 mean=3.7 nonzero_rows=211

Exit codes: 0 ok, 2 bad arguments/geometry, 3 raw file shorter than the frame.
No third-party modules: zlib + struct only, so it runs on the phone.
"""
import struct
import sys
import zlib


def png_chunk(tag: bytes, data: bytes) -> bytes:
    return (struct.pack(">I", len(data)) + tag + data
            + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF))


def write_png(path: str, width: int, height: int, rgb: bytearray) -> None:
    stride = width * 3
    raw = bytearray()
    for y in range(height):
        raw.append(0)  # filter: none
        raw += rgb[y * stride:(y + 1) * stride]
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(png_chunk(b"IHDR", ihdr))
        f.write(png_chunk(b"IDAT", zlib.compress(bytes(raw), 6)))
        f.write(png_chunk(b"IEND", b""))


def main() -> int:
    if len(sys.argv) not in (7, 8):
        sys.stderr.write(__doc__)
        return 2
    raw_path, out_path = sys.argv[1], sys.argv[2]
    width, height, stride, bpp = (int(v) for v in sys.argv[3:7])
    yoffset = int(sys.argv[7]) if len(sys.argv) == 8 else 0
    if bpp != 32:
        sys.stderr.write("fb0_to_png: only 32 bpp XRGB8888 is known on this panel, got %d\n" % bpp)
        return 2
    if width <= 0 or height <= 0 or stride < width * 4:
        sys.stderr.write("fb0_to_png: bad geometry %dx%d stride %d\n" % (width, height, stride))
        return 2
    with open(raw_path, "rb") as f:
        data = f.read()
    need = (yoffset + height) * stride
    if len(data) < need:
        sys.stderr.write("fb0_to_png: raw is %d bytes, need %d (yoffset %d + %d rows * %d)\n"
                         % (len(data), need, yoffset, height, stride))
        return 3
    rgb = bytearray(width * height * 3)
    nonzero_rows = 0
    for y in range(height):
        base = (yoffset + y) * stride
        row = data[base:base + width * 4]
        lit = False
        o = y * width * 3
        for x in range(width):
            b, g, r = row[x * 4], row[x * 4 + 1], row[x * 4 + 2]
            rgb[o] = r
            rgb[o + 1] = g
            rgb[o + 2] = b
            o += 3
            if b or g or r:
                lit = True
        if lit:
            nonzero_rows += 1
    write_png(out_path, width, height, rgb)
    sample = rgb[0::997]
    mean = sum(sample) / len(sample) if sample else 0.0
    print("fb0: %dx%d stride=%d bpp=%d yoffset=%d bytes=%d mean=%.1f nonzero_rows=%d"
          % (width, height, stride, bpp, yoffset, need, mean, nonzero_rows))
    return 0


if __name__ == "__main__":
    sys.exit(main())
