#!/usr/bin/env python3
"""apk-inspect.py - read an APK without root, aapt or apksigner.

Prints the facts the sandboxed-Play work needs to check:
  * package name, versionCode, versionName, minSdk / targetSdk
  * signing certificate (SHA-256 of the certificate, i.e. what the platform
    checks when it compares signatures) from the APK signing block (v2/v3) and
    from META-INF/*.RSA|DSA|EC (v1)
  * every requested permission, split into "dangerous" / "signature" /
    "privileged" style groups by name, plus which ones are declared
    protectionLevel="signature|privileged" by the APK itself
  * native ABIs present under lib/
  * whether the package is `sharedUserId`-coupled to anything

usage:
  apk-inspect.py FILE.apk [FILE.apk ...] [--json]

No third-party modules. Everything is parsed straight out of the zip.
"""
import json
import hashlib
import struct
import sys
import zipfile

# ---- binary XML (AXML) -------------------------------------------------------

RES_STRING_POOL = 0x0001
RES_XML_START_ELEMENT = 0x0102
RES_XML_RESOURCE_MAP = 0x0180

A_NAME = 0x01010003
A_VERSION_CODE = 0x0101021B
A_VERSION_NAME = 0x0101021C
A_MIN_SDK = 0x0101020C
A_TARGET_SDK = 0x01010270
A_PROTECTION_LEVEL = 0x01010009
A_PERMISSION = 0x01010006
A_SHARED_USER_ID = 0x0101000B
A_DEBUGGABLE = 0x0101000F
A_EXTRACT_NATIVE_LIBS = 0x010104EA
A_COMPILE_SDK_VERSION = 0x01010572


def _strings(buf, off):
    typ, hsz, _size, count, _sc, flags, str_start, _ss = struct.unpack_from(
        '<HHIIIIII', buf, off)
    assert typ == RES_STRING_POOL, 'string pool expected'
    utf8 = bool(flags & 0x100)
    out = []
    offs = struct.unpack_from('<%dI' % count, buf, off + hsz)
    base = off + str_start
    for o in offs:
        p = base + o
        if utf8:
            p += 1 if not (buf[p] & 0x80) else 2          # utf16 length, unused
            n = buf[p]
            p += 1
            if n & 0x80:
                n = ((n & 0x7F) << 8) | buf[p]
                p += 1
            out.append(buf[p:p + n].decode('utf-8', 'replace'))
        else:
            n = struct.unpack_from('<H', buf, p)[0]
            p += 2
            if n & 0x8000:
                n = ((n & 0x7FFF) << 16) | struct.unpack_from('<H', buf, p)[0]
                p += 2
            out.append(buf[p:p + n * 2].decode('utf-16-le', 'replace'))
    return out


def parse_axml(buf):
    """Return (manifest_attrs, [requested permissions], [declared permissions],
    [uses-sdk attrs], [application attrs])."""
    strings, resmap = [], []
    manifest, uses_sdk, app = {}, {}, {}
    req, declared = [], []
    off = 8
    while off + 8 <= len(buf):
        typ, hsz, size = struct.unpack_from('<HHI', buf, off)
        if size == 0:
            break
        if typ == RES_STRING_POOL:
            strings = _strings(buf, off)
        elif typ == RES_XML_RESOURCE_MAP:
            n = (size - hsz) // 4
            resmap = list(struct.unpack_from('<%dI' % n, buf, off + hsz))
        elif typ == RES_XML_START_ELEMENT:
            ext = off + hsz
            _ns, name_idx, a_start, a_size, a_count = struct.unpack_from(
                '<IIHHH', buf, ext)
            tag = strings[name_idx] if name_idx < len(strings) else ''
            attrs = {}
            plain = {}
            for i in range(a_count):
                a = ext + a_start + i * a_size
                _ans, aname, araw, _vs, _r0, dtype, data = struct.unpack_from(
                    '<IIIHBBI', buf, a)
                key = resmap[aname] if aname < len(resmap) else None
                if dtype == 0x03 and data < len(strings):
                    val = strings[data]
                else:
                    val = data
                if key is not None:
                    attrs[key] = val
                # attributes without a resource id (package=, name= on some
                # manifests, tools:*) are addressed by their literal name
                if aname < len(strings):
                    plain[strings[aname]] = val
            if tag == 'manifest':
                manifest = attrs
                if A_NAME not in attrs and 'package' in plain:
                    manifest[A_NAME] = plain['package']
            elif tag == 'uses-sdk':
                uses_sdk = attrs
            elif tag == 'application':
                app = attrs
            elif tag == 'uses-permission' or tag == 'uses-permission-sdk-23':
                name = attrs.get(A_NAME) or plain.get('name')
                if name:
                    req.append(name)
            elif tag == 'permission':
                if A_NAME not in attrs and 'name' in plain:
                    attrs[A_NAME] = plain['name']
                declared.append(attrs)
        off += size
    return manifest, req, declared, uses_sdk, app


# ---- signing certificate ----------------------------------------------------

def _pkcs7_cert_der(blob):
    """Pull the first X.509 certificate out of a PKCS#7 SignedData blob.

    Minimal DER walk: ContentInfo -> [0] -> SignedData -> certificates [0].
    Good enough for Android's v1 signature block, which is a degenerate
    PKCS#7 with exactly one signer certificate.
    """
    def der_len(b, i):
        n = b[i]
        i += 1
        if n < 0x80:
            return n, i
        k = n & 0x7F
        return int.from_bytes(b[i:i + k], 'big'), i + k

    def tlv(b, i):
        tag = b[i]
        ln, j = der_len(b, i + 1)
        return tag, b[j:j + ln], j + ln

    # ContentInfo ::= SEQUENCE { contentType OID, content [0] EXPLICIT ANY }
    tag, ci, _ = tlv(blob, 0)
    assert tag == 0x30, 'not a SEQUENCE'
    tag, _oid, i = tlv(ci, 0)
    tag, explicit, _ = tlv(ci, i)              # [0]
    tag, sd, _ = tlv(explicit, 0)              # SignedData SEQUENCE
    tag, _ver, i = tlv(sd, 0)
    tag, _digests, i = tlv(sd, i)              # digestAlgorithms SET
    tag, _content, i = tlv(sd, i)              # encapContentInfo
    tag, certs, _ = tlv(sd, i)                 # [0] IMPLICIT certificates
    assert tag == 0xA0, 'no certificate set'
    tag, cert, _ = tlv(certs, 0)
    assert tag == 0x30, 'certificate is not a SEQUENCE'
    # re-encode with the SEQUENCE header so the hash is over the real cert
    ln = len(cert)
    hdr = bytes([0x30, ln]) if ln < 0x80 else (
        bytes([0x30, 0x82]) + ln.to_bytes(2, 'big'))
    return hdr + cert


def cert_sha256(der):
    return hashlib.sha256(der).hexdigest()


def _v2_leaf_cert_digest(path, want=0x7109871A):
    """SHA-256 of the leaf certificate inside the APK Signature Scheme v2/v3
    block. Layout: pair value = [u32 pair-id][signers seq]; signers seq ->
    signer seq -> [digests][certificates][attributes]; certificates[0] is the
    leaf certificate DER. Returns (digest_hex, error_string)."""
    def lp(b, i):
        ln = struct.unpack_from('<I', b, i)[0]
        if i + 4 + ln > len(b):
            raise ValueError('length-prefixed field overruns the block')
        return b[i + 4:i + 4 + ln], i + 4 + ln

    try:
        data = open(path, 'rb').read()
        eocd = data.rfind(b'PK\x05\x06')
        cd_off = struct.unpack_from('<I', data, eocd + 16)[0]
        if data[cd_off - 16:cd_off] != b'APK Sig Block 42':
            return None, 'no APK signing block'
        size = struct.unpack_from('<Q', data, cd_off - 24)[0]
        i, end = cd_off - 8 - size + 8, cd_off - 24
        while i + 12 <= end:
            ln, pid = struct.unpack_from('<QI', data, i)
            if pid == want:
                val = data[i + 8:i + 8 + ln]
                signers, _ = lp(val, 4)
                seq, _ = lp(signers, 0)
                _digests, j = lp(seq, 0)
                certs, j = lp(seq, j)
                leaf, _ = lp(certs, 0)
                return hashlib.sha256(leaf).hexdigest(), 'ok'
            i += 8 + ln
        return None, 'scheme v%d pair absent' % (2 if want == 0x7109871A else 3)
    except (OSError, struct.error, ValueError) as e:              # noqa: BLE001
        return None, str(e)


def apk_signatures(z, names):
    """Return list of (source, sha256) for every certificate we can reach."""
    out = []
    for n in names:
        if not (n.startswith('META-INF/') and
                n.upper().endswith(('.RSA', '.DSA', '.EC'))):
            continue
        try:
            der = _pkcs7_cert_der(z.read(n))
            out.append((n, cert_sha256(der)))
        except Exception as e:                                   # noqa: BLE001
            out.append((n, 'unparsable: %s' % e))
    # APK Signature Scheme v2/v3: signing block right before the central dir.
    # Layout (source.android.com/docs/core/architecture/apk-signing):
    #   [pairs][u64 size][magic "APK Sig Block 42"][central directory]
    # so the pairs region ends at cd_off-24 and starts at cd_off-8-size.
    try:
        data = open(z.filename, 'rb').read()
        eocd = data.rfind(b'PK\x05\x06')
        if eocd > 0:
            cd_off = struct.unpack_from('<I', data, eocd + 16)[0]
            if data[cd_off - 16:cd_off] == b'APK Sig Block 42':
                size = struct.unpack_from('<Q', data, cd_off - 24)[0]
                i = cd_off - 8 - size + 8          # skip the leading u64 size
                end = cd_off - 24
                while i + 12 <= end:
                    ln, pid = struct.unpack_from('<QI', data, i)
                    if ln < 4 or i + 8 + ln > end:
                        break
                    if pid in (0x7109871A, 0xF05368C0):          # v2, v3
                        out.append(('apk-signing-block v%d' % (
                            2 if pid == 0x7109871A else 3), ln))
                    i += 8 + ln
    except (OSError, struct.error):                              # noqa: BLE001
        pass
    return out


# ---- permission classification ---------------------------------------------

DANGEROUS = {
    'ACCESS_FINE_LOCATION', 'ACCESS_COARSE_LOCATION', 'ACCESS_BACKGROUND_LOCATION',
    'CAMERA', 'RECORD_AUDIO', 'READ_CONTACTS', 'WRITE_CONTACTS', 'READ_SMS',
    'SEND_SMS', 'READ_CALL_LOG', 'WRITE_CALL_LOG', 'CALL_PHONE', 'READ_PHONE_STATE',
    'READ_PHONE_NUMBERS', 'BODY_SENSORS', 'ACTIVITY_RECOGNITION',
    'READ_EXTERNAL_STORAGE', 'WRITE_EXTERNAL_STORAGE', 'READ_MEDIA_IMAGES',
    'READ_MEDIA_VIDEO', 'READ_MEDIA_AUDIO', 'POST_NOTIFICATIONS', 'BLUETOOTH_SCAN',
    'BLUETOOTH_CONNECT', 'BLUETOOTH_ADVERTISE', 'NEARBY_WIFI_DEVICES',
    'READ_CALENDAR', 'WRITE_CALENDAR', 'ANSWER_PHONE_CALLS', 'READ_MEDIA_VISUAL_USER_SELECTED',
}
PRIVILEGED_HINTS = (
    'INSTALL_PACKAGES', 'DELETE_PACKAGES', 'READ_PRIVILEGED_PHONE_STATE',
    'WRITE_SECURE_SETTINGS', 'MANAGE_USERS', 'INTERACT_ACROSS_USERS',
    'INTERACT_ACROSS_PROFILES', 'BIND_DEVICE_ADMIN', 'MODIFY_PHONE_STATE',
    'CAPTURE_AUDIO_OUTPUT', 'CAPTURE_VIDEO_OUTPUT', 'MANAGE_ACCOUNTS',
    'AUTHENTICATE_ACCOUNTS', 'SUBSCRIBED_FEEDS_READ', 'RECEIVE_EMERGENCY_BROADCAST',
    'MODIFY_NETWORK_ACCOUNTING', 'NETWORK_SETTINGS', 'PACKAGE_USAGE_STATS',
    'DUMP', 'READ_LOGS', 'WRITE_APN_SETTINGS', 'CHANGE_CONFIGURATION',
    'DEVICE_POWER', 'REBOOT', 'SET_ALWAYS_FINISH', 'STATUS_BAR',
)


def classify(perms, declared):
    """Split requested permissions into groups the platform treats differently."""
    sig_declared = {d.get(A_NAME) for d in declared
                    if isinstance(d.get(A_PROTECTION_LEVEL), int)
                    and d[A_PROTECTION_LEVEL] & 0x10}       # signature bit
    out = {'dangerous': [], 'privileged': [], 'signature_declared': [],
           'normal': []}
    for p in sorted(set(perms)):
        short = p.rsplit('.', 1)[-1]
        if short in DANGEROUS:
            out['dangerous'].append(p)
        elif short in PRIVILEGED_HINTS or 'PRIVILEGED' in p:
            out['privileged'].append(p)
        elif p in sig_declared:
            out['signature_declared'].append(p)
        else:
            out['normal'].append(p)
    return out


def inspect(path):
    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        man, req, declared, sdk, app = parse_axml(z.read('AndroidManifest.xml'))
        abis = sorted({n.split('/')[1] for n in names
                       if n.startswith('lib/') and n.count('/') >= 2})
        rec = {
            'file': path,
            'sha256': hashlib.sha256(open(path, 'rb').read()).hexdigest(),
            'size': len(open(path, 'rb').read()),
            'package': man.get(A_NAME),
            'versionCode': man.get(A_VERSION_CODE),
            'versionName': man.get(A_VERSION_NAME),
            'compileSdk': man.get(A_COMPILE_SDK_VERSION),
            'minSdk': sdk.get(A_MIN_SDK),
            'targetSdk': sdk.get(A_TARGET_SDK),
            'sharedUserId': man.get(A_SHARED_USER_ID),
            'debuggable': bool(app.get(A_DEBUGGABLE, 0)),
            'abis': abis,
            'split': 'split' in path or 'config.' in path,
            'certificates': apk_signatures(z, names),
            'leaf_cert_sha256_v2': _v2_leaf_cert_digest(path, 0x7109871A)[0],
            'leaf_cert_sha256_v3': _v2_leaf_cert_digest(path, 0xF05368C0)[0],
            'permissions': classify(req, declared),
            'permissions_count': len(set(req)),
        }
    return rec


def main(argv):
    files = [a for a in argv[1:] if not a.startswith('--')]
    as_json = '--json' in argv
    if not files:
        print(__doc__)
        return 2
    recs = [inspect(f) for f in files]
    if as_json:
        print(json.dumps(recs, indent=1))
        return 0
    for r in recs:
        print('file:        %s' % r['file'])
        print('sha256:      %s  (%d bytes)' % (r['sha256'], r['size']))
        print('package:     %s  versionCode=%s  versionName=%s' % (
            r['package'], r['versionCode'], r['versionName']))
        print('sdk:         min=%s target=%s compile=%s' % (
            r['minSdk'], r['targetSdk'], r['compileSdk']))
        print('sharedUserId:%s  debuggable=%s' % (r['sharedUserId'], r['debuggable']))
        print('abis:        %s' % (', '.join(r['abis']) or '(java only)'))
        print('certificates:')
        for src, val in r['certificates']:
            print('  %-28s %s' % (src, val))
        if r.get('leaf_cert_sha256_v2'):
            print('  leaf cert (v2 scheme)        sha256 %s'
                  % r['leaf_cert_sha256_v2'])
        p = r['permissions']
        print('permissions: %d requested' % r['permissions_count'])
        for k in ('dangerous', 'privileged', 'signature_declared'):
            if p[k]:
                print('  %-18s %d' % (k + ':', len(p[k])))
                for x in p[k]:
                    print('      %s' % x)
        print()
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
