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
DATA=/var/lib/waydroid/userdata
OLD_DATA=/var/lib/waydroid/data
USERDATA=/dev/disk/by-partlabel/userdata
CMDLINE=/var/lib/waydroid/cmdline

# Append one lxc config line to both the live container config and the
# template, only if it is not already there.
add_lxc() {
	entry=$1
	for f in "$LXC" "$BASE"; do
		[ -f "$f" ] || continue
		grep -qF "$entry" "$f" || echo "$entry" >> "$f"
	done
}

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

# 3. /data on the userdata partition (48 GB), not on the 5.6 GB rootfs.
#    The template has no /data bind at all, so Android's /data was a directory on
#    the system rootfs: 807 MB free, "pm list packages -3" empty, nothing could
#    install. Mounted at /var/lib/waydroid/userdata and NOT at
#    /var/lib/waydroid/data: waydroid's container stop runs
#    umount_all(defaults["data"]) ("Backwards compatibility",
#    tools/actions/container_manager.py), which silently unmounts anything
#    mounted on /var/lib/waydroid/data and leaves the container booting on the
#    rootfs again with 400 MB free.
if [ -b "$USERDATA" ]; then
	mkdir -p "$DATA"
	uuid=$(blkid -s UUID -o value "$USERDATA" 2>/dev/null)
	# The filesystem type is not ours to assume: Android's first boot formats
	# /data (f2fs on this phone) and a re-flash can recreate the partition. A
	# hard-coded ext4 made localmount fail silently and put /data back on the
	# 5.6 GB rootfs while the 48 GB partition sat unused (seen 2026-12-28:
	# blkid TYPE=f2fs, fstab ext4, nothing mounted at /var/lib/waydroid/userdata).
	fstype=$(blkid -s TYPE -o value "$USERDATA" 2>/dev/null)
	[ -n "$fstype" ] || fstype=ext4
	if [ -n "$uuid" ]; then
		if grep -q " $OLD_DATA " /etc/fstab 2>/dev/null; then
			sed -i "s# $OLD_DATA # $DATA #" /etc/fstab
		fi
		if grep -q " $DATA " /etc/fstab 2>/dev/null; then
			sed -i "s#^UUID=[^ ]* $DATA .*#UUID=$uuid $DATA $fstype defaults,noatime 0 2#" /etc/fstab
		else
			echo "UUID=$uuid $DATA $fstype defaults,noatime 0 2" >> /etc/fstab
		fi
	fi
	mountpoint -q "$DATA" || mount "$DATA" 2>/dev/null
	# Rewrite any old bind path, then make sure the bind exists in both the
	# live config and the template (config_base is only copied on upgrade).
	for f in "$LXC" "$BASE"; do
		[ -f "$f" ] || continue
		sed -i "s#$OLD_DATA data none bind#$DATA data none bind#" "$f"
	done
	add_lxc "lxc.mount.entry = $DATA data none bind,create=dir 0 0"
fi

# 3b. The phone user's home on the same partition, so the Files manager and the
#     Settings storage figure show the real 48 GB instead of the 5.6 GB rootfs
#     (owner report 2026-12-28: "storage still 5.2 GB, the rest userdata not
#     show up"). A directory of its own (host-home), not /data/media/0, which
#     is Android's emulated storage. What is already in /home/cheip is copied
#     once, while host-home is still empty; the bind then replaces the mount
#     point - nothing is moved or deleted, and if the bind fails the home is
#     simply still the rootfs directory.
HOMEDIR=/home/cheip
if mountpoint -q "$DATA" && [ -d "$HOMEDIR" ] && ! mountpoint -q "$HOMEDIR"; then
	HOSTHOME="$DATA/host-home"
	mkdir -p "$HOSTHOME"
	if [ -z "$(ls -A "$HOSTHOME" 2>/dev/null)" ] && [ -n "$(ls -A "$HOMEDIR" 2>/dev/null)" ]; then
		cp -a "$HOMEDIR/." "$HOSTHOME/" 2>/dev/null
	fi
	chown 10000:10000 "$HOSTHOME" 2>/dev/null
	mount --bind "$HOSTHOME" "$HOMEDIR" 2>/dev/null
fi

# 3c. Keep Wi-Fi and Bluetooth settings across a dirty flash. A sideload
#     replaces the whole `system` partition and this image's rootfs is the
#     nested partition inside it (/dev/loop0p2), so every flash also replaces
#     /etc and /var: the NetworkManager profiles, the Bluetooth pairing keys
#     in /var/lib/bluetooth, ssh host keys and /etc/shadow all reset and the
#     phone looks factory-new on the wireless side (owner report 2026-12-30,
#     only 'Mobile data.nmconnection' left in system-connections). #151
#     already moved /home/cheip to userdata (3b above); this does the same
#     for the two state directories that hold what cannot be re-created from
#     anything on userdata:
#       /etc/NetworkManager/system-connections -> $DATA/host-etc/nm-connections
#       /var/lib/bluetooth                     -> $DATA/host-etc/bluetooth
#     The content is copied once, while the host-etc copy is still empty, so
#     a later boot never copies the freshly-reset rootfs copy back over the
#     good one. The bind replaces the mount point - nothing is moved or
#     deleted - and if any step fails the rootfs directory simply stays in
#     place and the boot continues: the flash still works, it just asks for
#     the Wi-Fi password again. root:root 0700 on the persistent copy so
#     NetworkManager's 0600 profile files and bluetoothd's key files keep
#     the permissions they expect.
persist_dir() {
	src=$1
	name=$2
	[ -d "$src" ] || mkdir -p "$src" 2>/dev/null
	[ -d "$src" ] || return 0
	dst="$HOSTETC/$name"
	mkdir -p "$dst" 2>/dev/null
	[ -d "$dst" ] || return 0
	if [ -z "$(ls -A "$dst" 2>/dev/null)" ] && [ -n "$(ls -A "$src" 2>/dev/null)" ]; then
		cp -a "$src/." "$dst/" 2>/dev/null
	fi
	chown root:root "$dst" 2>/dev/null
	chmod 700 "$dst" 2>/dev/null
	mountpoint -q "$src" || mount --bind "$dst" "$src" 2>/dev/null
}
if mountpoint -q "$DATA"; then
	HOSTETC="$DATA/host-etc"
	mkdir -p "$HOSTETC" 2>/dev/null
	persist_dir /etc/NetworkManager/system-connections nm-connections
	persist_dir /var/lib/bluetooth bluetooth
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

# 5. Hide the host's androidboot.mode=charger from Android init.
#    The bootloader of this phone appends "androidboot.mode=charger" to the
#    kernel command line (it did on the 16:26 boot of 2026-12-22). The LXC
#    container shares the host's /proc/cmdline, so init of the container sets
#    ro.bootmode=charger and, in main(), queues only the "charger" trigger
#    instead of "late-init". late-init is what triggers early-fs / fs /
#    post-fs / post-fs-data / boot, so zygote and everything after it never
#    start and init simply sits in epoll_wait (log ended at "processing action
#    (charger)"). The container gets its own /proc/cmdline with
#    androidboot.mode=normal. It must be a read-write bind: init first stage
#    does chmod("/proc/cmdline", 0440) and aborts the whole boot if that fails
#    ("Init encountered errors starting first stage, aborting").
if [ -r /proc/cmdline ]; then
	sed 's/androidboot\.mode=charger/androidboot.mode=normal/g' /proc/cmdline > "$CMDLINE.tmp"
	mv "$CMDLINE.tmp" "$CMDLINE"
	chmod 644 "$CMDLINE"
	add_lxc "lxc.mount.entry = $CMDLINE proc/cmdline none bind,create=file 0 0"
fi

# 6. Persist NetworkManager Wi-Fi profiles across rootfs reflashes.
#    The rootfs on p61 is replaced by every system image flash, which wipes
#    /etc/NetworkManager/system-connections and forgets every saved Wi-Fi
#    network - the phone comes back with only "lo" and "Mobile data" in
#    `nmcli con show`, so a normal user must re-enter the password after every
#    update. The rootfs itself is ext4 rw (the dm="system none ro,...android-verity"
#    the bootloader appends arrives mangled as _oot= and is ignored by the pmOS
#    initramfs), so NM writes profiles fine - the problem is only that the
#    directory is rebuilt from the image. Bind it onto a userdata-backed store
#    so saved networks survive. Idempotent; NM reloads the keyfile dir on
#    demand, so re-running after NM is up still picks up restored profiles.
NM_CONN=/etc/NetworkManager/system-connections
NM_STORE=$DATA/nm-system-connections
if [ -d "$DATA" ]; then
	mkdir -p "$NM_STORE"
	chmod 700 "$NM_STORE"
	mountpoint -q "$NM_CONN" || mount --bind "$NM_STORE" "$NM_CONN"
	nmcli connection reload 2>/dev/null || true
fi

exit 0
