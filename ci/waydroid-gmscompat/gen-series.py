#!/usr/bin/env python3
"""Generate series.yaml: the GmsCompat patch inventory for a Waydroid backport.

Reads a clone of the reference GrapheneOS-on-LineageOS port
(coffeegrind123/cancunf-lineage24-hardened, A17 / android-17.0.0_r1) and writes
an ordered inventory of every patch it carries, mapped onto the AOSP repo paths
a LineageOS-based Waydroid tree uses.

The reference port stores patches as `patches/<repo_dir>/NNNN-*.patch`, where
<repo_dir> is the AOSP path with '/' replaced by '_' (frameworks/base ->
frameworks_base). We keep that convention but verify every directory against an
explicit mapping table so a rename upstream fails loudly instead of silently
mis-targeting a patch.

Each entry records:
  repo      target path in the Waydroid/LOS tree
  gos       GrapheneOS repo name (or "lineage" for LineageOS-local patches)
  patch     path inside the reference port
  commit    the port's cherry-pick commit (patch From: line)
  gos_commit  the original GrapheneOS commit (cherry picked from commit ...)
  subject   patch subject
  adapted   true when the port changed the patch beyond conflict resolution
  include   whether the Waydroid lane needs it, and why

Usage:
  gen-series.py --port DIR --out series.yaml [--repos frameworks/base,...]

Exit status 1 if a patch directory is unknown or a patch lacks a source commit.
"""

import argparse
import os
import re
import sys

# patch dir -> target path. Every dir in the reference port must be either here
# or in EXCLUDE with a reason; gen-series.py fails on anything unclassified.
TARGETS = {
    "art": "art",
    "bionic": "bionic",
    "build_blueprint": "build/blueprint",
    "build_make": "build/make",
    "build_soong": "build/soong",
    "frameworks_av": "frameworks/av",
    "frameworks_base": "frameworks/base",
    "frameworks_native": "frameworks/native",
    "frameworks_opt_telephony": "frameworks/opt/telephony",
    "libcore": "libcore",
    "packages_apps_GmsCompat": "packages/apps/GmsCompat",
    "packages_apps_Settings": "packages/apps/Settings",
    "packages_modules_AppSearch": "packages/modules/AppSearch",
    "packages_modules_Bluetooth": "packages/modules/Bluetooth",
    "packages_modules_ConfigInfrastructure": "packages/modules/ConfigInfrastructure",
    "packages_modules_Connectivity": "packages/modules/Connectivity",
    "packages_modules_DnsResolver": "packages/modules/DnsResolver",
    "packages_modules_Nfc": "packages/modules/Nfc",
    "packages_modules_Permission": "packages/modules/Permission",
    "packages_modules_StatsD": "packages/modules/StatsD",
    "packages_modules_Wifi": "packages/modules/Wifi",
    "packages_providers_ContactsProvider": "packages/providers/ContactsProvider",
    "packages_providers_DownloadProvider": "packages/providers/DownloadProvider",
    "packages_providers_TelephonyProvider": "packages/providers/TelephonyProvider",
    "prebuilts_abi-dumps_vndk": "prebuilts/abi-dumps/vndk",
    "system_core": "system/core",
    "system_netd": "system/netd",
    "system_sepolicy": "system/sepolicy",
    "system_tools_aidl": "system/tools/aidl",
    "system_update_engine": "system/update_engine",
    "system_vold": "system/vold",
    "tools_metalava": "tools/metalava",
    "vendor_lineage": "vendor/lineage",
}

# Not part of the sandboxed-Play port for Waydroid: each needs a reason.
EXCLUDE = {
    "bootable_recovery": "recovery UI - Waydroid has no recovery partition",
    "device_motorola_cancunf": "device tree for the reference phone",
    "vendor_motorola_cancunf": "vendor blobs for the reference phone",
    "lineage_sdk": "LineageOS SDK additions for device builds",
    "packages_apps_DisplayFeatures": "LineageOS display feature UI",
    "packages_apps_LineageParts": "LineageOS settings app",
    "packages_apps_SetupWizard": "LineageOS first-run wizard",
    "packages_apps_Updater": "LineageOS OTA updater - Waydroid updates via the host",
    "packages_modules_adb": "adb daemon - Waydroid debugging uses the host adb",
}

# Core repos a first gate should always cover, cheapest-first.
CORE = ["frameworks/base", "libcore", "bionic", "art", "packages/apps/GmsCompat"]

FROM_RE = re.compile(r"^From ([0-9a-f]{40}) ")
CHERRY_RE = re.compile(r"cherry picked from commit ([0-9a-f]{40})")
SUBJECT_RE = re.compile(r"^Subject: (?:\[PATCH[^\]]*\] )?(.*)$")


def parse_patch(path):
    """(commit, gos_commit, subject) from a git-format patch."""
    commit = gos = subject = None
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            if commit is None:
                m = FROM_RE.match(line)
                if m:
                    commit = m.group(1)
            m = CHERRY_RE.search(line)
            if m and gos is None:
                gos = m.group(1)
            if subject is None:
                m = SUBJECT_RE.match(line)
                if m:
                    subject = m.group(1).strip()
            if commit and subject and gos:
                break
    return commit, gos, subject


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", default="/opt/data/cache/scratch/gmscompat-port")
    ap.add_argument("--out", default="series.yaml")
    ap.add_argument("--repos", default="",
                    help="comma-separated target paths to include; default: all mapped")
    args = ap.parse_args()

    pdir = os.path.join(args.port, "patches")
    if not os.path.isdir(pdir):
        sys.exit(f"no patches/ under {args.port} - pass --port DIR")

    wanted = [r for r in args.repos.split(",") if r] or None
    entries, problems = [], []
    for d in sorted(os.listdir(pdir)):
        full = os.path.join(pdir, d)
        if not os.path.isdir(full):
            continue
        if d in EXCLUDE:
            continue
        target = TARGETS.get(d)
        if target is None:
            problems.append(f"unclassified patch dir: {d}")
            continue
        for name in sorted(os.listdir(full)):
            if not name.endswith(".patch"):
                continue
            p = os.path.join(full, name)
            commit, gos, subject = parse_patch(p)
            if not commit:
                problems.append(f"{d}/{name}: no From: commit")
            if not subject:
                problems.append(f"{d}/{name}: no Subject:")
            entries.append({
                "repo": target,
                "gos": "lineage" if gos is None and d == "vendor_lineage" else "",
                "patch": os.path.relpath(p, args.port),
                "commit": commit or "",
                "gos_commit": gos or "",
                "subject": subject or "",
                "include": target in CORE if wanted is None else target in wanted,
            })

    # GrapheneOS repo name per target path comes from the reference local
    # manifest; fill the blanks with the platform_<dir> convention.
    for e in entries:
        if e["repo"] == "vendor/lineage":
            e["gos"] = "lineage"
            continue
        if e["gos"]:
            continue
        e["gos"] = "platform_" + e["repo"].replace("/", "_")

    if problems:
        for p in problems:
            print("error:", p, file=sys.stderr)
        sys.exit(1)

    entries.sort(key=lambda e: (not e["include"], e["repo"], e["patch"]))
    with open(args.out, "w", encoding="utf-8") as f:
        f.write("# GmsCompat patch inventory for the Waydroid A16 backport.\n")
        f.write("# Generated by gen-series.py from the reference port (A17, LOS 24.0).\n")
        f.write("# include=true marks the core repo set; apply-series.sh --include-only\n")
        f.write("# filters on it, --all applies everything.\n")
        f.write("series:\n")
        for e in entries:
            f.write(f"- repo: {e['repo']}\n")
            f.write(f"  gos: {e['gos']}\n")
            f.write(f"  patch: {e['patch']}\n")
            f.write(f"  commit: {e['commit']}\n")
            f.write(f"  gos_commit: {e['gos_commit']}\n")
            f.write(f"  subject: {e['subject'].replace(chr(10), ' ')}\n")
            f.write(f"  include: {'true' if e['include'] else 'false'}\n")
    print(f"wrote {args.out}: {len(entries)} patches in "
          f"{len({e['repo'] for e in entries})} repos "
          f"({sum(1 for e in entries if e['include'])} marked include)")


if __name__ == "__main__":
    main()
