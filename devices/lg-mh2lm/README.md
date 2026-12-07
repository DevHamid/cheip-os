# LG G8X ThinQ (`lg-mh2lm`)

Snapdragon 855 (SM8150), Adreno 640, 6 GB RAM, A/B partitions, 64-bit
(`aarch64`). Tested on the LM-G850UM.

Status: **port**. Cheip OS boots from its rootfs on the phone (`fastboot
boot`, nothing flashed to `boot`). Display, touch, Wi-Fi, Bluetooth, the
speakers, the handset mic, charging and the GPU work; SSH over USB,
stable UFS storage.

## Files

| Path | Goes to |
|---|---|
| `kernel/*.patch` | `device/testing/linux-postmarketos-qcom-sm8150/` in pmaports, after the package's own patches (numbered from `0004` there), listed in `source=` |
| `kernel/config-additions` | options set in that package's config |
| `device-lg-mh2lm/` | `device/testing/device-lg-mh2lm/` in pmaports |

The kernel is `linux-postmarketos-qcom-sm8150` (mainline fork shared with
the OnePlus 7 series and others), with the device tree from the patch.

## Build

`PMOS_PASSWORD=... sh build.sh` does this and leaves `boot.img` and
`lg-mh2lm.img` in `$CHEIP_OUT` (default `out/lg-mh2lm/` at the repo root):

```sh
cp -r device-lg-mh2lm "$(pmbootstrap config aports)/device/testing/"
cp kernel/0001-*.patch "$(pmbootstrap config aports)/device/testing/linux-postmarketos-qcom-sm8150/0004-arm64-dts-qcom-add-LG-G8X-mh2lm.patch"
# add the patch to source= in that APKBUILD, then:
pmbootstrap checksum linux-postmarketos-qcom-sm8150 device-lg-mh2lm
pmbootstrap init                      # device lg-mh2lm
pmbootstrap install
pmbootstrap export
```

## Install

Slot a is used, slot b (LineageOS here) is never written. Back up `dtbo_a`
and `OP_a` first if you want slot a back later.

1. Phone off, hold Vol Down and plug in USB: fastboot.
2. Empty dtbo on slot a, so LG's bootloader does not lay its overlays over
   the mainline device tree, and make slot a active:

   ```sh
   head -c 4096 /dev/zero > emptydtbo.img
   fastboot flash dtbo_a emptydtbo.img
   fastboot set_active a
   ```

3. Rootfs to `OP_a` (LG's operator partition, unused by LineageOS). Without
   `-S` fastboot reports success but writes nothing:

   ```sh
   fastboot -S 256M flash OP_a lg-mh2lm.img
   ```

4. Boot it from RAM (`boot_a` is not written). LG's bootloader needs
   `reboot bootloader` before every `fastboot boot`:

   ```sh
   fastboot reboot bootloader
   fastboot boot boot.img
   ssh user@172.16.42.1
   ```

Back to LineageOS: `fastboot set_active b`.

## What we learned

- **UFS.** The chip is a WDC SDINDDH4 (UFS 2.1). The device tree runs its
  VCC (`l10a`) at 2.95 V and limits the host to HS-G3. With the mainline
  defaults (2.504 V, PHY set up for G4 first) the link logs PA/DL errors.
  Runtime PM, clock gating, clock scaling and auto-hibern8 all work at their
  defaults. Do not set `rpm_lvl` to 0: the host then gates its clocks with
  the link still in HS, and I/O hangs on the first resume.
- **A UFS hang wedges the chip.** After a boot where UFS hung, the next boot
  may fail link startup. A cold start clears it: unplug, hold Power 10 s,
  wait 30 s, then hold Vol Down while plugging in.
- **Getting out of a hung boot without keys.** When I/O hangs, `reboot`
  blocks in device shutdown, but by then the bootloader reason is already
  written. `echo b > /proc/sysrq-trigger` afterwards lands in fastboot.
- **Watchdog.** LG's bootloader leaves the SoC watchdog running, so
  `qcom-wdt` is in `modules-initfs` (otherwise it bites about 35 s in).
- **GPIOs.** TrustZone owns some TLMM GPIOs and touching one is a NOC
  error, so the device tree reserves every pin except those LG's own kernel
  uses: the Bluetooth UART (43–46), the amplifiers' interrupts and reset
  (26, 36, 125) and SEC MI2S (126–129). Other SM8150 boards reserve
  126–129; here they carry the speaker audio.
- **Display.** The panel is a command-mode DSI panel: it keeps the last
  frame (LG logo with a white dotted line) until a real display driver runs.
  Vol Down + Power forces a reset.
- **Panel.** The Tianma R66456 ignores its init sequence if it comes less
  than about 120 ms after reset, and the screen stays black. Never read
  DCS registers while the panel is being prepared: it crashed the phone.
- **Touch.** Synaptics TouchComm on I2C. The input node only appears with
  `CONFIG_INPUT_EVDEV=y`.
- **Wi-Fi needs LG's board data.** ath10k sends the WCN3990 a board file
  (BDF) from `board-2.bin`. The one in linux-firmware has no entry for this
  chip (`qmi-chip-id=30224`) and falls back to a generic one. With that
  BDF, the firmware in the modem cannot start the radio
  (`WCSS_WLAN1_GDSCR.PWR_ON`, then `SRPLL lock failed`), the modem crashes
  in a loop and the phone ends in a watchdog reset. LG's own driver sends
  no BDF; the firmware loads `bdwlan.bin` from the modem partition. So the
  firmware script builds a `board-2.bin` from that file at boot, in RAM.
- **Bluetooth.** WCN3990 on UART 13. From its ROM version btqca would ask
  for `crbtfw01.tlv`/`crnv01.bin`; LG ships `crbtfw21.tlv`/`crnv21.bin`
  on the vendor partition, so the device tree names those
  (`firmware-name`) and the firmware script links them.
- **Speakers.** Two Cirrus CS35L41 amplifiers on I2C 4 (0x40 bottom
  speaker, 0x41 earpiece, which LG also uses as the second speaker), fed
  over SEC MI2S. The amplifiers play without their DSP (`PCM Source` ASP),
  at the level LG's audio HAL uses for its paths that bypass it; LG's
  speaker protection firmware is not loaded yet.
- **Mics.** The WCD9340 codec on SLIMbus. Its digital core runs from MCLK,
  and the stock routing only turns MCLK on for playback: recording then
  gives exact zeros. The device tree routes MCLK to the capture interfaces
  too. Handset mic: AMIC1 on ADC1, the second front end (MultiMedia2),
  because one front end cannot play and record at once.
- **Sound setup.** `lg-mh2lm-firmware` routes the speakers and the mic once
  the card is up. `lg-mh2lm-alsa.conf` makes them the default device, with
  a software `Master` volume for the shell. Through `dmix` the DSP never
  took a sample, so one stream plays at a time.
- **One stopped stream broke sound until reboot.** Mainline `q6asm-dai`
  only closed the previous DSP stream on prepare when it was running.
  After a stop (an underrun, or GStreamer's alsasink, which the shell plays
  its sounds with, dropping and preparing again) the DSP refused the second
  open (EALREADY), the client was freed with its session still open, and
  every later playback failed with "Memory_map_regions failed". Patch 0006
  closes it whenever it was opened, and starts it again from the top of
  the buffer: with the old queue position kept, nothing was sent to the
  DSP after the new prepare and the stream stalled. Do not stop the ADSP
  to recover: the stop hung and the phone stopped answering.
- **Charging.** The PM8150B charger (SMB5) and fuel gauge run with the
  battery node of the device tree (BL-T42, 4000 mAh, 2 A, 4.4 V where LG
  allows 4.43 V and 3.3 A with a second charger chip mainline has no
  driver for). The mainline charger driver programmed SMB5 with the
  PMI8998 steps: float voltage 4.82 V for a 4.4 V battery, 3.9 A for
  1.95 A, input limits doubled. Patch 0007 uses the PM8150B steps (50 mA,
  10 mV from 3.6 V). The PC's port is detected as SDP (500 mA), a wall
  charger as DCP. The charger's own JEITA compensation stays on: above
  about 35 °C it charges slower. LG turns it off and limits charging in
  software instead.
- **GPU.** The Adreno 640 runs with freedreno (OpenGL 4.6, OpenGL ES
  3.2): `a630_sqe.fw` and `a640_gmu.bin` from
  linux-firmware, the zap shader from the phone's vendor partition
  (`lg-mh2lm-firmware` links it).
- **Don't use `adb root` on LineageOS** on this phone: it drops the USB
  connection.

## Bring-up, in order

1. Collect data from LineageOS. Done (kept outside the repo).
2. Plain postmarketOS, booted not flashed. Done: SSH over USB works.
3. Rootfs on the phone. Done: `OP_a`, boots and stays up.
4. **Hardware**, in the order of [PORTING.md](../../docs/PORTING.md). Done:
   display and touch, USB, Wi-Fi, Bluetooth, speakers and handset mic,
   charging and battery, GPU. Next: camera, sensors, headset jack, modem,
   suspend.
5. **Cheip OS on top** (`pmbootstrap config ui cheip`). Done: the phone
   starts into the Cheip OS lock screen.

## Data to collect (LineageOS)

```sh
adb shell getprop > getprop.txt
adb shell getprop ro.product.model          # exact variant, e.g. LM-G850UM
adb shell ls -l /dev/block/by-name > partitions.txt
adb pull /sys/firmware/fdt stock.dtb        # live device tree (needs root)
```

LG's GPL kernel source has the downstream device tree (regulators, memory
map, board ids). Keep dumps outside the repository (`../lg-mh2lm-dump/`):
vendor blobs are not redistributable.
