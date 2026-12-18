#!/usr/bin/env python3
"""Check kernel/*.patch against kernel/MANIFEST.md.

Fails (exit 1) when a patch is unlisted, listed but missing, has a different
sha256 than the manifest, is numbered with a gap, or two patches have identical
content. Run by build/prepare-aports.sh before every build, so a silent patch
edit or a stray duplicate cannot reach the kernel unnoticed.

Usage: patch-manifest-check.py [kernel-dir]
"""
import hashlib
import re
import sys
from pathlib import Path


def main() -> int:
    kdir = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent / "kernel"
    manifest = kdir / "MANIFEST.md"
    if not manifest.is_file():
        print(f"FAIL: {manifest} is missing")
        return 1

    listed = {}
    row = re.compile(r"^\|\s*`?([0-9A-Za-z._-]+\.patch)`?\s*\|\s*`?([0-9a-f]{64})`?\s*\|")
    for line in manifest.read_text(encoding="utf-8").splitlines():
        m = row.match(line.strip())
        if m:
            listed[m.group(1)] = m.group(2)

    files = {
        p.name: hashlib.sha256(p.read_bytes()).hexdigest()
        for p in sorted(kdir.glob("*.patch"))
    }

    errors = []
    for name in files:
        if name not in listed:
            errors.append(f"unlisted patch (add it to MANIFEST.md): {name}")
    for name, digest in listed.items():
        if name not in files:
            errors.append(f"manifest lists a patch that is not there: {name}")
        elif files[name] != digest:
            errors.append(
                f"sha256 mismatch: {name} manifest={digest[:12]} file={files[name][:12]}"
            )

    numbers = sorted(int(n.split("-", 1)[0]) for n in files if n.split("-", 1)[0].isdigit())
    for expected, got in enumerate(numbers, start=1):
        if expected != got:
            errors.append(f"patch numbering has a gap: expected {expected:04d}, found {got:04d}")
            break

    seen = {}
    for name, digest in files.items():
        seen.setdefault(digest, []).append(name)
    for digest, names in seen.items():
        if len(names) > 1:
            errors.append(f"duplicate content ({digest[:12]}): {', '.join(names)}")

    if errors:
        print("FAIL: kernel patch manifest check")
        for e in errors:
            print(f"  - {e}")
        return 1

    print(f"OK: {len(files)} kernel patches match MANIFEST.md")
    return 0


if __name__ == "__main__":
    sys.exit(main())
