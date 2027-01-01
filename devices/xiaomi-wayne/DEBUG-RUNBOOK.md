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

## The screen is black but the phone answers: bring the panel back

Owner report 2026-12-25: after a screenshot (Power + Volume Down) the panel went
black and would not wake. The phone was **not** hung - SSH answered and
`/usr/bin/cheip-shell` kept running. What the shell left behind:

    /sys/class/graphics/fb0/blank                         = 4   (FB_BLANK_POWERDOWN)
    /sys/class/backlight/backlight/bl_power               = 4   (panel powered off)
    /sys/class/backlight/backlight/brightness             = 0

### The writes that do nothing

    echo 0    > /sys/class/backlight/backlight/bl_power      # accepted, panel stays dark
    echo 2000 > /sys/class/backlight/backlight/brightness    # accepted, panel stays dark

That is what was tried first, and it is not enough: on this phone the panel is
blanked through the **framebuffer console** (`console=tty0` in
`deviceinfo_kernel_cmdline`, and `loglevel=4` on purpose so `consoleblank` can
blank it), and `bl_power` only drives the backlight class device. While
`fb0/blank` is 4 nothing lights the panel.

### The order that works

As root on the phone (over the PC hop; `sudo -A` with a `SUDO_ASKPASS` file, see
PARITY-MATRIX.md):

    # 1. unblank the framebuffer - the one write nobody had done
    echo 0 > /sys/class/graphics/fb0/blank
    # 2. then the panel's power, then its light
    echo 0    > /sys/class/backlight/backlight/bl_power
    echo 2000 > /sys/class/backlight/backlight/brightness
    # 3. look: 0, 0, <brightness>
    cat /sys/class/graphics/fb0/blank /sys/class/backlight/backlight/bl_power \
        /sys/class/backlight/backlight/brightness

If `blank` goes back to 4 within seconds, the console blanked it again (it does
that after `consoleblank` seconds with nothing printed). Reset its timer, and
let the shell re-assert the screen:

    printf ' ' > /dev/tty0          # any console write resets the blank timer
    rc-service cheip-shell restart  # the shell sets screen-on again at start

If the panel is lit but shows the **last frame frozen**, the renderer stopped
presenting: `rc-service cheip-shell restart`. A snapshot taken from the evdev
thread used to do exactly that on the Skia backend (`take_snapshot()` off the
event loop, fixed in PR #43).

### How far this is proven

Steps 1-3 are the same writes the shell now does on every wake
(`system::set_screen`, `controller::display_wake`, PR #43), and the owner's
attempt failed because `fb0/blank` was never written. They are **not yet
confirmed on the handset**: the phone was not on the cable when this was written
(the USB gadget on the PC was the ImmortalWrt unit, LuCI at 192.168.1.1), so the
proof is still the owner's next cycle - screenshot, black, power, panel back,
`fb0/blank` 0, and one of these lines in `/var/log/cheip-shell.log`:

    cheip-shell: display: fb blank was 4, unblanking
    cheip-shell: screenshot: snapshot in <n> ms
