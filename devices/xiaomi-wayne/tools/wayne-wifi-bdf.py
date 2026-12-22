#!/usr/bin/env python3
"""wayne-wifi-bdf.py - read, verify and rewrite the WCN3990 board-2.bin container.

Two jobs, both offline (stdlib only):

  decode <board-2.bin>              list every image: name, length, regdomain @0x14,
                                    XOR over all LE u16 (must be 0xFFFF)
  patch  <in> <out> <name> <regd>   rewrite one image's regdomain and recompute the
                                    u16 checksum at 0x0A so the XOR invariant holds

Container format (drivers/net/wireless/ath/ath10k/core.c: ath10k_core_search_bd +
ath10k_core_parse_bd_ie_board, linux-sdm660 7.2.15):

  "QCA-ATH10K-BOARD\\0" padded to 4 bytes (20)
  then ath10k_fw_ie { le32 id; le32 len; u8 data[len] padded to 4 }
    id 0 = ATH10K_BD_IE_BOARD, whose data is ITSELF a list of ath10k_fw_ie:
      id 0 = BOARD_NAME, data = name string (e.g. "bus=snoc,qmi-board-id=ff")
      id 2 = BOARD_DATA, data = the image (19152 bytes for WCN3990 hw1.0)

The image's first 0x20 bytes are the bdwlan header; the firmware parses
regdomain (u16 LE) at 0x14 and validates an XOR over every LE u16 word that must
equal 0xFFFF - the u16 at 0x0A is the field that makes it so.  ath10k itself does
not read 0x14: the WLAN DSP reports the regdomain back in the WMI ready event
(ar->hw_eeprom_rd, wmi.c:5570), which is why the board file's value is what
`iw reg get` shows on phy#0.
"""

import hashlib
import struct
import sys

MAGIC = b"QCA-ATH10K-BOARD\x00"
# core.h enum ath10k_bd_ie_type: BOARD/BOARD_NAME share 0, BOARD_DATA is 1.
BD_IE_BOARD, BD_IE_BOARD_NAME, BD_IE_BOARD_DATA = 0, 0, 1
BD_IE_BOARD_EXT = 2
REGDMN_OFF = 0x14
CHK_OFF = 0x0A
IMG_LEN = 19152
XOR_TARGET = 0xFFFF


def parse(buf):
    """Yield (top_offset, name, image_offset, image_bytes) for every image."""
    if not buf.startswith(MAGIC[:len(MAGIC)]):
        raise SystemExit("not a board-2.bin container (bad magic)")
    off = (len(MAGIC) + 3) & ~3
    out = []
    while off + 8 <= len(buf):
        ie_id, ie_len = struct.unpack_from("<II", buf, off)
        data = off + 8
        if ie_id in (BD_IE_BOARD, BD_IE_BOARD_EXT):
            sub = data
            end = data + ie_len
            name = None
            while sub + 8 <= end:
                sid, slen = struct.unpack_from("<II", buf, sub)
                sdata = sub + 8
                if sid == BD_IE_BOARD_NAME:
                    name = buf[sdata:sdata + slen].split(b"\x00")[0].decode()
                elif sid == BD_IE_BOARD_DATA:
                    out.append((sub, name, sdata, buf[sdata:sdata + slen]))
                sub = sdata + ((slen + 3) & ~3)
        off = data + ((ie_len + 3) & ~3)
    return out


def xor16(img):
    if len(img) % 2:
        raise SystemExit("image length is not even")
    x = 0
    for (w,) in struct.iter_unpack("<H", img):
        x ^= w
    return x


def cmd_decode(path):
    buf = open(path, "rb").read()
    imgs = parse(buf)
    print(f"{path}: {len(buf)} bytes, {len(imgs)} images")
    bad = 0
    for _, name, ioff, img in imgs:
        regd = struct.unpack_from("<H", img, REGDMN_OFF)[0]
        chk = struct.unpack_from("<H", img, CHK_OFF)[0]
        x = xor16(img)
        flag = "ok" if x == XOR_TARGET else f"XOR {x:#06x} != 0xffff"
        bad += x != XOR_TARGET
        print(f"  {name:<34} len={len(img):<6} off={ioff:#08x} "
              f"regd@{REGDMN_OFF:#04x}={regd:#06x} chk@{CHK_OFF:#04x}={chk:#06x} {flag}")
    print(f"xor invariant: {len(imgs) - bad}/{len(imgs)} images pass")
    return 0 if bad == 0 else 1


def cmd_patch(src, dst, name, regd):
    buf = bytearray(open(src, "rb").read())
    hits = [t for t in parse(bytes(buf)) if t[1] == name]
    if len(hits) != 1:
        raise SystemExit(f"image {name!r}: {len(hits)} matches, want exactly 1")
    _, _, ioff, img = hits[0]
    old_regd = struct.unpack_from("<H", buf, ioff + REGDMN_OFF)[0]
    old_chk = struct.unpack_from("<H", buf, ioff + CHK_OFF)[0]
    if len(img) != IMG_LEN:
        raise SystemExit(f"image {name!r} is {len(img)} bytes, expected {IMG_LEN}")
    if xor16(img) != XOR_TARGET:
        raise SystemExit(f"source image {name!r} already fails the XOR invariant")
    new_regd = regd & 0xFFFF
    struct.pack_into("<H", buf, ioff + REGDMN_OFF, new_regd)
    # XOR is linear: only the changed word moves the checksum.
    struct.pack_into("<H", buf, ioff + CHK_OFF, old_chk ^ old_regd ^ new_regd)
    new_img = bytes(buf[ioff:ioff + IMG_LEN])
    x = xor16(new_img)
    if x != XOR_TARGET:
        raise SystemExit(f"patched image XOR is {x:#06x}, not 0xffff - refusing to write")
    open(dst, "wb").write(bytes(buf))
    print(f"patched {name}: regd {old_regd:#06x} -> {new_regd:#06x}, "
          f"chk {old_chk:#06x} -> {struct.unpack_from('<H', buf, ioff + CHK_OFF)[0]:#06x}")
    print(f"xor invariant: 0xffff ok, {len(buf)} bytes")
    print(f"sha256 {hashlib.sha256(bytes(buf)).hexdigest()}")
    return 0


def main(argv):
    if len(argv) == 3 and argv[1] == "decode":
        return cmd_decode(argv[2])
    if len(argv) == 6 and argv[1] == "patch":
        return cmd_patch(argv[2], argv[3], argv[4], int(argv[5], 0))
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
