# Xiaomi Redmi 5A (`xiaomi-riva`)

Snapdragon 425 (MSM8917), 2 GB RAM, Adreno 308, 720×1280 panel. 64-bit
(aarch64). Uses the generic postmarketOS port `qcom-msm89x7`
(`linux-postmarketos-qcom-msm89x7`), started by
[lk2nd](https://github.com/msm8916-mainline/lk2nd) from the `boot`
partition. Cheip OS lives on `userdata`.

Status: `port`. Tested on real hardware (`S88505CA1`, ILI9881C panel,
FocalTech FT5306 touch, TI `bq25601` charger, TI `bq27426` fuel gauge) with
Cheip OS `0.6.48` on Linux `7.1.3-msm89x7`.

## Install

Cheip OS replaces Android: everything on the phone is erased. Back up `boot`,
`modemst1`, `modemst2`, `fsg`, and `fsc` first. Write only to `boot` and
`userdata`: never write to `aboot`, `sbl1`, `rpm`, `tz`, or `modem`.

1. Unlock the bootloader (Mi Unlock).
2. Download `lk2nd-msm8952.img` (covers MSM8917) and `xiaomi-riva.img`.
3. Boot into Fastboot (`Volume Down + Power`) and flash:

```sh
fastboot flash boot lk2nd-msm8952.img
fastboot flash userdata xiaomi-riva.img
fastboot reboot
```

Back to MIUI/Android: enter Fastboot (`Volume Down + Power`) and flash a
stock MIUI fastboot ROM or restore your `boot` backup and recovery.

## What works

- **Display & GPU:** 720×1280 at 60 fps (`linuxkms-skia-opengl` on Adreno 308 with `firmware-qcom-adreno-a300`).
- **Touch & capacitive keys:** FocalTech FT5306 (`edt_ft5x06`) + `riva-touchkeys` turning the three capacitive keys below the screen into Recents, Home, and Back with configurable haptic feedback (`/var/lib/cheip/touchkeys-vibe-ms`).
- **Wi-Fi & Bluetooth:** WCN3620 (`wcn36xx`), tested with 0% packet loss.
- **Modem & SIM (4G LTE):** `riva-modem.start` opens the `bam-dmux` QMI DPM data port so `wwan0` appears and `ModemManager` registers the Qualcomm MSM8917 modem automatically on boot (tested on Indosat 4G LTE, SIM + USSD working).
- **Audio:** `riva-audio.start` enables the `xiaomi-riva` UCM profile, switches between Speaker and Headphones on jack events, and switches to Earpiece (`EAR_S`) during `VoiceMMode1` calls.
- **Flashlight & Notification LED:** `riva-leds-dtb` adds the SGM3780 flashlight (`white:flash`, GPIO 93/90) and AW2013 single-color white indicator LED (`0x45` on `i2c@78b6000`, channel 0). `riva-charge-led` lights the white LED while plugged in/charging.
- **Charging, Battery & Suspend:** TI `bq25601` charger + `bq27426` fuel gauge, plus `cheip-sleep` (rebinds `edt_ft5x06` after wake).

## Known limitations

- **Camera:** `cci@1b0c000` is currently disabled in the upstream `msm8917-xiaomi-riva` DTB.
- **Proximity sensor:** `qcom-smgr-prox` probes in IIO, but `iio-sensor-proxy` does not yet consume its buffer-only channel.
- **Speaker pop:** Brief amp power-up/down pop on AW8738 when ALSA opens/closes PCM.
