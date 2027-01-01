# Fast and efficient kernel for xiaomi-angelican: resources and design

This is a design note, not a result. No mainline kernel has booted on this
phone yet, so every tuning step below needs a measurement on the phone
before I keep or revert it. I do not claim any speedup or battery gain
until I see it on hardware.

## Useful resources

- [Linux-Mainline-on-MT6765/linux-mt6765](https://github.com/Linux-Mainline-on-MT6765/linux-mt6765):
  the kernel base of this port (`00bf501`, Linux `7.4.0-rc7`).
  [mesa-pvr-ge8320](https://github.com/Linux-Mainline-on-MT6765/mesa-pvr-ge8320):
  the Gallium `powervr` driver for the GE8320 that the dandelion port
  uses. [u-boot-mt6765](https://github.com/Linux-Mainline-on-MT6765/u-boot-mt6765):
  U-Boot patches for MT6765, a possible later boot chain instead of
  uniLoader.
- [Simlalsy/linux-dandelion-mainline](https://github.com/Simlalsy/linux-dandelion-mainline):
  Linux 7.3.8 for dandelion with patches, DTS and configs. Its README and
  `patches/0002-powervr-ge8320-mt6765.patch` give concrete GE8320
  stability workarounds for MT6765: `slc_bypass=1`, `mmu_slc_bypass=1`,
  synchronous MMU flush and `wmb()` after MIPS firmware page-table writes.
  It reports `450 MHz @ 900 mV` as stable on MT6762G and warns against
  `powervr.fw_dm_overlap_disable=1` and `powervr.active_pm_ms=1000`.
  Its DTS/config also show the modem memory reservation and display
  quirks (`RGBX8888`, `min_width`/`min_height`) that matter here.
- [plmzaq2112/silex-linux-dandelion](https://github.com/plmzaq2112/silex-linux-dandelion):
  Linux 7.1 for dandelion with status and archive notes. Useful for
  Wi-Fi/WMT module names and configs, touch/display bring-up, and a
  measured GPU frame-time story.
- [omamobile/omamobile#1674](https://github.com/omamobile/omamobile/issues/1674)
  and #1511: a Mesa `pvr` patch ("mesa-smooth") that enables the GE8300
  fix on the GE8320, hides the slow 2D-view-of-3D extension, preloads a
  UBO into shared registers and reuses the work buffer. Two people
  measured about 2x in glmark2 (65 to 139) at 400 MHz. The thread also
  lists caveats: UBO page-crossing bug, context resets with and without
  a 680 MHz clock module, and no long soak test. Test the GPU OPP as a
  proper OPP table with a VCORE vote, not as the thread's always-on
  top-voltage module.
- [dandelion port, PR #426](https://github.com/cheipstudio-cmyk/cheip-os/pull/426):
  the 13 kernel patches already used here and the tested CPU OPP table
  (big 900 to 2301 MHz, little 400 to 1800 MHz, nothing below 0.8 V).
- [redmi-mt6765-dev/redmi_angelican_dump](https://github.com/redmi-mt6765-dev/redmi_angelican_dump):
  stock angelican DT/DTBO dumps, used to confirm the panel and touch
  GPIOs.
- [Nura wiki, MediaTek MT6765](https://wiki.nura.eco/wiki/MediaTek_Helio_P35_(MT6765)):
  device list and mainline status table.

## What the current defconfig does

Checked in `angelican_defconfig` (copy of dandelion's config, GCC 13.3):

- `CONFIG_CC_OPTIMIZE_FOR_SIZE=y`, `CONFIG_LTO_NONE=y`, `CONFIG_HZ=1000`,
  `CONFIG_PREEMPT_LAZY=y`, `CONFIG_SCHED_MC=y`, `CONFIG_SCHED_SMT=y`.
- `CONFIG_LRU_GEN=y` and `CONFIG_LRU_GEN_ENABLED=y`; `CONFIG_ZRAM` and
  `CONFIG_ZSWAP` are off; `CONFIG_TRANSPARENT_HUGEPAGE_ALWAYS=y`.
- `CONFIG_CPU_FREQ_DEFAULT_GOV_SCHEDUTIL=y`; the device package then
  writes `performance` to all 8 CPUs at boot
  (`pkg/angelican-cpu-governor.initd`).
- `CONFIG_DRM_POWERVR=y`, `CONFIG_THERMAL_DEFAULT_GOV_STEP_WISE=y`,
  `CONFIG_CPU_IDLE=y`, `CONFIG_ARM_PSCI_CPUIDLE=y`.
- Debug/config weight that can go later: `CONFIG_SLUB_DEBUG=y`,
  `CONFIG_SCHEDSTATS=y`, `CONFIG_PM_DEBUG=y`, `CONFIG_FRAME_POINTER=y`,
  and many unused touch, panel and other drivers built in. No modules
  (`find ... -name '*.ko'` = 0), no `DEBUG_INFO`.

## Design

Goal: a kernel that boots fast, draws the shell at 60 Hz on the GE8320,
keeps the UI responsive on 4 Cortex-A53 big + 4 little cores, runs cool,
and does not waste RAM on a 2 to 4 GB phone. Order matters: bring-up
first, then measure, then tune one change at a time.

### Phase 0: baseline and tools (needs the phone)

Before any tuning, record with the existing 7.4 image once it boots:

- boot time from the bootloader message to the shell, and `dmesg -t`
  timestamps for the slowest probes (`initcall_debug` in one test boot
  only);
- CPU frequency residency (`time_in_state`), GPU clock and frame times
  (`glmark2-es2-wayland`, `CHEIP_FRAME_STATS=1`), `free`/`zramctl`,
  battery current (`power_supply`), and skin/SoC thermal zones;
- suspend and resume time and the overnight idle drain.

Same commands before and after each phase. One change per build.

### Phase 1: bring-up that unlocks everything else (before tuning)

- Panel: mainline DRM panel driver for the Chipone ICNL9911C, using the
  stock init sequence and the confirmed GPIOs (reset 45, backlight 154,
  bias i2c6 0x3e with GPIO 168 and 173, LCM 1.8 V on GPIO178).
- Touch: Chipone TDDI on `spi3` (IRQ 0, reset 174), firmware
  `chipone-tddi-truly.bin`. Start from the vendor CTS protocol and the
  existing `nt36xxx-spi.c` reshape.
- GPU: apply the Simlalsy GE8320 workarounds to `drm/imagination` and
  check lockups at 400 MHz first. Then add a proper OPP/devfreq table
  with VCORE vote and an 80 C thermal cap (72 C release). Keep the
  tested dandelion CPU OPP voltages.
- Wi-Fi/BT WMT, charger, fuel gauge: as in the dandelion port.

### Phase 2: config trimming and build

- Switch from `CC_OPTIMIZE_FOR_SIZE` to the normal kernel optimization
  level (O2), then test `-O3` only for hot files (`mm/`, `kernel/sched/`,
  `drivers/gpu/drm/`, `drivers/cpufreq/`) and compare boot time, frame
  times and `Image` size. O3 everywhere often bloats more than it helps.
- Keep LTO off for GCC 13.3 builds. A later experiment: Clang ThinLTO
  with `ld.lld`, measured on the same benchmarks; only keep it if it
  wins and stays stable.
- Turn off what is not used on this phone: unused touch drivers (keep
  `chipone-tddi` and what the port uses), unused panels, `SLUB_DEBUG`,
  `SCHEDSTATS`, `PM_DEBUG`, `IKCONFIG` only if not needed for support.
  Keep hardening and CPU erratum workarounds on; the A53 cores need
  them and the cost is small.
- `HZ=1000` is good for UI latency; test `HZ=250` or `300` later for
  idle power. Keep `PREEMPT_LAZY` unless touch latency shows jitter.
- Aim for a smaller `Image` and fewer built-in drivers, not for
  micro-optimizations of code that never runs.

### Phase 3: memory and storage

- Enable `ZRAM` with `lz4` (and `zswap` off or on only after a test);
  size it to about half of RAM in the pmOS package, not in the kernel.
- Set `TRANSPARENT_HUGEPAGE_MADVISE` instead of `ALWAYS` on 2 to 4 GB
  RAM; keep `LRU_GEN` (MGLRU) on.
- Use `mq-deadline` or `none` on the eMMC, mount with `noatime`, keep
  the HS400 patch, and run `fstrim` on a timer. Avoid swap on eMMC when
  zram covers it.

### Phase 4: CPU scheduling and power

- Replace the "performance on every core" init script with tuned
  `schedutil`: raise `up_rate_limit_us` only as far as touch latency
  allows, set `down_rate_limit_us` longer, disable iowait boost for UI
  workloads, and test `schedutil` with the energy model plus
  `sched_mc`. Keep the `performance` init script as a fallback for
  bring-up builds.
- Do not lower OPP voltages below the tested 0.8 V limit. Extra
  intermediate frequencies can be added from the stock table only after
  a stability test.
- Test `cpuidle` with `TEO` and `menu`; check suspend/resume before
  claiming idle gains. Add the MT6765 thermal zones and keep the GPU
  and CPU thermal caps conservative.

### Phase 5: GPU and UI path

- Kernel: the GE8320 fixes are applied in
  `0002-powervr-ge8320-mt6765.patch` (automatic SLC bypass for
  `mediatek,mt6765-gpu`, MMU page SLC bypass, synchronous MMU flush when
  jobs are submitted, 500 ms autosuspend). They are not tested on this
  phone. Do not enable `fw_dm_overlap_disable` or `active_pm_ms=1000`.
- GPU DVFS: OPP table with VCORE vote (stock table starts at 400 MHz /
  650 mV, 500 MHz / 700 mV, 680 MHz / 800 mV; Simlalsy reports
  450 MHz / 900 mV stable on MT6762G). Test each step on this G35 phone
  with a thermal cap and log context resets.
- Mesa: test the `pvr` driver with the `mesa-smooth` patch (2x in
  glmark2 on SM-T220) after checking the UBO page-crossing fix and
  context resets from that thread. Keep an unpatched fallback.
- UI: keep the 720x1600 simple-framebuffer path as fallback until the
  panel driver is stable.

### Phase 6: boot chain and size

- Measure `initramfs-gadget.cpio.gz` load time; later try uniLoader or
  U-Boot (`u-boot-mt6765`) only if it cuts boot time or makes testing
  safer. Verify part sizes fit the 64 MiB boot partition.
- `Image` is 29 042 696 B today. Config trimming should shrink it;
  compression only makes sense if the boot chain supports it.

## What I would do first with the phone in hand

1. Boot the 7.4 GPU gadget image and capture the baseline numbers.
2. Test the GE8320 `drm/imagination` workarounds at 400 MHz against the
   image without them.
3. Bring up the ICNL9911C panel and touch driver.
4. Only then run phases 2 to 4, one build per change.

Nothing in this file changes the current DTS or defconfig. The defconfig
still matches dandelion's, with the two wrong driver options removed, and
no tuning has been enabled yet.
