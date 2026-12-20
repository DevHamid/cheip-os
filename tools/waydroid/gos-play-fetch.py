#!/usr/bin/env python3
"""gos-play-fetch.py - download the sandboxed-Play layer GrapheneOS publishes.

GrapheneOS ships the *official, unmodified, Google-signed* Play apps from its
own app repository, in the version range that its compatibility layer supports.
The repository layout is:

    https://apps.grapheneos.org/packages/<package>/<versionCode>/<file>

where the file names and their SHA-256 digests come from the repository
metadata (`https://apps.grapheneos.org/metadata.1.0.sjson`).  This tool picks
the newest variant of each package that fits a given Android API level and CPU
ABI, downloads every file of that variant (base APK plus its config/module
splits), checks each digest against the metadata, and writes:

    <out>/<package>/<file>            the APKs, unmodified
    <out>/layer.json                  manifest: package, versionCode, hashes

The layer is what a Waydroid image build injects; see inject-play-layer.py.
Nothing here modifies or re-signs an APK - that would defeat the whole design.

usage:
  gos-play-fetch.py --out play-layer --api 33 --abi arm64-v8a
  gos-play-fetch.py --out play-layer --api 33 --abi arm64-v8a --packages gms
  gos-play-fetch.py --out play-layer --api 33 --dry-run

Exit: 0 = layer complete and hash-verified, 1 = a package has no variant or a
digest mismatched, 2 = usage.
"""
import hashlib
import json
import os
import sys
import urllib.request

METADATA_URL = 'https://apps.grapheneos.org/metadata.1.0.sjson'
PACKAGE_URL = 'https://apps.grapheneos.org/packages/%s/%s/%s'

# What a sandboxed-Play device needs. `app.grapheneos.gmscompat` itself is NOT
# here: it is a platform app (framework patches + platform-signed helper), it
# cannot be installed like this.  `gmscompat.config` is the per-module flag set
# that the layer's Play packages expect to find installed.
PLAY_PACKAGES = [
    ('gms', 'com.google.android.gms'),
    ('vending', 'com.android.vending'),
    ('gsf', 'com.google.android.gsf'),
    ('gmscompat-config', 'app.grapheneos.gmscompat.config'),
]


def fetch(url, timeout=120):
    req = urllib.request.Request(url, headers={'User-Agent': 'cheip-os-waydroid-build'})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def load_metadata(path=None):
    raw = open(path, 'rb').read() if path else fetch(METADATA_URL)
    text = raw.decode('utf-8', 'replace')
    data, end = json.JSONDecoder().raw_decode(text)
    return data, len(raw) - end


def variant_fits(v, api, abi):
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


def pick(md, pkg, api, abi):
    """Newest variant of `pkg` that fits (api, abi). Returns (versionCode, v)."""
    e = md['packages'].get(pkg)
    if not e:
        return None, None
    best = None
    for key, v in (e.get('variants') or {}).items():
        if not variant_fits(v, api, abi):
            continue
        if best is None or v.get('versionCode', 0) > best[1].get('versionCode', 0):
            best = (key, v)
    return best if best else (None, None)


def download_package(md, pkg, key, v, out, dry_run=False):
    """Download every file of one variant and verify its digest."""
    files = v.get('apks') or []
    hashes = v.get('apkHashes') or []
    sizes = v.get('apkSizes') or []
    if len(files) != len(hashes):
        print('  ERROR: metadata has %d files but %d hashes for %s'
              % (len(files), len(hashes), pkg), file=sys.stderr)
        return None
    dest = os.path.join(out, pkg)
    if not dry_run:
        os.makedirs(dest, exist_ok=True)
    total = 0
    written = []
    for name, want, size in zip(files, hashes, sizes + [None] * len(files)):
        url = PACKAGE_URL % (pkg, key, name)
        target = os.path.join(dest, name)
        if dry_run:
            print('    %-42s %10s bytes' % (name, size))
            written.append({'name': name, 'sha256': want, 'size': size, 'url': url})
            total += size or 0
            continue
        blob = fetch(url)
        got = hashlib.sha256(blob).hexdigest()
        if got != want:
            print('  ERROR: %s %s digest %s != metadata %s'
                  % (pkg, name, got[:16], want[:16]), file=sys.stderr)
            return None
        with open(target, 'wb') as f:
            f.write(blob)
        written.append({'name': name, 'sha256': got, 'size': len(blob), 'url': url})
        total += len(blob)
    return {'package': pkg, 'versionCode': v.get('versionCode'),
            'versionName': v.get('versionName'), 'minSdk': v.get('minSdk'),
            'maxSdk': v.get('maxSdk'), 'abis': v.get('abis') or ['java'],
            'files': written, 'bytes': total}


def main(argv):
    args, flags = {}, set()
    i = 1
    with_value = {'--out', '--api', '--abi', '--packages', '--metadata'}
    while i < len(argv):
        a = argv[i]
        if a in with_value and i + 1 < len(argv):
            args[a] = argv[i + 1]
            i += 2
        elif a in ('--dry-run',):
            flags.add(a)
            i += 1
        else:
            i += 1
    if '--out' not in args:
        print(__doc__)
        return 2
    api = int(args['--api']) if '--api' in args else 33
    abi = args.get('--abi', 'arm64-v8a')
    wanted = args['--packages'].split(',') if '--packages' in args else None
    dry = '--dry-run' in flags

    md, sig_len = load_metadata(args.get('--metadata'))
    print('repository:  %s (%d bytes of Ed25519 signature after the JSON)'
          % (METADATA_URL, sig_len))
    print('target:      api=%d abi=%s' % (api, abi))
    print('layer dir:   %s%s' % (args['--out'], '  (dry run)' if dry else ''))

    layer = {'api': api, 'abi': abi, 'metadataUrl': METADATA_URL,
             'metadataTime': md.get('time'), 'packages': {}}
    rc = 0
    for short, pkg in PLAY_PACKAGES:
        if wanted and short not in wanted and pkg not in wanted:
            continue
        key, v = pick(md, pkg, api, abi)
        if not v:
            print('\n%s: NO VARIANT fits api=%d abi=%s' % (pkg, api, abi))
            rc = 1
            continue
        print('\n%s  versionCode %s (%s), minSdk %s'
              % (pkg, key, v.get('versionName'), v.get('minSdk')))
        rec = download_package(md, pkg, key, v, args['--out'], dry)
        if rec is None:
            rc = 1
            continue
        layer['packages'][pkg] = rec
        print('  %d file(s), %.1f MB, all digests match the repository'
              % (len(rec['files']), rec['bytes'] / 1e6))

    if dry:
        return rc
    out_json = os.path.join(args['--out'], 'layer.json')
    with open(out_json, 'w') as f:
        json.dump(layer, f, indent=1, sort_keys=True)
        f.write('\n')
    print('\nwrote %s (%d packages)' % (out_json, len(layer['packages'])))
    return rc


if __name__ == '__main__':
    sys.exit(main(sys.argv))
