#!/usr/bin/env python3
"""gos-play-mirror.py - what GrapheneOS actually ships for sandboxed Play.

GrapheneOS distributes the *official Google-signed* Play apps through its own
app repository (apps.grapheneos.org), next to its own first-party apps.  This
tool reads that repository's metadata and answers the questions a port needs:

  * which package is it, who is the source (Google / GrapheneOS / Mirror)
  * which variant matches a given Android API level and CPU ABI
  * what signing certificates the repository expects (sha256)
  * what the package depends on (`staticDeps`) - notably that Play services
    and the Play Store require `app.grapheneos.gmscompat >= 1000`

The metadata format is GrapheneOS's own "sjson": one JSON object followed by a
raw Ed25519 signature.  This tool reads the JSON and prints the signature
length; it does NOT verify it (that needs the repo public key, which lives in
the AppStore source, not in this repository).

usage:
  gos-play-mirror.py                       # table for the interesting packages
  gos-play-mirror.py --api 33 --abi arm64-v8a   # what fits Android 13 arm64
  gos-play-mirror.py --local APK [--metadata FILE]
  gos-play-mirror.py --metadata FILE --json

Exit: 0 = data printed, 1 = metadata unreachable.
"""
import json
import sys
import urllib.request

METADATA_URL = 'https://apps.grapheneos.org/metadata.1.0.sjson'
BASE_URL = 'https://apps.grapheneos.org'
PLAY_PACKAGES = ('com.google.android.gms', 'com.android.vending',
                 'com.google.android.gsf', 'app.grapheneos.gmscompat.config')


def fetch(url, timeout=60):
    req = urllib.request.Request(url, headers={'User-Agent': 'cheip-os-waydroid-research'})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def load_metadata(path=None):
    """Return (metadata_dict, signature_len). `path` skips the network."""
    raw = open(path, 'rb').read() if path else fetch(METADATA_URL)
    text = raw.decode('utf-8', 'replace')
    data, end = json.JSONDecoder().raw_decode(text)
    return data, len(raw) - end


def variant_fits(v, api, abi):
    """Does this variant run on an Android with this API level / ABI?"""
    mn, mx = v.get('minSdk'), v.get('maxSdk')
    if api is not None:
        if mn is not None and api < mn:
            return False
        if mx is not None and api > mx:
            return False
    abis = v.get('abis') or []
    if abi and abis and abi not in abis:
        return False
    return True


def print_table(md, sig_len, api=None, abi=None):
    print('metadata:        %s' % METADATA_URL)
    print('signature:       %d bytes after the JSON object (Ed25519, not checked here)'
          % sig_len)
    print('repository time: %s' % md.get('time'))
    print('packages:        %d' % len(md.get('packages', {})))
    print()
    for pkg in PLAY_PACKAGES:
        e = md['packages'].get(pkg)
        if not e:
            print('%s: not in the repository' % pkg)
            continue
        print('%s' % pkg)
        print('  source:        %s' % e.get('source'))
        print('  certificates:  %s' % ', '.join(e.get('signatures', [])))
        if e.get('staticDeps'):
            print('  staticDeps:    %s' % ', '.join(e['staticDeps']))
        vs = e.get('variants') or {}
        if not vs:
            print('  variants:      (none published)')
            print()
            continue
        rows = sorted(vs.values(), key=lambda v: v.get('versionCode', 0), reverse=True)
        shown = [v for v in rows if variant_fits(v, api, abi)]
        print('  variants:      %d published, %d fit api=%s abi=%s'
              % (len(rows), len(shown), api, abi))
        for v in shown[:6]:
            print('    versionCode %-10s minSdk %-3s maxSdk %-4s %-32s %s'
                  % (v.get('versionCode'), v.get('minSdk'), v.get('maxSdk'),
                     v.get('versionName'), ','.join(v.get('abis') or ['java'])))
            sizes = v.get('apkSizes') or []
            print('        files: %d, base.apk %s bytes, br %s bytes'
                  % (len(v.get('apks') or []),
                     sizes[0] if sizes else '?',
                     (v.get('apkBrSizes') or ['?'])[0]))
        print()


def check_local(md, apk):
    """Match a local APK against the repository entry: package, versionCode,
    file hash. Returns 0 when everything lines up, 1 otherwise."""
    import hashlib
    import zipfile
    from importlib.machinery import SourceFileLoader
    import os
    here = os.path.dirname(os.path.abspath(__file__))
    ai = SourceFileLoader('apk_inspect', os.path.join(here, 'apk-inspect.py')).load_module()
    rec = ai.inspect(apk)
    pkg = rec['package']
    e = md['packages'].get(pkg)
    print('local file:   %s' % apk)
    print('package:      %s versionCode=%s' % (pkg, rec['versionCode']))
    print('sha256:       %s' % rec['sha256'])
    if not e:
        print('repository:   package not published by GrapheneOS - nothing to compare')
        return 1
    print('source:       %s' % e.get('source'))
    v = (e.get('variants') or {}).get(str(rec['versionCode']))
    if not v:
        print('repository:   versionCode %s is not a published variant' % rec['versionCode'])
        return 1
    files, hashes = v.get('apks') or [], v.get('apkHashes') or []
    name = 'base.apk'
    idx = files.index(name) if name in files else None
    ok = True
    if idx is not None and rec['sha256'] != hashes[idx]:
        print('MISMATCH:     hash differs from the repository (expected %s)' % hashes[idx])
        ok = False
    else:
        print('hash:         matches the repository entry for %s' % name)
    print('certificates: repository expects %s' % ', '.join(e.get('signatures', [])))
    if rec.get('leaf_cert_sha256_v2'):
        print('              apk leaf cert (v2) %s' % rec['leaf_cert_sha256_v2'])
        print('              NOTE: the repository "signatures" values are not the raw'
              ' certificate SHA-256;')
        print('                    compare them only against what the AppStore client'
              ' reports.')
    print('staticDeps:   %s' % (', '.join(e.get('staticDeps') or []) or '(none)'))
    return 0 if ok else 1


def main(argv):
    args = argv[1:]
    path = None
    api = abi = None
    apk = None
    as_json = '--json' in args
    i = 0
    while i < len(args):
        a = args[i]
        if a == '--metadata':
            path = args[i + 1]; i += 2
        elif a == '--api':
            api = int(args[i + 1]); i += 2
        elif a == '--abi':
            abi = args[i + 1]; i += 2
        elif a == '--local':
            apk = args[i + 1]; i += 2
        else:
            i += 1
    try:
        md, sig_len = load_metadata(path)
    except Exception as e:                                      # noqa: BLE001
        print('cannot read repository metadata: %s' % e, file=sys.stderr)
        return 1
    if as_json:
        print(json.dumps({'time': md.get('time'),
                          'signature_len': sig_len,
                          'packages': {p: md['packages'].get(p) for p in PLAY_PACKAGES}},
                         indent=1))
        return 0
    if apk:
        return check_local(md, apk)
    print_table(md, sig_len, api, abi)
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
