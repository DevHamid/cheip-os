#!/usr/bin/env python3
"""inject-play-layer.py - build the cheip-os Waydroid system image that carries
the sandboxed-Play layer, and the OTA channel files that deliver it.

Owner decision (2026-12-20): no Waydroid fork.  The modified image is built in
this repository's CI from the *stock* VANILLA image, and published as a release
asset next to the OTA JSON that cheip-helper reads.  The vendor image keeps
coming from ota.waydro.id; only the system image is ours.

What the layer is, and what it is not
-------------------------------------
The image carries the official Google-signed Play APKs (the ones GrapheneOS
mirrors) and a one-shot installer.  Two placements:

  user-app    (default)  APKs go to /system/etc/cheip-play/<package>/, a path
                         the package manager never scans, and an init service
                         installs them into /data/app after boot with
                         `pm install-create/write/commit`.  Result: ordinary
                         apps, no privileged permissions, nothing pre-granted
                         by the image.  This is GrapheneOS's model.
  system-app             APKs go to /system/app/<package>/.  No priv-app
                         allowlist is written and nothing privileged is
                         granted, but the apps are system apps (uninstallable
                         only for updates, exempt from some restrictions).

Neither placement makes Play *work* on its own: the compatibility layer
(GmsCompat) is framework code inside framework.jar/libcore/linker plus a
platform-signed helper app, i.e. a LineageOS source build, not files that can
be dropped into a stock image.  This tool builds the delivery vehicle and the
sandbox-correct placement; the source-build lane is tracked separately.  See
docs/waydroid-sandboxed-play.md, section 5.

Pipeline
--------
  channel JSON -> pick build -> download zip -> verify sha256 -> extract
  system.img -> grow the ext4 -> inject payload -> e2fsck -fn -> repack zip
  -> sha256 -> OTA JSON -> offline verification report

`--out` holds exactly what gets published: the CHEIP zip, VANILLA.json and (on a
passing build) build.json, which names the zip.  The stock zip is downloaded
there only long enough to unpack it and is then deleted, so a `out/*.zip` glob
can never pick up the unmodified 912 MB image.

usage:
  # build from the stock channel, deliver as an OTA channel we host
  inject-play-layer.py --channel-url https://ota.waydro.id/system/lineage/waydroid_arm64/VANILLA.json \
      --pick newest --layer play-layer --place user-app --grow-mb 768 \
      --out out --url-prefix https://github.com/OWNER/REPO/releases/download/TAG

  # build from a zip already on disk (CI cache, or the pinned 2021 image)
  inject-play-layer.py --src lineage-20.0-...-system.zip --layer play-layer --out out

  # verify a built zip offline (no phone, no root)
  inject-play-layer.py --verify out/lineage-20.0-CHEIP-waydroid_arm64-system.zip

Needs e2fsprogs (mke2fs/debugfs/resize2fs/e2fsck) on PATH; nothing else.
Exit: 0 = built and verified, 1 = a check failed, 2 = usage.
"""
import hashlib
import json
import os
import shutil
import subprocess
import sys
import zipfile
from importlib.machinery import SourceFileLoader

HERE = os.path.dirname(os.path.abspath(__file__))
MEMBER = 'system.img'
SELINUX_FILE = 'u:object_r:system_file:s0'

INSTALL_RC = """\
# cheip-os: install the sandboxed Play layer shipped in /system/etc/cheip-play
# as ordinary user apps.  Nothing here is a system app; see docs/waydroid-sandboxed-play.md.
service cheip_play_install /system/bin/sh /system/etc/cheip-play/install.sh
    class late_start
    user root
    group root system
    oneshot
    disabled

on property:sys.boot_completed=1
    start cheip_play_install
"""

INSTALL_SH = r"""#!/system/bin/sh
# Install the Play layer carried inside the system image as ordinary apps.
# Runs once per boot from init; skips packages that are already installed.
D=/system/etc/cheip-play
L=/data/local/tmp/cheip-play-install.log
echo "cheip-play: start" >> $L
i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ $i -lt 180 ]; do
    sleep 5; i=$((i+1))
done
for dir in $D/*; do
    [ -d "$dir" ] || continue
    pkg=${dir##*/}
    if pm list packages 2>/dev/null | grep -qx "package:$pkg"; then
        echo "cheip-play: $pkg already installed" >> $L
        continue
    fi
    n=$(ls "$dir" | wc -l)
    echo "cheip-play: installing $pkg ($n apk)" >> $L
    s=$(pm install-create -r 2>/dev/null | sed -n 's/^Success: created install session \[\([0-9]*\)\].*/\1/p')
    if [ -z "$s" ]; then echo "cheip-play: no session for $pkg" >> $L; continue; fi
    for f in "$dir"/*; do
        pm install-write -S "$(stat -c %s "$f")" "$s" "${f##*/}" "$f" >> $L 2>&1
    done
    pm install-commit "$s" >> $L 2>&1
done
echo "cheip-play: done" >> $L
"""


# --------------------------------------------------------------------------- #
# small shell helpers
# --------------------------------------------------------------------------- #
def run(cmd, check=True, capture=True):
    p = subprocess.run(cmd, stdout=subprocess.PIPE if capture else None,
                       stderr=subprocess.STDOUT if capture else None)
    out = (p.stdout or b'').decode('utf-8', 'replace')
    if check and p.returncode != 0:
        raise SystemExit('%s failed (%d):\n%s' % (' '.join(cmd), p.returncode, out[-4000:]))
    return p.returncode, out


def sha256_file(path, chunk=1 << 22):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        while True:
            b = f.read(chunk)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def need_tool(name):
    if not shutil.which(name):
        raise SystemExit('%s is missing: install e2fsprogs (apt-get install -y e2fsprogs)' % name)


# --------------------------------------------------------------------------- #
# stage 1: get the stock image
# --------------------------------------------------------------------------- #
def pick_build(channel_url, pick='newest', timeout=60):
    """Read the OTA channel and return (filename, url, sha256, size, datetime)."""
    import urllib.request
    req = urllib.request.Request(channel_url, headers={'User-Agent': 'cheip-os-waydroid-build'})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        doc = json.load(r)
    entries = doc.get('response') or []
    if not entries:
        raise SystemExit('%s has no builds' % channel_url)
    e = entries[0] if pick == 'newest' else entries[-1]
    return e['filename'], e['url'], e['id'], e.get('size'), e.get('datetime')


def download(url, dest, want_sha=None, chunk=1 << 20):
    """Download with a progress line and a sha256 check; resume is not needed."""
    import urllib.request
    tmp = dest + '.part'
    h = hashlib.sha256()
    got = 0
    req = urllib.request.Request(url, headers={'User-Agent': 'cheip-os-waydroid-build'})
    with urllib.request.urlopen(req, timeout=120) as r, open(tmp, 'wb') as f:
        total = int(r.headers.get('Content-Length') or 0)
        while True:
            b = r.read(chunk)
            if not b:
                break
            f.write(b)
            h.update(b)
            got += len(b)
            if total and got % (64 << 20) < chunk:
                print('  .. %d/%d MiB' % (got >> 20, total >> 20))
    if want_sha and h.hexdigest() != want_sha:
        os.unlink(tmp)
        raise SystemExit('sha256 mismatch for %s: got %s want %s'
                         % (url, h.hexdigest(), want_sha))
    os.replace(tmp, dest)
    return got, h.hexdigest()


def extract_member(zip_path, dest):
    with zipfile.ZipFile(zip_path) as z:
        names = z.namelist()
        if names != [MEMBER]:
            print('warning: %s holds %s; cheip-helper expects exactly %s'
                  % (zip_path, names, MEMBER), file=sys.stderr)
        if MEMBER not in names:
            raise SystemExit('%s has no %s member' % (zip_path, MEMBER))
        with z.open(MEMBER) as src, open(dest, 'wb') as out:
            shutil.copyfileobj(src, out, 1 << 22)
    return os.path.getsize(dest)


# --------------------------------------------------------------------------- #
# stage 2: ext4 surgery
# --------------------------------------------------------------------------- #
def grow(img, need_bytes):
    """Append zero blocks and let resize2fs extend the filesystem into them."""
    extra = max(need_bytes, 64 << 20)
    extra = ((extra + (16 << 20) - 1) // (16 << 20)) * (16 << 20)
    before = os.path.getsize(img)
    with open(img, 'ab') as f:
        f.truncate(before + extra)
    rc, out = run(['resize2fs', img], check=False)
    if rc != 0:
        raise SystemExit('resize2fs failed:\n%s' % out[-2000:])
    print('  grew %s: %.0f MB -> %.0f MB (%s)'
          % (os.path.basename(img), before / 1e6, os.path.getsize(img) / 1e6,
             out.strip().splitlines()[-1] if out.strip() else 'ok'))
    return os.path.getsize(img)


def debugfs(img, commands, allow_exists=True):
    """Run debugfs commands in one batch; return the combined output."""
    script = img + '.debugfs'
    with open(script, 'w') as f:
        f.write('\n'.join(commands) + '\n')
    rc, out = run(['debugfs', '-w', '-f', script, img], check=False)
    os.unlink(script)
    bad = [ln for ln in out.splitlines()
           if ('error' in ln.lower() or 'not found' in ln.lower()
               or 'No space' in ln or 'Permission denied' in ln)
           and not (allow_exists and 'File exists' in ln)]
    if rc != 0 or bad:
        raise SystemExit('debugfs failed on %s:\n%s' % (img, '\n'.join(bad[:20]) or out[-2000:]))
    return out


def mkdir_p(img, path):
    """Create every missing component of `path` (already-existing ones are fine)."""
    parts = [p for p in path.strip('/').split('/') if p]
    cur = ''
    cmds = []
    for p in parts:
        cur += '/' + p
        cmds.append('mkdir %s' % cur)
    return cmds


def inject(img, layer_dir, place, extra_mb=0):
    """Copy the Play layer into the image at the path the placement dictates."""
    layer = json.load(open(os.path.join(layer_dir, 'layer.json')))
    base = '/system/app' if place == 'system-app' else '/system/etc/cheip-play'
    cmds, placed, total = [], [], 0
    for pkg, rec in sorted(layer['packages'].items()):
        dest = '%s/%s' % (base, pkg)
        cmds += mkdir_p(img, dest)
        cmds.append('sif %s mode 040755' % dest)
        cmds.append('ea_set %s security.selinux %s' % (dest, SELINUX_FILE))
        for f in rec['files']:
            src = os.path.join(layer_dir, pkg, f['name'])
            if not os.path.exists(src):
                raise SystemExit('layer file missing: %s' % src)
            if sha256_file(src) != f['sha256']:
                raise SystemExit('layer file changed on disk: %s' % src)
            target = '%s/%s' % (dest, f['name'])
            cmds.append('write %s %s' % (src, target))
            cmds.append('sif %s mode 0100644' % target)
            cmds.append('sif %s uid 0' % target)
            cmds.append('sif %s gid 0' % target)
            cmds.append('ea_set %s security.selinux %s' % (target, SELINUX_FILE))
            total += f['size']
            placed.append((pkg, f['name'], f['size']))
    if place == 'user-app':
        for name, body in (('install.sh', INSTALL_SH), ('init.rc', INSTALL_RC)):
            staged = img + '.' + name
            with open(staged, 'w') as f:
                f.write(body)
            mode = '0100755' if name == 'install.sh' else '0100644'
            cmds.append('write %s %s/%s' % (staged, base, name))
            cmds.append('sif %s/%s mode %s' % (base, name, mode))
            cmds.append('ea_set %s/%s security.selinux %s' % (base, name, SELINUX_FILE))
        cmds += mkdir_p(img, '/system/etc/init')
        cmds.append('write %s /system/etc/init/cheip-play.rc' % (img + '.init.rc'))
        cmds.append('sif /system/etc/init/cheip-play.rc mode 0100644')
        cmds.append('ea_set /system/etc/init/cheip-play.rc security.selinux %s' % SELINUX_FILE)
    debugfs(img, cmds)
    for name in ('install.sh', 'init.rc'):
        p = img + '.' + name
        if os.path.exists(p):
            os.unlink(p)
    print('  injected %d apk file(s), %.1f MB into %s (%s)'
          % (len(placed), total / 1e6, base, place))
    return placed


def fsck(img, fix=False):
    cmd = ['e2fsck', '-f', '-y' if fix else '-n', img]
    rc, out = run(cmd, check=False)
    # 0 = clean, 1 = errors corrected (with -y) / errors found (with -n)
    ok = rc == 0
    if fix:
        ok = rc in (0, 1)
    if not ok:
        raise SystemExit('e2fsck reports problems (rc=%d):\n%s' % (rc, out[-2000:]))
    return rc, out


# --------------------------------------------------------------------------- #
# stage 3: repack and publish metadata
# --------------------------------------------------------------------------- #
def repack(img, out_zip, level=6):
    with zipfile.ZipFile(out_zip, 'w', zipfile.ZIP_DEFLATED, compresslevel=level) as z:
        z.write(img, MEMBER)
    size = os.path.getsize(out_zip)
    if size > (2 << 30):
        raise SystemExit('%s is %.2f GiB - GitHub release assets are capped at 2 GiB'
                         % (out_zip, size / (1 << 30)))
    return size


def write_ota(out_zip, url, version, variant, dest):
    oj = SourceFileLoader('ota_json', os.path.join(HERE, 'ota-json.py')).load_module()
    rc = oj.build({'--kind': 'system', '--variant': variant, '--version': version,
                   '--zip': out_zip, '--url': url, '--out': dest})
    return rc


# --------------------------------------------------------------------------- #
# verification (offline, no phone, no root)
# --------------------------------------------------------------------------- #
def ext4_read(img, path):
    """Read one path out of the image and say *why* when it failed.

    Returns (kind, payload):
      'ok'       the path was read, payload is the reader's stdout
      'missing'  the image parsed and the path is not in it
      'error'    the image itself could not be parsed (not ext4, truncated, ...)

    The distinction matters: collapsing both failures to '' turned an image our
    reader never understood into "0 entries, invariant holds".
    """
    ei = os.path.join(HERE, 'ext4img.py')
    rc, out = run([sys.executable, ei, img, path], check=False)
    if rc == 0:
        return 'ok', out
    if 'no such path:' in out:
        return 'missing', out
    return 'error', out


def ext4_report(img):
    """Read the image back with our own ext4 reader (no root, no e2fsprogs)."""
    return {key: ext4_read(img, path) for key, path in (
        ('build_prop', '/system/build.prop'),
        ('priv_app', '/system/priv-app'),
        ('app', '/system/app'),
        ('permissions', '/system/etc/permissions'),
        ('cheip_play', '/system/etc/cheip-play'),
        ('init', '/system/etc/init'))}


def verify(out_zip, layer_dir=None, place=None):
    ok = True
    with zipfile.ZipFile(out_zip) as z:
        names = z.namelist()
        info = z.getinfo(MEMBER) if MEMBER in names else None
    print('zip:        %s' % out_zip)
    print('members:    %s' % names)
    if names != [MEMBER]:
        print('  FAIL: cheip-helper expects exactly one member named %s' % MEMBER)
        ok = False
    print('zip sha256: %s' % sha256_file(out_zip))
    print('zip size:   %d bytes (%.1f MB)  (GitHub asset cap: 2048 MiB)'
          % (os.path.getsize(out_zip), os.path.getsize(out_zip) / 1e6))
    if info:
        print('system.img: %d bytes uncompressed' % info.file_size)
    tmp = out_zip + '.verify.img'
    extract_member(out_zip, tmp)
    try:
        rc, out = fsck(tmp, fix=False)
        print('e2fsck -fn: clean (rc=%d)' % rc)
        rep = ext4_report(tmp)

        # An image our reader cannot parse is a FAILURE, never an empty directory:
        # 'error' means ext4img.py gave up (not ext4, truncated, bad superblock),
        # and reporting "0 entries / invariant holds" for that is a false PASS.
        for key, (kind, msg) in sorted(rep.items()):
            if kind == 'error':
                last = (msg.strip().splitlines() or ['no output'])[-1]
                print('  FAIL: %s: the image could not be read (%s)' % (key, last))
                ok = False
        for key in ('build_prop', 'priv_app', 'app'):
            if rep[key][0] == 'missing':
                print('  FAIL: %s is not in the image' % key)
                ok = False

        def text(key):
            return rep[key][1] if rep[key][0] == 'ok' else ''

        def entries(key):
            return [p for p in text(key).split() if p]

        sdk = [ln.strip() for ln in text('build_prop').splitlines()
               if 'ro.build.version.sdk=' in ln or 'ro.build.type=' in ln]
        for line in sdk:
            print('  %s' % line)
        if rep['build_prop'][0] == 'ok' and not [ln for ln in sdk
                                                 if 'ro.build.version.sdk=' in ln]:
            print('  FAIL: /system/build.prop carries no ro.build.version.sdk')
            ok = False

        priv, app = entries('priv_app'), entries('app')
        print('  /system/priv-app: %d entries, /system/app: %d entries'
              % (len(priv), len(app)))
        if rep['priv_app'][0] == 'ok' and not priv:
            print('  FAIL: /system/priv-app is empty - not a Waydroid system image')
            ok = False

        allow = []
        allow_files = [n for n in entries('permissions') if n.endswith('.xml')]
        for name in allow_files:
            kind, body = ext4_read(tmp, '/system/etc/permissions/' + name)
            if kind == 'error':
                print('  FAIL: /system/etc/permissions/%s could not be read' % name)
                ok = False
            elif kind == 'ok' and 'google' in body.lower():
                allow.append(name)
        if [p for p in priv if 'google' in p]:
            print('  FAIL: Google packages are privileged: %s' % priv)
            ok = False
        elif allow:
            print('  FAIL: a privapp allowlist names a Google package: %s' % allow)
            ok = False
        elif rep['priv_app'][0] == 'ok' and rep['permissions'][0] == 'ok':
            print('  sandbox invariant: no Google package in /system/priv-app and'
                  ' none in the %d allowlist file(s) read' % len(allow_files))
        else:
            print('  sandbox invariant: NOT CHECKED (priv-app: %s, permissions: %s)'
                  % (rep['priv_app'][0], rep['permissions'][0]))

        print('  /system/app:        %s' % (', '.join(app) or '(empty)'))
        payload = entries('cheip_play')
        print('  payload dir:        %s' % (', '.join(payload) or '(none)'))
        expected = []
        if layer_dir:
            layer = json.load(open(os.path.join(layer_dir, 'layer.json')))
            expected = sorted(layer['packages'])
            for pkg, rec in sorted(layer['packages'].items()):
                print('  layer %s versionCode %s: %d file(s), %.1f MB'
                      % (pkg, rec['versionCode'], len(rec['files']), rec['bytes'] / 1e6))
            if not expected:
                print('  FAIL: %s/layer.json lists no packages' % layer_dir)
                ok = False

        missing = []
        if place == 'user-app':
            if rep['cheip_play'][0] != 'ok':
                print('  FAIL: /system/etc/cheip-play is %s in the image'
                      % rep['cheip_play'][0])
                ok = False
            elif not payload:
                print('  FAIL: no payload directory in the image')
                ok = False
            if [p for p in app if 'google' in p]:
                print('  FAIL: user-app placement must not put Play in /system/app')
                ok = False
            if 'cheip-play.rc' not in text('init'):
                print('  FAIL: /system/etc/init/cheip-play.rc missing')
                ok = False
            else:
                print('  installer:          /system/etc/init/cheip-play.rc + install.sh')
            missing = [p for p in expected if p not in payload]
        elif place == 'system-app':
            missing = [p for p in expected if p not in app]
            if payload:
                print('  FAIL: system-app placement must not carry a payload dir: %s'
                      % payload)
                ok = False
        if missing:
            print('  FAIL: layer package(s) absent from the %s placement: %s'
                  % (place, missing))
            ok = False
        elif place and expected:
            print('  placement:          %s, all %d layer package(s) in place'
                  % (place, len(expected)))
    finally:
        os.unlink(tmp)
    print('VERDICT: %s' % ('PASS' if ok else 'FAIL'))
    return 0 if ok else 1


# --------------------------------------------------------------------------- #
def main(argv):
    a = {}
    i = 1
    with_value = {'--src', '--channel-url', '--pick', '--layer', '--place',
                  '--grow-mb', '--out', '--url', '--url-prefix', '--verify',
                  '--variant', '--version', '--zip-level'}
    while i < len(argv):
        if argv[i] in with_value and i + 1 < len(argv):
            a[argv[i]] = argv[i + 1]
            i += 2
        else:
            i += 1
    if '--verify' in a:
        return verify(a['--verify'], a.get('--layer'), a.get('--place'))
    if '--layer' not in a or '--out' not in a:
        print(__doc__)
        return 2
    place = a.get('--place', 'user-app')
    if place not in ('user-app', 'system-app'):
        print('--place must be user-app or system-app', file=sys.stderr)
        return 2
    for tool in ('resize2fs', 'debugfs', 'e2fsck'):
        need_tool(tool)

    out_dir = a['--out']
    os.makedirs(out_dir, exist_ok=True)
    layer_mb = 0
    layer = json.load(open(os.path.join(a['--layer'], 'layer.json')))
    for rec in layer['packages'].values():
        layer_mb += rec['bytes'] / 1e6
    print('layer:      %d package(s), %.1f MB' % (len(layer['packages']), layer_mb))

    # 1. source image
    downloaded = False
    if '--src' in a:
        src_zip = a['--src']
        print('source:     %s (local)' % src_zip)
        version = a.get('--version', '20.0')
    else:
        channel = a.get('--channel-url')
        if not channel:
            print(__doc__)
            return 2
        name, url, sha, size, _ = pick_build(channel, a.get('--pick', 'newest'))
        print('source:     %s (%s bytes) from %s' % (name, size, channel))
        src_zip = os.path.join(out_dir, name)
        download(url, src_zip, sha)
        version = name.split('-')[1]
        downloaded = True
    src_name = os.path.basename(src_zip)

    img = os.path.join(out_dir, MEMBER)
    if os.path.exists(img):
        os.unlink(img)
    n = extract_member(src_zip, img)
    print('extracted:  %s, %.0f MB' % (MEMBER, n / 1e6))
    if downloaded:
        # `--out` is the publish directory: the unmodified stock zip must not sit
        # next to the CHEIP zip, or a `out/*.zip` glob publishes the wrong image.
        os.unlink(src_zip)
        print('dropped:    %s (stock source, not an artifact)' % src_name)

    # 2. ext4 surgery
    print('grow:')
    grow(img, int((layer_mb + int(a.get('--grow-mb', '0'))) * 1e6) + (64 << 20))
    print('inject:')
    inject(img, a['--layer'], place)
    print('fsck:')
    fsck(img, fix=True)
    rc, _ = fsck(img, fix=False)
    print('  clean after injection (rc=%d)' % rc)

    # 3. repack + OTA JSON
    base = src_name.replace('-VANILLA-', '-CHEIP-')
    if base == src_name:
        base = src_name.replace('.zip', '-CHEIP.zip')
    out_zip = os.path.join(out_dir, base)
    size = repack(img, out_zip, int(a.get('--zip-level', '6')))
    print('repacked:   %s (%.1f MB, sha256 %s)'
          % (base, size / 1e6, sha256_file(out_zip)[:16]))
    url = a.get('--url') or 'https://example.invalid/' + base
    if '--url-prefix' in a:
        url = a['--url-prefix'].rstrip('/') + '/' + base
    json_path = os.path.join(out_dir, 'VANILLA.json')
    write_ota(out_zip, url, version, a.get('--variant', 'CHEIP'), json_path)
    os.unlink(img)                       # 1.9 GB of scratch we no longer need
    print()
    rc = verify(out_zip, a['--layer'], place)
    if rc == 0:
        # build.json is the only thing CI needs to name the artifact: it removes
        # the `ls out/*.zip` glob that could pick up a second zip.
        manifest = os.path.join(out_dir, 'build.json')
        with open(manifest, 'w') as f:
            json.dump({'zip': os.path.abspath(out_zip), 'filename': base,
                       'sha256': sha256_file(out_zip), 'size': size,
                       'ota_json': os.path.abspath(json_path), 'place': place,
                       'source': src_name, 'url': url},
                      f, indent=1, sort_keys=True)
            f.write('\n')
        print('manifest:   %s' % manifest)
    return rc


if __name__ == '__main__':
    sys.exit(main(sys.argv))
