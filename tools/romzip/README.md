# Recovery zip (rom.zip)

One zip that a recovery can flash: `boot.img` plus the root filesystem, with a
backup of the boot partition taken before anything is written.

It writes **`boot` and `system`**. `userdata` is never touched, so the phone's
data survives the install and survives going back to Android.

## Flash it

```sh
# phone in recovery (TWRP), USB connected
adb devices                 # must show the phone in "sideload" after the next step
adb sideload cheip-os-xiaomi-wayne-<version>.zip
```

**Use sideload, not "install from internal storage".** Internal storage lives on
`userdata`, so a zip read from there is being read from a partition while a
recovery is juggling mounts; USB streaming has no such problem.

## What the zip does

1. Refuses to run on anything that is not a `wayne` (or its twin
   `jasmine_sprout`).
2. Unpacks, then checks the payload is gzip and that the image fits in `system`
   *before* writing a byte. An image bigger than the partition stops here.
3. Copies the boot partition to `/sdcard/wayne-backup/boot-p58-<date>.img`.
   That backup survives the install, because `userdata` is no longer written.
4. Writes `boot.img`, reads it back, compares md5. Stops if it differs.
5. Streams `rootfs.img.gz` into `system`, then reads the partition at offset 512
   and requires `EFI PART` — a sparse payload or a truncated write fails here
   instead of at boot.
6. Prints the md5 of the boot backup and says what it protected. It does not
   reboot on its own.

## Back to Android

```sh
fastboot flash boot   /path/to/boot-p58-<date>.img     # the zip made this backup
fastboot flash system <the stock ROM's system.img>
fastboot reboot
```

No format and no wipe: `userdata` was never written, so Android boots on its own
data. Android's *system* image was replaced, which is why `system` has to be
flashed back before Android will start.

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

Builds a synthetic boot image and a payload with a partition table, packs a real
zip, then runs the real installer against fake partitions. It must: refuse
without a boot partition, refuse an image larger than the partition, write boot
and verify it byte for byte, leave the sentinel bytes in `userdata` untouched,
and land a partition table in `system`. Also checks that the packer refuses a
sparse image. Needs only `python3` — no zip tool, no root, no device.
