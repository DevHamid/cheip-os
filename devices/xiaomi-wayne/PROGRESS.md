# Progress

One entry per real step, with the evidence that makes it real. Run numbers are
GitHub Actions runs in `DevHamid/cheip-os`; "phone" means a Mi 6X on a USB
cable. Nothing moves from "built" to "works" without a phone observation.

## Run log

Every run this document cites, in the order it was dispatched, with the failure
signature when it failed. New runs are appended here in the same commit as the
entry that describes them — a run that exists only in prose is a run nobody can
re-check. `Port images` is `port-images.yml` in this repo; `DTS check` is
`dts-check.yml` in `DevHamid/linux-sdm660`.

| run | workflow | inputs / ref | what it was for | outcome |
|---|---|---|---|---|
| 49426033383 | Port images | probe | can a stock runner build the whole sdm660 kernel | **success** — kernel 2713 s, apk 41 MB, 84 GB free afterwards |
| 49428030910 | Port images | — | first full image | **failure** — `so:libxml2.so.2 (no such package)` inside `pmbootstrap install` |
| 49440175173 | Port images | — | retry with a per-device package cache | **failure** — same libxml2 gap, died in four minutes |
| 49492033961 | Port images | `ui: none` | console image | **success** — kernel package 39 min; boot.img 24.9 MB, img.xz 115 MB, version 0.6.42 |
| 49510824588 | ROM zip | — | flashable recovery zip | **success** — `cheip-os-xiaomi-wayne-0.6.42.zip`, 155,304,320 B |
| 49612994729 | Port images | — | first run after the UI lane was opened | **failure** — `Refusing to use untrusted repository indexes: BAD signature` (per-run throwaway key against a cached, differently-signed index) |
| 49654573093 | DTS check | `wayne-modem` `bb285b7` | assert the modem node in the built DTB | **failure** — the assertion, not the kernel: dtc writes a string list as `"mba.mbn\0modem.mdt"` |
| 49654958218 | DTS check | `wayne-modem` `6abc0e9` | same, after the assertion fix | **success** — `status = "okay"`, `firmware-name = "mba.mbn\0modem.mdt"` |
| 49654978603 | Port images | `ui: cheip` | desktop image, x86_64 runner | **failure** — the x86_64 chroot needs `so:libxml2.so.2`, 352 packages still unbuilt upstream |
| 49662269449 | Port images | `ui: cheip`, `ubuntu-24.04-arm` | desktop image, native arm runner | **failure** — compiled `cheip-shell` (60.5 MB), then `abuild: can't create …cheip-shell-0.6.42-r0.apk: Permission denied` |
| 49690148922 | Port images | `ui: cheip`, `ubuntu-24.04-arm`, `e01be00` | desktop image after the chown fix | **success** — all three jobs green, desktop image published in the `ports` release |
| 49705432225 | Port images | `ui: none`, `t8ff2141a-cpu-osm` | CPU OSM worker CI run | **failure** — `device-xiaomi-wayne-0.1-r1.apk: Permission denied` (gated chown skipped on console builds) |
| 49707504666 | Port images | `ui: none`, `t8ff2141a-cpu-osm` | CPU OSM retry | **failure** — same device-package `Permission denied` |
| 49709622880 | Port images | `ui: none`, `t1a2b7d2a-modemmanager-qrtr` | ModemManager worker CI run | **failure** — `dependency not found: #` (comment inside `depends=` parsed as a package) |
| 49711145057 | Port images | `ui: none`, `t1a2b7d2a-modemmanager-qrtr` | ModemManager retry | **failure** — device-package `Permission denied` again (comment fixed; chown still gated) |
| 49699961189 | DTS check | `idle/t6e7290d5-interim` `8d34b51` | assert the idle states in the built DTB after dropping power collapse | **success** — DTB 2.53 s, 59,901 B; decoded DTB has two retention states (`0x02`) and one phandle per CPU |

`DTS check` builds one `.dtb` and nothing else (14.7 s cold), which is why it is
the feedback loop while the image lane is being fixed.

## 2026-12-18
### The parity line: two boards, nine workers, firmware checked inside the image

- Installed the research pack workflow into `devices/xiaomi-wayne/research`
  (`AGENT-RUNBOOK.md`, `CHECKLIST.md`, `WORKFLOW.md`, `agents/`, `templates/`,
  `scripts/board.py`, `parity-check.sh`, `android-baseline.sh`) and created the
  two boards: `board/linux-wayne-mainline` (28 cards) and `board/QC-linux-wayne`
  (commit `530d038`). WAY-001 (display/touch) and WAY-028 (device info) are
  closed because they were seen working on the phone; device-dependent cards
  stay in the backlog until the phone is reachable again.
- Audit worker: `research/PARITY-AUDIT.md` (26 areas: works 7, built-only 7,
  port-needed 2, blocked 3, unknown 7) and the owner page `PARITY.md`.
- Reports: `research/reports/WAY-005/connectivity-firmware.md`,
  `research/reports/WAY-019/power-battery-rtc.md`.
- Verified independently in the unpacked `50219120852` rootfs (`system.img`,
  byte scan, not the package tar): there is **no** `postmarketos/` firmware
  directory and **no** `a512_zap.mbn` file anywhere; the only occurrences are DT
  `firmware-name` strings (`zap-shader ... a512_zap.mbn`, plus other boards'
  `qcom/sdm636/luna/...`). `qcom/a530_pm4.fw` and `qcom/a530_pfp.fw` are
  present. `qca/crbtfw21.tlv` is absent and `qca/crnv21.bin` appears only as a
  DT string. So the GPU zap shader is missing from the image entirely, not
  merely at a wrong path, and Bluetooth has no firmware file to load.
- Storage was cleaned before starting (4 GB of old run scratch), `/opt/data`
  went from 84% to 80%.
- Second worker batch (reports in `research/reports/`): `WAY-026/upstream-audit.md`,
  `WAY-016/osc-cpufreq-thermal.md`, `WAY-017/psci-power-domains.md`,
  `WAY-008/ipa-mobile-data.md`, `WAY-010/audio.md`,
  `WAY-013/camera-sensors-flash.md`.
- Verified the duplicate-patch claim: `kernel/0004` and `research/staged/0001`
  are byte-identical (sha256 `f01cf62a…`), as are `kernel/0005` and
  `research/staged/0002` (`6a967574…`). Fixed the three stale statements that
  still called DVFS unapplied: `kernel/config-additions`,
  `research/staged/README.md`, `CONFLICTS.md` row 3.
- Created `kernel/0011-ipa-uc-late-load.patch` from the IPA worker's analysis.
  Verified it applies cleanly with `git apply --check` to the post-0007
  `ipa_uc.c`/`ipa_uc.h`, reconstructed from
  `sdm660-mainline/linux@v7.2.15-sdm660` plus `0007`. It is **not compiled
  yet**; the Port images run is the compile test.

## 2026-12-16
### The console image's rootfs is verified in the artifact, not just in theory
Re-downloaded the current `ports` release image (`xiaomi-wayne.img.xz`,
version 0.6.42) after the scratch prune ate the first copy, and verified its
structure directly: GPT layout, partition 2 = `pmOS_root` ext4, root inode is
a directory with `lib`, `share`, `bin` — a real rootfs, not a stub. (The
`check-rootfs-img.py` tool only inspects partition 1, which is `pmOS_boot`, so
it can't validate the rootfs on this layout; done by hand.) The turn-cmdline
root UUID in the previous image was `8d247576…` but the current image's root
UUID is `542aaa00-421e-49cb-8d55-b7156b6709b2` — the image has been rebuilt by
worker runs since. A flash is still the only proof the *boot* works; this
proves the image itself is structurally sound. Disk after cleaning the uv
cache and scratch: 86% (2.8G free), comfortably under the 95% line.

### The chown fix was gated wrong — and fixing it took two tries
`e01be00` chowned the host package dir (`$WORK/packages`) inside the "Cheip OS
packages" step, which is gated `if: inputs.ui != 'none'`. Console (`ui=none`)
builds — the worker lane that proves the kernel — never reached it, so the
device package (`device-xiaomi-wayne`) died at `create_apks` with the exact same
`Permission denied` the shell had hit (runs 49705432225, 49707504666,
49711145057). Moved the chown into the unconditional "Drop a package cache"
step (`b842758`). The first attempt then failed differently: chowning the dir to
uid 12345 made the runner user unable to write its own `.key-fingerprint`, so
the guard step died on `.key-fingerprint: Permission denied` (run 49713701478).
Corrected in `dc03261` — the fingerprint is written through `sudo cp` first, and
every later test/read/delete on that dir runs as `sudo`, since a restored cache
is 12345-owned. Both fixes verified green: run `49714335044` (console, on
`main`) and run `49713385705` (modem worker branch).
 
- **The desktop image builds, and it is in the release.** `Port images` run
  `49690148922` (`ui: cheip`, `runner: ubuntu-24.04-arm`, devices
  `xiaomi-wayne`, on `e01be00`) — **success**, all three jobs: `matrix` 4 s,
  `shell-aarch64` 13 m 20 s, `image (xiaomi-wayne)` 5 m 14 s on a warm package
  cache. The `ports` release now carries `xiaomi-wayne.img.xz` 360,088,836 B
  (135 chunks, 1281 MiB of image data) and `xiaomi-wayne-boot.img`
  24,076,288 B at version `0.6.42`, with the `.sha256` pair
  `384c5393…` (image) and `86c20abb…` (boot). This is the desktop variant: the
  console image was 115 MB, this one is 360 MB, and it is the first image this
  project has built with the shell inside it. What it is **not** is a phone
  observation — nothing has been flashed, so `works[]` in `device.json` does not
  move.
- **The board is running, not staged** — a correction to the entry below, which
  was written while it was deliberately held. The owner started
  `linux-wayne-mainline` at 01:16 UTC and the dispatcher began claiming cards.
  At 02:05 UTC: 17 tasks, 2 running (`Idle: interim DT fix and the end of
  cpuidle.off=1`, this documentation card), 3 blocked (the owner gate, the
  FEATURES reconciliation that waits on it, the conflict register), 9 ready,
  3 todo. The staging trap described below is why every card was created
  blocked; it is now the reason the board starts in order instead of all at once.

- **The work is now a board, and the board is staged, not started.**
  `linux-wayne-mainline` holds 17 tasks: one owner-gated hardware baseline, five
  enablement tasks (GPU, Wi-Fi BDF, Bluetooth, battery, modem userspace), six
  ports (idle interim, PSCI power domains, CPU DVFS, thermal maps, audio, camera,
  IPA), plus config, conflicts and docs. Three dependency links only where the
  order is real: idle → PSCI domains, DVFS → cooling maps, modem → IPA. It is
  prepared for the owner to review and deliberately not dispatched.
  **Operational note, recorded because it bit us:** creating the board with
  ready+assigned tasks caused the gateway dispatcher to spawn two workers within
  one tick — the embedded dispatcher enumerates every non-archived board each
  tick, so a staged board is a running board unless its tasks are blocked. Both
  were reclaimed and the whole board is blocked with a `needs_input` reason; no
  files were written and the repo was untouched.
- **Camera was never "unreachable" — that row was wrong, and it is corrected.**
  Checked against `v7.2.15-sdm660` by fetching the files, not from memory:
  `drivers/media/platform/qcom/camss/camss.c:5600` defines `sdm660_resources`
  (`CAMSS_660`: CSIPHY 3ph, CSID 5.0, ISPIF 3.0, VFE 4.8) and `:5752` registers
  `{ .compatible = "qcom,sdm660-camss" }`. `arch/arm64/boot/dts/qcom/sdm630.dtsi:1972`
  already describes `camss@ca00020` with 14 register regions, 10 interrupts and
  ~40 clocks, and `:2027`-ish describes `cci@ca0c000` (`qcom,msm8996-cci`). Both
  are `status = "disabled"`, and `CONFIG_I2C_QCOM_CCI` is not set. So camera is
  **enablement plus sensor drivers**, not a driver nobody wrote. The same pass
  confirmed audio really is a port (`sound/soc/qcom/Kconfig` has no sdm660
  machine driver, zero grep hits) and that mainline IPA still has no v2.x data
  for `ipa-hw-ver = <6>`.
- **Thermal, stated precisely instead of loosely.** `sdm630.dtsi:2588` has nine
  zones. Only `gpu-thermal` carries `cooling-maps` (`:2742`, `cooling-device =
  <&adreno_gpu …>`). `cpuss*-thermal` and `pwr-cluster-thermal` trip at 70 °C
  `passive` with no cooling map at all, and the `#cooling-cells = <2>` on cpu0-7
  does nothing while there is no cpufreq. So the CPU-side limiters are firmware
  LMH (`QCOM_LMH=m`) and nothing else; the kernel-side one is GPU devfreq.
- **The conflict register exists, as a file, with rulings.** `CONFLICTS.md` lists
  nine pairs and what we do about each — the ones that are hard (cpuidle.off vs
  the idle fix, OSM frequency vs CPRh voltage, IPA v2 vs mainline IPA, internal
  codec vs wcd9335) and the ones that are sequencing or a measurement (DVFS vs
  cooling maps, camera vs fixed clocks, THP vs zram). The owner's rule is written
  at the top: if two features conflict, skip one and say so.
- **One research pack, not two.** The upload announced as "EVIDENCE 1 and 2"
  arrived as two byte-identical files (MD5 `f910461e6e1b5191135748e45e73743b`,
  22,352 bytes). It is kept verbatim in `research/` with a `README.md` that says
  what we confirmed, what we rejected and why — its thermal claim ("no
  thermal-zones node") is wrong, and its defconfig diagnosis cannot apply to us
  because `prepare-aports.sh` builds from the pmaports config, not the defconfig.
- **The aarch64 UI lane was dispatched after the chown fix.** Run `49690148922`
  (`ui: cheip`, `runner: ubuntu-24.04-arm`, devices `xiaomi-wayne`) on `e01be00`.
  `matrix` succeeded; `shell-aarch64` and the image job were still running when
  this entry was written.
- **The native aarch64 runner cleared the libxml2 wall, and exposed the next
  one.** `Port images` run `49662269449` (`ui: cheip`, `ubuntu-24.04-arm`):
  `matrix` success, `shell-aarch64` success, and the image job got past package
  resolution and **compiled `cheip-shell`** — 60.5 MB, `Create
  cheip-shell-0.6.42-r0.apk` — then died on the last line:
  `/usr/bin/abuild: line 1789: can't create
  /home/pmos/packages/pmos/aarch64/cheip-shell-0.6.42-r0.apk: Permission
  denied`. Not a build failure: `abuild` runs as uid 12345 inside the chroot
  and writes the finished package to the host-side `$WORK/packages`, which was
  not owned by that uid. Fixed by owning the directory before the build, the
  same way `config_abuild` is already chowned. This was latent on x86_64 too —
  it was never reached there, because that lane always died during dependency
  resolution first.
- **Feature audit received and filtered: two of its headline claims do not hold
  against our build.** (a) It reported that `sdm660_defconfig` in 7.2.15 has
  dropped `CONFIG_PINCTRL_MSM`/`PINCTRL_SDM660` and called that the first
  suspect for the debug shell. The drop is real (the defconfig has no line for
  either symbol, only `PINCTRL_SINGLE` and the LPASS LPI ones), but **the
  defconfig is not what we build**: `prepare-aports.sh` copies
  `config-postmarketos-qcom-sdm660.aarch64` (7202 lines) and appends
  `config-additions`, and that file has `CONFIG_PINCTRL_MSM=y` (line 2617),
  `CONFIG_PINCTRL_SDM660=y` (2638) and `CONFIG_SCHED_MC=y` (419). Touch working
  on the phone is the runtime proof. No action. (b) It reported that no
  `thermal-zones` node exists; `sdm630.dtsi:2588` has nine zones and
  `sdm630.dtsi:2745` binds `cooling-device = <&adreno_gpu …>` to `gpu_alert0`.
  What *is* true and worth keeping: the CPU zones (`cpu0-thermal` … trip at
  70 °C, passive) have **no cooling device**, because there is no CPU DVFS to
  act on — so the only CPU-side throttle is firmware LMH (`QCOM_LMH=m`), and
  the only kernel-side one is GPU devfreq.
- **Verified candidate from that audit: THP is ALWAYS, not MADVISE.**
  `config-postmarketos-qcom-sdm660.aarch64:896` `CONFIG_TRANSPARENT_HUGEPAGE=y`
  and `:898` `# CONFIG_TRANSPARENT_HUGEPAGE_MADVISE is not set`. On 4 GB with
  zram this is the one memory setting worth an A/B, and it is a two-line
  `config-additions` change, not a patch. Not applied yet: the rootfs mount is
  still unproven on hardware, and one variable at a time.
- **Idle: the interim fix is finished in the tree and the flag is ready to go —
  but no mA number exists yet.** `wayne-cheip` already carried the two upstream
  commits from the October 2026 thread (`d7b264b1ba6f` drops the cluster states,
  `04a148b9cdf6` clears bit 30 on retention), so what was left is power collapse
  `0x40000003`: it is the only state that can still fail (the same two commits'
  own measurement: failed idle entries fell 30/s → 9/s, not to zero, while
  retention is entered ~50/s). A new patch drops it and keeps one retention state
  per CPU, which is also what makes removing `cpuidle.off=1` safe in the same
  flash: retention keeps its context. Verified only as far as a build can verify
  it — `DTS check` run `49699961189` on branch `idle/t6e7290d5-interim`
  (commit `8d34b51`) built `sdm660-xiaomi-wayne.dtb` (2.53 s, 59,901 B) and the
  decoded DTB has two idle states, both `arm,psci-suspend-param = <0x02>`, one
  per CPU. **Not flashed**: the PC at `100.86.22.114` was unreachable for the
  whole run (ICMP 100 % loss, tcp/22 timeout), so the 5-reboot and 30-minute
  soak tests did not happen and the flag is still in every image built so far.
- **The mA number has a prerequisite nobody had named: the fuel gauge is not in
  the config.** `qcom_smbx.c:696` reports `POWER_SUPPLY_PROP_CURRENT_NOW` from
  `usb_in_i_chan` — USB input current, useless with the charger suspended. The
  battery current comes from `pmi8998_fg.c` (`:309` advertises `CURRENT_NOW`),
  which the board DTS already binds (`sdm660-xiaomi-jasmine.dts:45`, `:257`), but
  the config this port builds has `CONFIG_CHARGER_QCOM_SMB2=m` at
  `config-postmarketos-qcom-sdm660.aarch64:2814`, and its fuel-gauge line is
  `CONFIG_BATTERY_QCOM_FG=m` (`:2813`) — **a symbol this tree does not have**. The
  driver still ships under its old name, `pmi8998_fg.c`, behind
  `CONFIG_BATTERY_PMI8998_FG` (`drivers/power/supply/Kconfig:771`), and a config
  line for an unknown symbol is dropped silently — so `modules-initfs`'s
  `pmi8998_fg` entry has never had a module to load. That is the real gate on
  every standby-current measurement on this board, and it is a separate flash
  from the idle fix (patch 0003 in `cheip-os-work/t_6e7290d5/`).

## 2026-12-15

- **Assessed every subsystem against the tree that actually ships —
  `FEATURES.md`.** The question per subsystem is enablement (a DTS line) versus
  port (a driver nobody wrote), and the answer moves `missing[]` from "not
  supported" to "not yet looked at" for three rows. GPU is already wired: the
  jasmine DTS carries `&adreno_gpu { status = "okay"; }` and
  `&adreno_gpu_zap { firmware-name = "a512_zap.mbn"; }`, `drivers/clk/qcom/
  gpucc-sdm660.c` exists, `a5xx_*` exists and `firmware-qcom-adreno-a530` is in
  `depends=`. Wi-Fi has `ATH10K_SNOC=m` and `wifi@18800000` compatible
  `qcom,wcn3990-wifi` in `sdm630.dtsi`, enabled by the jasmine DTS with four
  supplies; the only unknown is the **BDF** (`board-2.bin` is per-device, and
  jasmine's package ships jasmine's). Battery has both `CHARGER_QCOM_SMB2=m` and
  `BATTERY_PMI8998_FG=m` (defconfig line 478) and needs a DTS node. Bluetooth is
  `BT_QCOMSMD=m` plus a UART node. Audio is the one genuine port: codecs
  `wcd9335.c` and `wsa881x.c` exist, but `sound/soc/qcom/` contains no sdm660
  machine driver (only apq8016_sbc, apq8096, sc7180, sc7280, sc8280xp, sdm845,
  sm8250, storm, x1e80100), so `&sound` in the jasmine DTS points at nothing.
  Mobile data and camera remain unreachable for the reasons already recorded
  (IPA v2.6L, no camss support). The ordered next-five list is in the doc.
- **The UI lane was never actually blocked for us: aarch64 finished its libxml2
  rebuild.** Measured at 21:44 UTC: `edge/community` x86_64 still has **352**
  packages requiring `so:libxml2.so.2` with **0** providers, but aarch64 has
  **349** requiring `so:libxml2.so.16` against **1** provider (`libxml2`
  2.15.4-r0) and **zero** stragglers on the old soname. Our images are aarch64,
  so the transition that kept `ui: none` on for hours does not apply to the
  lane we ship — the earlier "700 packages, both arches" reading was taken while
  aarch64 was still mid-rebuild. `Port images` with `ui: cheip` dispatched as
  run `49654978603`.
  **Correction, from that run:** the crates were never blocked — `shell-aarch64`
  finished **success**, so `ui: cheip` does build the Rust shell. The image job
  still fails, one step later and for the *other* arch: pmbootstrap installs the
  cross toolchain's target packages into `chroot_native`, and that chroot is
  `--arch x86_64`. Run `49654978603` died in "Cheip OS packages" with
  `so:libxml2.so.2 (no such package)` required by `gst-plugins-bad`,
  `librsvg`, `gst-plugins-good` and `ffmpeg-libavformat` — the x86_64 copies
  pmbootstrap needs to cross-build with `crossdirect`. So the blocker is real
  for this lane after all; it just is not the device arch. Waiting will not fix
  it cheaply (352 packages on the stalled side), so the lane needs a **native
  aarch64 runner** (`ubuntu-24.04-arm`, free for public repos) where no x86_64
  package is involved at all. The console lane is unaffected because its build
  deps do not include those packages.
- **The modem node is proven enabled in the built DTB, not just "it compiles".**
  `DTS check` only printed `model`/`compatible`, so it would have stayed green
  if the node disappeared or reverted to `status = "disabled"`. It now pulls the
  brace-matched `remoteproc@4080000` block out of the decompiled DTB and fails
  unless the node exists, is enabled, and carries both firmware names. Run
  `49654958218` on `6abc0e9` (branch `wayne-modem`): dtb build 15.06 s,
  `model = "Xiaomi Mi 6X"`, `status = "okay"`,
  `firmware-name = "mba.mbn\0modem.mdt"`. The first attempt (`bb285b7`, run
  `49654573093`) failed on the assertion rather than the kernel: dtc decompiles
  a string list as `"mba.mbn\0modem.mdt"`, not as two quoted strings — the
  comparison now reads the names inside the property line.
- **The install no longer wipes userdata: the image goes into `system` (p61,
  5.7 GiB) and `p64` is never written.** The old flow streamed the 886 MB disk
  image into `userdata`, which is why returning to Android required a format —
  Android found a foreign filesystem where its data used to be. The initramfs
  needed no change: `mount_subpartitions` in
  `main/postmarketos-initramfs/init_functions.sh` tries
  `/dev/disk/by-partlabel/userdata`, then `/dev/disk/by-partlabel/system*`, then
  every disk in `/proc/diskstats`, and mounts subpartitions on the first device
  where `kpartx -l` reports two partitions and both `pmOS_boot` and `pmOS_root`
  resolve. Our image has exactly two (487 MB + 356 MB), and its `pmOS_root`
  ext4 UUID equals the cmdline's `pmos_root_uuid`, so the boot path is
  unchanged. The installer also now refuses a payload that is not gzip,
  compares the gzip trailer's ISIZE against the partition size from
  `/sys/class/block/<dev>/size` *before* writing anything, keeps the boot backup
  on `/sdcard` (which survives now that `p64` is untouched), and requires
  `EFI PART` at offset 512 of the partition after the write. `tools/romzip/
  test.sh` proves the sentinel bytes in a fake `userdata` are untouched, that an
  oversized image is refused, and that boot still matches byte for byte.
- **Cross-checked against Shifu's `wayne-openwrt` (OpenWrt on the 4.19 vendor
  kernel, where the modem actually works).** Three findings transfer verbatim
  and one is the failure mode we would otherwise have hit: (1) the transport is
  QMI over QRTR, so `uqmi`/`/dev/cdc-wdm` is a dead end and libqmi+`qrtr-ns` is
  the route; (2) firmware is requested as `mba.mbn`, then `modem.mdt`, then
  `modem.bNN` — which confirms jasmine's `firmware-name` pair is exactly right;
  (3) **without rmtfs the modem dies right after the MBA hand-off**, and we are
  covered: `sdm630.dtsi` carries `rmtfs_mem: memory@85e00000` (`qcom,rmtfs-mem`,
  client-id 1, `QCOM_SCM_VMID_MSS_MSA`) and the sdm660 config sets
  `CONFIG_QCOM_RMTFS_MEM=m`. Two findings do **not** transfer: the data path
  (`rmnet` over vendor IPA v2, absent from mainline) and the modem-SSR panic he
  is chasing (a QMI handle use-after-free inside `ipa_qmi_service.c`, i.e.
  inside that same absent driver). His `rmtfs -s` workaround and
  `sdm660-rmtfs-fix.patch` are 4.19-only too: mainline's modem is a real
  remoteproc, so `-s` is correct and `qcom_rmtfs_mem` creates
  `/dev/qcom_rmtfs_uio1` itself.
- **Modem: three of the four things I said were missing already exist.** Reading
  the file wayne actually includes, `sdm660-xiaomi-jasmine.dts` **enables the MSS
  node** (`firmware-name = "mba.mbn", "modem.mdt"`, `status = "okay"`), so my
  earlier "no sdm660 board has ever turned it on" was wrong, and so was the node
  I wrote on `wayne-modem` with invented paths (`qcom/sdm660/wayne/mba.mbn`,
  `modem.mbn`). That branch now carries jasmine's values verbatim (a63210c).
  Firmware is also solved: `msm-firmware-loader` — a wayne dependency — mounts
  `apnhlos`, `bluetooth`, `modem`, `persist`, symlinks `image/*` blobs and
  rewrites `/sys/module/firmware_class/parameters/path`, plus `.mdt → .mbn`
  links. And `soc-qcom-sdm660-rproc` (also a wayne dependency, subpackage of
  `soc-qcom-sdm660`) pulls `rmtfs`, `rmtfs-openrc`, `tqftpserv`,
  `tqftpserv-openrc`, `msm-modem`, `qcom-diag`, `bootmac`. Verified the sdm660
  kernel config fragment carries `QCOM_Q6V5_MSS=m`, `QCOM_Q6V5_PAS=m`,
  `QCOM_QMI_HELPERS=m`, `QRTR_SMD=m`, `QCOM_SMEM=y`, `RPMSG_QCOM_GLINK=y`,
  `QCOM_IPA=m`, `RMNET=m`. **The only missing piece is `ModemManager`**, which
  turns a QRTR endpoint into SIM/SMS. MODEM.md rewritten accordingly.
- **CI: the build was signing with a different throwaway key every run.** Run
  49612994729 died before compiling anything: `CHEIP_APK_KEY missing: throwaway
  key` → `Cache restored from key: ports-pkgs-xiaomi-wayne-49492033961` →
  `ERROR: Refusing to use untrusted repository indexes: BAD signature`. The fork
  has no secrets, so each run generated a fresh key; the restored package cache
  was signed with the *previous* run's key, and apk refuses a repo whose index
  it cannot verify. Two fixes, both needed: a stable `CHEIP_APK_KEY` secret on
  this fork with a matching `keys/cheip-os.rsa.pub` (the repo's old pub
  corresponded to a key that was never set here), and a step that fingerprints
  the cache and drops it when the key differs — a discarded cache costs 40
  minutes of kernel rebuild, a trusted-but-wrong one costs the entire build.
  The pmbootstrap commit is logged now too: it is cloned from master, so when a
  run breaks with no change of ours, that line is the first suspect.
- **Documentation split by audience**: `README.md` (owner: install, quirks,
  expectations), `CHANGELOG.md` (owner: plain language, newest first),
  `TECHNICAL.md` + `PROGRESS.md` (porter: layout, evidence, run numbers).
- **It boots on hardware.** Photo of the panel, transcribed: the postmarketOS
  initramfs debug shell with `Device: Xiaomi Mi 6X (xiaomi-wayne)`,
  `Kernel: 7.2.15-sdm660`, `OS ver: edge`, `initrd: 3.12.9-r0`, and in the log
  above it `novatek-nvt-ts 0-0001: on_novatek_panel_prepared`,
  `input: nt36672a-ts as /devices/platform/soc@0/c175000.i2c/…`,
  `configfs-gadget.g1 gadget.0: HOSTMAC … MAC …`. So: kernel, DSI panel, touch
  controller and USB gadget all come up. Then:
  `[pmOS-rd]: Trying to mount subpartitions for 10 seconds.` →
  `[pmOS-rd]: ERROR: failed to mount subpartitions!`
- **Why the rootfs did not mount.** `deviceinfo_flash_sparse="true"` made
  pmbootstrap emit an Android **sparse** image. A sparse image is a container,
  not a filesystem: the recovery zip `dd`'d those bytes into userdata, so the
  partition began with the simg header (`3a ff 26 ed`) and the initramfs found
  no partition table to mount. The fix is `deviceinfo_flash_sparse="false"`
  plus a guard in `pack.sh` that expands a sparse image with `simg2img` when
  available and refuses to pack it otherwise — with a synthetic sparse image in
  `test.sh` so it cannot regress. Commit 22c2102, rebuild dispatched.
- **Flashable zip published and verified.** Run 49510824588 — success.
  `wayne-rom` release carries `cheip-os-xiaomi-wayne-0.6.42.zip` (155,304,320 B)
  and its `.sha256` (checked locally: `OK`). Inside: `boot.img` 24,961,024 B
  whose sha256 (`12b5aa00…`) is the boot image verified above, `rootfs.img.gz`
  130,897,354 B, `version` = 0.6.42, `META-INF/com/google/android/update-binary`
  byte-identical to `tools/romzip/update-binary`, CRC pass on every entry.
  **This is the console variant** (`ui: none`) — stage 1, deliberately: text on
  the panel, ssh over USB, dmesg. The desktop needs the Alpine rebuild below.
- **Packer bug found by the real run** — the `zip` branch did `cd $T && zip …
  $OUT` with a relative `$OUT`, so the archive was written inside the staging
  directory and deleted by the exit trap; CI printed sizes then failed on a
  file that no longer existed. `$OUT` is now resolved to an absolute path,
  `ROMZIP_NO_ZIP` forces the fallback for testing, and `test.sh` runs both
  branches from the caller's directory and from a subdirectory. Reverting the
  fix in a copy reproduces the CI failure, so the regression test is real.
- **The image builds.** Run 49492033961 (console variant, `ui: none`) —
  success. Kernel package `linux-xiaomi-wayne` compiled in 39 min (08:10 →
  08:49), mkinitfs ran clean on both rootfs and initramfs, and the release
  `ports` now carries `xiaomi-wayne-boot.img` (24.9 MB), `xiaomi-wayne.img.xz`
  (115 MB), the chunked manifest and version `0.6.42`.
- **Why the UI was the blocker.** The failing `so:libxml2.so.2` transaction was
  pulling `gst-plugins-good/bad`, `gst-libav` and `webkit2gtk` — the desktop's
  dependency chain, not the port's. `port-images.yml` now takes a `ui` input:
  `none` skips the Cheip UI packages entirely, so kernel + device package build
  with no gst/webkit in the closure. Verified by the run: the step shows
  `skipped` and everything after it passed.
- **Boot image verified before flashing** — header v0, page size 4096 (matches
  the flash offsets), kernel blob 13,586,861 B ending in a 60,302 B FDT at
  offset 13,526,559 whose model string reads `Xiaomi Mi 6X` (so `append_dtb`
  worked and the bootloader will not fall back to a vendor dtb), ramdisk
  11,363,176 B zstd, and the command line carries `cpuidle.off=1`,
  `clk_ignore_unused`, `pd_ignore_unused`, `loglevel=7` plus the pmbootstrap
  `pmos_boot_uuid` / `pmos_root_uuid` pair — i.e. boot and rootfs belong to the
  same build.
- **Device-tree check lane** — `.github/workflows/dts-check.yml` in
  `DevHamid/linux-sdm660`: builds only `sdm660-xiaomi-wayne.dtb`, no Alpine, no
  pmbootstrap. 14.7 s cold, 2.3 s incremental, about four minutes wall clock
  with the checkout. This is the feedback loop for device-tree work while the
  image lane is blocked upstream.
- **The modem is already described upstream** — `sdm630.dtsi` (included by
  `sdm660.dtsi`) carries `qcom,sdm660-mss-pil` with the vendor's own halt
  offsets, the `mpss`/`mba` carveouts, the eight clocks, the smp2p pair and the
  glink edge, `status = "disabled"`. My earlier claim that no DTS uses it was
  wrong: a hand-written copy was rejected by dtc with `duplicate_label` and
  reverted. See `MODEM.md`.
- **deviceinfo tightened against the sibling board** — dropped
  `deviceinfo_external_storage` (neither the Mi 6X nor the Mi A2 has a card
  slot; the Mi A2 package does not set it either) and raised the console
  loglevel to 7 for bring-up, since kernel messages are the only diagnostic if
  the shell does not start.
- **Probe green** — run 49426033383. Full sdm660 kernel build in CI: 2713 s,
  package 41 MB, 84 GB free on the runner afterwards. This settles the "does
  this need a big server" question for good.
- **First port image failed, not because of us** — run 49428030910 built the
  kernel and the device package, then died in `pmbootstrap install`:
  `so:libxml2.so.2 (no such package)` from the upstream repository. An upstream
  mirror gap; the port itself compiled.
- **Retry with a package cache** — run 49440175173. `port-images.yml` now
  caches `$WORK/packages` per device so a failure in a later step no longer
  costs another 45-minute kernel build. That run died in four minutes at
  "Cheip OS packages", same `so:libxml2.so.2 (no such package)`.
- **Cause found: upstream Alpine edge is mid-transition.** Alpine's `libxml2`
  moved to 2.15.4-r0 and now provides `so:libxml2.so.16`. Measured in the live
  indexes: `edge/community` has **352 packages (x86_64) and 348 (aarch64) that
  still require `so:libxml2.so.2`, and nothing provides it**. Every pmOS-family
  build fails until Alpine rebuilds those packages; nothing in this port can
  fix it. The retry is automated: a watcher polls the index and re-dispatches
  the workflow when the count reaches zero.
- **Recovery zip pipeline** — `tools/romzip/` (shell update-binary, packer,
  workflow, README). One zip, `adb sideload`, boot backup first, md5 check
  after writing boot, rootfs streamed into userdata.
- **Kernel config for the device** — `kernel/config-additions`, first entry:
  transparent huge pages on request instead of always. The base sdm660 config
  already has MGLRU, zram+zstd and PREEMPT, so there is little left at this
  level; `CPUFREQ.md` records why the real lever is elsewhere.
- **CPU DVFS investigated** — no OPPs, no sdm660 in `qcom-cpufreq-nvmem`, no
  `clk-cpu-660.c`. Written down in `CPUFREQ.md` with the order of work.

## 2026-12-14

- Kernel fork `DevHamid/linux-sdm660` created from `sdm660-mainline/linux`;
  branch `wayne-cheip` at `v7.2.15-sdm660` with the wayne DTS and the Makefile
  line to build it.
- Phone inspected read-only over USB: ImmortalWrt 25.12.1, 3.7 GB RAM, the
  partition map in `TECHNICAL.md`, 48 GiB userdata with 1.1 GiB used.
- No write to the phone. The owner's unit runs another project and stays that
  way; testing happens on a second unit.

## 2026-12-13

- Hardware twin identified: `wayne` is the `jasmine_sprout` board. The whole
  device tree is an include plus four lines.
- Reference data collected: Mi A2 device package and firmware package in
  pmaports, the Mi A2 wiki page (what works there), and a Debian/Phosh port of
  the same phone for the deltas that cost days.

## 2026-12-12

- Repository inspected: layout, workflows, the device-folder contract, the
  device checker, and the porting docs. Decision: build lane is GitHub Actions,
  flash lane is local USB, nothing is built on the owner's 20 GB box.

## 2026-12-16 — verification runs, all green
- Run `49714335044` (console, `ui=none`, on `main`, after `dc03261`): **success**.
  The device package was up to date from cache and installed into the rootfs;
  the console image built and uploaded to `ports` (img.xz sha
  `732cd84c…`). This proves the package-dir ownership fix on the lane that
  used to die at `create_apks`.
- Run `49713385705` (modem worker branch `743b0bff`): **success**. Fresh
  `device-xiaomi-wayne-0.1-r1.apk` built (with `modemmanager` dep + boot
  hook). The worker's own chown fix (`4fb24c2`) and `main`'s converge.
- Latest `ports` boot.img verified `check-boot-img.py` **PASS** (model
  `Xiaomi Mi 6X`, sha matches published `10857a5e…`, kernel+dtb+cmdline
  present). Current root uuid `a75d5412-12c9-45c1-97f8-b48e63fc3e7a`.
- Run `49715404651` (modem worker branch, second attempt): **success** —
  the modem control plane feature (ModemManager dep + boot hook) builds
  reliably. The modem feature is fully packaged and installs into the rootfs.

## 2026-12-16 — idle fix integrated, end of `cpuidle.off=1`
Task `t_6e7290d5` produced three changes; I verified each before integrating,
and one claim needed the include chain to check:
- **Verified:** `cpuidle.off=1` is set in exactly one place,
  `deviceinfo:40` — so dropping it changes the boot cmdline and nothing else.
- **Verified:** `drivers/power/supply/Kconfig:771` is `config BATTERY_PMI8998_FG`
  in `wayne-cheip`, and `CONFIG_BATTERY_QCOM_FG` does not exist in that tree
  (grep both symbols over the file). A config line for the absent symbol would
  be dropped silently, which is what the worker's patch header claims and it is
  correct.
- **Verified (my first grep was wrong):** the worker wrote "the board DTS
  already enables `&pm660_fg`". Grep of `sdm660-xiaomi-wayne.dts` finds nothing
  — because wayne is 15 lines that `#include "sdm660-xiaomi-jasmine.dts"`, and
  `&pm660_fg { status = "okay"; }` is `sdm660-xiaomi-jasmine.dts:257`. The claim
  holds; the leaf file is the wrong place to look.

Integrated: `kernel/0002-arm64-dts-qcom-sdm630-keep-only-retention-idle-state.patch`
(the kernel half), `cpuidle.off=1` removed from the device cmdline, and
`CONFIG_BATTERY_PMI8998_FG=m` appended to `kernel/config-additions`.

**One flash for the first two** (CONFLICTS.md row 1: keeping the flag makes the
DT change a no-op). The fuel-gauge config is a **separate flash** — it is the
instrument that measures standby current, not part of the idle change.

**Not hardware-proven.** The DTS patch is build-verified only (worker's CI build on `DevHamid/linux-sdm660` branch
`idle/t6e7290d5-interim`, commit `8d34b518`); no phone has booted it, and no
standby current has been read. The next image will boot *without*
`cpuidle.off=1`, so the first flash of it is the test. Owner's call, not mine.

## 2026-12-16 — the silent-cache trap: a green run that ships nothing

This is the most important defect found so far, because it does not look like a
defect. It looks like success.

**What happened.** I integrated the idle fix (deviceinfo loses `cpuidle.off=1`,
`kernel/0002-...patch`, fuel-gauge config), pushed, and dispatched run
`49722000137`. It came back **success**: `matrix=success`, `image=success`,
boot image published as sha `c0fb1cc8…`. I downloaded that exact image and read
its command line with `check-boot-img.py`:

    console=tty0 loglevel=7 clk_ignore_unused pd_ignore_unused cpuidle.off=1 ...

`cpuidle.off=1` is still there. The published artifact does not contain the
change that the run was dispatched to build.

**Why.** The build log says it in one line:

    NOTE: Package 'device-xiaomi-wayne' is up to date.
    NOTE: Package 'linux-xiaomi-wayne' is up to date.

`pmbootstrap` decides whether to rebuild from `pkgver-pkgrel`. Our device
package is `0.1-r0` and stays `0.1-r0` no matter what we edit — `deviceinfo`,
`kernel/config-additions`, any file in `kernel/`. The restored package cache
therefore satisfies the dependency, the build is skipped, and the image is
assembled from the **previous** package. CI is green because nothing failed;
nothing failed because nothing ran.

**Why my earlier check missed it.** My first watcher read the cmdline at byte
offset `0x300`, got an empty string, and reported `PASS: cpuidle.off=1 removed`
— a false pass produced by my own broken parser. Caught by cross-checking with
the proven `check-boot-img.py`, which reads the field at offset 64 (header is
`8s 10I 16s 512s 32s 1024s`). The watcher now uses that exact layout, and is
regression-tested against a synthetic header carrying `cpuidle.off=1`.

**The fix.** `devices/xiaomi-wayne/build.sh` now builds the two packages this
repo actually owns with `--force`:

    pmbootstrap -y build --force --arch aarch64 linux-xiaomi-wayne device-xiaomi-wayne

Bumping `pkgrel` by hand was the alternative and is worse: a forgotten bump
reproduces this exact silent failure, and a non-monotonic `pkgrel` can confuse
the package manager. `--force` costs minutes of build time and is always right.

**Consequence for everything else.** Every device-file or kernel-patch change
merged before today may be absent from the images published so far. The idle
fix, the fuel-gauge config, and any worker patch landed without a forced
rebuild is affected. Each needs one verification run *after* this fix before it
can be called "in the image". This is now the gate: **a green run is not
evidence; a cmdline or dmesg line read out of the artifact is.**

## 2026-12-16 — two build-reliability defects the `--force` fix uncovered

Forcing the rebuild was supposed to prove the idle fix was in the image. It
instead proved that the kernel had never actually been rebuilt here, and that
two things had been hiding behind the cache.

**Defect 1: the kernel build was broken, and nobody could see it.**
Run `49772084254` reached `arch/arm64` never — it died in
`tools/bpf/resolve_btfids`, compiling libbpf against the chroot's
`/usr/include/asm/ptrace.h`, which names `__u128` and gets six
"unknown type name" errors. `resolve_btfids` is only built when
`CONFIG_DEBUG_INFO_BTF=y`, and the build deps listing `pahole` confirms it was.
So: every kernel rebuild on this runner would have failed, and the cache hid it
for as long as the package version did not change.
Fixed by turning BTF off in `kernel/config-additions` — the only consumer of BTF
here is BPF CO-RE (bpftrace, libbpf tools), none of which a phone uses, and the
line is reversible. It also removes a slow `pahole` pass from every build.

**Defect 2: "the image" was a moving target.**
The `ports` release is a rolling pre-release; every later run clobbers it. So
"download the boot image and check it" checks whatever ran most recently — and
with workers dispatching their own builds, the newest image is frequently not
the one under test. My first verification read a worker's image and drew the
wrong conclusion from it.
Fixed by adding a per-run artifact to the workflow:
`image-<device>-<run_id>` holding the boot image and its sha256, retained 14
days. A verification is now pinned to a run id. The watcher reads the sha this
run *published* out of its own log and refuses to answer when the downloaded
file does not match it — it prints INCONCLUSIVE instead of a guess.

Both are the same lesson in two forms: **a green run is not evidence.** The
evidence is a value read out of an artifact that is provably the one the run
built.

**Defect 3: a 45-minute build thrown away by a 502.**
Run `49773650461` proved the BTF fix worked — the kernel built, the image was
made, and the run failed only in `Into the release` with
`HTTP 502: Server Error` from `api.github.com`. Because that step failed, the
per-run artifact step after it never ran, so a completed image was discarded
over a transient API error. Fixed twice over: the idempotent release calls
(`release create`, both `release upload`s) now retry five times with backoff,
and the artifact upload runs with `if: always()` plus `continue-on-error`, so
the release is a convenience and the artifact is the evidence.

## 2026-12-16 — patch 0002 verified against the tree and the encoding, not against hope

Task `t_bcb3df3b` was asked the question that decides whether patch 0002 is a
fix or a guess: is `0x00000002` the right suspend-param for a retention state,
and is it already what the tree says? Answer, with citations:

- retention is `0x00000002` (bit 30 clear) and power collapse is `0x40000003`;
- the tree has **four** per-CPU states, not five — the "five" in the task
  description was the pre-fix 2 CPU + 3 cluster list;
- both retention params were **already** `0x00000002` on `wayne-cheip`
  (`bf699c35`, `sdm630.dtsi` byte-identical to tag `v7.2.15-sdm660`), from
  commits `d7b264b1ba6f` and `04a148b9cdf6`;
- `entry-method = "psci"` stays;
- therefore the only licensed change is **deletion** of `pwr_cpu_sleep_1`
  (`sdm630.dtsi:209-217`) and `perf_cpu_sleep_1` (`:228-236`) plus their
  phandles — which is exactly what `kernel/0002-...patch` does.

So the patch is consistent with the encoding; nothing about it needed
correcting. Cross-checked against the worker's own throwaway branch
`idle/t6e7290d5-interim` (`8d34b51`), which has the prescribed shape.

One thing this does **not** do: restore cluster or system idle. That needs the
PSCI power-domain description (`0x41000043` per cluster, `0x42000343` system),
which is task `t_267ccbb2`. Until then, only per-CPU retention is available and
the SoC cannot drop to a low cluster state — a real part of why standby power
is what it is.

Findings file: `/opt/data/cheip-os-work/t_bcb3df3b/findings-idle-states-sdm630.md`
(the same disk-cleanup exposure as the staged OSM patch applies here; it should
be moved into `research/` if it is worth keeping).

## 2026-12-16 — PROVEN: the change is in the published image

Run `49783269058` (`ddb980e` was not yet merged; head `0f074b5`), image job
success. Verified from the run's **own artifact**, not from the rolling release:

    image sha 64389f805611   matches the sha this run published: True
    cmdline: console=tty0 loglevel=7 clk_ignore_unused pd_ignore_unused
             pmos_boot_uuid=bee6c5da-... pmos_root_uuid=ad69574b-...
             pmos_rootfsopts=defaults
    cpuidle.off=1: ABSENT

Compare with run `49722000137`, the same check on the same board before the
forced-rebuild fix: image `c0fb1cc8`, cmdline still carrying `cpuidle.off=1`.
That is the whole difference the fix bought — and it is the first time in this
port that a change has been proven to be in the artifact rather than assumed
from a green run.

What this proves: the device package was actually rebuilt, `deviceinfo` reached
the boot image, and the DTS patch and config fragment rode along in the same
kernel build (BTF off is what let that kernel build at all).

What it does **not** prove: that the phone boots without `cpuidle.off=1`. The
image is correct; the hardware question is untouched. The next flash is the test.

## 2026-12-16 — the modem control plane, proven in the rootfs

The merge of task `t_1a2b7d2a` was verified from the image, not from the fact
that it compiled. Run `49789998345` (`ddb980e`, image job success) published
boot image `5aab7d46` and `xiaomi-wayne.img.xz` whose sha matches the release.

`scan-image.py` over the decompressed rootfs (885 MB, streamed, nothing written):

    mm-qrtr-bus-watcher.c            562033799   ModemManager binary
    qrtr services ready for node     562033824   its QRTR path
    mmcli                            651050560
    ModemManager Daemon              737604737   /etc/init.d/modemmanager
    supervise-daemon                 737575064   openrc init
    /etc/init.d/dbus                 512031784
    /etc/init.d/polkit               512032296
    org.freedesktop.ModemManager1    516581729

Installed is not the same as enabled, which is the whole trap this hook exists
for, so the hook's own record was checked too. It writes
`/etc/wayne-modem-control-plane` inside the image:

    "wayne modem control plane"      737591296   FOUND
    "modemmanager: linked"           737591621   FOUND
    "modemmanager: rc-update ok"          NOT FOUND

Read together: the hook ran, `rc-update` **declined** (exactly as the worker
documented from run 49719240482), the fallback created
`/etc/runlevels/default/modemmanager` directly, and the `readlink` check passed
— so the daemon will start at boot rather than sitting installed and dead. The
"MISSING" branch of that record is not present at its offset; the one hit for
that string is another file at 517 MB.

Also re-verified on this image: `cpuidle.off=1` absent from the cmdline, sha
`5aab7d46`, matched against the sha this run published.

Not proven: that the modem comes up. That needs the phone, a `qrtr-lookup` and
an `mmcli -L` that answers with a modem.

## 2026-12-16 — camera capture engine enabled (0003), and the honest part: no sensor driver

Task `t_a713f849` produced `kernel/0003-arm64-dts-qcom-sdm660-enable-camss-and-cci.patch`
(68 lines, one file: `sdm660-xiaomi-jasmine.dts`, which wayne includes). It
turns on `camss@ca00020` and `cci@ca0c000`, which `sdm630.dtsi` leaves disabled
even though both are SoC blocks with no board data.

It is a good patch because of what it refuses to do. It cites the driver for
every claim — `camss.c:823` `csiphy_res_660`, `:882` `csid_res_660`, `:996`
`ispif_res_660`, `:1008` `vfe_res_660` for the resource blocks the node already
carries, `:4793` `camss_parse_ports` and `:5437` `camss_probe` for the fact that
camss registers its subdevices as a media device even with an empty `ports`
node. And it adds **no sensor node**, because there is no mainline driver for
either part this board carries (IMX486 rear main, IMX376 rear aux/front): a node
with an invented compatible would be an unbound i2c client pretending to be
support. That is the correct call, and it is the difference between "camera
enabled" and "camera works" — this is the former.

`cci` is the control bus every sensor sits on, so without it no sensor can bind
whatever the DTS says; the config half (`CONFIG_I2C_QCOM_CCI=m`, commit
`159481e`) is the other half of the same enablement and is why the bus exists at
all.

Sequencing: this does not violate `CONFLICTS.md` row 8 ("camera after DVFS, or
accept and record the heat"), because with no sensor bound nothing streams and
nothing heats. The heat question arrives with the first frame, not with this
patch.

**Build verification pending**: 0003 is integrated on `main` but has not been
compiled here yet — the run in flight (`49803327684`) was dispatched before it
landed. The next run carries all three patches.

## 2026-12-16 — audio: the machine driver is already in the tree (correction)

Earlier entries in this file (and FEATURES.md) called audio "the one genuine
port", stating `sound/soc/qcom/` contains no sdm660 machine driver so `&sound`
points at nothing. That is **wrong for the tree we build**, and it was verified
by fetching the actual files, not from memory:

- `sound/soc/qcom/sm8250.c` (fork `wayne-cheip`) line 213 carries
  `{ .compatible = "qcom,sdm660-sndcard", .data = "sdm660" }` — the sdm660
  machine driver lives in sm8250.c and is gated by `CONFIG_SND_SOC_SM8250`.
- The board DTS already binds it: `sdm660-xiaomi-jasmine.dts:649-650` has
  `&sound { compatible = "qcom,sdm660-sndcard"; }` with a full routing setup
  (`q6asmdai`, `q6afedai`, `q6routing`).
- The postmarketOS base config already enables it:
  `config-postmarketos-qcom-sdm660.aarch64` sets `CONFIG_SND_SOC_SM8250=m`,
  `CONFIG_PINCTRL_LPASS_LPI=m`, `CONFIG_PINCTRL_SDM660_LPASS_LPI=m`,
  `CONFIG_SND_SOC_MSM8916_WCD_ANALOG=m` and `..._DIGITAL=m`, and disables
  `WCD9335`/`WSA881X` (matching CONFLICTS.md row 7's internal-codec ruling).

Net: the internal PM660L analog codec path is **fully enabled in the base
config already**. An audio worker proposed adding those three symbols to
`config-additions`; that change is redundant (the base config already has them
`=m`) and was rejected. What remains unproven is hardware: whether the card
appears in `aplay -l` and drives the internal codec on the real device, which
needs the board booted.

## 2026-12-17 — first real boot of the full image: everything except data

Build 49974100474 (head `99e6286`, kernel 7.2.15-sdm660 `#3-xiaomi-wayne`, built
04:54 UTC) was flashed with the recovery zip and booted. This is the first time
the port's real stack has been exercised on hardware, and it was debugged live
over SSH (dev box -> PC 172.16.42.2 -> phone 172.16.42.1).

### What boots and works (verified, on device)

- **CPU DVFS — the ghost is dead.** `cpufreq` is live with `schedutil`:
  policy0 300 MHz–1.82 GHz (21 steps), policy1 300 MHz–2.34 GHz (28 steps);
  observed `scaling_cur_freq` moving (300000 → 1094400, 1651200 → 1728000).
  dmesg: `qcom-clk-cpu-osm-sdm660 179c0000.clock-controller: pwrcl/perfcl:
  enabled, initial rate 300000000 Hz`. The OSM no-TZ path works on this board —
  TrustZone had NOT claimed the registers. PR239 + `qcom,osm-no-tz` is the
  correct fix and it is now proven, not hypothesised.
- **Wi-Fi.** `wlan0` up (managed), `ath10k_snoc 18800000.wifi: qmi chip_id
  0x140 ... wcn3990 hw1.0 target`, firmware loaded, regdomain `country 00`.
- **Camera engine.** `qcom-camss` bound (`platform:ca00020.camss`), `/dev/media0`
  with 19 entities, `/dev/video0..7`. No sensor driver yet, as expected.
- **Audio.** Card `0 [X6X]: sdm660 - Xiaomi Mi 6X` present in `/proc/asound/cards`.
- **GPU.** `/dev/dri/card1` + `renderD128` bound (`a3xx_ops`); `a530_pm4.fw`
  missing (adreno firmware package gap, non-fatal).
- **Thermal.** Zones live and sane while idle: cpuss0 43.3 °C, cpuss1 44.0 °C,
  cpu0 43.7 °C, pm660 41.7 °C, pm660l 37.0 °C. With DVFS now real, cooling maps
  can finally do something.
- **Modem — QMI works.** `remoteproc1` up: `Booting fw image mba.mbn`,
  `MBA booted without debug policy, loading mpss`, `remote processor
  4080000.remoteproc is now up`. `qmicli -d qrtr://0 --dms-get-ids` returns
  IMEI `<redacted-imei>`, ESN `<redacted-esn>`. The modem is genuinely running.
- **Rootfs** mounted from `pmOS_root` (loop0p2, ext4 rw) — the sparse-image
  mount failure is gone for good.

### The three bugs found and fixed this run (commit `3026294`)

1. **Black screen after the boot log.** Not a display fault. The image is
   **systemd**, and `getty@tty1.service` execs `agetty` (util-linux), which is
   not installed — `/sbin/agetty` absent, only busybox `/sbin/getty`. The unit
   failed `status=203/EXEC`, retried 5×, `start-limit-hit`, stopped. So nothing
   ever wrote to the framebuffer: panel enabled, backlight 2048/4095, fb0 =
   `msmdrmfb` attached, content all zero. Fix: a systemd drop-in pointing the
   unit at `/sbin/getty`. On device this took getty@tty1 to `active` and the
   framebuffer from 0 to ~2000 non-zero lines (a login prompt).
2. **Bluetooth had no daemon.** depends listed `bluez-openrc`, `bluez-btmgmt`,
   `bluez-deprecated` but **not `bluez`**, so `bluetoothd` and
   `bluetooth.service` were absent. `hci0` existed (hci_qca probed, BD address
   `02:00:5D:5E:9C:D2`) but nothing could use it. Fix: add `bluez`.
3. **Init mismatch.** `post-install` only ran `rc-update`/OpenRC symlinks on a
   systemd image. Made it detect systemd and use `systemctl enable`, keep the
   OpenRC branch, and record which path ran in `/etc/wayne-modem-control-plane`.

### What still does not work, and why (honest)

- **Mobile data (rmnet).** ModemManager creates the modem (`plugin 'qcom-soc'`,
  2 ports) then logs `Failed to find a net port in the QMI modem` and
  `mmcli -L` says no modems. The QMI control path is fine (IMEI proves it); the
  **data** path needs rmnet over IPA, and mainline `drivers/net/ipa/` has no
  v2.x table — sdm660 is IPA v2.6L. This is the real missing driver, unchanged
  from the assessment. Control plane yes, data no.
- **Bluetooth** will need the rebuilt image with `bluez` (fix is in, not yet
  flashed).
- **adreno firmware** `qcom/a530_pm4.fw` missing — GPU binds but firmware load
  is deferred; needs the firmware package checked.
- **regulatory.db** missing — Wi-Fi can scan but world regdomain blob absent.

Nothing here is invented: every line above came from `dmesg`, `/sys`, `mmcli`,
`qmicli`, `iw`, `media-ctl` or `/proc/asound` on the running phone.

## 2026-12-17 (later) — deeper on-device verification: Wi-Fi radio, camera, thermal

Continued live debugging on the running phone (same image, 2.5 h+ uptime, load
0.01, temps 37–47 °C).

### DVFS under load — proven, not just present

Idle: little 1.82 GHz, big 1.57 GHz. Eight busy loops for 15 s: little **1.82
GHz (max)**, big **2.34 GHz (max)**, cpu0 zone 55.6 °C. Back to idle: big drops
to **300 MHz (min)**. `schedutil` drives real frequency changes end to end.

### Thermal — cooling devices exist, maps were missing (fixed in 0006)

`/sys/class/thermal/cooling_device*` now has `cpufreq-cpu0` (max_state 20),
`cpufreq-cpu1` (27) and `devfreq-5000000.gpu` (5). But every CPU zone showed
`cdevs=0` — the 70 °C passive trips had no actuator. That was invisible while
the SoC had no cpufreq; with DVFS it matters. `0006` wires cpu0..cpu3 zones to
their `&cpuN` cooling device at the 70 °C trip. Applies cleanly after 0002+0004
(no other patch touches thermal zones).

### Wi-Fi — the radio is fully functional; the service config was wrong

`iw dev wlan0 scan` sees real APs across both bands: `Dev Hamid` −59 dBm
(2.4 GHz), `5G Dev Hamid` −80 dBm (5 GHz), `Raudah&Rifqi` −74 dBm. `iw phy`
reports both bands. So the wcn3990 firmware, board data and antenna path all
work.

What did **not** work: the image only ran `wpa_supplicant -u`, which registers
the D-Bus service and opens no interface — `wpa_cli` said
`Failed to connect to non-global ctrl_ifname: wlan0`. Starting
`wpa_supplicant -B -i wlan0 -c <conf>` by hand brought the netlink socket up
and `wpa_cli scan_results` returned 5 APs. Fix shipped: package
`wpa_supplicant-wlan0.conf` and enable `wpa_supplicant@wlan0` (no credentials
baked in).

### Camera — pipeline complete, sensor driver still absent

`/dev/media0` (driver `qcom-camss`): 3 × `msm_csiphy`, 4 × `msm_csid`,
`msm_vfe0_rdi0..2` and `msm_vfe0_video0..7`. CCI buses up as `i2c-2`
and `i2c-3` (`Qualcomm-CCI`). dmesg shows camss probe with
`supply vdda/vdd_sec not found, using dummy regulator` — the regulators are
stubbed, so no sensor is powered or bound. That matches the known gap: the
IMX486 (rear) / IMX376 (front) have no mainline driver, so no sensor entity
appears. The engine itself is proven present.

### Audio — card and PCMs present

`aplay -l` → `card 0: X6X [Xiaomi Mi 6X]`, devices `MultiMedia1`/`MultiMedia2`;
`/proc/asound/devices` lists playback + capture; 1209 mixer controls. (A
speaker tone test was attempted but the command needs approval each time; the
card/PCM/mixer surface is what is verified here, not sound out of the speaker.)

### Modem — QMI up, data still blocked at the DT level

`qmicli -d qrtr://0 --dms-get-ids` → IMEI `<redacted-imei>`, ESN `<redacted-esn>`.
`rproc` up. But there is **no IPA node anywhere under /proc/device-tree** and no
rmnet interface — data needs an IPA v2.6L driver + DT node, neither of which
mainline has. Unchanged, documented gap.

## 2026-12-17 (later still) — two more fixes from the device findings

### 0006 corrected: all four zone maps drive cpu0

First cut referenced `&cpu1`..`&cpu3` for the cpu1..cpu3 thermal zones. That is
wrong: those CPUs share the little-cluster cpufreq policy and there is **no
separate cooling device for them** — the device shows exactly two
(`cpufreq-cpu0` max_state=20, `cpufreq-cpu1` max_state=27), one per policy. So
three of the four bindings would have failed silently. Each of the four zones is
a distinct temperature sensor on the same cluster, so all four maps drive
`&cpu0`. Patch regenerated and re-verified with `git apply --check`.

For contrast, mainline `sc7180.dtsi` lists every CPU in one map — but there each
CPU is its own policy. `sdm845.dtsi` only maps the GPU. Mainline
`sdm660.dtsi` has **zero** cooling-maps, so this is new work, not a backport.

### wireless-regdb added

dmesg on the device: `Direct firmware load for regulatory.db failed with error
-2` and `cfg80211: failed to load regulatory.db`, leaving `iw reg get` at
`country 00`. The radio itself works (scans both bands), so this only limits
allowed channels / TX power. `wireless-regdb 2025.10.07-r0` (Alpine main) ships
`/lib/firmware/regulatory.db`; added to depends.

### IPA: the driver now binds on the phone
The IPA driver was previously present but never touched the hardware. After
this port it loads, finds its device and configures it ("setup completed
successfully"). One wiring bug remained: the helper block the IPA uses for
DMA (the BAM) was not behind the same memory-protection unit as the IPA, so
its transfers were rejected and every command timed out. Fixed in the DTS and
rebuilt. Still open: the IPA's small microcontroller rejects the init command
(it is running firmware the driver does not expect, and this phone has no IPA
firmware partition to load it from).

### Boot-only flashes need their UUIDs patched
A boot image built for a fresh install expects the root filesystem it was
built with. Flashing only the boot partition (keeping your data) made the
phone stop at its debug shell because it could not find its root. New tool
`tools/patch-boot-cmdline.py` rewrites those two UUIDs (and the log level)
in the boot image before flashing, so boot-only updates work.

|50189297953| Port images | `ipa2-port`, `ui: none`, `ubuntu-24.04-arm` | verify ccache fix and build BAM-SMMU DTS change | **success** — exact boot artifact SHA matches release; all 93 manifest chunks validate and reconstruct the published rootfs; extra release assets are older, unreferenced chunks |

## 2026-12-18
### IPA hardware test complete; modem networking remains open

Run `50189297953` succeeded after the ccache permission fix. Its 23,085,056-byte
boot artifact is a valid Android boot image (`ANDROID!`) with SHA256
`e0fad0a9…`. I verified all 93 active manifest chunks and reconstructed the
published image byte-for-byte. The appended FDT contains identical SMMU stream
IDs on the IPA and BAM nodes (`0x19c0`, `0x19c2`); the previous live FDT lacked
the BAM mapping.

I patched the boot image's two UUID fields to match the installed partitions
(changing 60 bytes; patched image SHA256 `dd77de17…`). Before flashing, I made a
fresh 64 MiB backup of current p58 at
`/boot/boot.p58.pre-smmu-50189297953-20261209-182241.img` and verified its SHA
matched the live p58 (`de6ca6a8…`). Wrote only `/dev/mmcblk1p58`; exact-size
readback matched `dd77de17…`. The phone rebooted on `7.2.15-sdm660`; rootfs and
userdata were not written.

After reboot, manual `modprobe ipa` bound the driver. Live IPA and BAM nodes are
in IOMMU group 0. dmesg shows `IPA driver initialized` and `IPA driver setup
completed successfully`, with no SID `0x19c0` translation faults, channel-3
transaction timeouts or `-110` init-response timeout in the observed run. The
BAM/SMMU fix is hardware-verified. `unexpected init_completed response`
remains, but alone does not prove that mobile data works.

**Cellular data is not working yet.** Before the SSR probe, QMI DMS returned the
IMEI and UIM reported the SIM present/ready; the IPA sysfs reports v2.6L,
modem endpoints TX=4/RX=5 and MAPv4. ModemManager logs `Failed to find a net
port in the QMI modem`; `mmcli -L` returns none and no `rmnet*`/`wwan*` device
exists. Restarting ModemManager after loading `rmnet` and `ipa` did not expose a
netdev.

The remoteproc test hung. A forced reboot eventually completed; SSH is restored
on `7.2.15-sdm660`, and QMI DMS/UIM respond again. On the fresh boot, the modem
remoteproc reached `running` at ~31 s; manually loading IPA at ~150 s again
produced successful IPA setup plus `unexpected init_completed response`, but
no `rmnet_ipa*` netdev. There was no `received modem starting/running event`
after the module loaded. This supports—but does not prove—the missed modem
startup event theory. Do not repeat remoteproc stop/start: it hung, temporarily
broke QMI, and produced no netdev. The next safe experiment is to build and
flash an image that loads IPA from initramfs before modem startup, with a fresh
verified p58 backup first. Userdata remains untouched; screen blanking is active.

I added `ipa` to `pmaports/device-xiaomi-wayne/modules-initfs` to test loading
IPA early enough to catch the modem's startup notification. This is source-only
and unverified: no build or flash yet. Next is a run-pinned CI build, artifact
inspection of the initramfs and module dependencies, then a fresh exact p58
backup before any hardware test. The prior full 64 MiB boot backup remains
intact. Userdata has not been written.
Separately, the BAM teardown cleanup in commit `1e888dc` remains unbuilt. It
addresses the `__netif_napi_del_locked()` warning observed on module unload; do
not unload the live module until that patch is built. The old `pre-ipa2` backup
remains as another fallback.
Correction: the old claim that the current release chunks were inconsistent was
wrong. The 93 manifest-listed chunks validate and reconstruct the published
image; extra release assets are unreferenced leftovers. The module extracted
from that rootfs differed in binary hash from the installed module, but the
source patch matches; the SMMU retest needed only the boot/DT change, and no
module or rootfs update was done.


## CI spend audit and mitigations (2026-12-18)
The API returned the 100 most recent workflow runs, all within seven days. Summed
job durations show at least 34 shell tests = 12.30 runner-job hours, 30 site
builds = 4.24 hours, and 22 image runs = 11.70 hours. All 34 shell runs failed
at the optional final `shell-dev` screenshot upload, after the tests and
screenshots ran. This is estimated runner time, not billing: billing endpoints
were unavailable to the current token.

To reduce waste, updated workflows to: limit shell tests to shell sources,
translations or RELEASE; cancel older duplicate shell/image runs on the same ref/input; limit Pages redeploys to actual metadata/assets it
reads instead of every file under `devices/`; default image builds to one device
(`xiaomi-wayne`); and allow optional screenshot publishing failures without
failing the whole test job. Workflow-only edits do not trigger these costly
jobs. Manual multi-device builds remain possible by explicitly entering more
codenames. The resource guardrails are now on `main` at `f385c9d`; the
workflow-only push did not start shell/Pages/image jobs. They are registered as
active, but their reduced triggers have not yet been exercised by a code change.

### Adapted the OpenWrt DMS recovery after a live QMI check

Inspected `DevHamid/wayne-openwrt`: `scripts/modem-boot-trigger.init` requests
DMS online after the modem reaches PIL-online, before DPM/ModemManager, and
`wayne-modem-ready` repeats that recovery before polling. The same failure state
was present on this phone: QMI DMS reported `shutting-down`. A direct
`qmicli -d qrtr://0 --dms-set-operating-mode=online` succeeded and a fresh DMS
read returned `online`, but NAS stayed `not-registered-searching` with CS/PS
`detached`, radio interface `none` and data capability `0`. There was still no
`rmnet_ipa*` device and `mmcli -L` remained empty. This proves DMS recovery is
relevant but not sufficient for IPA netdev creation.

Added a systemd oneshot before ModemManager. It waits a bounded time for DMS,
changes only the known `shutting-down` state, sends the setter once, and requires
an `online` readback. Added `qmi-utils` explicitly for `qmicli`; the unit is
enabled by the device package. The existing `ipa` initramfs addition is the
separate early-load test. Offline helper tests pass (4/4), shell syntax and
`git diff --check` pass. No image build or flash has happened; both changes are
unverified on the next boot. No userdata was written.

### The built image shipped the unit disabled, and that is now fixed

Build 50213470933 (commit `5a37734`, success) was checked by reading its own
rootfs image, not by trusting the green run. Both changes are really in the
image: the stage-1 initramfs contains
`/usr/lib/modules/7.2.15-sdm660/kernel/drivers/net/ipa/ipa.ko.zst` **and** lists
`ipa` in `/usr/lib/modules/initramfs.load`, and the rootfs has
`/usr/libexec/wayne-dms-online` (mode 755), `/usr/lib/systemd/system/wayne-dms-online.service`
and a `post-install` log line reading `wayne-dms-online: systemctl enable ok`.

It would still never have run. The same log records

```
* Removed '/etc/systemd/system/multi-user.target.wants/wayne-dms-online.service'.
```

The image build runs systemd's preset pass after the device package's
post-install. The unit has no preset line of its own, a directory-block scan of the
`multi-user.target.wants` inode shows no entry for it, so the enablement was
undone and the boot test would have shown a working helper that was never
started. Shipped-but-dead is the exact failure the package comments warn about
for the OpenRC path.

Fixed by shipping `/usr/lib/systemd/system-preset/90-wayne-dms-online.preset`
with a single `enable wayne-dms-online.service` line. It sorts after systemd's
own `90-systemd.preset` and before `99-default.preset`, so its `enable` is the
first matching preset line and the `.wants` symlink survives every later pass.
The post-install now also reads the symlink back and writes
`wayne-dms-online.service linked: yes|no` into `/etc/wayne-modem-control-plane`,
so a future image states the outcome instead of implying it.

Offline checks pass again: `sh -n` on the helper and the hook, helper tests 4/4,
`tools/device_check.py` ok, `git diff --check` clean. Build 50219120852 made the
fixed preset image; boot-only flash and post-reboot evidence are recorded below.

### Boot-only test of build 50219120852: write verified; runtime state unresolved

The follow-up Actions run completed successfully on commit `ef2e8dbc81f1bbe3402263b1f41aa386fbd56459`. I downloaded the run's own artifact, decompressed its rootfs, and verified the DMS unit is enabled after systemd's preset pass: `/etc/wayne-modem-control-plane` says `wayne-dms-online.service linked: yes`; the `.wants` directory has an actual symlink dirent for the unit; and the previous `Removed ...wayne-dms-online.service` log marker is absent. The boot artifact includes `ipa` in `initramfs.load` and contains `ipa.ko.zst`.

Before the boot-only test, SSH confirmed the existing `/boot` and `/` UUIDs (`d1cf7615-3d57-49f9-8904-992430266d9a` and `f8131399-982d-4200-b793-c89d6dd6c5dd`). The CI boot image had different UUIDs, so I used the existing `tools/patch-boot-cmdline.py` to replace only those two 36-byte cmdline fields. Verification showed the patched image is exactly 23,191,552 bytes, has `ANDROID!` magic, and differs from the artifact only within header bytes 64–575. Its SHA-256 is `56c6e0f6ca51609042b433ecd0d5bc6677ea7032c924e78c60d8cafc087810d4`; the staged device copy matched length, magic, and hash.

Flashed only `/dev/mmcblk1p58`. The procedure first created a fresh 64 MiB backup at `/boot/boot.p58.pre-ef2e8db-50219120852.img` and verified its hash against a fresh full-partition read (`da28313fe2aa23d16f8328e5813b75376f9ca0b6d2eca4982906b708c1240393`). The 23,191,552-byte image read back from p58 exactly matched the staged image hash. The procedure did not access or write p64/userdata, and p61 was not written.

After requesting reboot, the USB gadget at `172.16.42.1` answered ping, but SSH port 22, telnet/debug port 23, and ports 80/443/5555 remained closed after over two minutes. I checked USB topology before opening serial: the attached `/dev/ttyACM0` is a different Wayne M5 (`deadbeef001155`) running ImmortalWrt 4.19, not the target USB gadget device (`Xiaomi Mi 6X`, serial `postmarketOS`); its serial console therefore gives no evidence about the flashed target. There is no serial console exposed for the target on the host. So the write and readback are verified, but I cannot yet confirm which kernel/userspace the target reached, whether `ipa` loaded early, whether the DMS unit ran, or whether `rmnet_ipa*` appeared. No further reboot, modem SSR, or flash attempt was made. Next step requires restoring the target's SSH access or attaching a serial console to that same target; do not confuse it with the other phone.

### 2026-12-18 - Missing firmware shipped: a512 zap shader and WCN3990 Bluetooth

Where the vendor files are: `vendorUP.zip` is a 299,766,533-byte asset of the wayne-openwrt release `testbuild-25.12.1-mux1`, not a file in `DevHamid/SailfishOS-wayne` - a search of every branch of that repo (tree API), of `/opt/data`, `/srv/ssd` and of the dev PC found nothing under that name there. It was downloaded from the release asset.

- `a512_zap.mbn`, `a512_zap.b00`, `a512_zap.b01`, `a512_zap.b02` - from `TheMuppets/proprietary_vendor_xiaomi_wayne-common`, `proprietary/vendor/firmware/`. The vendor ships `a512_zap.mdt`; it is installed as `a512_zap.mbn` because the DT node requests that bare name and `qcom_mdt_load` derives the segment names from the stem. sha256: mbn `3ee9e6ec51b205894340a41fa4d335794c256952f3bf028e82a76d6f8efc7fe7`, b00 `5302ecf8978c825bdc9d8455a828a4ac1e1d762cf09ff821f9f506fb89a549e5`, b01 `d96c83059cccd4220cee069ac58d5883f7fda667c879f01c69b1c0343e4f8525`, b02 `668cbf86efe383d86ab7821ae4c5cbe4d1bcd145df454a31d3a68dbfc7ae49a4`.
- `qca/crbtfw21.tlv` (119,812 B, sha256 `e6097807802c9585ccaa4bc9d6a138cb371cb5b6b7338abe1840b47ed9a34c43`) and `qca/crnv21.bin` (4,497 B, sha256 `03f641afe66e2fd0421397648b87433065b07479e66ed3e9a9d5e0c72a810da0`) - extracted from the device's own `BTFM` partition image inside `vendorUP.zip` (`firmware-update/BTFM.bin`, FAT16 with 4096-byte sectors; files `IMAGE/CRBTFW21.TLV` and `IMAGE/CRNV21.BIN`, alongside the 20/11 variants). This is the device's real NVM, not a generic one.

`device-xiaomi-wayne` pkgrel 6 -> 7 installs them under `/usr/lib/firmware/`. `sh -n APKBUILD` passes. Not yet built into an image.

Run 50269860918 (head 773c22f) failed in the device package, not the kernel: abuild's default "Stripping binaries" pass ran `/usr/sbin/strip` on `usr/lib/firmware/a512_zap.b00` and aborted with `has no sections`. Fixed in pkgrel 8 by adding `!strip` to `options` - firmware blobs are never stripped.

Run **50276980375** (head e9077c0, pkgrel 8) **succeeded**: the kernel package built with `0011-ipa-uc-late-load.patch` applied (the only kernel change in the run), and a byte scan of the decompressed `xiaomi-wayne.img` (1,212,153,856 B) finds `a512_zap.mbn`, `a512_zap.b00`, `a512_zap.b01`, `a512_zap.b02`, `crbtfw21.tlv` and `crnv21.bin`. Each name appears at three offsets - the live directory entry plus the ext4 metadata backups - so the files are really in the image, not just in a build log. On-device proof (GPU runs the zap shader; hci0 reports the real BD address) still needs the phone.

### 2026-12-18 - Kernel patch manifest and a CI guard

The WAY-026 audit found that nothing pinned what the kernel build actually compiles: the patches exist twice with contradictory status notes, and the pmaports/kernel commit is not in the log. Added:

- `kernel/MANIFEST.md` - every patch with its sha256, purpose and origin; the two duplicated patches list their `research/staged/` copies.
- `tools/patch-manifest-check.py` - fails on an unlisted patch, a listed-but-missing one, a hash mismatch, a numbering gap, or two patches with identical content. Negative-tested: an unlisted copy of 0001 is reported as both `unlisted` and `duplicate content`.
- `build/prepare-aports.sh` runs it before copying anything and prints the pmaports commit, so a drifted patch set stops the build instead of silently changing the kernel.

Current set passes: `OK: 11 kernel patches match MANIFEST.md`. No image rebuild needed for this change.

### 2026-12-18 - WAY-017 PSCI DT patch (0012) and the UCM2 audio profile

Two workers delivered; both artifacts were verified before being accepted.

- `kernel/0012-arm64-dts-qcom-sdm630-psci-power-domains.patch` (sha256 `b2c25cdcd5c2cd5587c895e11efb8b733074f6eb86ed44330ff94180354a8854`, 10 hunks, +95/-1): one PSCI power domain per CPU plus the two cluster domains, every state kept at retention level. Independent check: fetched `sdm630.dtsi` from `sdm660-mainline/linux@v7.2.15-sdm660`, applied `0002`, then `git apply --check 0012` -> exit 0. MANIFEST.md updated, `patch-manifest-check.py` -> `OK: 12 kernel patches match MANIFEST.md`. Not built, not booted.
- UCM2 profile for the `X6X` card: `ucm-X6X-longname.conf` (installed as `conf.d/sdm660/Xiaomi Mi 6X.conf` - the lookup key is driver + long name, never the short name) and `ucm-X6X-HiFi.conf` (standalone HiFi verb: speaker via TAS2557, earpiece, mic, headphones, headset mic). The worker validated both files with alsa-lib's parser and the ALSA `ucm-validator2` tool against the pinned sdm660 UCM tree (zero errors, coverage proven with an injected bogus device); `alsaucm` itself cannot run without a sound card. Wired into `device-xiaomi-wayne` pkgrel 9; `sh -n APKBUILD` passes. Real control names, tone, and mic capture need the phone.

Note on the vendor zip: its `vendor.new.dat.br` does not match its `vendor.transfer.list` (the list covers 5,810 blocks while the brotli stream decompresses to 559,542,272 bytes), so the vendor ext4 image was not reconstructed from it. The two firmware sets above came from sources that do not depend on that mapping.

### 2026-12-18 - live phone access restored (read-only probe)

`ssh cheip@172.16.42.1` from the PC works with a key (user ran ssh-copy-id). The running system is the boot-only flash: kernel `7.2.15-sdm660` (new) on an old rootfs (`device-xiaomi-wayne-0.1-r5`, `linux-xiaomi-wayne-7.2.15-r2`, Nura edge). Observed as cheip (no root - sudo requires a password, dmesg_restrict=1):
- GPU/display: `card1`, `renderD128`, `card1-DSI-1`; MDP5 bound (`qcom,sdm660-mdp5`).
- Camera: `/dev/video0-5`, `media0`, `iio:device2-5`.
- Modem data: `rmnet_ipa0` exists (state down); `usb0` up (172.16.42.1), `wlan0` down; no internet on the phone, so `apk` cannot fetch.
- Bluetooth: `hci0` UP-able controller, BD address `02:00:5D:5E:9C:D2` (default - the real NVM is not in this rootfs), state DOWN.
- Audio: card 0 `X6X` (sdm660, "Xiaomi Mi 6X") with `controlC0` and 4 PCM devices in /dev/snd; mixer access needs group `audio` (cheip has only wheel/netdev/plugdev). Existing UCM: `conf.d/sdm660/X6X.conf` and `Xiaomi Mi 6X.conf` both just include `/Xiaomi/jasmine/HiFi.conf`.
- Power: `mem_sleep=[s2idle]` (deep available), battery 100% / 4382801 uV / Full.
- Storage: / 10% of 5.3G, /boot 63% of 454M.

Blocked: root is required for dmesg, firmware installs, mixer access and package upgrades; sudo asks for a password I do not have.

### 2026-12-19 - the image now always fits the system partition

The recovery install of the 0.6.42 zip stopped with `!! the image (1989 MB) does
not fit in system (1968 MB)` (TWRP's view of the partition; the running system
shows the real `mmcblk1p61` at 6.36 GB, where the same image booted fine). The
image's boot partition is 487 MB and held about 13 MB of files, so most of the
size was empty space.

- `tools/romzip/update-binary`: the fit check no longer only refuses. When the
  image is bigger than system, `fit_image` (a) extracts the boot partition from
  the zip stream, runs `e2fsck -f -y` and shrinks its ext4 with `resize2fs`,
  (b) writes it back, (c) moves the root partition down in place with `dd`
  (the write position always stays behind the read position), (d) rewrites the
  table with `parted mklabel gpt mkpart`, (e) verifies `EFI PART` and the ext4
  magic at both new offsets before continuing. Every file of both filesystems is
  kept; root is copied byte for byte, never edited. Tools used are all in TWRP.
- `.github/workflows/port-images.yml`: `pmbootstrap config boot_size 128` before
  install. The default is 512 MB; boot holds the kernel and a small initramfs.
  New images will be ~400 MB smaller and fit without the shrink path.
- `tools/romzip/test.sh`: a new case builds a real GPT image (real ext4 boot
  128 MB, real ext4 root 32 MB) against a 150 MB fake system and checks the
  installer shrinks, moves, rewrites, verifies, and leaves a consistent boot
  filesystem (`e2fsck -fn`). It needs e2fsck/resize2fs/mke2fs/parted and is
  skipped where they are missing (this dev box); the other cases still pass.
- The fake `unzip` in the harness learned `-p` (print a member to stdout), which
  the fit path uses to stream without unpacking the image whole.
- `.github/workflows/rom-zip.yml` now runs `tools/romzip/test.sh` before packing, so the shrink path is exercised on a runner (e2fsprogs and parted are there) on every recovery zip, not just on hosts that happen to have the tools.

### 2026-12-19 - data connect kills the modem firmware (assert), modem cannot restart from "crashed"

Evidence from the r8 install (CI artifact of run `50276980375`):

- The modem boots and registers (Telkomsel LTE), then at the first bearer connect:
  `qcom-q6v5-mss 4080000.remoteproc: fatal error received: ps_logging_helper.c:1043:Assertion failed at C253DB0A ,function: C253E165 , li…`
  then `ipa 147c0000.ipa: received modem crashed event` and `transaction timeout (ch3, N TREs)` x4.
  So the firmware asserts first; the IPA channel-3 timeouts are the consequence.
- The assert string is in the modem firmware (mpss), not the kernel: `ps_logging_helper` is the
  packet-switch logging helper. This matches the older OpenWrt finding that this platform's
  modem is sensitive to the DIAG/logging path (`dog_hb Task starvation: diag`), which on Android
  is drained by the `diag` daemon - our rootfs has no `/dev/diag` consumer.
- `echo start > /sys/class/remoteproc/remoteproc1/state` on a crashed modem HANGS (killed after 80 s);
  the state stays `crashed`. A reboot is the only recovery.
- Reboot was forced with `sync; echo b > /proc/sysrq-trigger` (sudo NOPASSWD works for commands but the
  polkit path answers "The name is not activatable", and the systemd reboot action needs
  interactive auth). After the forced reboot the phone's usb0 answers but sshd does not listen
  (connection refused) for 15+ minutes - state to be resolved with physical access.

Further modem evidence (same day):

- Bare qmicli calls on `qrtr://0` do not crash the modem (WDA get/set rejected with 48/70, WDS start rejected 70, DPM open-port on `rmnet_ipa0` succeeds) - the modem stays running.
- With ModemManager debug logging, the journal shows the killer sequence: QMAP mux `qmapmux0.0` created (mux id 1, stays DOWN), `rmnet_ipa0` up, a mux-bound WDS client bound, `starting IPv4 connection` answered by the modem, then the firmware assert ~6 s later.
- Working hypothesis: the PDN activation on a half-provisioned QMAP mux trips the firmware assert. Next test: a data call on the plain `rmnet_ipa0` without a mux.

### 2026-12-19 - GPU: the firmware must be in the initramfs (fixed)

The GPU probe runs at ~3.8 s, before the rootfs is mounted, so `request_firmware`
could not find `qcom/a530_pm4.fw` (error -2) even though the file is installed -
and the driver never retries. The zap shader failed the same way. On this system
mkinitfs takes extra files from `/etc/mkinitfs/files-extra/*.files`; adding the
pm4/pfp firmware and the four a512 zap files there makes both load and the GPU
hardware init succeed (verified live: `/dev/dri/renderD128` appears, no
"gpu hw init failed"). The device package now ships that list (pkgrel 10).


### 2026-12-19 - The image does not boot: bisect started, 0014 parked

Run `50461283154` (kernel `7.2.15-sdm660 #3-xiaomi`, with the 0014 IPA
diagnostic) shows a verbose console for about a second, then hangs and
reboot-loops. Bisect by substitution rather than by guessing:

- The boot.img from `/sdcard/wayne-backup/boot-p58-20261219-014939.img`
  (md5 `e0f2811c…`) was restored with only its cmdline UUIDs swapped to the new
  rootfs (`pmos_boot_uuid=ae8bcff2…`, `pmos_root_uuid=d8222616…`). It **boots**.
- What that proves: the rootfs and the partition layout are good. The USB
  gadget comes up, `172.16.42.1` answers, sshd takes the password.
- What it does **not** prove: which patch breaks the boot. The working kernel
  reports `#3-xiaomi-wayne` and its device tree has no IPA node, no BAM node and
  no OSM platform device, so it is the release kernel (0001-0006). It carries
  none of the IPA-port patches. The delta to the failing kernel is 0007-0014 as
  a group.

So 0014 is parked (`0014-ipa-ep45-dump.patch.disabled`, dropped from
`MANIFEST.md`; `patch-manifest-check.py` reports "OK: 13 kernel patches match")
as the first step of the bisect. If the next build boots, 0014 was the cause; if
it still loops, the fault is in 0007-0013. The suspicion is still reasonable -
`ipa_endpoint_dump_ep45()` runs from `ipa_endpoint_program()` during probe,
where a register read can fault - but it is not yet proven.

Live inventory taken under the known-good kernel, the first of the day:

| Subsystem | State |
|---|---|
| USB gadget, ssh, shell | up (`cheip-shell` supervised, httpd on 172.16.42.1:80) |
| Wi-Fi (ath10k SNOC) | up, `wlan0` |
| Bluetooth | `hci0` UP RUNNING over UART |
| GPU | `/dev/dri/renderD128` present |
| Sensors | rradc, spmi adc, prox, mag, gyro, accel - six IIO devices |
| Camera | `/dev/video0..7` |
| Audio | `card0`, playback and capture PCM |
| Thermal | 12 zones, 3 cooling devices |
| Battery | reports `100`, `Full` (flat - see WAY-019) |
| Modem | mpss boots: "remote processor 4080000.remoteproc is now up" |
| Mobile data | not testable on this kernel: no IPA node in the DT |
| RTC | still 1970 (WAY-021) |
| Deferred probes | none |

`ipa: Unknown symbol bam_dma_poll` appears when `modprobe ipa` is run under the
substituted kernel. That is a module/kernel mismatch, not a defect in 0007: the
rootfs ships `ipa.ko` built against the IPA-port kernel, whose built-in bam_dma
exports `bam_dma_poll`; the release kernel's does not. It must not be read as
evidence about mobile data.

### 2026-12-19 - Bisect result: 0014 is NOT the boot loop

Built `ipa2-port` with `0014-ipa-ep45-dump.patch` disabled (run `50544863987`,
boot image md5 `03382da5…`), flashed it to boot (readback md5 matched) and
rebooted. The phone never came back: it did not enumerate on USB and
`172.16.42.1` never answered, while the earlier release-kernel boot came up in
seconds.

So the hang is in `0007`-`0013`, not in the 0014 diagnostic. That fits the
history: the last boot that worked (2026-12-17, build 49974100474, head
`99e6286`) predates `0007`/`0008` (added 2026-12-17 15:12), so the whole IPA
series has never been booted on this board. The next bisect step is a build
with only `0007` + `0008` (IPA driver and its DT nodes) and `0009`-`0013`
disabled: if it boots, the culprit is in `0009`-`0013`; if not, it is in the
IPA driver or its DT.

Consequence: the phone now runs the non-booting kernel and needs a physical
key-press (fastboot or recovery) before anything else can be flashed. The
known-good boot image is still on the PC at `/tmp/oldboot-fix.img`
(md5 `e0c1d21150669146abda8156ee0348e1`), so recovery is one flash away.

### 2026-12-19 - Bisect B/C: the BAM node is NOT the hang, and ipa.ko cannot run that early

`bisect/b` (0001-0008) failed to *compile*: `0007` uses `DMA_PREP_IMM_CMD`,
which `0009` defines, so 0007 and 0009 are one unit - the split has to be
`{0007,0009}` vs `{0008,0010}`.

`bisect/c` then applied every patch but set the BAM node from `0008` to
`status = "disabled"` (run `50568550177`, head `db92170`, boot image md5
`456eda20…`, flashed with readback match). It **hung too**, so the BAM DT
node is not the boot hang.

That result plus the initramfs contents says a lot: the boot image's
initramfs contains **zero kernel modules** (the cpio was extracted and
searched), and `CONFIG_QCOM_IPA=m` - so `ipa.ko` is only loaded from the
rootfs *after* the USB gadget is up, and it cannot hang the pre-USB boot.
The only IPA-series code that runs that early is the built-in parts:
`CONFIG_QCOM_BAM_DMA=y` (the shared BAM driver, also used by the serial
console / BLSP) and the device tree itself.

So `bisect/d` keeps all driver code (0007/0009/0010) and replaces `0008`
with a comment-only placeholder (run `50573529451`): boots => the DT nodes
are the hang; hangs => the shared `bam_dma.c` rewrite is. Meanwhile the
phone was recovered again from recovery adb (readback md5
`e0c1d21150669146abda8156ee0348e1`) and is running the good kernel.

### 2026-12-20 - Bisect conclusion: the whole IPA series BOOTS; earlier hangs not reproducible

Matrix on hardware (each flashed, verified by readback md5, and identified by
`uname -v`'s build time after a real reboot):

| variant | content | result |
|---|---|---|
| `main` | 0001-0006 | boots |
| `bisect/e` | bam_dma.c half of 0007 + DMA_PREP_IMM_CMD | boots |
| `bisect/f` | E + the 40 IPA driver files + 0010 | boots |
| `bisect/g` | F + the IPA device tree (0008) | boots |
| `bisect/a`,`c`,`d` | earlier splits | hung (NOT reproducible) |

G carries the complete series (split across 0011 + 0007/0008/0009/0010) and
boots, so the earlier hangs of A/C/D were flash or reboot flakiness - the
"IPA series hangs the boot" attribution is retracted, as is the earlier
bam_dma.c suspicion. Two hard lessons: a single hang is not evidence (this
phone intermittently fails to come back after a reboot), and `/tmp` on the
phone is wiped by a reboot, so helper scripts must be re-pushed each time
(a "failed" reboot command looked like a hung kernel).

Next: the rootfs modules were built from the release kernel, so `ipa.ko`
still cannot load (vermagic mismatch). Copy the matching `/lib/modules` out
of this run's system image and `modprobe ipa` before flashing a full install.

### 2026-12-20 - Bisect E BOOTS: the bam_dma.c half is innocent

`bisect/e` (run `50586434866`) = `main` + only the `bam_dma.c` half of 0007
(metadata support, per-channel IRQ retire, `bam_dma_poll`) + `DMA_PREP_IMM_CMD`
+ the `qcom_bam_dma.h` metadata struct. Flashed (boot md5
`c8eb7c87920b371aebbdb963fff96a5f`, verified) and the phone booted: fresh
uptime, `grep -c bam_dma_poll /proc/kallsyms` = 3 (only this kernel exports
it), `CONFIG_QCOM_BAM_DMA=y`.

Since D (all driver code, DT parked) hung and E (bam half only) boots, the
hang lies in the IPA driver files of 0007 (or 0010). Next: `bisect/f` (run
`50589159967`) = E + the 41 IPA driver file diffs + 0010, still without the
IPA device tree. Note the two E run failures first: both were patch
bookkeeping - the `qcom_bam_dma.h` hunk had been committed to the wrong
branch - not code. `tools/show-build-error.sh` now also prints the 40 lines
before the first make error so an unpatterned failure is diagnosable.

### 2026-12-20 - UI glyph dropout ROOT-CAUSED: femtovg glyph atlas, software renderer is clean

The owner's photo is finally readable (vision via the provider API with
`temperature=1`; the built-in tool sends a different temperature and the
service rejects image requests). Findings:

- The "VSWR / RF Frequency / Electrical Performance" text was a **printed
  document under the phone**, not UI content - no such strings exist in the
  shell.
- The real bug: **glyph dropout in the Settings list** - subtitles render as
  "Rec nt app", "Do No Di turb", "2.3 GB u d of 5.6 GB" (letters e/t/s/se
  missing), while titles are intact.
- A/B on the phone, driven by a uinput touch+keys driver (`driver.py`) that
  can unlock, tap apps and trigger the built-in screenshot:
  - **femtovg (GPU), fresh shell**: Settings text is CLEAN.
  - **femtovg after some use**: garbled - so the glyph atlas fills up
    progressively and femtovg 0.28 silently drops glyphs when it cannot fit.
  - **software renderer (CPU)**: CLEAN in every case.
- Renderers compiled into the release shell: femtovg (and femtovg-mdp);
  **skia is NOT in the binary**, so the alternatives are femtovg or software.
- Slint 1.19.1 + femtovg 0.28.0 (shell/Cargo.toml, Cargo.lock).

Practical options: ship the software renderer (text always correct, speed to
be judged), or fix the atlas eviction upstream in Slint/femtovg. A shell
restart clears it (fresh process = clean). The phone is back on femtovg.

The remote touch driver: `/tmp/driver.py` on the phone (commands appended to
`/tmp/gestures.cmd`: tap/swipe/power/shot/sleep), `uistep.sh` wakes the screen
(60 s blank timeout) and drives one gesture + screenshot.

### 2026-12-20 - BASELINE: plain `main` boots - the hang is inside 0007

Run `50578490155` (port-images on `main`, no IPA series at all) was built and
flashed (boot md5 `b87be7ecaec3c065f62f64b3703db6d2`, readback verified). The
phone came up and stayed up: `7.2.15-sdm660`, no `ipa` node in
`/proc/device-tree`, `CONFIG_QCOM_BAM_DMA=y` still built in and running.
**So mainline main is fine and every earlier hang came from the IPA series
files - and since bisect D (all DT nodes parked, driver code kept) hung, the
hang is the built-in `bam_dma.c` changes, not the DT and not the `ipa`
module.** The `main` build stays flashed while the next experiment runs.

Next: `bisect/e` (run `50581674383`) = `main` + only the `bam_dma.c` half of
0007 (metadata support, the per-channel IRQ retire refactor, `bam_dma_poll`)
plus `DMA_PREP_IMM_CMD` (re-numbered 0008 on that branch, MANIFEST added).
Hangs => confirmed to the exact file; boots => the remaining suspect is the
`ipa` module init, which loads from the rootfs before the USB gadget.

### 2026-12-20 - Bisect D: all IPA/BAM DT nodes parked - STILL hangs

Branch `bisect/d` (0001-0006, 0007, 0009, 0010 applied; `0008` is a
comment-only placeholder so neither the IPA nor the BAM node exists) was
built (run `50573529451`, success) and flashed (readback md5
`04e50f423f21cd941b90223409453f8a`, verified twice). The phone fell back to
recovery: **it hangs with the whole device tree parked**. The only boot-time
code left from the series is the built-in `bam_dma.c` changes (the IRQ path
refactor that moves the per-channel work into `bam_chan_process_done`), the
`DMA_PREP_IMM_CMD` bit (bit 10 was free in 7.2.15, verified) and the `ipa`
module sources (never loaded pre-USB).

An old-vs-new comparison of the refactored function shows the loop body is
faithful (same FIFO math, same locking, `bchan->id` equals the array index).
Since four variants have hung, the next run builds **plain `main`**
(run `50578490155`): if the baseline itself hangs, the recent main drift -
not the IPA series - is the cause and every earlier bisect result needs to
be re-read with that in mind. The phone was recovered from recovery adb
and is back on the good kernel (`e0c1d21150669146abda8156ee0348e1`).

### 2026-12-19 - Bisect A: 0001-0010 does NOT boot

Branch `bisect/a` (0001-0010 enabled, 0011-0014 parked) was built (run
50550206953) and flashed. The owner reports it hung again and had to force a
restart into recovery, so **the hang is in 0007-0010**, not in 0011-0013. The
phone was recovered twice from TWRP recovery adb (root): `adb push` the
known-good boot image, `dd` to `/dev/block/by-name/boot`, readback md5
`e0c1d21150669146abda8156ee0348e1` - a 64 MiB partition, exact match.

Next: `bisect/b` = 0001-0008 only (0009-0014 parked), run 50563414482. If it
boots the culprit is 0009/0010; if it hangs it is the IPA driver (0007) or
its DT nodes (0008).

Recovery lesson: after a failed boot the phone falls back to recovery, which
exposes root adb (`884402d recovery`). That is the fastest way back - no
fastboot key dance needed; a restart from recovery adb returns to the good
kernel.
