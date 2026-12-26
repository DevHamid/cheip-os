# Boot stops in the initramfs: the boot image and the rootfs come from different builds

Status: **root cause confirmed on the device** (2026-12-26, kernel `7.2.15-sdm660`).
Supersedes the "udevd is failing" theory in `BOOT-UEVENTD-DIAGNOSIS.md`: that spam is
benign and appears on working boots too. The phone never reaches userspace because the
initramfs cannot find the root filesystem by UUID.

## Symptom

After flashing `xiaomi-wayne-boot.img` (build 51903983556) the phone lands in the
postmarketOS debug shell. The initramfs log is short and says everything:

```
❬❬ PMOS STAGE 2 ❭❭
Setting up USB gadget through configfs
Trying to mount subpartitions for 10 seconds...
Mount subpartitions of /dev/mmcblk1p61
Mount subpartitions of /dev/mmcblk1p61
Mount subpartitions of /dev/mmcblk1p61
ERROR: failed to mount subpartitions!
```

The telnet debug shell (port 23) is reachable over USB at `172.16.42.1`, `/sysroot` is
empty, and `dmsetup ls` reports `No devices found`.

## What is actually true on the device

The disk, the partition layout and the rootfs are all healthy:

```
/proc/partitions    mmcblk1p61 = 6210107 blocks (6064 MiB), eMMC HCG8a4 58.2 GiB
fdisk -l /dev/mmcblk1p61
    Found valid GPT with protective MBR; using GPT
    GUID db8edf11-ea31-4b42-8743-ae54bd2a17f9
     1   2048      999423    487M primary
     2   999424    12420180  5576M primary
blkid /dev/mmcblk1p61
    PTUUID=db8edf11... PTTYPE=gpt PARTLABEL=system PARTUUID=26953e62...
losetup --show -Pf --direct-io=on /dev/mmcblk1p61
    /dev/loop1
blkid /dev/loop1p1
    LABEL="pmOS_boot" UUID="91f7a8f6-0721-4269-b94c-67f0b2373e8b" TYPE="ext2"
blkid /dev/loop1p2
    LABEL="pmOS_root" UUID="70fc6b79-3ac6-4db8-a76d-1367e63658bf" TYPE="ext4"
mount -o ro /dev/loop1p2 /mnt     -> rc=0
ls /mnt                           -> bin boot dev etc home lib lost+found media mnt opt proc root
```

So `p61` (PARTLABEL `system`) holds a nested GPT with exactly two partitions, and the
root filesystem inside it mounts cleanly. Nothing is corrupt.

## What the boot image asks for

The kernel command line baked into the flashed boot image:

```
pmos_boot_uuid=ae8bcff2-6475-43fc-a353-7458df21e603
pmos_root_uuid=d8222616-f7cf-46b2-9054-a4240070991b
pmos_rootfsopts=defaults _oot=/dev/dm-0
dm="system none ro,0 1 android-verity /dev/mmcblk0p61"
```

The `root=` append arriving mangled as `_oot=` and the `mmcblk0p61` path are both known
and expected on this device (this kernel numbers the eMMC `mmcblk1`; see
`PROGRESS.md` 2026-12-24). They are **not** the bug.

The bug is the pair of UUIDs: `d8222616…` / `ae8bcff2…` are **not** the UUIDs of the
filesystems on the disk (`70fc6b79…` / `91f7a8f6…`).

## Why that is fatal

`main/postmarketos-initramfs/init_functions.sh`:

- `find_root_partition()` (~line 504) resolves root **only** through
  `find_partition "$root_uuid" "$root_path" "pmOS_root"` — i.e. by the cmdline UUID, the
  cmdline path, or the partlabel.
- `mount_subpartitions()` (~line 358) exists to handle roots hidden inside an Android
  partition: it `losetup -Pf`s every partition that contains exactly two subpartitions
  (our `p61` qualifies) and then loops `while [ -z "$PMOS_ROOT" ]`.

Every retry inside that loop still searches with the same cmdline UUID, so a UUID
mismatch can never recover: three `losetup` attempts, three misses, then
`ERROR: failed to mount subpartitions!` and the debug shell. The `dm=` line cannot help
either — `dmsetup ls` is empty because the table names `/dev/mmcblk0p61`, which does not
exist, and because the installed rootfs is a plain ext4 nested partition with no verity
target.

## Why the UUIDs differ

UUIDs are generated per build. A build's boot image carries the UUIDs of the rootfs image
built in the same run, so the two must be flashed **together**. The phone has been
reflashed on the boot partition only, repeatedly, while the `system` partition kept an
older rootfs:

- on-disk rootfs `70fc6b79…` matches the command line recorded in
  `research/parity/run1/dmesg.txt` (`pmos_root_uuid=70fc6b79…`, `pmos_boot_uuid=91f7a8f6…`),
  so that pair was consistent when it was installed;
- the boot image flashed on 2026-12-26 carries `d8222616…` / `ae8bcff2…`, and the
  Dec 22 artefacts on the PC (`xiaomi-wayne-boot.img` + `xiaomi-wayne.img.xz`) carry the
  same pair as each other.

Consequence: **`boot` alone is not a valid unit of installation.** Writing only `p58`
from a newer build guarantees this failure.

Note: `fastboot fetch` is unsupported on this bootloader, so the pre-flash boot image
could not be saved (`boot-before-51903983556.img` is 0 bytes). The Dec 22
`boot-p58-backup.img` was restored, but it belongs to the Dec 22 rootfs, not the one on
the phone, so it fails the same way.

## Data-safety constraint

On postmarketOS/cheip-os, `/home` lives **inside the rootfs**, which is `p61` (`system`).
Flashing the matching `system` image therefore rolls `/home` back to that image's state.
`p64` (`userdata`) is separate and is never written by this procedure, but the rootfs
rollback is real and must be an explicit decision.

## Recovery options, cheapest first

1. **Patch the boot image's cmdline in place (PROVEN, used to recover the phone).**
   Both UUIDs are 36 characters, so the swap is length-preserving: the `ANDROID!` header,
   the ramdisk and every other byte of the boot image stay identical. Nothing on the
   rootfs changes, so `/home`, `/etc/fstab` and the filesystem UUIDs are untouched.
   - `grep -abo <uuid> /dev/block/by-name/boot` must return **exactly one** hit each,
     inside the 512-byte cmdline field (observed at offsets 139 and 191).
   - Write with `printf %s <new-uuid> | dd of=/dev/block/by-name/boot bs=1 seek=<off>
     conv=notrunc`, then `sync`.
   - Verify with `grep -ao 'pmos_[a-z]*_uuid=[0-9a-f-]*'` (new pair present, old pair
     gone) and `cmp -l <backup> /dev/block/by-name/boot | wc -l` (only bytes inside the
     two UUID fields differ - 59 bytes over offsets 140-227 in the observed run).
2. **Change the filesystem UUIDs instead — only if you also fix `/etc/fstab`.** This
   layout hard-codes `UUID=70fc6b79… /` and `UUID=91f7a8f6… /boot`, so a bare
   `tune2fs -U` trades the boot failure for two unmountable entries. `tune2fs` updates the
   ext4 superblock checksum correctly; a raw 16-byte write at `0x68` does not, and ext4
   will then refuse to mount.
3. **Reflash the matching pair** (`boot` + `system`) from one build. Consistent by
   construction, but rolls `/home` back to that build.

### Outcome (2026-12-26)

Option 1 was executed from Android recovery over root adb (recovery has `losetup` and
`tune2fs`; `blkid` is absent). `toybox losetup` has no `-P`, so the nested partitions
were mapped by offset: `losetup -o 511705088` = `pmOS_root` (sector 999424),
`losetup -o 1048576` = `pmOS_boot` (sector 2048). The boot partition was backed up to
`/sdcard/boot-p58-before-uuidfix.img` (md5 equal to the live partition), the two UUIDs
were swapped, and `adb reboot` brought the phone straight to userspace:

```
Linux 7.2.15-sdm660 aarch64        PRETTY_NAME="Nura edge"
/            /dev/loop0p2 ext4
/boot        /dev/loop0p1
/home        cheip dev            (user data intact)
```

Nothing was reformatted, no partition table was written, `p64` was never opened.

## Prevention

- Flash `boot` **and** `system` from the same build; never `boot` alone.
- Before writing, compare the image's cmdline UUIDs with the live `blkid` output:
  `strings xiaomi-wayne-boot.img | grep pmos_root_uuid` against
  `blkid /dev/loop1p2` (or `adb shell blkid /dev/block/by-name/system`).
- Initramfs hardening (branch `fix/initramfs-root-uuid-fallback`): if the cmdline UUID
  is not found, fall back to `LABEL=pmOS_root` / `LABEL=pmOS_boot` with one clear
  warning, so a mismatched boot image degrades into a booting phone instead of a debug
  shell.

## Evidence trail

Live, 2026-12-26, via PC hop `devhamid@100.86.22.114` → USB `172.16.42.1` (telnet 23,
initramfs debug shell), after restoring `boot-p58-backup.img` to `mmcblk0p58` through the
identity gate (serial `884402d`, `boot -> /dev/block/mmcblk0p58`).
