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
p61  system           5.7 GiB   ← the other OS, untouched
p62  vendor
p64  userdata          48 GiB   ← the root filesystem
```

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

**fastboot** (`install.json`): `fastboot flash boot`, `fastboot flash userdata`.
Fine from a PC, one image at a time.

**Recovery zip** (`tools/romzip/`): one file, `adb sideload` from TWRP. It
backs up `p58` to `/sdcard/wayne-backup/` first, writes boot, reads it back and
compares md5, then streams the root filesystem into `p64`. It refuses to run on
a device that is not a wayne. Sideload is not a preference: internal storage
*is* `p64`, so a zip read from there would be overwritten by its own write.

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
