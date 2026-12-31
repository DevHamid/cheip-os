#!/usr/bin/python3
"""python3 system/test_cheip_sim_start.py: a pretend modem and made-up cards"""
import os
import tempfile
import unittest
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader

HERE = os.path.dirname(os.path.abspath(__file__))
loader = SourceFileLoader("cheip_sim_start", os.path.join(HERE, "cheip-sim-start"))
sim = module_from_spec(spec_from_loader(loader.name, loader))
loader.exec_module(sim)

XML = """<serviceproviders><country code="xx">
<provider><name>CDMA</name><cdma/></provider>
<provider><name>A</name><gsm><network-id mcc="001" mnc="01"/>
<apn value="mms.a"><usage type="mms"/></apn><apn value="net.a"><usage type="internet"/></apn></gsm></provider>
<provider><name>B</name><gsm><network-id mcc="001" mnc="012"/><apn value="net.b"/></gsm></provider>
</country></serviceproviders>"""


def imsi(digits):
    d = "9" + digits + ("" if len(digits) % 2 else "f")
    b = bytes(int(d[i + 1], 16) << 4 | int(d[i], 16) for i in range(0, len(d), 2))
    return bytes([len(b)]) + b + b"\xff" * (8 - len(b))


class Fake:
    def __init__(self, state="detected", files=None, refuse=()):
        self.state, self.mine, self.did, self.refuse = state, False, [], refuse
        self.files = files or {"0x6F07": imsi("001010000000001"), "0x6FAD": bytes([0, 0, 0, 2])}

    def _do(self, what):
        self.did.append(what)
        if what in self.refuse:
            raise RuntimeError("001010000000001 refused")

    def usim(self):
        return None if self.state is None else (self.state, 1, b"\xa0", self.mine)

    def open_session(self, slot, aid):
        self._do("open")
        self.state, self.mine = "confirm", True

    def confirm(self):
        self._do("confirm")
        self.state = "ready"

    def data_centric(self):
        self._do("data")

    def radio(self, on):
        self._do("on" if on else "off")
        return True

    def profile(self, apn):
        self._do(apn)
        return True

    def card_file(self, name):
        return self.files[name]


class Test(unittest.TestCase):
    def setUp(self):
        self.t = tempfile.TemporaryDirectory()
        self.xml = self.t.name + "/p.xml"
        with open(self.xml, "w") as f:
            f.write(XML)
        self.said = []
        sim.log = lambda *a: self.said.append(" ".join(map(str, a)))

    def tearDown(self):
        self.t.cleanup()

    def go(self, m, radio=True, saved=""):
        return sim.run(m, radio, lambda s: None, lambda: saved, lambda c: sim.provider_apn(c, self.xml))

    def test_the_whole_way(self):
        m = Fake()
        self.assertEqual(self.go(m), 0)
        # everything is set before the radio goes on
        self.assertEqual(m.did, ["off", "open", "confirm", "net.a", "data", "on"])

    def test_saved_connection_wins(self):
        m = Fake()
        self.go(m, saved="my.apn")
        self.assertIn("my.apn", m.did)

    def test_bad_saved_apn_is_not_used(self):
        m = Fake()
        self.go(m, saved="a,password=x")
        self.assertIn("net.a", m.did)

    def test_radio_stays_off_when_asked(self):
        m = Fake()
        self.assertEqual(self.go(m, radio=False), 0)
        self.assertNotIn("on", m.did)

    def test_no_card(self):
        m = Fake(None)
        self.assertEqual(self.go(m), 2)
        self.assertEqual(m.did, ["off"])

    def test_pin_is_left_to_the_owner(self):
        m = Fake("pin")
        self.assertEqual(self.go(m), 3)
        self.assertEqual(m.did, ["off", "data", "on"])

    def test_a_refusal_ends_and_tells_no_number(self):
        m = Fake(refuse=("confirm",))
        with self.assertRaises(RuntimeError):
            self.go(m)
        self.assertEqual(m.did[-1], "on")
        m = Fake(refuse=("data",))
        self.assertEqual(self.go(m), 0)
        self.assertNotIn("00101", " ".join(self.said))

    def test_a_stuck_card_is_not_asked_forever(self):
        m = Fake()
        m.confirm = lambda: m.did.append("confirm")
        self.assertEqual(self.go(m), 1)
        self.assertEqual(m.did.count("confirm"), 3)

    def test_operator(self):
        ad2, ad3 = bytes([0, 0, 0, 2]), bytes([0, 0, 0, 3])
        self.assertEqual(sim.operator(imsi("262021234567890"), ad2), ("262", "02"))
        self.assertEqual(sim.operator(imsi("310410123456789"), ad3), ("310", "410"))
        self.assertEqual(sim.operator(imsi("262021234567890"), b""), ("262", "02"))
        self.assertIsNone(sim.operator(b"", ad2))
        self.assertIsNone(sim.operator(b"\xff" * 9, ad2))

    def test_providers(self):
        self.assertEqual(sim.provider_apn(("001", "01"), self.xml), "net.a")
        self.assertEqual(sim.provider_apn(("001", "012"), self.xml), "net.b")
        self.assertEqual(sim.provider_apn(("999", "99"), self.xml), "")
        self.assertEqual(sim.provider_apn(("001", "01"), "/none"), "")

    def test_saved(self):
        for n, t in (("a", "id=Other\ntype=gsm\n[gsm]\napn=x"), ("b", "id=Mobile data\ntype=gsm\n[gsm]\napn=y"), ("c", "id=W\ntype=wifi")):
            with open(f"{self.t.name}/{n}.nmconnection", "w") as f:
                f.write("[connection]\n" + t)
        self.assertEqual(sim.saved_apn(self.t.name), "y")


if __name__ == "__main__":
    unittest.main()
