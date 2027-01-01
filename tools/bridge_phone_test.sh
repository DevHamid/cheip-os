#!/bin/sh
# A stand-in for the Lumia 735: a Cortex-A7 with a 32-bit kernel (3 GB of
# addresses for a program, not 4 as a 32-bit program has on a 64-bit
# machine), 900 MB and compressed swap. Cloud machines run 32-bit programs
# on a 64-bit processor, and what opened there closed on the phone.
# Needs a machine whose docker runs linux/arm/v7. Arguments: packages
set -eu
mkdir -p /tmp/vm
docker rm -f phone >/dev/null 2>&1 || true
docker run --name phone --platform linux/arm/v7 -e NO_RUN=1 -v "$PWD:/src:ro" -v "$PWD/out:/out" alpine:edge linux32 sh -euc '
	sh /src/tools/bridge_engine_test.sh "$@"
	apk add -q linux-virt mkinitfs kmod zram-init 2>/dev/null || apk add -q linux-lts mkinitfs kmod
	K=$(ls /lib/modules | head -n 1); echo "kernel $K"
	echo "features=\"base ext4 virtio\"" > /etc/mkinitfs/mkinitfs.conf
	mkinitfs -o /boot/init.img $K
	cp /src/tools/bridge_phone_init.sh /vm-init; chmod 755 /vm-init; ls -la /boot' sh "$@"
docker export phone | sudo tar -x -C "$(mkdir -p /tmp/vm/root && echo /tmp/vm/root)"
sudo mkdir -p /tmp/vm/root/out
cp /tmp/vm/root/boot/vmlinuz-* /tmp/vm/kernel; sudo cp /tmp/vm/root/boot/init.img /tmp/vm/init.img; sudo chmod 644 /tmp/vm/init.img
sudo mke2fs -q -t ext4 -d /tmp/vm/root /tmp/vm/disk.img 5G
sudo chmod 666 /tmp/vm/disk.img
timeout "${VM_TIME:-4200}" qemu-system-arm -M virt,highmem=off -cpu cortex-a7 -smp 4 -m "${VM_MEM:-900}" -accel tcg,thread=multi \
	-kernel /tmp/vm/kernel -initrd /tmp/vm/init.img -append "console=ttyAMA0 root=/dev/vda rootfstype=ext4 modules=virtio_mmio,virtio_blk,ext4 rw init=/vm-init quiet" \
	-drive file=/tmp/vm/disk.img,format=raw,if=none,id=d,cache=unsafe -device virtio-blk-device,drive=d \
	-nographic -no-reboot < /dev/null | tee /tmp/vm/console.txt | cut -c1-400
