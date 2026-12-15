# Xiaomi Mi 6X — technical notes

Everything here is about the build, the partitions and the parts that are
known to be hard on this SoC. What the phone can do is in `README.md`; how the
port got here, with dates and run numbers, is in `PROGRESS.md`.

## Why this port is small

`wayne` (Mi 6X) and `jasmine_sprout` (Mi A2) are the same board: same SoC
(SDM660), same panel (Tianma TL060FVXS16-00, Novatek NT36672A touch), same
PMIC, same modem. postmarketOS already carries a Mi A2 port, so the device tree
here is 23 lines:

```
sdm660-xiaomi-wayne.dts
├── #include "sdm660-xiaomi-jasmine.dts"     the whole board
├── model / compatible                        "Xiaomi Mi 6X", "xiaomi,wayne"
├── &sound { model = "Xiaomi Mi 6X"; }         ALSA card name
└── &wifi { vdd-3.3-ch1-supply = <&vreg_l19a_3p3>; }
```

Anything the Mi A2 port gains, this phone gains with it.

## Build chain

```
.github/workflows/port-images.yml  (matrix: devices/xiaomi-wayne)
  └─ shell-aarch64 job: cross-built Slint shell
  └─ image job (ubuntu-24.04, 300 min timeout)
       └─ devices/xiaomi-wayne/build.sh <aports> <repo>
            └─ build/prepare-aports.sh
                 ├─ linux-postmarketos-qcom-sdm660 → linux-xiaomi-wayne
                 │    _flavor=xiaomi-wayne, config renamed,
                 │    kernel/*.patch added to source=,
                 │    kernel/config-additions appended
                 └─ device-xiaomi-wayne (APKBUILD, deviceinfo, modules-initfs)
       └─ pmbootstrap build --arch aarch64 linux-xiaomi-wayne
       └─ pmbootstrap -y install --zap  → rootfs image
       └─ pmbootstrap export → boot.img + xiaomi-wayne.img
       └─ release "ports": xiaomi-wayne-boot.img, xiaomi-wayne.img.xz,
          .sha256, .version, -manifest.json
```

Measured on a stock runner (`ubuntu-24.04`, run 49426033383, probe):

| step | time | size |
|---|---|---|
| sdm660 kernel from scratch | 2713 s | apk 41 MB |
| pmbootstrap work dir | — | 1.5 GB |
| ccache after the build | — | 648 MB |
| disk after everything | — | 84 GB free of 145 GB |

That is the whole answer to "does this need a 200 GB server": no.

The `image` job caches `$WORK/packages` per device, so a retry after a failure
in a later step does not re-pay the kernel build.

## Flash layout (measured on a real Mi 6X)

```
p56  modem firmware   192 MiB
p58  boot              64 MiB   ← boot.img
p61  system           5.7 GiB   ← rootfs.img, the whole postmarketOS disk image (886 MB)
p62  vendor
p64  userdata          48 GiB   ← Android's data. Never written by this port.
```

Cheip OS goes into `system`, not `userdata`. The image is 886 MB against a
5.7 GiB partition, and the initramfs supports the layout by design: it looks for
a nested partition table inside a partition, trying
`/dev/disk/by-partlabel/userdata`, then `/dev/disk/by-partlabel/system*`, then
every disk in `/proc/diskstats`, and takes the first where `kpartx -l` reports
two partitions and both `pmOS_boot` and `pmOS_root` resolve
(`main/postmarketos-initramfs/init_functions.sh`, `mount_subpartitions`). Ours
has exactly two.

`userdata` is left alone for two reasons: it is the user's data, and it is the
reason going back to Android is a reflash rather than a wipe. A wipe-based
installer forces a format on the way back — the phone returns to Android with a
foreign filesystem in `p64` and Android can only offer to erase it.

The cost of this choice: Android's own system image is replaced, so Android will
not boot until `p61` is restored from the stock ROM (`fastboot flash system`).
Data is unaffected either way.

`boot.img` is an Android boot image (`ANDROID!` magic), not a raw
`Image.gz-dtb`. mkbootimg parameters used by the port:

| field | offset |
|---|---|
| base | 0x00000000 |
| kernel | 0x00008000 |
| ramdisk | 0x01000000 |
| second | 0x00f00000 |
| tags | 0x00000100 |
| page size | 4096 |

## Two ways in

**fastboot** (`install.json`): `fastboot flash system`, `fastboot flash boot`.
Fine from a PC, one image at a time.

**Recovery zip** (`tools/romzip/`): one file, `adb sideload` from TWRP. It backs
up `p58` to `/sdcard/wayne-backup/` first (that backup now survives, because
`p64` is no longer written), checks the payload fits in `p61` *before* touching
anything, writes boot, reads it back and compares md5, streams the root
filesystem into `p61`, then reads the partition back at offset 512 and requires
`EFI PART` — so a sparse payload or a truncated write cannot report success. It
refuses to run on a device that is not a wayne, and refuses a payload that is
not gzip.

Sideload rather than "flash from internal storage" because internal storage is
`p64`: reading a zip from the partition being written is a race, and USB
streaming has no such problem.

`tools/romzip/test.sh` covers all of it without a phone: it packs with the real
packer, runs the real installer against fake partitions, and asserts that boot
matches byte for byte, that a sentinel in `userdata` is untouched, that an
oversized image is refused, and that the sparse refusal still bites.

## Firmware

Three kinds of blob exist for this phone, and they are not interchangeable:

| kind | use on mainline |
|---|---|
| WCN3990 Wi-Fi/BT (`board-2.bin`, `firmware-5.bin`, `a512_zap.mbn`) | **needed**, works |
| ADSP/CDSP (audio, sensors, modem DSP) | needed later, for audio |
| HALs, vendor libs, Android services from `/vendor` | **useless**: no Android userspace on mainline |

The Wi-Fi firmware is currently taken from the Mi A2 package. The board file
(BDF) is the part that might be product-specific: flaky 5 GHz or reconnect
crashes would point at the wrong BDF, not at the driver.

## Kernel

Two trees, kept in step:

- `DevHamid/linux-sdm660` branch `wayne-cheip` — a fork of
  `sdm660-mainline/linux` at tag `v7.2.15-sdm660` plus the wayne DTS. This is
  where kernel work happens.
- `devices/xiaomi-wayne/kernel/0001-*.patch` — the same change as a numbered
  patch, so it can go upstream and so the package can build from either.

Patch rules: one change per patch, header says what/why/how it was tested, and
`git apply --check` before pushing.

## Known hard parts

- **No CPU frequency scaling.** Verified: no OPPs on the CPU nodes, no sdm660
  entry in `qcom-cpufreq-nvmem`, no `clk-cpu-660.c` in the tree. The phone runs
  at fixed clocks. See `CPUFREQ.md` for the full picture and the plan.
- **`cpuidle.off=1`** stays in the kernel command line: the firmware's PSCI
  idle states stall this board. Cost: no deep idle, higher standby drain.
- **Modem.** sdm660 cellular is unsolved in mainline. Wi-Fi tablet, not a phone.
- **Panel variants.** The Mi A2 DTS lists one panel (Tianma TL060FVXS16-00).
  If this phone shipped a BOE panel, the screen stays black on boot while
  everything else works — that is the single most likely first-boot surprise.
