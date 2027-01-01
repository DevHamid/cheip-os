# OnePlus 5T (`oneplus-dumpling`) Port

Porting Cheip OS to the OnePlus 5T (`msm8998`) as an experimental device, built in a fork via GitHub Actions and flashed from Windows.

## Language

**Target Device**:
The OnePlus 5T (`oneplus-dumpling`, Snapdragon 835 / `msm8998`, single `boot` partition, UFS storage) used as an experimental port machine rather than a daily driver.
_Avoid_: Phone, daily driver

**Mainline Fork Kernel**:
The community `msm8998-mainline/linux` `mainline/6.1` kernel tree used as the starting point for this port, with the archived postmarketOS `6.0` kernel kept only as a fallback reference.
_Avoid_: Stock kernel, downstream kernel

**Vendor Blobs**:
Proprietary firmware files (GPU, Wi-Fi, modem, DSP) required by hardware on the **Target Device**, fetched during cloud builds and never committed to git.
_Avoid_: Firmware, drivers

**Dump Folder**:
The local directory `../oneplus-dumpling-dump/` outside the repository where backups, logs, and extracted device files are stored.
_Avoid_: Backup folder, repo folder

**Temporary Boot**:
Testing a boot image in RAM via `fastboot boot` without writing to internal storage, preferred before any persistent flash.
_Avoid_: Flash, install

**OxygenOS Firmware Package**:
The official OxygenOS 10.0.1 full firmware zip for the **Target Device**, kept in the **Dump Folder** for recovery and for extracting the reference boot image and device tree; it is not installed on the phone.
_Avoid_: Stock ROM (when installing), Evolution X

**Current System**:
The Evolution X 11.4.1 installation already on the **Target Device** with its bootloader unlocked and no root assumed; its firmware base is retained rather than being replaced with OxygenOS.
_Avoid_: Stock Android, OxygenOS

**Console Baseline Image**:
A plain postmarketOS command-line image built first to verify that the **Target Device** boots and is reachable over USB networking, before the Cheip OS graphical interface is enabled.
_Avoid_: Final image, installer image

**Hardware Bring-up Step**:
One item in the agreed bring-up sequence (display, touch, USB, battery, Wi-Fi, GPU, sensors, Bluetooth, audio, modem, camera, deep sleep), skipped if 3 consecutive tests show no progress (except display and USB).
_Avoid_: Feature, milestone
