# The modem on the Mi 6X — what mainline has, what it needs, what it costs

Status: **enabled in the device tree, userspace already installed, waiting on a
boot to observe the probe.** This file is the map, taken from the vendor tree
this phone actually shipped with (`DevHamid/LKGeek_sdm660`, branch
`cip136-boreonly`, `arch/arm64/boot/dts/vendor/qcom/sdm660.dtsi`) plus the
mainline tree, and corrected on 2026-12-15 after reading what the Mi A2 DTS and
the postmarketOS sdm660 packages actually do.

## Correction to an earlier claim

I said sdm660's IPA is v3.5.1 and therefore one data table away from working.
**Wrong.** The vendor DTS says:

```
ipa_hw: qcom,ipa@14780000 {
    qcom,ipa-hw-ver = <6>; /* IPA core version = IPAv2.6L */
```

sdm660 is **IPA v2.6L**. Mainline's IPA driver supports v3.1 and newer only
(`drivers/net/ipa/`). So the mobile data path is a new driver family, not a
table entry — see the verdict at the end.

## What mainline already has (checked in the 7.2.15 tree)

| piece | state |
|---|---|
| modem remoteproc | **present**: `qcom_q6v5_mss.c` has a `qcom,sdm660-mss-pil` compatible and a full `sdm660_mss` data block (mba.mbn, clocks, power domains, `need_mem_protection`) |
| glink + QRTR | present (`qcom_glink`, `qrtr`); edges exist for **CDSP and modem** |
| smp2p | present, both pairs (`smp2p-cdsp` and `smp2p-mpss` with smem `<435>, <428>`) |
| rmtfs, ModemManager, libqmi | packaged in pmaports / Alpine |
| modem node in DTS | **present and ENABLED on the Mi A2** — `sdm630.dtsi` (included by `sdm660.dtsi`) describes the MSS with `qcom,sdm660-mss-pil`, the vendor's halt offsets, carveouts and glink edge; `sdm660-xiaomi-jasmine.dts` turns it on with `firmware-name = "mba.mbn", "modem.mdt"`. wayne inherits that file |
| firmware delivery | **packaged**: `msm-firmware-loader` (a wayne dependency) mounts `apnhlos`, `bluetooth`, `modem`, `persist` read-only, symlinks `image/*` into a firmware path, creates `.mdt → .mbn` links and points `/sys/module/firmware_class/parameters/path` at it |
| modem userspace | **packaged**: wayne depends on `soc-qcom-sdm660-rproc`, whose dependencies are `rmtfs`, `rmtfs-openrc`, `tqftpserv`, `tqftpserv-openrc`, `msm-modem`, `qcom-diag`, `qcom-diag-openrc`, `bootmac` |
| rmtfs memory | **present**: `sdm630.dtsi` has `rmtfs_mem: memory@85e00000` (`compatible = "qcom,rmtfs-mem"`, `qcom,client-id = <1>`, `qcom,vmid = <QCOM_SCM_VMID_MSS_MSA>`) and the sdm660 config sets `CONFIG_QCOM_RMTFS_MEM=m` |
| IPA for data | **absent** for v2.x |

## The vendor map (values worth copying)

### Memory carveouts (no-map)

| region | address | size |
|---|---|---|
| modem firmware (`modem_fw_mem`) | `0x8ac00000` | `0x7e00000` (126 MiB) |
| mba (`pil_mba_mem`) | `0x94800000` | `0x200000` (2 MiB) |
| adsp | `0x92a00000` | `0x1e00000` |
| cdsp | `0x94a00000` | `0x600000` |

### MSS registers (`qcom,mss@4080000`)

| name | address | size |
|---|---|---|
| qdsp6_base | `0x04080000` | `0x100` |
| halt_q6 | `0x01f63000` | `0x8` |
| halt_modem | `0x01f65000` | `0x8` |
| halt_nc | `0x01f64000` | `0x8` |
| rmb_base | `0x04180000` | `0x40` |
| restart_reg | `0x00179000` | `0x4` |
| cxip_lm_vote_clear | `0x01fe5048` | `0x4` |

Mainline maps only two by name — `qdsp6` and `rmb` — and reaches the halt
registers through `qcom,halt-regs = <&syscon halt_q6 halt_modem halt_nc>`, so
those three go in as **offsets into a syscon**, not as their own `reg` entries.

### Clocks (vendor name → mainline name)

| vendor | mainline `clock-names` |
|---|---|
| `xo` (rpm XO) | `xo` (proxy) |
| `GCC_MSS_CFG_AHB_CLK` | `iface` |
| `GCC_BIMC_MSS_Q6_AXI_CLK` | `bus` |
| `GCC_BOOT_ROM_AHB_CLK` | `mem` (proxy) |
| `GPLL0_OUT_MSSCC` | `gpll0_mss` |
| `GCC_MSS_SNOC_AXI_CLK` | `snoc_axi` |
| `GCC_MSS_MNOC_BIMC_AXI_CLK` | `mnoc_axi` |
| `RPM_SMD_QDSS_CLK` | `qdss` (proxy) |

The driver's `sdm660_mss` data expects exactly `xo, qdss, mem` as proxy clocks
and `iface, bus, gpll0_mss, mnoc_axi, snoc_axi` as active clocks. The vendor
node has all eight. Voltage comes from `pm660l_s3` (cx) and `pm660l_s5` (mx),
i.e. `power-domains` on mainline.

### IPC

| what | value |
|---|---|
| ssctl instance id | `0x12` |
| watchdog interrupt | `GIC_SPI 448` |
| glink interrupt | `GIC_SPI 452`, mailbox `apcs_glb 15`, label `mpss` |
| smp2p interrupt | `GIC_SPI 451`, mailbox `apcs_glb 14`, smem `<435>, <428>` |
| glink channels | `IPCRTR` (this is QRTR — the QMI transport), `DS`, `glink_ssr` |
| firmware name | `modem` (`modem.mbn` + `mba.mbn`) |
| memory protect id | `0xF` |

## What the tree already has (and why my first attempt was wrong)

I first wrote a whole modem node into the board file. The device tree compiler
rejected it with `duplicate_label`: `sdm630.dtsi`, which `sdm660.dtsi`
includes, **already describes the MSS**, and its numbers match the vendor tree
exactly:

| item | upstream `sdm630.dtsi` | vendor `sdm660.dtsi` |
|---|---|---|
| compatible | `qcom,sdm660-mss-pil` | `qcom,pil-q6v55-mss` |
| qdsp6 / rmb | `0x04080000`, `0x04180000` | same |
| halt offsets | `<&tcsr_regs_1 0x3000 0x5000 0x4000>` | `0x1f63000`, `0x1f65000`, `0x1f64000` (same, as offsets) |
| mpss carveout | `mpss@8ac00000`, `0x7e00000` | same |
| mba carveout | `mba@94800000`, `0x200000` | same |
| glink edge | IRQ 452, `apcs_glb 15`, remote-pid 1, label `modem` | same |
| smp2p | smem `<435>, <428>`, IRQ 451, `apcs_glb 14` | same |
| clocks | iface, bus, mem, gpll0_mss, snoc_axi, mnoc_axi, qdss, xo | same eight |

So the platform description is not the gap, and neither is most of the
software. Corrected list of what is actually left, after reading the Mi A2 DTS
and the postmarketOS sdm660 packages on 2026-12-15:

1. ~~`status = "okay"` for this board~~ — **already done by the Mi A2 DTS**,
   which wayne includes. My first attempt wrote its own node with invented
   paths (`qcom/sdm660/wayne/mba.mbn`, `modem.mbn`); the correct values were
   already in the included file. Fixed on branch `wayne-modem`.
2. ~~Firmware placement~~ — `msm-firmware-loader` does it at boot from the
   phone's own `modem` and `apnhlos` partitions. Nothing to package.
3. ~~`rmtfs`~~ — pulled in by `soc-qcom-sdm660-rproc`, which wayne depends on.
4. **`ModemManager`** — the one piece that is not in the dependency chain. It
   is what turns a QRTR endpoint into a SIM, SMS and calls. This is the change
   to make once the modem is seen probing.
5. For calls: audio (voice runs through ADSP), which the port does not have.
   For data: IPA v2.6, which mainline does not have at all.

That is a much shorter road than "write a modem driver", and the honest risk is
unknown-unknowns in the firmware handshake, not missing code.

### The upstream node, verbatim (`sdm630.dtsi`)

```dts
remoteproc_mss: remoteproc@4080000 {
	compatible = "qcom,sdm660-mss-pil";
	reg = <0x04080000 0x100>, <0x04180000 0x40>;
	reg-names = "qdsp6", "rmb";
	qcom,halt-regs = <&tcsr_regs 0x3000 0x5000 0x4000>;

	interrupts-extended = <&intc GIC_SPI 448 IRQ_TYPE_EDGE_RISING>,	/* wdog */
			      <&modem_smp2p_in 0 IRQ_TYPE_EDGE_RISING>,	/* fatal */
			      <&modem_smp2p_in 1 IRQ_TYPE_EDGE_RISING>,	/* ready */
			      <&modem_smp2p_in 2 IRQ_TYPE_EDGE_RISING>,	/* handover */
			      <&modem_smp2p_in 3 IRQ_TYPE_EDGE_RISING>;	/* stop-ack */
	interrupt-names = "wdog", "fatal", "ready", "handover", "stop-ack";

	clocks = ...;		/* the eight above */
	clock-names = "xo", "iface", "bus", "mem", "gpll0_mss",
		      "snoc_axi", "mnoc_axi", "qdss";
	power-domains = <&rpmpd SDM660_VDDCX>, <&rpmpd SDM660_VDDMX>;
	memory-region = <&mpss_mem>;
	qcom,smem-states = <&modem_smp2p_out 0>;
	qcom,smem-state-names = "stop";
	qcom,ssctl-instance-id = <0x12>;
	qcom,sysmon-id = <0>;
	qcom,mem-protect-id = <0xf>;
	qcom,firmware-name = "modem";

	glink-edge {
		interrupts = <GIC_SPI 452 IRQ_TYPE_EDGE_RISING>;
		label = "modem";
		mboxes = <&apcs_glb 15>;
		qcom,remote-pid = <1>;
	};
};
```

Everything is a value from the table above; nothing here is guessed except the
exact `qcom,halt-regs` offsets, which need the TCSR syscon base confirmed in
the mainline tree first.

## Userspace (verified 2026-12-15, not assumed)

- `soc-qcom-sdm660-rproc` is a **subpackage of `soc-qcom-sdm660`** and describes
  itself as "Modem and Wifi services and configuration". Its dependencies:
  `bootmac`, `msm-modem`, `qcom-diag`, `qcom-diag-openrc`, `rmtfs`,
  `rmtfs-openrc`, `tqftpserv`, `tqftpserv-openrc`. wayne depends on it, so all
  of that is already installed.
- `rmtfs` serves the modem its storage partitions (`modemst1`, `modemst2`,
  `fsg`, `fsc`); `tqftpserv` serves firmware over TFTP as the modem requests
  it. Without the first the modem boots with empty radio config.
- Firmware comes from the phone's own partitions: `msm-firmware-loader` mounts
  `apnhlos`, `bluetooth`, `modem`, `persist` read-only under
  `/lib/firmware/msm-firmware-loader/mnt/`, symlinks `image/*` blobs into a
  target directory, and rewrites `/sys/module/firmware_class/parameters/path`.
  It also links every `*.mdt` to a matching `*.mbn`, which is why the DTS can
  say `modem.mdt` while some kernels ask for `modem.mbn`.
- `ModemManager` + `libqmi` talk QMI over the `IPCRTR` glink channel, i.e.
  QRTR. If `qrtr-lookup` does not list the modem, nothing else can work. This
  is the **only** userspace piece not already in the dependency chain.

## Cross-check against the wayne-openwrt work (OpenWrt, vendor 4.19)

`DevHamid/wayne-openwrt` is the same phone running OpenWrt on the 4.19 vendor
kernel, where the modem has actually been brought up. Its `modem/README.md` and
the 2026-12-15 evidence note settle several questions — and one of them predicts
our failure mode before we hit it.

| what the OpenWrt work establishes | transfers to mainline 7.2.15? |
|---|---|
| transport is **QMI over QRTR** (glink `IPCRTR`), not MBIM: `uqmi` / `/dev/cdc-wdm` cannot work, you need libqmi over QRTR plus `qrtr-ns` | **yes** — same glink edge; `QRTR_SMD=m` is in our config |
| firmware is requested as `mba.mbn`, then `modem.mdt`, then `modem.bNN` segments | **yes, and it confirms the DTS** — jasmine's `firmware-name = "mba.mbn", "modem.mdt"` is exactly this convention |
| **without rmtfs the modem dies right after the MBA hand-off** — it asks for its RFSA/EFS files and gets nothing | **yes, and we are covered**: `rmtfs_mem: memory@85e00000` exists and `CONFIG_QCOM_RMTFS_MEM=m` |
| `rmtfs -s` fails on their kernel ("Failed to get rprocfd") because 4.19 boots the modem through PIL, not remoteproc; they run `-r -o /var/lib/rmtfs` and hand-build a `/dev/qcom_rmtfs_uio1` symlink | **no** — mainline's modem *is* a remoteproc, so `-s` is the right flag and `qcom_rmtfs_mem` creates `/dev/qcom_rmtfs_uio1` itself. Their `sdm660-rmtfs-fix.patch` (moving a zero-base sharedmem node) is not needed |
| mobile data is `rmnet` over **vendor IPA v2** (`drivers/platform/msm/ipa/ipa_v2/`) | **no** — that driver does not exist in mainline, and IPA v2.6L has no mainline driver. Data stays out |
| their instability: modem-SSR panic from a QMI client handle use-after-free in `ipa_qmi_service.c` during `SUBSYS_BEFORE_POWERUP` | **no** — the fault lives inside the vendor IPA v2 driver, so mainline cannot hit it. Our SSR path is `qcom_q6v5_mss` + `qcom_sysmon` |
| they carry `modem/registry` and `modem/radio-bin` blobs | **not needed** — our firmware comes from the phone's own partitions via `msm-firmware-loader` |

Net: the three hard-won findings (QRTR transport, the firmware naming, rmtfs
being mandatory) apply to us verbatim, and the two that do not (the IPA data
path and its SSR panic) are precisely the parts mainline does not contain.

## Order of work

1. Node above + smp2p pair + glink edge → build, flash, read dmesg.
   Success looks like: `remoteproc remoteproc1: remote processor modem is now up`
   and a `qrtr` node for the modem.
2. `rmtfs` + `ModemManager` → SIM detected, SMS works.
3. Calls need **audio** (voice runs through ADSP), which this port does not
   have yet either.
4. Mobile data needs **IPA v2.6**, which mainline does not have at all.

## Verdict

SMS and — once audio exists — calls are a realistic target, and the reason is
better than I first wrote: the node, the carveouts, the clocks and the QRTR
edge are **already upstream**, they simply have never been switched on for any
sdm660 phone. The work is turning it on, feeding it firmware, and serving its
storage from `rmtfs`.

**Mobile data is still a different class of work**: sdm660 is IPA v2.6L and
mainline has no v2.x IPA driver. I would not promise data.

This comes after display, touch and Wi-Fi: a phone that cannot show a screen
cannot tell us whether its modem came up.
