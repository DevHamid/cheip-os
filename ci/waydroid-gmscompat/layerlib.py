"""Static analysis of a GmsCompat layer overlay tree (shared by the CLIs).

The layer is a per-repo file tree produced by make-layer.sh: <repo>/<path> for
every file it owns plus layer-manifest.tsv. Nothing in here builds anything.
It answers questions that a build would otherwise answer hours later, at the
cost of a full sync:

  * index      - which classes/interfaces does the layer define?
  * unresolved - which GrapheneOS-namespace symbols do the layer's own files
                 reference but nothing in the layer defines?  Every one of those
                 is a compile error in frameworks/base, so the layer would never
                 reach the point of being bootable.
  * closure    - fetch those missing GrapheneOS files from the release tag the
                 layer was derived from, so the layer is symbol-complete.

Namespaces that count as "GrapheneOS-only" (no LineageOS or AOSP repo provides
them, so an unresolved import cannot be excused as "the base has it"):
    android.ext.*                      GOS settings / contact scopes
    com.android.internal.gmscompat*    the A13 compat implementation itself
    com.android.internal.grapheneos*   GOS platform extensions
    app.grapheneos.*                   the GCA (GmsCompat app) protocol
"""

import os
import re
import urllib.error
import urllib.request

GOS_NAMESPACES = (
    "android.ext.",
    "com.android.internal.gmscompat",
    "com.android.internal.grapheneos",
    "app.grapheneos",
)
GOS_NS_RE = re.compile(r"^(?:" + "|".join(re.escape(n) for n in GOS_NAMESPACES) + r")")

# Where GrapheneOS keeps framework sources inside platform_frameworks_base.
# Tried in order when closing a dependency.
FRAMEWORK_ROOTS = (
    "core/java",
    "location/java",
    "telephony/java",
    "media/java",
    "services/core/java",
    "apex/jobscheduler/framework/java",
)

SOURCE_SUFFIXES = (".java", ".kt", ".aidl")

_TYPE_RE = re.compile(
    r"^\s*(?:public\s+|final\s+|abstract\s+|static\s+|sealed\s+|strictfp\s+|partial\s+)*"
    r"(?:class|interface|enum|@interface|object|record)\s+(\w+)",
    re.M,
)
_KT_TOPLEVEL_RE = re.compile(
    r"^\s*(?:public\s+|internal\s+|private\s+)?(?:inline\s+|suspend\s+|operator\s+)*"
    r"(?:fun|val|var)\s+(?:<[^>]+>\s*)?(?:[\w.]+\.)?(\w+)",
    re.M,
)
_AIDL_DECL_RE = re.compile(r"^\s*(?:parcelable|interface|union|enum)\s+(\w+)", re.M)
_PACKAGE_RE = re.compile(r"^\s*package\s+([\w.]+)", re.M)
_IMPORT_RE = re.compile(r"^\s*import\s+(?:static\s+)?([\w.]+)", re.M)


def iter_sources(layer):
    for root, _dirs, files in os.walk(layer):
        for f in files:
            if f.endswith(SOURCE_SUFFIXES):
                yield os.path.join(root, f)


def parse_source(path):
    """Return (package, set(type names), set(kotlin top-level fun/val names))."""
    try:
        text = open(path, encoding="utf-8", errors="replace").read()
    except OSError:
        return None, set(), set()
    pkg = _PACKAGE_RE.search(text)
    pkg = pkg.group(1) if pkg else ""
    types = set(_TYPE_RE.findall(text)) | set(_AIDL_DECL_RE.findall(text))
    kt = set()
    if path.endswith(".kt"):
        kt = set(_KT_TOPLEVEL_RE.findall(text))
    return pkg, types, kt


class Index:
    """What the layer defines: fully-qualified type -> file, plus kotlin symbols."""

    def __init__(self, layer):
        self.layer = layer
        self.types = {}
        self.kt_toplevel = {}
        self.packages = set()
        self.files = 0
        for path in iter_sources(layer):
            pkg, types, kt = parse_source(path)
            if pkg is None:
                continue
            self.files += 1
            if pkg:
                self.packages.add(pkg)
            for t in types:
                self.types.setdefault(f"{pkg}.{t}" if pkg else t, path)
            for k in kt:
                self.kt_toplevel.setdefault(f"{pkg}.{k}" if pkg else k, path)

    def resolve(self, symbol):
        """Resolve an import target, tolerating nested classes and static members.

        `a.b.C.D` may be a nested class or a static field of `a.b.C`; try the
        longest prefix that the layer defines a type for. Falls back to Kotlin
        top-level declarations, which are imported the same way.
        """
        parts = symbol.split(".")
        for i in range(len(parts), 0, -1):
            cand = ".".join(parts[:i])
            if cand in self.types:
                return self.types[cand]
        return self.kt_toplevel.get(symbol)

    def unresolved(self):
        """GrapheneOS-namespace imports that nothing in the layer defines.

        Returns {symbol: sorted list of files importing it}.
        """
        missing = {}
        for path in iter_sources(self.layer):
            try:
                text = open(path, encoding="utf-8", errors="replace").read()
            except OSError:
                continue
            for symbol in _IMPORT_RE.findall(text):
                if not GOS_NS_RE.match(symbol):
                    continue
                if self.resolve(symbol) is not None:
                    continue
                missing.setdefault(symbol, set()).add(os.path.relpath(path, self.layer))
        return {k: sorted(v) for k, v in sorted(missing.items())}


def split_symbol(symbol):
    """`android.ext.settings.GnssConstants.PSDS_DISABLED` -> ('android.ext.settings', 'GnssConstants').

    An import can name a nested type or a static member, so the split point is
    ambiguous. Prefer the longest prefix whose next component looks like a type
    name - at least one lowercase letter, which excludes ALL_CAPS constants such
    as `GRAPHENEOS_PROXY` and `PACKAGE_GMS_CORE`. Falls back to the first
    capitalised component so an unusual name still yields a usable path.
    """
    parts = symbol.split(".")
    fallback = (None, None)
    for i in range(len(parts) - 1, 0, -1):
        name = parts[i]
        if not name[:1].isupper():
            continue
        pkg = ".".join(parts[:i])
        if fallback == (None, None):
            fallback = (pkg, name)
        if any(c.islower() for c in name):
            return pkg, name
    return fallback


def _http(url, timeout=60):
    req = urllib.request.Request(url, headers={"User-Agent": "cheip-os-gmscompat-audit"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def fetch_framework_file(pkg, name, tag, repo="GrapheneOS/platform_frameworks_base"):
    """Fetch <name> from GrapheneOS frameworks/base at <tag>.

    Returns (relative path inside frameworks/base, bytes) or (None, None).
    """
    suffix = pkg.replace(".", "/") + "/" + name
    for root in FRAMEWORK_ROOTS:
        for ext in SOURCE_SUFFIXES:
            rel = f"{root}/{suffix}{ext}"
            url = f"https://raw.githubusercontent.com/{repo}/{tag}/{rel}"
            try:
                return rel, _http(url)
            except urllib.error.HTTPError as e:
                if e.code == 404:
                    continue
                raise
    return None, None
