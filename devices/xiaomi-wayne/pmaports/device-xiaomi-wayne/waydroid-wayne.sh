#!/bin/sh
# Waydroid on the Mi 6X: the settings Android needs on this device, applied
# idempotently. Run it before waydroid-container starts; it is safe to re-run.
#
# Everything here was found on hardware (serial 884402d, kernel 7.2.15-sdm660)
# and each item has the measurement that justifies it. See WAYDROID.md.

CFG=/var/lib/waydroid/waydroid.cfg
PROP=/var/lib/waydroid/waydroid_base.prop
BASE=/usr/lib/waydroid/data/configs/config_base
LXC=/var/lib/waydroid/lxc/waydroid/config
DATA=/var/lib/waydroid/data
USERDATA=/dev/disk/by-partlabel/userdata

# 1. GPU instead of SwiftShader.
#    The MAINLINE vendor image ships gralloc.gbm.so and libEGL_mesa.so, but the
#    stock template asks for the software path, so Android rendered on the CPU:
#    GLES "ANGLE / SwiftShader 5.0.0", launcher 8 fps, 75.9% janky frames,
#    50th percentile 125 ms. With gbm/mesa: "freedreno, FD512, Mesa 26.0.8",
#    60 fps, 4.9% janky, 16 ms. Same command both sides.
for f in "$PROP" "$CFG"; do
	[ -f "$f" ] || continue
	sed -i 's/^ro\.hardware\.gralloc *=.*/ro.hardware.gralloc=gbm/; s/^ro\.hardware\.egl *=.*/ro.hardware.egl=mesa/' "$f"
done

# 2. cgroup mounted writable.
#    The template ships "lxc.mount.auto = cgroup:ro", which makes Android init
#    fail every createProcessGroup with "Read-only file system" (statsd and
#    friends) and Android never comes up. cgroup:mixed is Waydroid's own
#    cgroup-v2 layout.
for f in "$BASE" "$LXC"; do
	[ -f "$f" ] || continue
	sed -i 's/^lxc\.mount\.auto *=.*/lxc.mount.auto = cgroup:mixed sys:mixed proc/' "$f"
done

# 3. /data on the userdata partition (49 GB), not on the 5.6 GB rootfs.
#    The template has no /data bind at all, so Android's /data was a directory on
#    the system rootfs: 807 MB free, "pm list packages -3" empty, nothing could
#    install. With userdata bound to /data, Android formats it on first boot and
#    reports 48 GB free.
if [ -b "$USERDATA" ]; then
	mkdir -p "$DATA"
	uuid=$(blkid -s UUID -o value "$USERDATA" 2>/dev/null)
	if [ -n "$uuid" ] && ! grep -q "$uuid" /etc/fstab 2>/dev/null; then
		echo "UUID=$uuid $DATA ext4 defaults,noatime 0 2" >> /etc/fstab
	fi
	mountpoint -q "$DATA" || mount "$DATA" 2>/dev/null
	if [ -f "$LXC" ] && ! grep -q "waydroid/data data none bind" "$LXC"; then
		echo "lxc.mount.entry = $DATA data none bind,create=dir 0 0" >> "$LXC"
	fi
fi

# 4. /data/media/0 - Android's internal storage root.
#    Waydroid formats /data on first boot but never creates the emulated
#    storage root, so the Files app shows nothing under internal storage and
#    apps that write to their external files dir fail, even though /data is
#    mounted and has 48 GB free. Seen on the phone 2026-12-22: the directory
#    was absent while `mount` already carried /data/media/0/Download. Owner
#    1023:1023 (media_rw) and mode 2775, which is what the container's own init
#    sets up once it exists.
MEDIA="$DATA/media/0"
if [ -d "$DATA" ]; then
	mkdir -p "$MEDIA"
	chown 1023:1023 "$MEDIA" 2>/dev/null
	chmod 2775 "$MEDIA" 2>/dev/null
fi

exit 0
