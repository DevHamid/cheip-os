#!/usr/bin/env python3
"""Check devices/*/kernel/MANIFEST.md against the patch files on disk.

The manifest is the record of what each patch is and the hash of its exact
content. It drifts silently: a patch gets edited, the table keeps the old
sha256, and nothing notices until a build ships a kernel nobody can account
for. This walks the table, hashes every listed patch and reports:

  - patches in the directory with no row in the table
  - rows for patches that are no longer there
  - rows whose sha256 does not match the file
  - rows that are not formatted as `| name | sha256 | purpose | origin |`

Exit status is 0 only when every patch is listed and every hash matches.

    tools/check-patch-manifest.py                       # default: xiaomi-wayne
    tools/check-patch-manifest.py devices/foo/kernel     # any kernel dir
"""

import argparse
import hashlib
import os
import re
import sys

ROW = re.compile(r"^\|\s*([^|]+?\.patch)\s*\|\s*([0-9a-f]{64})\s*\|")


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument(
        "dir",
        nargs="?",
        default=os.path.join(
            os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
            "devices/xiaomi-wayne/kernel",
        ),
        help="kernel patch directory (default: devices/xiaomi-wayne/kernel)",
    )
    args = ap.parse_args()
    d = args.dir
    manifest = os.path.join(d, "MANIFEST.md")
    if not os.path.isfile(manifest):
        print("no MANIFEST.md in %s" % d, file=sys.stderr)
        return 2

    on_disk = sorted(f for f in os.listdir(d) if f.endswith(".patch"))
    listed = {}
    malformed = []
    for n, line in enumerate(open(manifest), 1):
        if not line.startswith("|"):
            continue
        m = ROW.match(line)
        if not m:
            if ".patch" in line:
                malformed.append((n, line.rstrip()))
            continue
        listed[m.group(1)] = m.group(2)

    bad = 0
    for n, line in malformed:
        print("%s:%d: row is not `| patch | sha256 | purpose | origin |`: %s"
              % (manifest, n, line))
        bad += 1

    for name in on_disk:
        if name not in listed:
            print("missing row: %s (%s)" % (name, sha256(os.path.join(d, name))))
            bad += 1
            continue
        actual = sha256(os.path.join(d, name))
        if actual != listed[name]:
            print("hash mismatch: %s\n  manifest %s\n  on disk  %s"
                  % (name, listed[name], actual))
            bad += 1

    for name in sorted(set(listed) - set(on_disk)):
        print("row without a file: %s" % name)
        bad += 1

    if bad:
        print("\n%d problem(s) in %s" % (bad, d), file=sys.stderr)
        return 1

    print("%d patches, every sha256 matches %s"
          % (len(on_disk), os.path.relpath(manifest)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
