#!/usr/bin/env python3
"""Resolve the merge conflicts left by extract-a16-layer.py --materialize.

A conflict region has two sides: ours (the ROM, e.g. LineageOS) and theirs
(the upstream sandboxed-Play source at the matching Android version). The rule
is mechanical and stated, not guessed:

  1. one side equals the ancestor (that side did not change the region) ->
     take the other side;
  2. layer token on one side only  -> take that side (the change belongs to
     the compatibility layer);
  3. identical sides (whitespace ignored) -> take either;
  4. otherwise -> UNRESOLVED: keep the markers and list the file for review.

Layer tokens: gmscompat, GosPackageState, Gos<Thing>, Gmc<Thing>,
app.grapheneos. Case-sensitive except gmscompat.

Usage:
  resolve-conflicts.py DIR [--report FILE] [--dry-run]

DIR is a materialized layer tree (repo/path). Exit 0 when every region was
resolved, 1 when unresolved regions remain, 2 on bad input.
"""

import argparse
import os
import re
import sys

LAYER = re.compile(r"gmscompat|Gos[A-Z]\w*|Gmc[A-Z]\w*|app\.grapheneos", re.I)
MARK = re.compile(r"^(<{7}|={7}|>{7})", re.M)


def regions(text):
    """[(start, end, ours, base, theirs)] per conflict block, markers included.

    base is None unless the merge ran with --diff3 (||||||| section present).
    """
    out = []
    lines = text.splitlines(keepends=True)
    i = 0
    while i < len(lines):
        if lines[i].startswith("<<<<<<<"):
            j = i + 1
            mid = anc = end = None
            while j < len(lines):
                if anc is None and mid is None and lines[j].startswith("|||||||"):
                    anc = j
                elif mid is None and lines[j].startswith("======="):
                    mid = j
                elif lines[j].startswith(">>>>>>>"):
                    end = j
                    break
                j += 1
            if mid is not None and end is not None:
                base = ("".join(lines[anc + 1:mid]) if anc is not None else None)
                out.append((i, end,
                            "".join(lines[i + 1:(anc if anc is not None else mid)]),
                            base,
                            "".join(lines[mid + 1:end])))
            i = (end or j) + 1
        else:
            i += 1
    return out


def resolve(text):
    """(new_text, resolved, unresolved). Later regions are processed first so
    earlier line indexes stay valid."""
    rs = regions(text)
    lines = text.splitlines(keepends=True)
    resolved = unresolved = 0
    for start, end, ours, base, theirs in reversed(rs):
        o = bool(LAYER.search(ours))
        t = bool(LAYER.search(theirs))
        if base is not None and ours.split() == base.split():
            pick, kind = theirs, "only-upstream-changed"
        elif base is not None and theirs.split() == base.split():
            pick, kind = ours, "only-rom-changed"
        elif o != t:
            pick, kind = (theirs if t else ours), ("take-upstream" if t else "take-rom")
        elif ours.split() == theirs.split():
            pick, kind = theirs, "identical"
        else:
            unresolved += 1
            continue
        lines[start:end + 1] = [pick]
        resolved += 1
    return "".join(lines), resolved, unresolved


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dir")
    ap.add_argument("--report", default="")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()
    if not os.path.isdir(a.dir):
        sys.exit("not a directory: " + a.dir)

    rows = []
    for root, _, names in os.walk(a.dir):
        for n in sorted(names):
            p = os.path.join(root, n)
            try:
                text = open(p, encoding="utf-8").read()
            except (UnicodeDecodeError, OSError):
                continue
            if not MARK.search(text):
                continue
            new, ok, bad = resolve(text)
            rel = os.path.relpath(p, a.dir)
            rows.append((rel, ok, bad))
            if bad == 0 and not a.dry_run:
                open(p, "w", encoding="utf-8").write(new)
            print("%-40s resolved=%-3d unresolved=%d" % (rel, ok, bad))

    if a.report:
        with open(a.report, "w") as f:
            f.write("file\tresolved\tunresolved\n")
            for r in rows:
                f.write("%s\t%d\t%d\n" % r)
    tot_bad = sum(r[2] for r in rows)
    print("---- %d files, %d regions resolved, %d unresolved"
          % (len(rows), sum(r[1] for r in rows), tot_bad))
    return 1 if tot_bad else 0


if __name__ == "__main__":
    sys.exit(main())
