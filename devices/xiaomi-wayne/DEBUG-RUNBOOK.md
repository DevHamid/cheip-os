# Debug everything in one flash — runbook

The goal: flash **one** image, then inspect every subsystem remotely, instead
of one rebuild per feature. This is the bring-up lane, not a product release.

## What the image is

Built from branch `dvfs-osm-test` with `ui=none` (console). It is the normal
console port **plus** two things:

1. **DVFS** — patches `0004` (PR239 OSM clock driver) and `0005`
   (`qcom,osm-no-tz` on wayne), plus `CONFIG_SDM_CPU_OSM_660=y`. Verified to
   build (run 49946671394) and the node/OPPs are in the shipped DTB.
2. **Debug toolkit** — `bluez`+`bluez-openrc`, `wpa_supplicant`+`iw`,
   `v4l-utils`+`libcamera`+`libcamera-tools`, `i2c-tools`, `usbutils`,
   `evtest`, `libqmi`, `alsa-utils`, `strace`, `libdrm-tests`, added to
   `device-xiaomi-wayne`'s `depends` so they land in every image (the `pkg/`
   EXTRA hook is gated `ui!=none` and would not reach a console build).

Console, not desktop, on purpose: it boots straight to sshd with no Skia/UI
risk, and every subsystem is inspectable from a shell.

## Flash it

Nothing is written to userdata (`tools/romzip/update-binary` never touches it).

Two ways, safest first:

- **Recovery zip (recommended for a full ROM):** Actions → *Recovery zip
  (rom.zip)* → run for `xiaomi-wayne`. Then from TWRP:
  `adb sideload cheip-os-xiaomi-wayne-<ver>.zip`. It backs up `boot` first and
  writes `boot` + `system` only.
- **Images directly (faster, no recovery needed):**
  `fastboot flash boot xiaomi-wayne-boot.img` and
  `fastboot flash system xiaomi-wayne.img` (from the release `ports`, matched
  pair — same sha256 as the run). One variable per flash.

Do **not** `fastboot boot` the console image expecting the rootfs to matter —
`fastboot boot` only loads the kernel+initramfs; the rootfs lives on `system`.

## Reach it

The phone exposes sshd over the USB cable at `172.16.42.1` (pmOS default).
From the PC the phone is plugged into: `ssh user@172.16.42.1` (password is the
build password). From this dev box the path is two-hop: ssh to the PC, then a
quoted `ssh` to `172.16.42.1` (the address is on the PC's USB-net, not routable
from here — see the `remote-host-debug-access` skill).

## Collect one report

`/opt/data/deliver/wayne-debug-collect.sh` — copy it to the phone and run:

```
scp wayne-debug-collect.sh user@172.16.42.1:/tmp/     # or cat-pipe over ssh
ssh user@172.16.42.1 'sh /tmp/wayne-debug-collect.sh > /tmp/wayne-report.txt 2>&1; cat /tmp/wayne-report.txt'
```

It prints one section per commit: DVFS/OSM, idle, thermal, camera, modem,
wifi, bluetooth, gpu, audio, rootfs mount, battery, and `dmesg` err/warn. One
paste then covers every subsystem.

## What each section proves

| Section | Commit / feature | What "working" looks like |
|---|---|---|
| DVFS/OSM | 0004+0005 | `cpufreq-dt` policy present, `scaling_available_frequencies` non-empty, OSM probed in dmesg |
| idle | 0002 | one retention state/cpu, no `cpuidle.off`, no PSCI stall spam |
| thermal | sdm630 tsens | zones with sane temps; cdev list shows what can throttle |
| camera | 0003 | `/dev/media*` exists, camss/cci probed (no sensor driver yet, so no frames) |
| modem | control plane | `qrtr-lookup` lists nodes, `mmcli -L` finds the modem |
| wifi | wcn3990 | `iw dev` shows a wlan iface, board-id fetched in dmesg |
| bluetooth | wcn3990-bt | `hci0` in `bluetoothctl list` |
| gpu | adreno 512 | `/dev/dri/card0`, msm/dpu in dmesg |
| audio | sdm660-sndcard | card in `/proc/asound/cards`, `aplay -l` lists devices |
| rootfs | image | `/` mounted from `pmOS_root`, `df` sane |

## Reverting

`fastboot flash boot` of the previous boot image, or restore the backup the
recovery zip took on `/sdcard/wayne-backup`. DVFS is the only risky change;
if the phone hangs at boot after it, that itself answers the OSM/TZ question —
flash the previous boot back and note it.
