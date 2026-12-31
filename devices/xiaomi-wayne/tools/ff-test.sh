#!/bin/sh
# Vibration test for the Mi 6X (wayne) - parity tile 10.
#
# Run ON the phone as root (dynamic debug needs it):
#   SUDO_ASKPASS=/tmp/ask.sh sudo -A sh /tmp/ff-test.sh
# or straight as root:  sh ff-test.sh
#
# What it proves, in the kernel log rather than by feel:
#  - the haptics input device advertises force feedback (FF_RUMBLE and the
#    periodic waveforms that ff-memless adds),
#  - an FF_RUMBLE effect uploads and gets an effect id,
#  - the driver switches the motor on, handles its play IRQ for the whole
#    replay length and switches it off again.
#
# Two ioctl traps this script exists to avoid:
#  - EVIOCSFF is _IOW('E', 0x80, struct ff_effect); on arm64 sizeof is 48, so
#    the number is 0x40304580. The effect id inside the buffer MUST be -1 for a
#    new effect - with id 0 the kernel treats it as an update of a non-existent
#    effect and returns EINVAL.
#  - EVIOCRMFF takes the effect id as the ioctl ARGUMENT (an int), not as a
#    pointer to one.
set -u

EV=${EV:-/dev/input/event4}
DD=/sys/kernel/debug/dynamic_debug/control

echo "== force-feedback capabilities (bits 80,81,88,89,90,96 = FF_RUMBLE,"
echo "   FF_PERIODIC, FF_SQUARE, FF_TRIANGLE, FF_SINE, FF_GAIN)"
cat /sys/class/input/input4/capabilities/ff

if [ -w "$DD" ]; then
	echo 'module qcom_spmi_haptics +p' > "$DD" && echo "dyn_debug: enabled for qcom_spmi_haptics"
else
	echo "dyn_debug: NOT writable - run as root to see the play path in dmesg"
fi

echo "== playing FF_RUMBLE (1000 ms, magnitudes 0xc000) on $EV"
python3 - "$EV" <<'PY'
import fcntl, os, struct, sys, time
EVIOCSFF = 0x40304580          # _IOW('E', 0x80, struct ff_effect), sizeof = 48
EVIOCRMFF = 0x40044581         # _IOW('E', 0x81, int)
FF_RUMBLE = 0x50
EV_FF = 0x15
eff = bytearray(48)
struct.pack_into("<H", eff, 0, FF_RUMBLE)   # type
struct.pack_into("<h", eff, 2, -1)          # id = -1 -> allocate a new effect
struct.pack_into("<H", eff, 10, 1000)       # replay.length = 1000 ms
struct.pack_into("<H", eff, 16, 0xC000)     # strong_magnitude
struct.pack_into("<H", eff, 18, 0xC000)     # weak_magnitude
fd = os.open(sys.argv[1], os.O_RDWR)
try:
    fcntl.ioctl(fd, EVIOCSFF, eff, True)    # mutable buffer: id written back at offset 2
    eid = struct.unpack_from("<h", eff, 2)[0]
    print("upload: effect id =", eid)
    if eid < 0:
        sys.exit("upload failed")
    def ev(t, c, v):
        os.write(fd, struct.pack("qqHHi", 0, 0, t, c, v))
    ev(EV_FF, eid, 1); print("play: EV_FF value=1")
    time.sleep(1.0)
    ev(EV_FF, eid, 0); print("play: EV_FF value=0")
    fcntl.ioctl(fd, EVIOCRMFF, eid)
    print("erase: effect", eid, "erased")
finally:
    os.close(fd)
PY
rc=$?
echo "python rc=$rc"
sleep 1

echo "== kernel log (haptics / input ff)"
dmesg | grep -i -E 'haptic|rumbl|play' | tail -20

[ -w "$DD" ] && echo 'module qcom_spmi_haptics -p' > "$DD"
exit $rc
