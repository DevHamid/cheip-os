#!/bin/sh
# The first process of bridge_phone_test.sh's machine: each app is opened as
# the shell does, its first start included, and what it wrote is printed
export PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root
mount -t proc proc /proc; mount -t sysfs sys /sys; mount -t devtmpfs dev /dev 2>/dev/null
mount -o remount,rw /; mkdir -p /dev/pts /dev/shm; mount -t devpts pts /dev/pts; mount -t tmpfs shm /dev/shm; mount -t tmpfs tmp /tmp; mount -t tmpfs run /run
chmod 1777 /tmp /dev/shm; chmod 666 /dev/null /dev/zero /dev/full /dev/random /dev/urandom /dev/tty /dev/ptmx; chmod 755 /dev /dev/pts; ls -la /dev/null; mount | grep ' /dev '; ip link set lo up 2>/dev/null
modprobe zram 2>/dev/null && { echo 1400M > /sys/block/zram0/disksize; mkswap /dev/zram0 >/dev/null; swapon -p 100 /dev/zram0; echo 180 > /proc/sys/vm/swappiness; }
echo 8192 > /proc/sys/vm/min_free_kbytes
echo "VM: $(uname -a)"; grep -m3 -E "model name|Features|CPU part" /proc/cpuinfo; free -m
mkdir -p /run/dbus; dbus-uuidgen --ensure
cat > /home/cheip/vm.sh <<'R'
#!/bin/bash
E=/usr/bin/android-translation-layer
export XDG_RUNTIME_DIR=/tmp/run WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1
mkdir -p $XDG_RUNTIME_DIR; chmod 700 $XDG_RUNTIME_DIR
printf 'output HEADLESS-1 resolution 720x1280 scale 2\nxwayland disable\ndefault_border none\n' > ~/sway.conf
sway -c ~/sway.conf > /tmp/sway.log 2>&1 &
for i in $(seq 120); do ls $XDG_RUNTIME_DIR/sway-ipc.* >/dev/null 2>&1 && break; sleep 1; done; sleep 5
export WAYLAND_DISPLAY=$(cd $XDG_RUNTIME_DIR && ls -d wayland-? | head -n 1) SWAYSOCK=$(ls $XDG_RUNTIME_DIR/sway-ipc.* | head -n 1)
export GDK_BACKEND=wayland GTK_A11Y=none NO_AT_BRIDGE=1 ATL_DISABLE_WINDOW_DECORATIONS=1 ATL_NAVIGATION=buttons GSK_RENDERER=cairo GDK_DISABLE=gl,vulkan
ids() { swaymsg -t get_tree | jq -r '.. | .app_id? // empty'; }
for d in ~/bridge/*/; do
	pkg=$(basename $d); s=$SECONDS; echo "== $pkg"
	(bwrap --die-with-parent --dev-bind / / --bind ~/own/$pkg ~ --ro-bind ~/bridge/$pkg ~/bridge/$pkg -- $E ~/bridge/$pkg/app.apk -w 360 -h 640; echo "ended with code $?") > /tmp/$pkg.log 2>&1 &
	p=$!; w=
	while kill -0 $p 2>/dev/null && [ $((SECONDS - s)) -lt 1300 ]; do [ -n "$(ids)" ] && { w=$((SECONDS - s)); break; }; sleep 2; done
	[ -z "$w" ] || sleep 60
	if [ -n "$w" ] && [ -n "$(ids)" ]; then echo "VM-OPEN $pkg after $w s"; else echo "VM-SHUT $pkg after $((SECONDS - s)) s (window: ${w:-never})"; fi
	free -m | sed -n 2,3p
	grep -n -B30 -m1 "Fatal signal" /tmp/$pkg.log | cut -c1-240; grep -A70 "Fatal signal" /tmp/$pkg.log | head -n 75 | cut -c1-200
	echo "-- its last words"; tail -n 25 /tmp/$pkg.log | cut -c1-240
	pkill -f 'translation-layer /home'; kill $p 2>/dev/null; sleep 3
done
R
chown cheip /home/cheip/vm.sh
su cheip -c "dbus-run-session -- bash /home/cheip/vm.sh"
echo "== kernel"; dmesg | grep -vE "virtio|pci" | tail -n 40
echo "VM-END"; sync; poweroff -f
