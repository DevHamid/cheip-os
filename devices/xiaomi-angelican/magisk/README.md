# Root on stock MIUI with Magisk v31.1 (for logs)

This is not part of the Cheip OS install. I used it to get root on the stock
MIUI system and collect logs (`../logs/README.md`) before Cheip OS boots.
The patched boot image and the Magisk app are not in this folder: both are
built from stock files (the official MIUI V12.0.14.0.QCSEUXM fastboot ROM,
`angelican_eea`, MD5 `045e97ab3c8fd2aac35eab67f7eb4568`).

## The patched boot image

The stock MIUI userland is 32-bit only (no `linker64`; the stock `init` is a
static 32-bit ARM binary). I patched the stock `boot.img` on WSL with Magisk
v31.1 `boot_patch.sh`, using the `armeabi-v7a` builds of `magiskinit`,
`magisk` and `init-ld` and an x86_64 `magiskboot` on the host:

- `KEEPVERITY=true`
- `KEEPFORCEENCRYPT=true`
- `PREINITDEVICE=cache` (from `magisk --preinit-device` on the phone; Magisk
  then finds `/cache/magisk` at boot)

Result: `new-boot.img`, 67 108 864 B, sha256
`409930a440f09b7a9c94ef5a9089708c1f6f569a90eb8fba15a912ebbb30212a`. The
kernel is untouched (`4.9.190-perf-g726745c074e7`).

Flash it in the bootloader (`fastboot flash boot new-boot.img`, then
`fastboot reboot`). To go back to plain stock, flash the stock `boot.img`
from the ROM; to remove root completely, flash the stock ROM with
`flash_all`.

## Giving ADB shell root

MIUI blocks `adb install` (`INSTALL_FAILED_USER_RESTRICTED`), so install the
Magisk v31.1 APK by hand on the phone (File Manager → Download →
`Magisk-v31.1.apk`, allowing the file manager to install unknown apps).
`adb shell su` gets `Permission denied` without a prompt: Magisk v31.1 has no
global "Apps and ADB" setting and treats shell (uid 2000) as Deny with no
notification.

1. Open Magisk → **Superuser** tab.
2. Tap the floating button **Grant Superuser** (bottom right corner).
3. In the app list, find **Shell** (`com.android.shell`, uid 2000) and tap it
   to grant it.
4. Go back. Check with `adb shell su -c id` →
   `uid=0(root) gid=0(root) context=u:r:magisk:s0`.

`magisk.db` then has the row
`uid=2000|policy=2|until=0|logging=1|notification=1` (2 = ALLOW). Before
that, `/cache/magisk.log` records `su: request rejected (2000)`.

## What `/cache/magisk.log` says

- `Magisk 31.1(31100) daemon started`, API level 29; `boot-complete triggered`;
  preinit dir `/cache/magisk`; settings `bootloop=0`; no modules.
- `lsetxattr '/sbin/setlockstate' 'u:object_r:system_file:s0': Read-only file
  system` and `post-fs-data: Magisk environment incomplete, abort`. Root and
  `su` work; Zygisk and modules are not available this way.

## Do not publish

Never commit the patched boot image, the raw logs or `magisk.db`: they are
built from stock files or contain device data (Wi-Fi SSIDs, BSSIDs and
similar). Only the hashes and this procedure belong in the repository.
