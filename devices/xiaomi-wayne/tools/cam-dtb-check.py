#!/usr/bin/env python3
"""Offline checks on a wayne boot.img for the camera stack (card t_45f80fdb).

Confirms, without a phone, that a built/published boot image really carries the
camss + cci + sensor-driver stack and the camera board DT:

  1. kernel Image (gzip inside the Android boot image) has the imx376/imx486
     OF match strings
  2. the appended DTB has camss + cci okay, three CSIPHY endpoints, and the
     three sensor nodes with their rails, clocks, reset GPIOs and endpoints
  3. the embedded IKCONFIG has the camera symbols =y

usage: cam-dtb-check.py <boot.img | Image.gz-dtb | .dtb> [--kernel <Image>]

Exit status 0 only when every check passes.
"""
import gzip
import struct
import sys
import zlib


def read_android_boot(path):
    d = open(path, 'rb').read()
    if d[:8] != b'ANDROID!':
        return None, d
    ksize = struct.unpack_from('<I', d, 8)[0]
    # the kernel inside a wayne boot.img is gzip-compressed at page offset 0x800
    page = 4096
    kernel_gz = d[page:page + ((ksize + page - 1) // page) * page]
    return kernel_gz, None


def split_gz_dtb(data):
    """Return (kernel_bytes, dtb_bytes) from Image.gz-dtb or a raw boot.img blob."""
    dec = zlib.decompressobj(16 + zlib.MAX_WBITS)
    kernel = dec.decompress(data)
    tail = dec.unused_data
    i = tail.find(b'\xd0\x0d\xfe\xed')
    if i < 0:
        raise SystemExit('no appended DTB found')
    return kernel, tail[i:]


def parse_dtb(dtb):
    (magic, tot, off_struct, off_str, _rsv, _v, _l, _c, _ss, _sz) = struct.unpack('>10I', dtb[:40])
    assert magic == 0xd00dfeed, 'not a DTB'
    strings = dtb[off_str:]

    def s(off):
        end = strings.find(b'\0', off)
        return strings[off:end if end != -1 else len(strings)].decode('ascii', 'replace')

    pos, path, props = off_struct, [], {}
    while pos < tot:
        tok = struct.unpack('>I', dtb[pos:pos + 4])[0]
        pos += 4
        if tok == 1:
            end = dtb.find(b'\0', pos)
            path.append(dtb[pos:end].decode('ascii', 'replace'))
            pos = (end + 4) & ~3
        elif tok == 2:
            path.pop()
        elif tok == 3:
            ln, no = struct.unpack('>II', dtb[pos:pos + 8])
            pos += 8
            props.setdefault('/'.join(path), {})[s(no)] = dtb[pos:pos + ln]
            pos = (pos + ln + 3) & ~3
        elif tok == 4:
            pass
        elif tok == 9:
            break
        else:
            break
    return props


def u32s(v):
    return [struct.unpack('>I', v[i:i + 4])[0] for i in range(0, len(v), 4)] if v else []


def ikconfig(kernel):
    i = kernel.find(b'IKCFG_ST')
    j = kernel.find(b'IKCFG_ED', i)
    raw = zlib.decompress(kernel[i + 8:j], 16 + zlib.MAX_WBITS)
    return raw.decode('utf-8', 'replace')


def main(argv):
    if len(argv) < 2:
        raise SystemExit(__doc__)
    gz, raw = read_android_boot(argv[1])
    blob = gz if gz is not None else raw
    kernel, dtb = split_gz_dtb(blob)
    props = parse_dtb(dtb)
    ph = {struct.unpack('>I', ps['phandle'])[0]: n
          for n, ps in props.items() if 'phandle' in ps}

    fails = []

    def ok(cond, msg):
        print(('PASS ' if cond else 'FAIL ') + msg)
        if not cond:
            fails.append(msg)

    for s in (b'sony,imx376', b'sony,imx486'):
        ok(kernel.count(s) >= 1, f'kernel Image has OF match string {s.decode()}')

    camss = next((n for n in props if n.endswith('camss@ca00020')), None)
    cci = next((n for n in props if n.endswith('cci@ca0c000')), None)
    ok(bool(camss), 'DTB has camss@ca00020')
    ok(bool(cci), 'DTB has cci@ca0c000')
    if camss:
        st = props[camss].get('status', b'').rstrip(b'\0').decode()
        ok(st == 'okay', f'camss status = {st!r}')
        ok('vdda-supply' in props[camss] and 'vdd_sec-supply' in props[camss],
           'camss has vdda-supply and vdd_sec-supply')
        ports = [n for n in props
                 if n.startswith(camss + '/ports/port@') and n.count('/') == camss.count('/') + 2]
        ok(len(ports) == 3, f'camss has 3 CSIPHY ports (found {len(ports)})')
        for p in sorted(ports):
            ep = [n for n in props if n.startswith(p + '/endpoint')]
            ok(bool(ep) and len(u32s(props[ep[0]].get('data-lanes'))) == 4,
               f'{p.split("/")[-1]} endpoint has 4 data lanes')
    if cci:
        st = props[cci].get('status', b'').rstrip(b'\0').decode()
        ok(st == 'okay', f'cci status = {st!r}')

    sensors = {}
    for n in sorted(props):
        if '/camera@' in n and not n.endswith('/endpoint') and not n.endswith('/port'):
            ps = props[n]
            sensors[n] = ps
            comp = ps.get('compatible', b'').rstrip(b'\0').decode()
            need = ('clocks', 'clock-frequency', 'reset-gpios', 'vana-supply',
                    'vcore-supply', 'vio-supply')
            missing = [k for k in need if k not in ps]
            ep = [x for x in props if x.startswith(n + '/port')]
            ok(not missing or missing == ['clock-frequency'],
               f'{n.split("/")[-1]} @{n.split("/")[-2]} ({comp}) props present; missing={missing or "none"}')
            ok(bool(ep), f'{n.split("/")[-1]} @{n.split("/")[-2]} has an endpoint')
            for e in ep:
                ok('link-frequencies' in props[e], f'{n.split("/")[-1]} endpoint has link-frequencies')
    ok(len(sensors) == 3, f'DTB has 3 sensor nodes (found {len(sensors)})')

    # rail wiring must match the vendor board file (regulator node names carry
    # the -regulator suffix in the DTS)
    want = {
        '/soc@0/cci@ca0c000/i2c-bus@0/camera@1a': ('cam-imx376-avdd-regulator', 'cam-imx376-dvdd-regulator'),
        '/soc@0/cci@ca0c000/i2c-bus@1/camera@10': ('cam-imx486-avdd-regulator', 'cam-imx486-dvdd-regulator'),
        '/soc@0/cci@ca0c000/i2c-bus@1/camera@1a': ('cam-imx376-avdd-regulator', 'cam-imx376-dvdd-regulator'),
    }
    for node, (va, vd) in want.items():
        if node not in props:
            ok(False, f'DTB has {node}')
            continue
        ps = props[node]
        a = ph.get(u32s(ps.get('vana-supply'))[0], '').split('/')[-1]
        d = ph.get(u32s(ps.get('vcore-supply'))[0], '').split('/')[-1]
        ok(a == va and d == vd, f'{node.split("/")[-2]}/{node.split("/")[-1]} rails: vana={a} vcore={d}')

    cfg = ikconfig(kernel)
    for sym in ('VIDEO_QCOM_CAMSS', 'I2C_QCOM_CCI', 'VIDEO_IMX376', 'VIDEO_IMX486',
                'V4L2_FWNODE', 'V4L2_CCI_I2C', 'MEDIA_CONTROLLER',
                'VIDEO_V4L2_SUBDEV_API', 'VIDEOBUF2_DMA_SG'):
        ok(f'CONFIG_{sym}=y' in cfg, f'IKCONFIG CONFIG_{sym}=y')

    print()
    if fails:
        print(f'{len(fails)} check(s) FAILED')
        return 1
    print('all checks passed')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
