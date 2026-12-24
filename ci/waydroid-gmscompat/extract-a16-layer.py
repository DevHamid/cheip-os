#!/usr/bin/env python3
"""Derive the sandboxed-Play layer from GrapheneOS's own A16 source.

The reference A17 port tells us *which files* the layer touches (series.yaml).
GrapheneOS kept its A16 history as release tags (last A16 tag: 2026061600),
so for every touched file we can ask:
  - does GrapheneOS A16 have it, and does our LineageOS 23.2 tree?
  - if only GrapheneOS has it  -> NEW: copy the A16 file verbatim;
  - if both have it and differ -> MERGE: emit a diff (GOS A16 vs LOS 23.2);
  - if identical               -> SAME: the A17 patch is not needed at all;
  - if only our tree has it     -> A17_ONLY: the file appeared after A16, keep
    the A17 patch for those.

No Android tree and no clone is needed: both sides are fetched as raw files
(GrapheneOS tag vs LineageOS branch), so this runs on a free runner and even
on a small box.

Usage:
  extract-a16-layer.py [--repos frameworks/base,...] [--tag 2026061600]
                       [--base lineage-23.2] [--out DIR] [--jobs 12]

Outputs in --out (default ./a16-layer):
  report.tsv      repo, path, status, gos_bytes, los_bytes, patches
  diffs/<repo>/<path>.diff   for MERGE files
  copy-list.txt   NEW files: '<repo>\t<path>' (fetch GrapheneOS A16 to place them)
Exit: 0 always when fetches succeeded (the report is the result), 2 on bad input.
"""

import argparse
import concurrent.futures as cf
import os
import sys
import urllib.error
import urllib.request

RAW = "https://raw.githubusercontent.com/{owner}/{repo}/{ref}/{path}"


def _http_get(url, timeout=30, tries=5):
    """(status, body). 404 is final; 429/5xx and network errors back off and retry.

    The ancestor fetch hits android.googlesource.com for hundreds of files at
    once; without backoff it answers 429 and the caller misreads that as "no
    ancestor", which is the difference between a clean merge and a manual fix.
    """
    import time
    for attempt in range(tries):
        try:
            with urllib.request.urlopen(url, timeout=timeout) as r:
                return r.status, r.read()
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return 404, b""
            if e.code not in (429, 500, 502, 503, 504):
                return e.code, b""
        except Exception:
            pass
        time.sleep(min(2 ** attempt, 20))
    return 0, b""


def fetch(owner, repo, ref, path, timeout=30):
    """(status, bytes): status is an HTTP code, 0 on network failure."""
    url = RAW.format(owner=owner, repo=repo, ref=ref, path=path)
    return _http_get(url, timeout)


def fetch_aosp(repo, path, ref, timeout=30):
    """AOSP file at a tag: GitHub mirror first, android.googlesource.com after.

    The mirror carries only some repos/tags (no android-16.0.0_r1 for
    art/libcore), while googlesource has them all - but serves base64.
    A 429 from googlesource used to come back as "no ancestor"; _http_get
    backs off instead, and a non-404/empty answer is reported as such.
    """
    st, b = fetch("aosp-mirror", "platform_" + repo.replace("/", "_"), ref, path, timeout)
    if st == 200:
        return st, b
    import base64
    url = "https://android.googlesource.com/platform/%s/+/%s/%s?format=TEXT" % (repo, ref, path)
    st, raw = _http_get(url, timeout)
    if st == 200:
        return st, base64.b64decode(raw)
    return st, b""



def parse_series(path, wanted):
    """[(repo, patch)] in order for the wanted repos."""
    out, cur = [], None
    for line in open(path, encoding="utf-8"):
        s = line.rstrip("\n")
        if s.startswith("- repo:"):
            cur = {"repo": s.split(":", 1)[1].strip()}
        elif cur is not None and s.startswith("  patch:"):
            cur["patch"] = s.split(":", 1)[1].strip()
            if not wanted or cur["repo"] in wanted:
                out.append((cur["repo"], cur["patch"]))
    return out


def patch_paths(patch_file):
    """{path: binary} touched by a patch (b/ side)."""
    paths = {}
    for line in open(patch_file, encoding="utf-8", errors="replace"):
        if line.startswith("diff --git "):
            parts = line.split()
            if len(parts) >= 4:
                paths[parts[3][2:]] = False
        elif line.startswith("Binary files "):
            p = line.split()[-1]
            if p.startswith("b/"):
                paths[p[2:]] = True
    return paths


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--series", default="series.yaml")
    ap.add_argument("--port", default="/opt/data/cache/scratch/gmscompat-port")
    ap.add_argument("--repos", default="")
    ap.add_argument("--tag", default="2026061600", help="last GrapheneOS A16 release tag")
    ap.add_argument("--base", default="lineage-23.2")
    ap.add_argument("--out", default="a16-layer")
    ap.add_argument("--jobs", type=int, default=12)
    ap.add_argument("--materialize", default="", metavar="OUT",
                    help="write the merged layer tree to OUT (needs --aosp-ref)")
    ap.add_argument("--aosp-ref", default="android-16.0.0_r4",
                    help="AOSP tag used as the 3-way merge ancestor (the tag the A16 release was built on, from GrapheneOS/platform_manifest)")
    a = ap.parse_args()

    wanted = {r for r in a.repos.split(",") if r}
    entries = parse_series(a.series, wanted)
    if not entries:
        sys.exit("no series entries selected")

    # (repo, path) -> [patch names], and binary flag
    files, binary = {}, {}
    for repo, patch in entries:
        pf = os.path.join(a.port, patch)
        if not os.path.isfile(pf):
            print("missing patch:", pf, file=sys.stderr)
            continue
        for p, is_bin in patch_paths(pf).items():
            files.setdefault((repo, p), []).append(os.path.basename(patch))
            binary[(repo, p)] = binary.get((repo, p), False) or is_bin

    os.makedirs(os.path.join(a.out, "diffs"), exist_ok=True)
    if a.materialize:
        os.makedirs(a.materialize, exist_ok=True)
    gos_name = lambda repo: "platform_" + repo.replace("/", "_")
    los_name = lambda repo: "android_" + repo.replace("/", "_")

    def one(item):
        (repo, path) = item
        gs, gb = fetch("GrapheneOS", gos_name(repo), a.tag, path)
        ls, lb = fetch("LineageOS", los_name(repo), a.base, path)
        if gs == 0 or ls == 0:
            st = "FETCH_ERROR"
        elif gs == 404 and ls == 200:
            st = "A17_ONLY"
        elif gs == 200 and ls == 404:
            st = "NEW"
        elif gs == 200 and ls == 200:
            st = "SAME" if gb == lb else ("BINARY" if binary[(repo, path)] else "MERGE")
        else:
            st = "A17_ONLY"   # neither tree has it: it appeared with A17
        merged = ""
        if st == "MERGE" and a.materialize:
            # 3-way merge: ancestor = AOSP 16, ours = LineageOS, theirs = GrapheneOS A16.
            # Both sides' changes survive; overlapping hunks stay conflict-marked.
            as_, ab = fetch_aosp(repo, path, a.aosp_ref)
            if as_ != 200:
                merged = "NO_ANCESTOR"   # cannot merge safely: keep the diff for review
            else:
                import tempfile, subprocess
                d = tempfile.mkdtemp()
                fo, fb, ft = (os.path.join(d, n) for n in ("ours", "base", "theirs"))
                open(fo, "wb").write(lb); open(fb, "wb").write(ab); open(ft, "wb").write(gb)
                r = subprocess.run(["git", "merge-file", "-p", "--diff3", fo, fb, ft],
                                   capture_output=True)
                out = r.stdout
                dest = os.path.join(a.materialize, repo, path)
                os.makedirs(os.path.dirname(dest), exist_ok=True)
                open(dest, "wb").write(out)
                merged = ("CONFLICT" if r.returncode else "CLEAN_MERGE") + (
                    " (kept LOS: GOS did not change it)" if gb == ab else "")
                if gb == ab:
                    open(dest, "wb").write(lb)
                    merged = "TAKE_LOS"
                elif lb == ab:
                    open(dest, "wb").write(gb)
                    merged = "TAKE_GOS"
        elif st == "NEW" and a.materialize:
            dest = os.path.join(a.materialize, repo, path)
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            open(dest, "wb").write(gb)
            merged = "COPIED"
        if st == "MERGE":
            import difflib
            d = os.path.join(a.out, "diffs", repo, path + ".diff")
            os.makedirs(os.path.dirname(d), exist_ok=True)
            gl = gb.decode("utf-8", "replace").splitlines(keepends=True)
            ll = lb.decode("utf-8", "replace").splitlines(keepends=True)
            with open(d, "w") as f:
                f.writelines(difflib.unified_diff(ll, gl, fromfile="LOS/" + path,
                                                 tofile="GOS-A16/" + path))
        return (repo, path, st if not merged else st + ":" + merged,
                len(gb), len(lb), ";".join(files[item]))

    rows = []
    with cf.ThreadPoolExecutor(max_workers=a.jobs) as ex:
        for r in ex.map(one, sorted(files)):
            rows.append(r)
            if r[2] not in ("SAME",):
                print("%-14s %-9s %s" % (r[2], r[0], r[1]))

    with open(os.path.join(a.out, "report.tsv"), "w") as f:
        f.write("repo\tpath\tstatus\tgos_bytes\tlos_bytes\tpatches\n")
        for r in rows:
            f.write("\t".join(map(str, r)) + "\n")
    with open(os.path.join(a.out, "copy-list.txt"), "w") as f:
        for r in rows:
            if r[2] == "NEW":
                f.write("%s\t%s\n" % (r[0], r[1]))

    from collections import Counter
    c = Counter(r[2] for r in rows)
    print("---- %d files: %s" % (len(rows), ", ".join("%s=%d" % kv for kv in sorted(c.items()))))
    print("report:", os.path.join(a.out, "report.tsv"))


if __name__ == "__main__":
    main()
