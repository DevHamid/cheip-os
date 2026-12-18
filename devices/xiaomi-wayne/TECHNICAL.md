# Xiaomi Mi 6X — technical notes

Everything here is about the build, the partitions and the parts that are
known to be hard on this SoC. What the phone can do is in `README.md`; which
subsystem is a device-tree line and which needs a driver nobody has written is
in `FEATURES.md`; how the port got here, with dates and run numbers, is in
`PROGRESS.md`.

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
  └─ shell-aarch64 job: cross-built Slint shell (skipped when ui = none)
  └─ image job (runs-on: inputs.runner — `ubuntu-24.04` by default,
       300 min timeout; `ubuntu-24.04-arm` when the x86_64 side of Alpine is
       mid-rebuild, because pmbootstrap's cross toolchain lives in an x86_64
       chroot and that chroot needs packages that may not be rebuilt yet)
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

Measured again for the **desktop** variant (`ui: cheip`, `ubuntu-24.04-arm`, run
49690148922, warm package cache): `shell-aarch64` 13 m 20 s, `image
(xiaomi-wayne)` 5 m 14 s. What came out is 360,088,836 B compressed against
115 MB for the console variant — 135 chunks, 1281 MiB of image data — plus a
24,076,288 B `boot.img`, published at version `0.6.42`.

Both variants publish under the same asset names in the `ports` release, so the
last build wins. Before flashing anything, read `xiaomi-wayne.version` and
compare `xiaomi-wayne.sha256` with what you downloaded: a console image and a
desktop image are 245 MB apart and nothing in the filename says which one you
have.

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
- **CPU DVFS: SOLVED and proven on hardware (2026-12-17).** `schedutil` is live:
  policy0 300 MHz–1.82 GHz, policy1 300 MHz–2.34 GHz; `dmesg` shows
  `qcom-clk-cpu-osm-sdm660 179c0000.clock-controller: pwrcl/perfcl: enabled`.
  The OSM no-TZ init path works on wayne, so PR239 + `0005-wayne-osm-no-tz` is
  the correct, landed fix (`0004` + `0005` in `kernel/`). See `CPUFREQ.md`.
- **Init is systemd, not OpenRC.** Verified on device: `/sbin/init ->
  /usr/lib/systemd/systemd`. Package `depends` and hooks must use systemctl /
  systemd units; an rc-update-only hook silently does nothing. The device
  package now detects systemd and enables units accordingly.
- **Console getty.** `getty@tty1.service` execs `agetty` (util-linux), absent in
  this image; it failed `203/EXEC` → start-limit-hit → no text on the panel (the
  "black screen after the boot log"). Fixed with a drop-in using busybox
  `/sbin/getty` (`getty-tty1-busybox.conf`).
- **Mobile data remains unproven.** The IPA v2.6L driver now binds and completes
  setup on-device after the BAM/SMMU fix, but no `rmnet`/`wwan` network
  interface appears. `mmcli -L` is empty and ModemManager says it cannot find a
  net port in the QMI modem. QMI DMS/UIM work. This is now a kernel-to-modem
  netdev/IPA integration problem, not the previously suspected missing IPA
  driver or SMMU fault. See the latest hardware result below.
- **Deep idle.** The `cpuidle.off=1` workaround has been **removed** (patch
  0002 keeps only the retention idle state per CPU, so nothing cpuidle can
  enter powers a CPU down; the flag is absent from the built images, verified
  on runs 49783269058 and 49789998345). What remains is hardware proof: the
  board must boot clean on the retention-only description across reboots, and
  the standby-current drop must be measured. Deep cluster states return with
  the PSCI power-domain series, not before.
- **Modem control plane: SIM/QMI works; mobile data remains open.** QMI DMS/UIM
  answer and the SIM is detected. ModemManager is installed and active, but it
  cannot create a modem because its QMI modem has no associated net port. The
  experimental IPA v2.6L driver now binds and clears setup; the BAM/SMMU fix is
  verified. No rmnet/wwan interface appears yet. This remains a netdev/IPA
  integration task, not merely a missing daemon. See [PROGRESS.md](PROGRESS.md).
- **Panel variants.** The Mi A2 DTS lists one panel (Tianma TL060FVXS16-00).
  If this phone shipped a BOE panel, the screen stays black on boot while
  everything else works — that is the single most likely first-boot surprise.

## IPA v2 port: DTS audit (verified statically, not yet on hardware)

The IPA v2 driver stack now **compiles** (run 50132750669, ipa2-port branch).
Before flashing, every DTS value was checked against the driver source and the
vendor device tree. Findings:

- **Compatible -> data.** `qcom,msm8953-ipa` maps to `ipa_data_v2_6L` in the
  driver's `ipa_match[]`, and the vendor DT reports `qcom,ipa-hw-ver = <6>`
  (IPA v2.6L). Correct pairing.
- **Register base.** The node uses `0x147c0000`. The vendor DT puts the IPA
  wrapper at `0x14780000` (size `0x4effc`), and `ipa_reg.c` remaps
  `res->start` with no offset -- so `0x147c0000` is only right if the register
  block sits at wrapper + `0x40000`. That is the same relationship mainline
  uses for sdm845 (`0x1e00000` wrapper, `0x1e40000` ipa-reg). Consistent, but
  still an inference: confirm with one boot and `dmesg | grep ipa`.
- **Register window size.** Largest register offset in `ipa_reg-v2.5.c` is
  `0x101c`, so the `0x2000` mapping is adequate.
- **Shared memory.** `ipa_mem.c` requires `ipa-shared` >= `smem_size`
  (`0x2000` for v2.6L). The memory-part table ends at `0x1ffc`, so `0x2000`
  fits exactly. Do not shrink it.
- **Interrupts.** `ipa` = SPI 333 EDGE_RISING, `dma` = SPI 432 LEVEL_HIGH.
  Both match the vendor DT and the mainline sdm845 pattern (ipa EDGE, second
  LEVEL). The driver only requests the `ipa` one by name.
- **Channel names.** `dma-names` = `ap_lan_rx cmd_tx ap_modem_tx ap_modem_rx`;
  `bam.c` calls `dma_request_chan(dev, data->channel_name)` and
  `ipa_data-v2.5.c` uses exactly those four names.
- **Power.** Driver wants clock `core` (present) and three interconnects named
  `memory`, `imem`, `config` (present). The vendor DT also lists
  `AGGR2_NOC_SMMU_CLK`; the driver does not request it, so it is unused -- if
  IPA DMA faults through the SMMU, that clock is the first suspect.
- **Compiled DTB.** Parsed the built `boot.img` DTB: the `ipa@147c0000` node
  carries reg `0x147c0000/0x2000 + 0x147c5000/0x2000`, both IRQ tuples, the
  clock, the four dma channels, `qcom,gsi-loader = "skip"` and `status = okay`.
  Neither the IPA nor the BAM range (`0x14784000 + 0x27000`) overlaps any
  other `/soc` node.

### Why the first IPA test needed a module
`CONFIG_QCOM_IPA=m`, so a boot-only image does not change the module in the
installed rootfs. The initial hardware test therefore installed the driver
module separately. For the BAM/SMMU retest, the currently installed module was
already the same driver source as run `50189297953`; that run changed the DTS,
not the IPA driver. Thus the matched-UUID boot-only image was sufficient to
verify the SMMU mapping without touching the rootfs.

## IPA v2 port: hardware progress (2026-12-18)

The BAM/SMMU fix is now **verified on the phone**. Run `50189297953` built the
boot image containing the fix. I parsed its appended FDT before flashing: both
`/soc@0/ipa@147c0000` and `/soc@0/dma-controller@14784000` carried the same
IOMMU stream IDs (`0x19c0`, `0x19c2`). The phone's previous live FDT had the
IPA mapping but no BAM mapping.

The 23,085,056-byte Android boot image was patched to the installed root/boot
UUIDs and written to **p58 only**. Before writing, a fresh full 64 MiB backup of
the current p58 was made at
`/boot/boot.p58.pre-smmu-50189297953-20261209-182241.img`; its SHA matched the
live partition exactly (`de6ca6a8…`). Readback of exactly the image length after
the write matched the staged image SHA (`dd77de17…`). No rootfs or userdata
partition was written. The phone rebooted into kernel `7.2.15-sdm660`.

After reboot, I manually loaded the already-installed `ipa.ko`. The live device
tree now shows IPA and BAM in IOMMU group 0 with the identical stream IDs. The
IPA driver reports `initialized` and `setup completed successfully`; within the
observed boot/test period there are **zero** SID `0x19c0` translation faults,
channel-3 transaction timeouts, or `-110` init-response timeouts. This validates
the BAM/SMMU fix. The driver still prints `unexpected init_completed response`;
its cause remains unresolved and it is not proof by itself that cellular works.

**Mobile data is still not working.** ModemManager is running but reports
`Failed to find a net port in the QMI modem`; `mmcli -L` finds no modem and no
`rmnet*`/`wwan*` interface exists. **Before the SSR probe**, QMI DMS read the IMEI and UIM reported the SIM
present/USIM ready; IPA sysfs reported version 2.6L, modem TX/RX endpoint IDs
4/5 and MAPv4 offload. After the SSR probe, QMI DMS began timing out. The
remaining modem-data issue is above the SMMU/DMA layer: determine why the IPA
modem netdev is not created and why the modem's QMI services stopped answering.

The remoteproc test hung, then a forced reboot eventually succeeded. SSH is back
on `7.2.15-sdm660`; QMI DMS and UIM respond again. On this clean boot, the
modem remoteproc reached `running` at ~31 s. I manually loaded `ipa` at ~150 s;
its driver initialized and setup completed but still produced
`unexpected init_completed response`. There is no `rmnet_ipa*` or other modem
netdev, and ModemManager still cannot find a QMI net port. No modem starting or
running SSR notification appears after that late module load. This strengthens
(but does not prove) the missed-modem-start-event hypothesis. Do not repeat the
remoteproc stop/start experiment; it hung, left QMI unresponsive until a full
reboot, and did not produce the interface. Next safe route: build an image with
IPA loaded from initramfs before the modem starts, then test it only with a
fresh verified p58 backup. The prior full 64 MiB backup remains intact; no
userdata was written. Screen blanking remains active.
I added `ipa` to the device's `modules-initfs` list on the source branch so the
IPA module (and its `modprobe` dependencies) is present/loaded before the modem
remoteproc starts. This is a hypothesis-driven change, not yet built or tested;
no phone partitions have been written for it. Next: CI-build a run-pinned image,
inspect its initramfs for IPA + required dependencies, then only test with an
exact fresh backup of p58 and a readback hash check.

The matching OpenWrt fix is concrete: `scripts/modem-boot-trigger.init` sets
QMI DMS online after the modem reaches PIL-online and before DPM/ModemManager;
`wayne-modem-ready` also revives DMS before its readiness poll. On this phone,
the DMS mode was actually `shutting-down`. Setting it online succeeded and
readback confirmed `online`, but NAS still reported searching/detached, data
capability 0, and no radio interface; no `rmnet_ipa*` appeared and `mmcli -L`
remained empty. Therefore DMS recovery is a real contributing fix, not a proven
standalone solution for the missing IPA netdev. I added a bounded systemd
oneshot that only changes the explicitly observed `shutting-down` state, verifies
the result, and orders before ModemManager. The run-50219120852 build includes it,
but the already installed rootfs on the device was not replaced by the boot-only
test, so the DMS unit is not yet present there. The boot-only artifact was
patched to the currently installed boot/root UUIDs and written only to p58; its
exact-length readback matched and a fresh 64 MiB rollback copy on `/boot` matched
the live partition before writing. After reboot the target USB gadget answers
ping but SSH/debug ports stay closed, so runtime state is unknown. The serial
console found on the PC belongs to a second Wayne running ImmortalWrt, not the
target. No userdata was touched; see `PROGRESS.md` for hashes and evidence.

Build 50213470933 (`5a37734`) was then verified by reading its artifacts rather
than by its status. The boot image's stage-1 initramfs carries
`ipa.ko.zst` and lists `ipa` in `/usr/lib/modules/initramfs.load`; the rootfs
carries `/usr/libexec/wayne-dms-online` and the unit file, and the package hook
logged `wayne-dms-online: systemctl enable ok`.

That image would still have booted without running the unit. The same package
log contains `* Removed '/etc/systemd/system/multi-user.target.wants/
wayne-dms-online.service'.`, and an ext4 directory-block scan of that `.wants`
inode finds no entry for the unit. The image build's systemd preset pass runs
after the device post-install and undoes a bare `systemctl enable` for any unit
without a preset line. The fix is a shipped preset file,
`/usr/lib/systemd/system-preset/90-wayne-dms-online.preset`, whose `enable` line
is the first match because it sorts after `90-systemd.preset` and before
`99-default.preset`. The post-install additionally records
`wayne-dms-online.service linked: yes|no` in `/etc/wayne-modem-control-plane`
so the image reports the outcome itself. This class of failure applies to every
unit a future device package enables without a preset line.

all 93 chunks in its active manifest passed length/SHA checks and reconstruct the
published `.img.xz` byte-for-byte. The boot image hash also matches the per-run
artifact. Run `50189297953` succeeded; the follow-up teardown patch still needs
CI. The cost-reduction workflows are on `main` (`f385c9d`). The previous Actions
422 has not recurred in a test build, because no new costly build has been
started since the cost controls were merged.


## CI resource controls (2026-12-18)
A read-only scan of the 100 most recent repository runs found at least 34
`Shell (test e screenshot)` runs (~12.30 runner-job hours), 30 `Sito installer`
runs (~4.24 hours), and 22 `Port images` runs (~11.70 hours) within the last
seven days. All 34 shell runs failed at the final optional screenshot upload to
`shell-dev`, after tests/builds had already run. The Actions billing-usage API
was not available to this token, so these are measured job durations, not a
billing statement.

Mitigations on `ipa2-port`: shell tests run only when shell sources,
translations or RELEASE change; same-ref duplicate shell and image builds cancel
older runs; Pages no longer redeploys for arbitrary `devices/**` changes (only
device/install metadata); the image workflow defaults to one device
(`xiaomi-wayne`); and failure to publish optional screenshots no longer marks
the shell test job failed. Workflow-only edits do not trigger costly test/deploy
jobs. Manual multi-device builds remain possible by explicitly entering more
codenames. These guardrails are live on `main` at commit `f385c9d`. The
workflow-only push triggered no costly jobs. They remain unexercised by a
relevant code change.
