# Recovery zip (rom.zip)

One zip that a recovery can flash: `boot.img` plus the root filesystem, with a
backup of the boot partition taken before anything is written.

## Flash it

```sh
# phone in recovery (TWRP), USB connected
adb devices                 # must show the phone in "sideload" after the next step
adb sideload cheip-os-xiaomi-wayne-<version>.zip
```

**Use sideload, not "install from internal storage".** The zip writes the
userdata partition, and internal storage *is* that partition: a zip read from
there disappears while it is being written.

## What the zip does

1. Refuses to run on anything that is not a `wayne` (or its twin
   `jasmine_sprout`).
2. Copies the boot partition to `/sdcard/wayne-backup/boot-p58-<date>.img`
   and the first 16 MiB of userdata next to it.
3. Writes `boot.img`, reads it back, compares md5. Stops if it differs.
4. Streams `rootfs.img.gz` into the userdata partition.
5. Prints the md5 of the boot backup. It does not reboot on its own.

## Back to the old system

```sh
adb push /sdcard/wayne-backup/boot-p58-<date>.img /tmp/old-boot.img   # or pull
adb reboot bootloader
fastboot flash boot /tmp/old-boot.img
fastboot reboot
```

The old system partition (OpenWrt, MIUI, ...) is never touched by the zip; only
boot and userdata are. But the old *root filesystem* may have lived on
userdata, in which case it needs its own image back.

## Building one

The images come from the `ports` release (the "Port images" workflow). This
repository's `Recovery zip (rom.zip)` workflow downloads them, packs the zip
and puts it in the `wayne-rom` release:

```
Actions -> Recovery zip (rom.zip) -> Run workflow -> device: xiaomi-wayne
```

By hand:

```sh
sh tools/romzip/pack.sh boot.img rootfs.img 0.6.42 cheip-os-xiaomi-wayne-0.6.42.zip
```

## Testing it without a phone

```sh
sh tools/romzip/test.sh
```

Builds a synthetic boot image, packs a real zip, then runs the real installer
against fake partitions: it must refuse without a boot partition, back up boot
and userdata, write the image, verify it byte for byte and stream the system
image into userdata. Needs only `python3` — no zip tool, no root, no device.
