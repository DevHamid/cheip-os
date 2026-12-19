#!/usr/bin/env python3
"""Rumble the haptic motor once, to prove FF_RUMBLE reaches the driver."""
import ctypes, fcntl, struct, sys, time, os

# _IOW('E', 0x80, struct ff_effect): the size encoded in the ioctl number
# must equal the kernel's sizeof(struct ff_effect) (48 on arm64), or the copy
# fails with EFAULT.  It is 48 because the union contains a pointer.
EVIOCSFF = (1 << 30) | (48 << 16) | (0x45 << 8) | 0x80
EV_FF = 0x15
FF_RUMBLE = 0x50
FF_CONSTANT = 0x52


class FFTrigger(ctypes.Structure):
    _fields_ = [("button", ctypes.c_uint16), ("interval", ctypes.c_uint16)]


class FFReplay(ctypes.Structure):
    _fields_ = [("length", ctypes.c_uint16), ("delay", ctypes.c_uint16)]


class FFEnvelope(ctypes.Structure):
    _fields_ = [
        ("attack_length", ctypes.c_uint16),
        ("attack_level", ctypes.c_uint16),
        ("fade_length", ctypes.c_uint16),
        ("fade_level", ctypes.c_uint16),
    ]


class FFRumble(ctypes.Structure):
    _fields_ = [("strong_magnitude", ctypes.c_uint16), ("weak_magnitude", ctypes.c_uint16)]


class FFConstant(ctypes.Structure):
    _fields_ = [("level", ctypes.c_int16), ("envelope", FFEnvelope)]


class FFPeriodic(ctypes.Structure):
    _fields_ = [
        ("waveform", ctypes.c_uint16), ("period", ctypes.c_uint16),
        ("magnitude", ctypes.c_int16), ("offset", ctypes.c_int16),
        ("phase", ctypes.c_uint16), ("envelope", FFEnvelope),
        ("custom_len", ctypes.c_uint32), ("custom_data", ctypes.c_void_p),
    ]


class FFCondition(ctypes.Structure):
    _fields_ = [("x", ctypes.c_int16)] * 1  # placeholder, unused


class FFUnion(ctypes.Union):
    _fields_ = [
        ("rumble", FFRumble),
        ("constant", FFConstant),
        ("periodic", FFPeriodic),
        ("_pad", ctypes.c_byte * 32),
    ]


class FFEffect(ctypes.Structure):
    _fields_ = [
        ("type", ctypes.c_uint16),
        ("id", ctypes.c_int16),
        ("direction", ctypes.c_uint16),
        ("trigger", FFTrigger),
        ("replay", FFReplay),
        ("u", FFUnion),
    ]


def main():
    dev = sys.argv[1] if len(sys.argv) > 1 else "/dev/input/event4"
    dur_ms = int(sys.argv[2]) if len(sys.argv) > 2 else 400
    fd = os.open(dev, os.O_RDWR)
    print("effect struct size:", ctypes.sizeof(FFEffect), "(kernel expects 48)")
    eff = FFEffect()
    eff.type = FF_RUMBLE
    eff.id = -1
    eff.direction = 0
    eff.replay.length = dur_ms
    eff.replay.delay = 0
    eff.u.rumble.strong_magnitude = 0x8000
    eff.u.rumble.weak_magnitude = 0x8000
    # the kernel writes the assigned id back into the buffer, so pass a
    # mutable one and ask ioctl for the modified copy
    buf = bytearray(eff)
    try:
        fcntl.ioctl(fd, EVIOCSFF, buf, True)
    except OSError as e:
        print("EVIOCSFF failed:", e)
        os.close(fd)
        return 1
    eid = struct.unpack_from("<h", buf, 2)[0]
    if eid < 0:
        print("EVIOCSFF did not assign an effect id (driver rejected the effect)")
        os.close(fd)
        return 1
    print("uploaded effect id:", eid)
    t = time.time()
    os.write(fd, struct.pack("llHHi", 0, 0, EV_FF, eid, 1))
    time.sleep(dur_ms / 1000.0 + 0.15)
    os.write(fd, struct.pack("llHHi", 0, 0, EV_FF, eid, 0))
    print("played %.0f ms" % ((time.time() - t) * 1000))
    os.close(fd)
    return 0


sys.exit(main())
