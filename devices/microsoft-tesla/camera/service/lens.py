#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Start the lens chip, then reset the sensor's lens control once. In this order the lens
answers Linux's normal focus control; a reset before the chip runs does nothing."""
import os, sys, time
DATA = os.environ.get("LUMIA_CAM_DATA", "/var/lib/lumia-cam")	# from lumia-cam-import
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import ois

try:
    b = ois.Bus()
    with open(DATA + "/lens.bin", "rb") as f:
        ois.start(b, f.read(), None, lambda *a: None)
    b.wr(ois.SENSOR, 0x0D82, [3])
    b.wr(ois.SENSOR, 0x0D83, [1])
    time.sleep(0.02)
except (ois.Stop, OSError) as e:
    print("lens:", e, file=sys.stderr)
    sys.exit(1)

try:	# hold the picture still; focus works without it, too
    time.sleep(0.05)
    with open(DATA + "/steady") as f:
        ois.block(b, f.read())
except (ois.Stop, OSError, ValueError) as e:
    print("stabiliser:", e, file=sys.stderr)
