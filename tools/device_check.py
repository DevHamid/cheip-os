#!/usr/bin/env python3
"""Checks a device folder before it joins Cheip OS.

    python3 tools/device_check.py devices/<codename>

Exit 0 when the folder is complete, 1 with the list of problems otherwise.
"""
import json
import os
import re
import sys

STATUSES = {"port", "preview", "ready"}
NEEDED = ["name", "codename", "arch", "status", "maintainer", "works", "missing", "install"]


def check(path):
    errs = []
    codename = os.path.basename(os.path.normpath(path))
    f = os.path.join(path, "device.json")
    try:
        d = json.load(open(f))
    except Exception as e:
        return [f"{f}: {e}"]
    for k in NEEDED:
        if k not in d:
            errs.append(f"device.json: '{k}' is missing")
    if d.get("codename") != codename:
        errs.append(f"device.json: codename '{d.get('codename')}' is not the folder name '{codename}'")
    if d.get("arch") not in ("armv6", "armv7", "aarch64"):
        errs.append("device.json: arch must be armv6, armv7 or aarch64")
    if d.get("status") not in STATUSES:
        errs.append(f"device.json: status must be one of {sorted(STATUSES)}")
    if not re.fullmatch(r"[A-Za-z0-9-]+", str(d.get("maintainer", ""))):
        errs.append("device.json: maintainer must be a GitHub user name")
    if "tested" in d and not re.fullmatch(r"\d+\.\d+\.\d+", str(d["tested"])):
        errs.append("device.json: tested must be a version like 0.6.22")
    # nothing that could carry a signing key or run in the release outside its folder
    for root, _, files in os.walk(path):
        for n in files:
            if n.endswith((".rsa", ".pem", ".key")) and not n.endswith(".pub"):
                errs.append(f"{os.path.join(root, n)}: private keys never go in the repository")
    kdir = os.path.join(path, "kernel")
    if os.path.isdir(kdir):
        for n in sorted(os.listdir(kdir)):
            if n.endswith(".patch") and not re.match(r"\d{4}-", n):
                errs.append(f"kernel/{n}: patches are numbered, like 0001-what-it-does.patch")
    return errs


def main():
    paths = sys.argv[1:] or [os.path.join("devices", d) for d in sorted(os.listdir("devices")) if os.path.isdir(os.path.join("devices", d))]
    bad = 0
    for p in paths:
        errs = check(p)
        print(f"{p}: {'ok' if not errs else 'problems'}")
        for e in errs:
            print("  - " + e)
        bad += bool(errs)
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    main()
