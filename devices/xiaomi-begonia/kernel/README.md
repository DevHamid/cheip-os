# Kernel for Xiaomi Redmi Note 8 Pro (xiaomi-begonia)

The kernel is mainline Linux 6.16.4 from the postmarketOS mt6785-mainline tree,
plus the numbered patches in this folder and the out-of-tree modules tarball
in `../pmaports/linux-postmarketos-mediatek-mt6785/`.

## Pinned source

- Repository: https://gitlab.postmarketos.org/mt6785-mainline/linux
- Tag: `6.16.4-r0`
- Commit: `203a993f86cdd71d2936ee0f301f733f5a15afcd`
- Tarball:
  `https://gitlab.postmarketos.org/mt6785-mainline/linux/-/archive/203a993f86cdd71d2936ee0f301f733f5a15afcd/linux-203a993f86cdd71d2936ee0f301f733f5a15afcd.tar.gz`
- sha512 of that tarball:
  `c54b865b4de21b44d056083f29b6023546a449ec26be84c085679d1a16f291a18a20e6bd483daa039e96cbe5e9faa78a30c777056b2df444da40a6c9d7d37f5b`

The same commit and sha512 are in
`../pmaports/linux-postmarketos-mediatek-mt6785/APKBUILD`. `../build.sh`
checks the tarball sha512 before `pmbootstrap checksum` and stops if it does
not match. The older tag archive `linux-6.16.4-r0.tar.gz` has a different
top-level directory name and sha512 (`d65e1b9f...`); the build uses the
commit archive above, saved as `linux-203a993f...tar.gz`.

## Patches

There are 130 numbered patches (`0001-` to `0131-`; `0130` is not in this
folder). Notes on the touchscreen
patches, which changed during the first days on the phone:

- `0129-input-touchscreen-novatek-nvt-ts-offset1-range-retry.patch` adds a
  retry of the SPI read and drops out-of-range points. Its first version read
  from offset 1. That double-shifted the frame on begonia: the mainline
  regmap read already removes the status byte. The patch now parses from
  offset 0 and keeps the retry and range check.
- `0130-...offset0...patch` was an intermediate revert patch. It is removed
  because `0129` now parses from offset 0 by itself.
- `0131-input-touchscreen-novatek-nvt-ts-clamp-coords.patch` clamps the
  right and bottom edge coordinates to `max - 1` so the compositor keeps
  them inside the window.

The touchscreen still does not work correctly on the phone after these
patches. The current suspect is the firmware, not the parser: this unit is a
Tianma panel (`sys.panel.display=TIANMA` in stock) and the mainline device
tree asks for the CSOT firmware. The Tianma firmware test is still pending.
See `../PROGRESS.md`.

The kernel packages built during the port are `6.16.4-r109` (image version 3)
and `6.16.4-r111` (flashed later over apk, kernel `#112`, with `0131`). The
graphics session works with `#112`; touch does not.
