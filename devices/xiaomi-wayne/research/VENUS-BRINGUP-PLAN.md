# Venus H.264 decode — bring-up plan for wayne (Mi 6X)

Prepared 2026-12-26, refreshed from the 56d7e9e9 plan for the **post-bring-up
state** (t_37d1163b, `venus-bringup`). The prior probe ran on the handset and
the decode **could not even be attempted**: the firmware file was absent and
the module insert failed with `Exec format error`. This refresh documents what
that run measured, what the device package now ships to fix it, and what the
next flash must prove. Everything here is either a line of the device tree
quoted from the checked-out tree, a citation to earlier offline/measured work,
or the measured 2026-12-25 probe result; **no decode measurement exists yet.**

The companion probe `tools/venus-decode-probe.sh` is the refreshed 56d7e9e9
script: syntax-checked (`sh -n`/`dash -n`), its non-root (exit 2) and
node-missing (exit 3) paths exercised on a PC with stubbed tools, and the
embedded clip's sha256 re-verified (`3fabbb2e…450f2`). Nothing has run on
hardware.

Scope: H.264 **decode** through the qcom-venus V4L2 mem2mem node. Not the
encoder, not VP9/HEVC, not 10-bit, not DRM/wayland presentation.

## 0. What can be read offline, and what cannot

| Source | Visible here? | Used for |
|---|---|---|
| `/opt/data/cheip-os-work/kernel-src` — Linux **7.2.15** (`Makefile`: VERSION 7, PATCHLEVEL 2, SUBLEVEL 15), arm64 DTS complete | yes | DT node, carveout, board enablement |
| `drivers/media/platform/qcom/venus/` in that tree | **no** — the checkout carries `camss/` only | driver internals are **not** re-read here |
| `VENUS-DECODE.md` (audit t_1b2294f0 + t_37d1163b) | yes | driver claims: `CONFIG_VIDEO_QCOM_VENUS=m`, default firmware `qcom/venus-4.4/venus.mdt` (`core.c:77`), Kconfig at `venus/Kconfig:1`, stateful HFI-3xx m2m |
| 2026-12-25 handset probe (t_37d1163b, serial 884402d) | yes | **measured**: DT node present + enabled; firmware **absent**; `modprobe` fails with `Exec format error` (mc mismatch) |
| `venus-bringup` commits 57ecd295 / 85549525 / 6a2b7136 / 067caed7 | yes | firmware now shipped; `/etc/local.d/wayne-venus.start`; the mc-mismatch root cause |

Anything marked **[audit]** below is a claim from `VENUS-DECODE.md` whose
source file is not in this checkout and was not re-verified for this plan.

## 1. The target, quoted from the DTS

`arch/arm64/boot/dts/qcom/sdm630.dtsi`:

| Property | Value | Line |
|---|---|---|
| node | `venus: video-codec@cc00000` | 2161 |
| compatible | `"qcom,sdm660-venus"` | 2162 |
| reg | `<0x0cc00000 0xff000>` | 2163 |
| clocks | `VIDEO_CORE_CLK`, `VIDEO_AHB_CLK`, `VIDEO_AXI_CLK`, `THROTTLE_VIDEO_AXI_CLK` → `core`, `iface`, `bus`, `bus_throttle` | 2164–2168 |
| interconnects | `cpu-cfg`, `video-mem` | 2169–2171 |
| interrupts | `GIC_SPI 287 IRQ_TYPE_LEVEL_HIGH` | 2172 |
| iommus | 20 stream IDs on `&mmss_smmu` (`0x400` … `0x431`) | 2173–2192 |
| memory-region | `<&venus_region>` = `venus@9f800000`, 8 MiB, `no-map` | 2193, 408–411 |
| power-domains | `<&mmcc VENUS_GDSC>` | 2194 |
| status | `"disabled"` in the SoC dtsi | 2195 |
| `video-decoder` subnode | `compatible = "venus-decoder"`, `VIDEO_SUBCORE0_CLK` (`vcodec0_core`), `VENUS_CORE0_GDSC` | 2197–2202 |
| `video-encoder` subnode | same clocks/domain | 2204–2209 |

Board enablement: `sdm660-xiaomi-jasmine.dts:847` sets `&venus { status = "okay"; }`
and `sdm660-xiaomi-wayne.dts:10` includes that file, so wayne inherits the node
enabled. Two power domains matter at run time: **`venus`** (VENUS_GDSC, the
codec wrapper) and **`venus_core0`** (VENUS_CORE0_GDSC, the decoder core) —
if the probe's genpd dump shows them off while decoding, the clocks are not the
problem.

**Measured 2026-12-25** (`/proc/device-tree/soc@0/video-codec@cc00000`): the
node is present with `compatible "qcom,sdm660-venus"`, `status "okay"`,
children `venus-decoder` / `venus-encoder`, `reg <0x0cc00000 0xff000>`,
GIC_SPI 287, 20 iommus on `mmss_smmu`. **The node needs no patch** — the
earlier "no venus node" premise was wrong and would have sent the next run
into a no-op DTS patch.

Expected userspace binding **[audit]**: HFI 3.x firmware, so a **stateful** m2m
decoder. GStreamer element `v4l2h264dec` (gst-plugins-good), ffmpeg decoder
`h264_v4l2m2m`. `v4l2slh264dec` is stateless and will never bind here.

## 1b. The two blockers the prior probe measured, and their fix

| Blocker | Measured 2026-12-25 | Fix in the device package (venus-bringup) |
|---|---|---|
| **firmware absent** | `venus_boot()` asks for `qcom/venus-4.4/venus.mdt`; `/lib/firmware/qcom/` held only `a530_pfp.fw`, `a530_pm4.fw`, `a530v3_gpmu.fw2`; `find /lib/firmware -iname '*venus*'` empty. linux-firmware `WHENCE` has venus 1.8/4.2/5.2/5.4/6.0 and **no 4.4**; the jasmine firmware package, TheMuppets wayne-common and the phone's own stock vendor partition carry no video blob | ship the sdm660 blob from the ASUS X00QD vendor tree (`AndroidBlobs/vendor_asus_X00QD`, commit `594df8e`, ELF32-ARM `venus.mdt` + `venus.b00..b04`) to `/usr/lib/firmware/qcom/venus-4.4/`; APKBUILD `!strip` (the `.mdt` is not ELF) |
| **module load fails** | `modprobe venus-core venus-dec venus-enc` → `modprobe: ERROR: could not insert 'venus_core': Exec format error`; dmesg `mc: exports duplicate symbol __media_device_register (owned by kernel)` | the rootfs modules (Dec 22, `CONFIG_MEDIA_CONTROLLER=m`, `mc.ko.zst`) were built against a kernel rebuilt later (Dec 24, `CONFIG_MEDIA_CONTROLLER=y`), so `mc` is already in the kernel and `venus_core` (depends on `mc` + `mdt_loader`) can never insert. **Kernel and `/lib/modules` must come from ONE CI run** — nothing on the phone fixes it. `/etc/local.d/wayne-venus.start` (OpenRC local, after `/lib/firmware` is readable) inserts the modules at boot and logs to `/var/log/wayne-venus.log`, never fatal |

The udev autoload is structurally impossible (the platform device registers
before the rootfs exists), which is why the boot-time script exists. The probe
checks the script's log as its own step (4b) so a "no node" result is not
misread as a venus bug.

## 2. What to check first, in this order

Each step gates the next; the probe reports them in this order and exits with a
distinct code so a failure is unambiguous without reading the whole report.

1. **Is the driver bound and is there a decoder node?**
   `cc00000.video-codec` must exist as a platform device *with* a `driver`
   symlink, and a `/dev/videoN` whose sysfs name contains `venus` and `dec`
   must exist. No node ⇒ nothing else can be measured. Before believing "the
   driver is broken", read the dmesg tail and `/var/log/wayne-venus.log`: a
   missing firmware file **or** the mc mismatch both end here.
2. **Is the firmware on the rootfs?** `/usr/lib/firmware/qcom/venus-4.4/venus.mdt`
   plus `venus.b00…b0N` **[audit: default name; the device package now ships
   this exact dir]**. The driver requests firmware during probe, so a missing
   file is also a reason for step 1 to fail.
3. **Did the boot-time autoload run?** `/etc/local.d/wayne-venus.start` present
   and `/var/log/wayne-venus.log` shows `modprobe rc=0`. A log showing a
   non-zero rc is the mc mismatch (see 1b) and cannot be fixed on the phone.
4. **Does the node advertise H.264?** `v4l2-ctl --list-formats-out` must list
   `H264` on the OUTPUT side. A node that exists but offers nothing is a
   half-probed instance.
5. **Are the clocks and power domains actually on during the decode?**
   `clk_summary` rows for the venus clocks and `pm_genpd_summary` rows for
   `venus`/`venus_core0` must show use-counts while ffmpeg runs. This is how a
   "decode worked" claim is separated from "the clock never enabled".
6. **Did the decode reach the hardware?** `/proc/interrupts` delta across the
   run (IRQ name `venus` or `video-codec`). A software fallback moves zero
   venus interrupts even though every command returns 0.
7. **Any faults?** New dmesg lines matching `venus`, `hfi`, `smmu`/`iommu
   fault`, `timeout`.

## 3. Exact command sequence

The phone hop is `wayne-connect.sh ssh` (owner's PC → `cheip@172.16.42.1`,
identity-checked; see AGENTS.md). The runner is transferred base64-encoded so no
quoting layer can truncate it, exactly like `tools/venus-decode-test.sh`.

```sh
S=/opt/data/skills/infrastructure/wayne-live-debug/scripts
# 1. push the probe (~72 KB, base64 makes it shell-quoting-proof)
CMD="echo $(base64 -w0 devices/xiaomi-wayne/tools/venus-decode-probe.sh) | base64 -d > /tmp/venus-decode-probe.sh; chmod 755 /tmp/venus-decode-probe.sh"
$S/wayne-connect.sh ssh "$CMD"
# 2. run it as root (same SUDO_ASKPASS pattern as VENUS-DECODE.md; the script
#    itself never prompts - with no root it exits 2)
$S/wayne-connect.sh ssh "printf '#!/bin/sh\necho <owner-password>\n' > /tmp/a.sh; chmod 700 /tmp/a.sh; SUDO_ASKPASS=/tmp/a.sh sudo -A sh /tmp/venus-decode-probe.sh; echo rc=\$?"
# 3. pull the report (phone /tmp is tmpfs - pull it in the same session)
$S/wayne-connect.sh ssh "cat /tmp/venus-probe-report.txt" > venus-probe-report.txt
```

Exit codes: `0` hardware decode proven, `2` not root, `3` no decoder node,
`4` decode command failed, `5` decode returned success but no venus interrupt.

What the probe does by itself: mounts debugfs only if it is not already mounted
and unmounts it again on exit; `modprobe venus-core venus-dec venus-enc` (no-op
when loaded); dumps the boot-autoload log, DT node, driver binding, firmware
directory, clock/genpd/regulator/interconnect summaries,
`/sys/kernel/debug/venus` listing with `freq` and `fw_version`, every `videoN`
name, `v4l2-ctl --all` and both format lists; then decodes an embedded,
byte-pinned H.264 MP4 (320x240 Constrained Baseline, 30 fps, 60 frames, 2.0 s,
sha256 `3fabbb2e…450f2`) with `h264_v4l2m2m`, with the software `h264` decoder
as a reference, and with `gst-play-1.0` when present. Temp files live in
`/tmp/venus-probe.$$` and are removed by the trap;
`/tmp/venus-probe-report.txt` is the only thing it leaves behind.

Manual equivalent if the script cannot be pushed:

```sh
modprobe venus-core venus-dec venus-enc
cat /sys/class/video4linux/video*/name; ls -l /dev/video*
v4l2-ctl -d /dev/video6 --all
v4l2-ctl -d /dev/video6 --list-formats-out        # expect H264
ffmpeg -benchmark -c:v h264_v4l2m2m -i /tmp/venus-test.mp4 -f null -
grep -iE 'venus|video-codec' /proc/interrupts      # before/after the ffmpeg run
dmesg | grep -iE 'venus|hfi|smmu|iommu.*fault'
```

## 4. Silence vs error — how to read the report

"Silence" is the dangerous outcome: every tool exits 0, nothing is printed, and
the work was done by libavcodec on the CPU. "Error" is the easy outcome. Match
the report against this table before drawing any conclusion.

| Observation | Meaning | Next step |
|---|---|---|
| `RESULT node=missing`, exit 3, dmesg has `Direct firmware load for qcom/venus-4.4/venus.mdt failed with error -2` | firmware file absent; probe aborted | confirm `/usr/lib/firmware/qcom/venus-4.4/` exists (the device package now ships it); if absent the flash predates the fix — reflash the device package, not the driver |
| exit 3, dmesg has `mc: exports duplicate symbol __media_device_register` **or** `Exec format error` on modprobe | **kernel/module CONFIG_MEDIA_CONTROLLER mismatch** — mc is `=y` in the running kernel but `=m` in the rootfs modules | this is a build pairing, not a venus bug. Rebuild so kernel and `/lib/modules` come from one CI run; nothing on the phone fixes it |
| exit 3, `platform device has no driver`, dmesg has `probe ... deferred` | driver bound late or never; check `ls -l /sys/bus/platform/devices/cc00000.video-codec/driver` | `modprobe venus-core`; check `/sys/kernel/debug/devices_deferred`; read `/var/log/wayne-venus.log` for the boot-time rc |
| exit 3, no `cc00000.video-codec` at all, no dmesg mention | wrong DTB or venus disabled in the installed DT | `ls /proc/device-tree/soc*/ \| grep video`; this build should carry the node (measured present 2026-12-25) |
| exit 3, `/var/log/wayne-venus.log` absent | the boot-time autoload left no record (script missing or never ran) | `ls -l /etc/local.d/wayne-venus.start`; reflash the device package so the init script is present |
| exit 3, node exists but `name` has no `venus`/`dec` and `/dev/video6` is something else | the documented minor is not venus on this image | trust the sysfs names the probe printed, rerun with that node |
| exit 4, ffmpeg log `Invalid data found when processing input` | clip/demuxer problem, not venus | verify the clip sha256 in the report; do not chase the driver |
| exit 4, `VIDIOC_S_FMT`/`STREAMON` `Invalid argument`, or `Failed to setup capture format` | format unsupported (10-bit, 4:2:2, odd size, too large) | retry with the embedded 320x240 baseline clip |
| exit 4, `Device or resource busy` | another process (or a leftover one) still has the node open | `fuser -v /dev/videoN`, stop it, rerun |
| exit 4, `Cannot allocate memory` / `ENOMEM` on STREAMON | buffer allocation failed (CMA fragmentation or iova space) | reboot and retry before blaming the driver |
| exit 5, gst log contains `avdec_h264` | GStreamer silently chose software because `v4l2h264dec` is not installed | this is a userspace gap, not a venus bug |
| exit 5, `/proc/interrupts` has no `venus`/`video-codec` row at all | the IRQ was never registered ⇒ probe failed after the device appeared | full `dmesg \| grep -i venus` |
| exit 5, IRQ row exists, delta 0, ffmpeg rc 0 | decode went to a software path or the HFI session never started | look for `hfi`/`timeout` in the new dmesg lines |
| exit 0 | hardware decode; judge the fps numbers next | §5 |
| `arm-smmu … Unhandled context fault` in the new dmesg lines | bad iova or carveout mismatch | stop; this is a driver/DT bug, collect the full dmesg |
| `venus: HFI response timeout` / `firmware load timed out` | firmware started but did not answer | check carveout size, genpd state, then the firmware version |

Silence that is **normal** and must not be read as failure:

- no `venus` line in the boot dmesg — the 2026-12-24 boot shows only
  `Adding to iommu group 3` (`triage/2026-12-24-raw-status-page.txt:738`) and
  `sync_state() pending due to cc00000.video-codec` (:955), so an empty grep
  is not evidence of failure;
- the modules not being auto-loaded **before the venus-bringup fix** —
  `/dev/videoN` appears only after `modprobe`; with `/etc/local.d/wayne-venus.start`
  in place they are loaded at boot, and the probe reports the log either way
  **[audit: the init script is the fix, not a workaround]**;
- `gst-play-1.0` printing nothing with `fakesink` — the sink discards output.

## 5. Reading the fps numbers

- `fps_v4l2m2m` = 60 frames ÷ wall time of the whole ffmpeg process. The clip
  is 2 s of 320x240, so at 100–300 fps the run is ~0.2–0.6 s and setup cost is
  a large fraction. Treat anything above ~60 fps as "hardware is doing
  something"; a number near the software baseline is not proof.
- `fps_software` is the same clip through libavcodec on the CPU. The script
  prints a NOTE when hardware is less than 1.5× software: on this clip that
  means unproven, not "venus is slow".
- The `gst-play-1.0` number is **realtime pacing**, not throughput: a 30 fps
  clip played to `fpsdisplaysink` will read ~30 fps whether the hardware can do
  300 or not. What matters there is the dropped-frame count and whether the log
  shows the v4l2 element at all.
- A throughput number worth quoting needs a bigger clip, e.g. the 10 s 320x240
  clip in `VENUS-DECODE.md` (sha256 `47dce4bc…b537e`), or a 1080p file pushed
  separately. Do not quote a 60-frame number as the decoder's ceiling.

## 6. If step 1 fails: the driver did not bind

```sh
dmesg | grep -iE 'venus|cc00000.video-codec|deferred|duplicate symbol'
ls -l /sys/bus/platform/devices/cc00000.video-codec/driver
cat /sys/bus/platform/devices/cc00000.video-codec/uevent
ls /sys/kernel/debug/devices_deferred 2>/dev/null
cat /var/log/wayne-venus.log 2>/dev/null        # boot-time modprobe rc
modprobe -v venus-core && modprobe -v venus-dec
zcat /proc/config.gz 2>/dev/null | grep -E 'VENUS|MEDIA_CONTROLLER'   # or /boot/config-$(uname -r)
ls -l /usr/lib/firmware/qcom/venus-4.4/
```

Firmware package on postmarketOS is the qcom firmware package
(`linux-firmware-qcom`); confirm rather than assume:
`apk info -L linux-firmware-qcom | grep -i venus`, and
`apk search -x venus` for a split package. Note the wayne device package
**also** ships the venus-4.4 blob to `/usr/lib/firmware/qcom/venus-4.4/`
(venus-bringup) — a `linux-firmware-qcom` install that only covers 1.8/4.2/5.2/
5.4/6.0 does **not** provide the 4.4 file.

## 7. Cleanup and safety

- The probe writes only `/tmp` and leaves only `/tmp/venus-probe-report.txt`.
  Delete it after pulling it if the phone's tmpfs is tight.
- It never writes a partition, never reboots, never unloads a module.
- `rmmod venus_dec venus_enc venus_core` is safe **only** with no decoder open;
  it is not needed for anything in this plan.
- Thermal load of a 2 s 320x240 decode is negligible; a 1080p soak is not, and
  should watch `thermal_zone*/temp` the way the CPU soak scripts do.

## 8. Open items this plan cannot close offline

1. Whether the firmware the venus-bringup device package ships (ASUS X00QD,
   SoC-family, not wayne-specific) is accepted by this unit's TrustZone. If
   TZ auth rejects it (`firmware load failed`/`auth failed`), the fallback is a
   venus-4.4 image out of a wayne/jasmine vendor dump, not this blob.
2. Whether the installed kernel was built with `CONFIG_VIDEO_QCOM_VENUS`
   **and** the rootfs modules came from the same CI run (mc mismatch resolved).
   The probe tries the running config and reports SKIP when neither
   `/boot/config-*` nor `/proc/config.gz` exists.
3. Which `/dev/videoN` is the decoder on this image (docs say 6; the probe
   discovers by sysfs name and only falls back to 6 with a warning).
4. Whether gst-plugins-good's v4l2 plugin is installed — the audit found no
   gstreamer dependency in the device package, so the ffmpeg path is primary.
5. The HFI firmware revision sdm660 actually needs; the driver default is
   `venus-4.4` **[audit]**, and a `venus-4.2`/`vpu-1.0` directory on the device
   would be a red flag, not a fix.
