# Redmi 12 5G (`xiaomi-sky`)

Also sold as Redmi Note 12R and POCO M6 Pro 5G. Snapdragon 4 Gen 2
(SM4450), arm64, 1080x2460 screen, UFS storage, microSD.

## Status: port, stage 1

Cheip OS does not run on this phone yet. Mainline Linux knows only the
core of the SM4450: CPUs, clocks, interrupts and one serial port. Storage,
USB, the PMIC, the screen and the GPU have no upstream nodes, so the
kernel can reach the initramfs and stop there.

What is in this folder:

| File | What it is |
|---|---|
| `kernel/sm4450-xiaomi-sky.dts` | device tree on top of upstream `sm4450.dtsi`: serial console, splash framebuffer (disabled until its address is known) |
| `kernel/config-additions` | merged on top of the arm64 `defconfig` |
| `pmaports/linux-postmarketos-qcom-sm4450` | mainline kernel package |
| `pmaports/device-xiaomi-sky` | device package and `deviceinfo` |
| `build.sh` | copies both into pmaports and builds them |

There is no `install.json` yet: the installer offers a device once it boots
to Cheip OS.

## Next, in order

1. **Splash framebuffer.** Done in the DTS from the stock XIG03 firmware
   (`0xb8000000`): the boot log should show on screen through simpledrm,
   which is also how the Lumia draws. Not seen on a phone yet.
2. **PMIC and SPMI** (PM4450 / PM7250B family in the vendor tree):
   regulators, power key, volume keys, charger.
3. **UFS** and **USB** (`dwc3`, peripheral mode): rootfs on internal storage
   and `ssh user@172.16.42.1`. This is where the port becomes usable.
4. **SDHC 2** (microSD), then **touch** (check the vendor DTS: the panel
   ships with more than one touch IC).
5. **MDSS + DSI panel**, **Adreno 613** (freedreno), Wi-Fi (WCN3988 via
   ath10k), audio, modem.

From the stock XIG03 firmware (V14.0.2.0): SoC id 568 (SM4450, "Ravelin"),
panels `xiaomi_m19_42_03_0b` / `0c` (DSC video mode, I2C backlight), Focaltech
touch, Goodix fingerprint, FourSemi FS15xx speaker amplifier, TrustZone GPIOs
0–3 and 18–21.

The vendor kernel source is on Xiaomi's GitHub
(`MiCode/Xiaomi_Kernel_OpenSource`, branch for `sky`): the board DTS there
holds the register addresses, GPIOs and regulators for each step.

## Install (by hand, for porting)

You need: Mi Unlock (the waiting period applies), a Linux PC with
pmbootstrap, and a backup of `boot`, `vendor_boot` and `dtbo` made while the
stock system works.

```sh
sh devices/xiaomi-sky/build.sh
pmbootstrap init                 # device: xiaomi-sky, ui: cheip (see docs/PORTING.md step 3)
pmbootstrap install
# reboot the phone to fastboot (power + volume down), then:
pmbootstrap flasher boot         # fastboot boot: writes nothing to the phone
```

`fastboot boot` leaves the stock system as it was: a reboot goes back to
MIUI / HyperOS. Don't `fastboot flash` anything until UFS works.
