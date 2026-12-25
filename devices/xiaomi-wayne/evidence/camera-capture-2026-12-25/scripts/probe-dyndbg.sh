#!/bin/sh
# Enable dynamic debug on the camss VFE ISR for a few seconds and record the
# status bits that fire.  Read-only apart from the dynamic_debug flags.
mount -t debugfs none /sys/kernel/debug 2>/dev/null
D=/sys/kernel/debug/dynamic_debug/control
[ -e $D ] || { echo "no dynamic_debug support"; exit 1; }
echo "== camss dyn-debug sites"; grep -c 'camss' $D
echo "== path links"; media-ctl -d /dev/media0 -p 2>/dev/null | grep -E 'ENABLED' | grep -v IMMUTABLE
echo "== enabling"
echo 'file camss-vfe-4-8.c +p' > $D
echo 'file camss-vfe-gen1.c +p' > $D
echo 'file camss-video.c +p' > $D
echo 'file camss-csid.c +p' > $D
echo 'file camss-ispif.c +p' > $D
echo 'file camss-csiphy.c +p' > $D
echo "enabled: $(grep -c '=p' $D)"
dmesg -c > /tmp/cam/dmesg-pre-dbg.txt 2>&1 || true; echo "cleared ring buffer into /tmp/cam/dmesg-pre-dbg.txt"
echo "== capture 6 s"
timeout 6 v4l2-ctl -d /dev/video0 --set-fmt-video=width=4032,height=3016,pixelformat=pRAA \
	--stream-mmap=1 --stream-count=1 --stream-to=/tmp/cam/frame-dbg.raw > /tmp/cam/cap-dbg.txt 2>&1
echo "rc=$? ; frame bytes: $(wc -c < /tmp/cam/frame-dbg.raw 2>/dev/null || echo 0)"
echo "== disabling"
echo 'file camss-vfe-4-8.c -p' > $D
echo 'file camss-vfe-gen1.c -p' > $D
echo 'file camss-video.c -p' > $D
echo 'file camss-csid.c -p' > $D
echo 'file camss-ispif.c -p' > $D
echo 'file camss-csiphy.c -p' > $D
echo "== dmesg (camss)"; dmesg | grep -iE 'camss|vfe|csid|ispif|csiphy|imx486' | tail -60
echo "== status0 histogram"
dmesg | grep -o 'status0 = 0x[0-9a-f]*' | sort | uniq -c | sort -rn | head
echo "== status1 histogram"
dmesg | grep -o 'status1 = 0x[0-9a-f]*' | sort | uniq -c | sort -rn | head
echo "== capture txt"; cat /tmp/cam/cap-dbg.txt
