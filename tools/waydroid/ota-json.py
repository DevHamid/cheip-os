#!/usr/bin/env python3
"""ota-json.py - build the OTA JSON that cheip-helper expects, for our own images.

cheip-helper does not use waydroid's own downloader. It fetches one JSON per
image kind and reads a single entry out of it:

    {"response": [{"url": ..., "id": <sha256 of the zip>, "filename": ...,
                   "size": ..., "version": ..., "romtype": ..., "datetime": ...}]}

then downloads `url`, checks its sha256 against `id`, unzips it into
/var/lib/waydroid/images and runs `waydroid init -f -i`.

That means an OTA channel we control is just *two static files*: a JSON and the
zip it points at. This tool writes the JSON and checks that the zip is one the
helper can actually use (a single system.img / vendor.img member).

usage:
  # from a local zip you are going to upload
  ota-json.py --kind system --variant CHEIP --version 20.0 \
      --zip lineage-20.0-CHEIP-waydroid_arm64-system.zip \
      --url https://example.org/lineage-20.0-CHEIP-waydroid_arm64-system.zip \
      --out VANILLA.json

  # verify an existing JSON's zip before publishing (downloads, hashes)
  ota-json.py --check VANILLA.json --member system.img

Exit: 0 = written/verified, 1 = mismatch, 2 = usage.
"""
import hashlib
import json
import os
import sys
import zipfile
import urllib.request


def sha256_file(path, chunk=1 << 20):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        while True:
            b = f.read(chunk)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def build(args):
    kind = args['--kind']
    member = 'system.img' if kind == 'system' else 'vendor.img'
    with zipfile.ZipFile(args['--zip']) as z:
        names = z.namelist()
        if names != [member]:
            print('warning: %s holds %d members (%s); cheip-helper expects exactly %s'
                  % (args['--zip'], len(names), ', '.join(names[:4]), member),
                  file=sys.stderr)
    digest = sha256_file(args['--zip'])
    entry = {
        'datetime': int(os.environ.get('SOURCE_DATE_EPOCH', '0')) or
                    int(os.path.getmtime(args['--zip'])),
        'filename': os.path.basename(args['--zip']),
        'id': digest,
        'romtype': args['--variant'],
        'size': os.path.getsize(args['--zip']),
        'url': args['--url'],
        'version': args['--version'],
    }
    out = {'response': [entry]}
    text = json.dumps(out, indent=1)
    if args.get('--out'):
        with open(args['--out'], 'w') as f:
            f.write(text + '\n')
        print('wrote %s' % args['--out'])
    print(text)
    return 0


def check(path, want_member=None):
    with open(path) as f:
        doc = json.load(f)
    entries = doc.get('response') or []
    if not entries:
        print('%s has an empty response - cheip-helper would fail on it' % path)
        return 1
    entry = entries[0]          # what a fixed helper uses
    print('%s: %d entries, using the first: %s' % (path, len(entries), entry['filename']))
    print('  size: %d  sha256: %s' % (entry['size'], entry['id']))
    print('  url:  %s' % entry['url'])
    try:
        req = urllib.request.Request(entry['url'], headers={
            'User-Agent': 'cheip-os-waydroid-ota-check'})
        h = hashlib.sha256()
        total = 0
        with urllib.request.urlopen(req, timeout=120) as r:
            while True:
                b = r.read(1 << 20)
                if not b:
                    break
                h.update(b)
                total += len(b)
        print('  downloaded %d bytes, sha256 %s' % (total, h.hexdigest()))
        if total != entry['size'] or h.hexdigest() != entry['id']:
            print('  MISMATCH: the helper would reject this download')
            return 1
        print('  OK: size and sha256 match the entry')
    except Exception as e:                                       # noqa: BLE001
        print('  could not download: %s' % e)
        return 1
    if want_member:
        print('  note: member layout is checked at build time by --zip')
    return 0


def main(argv):
    args = {}
    i = 1
    flags = {'--kind', '--variant', '--version', '--zip', '--url', '--out', '--check'}
    while i < len(argv):
        a = argv[i]
        if a in flags and i + 1 < len(argv):
            args[a] = argv[i + 1]
            i += 2
        elif a == '--check' and i + 1 < len(argv):
            args[a] = argv[i + 1]
            i += 2
        else:
            i += 1
    if '--check' in args:
        return check(args['--check'], args.get('--member'))
    for need in ('--kind', '--variant', '--version', '--zip', '--url'):
        if need not in args:
            print(__doc__)
            return 2
    if args['--kind'] not in ('system', 'vendor'):
        print('--kind must be system or vendor', file=sys.stderr)
        return 2
    return build(args)


if __name__ == '__main__':
    sys.exit(main(sys.argv))
