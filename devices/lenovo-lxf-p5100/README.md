# Lenovo Yoga Tab 3 10 LTE (`lenovo-lxf-p5100`)

MSM8909 (Snapdragon 210) tablet, 1 GB RAM, Adreno 304, 1280×800 landscape.

## What's here

- `device.json` — status/metadata (per `docs/PORTING.md`).
- `kernel/*.patch` — nine working patches on the pmaports
  `linux-postmarketos-qcom-msm8916` aport, carried over from the upstream
  Nura port at <https://github.com/android-a5y7lte/yt3-850f-nura>:
  - `0001` GCC audio clocks (LPASS adapted from msm8916)
  - `0002` DTSI: audio + battery wiring for lxf-p5100
  - `0003` Camera-module power control
  - `0004` AW8736 speaker amp wiring
  - `0005` BMC150 IIO no-IRQ guard (rotation)
  - `0006` ELAN EPL2102 ambient-light driver
  - `0007` Adreno 304 catalog entry (render-only; Nura proved this works)
  - `0008` Headless msm_drm IOMMU: no VRAM carveout
  - `0009` CPU OPP + a7pll_opp_table: adds 1363.2 MHz (experimental OC)
- `kernel/config-additions` — CONFIG_SND_SOC_* for LPASS/WCD, battery
  (bq27500), charger (SMB347 via SMB358), BMC150, EPL2102, DRM_MSM.
- `ucm/*.conf` — ALSA UCM for the WCD codec + AW8736 speaker amp pair.

## What still needs to be done to boot Cheip OS

- [ ] Fork lk2nd (msm8916-mainline/lk2nd) and verify or re-base
      `lk/cheip-sd.patch` against the msm8909 build target. Build with:
      `make LK2ND_COMPATIBLE="lenovo,lxf-p5100" LK2ND_DTB_HINT="qcom-msm8909-lenovo-lxf-p5100"`
      (The tablet already boots lk2nd for the n72-ui release, so the
      bootloader side is known-working; only the SD boot-source patch
      needs validation.)
- [ ] Extend `.github/workflows/release.yml` to also build:
      - the armv7 image with `pmbootstrap install --device=qcom-msm8909`
        + `--ui=cheip`
      - lk2nd-msm8909 with the SD patch above
- [ ] Add YT3 USB IDs to `site/devices.json` so the installer recognises
      the tablet. VID:PID TBD — pulled from `lsusb` on first attach.
- [ ] First-boot smoke test on microSD (never eMMC until it works on SD).
- [ ] Once the shell starts, confirm `/dev/dri/renderD128` is used (the
      Adreno 304 driver was only verified headless under Nura's Phosh
      stack; Slint's direct-render path is new territory here).

## What is already working on this device under mainline

Verified under Nura edge (postmarketOS + Phosh, same mainline kernel this
port uses):

- 1280×800 display via DSI (BOE NT35523)
- HiDeep touchscreen
- QCA9377 Wi-Fi + Bluetooth (ath10k_sdio)
- SMB358 charger + BQ27500 fuel gauge
- Adreno 304 GPU (freedreno, confirmed `glxinfo` returns `FD305`)
- BMC150 accelerometer (rotation)
- EPL2102 ambient light sensor
- USB gadget networking
- Speaker audio through AW8736 → WCD

Not working / not tested under either Nura or this port:

- Modem (device has no modem — Wi-Fi-only SKU)
- Camera (power control present, sensor stack not probed)
- Deep sleep (never validated)
- Hardware video decode (Venus block exists in the SoC; not wired in
  mainline yet — see upstream msm8939 Venus work as reference)
