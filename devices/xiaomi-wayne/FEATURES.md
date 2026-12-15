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
| GPU (Adreno 512) | `DRM_MSM=m`, `drivers/gpu/drm/msm/adreno/a5xx_*`, `drivers/clk/qcom/gpucc-sdm660.c`, jasmine DTS has `&adreno_gpu { status = "okay"; }` and `&adreno_gpu_zap { firmware-name = "a512_zap.mbn"; }`, `firmware-qcom-adreno-a530` in `depends=` | nothing obvious — needs a look on hardware | **enablement, already done** |
| Wi-Fi (WCN3990) | `ATH10K_SNOC=m`; `sdm630.dtsi` `wifi@18800000` compatible `qcom,wcn3990-wifi`, `status = "disabled"`; jasmine DTS enables it with four supplies | the **BDF**: `board-2.bin` is device-specific and jasmine's package ships jasmine's. Wayne may need its own (`c2-00369` vs `c2-00811`) | **enablement + one unknown blob** |
| Bluetooth (WCN3990 over UART) | `BT_QCOMSMD=m`, `hci_qca`; jasmine enables `blsp1_uart2` and `blsp2_uart1` | a serdev node for the wayne UART (if it differs) | **enablement** |
| Audio | codecs `wcd9335.c` and `wsa881x.c` exist, `SND_SOC_QCOM=m`, `QCOM_APR=m`, `QCOM_Q6V5_PAS=m` | **no sdm660 machine driver**: `sound/soc/qcom/` holds only `apq8016_sbc.c apq8096.c sc7180.c sc7280.c sc8280xp.c sdm845.c sm8250.c storm.c x1e80100.c`. `&sound` in the jasmine DTS points at a driver that does not exist | **port** |
| Modem | `QCOM_Q6V5_MSS=m`, `QRTR_SMD=m`, node enabled and **proven in the built DTB** (run 49654958218) | `ModemManager` in the image; rmtfs/tqftpserv already arrive via `soc-qcom-sdm660-rproc` | **enablement, DTB done** |
| Mobile data | — | vendor IPA **v2.6L** (`qcom,ipa-hw-ver = <6>`); mainline `drivers/net/ipa/` starts at v3.1 | **not reachable** |
| Charger + battery | `CHARGER_QCOM_SMB2=m`, `BATTERY_PMI8998_FG=m` (defconfig line 478), `QCOM_TSENS=y` | the fuel-gauge node enabled in the board DTS | **enablement** |
| Camera | — | `camss` has no sdm660 support | **not reachable** |
| CPU DVFS | no `clk-cpu-660.c`, no sdm660 entry in `qcom-cpufreq-nvmem.c`, `operating-points-v2` deleted in `sdm660.dtsi` | a driver | **port** (see `CPUFREQ.md`) |

Two of the three "missing" subsystems in `device.json` are in fact already wired
up in the tree and have simply never been looked at on this phone. That is worth
saying plainly: `missing[]` currently means "not yet observed", not "not
supported".

## Next five changes, in order

Each one is one flash. Do not stack them.

1. **Look at the GPU before touching it.** No code change. After the rootfs
   mounts, `bootcheck.sh` greps dmesg for `msm` and `adreno`; if `a5xx` and the
   `zap` firmware loaded, the GPU is up and `missing[]` loses a row. Verify:
   `/sys/class/drm/card0/device/gpu_busy_percentage` exists, and `dmesg | grep -i
   adreno` shows the GPU id.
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
  <6>`, i.e. v2.6L, and mainline's IPA driver begins at v3.1. This is a new
  driver family, not an enablement, and no amount of DTS work reaches it.
- **Camera** — `camss` does not support sdm660 in this tree.
- **CPU DVFS** — no clock driver and no OPP table; the phone runs at fixed
  clocks today. Real project, documented in `CPUFREQ.md`.

## Unverified, stated as such

- The GPU may be fine already; nobody has read `dmesg` for it on this phone.
- Wi-Fi/BT may work with jasmine's BDF, or may need wayne's. Unknown until the
  phone's own WLAN partition is read.
- The fuel-gauge node status in the wayne board DTS has not been checked against
  the vendor tree.
- Everything above is *tree evidence*, not phone evidence. `works[]` in
  `device.json` stays as it is until something is seen on the panel.
