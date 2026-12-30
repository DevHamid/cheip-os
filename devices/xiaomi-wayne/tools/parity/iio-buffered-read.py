#!/usr/bin/env python3
# iio-buffered-read.py - read one buffered IIO device on wayne (sdm660, ADSP-backed qcom-smgr-*).
#
# parity-check.sh lines 249-263 read in_accel_x_raw / in_anglvel_x_raw / in_magn_x_raw /
# in_proximity.  Those files do not exist on these devices (only <chan>_scale,
# <chan>_sampling_frequency and scan_elements/*), so the script reports FAIL even though the
# hardware is present.  This is the read path it needs: enable channels, stream from
# /dev/iio:deviceN with O_NONBLOCK, decode per scan_elements/<chan>_type, then disable.
#
# usage: sudo python3 iio-buffered-read.py <device-name> <chan-prefix> [samples]
#        e.g. iio-buffered-read.py qcom-smgr-accel in_accel 10
# Prints: DEVICE <name> <chan> n=<k> mean=... min=... max=... scale=... type=...
# Exits 0 on success, 2 when the device/channel is absent, 3 when no sample arrived.
import fcntl
import glob
import json
import os
import re
import struct
import sys
import time

IIO = "/sys/bus/iio/devices"


def find_device(name):
    for d in sorted(glob.glob(os.path.join(IIO, "iio:device*"))):
        try:
            with open(os.path.join(d, "name")) as f:
                if f.read().strip() == name:
                    return d
        except OSError:
            continue
    return None


def rd(path, default=None):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return default


def wr(path, val):
    with open(path, "w") as f:
        f.write(str(val))


def parse_type(t):
    # e.g. le:s16/16>>0, le:s32/32>>0, le:u32/64>>0, le:u16/16>>0
    m = re.match(r"^(le|be):([su])(\d+)/(\d+)>>(\d+)$", t.strip())
    if not m:
        raise ValueError("unparsable IIO type %r" % t)
    endian, sign, bits, storage, shift = m.groups()
    return {
        "fmt": ("<" if endian == "le" else ">") + ("i" if sign == "s" else "I"),
        "bytes": int(storage) // 8,
        "shift": int(shift),
        "bits": int(bits),
    }


def main():
    if len(sys.argv) < 3:
        print("usage: %s <device-name> <chan-prefix> [samples]" % sys.argv[0])
        return 2
    name, prefix = sys.argv[1], sys.argv[2]
    want = int(sys.argv[3]) if len(sys.argv) > 3 else 10
    dev = find_device(name)
    if dev is None:
        print("ABSENT device %s" % name)
        return 2
    chans = sorted(set(glob.glob(os.path.join(dev, "scan_elements", prefix + "_en"))
                       + glob.glob(os.path.join(dev, "scan_elements", prefix + "_*_en"))))
    chans = [c for c in chans if not c.endswith("in_timestamp_en")]
    if not chans:
        print("ABSENT channel %s* on %s" % (prefix, dev))
        return 2
    fields = []  # (label, index, type-info, scale, offset)
    # scale/offset live on the CHANNEL TYPE (in_accel_scale), not on each axis.
    sc = float(rd(os.path.join(dev, prefix + "_scale"), "1"))
    off = float(rd(os.path.join(dev, prefix + "_offset"), "0"))
    for en in chans:
        chan = os.path.basename(en)[:-3]            # strip _en -> in_accel_x / in_proximity
        idx = int(rd(os.path.join(dev, "scan_elements", chan + "_index"), "-1"))
        ty = parse_type(rd(os.path.join(dev, "scan_elements", chan + "_type"), ""))
        fields.append((chan, idx, ty, sc, off))
    ts_idx = int(rd(os.path.join(dev, "scan_elements", "in_timestamp_index"), "-1"))
    if ts_idx >= 0:
        ts_ty = parse_type(rd(os.path.join(dev, "scan_elements", "in_timestamp_type"), "le:u32/32>>0"))
        fields.append(("in_timestamp", ts_idx, ts_ty, 1.0, 0.0))
    fields.sort(key=lambda f: f[1])
    # IIO scan layout: offsets are cumulative in index order, but a wide field (the 8-byte
    # timestamp) is placed on its natural alignment, which leaves the 4-byte hole this driver
    # pads: accel/gyro/mag = 3 x s32 + 4 B pad + 8 B ts = 24 B, prox = u32 + 4 B pad + ts = 16 B.
    # Verified on the wire: six 24-byte reads of iio:device5 give x,y,z,0,ts_lo,ts_hi per record.
    layout = []
    pos = 0
    for f in fields:
        width = f[2]["bytes"]
        if width > 4:
            pos = (pos + width - 1) // width * width
        layout.append((f[0], pos, f[2], f[3], f[4]))
        pos += width
    fields = layout
    sample_bytes = pos

    length = rd(os.path.join(dev, "buffer", "length"), "8")
    old_len = length
    sf = rd(os.path.join(dev, prefix + "_sampling_frequency"))
    old_sf = sf
    if sf is None or float(sf) <= 0:      # qcom-smgr defaults to 0 Hz = no stream
        sf = "20"
    enabled = []
    try:
        wr(os.path.join(dev, "buffer", "length"), max(int(length), 8))
        if sf is not None:
            wr(os.path.join(dev, prefix + "_sampling_frequency"), sf)
        for f in fields:
            if f[0] == "in_timestamp":
                continue
            wr(os.path.join(dev, "scan_elements", f[0] + "_en"), 1)
            enabled.append(f[0])
        wr(os.path.join(dev, "buffer", "enable"), 1)
        fd = os.open("/dev/" + os.path.basename(dev), os.O_RDONLY | os.O_NONBLOCK)  # char node, not the sysfs "dev" attribute
        fl = fcntl.fcntl(fd, fcntl.F_GETFL)
        fcntl.fcntl(fd, fcntl.F_SETFL, fl | os.O_NONBLOCK)
        samples = []
        deadline = time.time() + 8.0
        buf = b""
        while len(samples) < want and time.time() < deadline:
            try:
                buf += os.read(fd, sample_bytes * 16)
            except BlockingIOError:
                time.sleep(0.1)
                continue
            while len(buf) >= sample_bytes:
                chunk, buf = buf[:sample_bytes], buf[sample_bytes:]
                vals = {}
                for label, idx, ty, sc, off in fields:
                    raw = struct.unpack_from(ty["fmt"], chunk, idx)[0]
                    if ty["bits"] < ty["bytes"] * 8:
                        raw = (raw << (ty["bytes"] * 8 - ty["bits"])) >> (ty["bytes"] * 8 - ty["bits"])
                    vals[label] = raw * sc + off
                samples.append(vals)
        os.close(fd)
    finally:
        wr(os.path.join(dev, "buffer", "enable"), 0)
        for c in enabled:
            try:
                wr(os.path.join(dev, "scan_elements", c + "_en"), 0)
            except OSError:
                pass
        try:
            wr(os.path.join(dev, "buffer", "length"), old_len)
        except OSError:
            pass
        if old_sf is not None:            # leave the device as we found it
            try:
                wr(os.path.join(dev, prefix + "_sampling_frequency"), old_sf)
            except OSError:
                pass

    if not samples:
        print("NODATA %s %s (no sample within 8 s; check ADSP/sensor framework)" % (name, prefix))
        return 3
    axes = [f[0] for f in fields if f[0] != "in_timestamp"]
    mags = []
    for s in samples:
        mags.append(sum(s[a] ** 2 for a in axes) ** 0.5)
    mags.sort()
    mean = sum(mags) / len(mags)
    med = mags[len(mags) // 2]
    print("DEVICE %s %s n=%d axes=%s scale=%s mean=%.6f median=%.6f min=%.6f max=%.6f"
          % (name, prefix, len(samples), ",".join(axes),
             rd(os.path.join(dev, prefix + "_scale"), "?"), mean, med, mags[0], mags[-1]))
    print("SAMPLE " + json.dumps(samples[0], sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())
