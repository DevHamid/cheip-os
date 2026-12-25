# Venus H.264 decode test — wayne (Mi 6X)

Goal: decode one H.264 file through qcom-venus and record a measured fps.
Status: **bring-up in progress (2026-12-25) — the decoder has never probed, so
no fps number exists yet.** Everything under "Recipe" is a command list, not
evidence.

## Bring-up state, measured on the handset 2026-12-25

Read-only probes on the cheip-os handset (`7.2.15-sdm660 #3-xiaomi-wayne`, built
Thu Dec 24 22:59:32 UTC 2026) settled the three prerequisites, and two of them
were failing:

| prerequisite | state | measurement |
| --- | --- | --- |
| device tree node | **present and enabled** | `/proc/device-tree/soc@0/video-codec@cc00000` exists: `compatible "qcom,sdm660-venus"`, `status "okay"`, children `venus-decoder` / `venus-encoder`, `reg <0x0cc00000 0xff000>`, GIC_SPI 287, 20 iommus on `mmss_smmu` |
| firmware | **absent, and it is not in linux-firmware** | `/lib/firmware/qcom/` held only `a530_pfp.fw`, `a530_pm4.fw`, `a530v3_gpmu.fw2`; `find /lib/firmware -iname '*venus*'` empty. linux-firmware `WHENCE` has venus 1.8 / 4.2 / 5.2 / 5.4 / 6.0 and **no 4.4**; the jasmine firmware package and TheMuppets wayne-common carry no video blob; the phone's own stock vendor partition (`/run/msm-firmware-loader/mnt/vendor`, `firmware/` + empty `firmware_mnt/`) has none either |
| module load | **fails** | `modprobe venus-core venus-dec venus-enc` → `modprobe: ERROR: could not insert 'venus_core': Exec format error`; dmesg: `mc: exports duplicate symbol __media_device_register (owned by kernel)` |

The module failure is a build mismatch, not a Venus bug: the rootfs module tree
is `linux-xiaomi-wayne-7.2.15-r2` (files dated Dec 22 18:05, built with
`CONFIG_MEDIA_CONTROLLER=m`, hence `mc.ko.zst`), while the kernel running in p58
was built later (Dec 24 22:59, `/boot/boot.img` written Dec 22 18:10 and the
backup `/boot/boot.img-DEC22` made Dec 25 00:22) with `CONFIG_MEDIA_CONTROLLER=y`
— so `mc` is already in the kernel and `venus_core`, which depends on `mc` and on
`mdt_loader`, cannot be inserted against it. Nothing can be fixed on the phone:
kernel and `/lib/modules` have to come out of one CI run.

What this card changed, so the next run starts from a bootable state:

- the sdm660 Venus firmware is now part of the device package
  (`/usr/lib/firmware/qcom/venus-4.4/venus.mdt` + `venus.b00..b04`), sourced from
  another sdm660 vendor tree (ASUS X00QD) at a pinned commit — see the APKBUILD
  comment for why every more authoritative source was ruled out;
- `/etc/local.d/wayne-venus.start` inserts `venus-core venus-dec venus-enc` at
  boot (OpenRC `local`, after `/lib/firmware` is readable) and logs the result to
  `/var/log/wayne-venus.log`, never fatal.

The DT node needs no patch. The remaining gate is a single CI image
(kernel + rootfs from one run) followed by the decode run below.

## One command (after the cheip-os handset is plugged in)

```sh
S=/opt/data/skills/infrastructure/wayne-live-debug/scripts
# 1. push the runner (base64, so no quoting layer can truncate it)
CMD="echo $(base64 -w0 devices/xiaomi-wayne/tools/venus-decode-test.sh) | base64 -d > /tmp/venus-decode-test.sh; chmod 755 /tmp/venus-decode-test.sh"
$S/wayne-connect.sh ssh "$CMD"
# 2. run it as root (dmesg + modprobe); the clip is generated on the phone
$S/wayne-connect.sh ssh "printf '#!/bin/sh\necho 147147\n' > /tmp/a.sh; chmod 700 /tmp/a.sh; SUDO_ASKPASS=/tmp/a.sh sudo -A sh /tmp/venus-decode-test.sh"
```

The runner prints `PASS`/`FAIL`/`SKIP` per step and writes
`/tmp/venus-report.txt`. It needs no clip transfer: it makes one with the
phone's own ffmpeg (see below for the exact file, in case libx264 is missing).

## What the runner proves, and how

| claim | evidence it collects |
| --- | --- |
| the decoder node is Venus, not CAMSS | `/sys/class/video4linux/videoN/name`, matched on `venus` + `dec` (never a hardcoded `/dev/video6`) |
| the node advertises H.264 | `v4l2-ctl -d <node> --list-formats-out` |
| the firmware exists | `ls /lib/firmware/qcom/venus-4.4/` + `dmesg \| grep -i venus` |
| the decode reached the hardware | delta of the `venus`/`video-codec` line in `/proc/interrupts` across the run — a software fallback moves no venus IRQ |
| frames decoded | `ffprobe -count_frames` on the clip vs. the wall clock |
| fps | `300 frames / elapsed s` from `gst-play-1.0`, and `ffmpeg -c:v h264_v4l2m2m -benchmark` for throughput (no clock sync) |
| no faults | `dmesg \| grep -iE 'venus\|iommu.*fault\|smmu.*fault'` |

`gst-play-1.0` has no `--no-sync`, so its number is realtime pacing (~30 fps for
this clip, and a dropped-frame count is the interesting part). The throughput
number comes from ffmpeg's `h264_v4l2m2m` decoder, which runs as fast as the
hardware allows.

## Test clip (already generated, offline-verified)

`venus-test.mp4` — 320x240, yuv420p, H.264 Constrained Baseline L3.0, 30 fps,
10.00 s, 300 frames, 448 327 B
sha256 `47dce4bcde046da67df925fdf552ad6f03cdb77a470346b743b15ba79ccb537e`

```sh
ffmpeg -f lavfi -i testsrc2=duration=10:size=320x240:rate=30 \
  -c:v libx264 -pix_fmt yuv420p -profile:v baseline -level 3.0 -g 30 -bf 0 \
  -movflags +faststart venus-test.mp4
```

An elementary-stream twin (`venus-test.h264`, 446 598 B, sha256
`c227b7fb…daba`) exists from the first attempt; the MP4 is preferred because it
carries the timestamps `gst-play-1.0` needs for a duration/fps display. If the
phone's ffmpeg lacks libx264, push the file:
`ssh phone 'cat > /tmp/venus-test.mp4' < venus-test.mp4`.

## Kernel side (audited, t_1b2294f0 — no patch needed)

- `CONFIG_VIDEO_QCOM_VENUS=m` in the postmarketOS sdm660 base config;
  `venus_core`/`venus_dec`/`venus_enc` are installed **and were already loaded**
  on the 2026-12-24 boot (`triage/2026-12-24-raw-status-page.txt`, lsmod).
- DT node `video-codec@cc00000`, `qcom,sdm660-venus`, in sdm630.dtsi:2161,
  enabled by sdm660-xiaomi-jasmine.dts:847 which wayne inherits; 8 MiB
  `venus@9f800000` carveout is in the phone's dmesg.
- Firmware default is `qcom/venus-4.4/venus.mdt` (`venus/core.c:77`), not
  `qcom/vpu-1.0` (IRIS2+). File presence on the device is **unverified**.
- Modules are not auto-loaded: `/dev/videoN` for venus appears only after
  `modprobe venus-core venus-dec venus-enc`. The runner does that itself.
- `gst-launch-1.0` is absent; `gst-play-1.0` presence is unconfirmed on the
  installed image (the audit found no gstreamer in the device package — the
  card body says it is there). The runner reports which of the two exists, and
  falls back to the ffmpeg `h264_v4l2m2m` path when gst-play is missing.

## Manual fallback (no runner script)

```sh
sudo modprobe venus-core venus-dec venus-enc
ls -l /sys/class/video4linux/*/name | xargs -n2 cat      # find the venus/dec node
ls -l /dev/video*                                        # confirm it, group video
sudo gst-play-1.0 --videosink=kmssink /tmp/venus-test.mp4
sudo gst-play-1.0 --videosink=fpsdisplaysink /tmp/venus-test.mp4   # prints fps
sudo ffmpeg -benchmark -c:v h264_v4l2m2m -i /tmp/venus-test.mp4 -f null -
sudo dmesg | grep -i -E 'venus|smmu|iommu'
```

Sink order matters: the shell owns DRM master, so `kmssink` usually fails with
`Could not open DRM device`/permission; `fpsdisplaysink` then `fakesink` are the
useful fallbacks, and the venus IRQ delta is what proves the hardware ran.

GStreamer element expectation: the sdm660 venus driver registers a **stateful**
v4l2 mem2mem codec (HFI_VERSION_3XX, firmware `qcom/venus-4.4/venus.mdt`), so
the H.264 decode element is `v4l2h264dec` (gst-plugins-good v4l2 plugin), **not**
`v4l2slh264dec` — the latter is stateless-only and will not bind to the venus
node. `gst-inspect-1.0 | grep -i h264` should show `v4l2h264dec`. ffmpeg's
`h264_v4l2m2m` decoder uses the same stateful m2m path and is the more reliable
throughput measurement when gstreamer is absent from the image.

## Open items (nothing below is claimed as verified)

1. **The live run has never executed.** 2026-12-25 08:40 UTC: the only Wayne
   attached to the PC is the owner's **ImmortalWrt** unit (`ID_SERIAL_SHORT
   deadbeef001155`, `/tmp/acm2.log` shows `ImmortalWrt 25.12.1 … Dave's
   Guitar`), which is out of scope. The cheip-os handset (`884402d`, gadget
   serial `cheip-735`) is not enumerated on any USB port.
2. `172.16.42.1:22` answering is **not** evidence the phone is up: with the
   cheip-os gadget absent, the PC's route for that address falls through the
   default gateway (`ip route get 172.16.42.1` → `via 192.168.1.1 dev
   enxcef32c0d6244`), so the TCP connect that "opens" port 22 is the router's,
   not the handset's. Ping to 172.16.42.1 is 100 % loss. `getent hosts
   cheip-os` resolves to a stale `192.168.3.181` that is unreachable.
3. Firmware file presence, the actual gst elements, and the venus decoder node
   number are all still unverified on the device.
4. No fps number exists yet. The only fps figures in this folder are
   expectations, never measurements.
