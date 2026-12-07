# Redmi 12 5G (`xiaomi-sky`): hardware status

Tested on a XIG03 (au), pmOS from microSD on slot a, mainline 6.18.

Last updated: 2026-12-07

| Component | Model | Status | Notes |
|---|---|---|---|
| Screen | Xiaomi m19 panels (42_03_0b/0c), 1080x2460, DSC video | Partial | Bootloader framebuffer only (simpledrm): console shows, no brightness or blanking |
| Touchscreen | Novatek NT36672C (SPI, Tianma panel) | Not working | Driver + GPI DMA added; the first SPI read freezes the phone. Kept off with `/etc/modprobe.d/no-touch.conf` |
| Internal storage | UFS, `qcom,sm4450-qmp-ufs-phy` (our patch) | Works | |
| microSD | sdhc_2 @ 0x8804000 | Works | pmOS rootfs |
| Buttons | PMIC pwrkey + resin (volume down), GPIO 53 (volume up) | Works | |
| USB (peripheral) | dwc3 + femto PHY | Works | USB networking + SSH at 172.16.42.1. The ADSP's charger detection drops it on start and on every plug-in; `xiaomi-sky-usb-fix` rebinds the controller (~7 s) |
| USB OTG / host | Type-C | Not working | |
| Wi-Fi | Qualcomm WCN3988 on WPSS (ath10k_snoc) | Works | 2.4 + 5 GHz; WPSS started by a udev rule at boot, NetworkManager reconnects; random MAC each boot |
| Bluetooth | WCN3988 on UART (QUP wrapper 0 SE2) | Partial | Chip starts, firmware `cmbtfw13.tlv` + `cmnv13_jp.bin` loads, address from `bootmac`, BlueZ sees it. Commands sent after the chip's IBS sleep get no answer (22 wakes sent, 3 acks), so scanning crashes it |
| Battery / fuel gauge | ADSP battery manager (pmic-glink, qcom_battmgr) | Works | Level, voltage, temperature, health. Needs the ADSP firmware from `modem_a` in `/lib/firmware/qcom/sm4450/xiaomi/sky/` |
| Charger | ADSP (pmic-glink, ucsi) | Works | Plug-in detected (USB type, online, current) |
| GPU | Adreno 613 | Not working | not in mainline |
| Modem | MPSS + IPA | Not working | |
| Audio | FourSemi FS15xx amp, Qualcomm codec | Not working | |
| Haptics | not identified yet | Not working | |
| Flash LED | PMIC flash | Not working | |
| Fingerprint | Goodix | Not working | |
| NFC | not identified yet | Unknown | |
| Sensors | ADSP-managed | Not working | |
| Cameras | not identified yet | Not working | |
| Reboot to bootloader | nvmem reboot-mode (PMK8350 SDAM 0x7148) | Works | `sudo reboot bootloader`; needs kernel/0003 patch. Never use warm reset (hangs) |
| SMMU | apps_smmu @ 0x15000000 | Works | needed by Wi-Fi |
