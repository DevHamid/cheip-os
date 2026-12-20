#!/usr/bin/env python3
"""Prove what a Waydroid OTA image actually is, without a phone or a build box.

The Waydroid OTA channel publishes one zip per build holding a single raw ext4
image.  This tool:

  1. reads the channel JSON and shows which build a given picking rule selects
     (``--pick newest`` vs ``--pick last`` reproduces cheip-helper's
     ``response[-1]``),
  2. streams that zip into RAM, verifies it against the OTA sha256, and
     decompresses the single member there (nothing is written to disk, so it
     works on a box with a full disk),
  3. runs a fixed battery of checks on the image: ext4 label, build.prop
     identity, and whether GMS / microG / GmsCompat / privapp-permissions
     machinery is present.

usage:
  waydroid-image-report.py [--arch arm64|arm] [--variant VANILLA|GAPPS|FOSS]
                           [--kind system|vendor] [--pick newest|last|INDEX]
"""
import argparse
import hashlib
import io
import json
import re
import sys
import urllib.request
import zipfile

sys.path.insert(0, __file__.rsplit("/", 1)[0])
from ext4img import Ext4  # noqa: E402

UA = {"User-Agent": "cheip-waydroid-research/1.0"}
OTA = "https://ota.waydro.id"

# what we look for in the image tree
PATTERNS = [
    ("gms/gapps", r"(com\.google\.android\.gms|com\.google\.android\.vending|"
                  r"com\.google\.android\.gsf|GmsCore|Phonesky|MindTheGapps)"),
    ("microG", r"(microg|microG|org\.microg)"),
    ("gmscompat", r"(gmscompat|GmsCompat|app\.grapheneos|libgmscompat)"),
    ("privapp-permissions", r"(privapp-permissions)"),
    ("signature spoofing", r"(fakesignature|FakeSignature|signature_spoof|SignatureSpoof)"),
]

WANT_PROPS = (
    "ro.build.version.release", "ro.build.version.sdk", "ro.build.fingerprint",
    "ro.lineage.version", "ro.lineage.device", "ro.build.type", "ro.debuggable",
    "ro.control_privapp_permissions", "ro.build.flavor", "ro.build.date",
    "ro.vendor.build.version.release", "ro.product.name", "ro.product.device",
)


def ota_json(kind, arch, variant):
    if kind == "vendor":
        url = "%s/vendor/waydroid_%s/MAINLINE.json" % (OTA, arch)
    else:
        url = "%s/%s/lineage/waydroid_%s/%s.json" % (OTA, kind, arch, variant)
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=60) as r:
        return url, json.load(r)["response"]


def pick(entries, rule):
    if not entries:
        raise SystemExit("channel is empty (no build published for this variant)")
    if rule == "newest":
        return entries[0], "entries[0] (newest build)"
    if rule == "last":
        return entries[-1], "entries[-1] (what cheip-helper does today)"
    return entries[int(rule)], "entries[%s]" % rule


def stream_zip(url):
    """Download a zip into RAM and hash it, then decompress its single member."""
    req = urllib.request.Request(url, headers=UA)
    buf = io.BytesIO()
    h = hashlib.sha256()
    got = 0
    with urllib.request.urlopen(req, timeout=120) as r:
        total = int(r.headers.get("Content-Length") or 0)
        while True:
            chunk = r.read(1 << 20)
            if not chunk:
                break
            h.update(chunk)
            buf.write(chunk)
            got += len(chunk)
            if total and got % (64 << 20) < (1 << 20):
                print("  .. %d/%d MiB" % (got >> 20, total >> 20), file=sys.stderr, flush=True)
    buf.seek(0)
    zf = zipfile.ZipFile(buf)
    names = [i for i in zf.infolist() if not i.is_dir()]
    if len(names) != 1:
        raise SystemExit("expected one member, got %s" % [n.filename for n in names])
    info = names[0]
    print("  member %s: %d bytes uncompressed" % (info.filename, info.file_size),
          file=sys.stderr)
    img = io.BytesIO()
    with zf.open(info) as src:
        while True:
            chunk = src.read(8 << 20)
            if not chunk:
                break
            img.write(chunk)
    img.seek(0)
    return img, info.filename, h.hexdigest()


def iter_walk(img, root, rx, max_depth=8):
    pat = re.compile(rx)
    stack = [(root, img.resolve(root), 0)]
    while stack:
        path, ino, depth = stack.pop()
        if ino is None:
            continue
        for nm, (i, t) in sorted(img.dirents(ino).items()):
            p = path.rstrip("/") + "/" + nm
            if pat.search(p):
                yield p
            if t == 2 and depth < max_depth:
                stack.append((p, img.inode(i), depth + 1))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--arch", default="arm64")
    ap.add_argument("--variant", default="VANILLA")
    ap.add_argument("--kind", default="system", choices=["system", "vendor"])
    ap.add_argument("--pick", default="newest")
    ap.add_argument("--ls", action="append", default=[],
                    help="also list this directory from the image (repeatable)")
    ap.add_argument("--cat", action="append", default=[],
                    help="also print this file from the image (repeatable)")
    ap.add_argument("--cat-head", type=int, default=40,
                    help="max lines printed per --cat file")
    a = ap.parse_args()

    url, entries = ota_json(a.kind, a.arch, a.variant)
    e, how = pick(entries, a.pick)
    print("channel:        %s" % url)
    print("channel builds: %d" % len(entries))
    print("picking rule:   %s" % how)
    print("filename:       %s" % e["filename"])
    print("version:        %s" % e.get("version"))
    print("size:           %d" % e["size"])
    print("ota sha256:     %s" % e["id"])
    print("streaming into RAM ...", file=sys.stderr)
    img_buf, member, digest = stream_zip(e["url"])
    print("zip sha256:     %s  %s" % (digest, "MATCHES OTA" if digest == e["id"]
                                     else "MISMATCH vs OTA"))

    img = Ext4(img_buf)
    print("member:         %s" % member)
    print("ext4:           blocksize=%d inodes=%d label=%r"
          % (img.block_size, img.inodes_count, img.label))
    print()
    for p in ("/system/build.prop", "/system/system/build.prop", "/build.prop",
              "/vendor/build.prop", "/system/vendor/build.prop"):
        ino = img.resolve(p)
        if ino is None:
            continue
        text = img.read_data(ino).decode("utf-8", "replace")
        print("== %s ==" % p)
        for line in text.splitlines():
            k = line.split("=", 1)[0]
            if k in WANT_PROPS:
                print("  " + line)
    print()
    for d in a.ls:
        ino = img.resolve(d)
        print("== ls %s ==" % d)
        if ino is None:
            print("  (missing)")
            continue
        names = sorted(img.dirents(ino).items())
        print("  %d entries: %s" % (len(names), " ".join(n for n, _ in names)))
    print()
    print("== tree scan ==")
    for name, rx in PATTERNS:
        hits = list(iter_walk(img, "/", rx))
        print("  %-22s %d hit(s)" % (name, len(hits)))
        for p in hits[:10]:
            print("      " + p)
    for p in a.cat:
        ino = img.resolve(p)
        print()
        print("== cat %s ==" % p)
        if ino is None:
            print("  (missing)")
            continue
        text = img.read_data(ino).decode("utf-8", "replace").splitlines()
        for line in text[:a.cat_head]:
            print("  " + line)
        if len(text) > a.cat_head:
            print("  ... (%d lines total)" % len(text))


if __name__ == "__main__":
    main()
