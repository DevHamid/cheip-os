#!/bin/sh
# A stand-in for the Lumia 735: a Cortex-A7 with a 32-bit kernel (3 GB of
# addresses for a program, not 4 as a 32-bit program has on a 64-bit
# machine), 900 MB, compressed swap, and the phone's own system: the image of
# an older release brought to today's as an update does it. In the cloud the
# engine meets packages of today, on a phone those of months ago.
# Docker has to run linux/arm/v7 (binfmt is enough).
# Environment: IMAGE, the release of the first installation; TO, the release
# it was updated to. Arguments: packages of the apps
set -eu
IMAGE=${IMAGE:-v0.6.40} TO=${TO:-v0.6.49} URL=https://github.com/cheipstudio-cmyk/cheip-os/releases/download
mkdir -p /tmp/vm/root /tmp/vm/mnt; cd /tmp/vm
curl -fsSL --retry 3 "$URL/$IMAGE/dist-qcom-msm8226.img.xz" | xz -dc > lumia.img
curl -fsSL --retry 3 -O "$URL/$TO/cheip-shell-${TO#v}-r0.apk" -O "$URL/$TO/postmarketos-ui-cheip-${TO#v}-r0.apk"
L=$(sudo losetup -fP --show lumia.img); lsblk -f "$L"
for p in "$L"p* "$L"; do
	[ -b "$p" ] && sudo mount -o ro "$p" mnt 2>/dev/null || continue
	[ -x mnt/usr/bin/cheip-shell ] && break
	# the image can hold one more table of partitions inside
	sudo umount mnt; M=$(sudo losetup -fP --show "$p"); for q in "$M"p*; do [ -b "$q" ] && sudo mount -o ro "$q" mnt 2>/dev/null && { [ -x mnt/usr/bin/cheip-shell ] && break 2; sudo umount mnt; }; done
done
[ -x mnt/usr/bin/cheip-shell ]
sudo tar -c -C mnt . | docker import --platform linux/arm/v7 - lumia >/dev/null; sudo umount mnt; rm -f lumia.img
cd - >/dev/null
# what opens the apps (a compositor) and the machine's kernel: today's Alpine,
# in a folder of its own
docker rm -f cloud phone >/dev/null 2>&1 || true
docker run --name cloud --platform linux/arm/v7 -e NO_RUN=1 -v "$PWD:/src:ro" -v "$PWD/out:/out" alpine:edge sh -euc '
	sh /src/tools/bridge_engine_test.sh "$@"
	apk add -q linux-virt mkinitfs kmod
	K=$(ls /lib/modules | head -n 1); echo "features=\"base ext4 virtio\"" > /etc/mkinitfs/mkinitfs.conf
	mkinitfs -o /boot/init.img $K' sh "$@"
docker run --name phone --platform linux/arm/v7 -v "$PWD:/src:ro" -v /tmp/vm:/vm:ro lumia /bin/sh -c '
	: > /etc/fstab; printf "#!/bin/sh\n" > /usr/sbin/mkinitfs; [ ! -e /usr/bin/mkinitfs ] || cp /usr/sbin/mkinitfs /usr/bin/mkinitfs
	echo "nameserver 1.1.1.1" > /etc/resolv.conf 2>/dev/null
	V="musl gtk4.0 glib mesa-gl mesa-gles mesa-egl libdrm wayland-libs-client ffmpeg-libavcodec ffmpeg-libavcodec62 icu-libs libstdc++ bubblewrap pango cairo webkit2gtk-6.0 openssl libcrypto3 sqlite-libs"
	echo "== the phone, as installed"; cat /etc/os-release | head -n 4; cat /etc/apk/repositories; apk info -v 2>/dev/null | sort > /before; grep -cE . /before
	apk add --allow-untrusted /vm/cheip-shell-*.apk /vm/postmarketos-ui-cheip-*.apk 2>&1 | tail -n 12
	apk info -v 2>/dev/null | sort > /updated
	cp /src/system/cheip-helper /usr/libexec/cheip/cheip-helper; cp /src/system/bridge/armv7.list /usr/share/cheip/bridge/armv7.list
	echo "== the engine"; mkdir -p /var/lib/cheip; /usr/libexec/cheip/cheip-helper bridge add; echo "code $?"; tail -n 60 /var/log/cheip-bridge.txt
	apk info -v 2>/dev/null | sort > /after; echo "== changed by it"; diff /updated /after | grep "^[<>]" | head -n 80
	echo "== versions"; for p in $V; do grep "^$p-[0-9]" /after; done
	cp /src/tools/bridge_phone_init.sh /vm-init; chmod 755 /vm-init; mkdir -p /cloud; grep 10000 /etc/passwd'
docker export phone | sudo tar -x -C /tmp/vm/root
sudo mkdir -p /tmp/vm/root/cloud; docker export cloud | sudo tar -x -C /tmp/vm/root/cloud
cp /tmp/vm/root/cloud/boot/vmlinuz-* /tmp/vm/kernel; sudo cp /tmp/vm/root/cloud/boot/init.img /tmp/vm/init.img; sudo chmod 644 /tmp/vm/init.img
sudo mke2fs -q -t ext4 -d /tmp/vm/root /tmp/vm/disk.img 9G
sudo chmod 666 /tmp/vm/disk.img
timeout "${VM_TIME:-4200}" qemu-system-arm -M virt,highmem=off -cpu cortex-a7 -smp 4 -m "${VM_MEM:-900}" -accel tcg,thread=multi \
	-kernel /tmp/vm/kernel -initrd /tmp/vm/init.img -append "console=ttyAMA0 root=/dev/vda rootfstype=ext4 modules=virtio_mmio,virtio_blk,ext4 rw init=/vm-init quiet" \
	-drive file=/tmp/vm/disk.img,format=raw,if=none,id=d,cache=unsafe -device virtio-blk-device,drive=d \
	-nographic -no-reboot < /dev/null | tee /tmp/vm/console.txt | cut -c1-400
