#!/usr/bin/env python3
"""Verify a Waydroid system image carries a usable GmsCompat layer.

Reads the raw ext4 image with the repo's own reader (tools/waydroid/ext4img.py,
no root, no e2fsprogs) and checks the invariants that decide whether sandboxed
Play can work at all:

  1. framework.jar carries the GmsCompat hooks (the hidden IGmsCompatLib API);
  2. the GmsCompat app is installed (system app or priv-app - it is a platform
     app, so it must be preinstalled, not a user app);
  3. the matching GmsCompatConfig APK is present;
  4. no Google package sits under /system/priv-app;
  5. no privapp-permissions allowlist grants Play services or the Play Store;
  6. the image is API 31+ (the Play packages GrapheneOS mirrors need it).

Usage:
  verify-image.py --search OUT                 # find system.img / system zip in OUT
  verify-image.py --image system.img|zip
  verify-image.py --self-test                  # exercise the judgement offline

Exit: 0 every check passed, 1 a check failed, 2 bad input.
"""

import argparse
import os
import re
import sys
import tempfile
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
TOOLS = os.path.normpath(os.path.join(HERE, "..", "..", "tools", "waydroid"))
sys.path.insert(0, TOOLS)
from ext4img import Ext4  # noqa: E402

MEMBER = "system.img"
GOOGLE_PLAY = ("com.google.android.gms", "com.android.vending")


def _names(img, path):
    ino = img.resolve(path)
    return sorted(img.dirents(ino)) if ino else []


def _text(img, path, limit=1 << 21):
    ino = img.resolve(path)
    return img.read_data(ino, limit=limit).decode("utf-8", "replace") if ino else ""


def _framework_has_gmscompat(blob):
    """True when a dex inside framework.jar mentions gmscompat."""
    if not blob:
        return False
    import io
    try:
        z = zipfile.ZipFile(io.BytesIO(blob))
    except zipfile.BadZipFile:
        return False
    for n in z.namelist():
        if n.endswith(".dex") and b"gmscompat" in z.read(n).lower():
            return True
    return False


def read_facts(img):
    """Everything judge() needs, read once from the image."""
    bp = _text(img, "/system/build.prop") or _text(img, "/build.prop")
    sdk = 0
    for line in bp.splitlines():
        if line.startswith("ro.build.version.sdk="):
            try:
                sdk = int(line.split("=", 1)[1])
            except ValueError:
                pass
    app = _names(img, "/system/app")
    priv = _names(img, "/system/priv-app")
    perms = _names(img, "/system/etc/permissions")
    perm_text = "\n".join(_text(img, "/system/etc/permissions/" + p) for p in perms)
    fj = img.resolve("/system/framework/framework.jar")
    return {
        "sdk": sdk,
        "framework_has_gmscompat": _framework_has_gmscompat(
            img.read_data(fj) if fj else b""),
        "gmscompat_app": next((p for p in app + priv if p == "GmsCompat.apk"), None),
        "config_apk": next((p for p in app + priv
                           if p.startswith("GmsCompatConfig")), None),
        "google_priv": [p for p in priv if p.lower().startswith("com.google")],
        "google_privappgrants": [g for g in GOOGLE_PLAY
                                 if re.search(r'package="%s"' % re.escape(g), perm_text)],
    }


def judge(f):
    """Pure judgement: [(ok, label, detail)] from a facts dict."""
    c = []
    c.append((f["framework_has_gmscompat"], "framework hooks",
              "IGmsCompatLib/gmscompat found in framework.jar" if f["framework_has_gmscompat"]
              else "framework.jar has no GmsCompat hooks - the layer is absent"))
    c.append((f["gmscompat_app"] is not None, "GmsCompat app",
              f["gmscompat_app"] or "GmsCompat.apk not installed"))
    c.append((f["config_apk"] is not None, "GmsCompatConfig",
              f["config_apk"] or "GmsCompatConfig APK not installed"))
    c.append((not f["google_priv"], "Google not privileged",
              ("priv-app: " + ", ".join(f["google_priv"])) if f["google_priv"]
              else "no Google package in /system/priv-app"))
    c.append((not f["google_privappgrants"], "no privapp grants",
              ("allowlist grants: " + ", ".join(f["google_privappgrants"]))
              if f["google_privappgrants"] else "Play services/Store not allowlisted"))
    c.append((f["sdk"] >= 31, "API level",
              f"sdk={f['sdk']}" + ("" if f["sdk"] >= 31 else " (< 31: Play packages won't install)")))
    return c


def _self_test():
    base = {"sdk": 33, "framework_has_gmscompat": True, "gmscompat_app": "GmsCompat.apk",
            "config_apk": "GmsCompatConfig.apk", "google_priv": [],
            "google_privappgrants": []}
    cases = [
        ("good image", base, True),
        ("no hooks", dict(base, framework_has_gmscompat=False), False),
        ("no app", dict(base, gmscompat_app=None), False),
        ("no config", dict(base, config_apk=None), False),
        ("google in priv-app", dict(base, google_priv=["com.google.android.gms"]), False),
        ("privapp grant", dict(base, google_privappgrants=["com.android.vending"]), False),
        ("old sdk", dict(base, sdk=29), False),
    ]
    bad = 0
    for name, facts, want in cases:
        ok = all(x[0] for x in judge(facts))
        print("%-22s %s" % (name, "PASS" if ok else "FAIL"), "(expected %s)" % ("PASS" if want else "FAIL"))
        bad += ok != want
    if bad:
        sys.exit("self-test: %d case(s) wrong" % bad)
    print("self-test: OK")


def _find_image(search):
    if os.path.isfile(search):
        return search
    for root, _, files in os.walk(search):
        for fn in files:
            if fn == MEMBER or (fn.endswith(".zip") and "system" in fn):
                return os.path.join(root, fn)
    return None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--search", help="directory to look for system.img / a system zip")
    ap.add_argument("--image", help="system.img or a zip holding it")
    ap.add_argument("--self-test", action="store_true")
    a = ap.parse_args()
    if a.self_test:
        return _self_test()

    src = a.image or (_find_image(a.search) if a.search else None)
    if not src:
        sys.exit("no system image found (pass --image or --search)")
    tmp = None
    if zipfile.is_zipfile(src):
        with zipfile.ZipFile(src) as z:
            if MEMBER not in z.namelist():
                sys.exit("%s holds no %s" % (src, MEMBER))
            fd, tmp = tempfile.mkstemp(suffix=".img")
            os.close(fd)
            with open(tmp, "wb") as out:
                out.write(z.read(MEMBER))
        img_path = tmp
    else:
        img_path = src

    try:
        facts = read_facts(Ext4(img_path))
    finally:
        if tmp:
            os.unlink(tmp)

    ok = True
    for good, label, detail in judge(facts):
        print("%-18s %s  %s" % (label, "PASS" if good else "FAIL", detail))
        ok &= good
    print("image: %s" % src)
    print("result: %s" % ("PASS" if ok else "FAIL"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
