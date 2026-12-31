# What the tree already gives us, and what it does not

An assessment of every subsystem on the **mainline** sdm660 kernel this port
builds (`DevHamid/linux-sdm660`, tag `v7.2.15-sdm660`, defconfig
`arch/arm64/configs/sdm660_defconfig`, 1016 lines, byte-identical to upstream —
checked). The question for each row is *not* "is there a driver?" but "is this an
enablement (a DTS line) or a port (a driver nobody wrote yet)?" Getting that
wrong costs boot cycles, so every row carries its evidence.

Status words: **enablement** = the code exists, a device-tree change may be
enough; **port** = the code does not exist in this tree; **unknown** = the code
exists but nobody has watched it work on a phone.

| subsystem | in this tree | what is actually missing | verdict |
|---|---|---|---|
| Display + touch | `DRM_MSM=m`, panel + `novatek-nvt-ts` bound | nothing | **works** (seen on the phone) |
| GPU (Adreno 512) | `DRM_MSM=m` in the shipped sdm660 config (line 4048), A5xx driver + GPUCC, jasmine DTS enables the GPU and names `a512_zap.mbn`; on-device `/dev/dri/renderD128` and EGL renderer `FD512` | No dedicated success printk for zap load was emitted; firmware is present in `/lib/firmware/a512_zap.{mbn,b00,b01,b02}` and the initramfs list includes it. The one-frame readback below proves successful GPU execution. Post-test boot returned to the 4.19 ImmortalWrt system, so re-check the 7.2.15 lane after boot-path recovery. | **GPU frame proven on 7.2.15; current mainline boot verification open** |
| Wi-Fi (WCN3990) | `ATH10K_SNOC=m`; `sdm630.dtsi` `wifi@18800000` compatible `qcom,wcn3990-wifi`, `status = "disabled"`; jasmine DTS enables it with four supplies | the **BDF**: `board-2.bin` is device-specific and jasmine's package ships jasmine's. Wayne may need its own (`c2-00369` vs `c2-00811`) | **enablement + one unknown blob** |
| Bluetooth (WCN3990 over UART) | `BT_QCOMSMD=m`, `hci_qca`; jasmine enables `blsp1_uart2` and `blsp2_uart1` | a serdev node for the wayne UART (if it differs) | **enablement** |
| Audio | machine driver: sdm660-mainline `sm8250.c` carries `qcom,sdm660-sndcard`; pmOS base config builds it `CONFIG_SND_SOC_SM8250=m` plus `TAS2557=m`, MSM8916 WCD analog/digital, QDSP6; `WCD9335`/`WSA881X` off | built (`=m`), routes derived from driver sources + upstream UCM profiles; capture/earpiece/headphones/jack **never observed live** — the phone boots ImmortalWrt 25.12.1 and no mainline partition is installed | **partial** |
| Modem | `QCOM_Q6V5_MSS=m`, `QRTR_SMD=m`, node enabled and **proven in the built DTB** (run 49654958218) | `ModemManager` in the image; rmtfs/tqftpserv already arrive via `soc-qcom-sdm660-rproc` | **enablement, DTB done** |
| Mobile data | — | vendor IPA **v2.6L** (`qcom,ipa-hw-ver = <6>`); mainline `drivers/net/ipa/` starts at v3.1 and has no sdm660 data. A 28-patch out-of-tree port exists and reaches an IP address, blocked on uplink BAM | **no mainline driver** (a port exists, see `research/EVIDENCE.md` E1) |
| Charger + battery | `CHARGER_QCOM_SMB2=m`, `BATTERY_PMI8998_FG=m` (defconfig line 478), `QCOM_TSENS=y` | the fuel-gauge node enabled in the board DTS | **enablement** |
| Vibration (haptics) | `INPUT_QCOM_SPMI_HAPTICS=m`; `pm660.dtsi:241` `vibrator@c000` (`qcom,pmi8998-haptics`, `qcom,spmi-haptics`), enabled by `sdm660-xiaomi-jasmine.dts:264` and inherited by wayne | nothing — driver, module and DT were all already in place | **works** (FF_RUMBLE played on `/dev/input/event4`: 52 `play_irq` interrupts over 1 s, motor disabled at exactly 1.0007 s; the owner has not felt it yet) |
| LED flash (rear + front) | `LEDS_QCOM_FLASH=m` (module ships); `pm660l.dtsi:73` `led-controller@d300` (`qcom,pm660l-flash-led`), matched by `leds-qcom-flash.c:972` | the node was `disabled` and had no LED children — rear is channels 1+2 ganged, front is channel 3 | **enablement** — patch 0011, not built or booted yet; camera torch additionally needs `V4L2_FLASH_LED_CLASS` |
| Camera | `VIDEO_QCOM_CAMSS=m`; `camss.c:5600` `sdm660_resources` (CAMSS_660, CSIPHY 3ph, CSID 5.0, ISPIF, VFE 4.8), `:5752` `qcom,sdm660-camss`; `sdm630.dtsi:1972` `camss@ca00020` and `:2027` `cci@ca0c000` both present and `status = "disabled"` | `CONFIG_I2C_QCOM_CCI` (not set), one sensor driver per sensor, and the DT wiring: regulators, clocks, reset/power GPIOs, CSIPHY/CSID port links | **enablement + sensors** |
| CPU DVFS | no `clk-cpu-660.c`, no sdm660 entry in `qcom-cpufreq-nvmem.c`, `operating-points-v2` deleted in `sdm660.dtsi` | a driver (OSM + CPRh); an open PR exists for SDM636, see `CPUFREQ.md` | **port** (see `CPUFREQ.md`) |
| Thermal | `sdm630.dtsi:2588` nine zones; only `gpu-thermal` has `cooling-maps` (`:2742`, `&adreno_gpu`) | CPU zones trip at 70 °C `passive` with **no** cooling map, and `#cooling-cells` on cpu0-7 is inert while there is no cpufreq | **works only for the GPU** |

Two of the three "missing" subsystems in `device.json` were already wired up in the tree; GPU is now also phone-proven rather than merely wired. The GPU remains marked present only for the tested 7.2.15 boot; its post-reboot lane is being restored and rechecked.

## Next changes, in order

Each remaining item is one flash. Do not stack them.

1. **GPU frame test — complete on kernel #3; retest after mainline boot recovery.**
   `/dev/dri/renderD128` was present, `eglinfo -B` identified `FD512`, and
   `egl-frame-proof.py` cleared a pbuffer, waited with `glFinish`, then read the
   expected pixel back from GLES. See the 2026-12-20 evidence in `PROGRESS.md`.
   No `a512_zap` success printk exists in this boot's kernel log; the file and
   initramfs list were present, and the real GPU frame succeeded.
2. **Wi-Fi, starting with the BDF question.** The driver and node are there, so
   the first failure mode is `board-2.bin` for the wrong board. Read the phone's
   own WLAN partition (`p… wlan`/`persist`) for `bdwlan.b*` / `board-2.bin` and
   compare its board id against what `firmware-xiaomi-jasmine_sprout` installs.
   Verify: `dmesg | grep ath10k` must reach `firmware ... board-2.bin` and
   `wlan0` must appear; `iw dev` then lists it.
3. **Battery.** Enable the fuel gauge in the board DTS and confirm the node
   binds. Verify: `/sys/class/power_supply/*` lists a battery with a sane
   `capacity`, and `upower -d` agrees.
4. **Bluetooth.** Only after Wi-Fi, because both hang off the same WCN3990
   firmware and a broken BDF confuses the diagnosis. Verify: `hci0` in
   `hciconfig -a` and `bluetoothctl show`.
5. **Modem userspace.** Add `ModemManager` to the device package (the only
   missing link: firmware, rmtfs, tqftpserv, msm-modem and qcom-diag are already
   dependencies of `soc-qcom-sdm660-rproc`). Verify: `mmcli -L` lists a modem
   over QRTR, then `mmcli -m 0` shows the SIM.

Audio is deliberately not on this list: it is the one row that needs a new
machine driver, and it only becomes useful once the board is stable enough to
run a desktop.

## What would make a subsystem a dead end

- **Mobile data** — the IPA generation. The vendor DTS says `qcom,ipa-hw-ver =
  <6>`, i.e. v2.6L, and mainline's IPA driver begins at v3.1 with no sdm660 data
  table. No amount of DTS work reaches it; it needs a second driver family (an
  out-of-tree port of exactly that exists, blocked on uplink — `research/EVIDENCE.md` E1).
- **CPU DVFS** — no clock driver and no OPP table; the phone runs at fixed
  clocks today. Real project, documented in `CPUFREQ.md`.

Camera is **not** on this list any more — see the corrections below.

## Corrections

- **2026-12-16 — camera was called "not reachable". It is enablement.**
  `camss.c:5600` has `sdm660_resources` (`CAMSS_660`: CSIPHY 3ph, CSID 5.0, ISPIF,
  VFE 4.8) and `:5752` registers `qcom,sdm660-camss`; `sdm630.dtsi:1972` already
  describes `camss@ca00020` with its 14 register regions, 10 interrupts and ~40
  clocks, and `:2027` describes `cci@ca0c000`. Both are `status = "disabled"`, and
  `CONFIG_I2C_QCOM_CCI` is not set. The driver has been upstream since 2020; what
  was missing was our own DT and a sensor driver. The old row was wrong in the way
  that costs the most — it stopped us looking.
- **2026-12-16 — "no thermal-zones node" was wrong too.** `sdm630.dtsi:2588` has
  nine zones. The narrow, true statement is that the CPU zones trip at 70 °C
  `passive` with no `cooling-maps`, so nothing acts on them; only `gpu-thermal`
  binds `&adreno_gpu`.
- **2026-12-16 — the defconfig is not what we build.** `prepare-aports.sh` copies
  `config-postmarketos-qcom-sdm660.aarch64` and appends `config-additions`. Any
  diagnosis that starts from `sdm660_defconfig` is looking at the wrong file.

## Unverified, stated as such

- The GPU frame is proven on the running 7.2.15 kernel #3, but the dmesg ring
  did not emit an `a512_zap` success line. Firmware files and the initramfs list
  were present; the boot path after `mkinitfs` must be restored before confirming
  the regenerated initramfs on another 7.2.15 boot.
- Wi-Fi/BT may work with jasmine's BDF, or may need wayne's. Unknown until the
  phone's own WLAN partition is read.
- The fuel-gauge node status in the wayne board DTS has not been checked against
  the vendor tree.
- Everything above is *tree evidence* unless the row names a phone observation.
  `device.json` now removes only the GPU row; other missing rows remain unchanged.
- A desktop image exists in the `ports` release (run 49690148922, 360 MB
  compressed) and the console image has phone evidence behind it. A successful
  build moves no row in this file.

- **2026-12-21 - live observations on the running phone (serial 884402d,
  `7.2.15-sdm660`) move three rows.** Wi-Fi: the wcn3990 firmware loads,
  wlan0 associates and gets DHCP at boot - so the BDF question is answered
  "works with what is installed"; two defects remain (random MAC because the
  QMI board MAC is not fetched, and the QMI init is one-shot per boot: after
  `nmcli disconnect` re-enable fails with `-110`). Modem: the mss remoteproc
  loads MBA+mpss and the modem reports up at t=27 s, then the firmware
  asserts at t=185 s (`ps_logging_helper.c:1043`) - so `mmcli -L` finds no
  modem even though ModemManager runs. Thermal: live zones show
  `pwr-cluster-thermal` has NO cooling device (70 C trip inert), cpu0-thermal
  binds `cpufreq-cpu1`, gpu-thermal binds the GPU devfreq; cooling devices
  `cpufreq-cpu0` (max 20), `cpufreq-cpu1` (27), GPU (5) exist - a stepped
  cooling-map DTS patch is staged under
  /opt/data/cheip-os-work/t_9feb96a2/. Camera: camss registers the full
  media graph on hardware but no sensor entity exists and the CCI adapters
  have zero I2C clients (IMX486/IMX376 have no mainline driver). Deep sleep:
  only `s2idle` is offered and the first suspend write was vetoed (EBUSY).
