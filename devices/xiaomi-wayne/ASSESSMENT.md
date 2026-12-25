# Where the Mi 6X port actually stands

Written 2026-12-16 by the orchestrator, for the owner. This is the assessment
that was asked for: not a plan, not a wish list, but a statement of what is
proven, what is merely built, what was deliberately skipped, and what is waiting
on a phone.

Read `PROGRESS.md` for the dated evidence behind every line here. Read
`CHANGELOG.md` if you want the same story without the jargon.

## The one sentence version

The port builds, reproducibly, and its build chain is now trustworthy. Almost
nothing about it has been proven on the actual phone, because the phone has not
been flashed since the current image was made.

## Proven — with an artifact behind it

- **The kernel builds.** Run `49773650461` compiled `linux-xiaomi-wayne` from
  source with both device-tree patches and the config fragment applied, and
  produced an image. That is the first time a forced kernel rebuild has ever
  succeeded on this runner; before, the package cache answered "up to date" and
  the build was never really exercised.
- **The device-tree patches apply and compile.** `0001` (the Mi 6X board) and
  `0002` (retention-only idle states) are in `kernel/` and were part of that
  build.
- **The fuel gauge is enabled.** `CONFIG_BATTERY_PMI8998_FG=m` is in
  `kernel/config-additions`, the symbol exists at `drivers/power/supply/Kconfig:771`
  in the `wayne-cheip` tree, and the board enables `&pm660_fg` through
  `sdm660-xiaomi-jasmine.dts:257`. So the driver is built and its node is on.
- **The build chain is honest now.** Three defects that each produced a green
  run with no change in the artifact were found and fixed: the package cache
  skipping rebuilds, BTF breaking the kernel build, and a rolling release that
  made "the image" a moving target. Each is documented in `PROGRESS.md` with the
  run number that exposed it.

## Built, not proven

Everything here compiles and is in the image. None of it has run on hardware.

- **Idle without `cpuidle.off=1`.** The flag that disabled cpuidle entirely is
  gone, and the device tree keeps only the state that remembers its context.
  This is the single most consequential change in the current image: if the
  reasoning about the stall is right, standby power drops; if it is wrong, the
  phone does not resume. `CONFLICTS.md` row 1 is the reasoning, row 2 is why the
  proper PSCI fix replaces this later.
- **Retention-only idle states**, from the same patch.
- **THP on request instead of always.** A config choice for a 4 GB phone with
  zram. Defensible, unmeasured.
- **The fuel gauge driver**, built and enabled, never read.

## Deliberately skipped — and why

- **CPU frequency scaling (OSM, PR 239).** This is the biggest performance lever
  on the board and it is *not* in the image. The patch ships real voltage
  tables, so the old "undervolt" objection does not hold; but it adds
  `qcom,osm-no-tz` only for the sdm636 whyred board, and our board is the one
  whose bootloader leaves OSM unprogrammed. The clock node has no `status`
  property, so it would enable itself on probe. Merging it blind risks either a
  wasted boot or a partial initialisation. It is kept in
  `research/staged/0001-clk-qcom-sdm660-cpu-osm-driver.patch` with the exact
  condition for landing it. Full reasoning: `CONFLICTS.md` row 3, `CPUFREQ.md`.
- **IPA / mobile data.** The vendor firmware is IPA v2.6L; mainline's driver is
  v3.1+. They claim the same compatible string and cannot coexist. One family at
  a time, and the v2.6L port is a project, not a patch. `CONFLICTS.md` row 6.
- **BTF.** Off. It only buys BPF CO-RE tracing, which a phone does not use, and
  it broke the kernel build. `PROGRESS.md`, defect 1.
- **WCD9335 / WSA881X codecs.** Not pursued; the internal PM660L analog path is
  the one this board has. Two codec families on one card is a probe fight.
  `CONFLICTS.md` row 7.

## Blocked, and on what

- **Everything hardware.** The rootfs has never been mounted on the device. The
  artifact's structure is verified — GPT, `pmOS_root` ext4, a root inode that is
  a directory with `lib`, `share`, `bin` — but structure is not a mount. That
  needs a flash, and flashing is the owner's gate (`t_dfda7cce`).
- **Camera, audio, Bluetooth, mobile data.** All four are real ports rather than
  config flags, and none can be finished without a booted device to read `dmesg`
  from. They are sequenced behind DVFS and thermal because streaming a camera on
  a SoC with no cpufreq is a heat source with no governor.

## The honest summary

The build side of this port is in better shape than it has ever been: it is
reproducible, it is verified from artifacts rather than from run status, and its
failure modes are written down. The device side is unproven in almost every
respect, and no amount of further building will change that. The next real
information comes from one flash.

The riskiest single thing in the current image is the removal of
`cpuidle.off=1`. It is the right change on the evidence available, and it is the
one most likely to bite. Keep the previous image.

## 2026-12-16 — verified this run

- **Camera enablement proven in the artifact.** Run 49806492358 (head 1ec8d18)
  succeeded; its boot image sha `9e8ea549` was pulled and the DTB decoded from
  it. `camss@ca00020` and `cci@ca0c000` are present, with `qcom,sdm660-camss`.
  Werk sensor nodes: IMX486/IMX376 have no mainline driver, so none were
  invented (matches 0003).
- **Audio enablement already present — not a port.** The pmOS sdm660 base config
  (fetched from external-mirrors/pmaports, 6526 CONFIG lines) already sets
  `CONFIG_SND_SOC_SM8250=m`, `PINCTRL_LPASS_LPI=m`,
  `PINCTRL_SDM660_LPASS_LPI=m`, plus the QDSP6 stack and MSM8916 WCD analog/
  digital codecs. `sm8250.c:213` in the fork carries `qcom,sdm660-sndcard` and
  `sdm660-xiaomi-jasmine.dts:649` binds it. The audio worker's proposed config
  addition was redundant and not applied; a prior claim that audio is "the one
  genuine port" was corrected.
- **Bluetooth / Wi-Fi serdev nodes proven in the DTB.** Decoded DTB carries
  `qcom,wcn3990-bt` and `qcom,wcn3990-wifi`, with `serial@c1af000` (blsp2
  uart1) present. No kernel patch needed for the BT/Wi-Fi node presence.
- **Release `ports` verified current.** The 0003 build's release step refreshed
  it: release `xiaomi-wayne-boot.img` sha and `img.xz` sha exactly match the
  verified build's `sha256` file. Not stale.
- **`cpuidle.off=1` removal confirmed in artifacts.** Absent from the image
  cmdline (and from the header) in run 49806492358, continuing the earlier
  verification on runs 49783269058 (`64389f80`) and 49789998345
  (`5aab7d46`). Device.json and TECHNICAL.md stale claims corrected.

## 2026-12-16 — release `ports` artifacts verified byte-for-byte, offline

The owner gate exists because the first real flash (2026-12-15) got to the
initramfs debug shell and then the root filesystem did not mount — the packed
image was sparse. This run re-verified the *current* release `ports` artifacts
structurally, without a phone:

- `xiaomi-wayne-boot.img` — Android boot magic `ANDROID!`, page 4096,
  gzip kernel 11,805,196 B, ramdisk 11,257,938 B. sha256 `f20c4847…` matches the
  release's own `.sha256` file exactly.
- `xiaomi-wayne.img.xz` — sha256 `ea1b1642…` matches the release `.sha256`.
  Decompressed size 884,998,144 B. It is a **full GPT disk image**, not sparse:
  valid GPT header at LBA1 (`EFI PART`, rev 1.0, 128 entries), with two
  partitions, both carrying a valid ext4 superblock (magic `0xEF53`):
  - `pmOS_boot` — 487 MiB, 124,440 inodes
  - `pmOS_root` — 355 MiB, 45,360 inodes
  Both `pmOS_root` and `pmOS_boot` are exactly the labels pmbootstrap writes.

So the image that now sits in the release is the opposite of the one that
failed to mount: it is a plain GPT image with two valid ext4 filesystems, not a
sparse blob. That removes the *known* cause of the first mount failure. It does
not prove a mount — that still needs the flash — but it means the next flash is
not re-testing the same bug.

Note: the release was refreshed by a newer build (head af855ad4, run
49884685168) after the 0003 camera build, so its boot/kernel sha differs from
the earlier `9e8ea549`; the boot image still decodes the camera nodes (0003 is
in main, later runs include it).
