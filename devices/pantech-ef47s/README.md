# Pantech Sky Vega Racer 2 (`pantech-ef47s` / IM-A830S)

Port of Cheip OS to the Pantech Sky Vega Racer 2 (IM-A830S): Qualcomm MSM8960 v3.1 (Snapdragon S4 Plus, dual Krait up to 1.51 GHz, 32-bit `armv7`), 1 GB RAM, 16 GB eMMC, Adreno 225 GPU, 720x1280 ROHM MIPI DSI LCD, Atmel maXTouch touchscreen, PM8921 battery charger, Qualcomm WCN3660 (RIVA) Wi-Fi + Bluetooth 4.0, and WCD9310 (Tabla 2.x) audio over SLIMbus.

## Install

Cheip OS runs from `userdata` (`/dev/mmcblk0p24`), booted by `lk2nd-msm8960` in the `boot` partition (`/dev/mmcblk0p7`). The stock `modem` (`/dev/mmcblk0p1`) and `system` (`/dev/mmcblk0p13`) partitions are left untouched and mounted **read-only** at boot to provide on-device firmware (RIVA `wcnss.*`, `WCNSS_qcom_wlan_nv.bin`, and Adreno 225 `a225_*.fw`) with zero vendor blobs in git.

See [`install.json`](install.json) for step-by-step instructions.

## What's in this folder

- [`device.json`](device.json), [`install.json`](install.json): device metadata and install guide.
- [`lk2nd/`](lk2nd): `lk2nd-msm8960` board support patch (keypad, safe `ramoops` at `0x9fd80000`, `pantech,ef47s` detection).
- [`kernel/`](kernel): `linux-postmarketos-qcom-apq8064` (mainline 7.2 `apq8064-mainline` `s4_staging`) plus 8 patches:
  - `0001`: `qcom-msm8960-pantech-ef47s.dts` (PM8921, display/MDP4/DSI0/ROHM panel, Adreno 225 GPU + `gfx3d_pd`, Atmel maXTouch, RIVA Wi-Fi/BT, SLIMbus + WCD9310 audio, GSBI1 I2C + TI TPS61050 flashlight)
  - `0002`: PM8921 SSBI battery charger + XOADC telemetry driver
  - `0003`: Legacy MSM8960 RIVA MDT header + `qcom,legacy-riva` WCNSS control support
  - `0004`: ROHM 720x1280 MIPI DSI video-mode panel + HS-mode DCS backlight driver
  - `0005`: Fix `mmci` DMA race when `mmc_run_bkops` issues synchronous `EXT_CSD` reads
  - `0006`: Accept MSM8960 SLIMbus manager PGD product code (`0x01`) in `qcom-ctrl`
  - `0007`: Support legacy v0 RIVA Wi-Fi firmware `1.2.2.26` in `wcn36xx`
  - `0008`: Put TPS61050 into shutdown mode at zero brightness and cap torch at 200 mA
- [`device-pantech-ef47s/`](device-pantech-ef47s): postmarketOS device package (`deviceinfo`, `kernel-cmdline.conf`, `modules-initfs`).
- [`pkg/`](pkg): `cheip-device-pantech-ef47s` device fixes (read-only firmware mount + RIVA start, `bluealsa` Bluetooth audio, ALSA WCD9310 48 kHz dmix + headphone jack watcher, KMS GPU `shell.env`, backlight keep-on, `ondemand` cpufreq, Wi-Fi NM config).
