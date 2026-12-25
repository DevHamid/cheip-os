#!/usr/bin/env python3
"""Close the layer's GrapheneOS dependencies: add the files it references.

Why this exists
---------------
The layer is derived per file, and the map of which files to look at comes from
the reference patch series. A file that GrapheneOS *has* but the reference
series never touched is therefore invisible to the derivation - even when one
of the files we do take imports a class from it. The published layer-5 is
exactly that case: `android.ext.settings.ExtSettings` (taken from GrapheneOS)
imports `android.ext.settings.GnssConstants` and
`android.ext.settings.RemoteProvisioningConstants`, and
`com.android.internal.gmscompat.GmsCompatApp` imports
`com.android.internal.gmscompat.dynamite.server.FileProxyService` - none of
which the series maps, so none of which the layer carries. That is not a
subtle behavioural gap: `framework-minus-apex` does not compile, so the image
never gets built, and if it did the compat layer would be missing its
dynamite file proxy.

What it does
------------
For every GrapheneOS-namespace symbol the layer imports but does not define, it
fetches the defining file from the same GrapheneOS release tag the layer was
derived from and adds it to the overlay, iterating to a fixed point (an added
file can pull in more). Each added file is recorded in the manifest as
`NEW:CLOSURE` so a reviewer can see that it was not part of the merge.

    close-deps.py --layer DIR --tag 2023100300 [--rounds 6] [--dry-run]

Exits non-zero if anything is still unresolved after the rounds: an unresolved
GrapheneOS symbol is a compile error, never a warning.
"""

import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import layerlib  # noqa: E402

FW = "frameworks/base"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--layer", required=True)
    ap.add_argument("--tag", required=True, help="GrapheneOS release tag the layer came from")
    ap.add_argument("--repo", default="GrapheneOS/platform_frameworks_base")
    ap.add_argument("--rounds", type=int, default=6)
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    layer = os.path.abspath(args.layer)
    manifest_path = os.path.join(layer, "layer-manifest.tsv")
    if not os.path.isfile(manifest_path):
        sys.exit(f"no layer-manifest.tsv in {layer}")

    manifest_rows = [line.split("\t") for line in
                     open(manifest_path, encoding="utf-8").read().splitlines() if line.strip()]
    have = {(r[0], r[1]) for r in manifest_rows[1:] if len(r) >= 2}

    added = 0
    failed = []
    for round_no in range(1, args.rounds + 1):
        index = layerlib.Index(layer)
        missing = index.unresolved()
        if not missing:
            print(f"round {round_no}: no unresolved GrapheneOS symbols "
                  f"({index.files} source files indexed, {len(index.types)} types)")
            break
        print(f"round {round_no}: {len(missing)} unresolved symbol(s)")
        progressed = False
        for symbol, importers in missing.items():
            pkg, name = layerlib.split_symbol(symbol)
            if not pkg or not name:
                failed.append((symbol, "no enclosing type could be derived"))
                continue
            rel, blob = layerlib.fetch_framework_file(pkg, name, args.tag, repo=args.repo)
            if rel is None:
                failed.append((symbol, f"{pkg}.{name} not found at {args.tag}"))
                continue
            if (FW, rel) in have:
                # the manifest already lists it; a second miss means the file
                # exists but does not define the symbol we need
                failed.append((symbol, f"{FW}/{rel} is in the layer but does not define it"))
                continue
            if args.dry_run:
                print(f"  would add {FW}/{rel}   (for {symbol}, imported by {importers[0]})")
                added += 1
                progressed = True
                continue
            dst = os.path.join(layer, FW, rel)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            with open(dst, "wb") as fh:
                fh.write(blob)
            with open(manifest_path, "a", encoding="utf-8") as fh:
                fh.write(f"{FW}\t{rel}\tNEW:CLOSURE\n")
            have.add((FW, rel))
            added += 1
            progressed = True
            print(f"  added {FW}/{rel}   (for {symbol}, imported by {importers[0]})")
        if not progressed:
            break

    index = layerlib.Index(layer)
    remaining = index.unresolved()
    print(f"closure: {added} file(s) added, {len(remaining)} symbol(s) still unresolved")
    if remaining:
        for symbol, importers in remaining.items():
            print(f"  UNRESOLVED {symbol}  <- {importers[0]}"
                  + (f" (+{len(importers) - 1} more)" if len(importers) > 1 else ""))
        for symbol, why in failed:
            print(f"  why: {symbol}: {why}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
