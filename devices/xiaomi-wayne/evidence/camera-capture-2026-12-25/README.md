# t_4062c74f — one frame from the wayne rear sensor

**Status: NOT DELIVERED — no frame exists. The camera stack is up and the
pipeline streams, but the CAMSS write master never completes a frame.**

This directory is the evidence bundle, not a success report. The card's own
acceptance ("a non-empty frame file exists") is **not** met.

## Image / build under test

| item | value |
| --- | --- |
| GitHub Actions run | **51677927038** — `Port images`, conclusion `success`, 2026-12-24 22:24:44Z |
| head commit | `979cc3642b08160eb81aca05c9f19815f94766e1` (main) |
| kernel | `7.2.15-sdm660 #3-xiaomi-wayne SMP PREEMPT Thu Dec 24 22:59:32 UTC 2026 aarch64` |
| device | Xiaomi Mi 6X (`wayne`), serial `884402d`, DT model "Xiaomi Mi 6X" |
| kernel patches in the image | `0001` (camss+cci), `0007` (camss streaming fix for sdm660), `0008` (imx376/imx486), `0009` (jasmine sensors) |

Patch `0007` **is** in the running image: the camss node carries three power
domains (top/vfe0/vfe1) and the ISPIF subdevices exist for `CAMSS_660`.

## 1. Probe: camss, cci and all three sensors bind, no deferral loop

```
$ i2c drivers bound
imx486: 1-0010 bind uevent unbind
imx376: 0-001a 1-001a bind uevent unbind

$ dmesg | grep -ci 'deferred probe|EPROBE_DEFER'   -> 0

$ media-ctl -d /dev/media0 -p | grep -c '^- entity' -> 26
$ v4l2-ctl --list-devices
Qualcomm Camera Subsystem (platform:ca00020.camss):
	/dev/video0 ... /dev/video5
	/dev/media0
```

Only benign lines in the ring buffer (`Fixed dependency cycle(s) ...` from the
camss <-> cci i2c bus and sensors, plus `platform ca00020.camss: Adding to
iommu group 2`). Full dump: `dmesg-probe.txt`.

Rear main sensor = **`imx486 1-0010`** (CCI bus 1, addr 0x10 -> `msm_csiphy1`),
which libcamera lists as camera 1, "Internal back camera".

## 2. Topology (`media-ctl -d /dev/media0 -p`)

- `media-ctl-topology-boot.txt` — the graph as probed at boot (10 links
  ENABLED, 94 disabled, 18 IMMUTABLE).
- `media-ctl-topology-path.txt` — after enabling the one capture path and
  setting formats; the receiver chain is

```
imx486 1-0010:0  ->  msm_csiphy1:0   [ENABLED]
msm_csiphy1:1    ->  msm_csid1:0     [ENABLED]
msm_csid1:1      ->  msm_ispif1:0    [ENABLED]
msm_ispif1:1     ->  msm_vfe0_rdi0:0 [ENABLED]
msm_vfe0_rdi0:1  ->  msm_vfe0_video0:0 [ENABLED,IMMUTABLE]  = /dev/video0
```

all pads `SRGGB10_1X10/4032x3016`.

## 3. `cam -l` (libcamera v0.8.0)

```
Available cameras:
1: Internal back camera (/base/soc@0/cci@ca0c000/i2c-bus@1/camera@10)
2: Internal front camera (/base/soc@0/cci@ca0c000/i2c-bus@1/camera@1a)
```
libcamera logs `No static properties available for 'imx486'`, no
`imx486.yaml` IPA tuning file, and `Failed to create camera sensor helper for
imx486` — the simple pipeline can enumerate the sensor but has no tuning data
for it, which is why the capture below is done with `media-ctl` + `v4l2-ctl`.

## 4. Capture attempt (the blocker)

Exact command (root, after the path and formats above):

```
media-ctl -d /dev/media0 --set-v4l2 '"imx486 1-0010":0[fmt:SRGGB10_1X10/4032x3016]'
# ... same fmt on csiphy1/csid1/ispif1/rdi0 pad 0 and 1
v4l2-ctl -d /dev/video0 --set-fmt-video=width=4032,height=3016,pixelformat=pRAA \
         --stream-mmap=1 --stream-count=1 --stream-to=/tmp/cam/frame.raw
```

Result: **`VIDIOC_STREAMON` succeeds, the frame never arrives** — `frame.raw`
is 0 bytes, `v4l2-ctl` blocks until it is killed, and the driver then reports
`qcom-camss ca00020.camss: VFE halt timeout`.

Two things had to be fixed before the pipeline would even start:

1. the mbus code must be the one the sensor actually reports. `imx486`
   forces `SRGGB10_1X10` (its `codes[]` entry 0, no flip), while camss maps
   `SRGGB10_1X10 -> V4L2_PIX_FMT_SRGGB10P` (`pRAA`). Asking for `SBGGR10` +
   `pBAA` makes `v4l2_subdev_link_validate()` fail and STREAMON returns
   `-1 EPIPE` with `Failed to start media pipeline: -32`.
2. a failed stream leaves the VFE wedged: after the first `VFE halt timeout`
   every later STREAMON fails with EPIPE until the platform device is
   unbound/rebound (`echo ca00020.camss > /sys/bus/platform/drivers/qcom-camss/unbind`).

## 5. Why no frame — interrupt evidence

`/proc/interrupts` during a 6 s stream: `msm_ispif` +180 (≈30 fps SOF),
`cci` +122 (sensor register traffic), `msm_vfe0` storming at ≈550/s.

Dynamic debug on `camss-vfe-4-8.c` (the gen1 VFE ISR) for one 5 s stream on
VFE0 and one 8 s stream on VFE1 (same sensor path, `msm_vfe1_rdi0` /
`/dev/video3`) gives the status words (`status1` bits per
`VFE_0_IRQ_MASK_1_*`):

| status1 | meaning | VFE0, 5 s | VFE1, 8 s |
| --- | --- | --- | --- |
| `0x20000000` | `RDIn_SOF(0)` — start of frame | 116 | 218 |
| `0x00000200` | `IMAGE_MASTER_0_BUS_OVERFLOW` | 30 | 153 |
| `0x20000200` / `0x20000210` | SOF + overflow | 9 | 13 |
| `0x00000000` | spurious (no status bit) | 154 | 383 |

`status0` only ever shows `RDIn_REG_UPDATE(0)` (`0x20`) and `RESET_ACK`.
There is **no `IMAGE_MASTER_n_PING_PONG` and no `IMAGE_COMPOSITE_DONE`**.

Reading: the sensor -> CSIPHY -> CSID -> ISPIF -> VFE RDI path is alive — the
RDI sees start-of-frame at ≈27-30 fps and applies the register update. The
VFE write master then overflows on every frame, i.e. its AXI writes to the
frame buffer never drain, so no frame is completed and the halt IRQ never
arrives (`VFE halt timeout` on streamoff). Same on both VFE instances, so it
is not a VFE0 power-domain problem.

That is a **kernel driver/memory-path defect**, not a DTS, sensor or topology
problem. Candidates, in order: VFE write-master/UB configuration for the RDI
line, VBIF/AXI QoS or bus vote for `CAMSS_660` (`vfe_res_660` has no
`icc_res`, unlike `sm6150`), and the IOMMU/CMA buffer mapping used for the
RDI output. It needs a driver patch and a new CI image — nothing on the device
can fix it.

## 6. Reproduce / re-run

```
run-phone.sh                    # PC hop -> phone hop runner (PHONE_SCRIPT=<b64> PHONE_ROOT=1)
reset-camss.sh                  # unbind/bind camss + rebuild the path + formats
capture-frame.sh                # links + format propagation + one-frame capture
probe-stream-dbg.sh             # reset + path + dyn-debug ISR histogram (VFE0)
stream-vfe1.sh                  # same via msm_vfe1_rdi0 -> /dev/video3
probe-irq.sh                    # /proc/interrupts + clk rates around a stream
pull-evidence.sh                # evidence pull + leave the driver healthy
```

Safety notes: nothing here writes a partition, clears the ring buffer by
default (except the dyn-debug runs, which save it to `/tmp/cam-dbgk/`), or
reboots. The unbind/bind is the only write and it is reversible; it is also
how the driver is left healthy after a failed capture (26 entities, 0
non-immutable links enabled).

## 7. What is missing for "done"

1. A kernel patch fixing the VFE RDI write path on SDM660 (see §5).
2. A new `Port images` run with that patch.
3. Re-run `reset-camss.sh` + `capture-frame.sh` on the new image; then this
   directory gets a real `frame.raw` (4032x3016 SRGGB10P = 24,321,024 B) and
   the card can be completed.
