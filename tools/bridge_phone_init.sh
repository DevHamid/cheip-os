#!/bin/sh
# The first process of bridge_phone_test.sh's machine: each app is opened as
# the shell does, its first start included, and what it wrote is printed
export PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root
mount -o remount,rw /dev/vda /
mount -t proc proc /proc 2>/dev/null; mount -t sysfs sys /sys 2>/dev/null; mount -t devtmpfs dev /dev 2>/dev/null
mkdir -p /dev/pts /dev/shm; mount -t devpts pts /dev/pts; mount -t tmpfs shm /dev/shm; mount -t tmpfs tmp /tmp; mount -t tmpfs run /run
chmod 1777 /tmp /dev/shm; chmod 666 /dev/null /dev/zero /dev/full /dev/random /dev/urandom /dev/tty /dev/ptmx; chmod 755 /dev /dev/pts; ip link set lo up 2>/dev/null
modprobe -d /cloud zram 2>/dev/null && { echo 1400M > /sys/block/zram0/disksize; mkswap /dev/zram0 >/dev/null; swapon -p 100 /dev/zram0; echo 180 > /proc/sys/vm/swappiness; }
echo 8192 > /proc/sys/vm/min_free_kbytes
echo "VM: $(uname -a)"; free -m
for d in dev proc sys tmp run; do mkdir -p /cloud/$d; mount --rbind /$d /cloud/$d; done
mkdir -p /run/dbus; dbus-uuidgen --ensure 2>/dev/null
U=$(sed -n 's/^\([^:]*\):[^:]*:10000:.*/\1/p' /etc/passwd); H=$(sed -n 's/^[^:]*:[^:]*:10000:[^:]*:[^:]*:\([^:]*\):.*/\1/p' /etc/passwd)
export XDG_RUNTIME_DIR=/run/user/10000; mkdir -p $XDG_RUNTIME_DIR; chown 10000 $XDG_RUNTIME_DIR; chmod 700 $XDG_RUNTIME_DIR
printf 'output HEADLESS-1 resolution 720x1280 scale 2\nxwayland disable\ndefault_border none\n' > /tmp/sway.conf
WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 chroot /cloud sway -c /tmp/sway.conf > /tmp/sway.log 2>&1 &
i=0; while [ $i -lt 120 ] && ! ls $XDG_RUNTIME_DIR/sway-ipc.* >/dev/null 2>&1; do sleep 1; i=$((i+1)); done; sleep 5
chmod 777 $XDG_RUNTIME_DIR/*; ls -la $XDG_RUNTIME_DIR; S=$(ls $XDG_RUNTIME_DIR/sway-ipc.* | head -n 1); W=$(cd $XDG_RUNTIME_DIR && ls -d wayland-? | head -n 1)
ids() { chroot /cloud swaymsg -s $S -t get_tree | chroot /cloud jq -r '.. | .app_id? // empty'; }
mkdir -p $H/.local/share/cheip-bridge $H/.local/share/cheip-apps
open() { # package, name of this try
	o=$H/.local/share/cheip-apps/linux.bridge.$1; a=$H/.local/share/cheip-bridge/$1; t0=$(cut -d. -f1 /proc/uptime)
	cat > /tmp/go.sh <<R
cd $H; export HOME=$H XDG_RUNTIME_DIR=$XDG_RUNTIME_DIR WAYLAND_DISPLAY=$W XDG_SESSION_TYPE=wayland GDK_BACKEND=wayland GTK_IM_MODULE=wayland GTK_A11Y=none NO_AT_BRIDGE=1 ADW_DISABLE_PORTAL=1 GDK_DISABLE=${GDKD:-vulkan} CHEIP_WL_GPU=1 ATL_DISABLE_WINDOW_DECORATIONS=1 ATL_NAVIGATION=buttons GSK_RENDERER=cairo ATL_APP_LANGUAGE=it GDK_DEBUG=portals XDG_CURRENT_DESKTOP=cheip
dbus-run-session -- bwrap --die-with-parent --dev-bind / / --tmpfs $H/.config --bind $o $H --ro-bind $a $a -- /usr/bin/android-translation-layer -w 360 -h 640 -X -Xcompiler-option -X --compiler-filter=quicken $a/app.apk
echo "ended with code \$?"
R
	su $U -s /bin/sh -c "sh /tmp/go.sh" > /tmp/$1.log 2>&1 &
	p=$!; w=
	while kill -0 $p 2>/dev/null; do t=$(($(cut -d. -f1 /proc/uptime) - t0)); [ $t -lt 1300 ] || break; [ -n "$(ids)" ] && { w=$t; break; }; [ -n "${CUT:-}" ] && [ $t -ge $CUT ] && break; sleep 2; done
	[ -z "$w" ] || sleep 45
	t=$(($(cut -d. -f1 /proc/uptime) - t0))
	if [ -n "$w" ] && [ -n "$(ids)" ]; then echo "VM-OPEN $1 ($2) after $w s"; else echo "VM-SHUT $1 ($2) after $t s (window: ${w:-never})"
		grep -n -B30 -m1 "Fatal signal" /tmp/$1.log | cut -c1-240; grep -A70 "Fatal signal" /tmp/$1.log | head -n 75 | cut -c1-200
		echo "-- its last words"; grep -v '^$' /tmp/$1.log | tail -n 40 | cut -c1-300; fi
	free -m | sed -n 2,3p
	pkill -9 -f translation-layer; pkill -9 dex2oat; kill $p 2>/dev/null; sleep 3
}
for d in /cloud/home/cheip/bridge/*/; do
	pkg=$(basename $d); cp -r /cloud/home/cheip/bridge/$pkg $H/.local/share/cheip-bridge/; mkdir -p $H/.local/share/cheip-apps/linux.bridge.$pkg/.local/share; chown -R 10000 $H/.local
	open $pkg first
done
# the first start cut short (screen off, app closed), then again
rm -rf $H/.local/share/cheip-apps/linux.bridge.$pkg/.cache
CUT=25 open $pkg "cut after 25 s"; find $H/.local/share/cheip-apps/linux.bridge.$pkg/.cache -type f | xargs -r ls -la | awk '{print $5,$9}' | sed 's#/home.*/art/##'
open $pkg "after the cut"
echo "== kernel"; dmesg | grep -vE "virtio|pci" | tail -n 30
echo "VM-END"; sync; poweroff -f
