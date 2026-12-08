# Redmi 12 5G (`xiaomi-sky`): hardware status

Tested on a XIG03 (au), pmOS from microSD on slot a, mainline 6.18.

Last updated: 2026-12-09

| Component | Model | Status | Notes |
|---|---|---|---|
| Screen | Tianma m19_36_02_0a (NT36672C), 1080x2460, DSC video; KTD3136 backlight | Partial | Bootloader framebuffer only (simpledrm): console shows. Brightness works through `/sys/class/backlight/1-0036` (KTD3136 on I2C, kernel/0010; dimming tested); no panel driver, so the panel itself is never blanked |
| Touchscreen | Novatek NT36672C (SPI, Tianma panel) | Works | Loads at boot, uploads `/lib/firmware/novatek/xiaomi-sky/novatek_ts_fw.bin` (from the phone, not in git), 10 fingers, full 1080x2460 range. Nothing uses it yet: there is no graphical shell without a panel driver. The SPI runs on GPI DMA only; QUP wrapper 1 needs its stock SID 0x403 in the DTS, without it the first transfer deadlocks the bus |
| Internal storage | UFS, `qcom,sm4450-qmp-ufs-phy` (our patch) | Works | |
| microSD | sdhc_2 @ 0x8804000 | Works | pmOS rootfs |
| Buttons | PMIC pwrkey + resin (volume down), GPIO 53 (volume up) | Works | |
| USB (peripheral) | dwc3 + femto PHY | Works | USB networking + SSH at 172.16.42.1. The ADSP's charger detection drops it on start and on every plug-in; `xiaomi-sky-usb-fix` rebinds the controller (~7 s) |
| USB OTG / host | Type-C | Not working | |
| Wi-Fi | Qualcomm WCN3988 on WPSS (ath10k_snoc) | Works | 2.4 + 5 GHz; WPSS started by a udev rule at boot, NetworkManager reconnects. The chip has no MAC of its own (random each boot), but NetworkManager uses a stable one per network |
| Bluetooth | WCN3988 on UART (QUP wrapper 0 SE2) | Works | Firmware `apbtfw0b.tlv` and `apnv0b.bin` (links to the stock `cmbtfw13.tlv` and `cmnv13_jp.bin`), address from `bootmac`. Scanning and pairing work (bonded with an iPhone); A2DP audio plays to AirPods Pro through PipeWire (needs `pipewire-spa-bluez`). Calls (HFP) untested. kernel/0011 keeps the host side of IBS awake (the chip never acks a wake after it sleeps). kernel/0012 sets the chip up once per boot and keeps it running: a power-off pulse does not reliably reset it (its supplies are shared with Wi-Fi), so before, setting the address made it fail on about 2 boots in 5. Now 5 of 5 boots, 10 of 10 address changes, 5 of 5 off/on. Both cost some idle power |
| Battery / fuel gauge | ADSP battery manager (pmic-glink, qcom_battmgr) | Works | Level, voltage, temperature, health. Needs the ADSP firmware from `modem_a` in `/lib/firmware/qcom/sm4450/xiaomi/sky/` |
| Charger | ADSP (pmic-glink, ucsi) | Works | Plug-in detected (USB type, online, current) |
| Charge limit | ADSP `BATT_CHG_CTRL_EN` (kernel/0007) | Untested | `xiaomi-sky-charge-limit` stops charging at 80 % and resumes at 75 % (`/etc/charge-limit.conf`). The firmware accepts the on/off command; whether it really stops charging is not yet checked on a battery below full. The firmware's own charge limit (opcode 0x48) gets no answer |
| CPU frequency | EPSS (qcom-cpufreq-hw), 6x A55 + 2x A78 | Works | 499-1958 MHz and 691-2208 MHz, schedutil. sm4450.dtsi gives EPSS the 9.6 MHz `bi_tcxo_div2`, so every frequency read half; the DTS points it at the 19.2 MHz CXO like stock. Top/bottom speed ratio checked with a benchmark |
| Thermal | tsens v2 x2 (stock thermal-sensor@c263000/c265000) | Partial | 22 zones with the stock names (6 little-core, 4 big-core, CPU subsystem, GPU, DDR, camera, video, modem, AOSS) read about 30 C idle; loading the big cores warms the big-core sensors most. The GPU zone throttles the GPU past the stock 95 C trip (steps down its speeds, checked by lowering the trip to 35 C: 765, 605, 500 MHz, then back to 955) and shuts the phone down at 115 C; 4 minutes of vkmark at 955 MHz peaked at 41 C. Other zones are readings only (the CPU's LMh throttling works on its own) |
| GPU | Adreno 613 | Partial | Off-screen rendering works: Vulkan (Turnip) and OpenGL ES 3.2 (FD613), vkmark 2318 at 955 MHz, no hangs. kernel/0013 adds the A613 (an A610 variant: chip 0x06010300, highest bank bit 15) and SM4450 UBWC data; kernel/0015 keeps the GPU SMMU clock vote on (without it the phone freezes at boot), caps that SMMU at the stock 5 context banks and 7 stream match groups, and has the kernel switch GX on (no GMU). Needs the stock `a630_sqe.fw` and `gen6_3_26_0_zap.mbn` (as `qcom/sm4450/xiaomi/sky/a613_zap.mbn`). The device package loads `msm` at boot with `separate_gpu_kms=1` (no display driver yet; msm autoloads only for MDSS). Speeds follow the stock speed bin read from the fuse (QFPROM 0x119, bits 5-12): this phone is bin 201, 340-955 MHz; throttled past 95 C (see Thermal) |
| Modem | MPSS + IPA | Not working | |
| Audio | FourSemi FS15xx amp, Qualcomm codec | Not working | |
| Haptics | PM7250B LDO vibrator (SPMI SID 9, 0x5300) | Works | Mainline pm8xxx-vibrator (`qcom,pmi632-vib`, same registers); force-feedback input device `pm8xxx_vib_ffmemless` |
| IR blaster | LED on SPI (QUP wrapper 1 SE4, CS 1) | Works | Mainline ir-spi, `/dev/lirc0` (raw transmitter); the LED lights up (seen through a phone camera while sending) |
| Flash LED | GPIO-switched flash chip (PM7250B GPIO 5 torch, GPIO 3 flash) | Partial | Torch works as `/sys/class/leds/white:flash` (gpio-leds); the flash pulse is not wired, it would need a timeout |
| Fingerprint | Goodix | Not working | |
| NFC | NXP NCI 2.0 controller (stock `qcom,sn-nci`), I2C 0x28 on QUP wrapper 0 SE0 | Partial | Mainline nxp-nci; `nfc0` powers on and the chip answers reset and init (NCI 2.0, manufacturer 0x04 = NXP), a FeliCa card (Suica/PASMO) held to the back is detected and activated (needs kernel/0014: mainline drops the activation notification as too short). Reading its data not tested yet. Its supply (L21B, shared with Bluetooth) is kept always on |
| Sensors | ADSP-managed | Not working | |
| Cameras | not identified yet | Not working | |
| RTC | PMK8350 RTC | Not working | No `/dev/rtc0` (no RTC node in the DTS), so the time comes only from the network |
| Suspend | s2idle / deep | Untested | The kernel offers `mem` (deep); never tried, the screen and modem are not working yet |
| Reboot to bootloader | nvmem reboot-mode (PMK8350 SDAM 0x7148) | Works | `sudo reboot bootloader`; needs kernel/0003 patch. Never use warm reset (hangs) |
| Slot switching | crDroid boot HAL / `xiaomi-sky-set-slot` | Works | crDroid -> Cheip OS: Magisk module `tools/magisk-switch-cheipos` (action button calls `IBootControl` setActiveBootSlot(0)). Cheip OS -> crDroid: hold Volume Up 3 s and release (`xiaomi-sky-hotkey.service`) or run `switch-crdroid`: `xiaomi-sky-set-slot b` does what the HAL does (swaps the type GUIDs of every A/B pair, 0x3f on the new side, clears the active bit on the old one, both GPT copies) and sets UFS bBootLunEn (1 = slot a, 2 = slot b; ABL refuses a LUN/slot mismatch). Byte-identical to the HAL output (`--test`), refuses a mixed table, writes everything back on failure. Never `qbootctl -s`: it swaps only its sdm845 list and ABL then refuses both slots (`ValidateSlotGuids`); recovered with `fastboot flash partition:4` from a GPT backup |
| SMMU | apps_smmu @ 0x15000000 | Works | needed by Wi-Fi |
