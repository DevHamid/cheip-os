#!/usr/bin/python3
"""python3 system/test_cheip_modem_firmware.py: made-up firmware, a pretend TrustZone"""
import hashlib
import os
import struct
import tempfile
import unittest
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader

HERE = os.path.dirname(os.path.abspath(__file__))
loader = SourceFileLoader("cheip_modem_firmware", os.path.join(HERE, "cheip-modem-firmware"))
fw = module_from_spec(spec_from_loader(loader.name, loader))
loader.exec_module(fw)

MD = b'<?xml version="1.0"?>\n<SSD_METADATA>key</SSD_METADATA>'


def flip(data, k):
    return bytes(b ^ (0x5A + k) & 0xFF for b in data)


def elf(segs):
    """segs: (type flags, bytes)"""
    off = 52 + 32 * len(segs)
    ph, body = b"", b""
    for fl, b in segs:
        # as in the real files: the hash table is a load segment too, and an
        # empty segment may point past the end
        ph += struct.pack("<8I", 1, off + len(body) + (0 if b else 0x100000), 0, 0, len(b), len(b), fl << 24, 0)
        body += b
    return b"\x7fELF" + bytes(24) + struct.pack("<I", 52) + bytes(12) + struct.pack("<H", len(segs)) + bytes(6) + ph + body


PLAIN_MBA = struct.pack("<2I", 0x844BDCD1, 0x73D71034) + struct.pack("<8I", 0, 0, 0, 0x50, 0, 400, 0, 0) + bytes(40) + bytes(range(200)) * 2
PLAIN_MBA += bytes(-len(PLAIN_MBA) % 16)
SEGS = [os.urandom(0x40000 + 37), os.urandom(500), b"", os.urandom(64), b""]


def mba(encrypted):
    return elf([(0, MD + flip(PLAIN_MBA, 0) if encrypted else PLAIN_MBA)])


def modem(encrypted=(0, 3), broken=None):
    n = len(SEGS) + 1
    hs = bytes(40) + bytes(32) + b"".join(hashlib.sha256(s).digest() for s in SEGS)
    out = []
    for k, s in enumerate(SEGS):
        if k in encrypted:
            full = len(s) - len(s) % 16
            s = flip(s[:full], k) + s[full:]
        if k == broken:
            s = b"\0" + s[1:] if s[0] else b"\1" + s[1:]
        out.append((0, s))
    # hash table first (entry 0), then the load segments (entries 1..)
    assert len(hs) == 40 + 32 * n
    return elf([(2, hs + MD)] + out)


class FakeSsd:
    parses = 0
    refuse = False
    hang = False

    def __enter__(self):
        return self

    def __exit__(self, *a):
        pass

    def parse(self, md):
        FakeSsd.parses += 1
        if FakeSsd.hang:
            raise SystemExit("the phone is gone")
        if FakeSsd.parses > 1 or FakeSsd.refuse:
            raise fw.Bad("metadata refused (0, 4)")
        assert md.startswith(b"<?xml")
        return 1, md.index(fw.END) + len(fw.END)

    def fragment(self, ctx, data):
        assert len(data) % 16 == 0
        return flip(data, 0)

    def segment(self, ctx, k, data):
        assert len(data) % 16 == 0
        return flip(data, k)


class Test(unittest.TestCase):
    def setUp(self):
        self.t = tempfile.TemporaryDirectory()
        t = self.t.name
        fw.USED, fw.TRYING, fw.CHECKED = t + "/run/used", t + "/lib/trying", t + "/lib/checked"
        self.win, self.out = t + "/Windows", t + "/fw"
        os.makedirs(self.win + "/System32/DRIVERS")
        os.makedirs(self.out)
        FakeSsd.refuse = FakeSsd.hang = False
        self.restart()

    def tearDown(self):
        self.t.cleanup()

    def restart(self):
        FakeSsd.parses = 0
        if os.path.exists(fw.USED):
            os.remove(fw.USED)

    def windows(self, a, b):
        for name, d in (("QCDSP1V28926.mbn", a), ("qcdsp28926.mbn", b)):
            with open(f"{self.win}/System32/{name}", "wb") as f:
                f.write(d)

    def go(self, win=None):
        return fw.main(self.win if win is None else win, self.out, FakeSsd)

    def has(self, name):
        p = f"{self.out}/{name}"
        return fw.read(p) if os.path.exists(p) else None

    def test_lumia_830_both_encrypted_two_starts(self):
        self.windows(mba(True), modem())
        self.assertEqual(self.go(), 3)
        self.assertEqual(self.has("mba.b00"), PLAIN_MBA)
        self.assertIsNone(self.has("modem.mbn"))
        self.assertEqual(self.go(), 3)  # same start: the TrustZone is not asked again
        self.assertEqual(FakeSsd.parses, 1)
        self.restart()
        self.assertEqual(self.go(), 0)
        self.assertEqual(self.has("modem.mbn"), modem(()))
        self.assertEqual(self.go(""), 0)  # from now on without Windows

    def test_lumia_735_plain_mba_one_start(self):
        self.windows(mba(False), modem())
        self.assertEqual(self.go(), 0)
        self.assertEqual(self.has("mba.b00"), PLAIN_MBA)
        self.assertEqual(self.has("modem.mbn"), modem(()))

    def test_nothing_encrypted_never_asks(self):
        self.windows(mba(False), modem(()))
        self.assertEqual(self.go(), 0)
        self.assertEqual(FakeSsd.parses, 0)

    def test_old_encrypted_copies_are_replaced(self):
        self.windows(mba(False), modem())
        fw.write(self.out + "/mba.b00", MD + flip(PLAIN_MBA, 0))
        fw.write(self.out + "/modem.mbn", modem())
        with self.assertRaises(fw.Bad):
            self.go("")
        self.assertEqual(self.go(), 0)
        self.assertEqual(self.has("modem.mbn"), modem(()))

    def test_made_by_hand_is_kept(self):
        fw.write(self.out + "/mba.b00", PLAIN_MBA)
        fw.write(self.out + "/modem.mbn", modem(()))
        self.assertEqual(self.go(""), 0)
        self.assertEqual(FakeSsd.parses, 0)

    def test_damaged_after_the_check_is_seen(self):
        self.windows(mba(False), modem(()))
        self.assertEqual(self.go(), 0)
        fw.write(self.out + "/modem.mbn", modem((), broken=0)[:-3])
        self.assertEqual(self.go(), 0)
        self.assertEqual(self.has("modem.mbn"), modem(()))

    def test_a_wrong_segment_is_never_put_in_place(self):
        self.windows(mba(False), modem(broken=1))
        with self.assertRaises(fw.Bad):
            self.go()
        self.assertIsNone(self.has("modem.mbn"))
        self.assertFalse(os.path.exists(fw.TRYING))

    def test_refused(self):
        FakeSsd.refuse = True
        self.windows(mba(True), modem())
        with self.assertRaises(fw.Bad):
            self.go()
        self.assertIsNone(self.has("mba.b00"))

    def test_garbage_mba_is_refused(self):
        self.windows(elf([(0, MD + os.urandom(512))]), modem())
        with self.assertRaises(fw.Bad):
            self.go()
        self.assertIsNone(self.has("mba.b00"))

    def test_a_phone_that_hung_does_not_try_again(self):
        self.windows(mba(True), modem())
        real, os.remove = os.remove, lambda p: None if p == fw.TRYING else real(p)
        FakeSsd.hang = True
        try:
            with self.assertRaises(SystemExit):
                self.go()
        finally:
            os.remove = real
        self.restart()
        FakeSsd.hang = False
        with self.assertRaisesRegex(fw.Bad, "did not come back"):
            self.go()
        self.assertEqual(FakeSsd.parses, 0)

    def test_no_files(self):
        with self.assertRaisesRegex(fw.Bad, "not found"):
            self.go()

    def test_cut_short(self):
        self.windows(mba(True)[:100], modem()[:3000])
        with self.assertRaises(fw.Bad):
            self.go()


if __name__ == "__main__":
    unittest.main()
