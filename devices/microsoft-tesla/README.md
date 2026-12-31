# Lumia 830 (`microsoft-tesla`)

Snapdragon 400 (MSM8926), 1 GB of RAM, armv7. Tested on one RM-984 with Cheip OS 0.6.48.

The system is the one all Lumias share: kernel patches in `kernel/`, the device tree in `scripts/dtb-lumia.py`. This folder adds the **cameras**. The tracking issue for the phone is #144.

## Install

With the [web installer](https://cheipstudio-cmyk.github.io/cheip-os/install.html): pick Lumia 830. Cheip OS goes on the microSD card and Windows stays on the phone.

The cameras are not in the official image yet, because it is built without the patches below. To add them, see "Build" further down.

## Cameras

| | Rear | Front |
|---|---|---|
| Sensor | Sony IMX214 | 1.2 megapixels, chip number 9a30 |
| Photo | 2880 x 3840 in good light, 1440 x 1920 in the dark | 720 x 960 |
| Live view | about 25 pictures a second | 28 to 30, 20 in the dark |
| Focus | automatic, or where you tap | fixed |

| Folder | What it is |
|---|---|
| `kernel` | patches 0014 to 0019, on top of the shared `kernel/0001` to `0013`, and `config-additions` |
| `camera/service` | the camera service, its start scripts, installer and undo |
| `camera/tests` | tests with pretend cameras, no phone needed: `camera/tests/run.sh` on an ARM Linux computer |
| `camera/APP.md` | how a camera app can use it |
| `camera/v4l2loopback-ondemand.patch` | for v4l2loopback 0.15.4: the sensors are off while nobody looks |

### How it works

1. `lumia-cam-early` runs before the shell and puts up two virtual cameras, because the shell looks for cameras only once.
2. `lumia-cam` and `lumia-cam-front` load the drivers, read raw pictures, process them on the processor and write them to `/dev/video10` (rear) and `/dev/video11` (front). Both sensors share one bus address, so only one has power at a time.
3. The shell takes the rear one through `CHEIP_CAMERA_DEV`, which the installer writes to `/var/lib/cheip/shell.env`.

The shell in main knows one such camera. The front camera, settings by hand and full-size photos need changes to the camera app: [camera-app-0.6.48.patch](https://github.com/Naweed13/lumia-830-cameras/tree/main/app).

### Parts that belong to Nokia

They are not in here. On its first start `lumia-cam-import` reads them from the Windows on the same phone, as `cheip-firmware` does for Wi-Fi. That partition is opened read-only, and nothing is sent anywhere.

| Part | Without it |
|---|---|
| program of the lens chip | no focus |
| start values of the front sensor | the sensor's own values; not tried yet |
| colour tables | a plain table of our own; colours less exact |

### Build

`camera/build.sh` explains what it needs and makes `camera/package/`. The device tree from there takes the usual way through `scripts/dtb-lumia.py`. Then, as root on the phone, `sh package/install.sh` and a restart. To take it out again: `/usr/local/lib/lumia-cam/undo.sh`. It needs `media-ctl` from `v4l-utils`.

The installer refuses any phone but the Lumia 830 and any kernel but 6.16.12.

### Known limits

- Videos have no sound yet, probably the wrong microphone input.
- Videos are packed by the processor: there is no driver for the video chip.
- The light is a steady, weak one, not a full flash.
- With Wi-Fi on, its chip crashes on this phone. The cameras then start only after two minutes, because they wait for sound.
- The picture unit can write 16 bytes past a full buffer under heavy load. The service asks for 64 KB of spare room (`SPARE` in `camd.c`). Without it, other programs' memory gets damaged.
- Not tried: a phone whose Windows was erased, and starting with the device tree compiled from patch 0019. The test phone has the same entries, added to its finished device tree.

### Credits and licences

- ozero: patch 0014 (camera subsystem on MSM8226) and `allow_cache_hints` in 0015, after work by Luca Weiss for MSM8974.
- Linux: the IMX214 driver by Ricardo Ribalda (Qtechnology), camss and i2c-qcom-cci by their authors, the Lumia device tree by Jack Matthews, Ivaylo Ivanov, Dominik Kobinski and Rayyan Ansari.
- [v4l2loopback](https://github.com/v4l2loopback/v4l2loopback) by Vasily Levin, IOhannes m zmölnig and others.

`kernel` is GPL-2.0 (the device tree files BSD-3-Clause), `v4l2loopback-ondemand.patch` GPL-2.0-or-later, the rest GPL-3.0-or-later.
