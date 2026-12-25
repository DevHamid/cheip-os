#!/usr/bin/env python3
"""Static audit of a GmsCompat layer: does it hold together without a build?

A build of the Layer 20 system image needs ~250 GB and most of a day, so every
check that can be answered from the overlay tree itself belongs here, before
anyone spends a runner. This audits the published layer (a release asset), not
a checkout, so it can run on a free runner in seconds:

  1. manifest <-> files       every manifest row has a file and vice versa
  2. dependency closure       no GrapheneOS-namespace symbol is imported that
                              nothing in the layer defines (that is a compile
                              error in framework-minus-apex)
  3. product glue             every PRODUCT_PACKAGES module in
                              product-fragment.mk is provided by the layer or is
                              listed in external-modules.txt as coming from the
                              LineageOS base (a module that exists in neither is
                              an "Unknown module" build error)
  4. compat mechanism         the A13 implementation is present *and called*:
                              GmsCompat.maybeEnable from Instrumentation, the
                              GmsHooks binder hooks from Binder, the GCA protocol,
                              and the prebuilt config APK the framework queries

    audit-layer.py --layer DIR [--product-fragment F] [--json OUT] [--strict]

Exit status: 0 = clean, 1 = at least one hard failure (closure, glue, mechanism),
2 = only warnings. --strict turns warnings into failures.
"""

import argparse
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import layerlib  # noqa: E402

FW = "frameworks/base"


def read(path):
    try:
        return open(path, encoding="utf-8", errors="replace").read()
    except OSError:
        return ""


def check_manifest(layer, report):
    path = os.path.join(layer, "layer-manifest.tsv")
    if not os.path.isfile(path):
        report["fail"].append("layer-manifest.tsv is missing")
        return {}
    rows = [l.split("\t") for l in read(path).splitlines() if l.strip()][1:]
    listed = set()
    missing = []
    duplicates = 0
    seen = set()
    for row in rows:
        if len(row) < 2:
            continue
        rel = os.path.join(row[0], row[1])
        listed.add(rel)
        if rel in seen:
            duplicates += 1
        seen.add(rel)
        if not os.path.isfile(os.path.join(layer, rel)):
            missing.append(rel)
    if duplicates:
        report["warn"].append(f"{duplicates} manifest row(s) are duplicates (apply-layer.sh copies them twice)")
    on_disk = {os.path.relpath(os.path.join(r, f), layer)
               for r, _d, fs in os.walk(layer) for f in fs
               if f != "layer-manifest.tsv" and f != "layer-meta.txt"}
    unlisted = sorted(on_disk - listed)
    if missing:
        report["fail"].append(f"{len(missing)} manifest row(s) have no file, e.g. {missing[:3]}")
    if unlisted:
        report["fail"].append(f"{len(unlisted)} file(s) are not in the manifest "
                              f"(apply-layer.sh would never write them), e.g. {unlisted[:3]}")
    report["counts"]["manifest_rows"] = len(rows)
    report["counts"]["files_on_disk"] = len(on_disk)
    return {row[0] for row in rows if len(row) >= 2}


def check_closure(layer, report):
    index = layerlib.Index(layer)
    missing = index.unresolved()
    report["counts"]["source_files"] = index.files
    report["counts"]["types_defined"] = len(index.types)
    report["counts"]["unresolved_symbols"] = len(missing)
    if missing:
        detail = [{"symbol": s, "imported_by": f} for s, f in list(missing.items())[:40]]
        report["unresolved"] = detail
        report["fail"].append(
            f"{len(missing)} GrapheneOS symbol(s) are imported but not defined by the layer "
            f"(framework-minus-apex will not compile): "
            + ", ".join(sorted(missing)[:6]) + (" ..." if len(missing) > 6 else ""))
    return index


def check_product_glue(layer, fragment, allow_file, report):
    text = read(fragment)
    if not text:
        report["warn"].append(f"product fragment not found: {fragment}")
        return
    packages = set()
    for m in re.finditer(r"PRODUCT_PACKAGES\s*(\+?=)((?:.*\\\n)*.*)", text):
        body = m.group(2).replace("\\\n", " ")
        packages |= set(body.split())
    defined = set()
    for root, _d, fs in os.walk(layer):
        for f in fs:
            if f == "Android.bp":
                defined |= set(re.findall(r'name:\s*"([\w.-]+)"', read(os.path.join(root, f))))
            elif f in ("Android.mk", "Android.mk.inc"):
                defined |= set(re.findall(r"LOCAL_MODULE\s*:?=\s*([\w.-]+)", read(os.path.join(root, f))))
    external = set()
    if allow_file and os.path.isfile(allow_file):
        for line in read(allow_file).splitlines():
            line = line.split("#")[0].strip()
            if line:
                external.add(line)
    unknown = sorted(packages - defined - external)
    report["product"]["packages"] = sorted(packages)
    report["product"]["provided_by_layer"] = sorted(packages & defined)
    report["product"]["from_base"] = sorted(packages & external)
    if unknown:
        report["fail"].append(
            "PRODUCT_PACKAGES names modules that neither the layer nor external-modules.txt "
            f"provides (kati: 'Unknown module'): {unknown}")
    not_listed = sorted((packages & defined) - packages)
    del not_listed  # placeholder, kept for symmetry with older reports


def check_mechanism(layer, report):
    """The A13 layer is in-framework; prove the entry points are present *and* called."""
    p = lambda rel: os.path.join(layer, FW, rel)  # noqa: E731
    required = {
        "compat entry (android.app.compat.gms.GmsCompat)": "core/java/android/app/compat/gms/GmsCompat.java",
        "module hooks (GmsModuleHooks)": "core/java/android/app/compat/gms/GmsModuleHooks.java",
        "binder hooks (GmsHooks)": "core/java/com/android/internal/gmscompat/GmsHooks.java",
        "play store hooks (PlayStoreHooks)": "core/java/com/android/internal/gmscompat/PlayStoreHooks.java",
        "gms identity + config (GmsInfo)": "core/java/com/android/internal/gmscompat/GmsInfo.java",
        "config protocol (GmsCompatConfig.aidl)": "core/java/com/android/internal/gmscompat/GmsCompatConfig.aidl",
        "GCA side (GmsCompatApp)": "core/java/com/android/internal/gmscompat/GmsCompatApp.java",
        "app bind hook (ActivityThreadHooks)": "core/java/android/app/ActivityThreadHooks.java",
    }
    present = {}
    for label, rel in required.items():
        ok = os.path.isfile(p(rel))
        present[label] = ok
        if not ok:
            report["fail"].append(f"compat mechanism: {label} is missing ({FW}/{rel})")
    # present but never called is the failure mode that survives a build:
    # the image boots, Play starts, and nothing is hooked.
    calls = {
        "Instrumentation -> GmsCompat.maybeEnable":
            ("core/java/android/app/Instrumentation.java", r"GmsCompat\.maybeEnable\("),
        "Binder -> GmsHooks.onBinderTransaction":
            ("core/java/android/os/Binder.java", r"GmsHooks\.onBinderTransaction\("),
        "ActivityThread -> ActivityThreadHooks.onBind":
            ("core/java/android/app/ActivityThread.java", r"ActivityThreadHooks\.onBind\("),
        "Application -> GmsCompat.isEnabled":
            ("core/java/android/app/Application.java", r"GmsCompat\.isEnabled\("),
    }
    for label, (rel, pattern) in calls.items():
        text = read(p(rel))
        ok = bool(re.search(pattern, text))
        present[label] = ok
        if not text:
            report["fail"].append(f"compat mechanism: {FW}/{rel} is not in the layer")
        elif not ok:
            report["fail"].append(f"compat mechanism: {FW}/{rel} does not call {pattern[:-2]}")
    # The config APK is data the framework parses; the package name must match
    # what the framework queries or the flags silently default.
    apk = os.path.join(layer, "external/GmsCompatConfig/prebuilt/GmsCompatConfig.apk")
    cfg_pkg = "app.grapheneos.gmscompat.config"
    if not os.path.isfile(apk):
        report["fail"].append("compat mechanism: the prebuilt GmsCompatConfig.apk is missing")
    else:
        blob = open(apk, "rb").read()
        hit = cfg_pkg.encode("utf-8") in blob or cfg_pkg.encode("utf-16-le") in blob
        present[f"config APK declares {cfg_pkg}"] = hit
        if not hit:
            report["fail"].append(f"compat mechanism: {apk} does not declare {cfg_pkg}")
        report["counts"]["config_apk_bytes"] = len(blob)
    # Which generation of the layer is this? A13 = in-framework; A14+ moved the
    # Play-process side into GmsCompatLib behind IGmsCompatLib.
    lib = [rel for rel in ("core/java/com/android/internal/gmscompat/IGmsCompatLib.aidl",)
           if os.path.isfile(p(rel))]
    report["architecture"] = "A14+ (GmsCompatLib / IGmsCompatLib)" if lib else \
                             "A13 (in-framework hooks + GCA protocol)"
    report["mechanism"] = present


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--layer", required=True)
    ap.add_argument("--product-fragment", default=None)
    ap.add_argument("--external-modules", default=None)
    ap.add_argument("--json", default=None)
    ap.add_argument("--strict", action="store_true")
    args = ap.parse_args()

    layer = os.path.abspath(args.layer)
    here = os.path.dirname(os.path.abspath(__file__))
    fragment = args.product_fragment or os.path.join(here, "product-fragment.mk")
    external = args.external_modules or os.path.join(here, "external-modules.txt")

    report = {"layer": layer, "counts": {}, "product": {}, "fail": [], "warn": [],
              "architecture": None, "mechanism": {}, "unresolved": []}
    meta = read(os.path.join(layer, "layer-meta.txt"))
    report["meta"] = dict(l.split("=", 1) for l in meta.splitlines() if "=" in l)

    check_manifest(layer, report)
    check_closure(layer, report)
    check_product_glue(layer, fragment, external, report)
    check_mechanism(layer, report)

    print(f"layer: {layer}")
    for k, v in report["meta"].items():
        print(f"  meta {k} = {v}")
    for k, v in report["counts"].items():
        print(f"  {k} = {v}")
    print(f"  architecture = {report['architecture']}")
    print("  product packages: " + ", ".join(report["product"].get("packages", [])))
    print("  from base:        " + (", ".join(report["product"].get("from_base", [])) or "-"))
    for label, ok in report["mechanism"].items():
        print(f"  {'ok  ' if ok else 'FAIL'} {label}")
    for f in report["fail"]:
        print(f"FAIL {f}")
    for w in report["warn"]:
        print(f"WARN {w}")

    if args.json:
        with open(args.json, "w", encoding="utf-8") as fh:
            json.dump(report, fh, indent=2, sort_keys=True)
        print(f"report: {args.json}")

    if report["fail"] or (args.strict and report["warn"]):
        return 1
    return 2 if report["warn"] else 0


if __name__ == "__main__":
    sys.exit(main())
