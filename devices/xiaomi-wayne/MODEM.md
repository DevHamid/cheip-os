# The modem on the Mi 6X — what mainline has, what it needs, what it costs

Status: **not started.** This file is the map, taken from the vendor tree this
phone actually shipped with (`DevHamid/LKGeek_sdm660`, branch `cip136-boreonly`,
`arch/arm64/boot/dts/vendor/qcom/sdm660.dtsi`), not from a wiki.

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
| glink + QRTR | present (`qcom_glink`, `qrtr`); sdm660.dtsi has a glink edge for the **CDSP only** |
| smp2p | present; sdm660.dtsi has the CDSP pair, no modem pair |
| rmtfs, ModemManager, libqmi | packaged in pmaports / Alpine |
| modem node in DTS | **absent** — no DTS in the whole tree uses `sdm660-mss-pil` |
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

## The node to write (draft, not yet compiled)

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

## Userspace

- `rmtfs` serves the modem its storage partitions (`modemst1`, `modemst2`,
  `fsg`, `fsc`) — without it the modem boots but its radio config is empty.
  The phone has a `modem-firmware` partition (p56) and these are inside it.
- `ModemManager` + `libqmi` talk QMI over the `IPCRTR` glink channel, i.e.
  QRTR. If `qrtr-lookup` does not list the modem, nothing else can work.
- `modem.mbn`, `mba.mbn` come from the vendor partition (p62) at install time.

## Order of work

1. Node above + smp2p pair + glink edge → build, flash, read dmesg.
   Success looks like: `remoteproc remoteproc1: remote processor modem is now up`
   and a `qrtr` node for the modem.
2. `rmtfs` + `ModemManager` → SIM detected, SMS works.
3. Calls need **audio** (voice runs through ADSP), which this port does not
   have yet either.
4. Mobile data needs **IPA v2.6**, which mainline does not have at all.

## Verdict

SMS and — once audio exists — calls are a realistic target: the remoteproc
driver already knows this SoC, and the missing part is platform glue whose
numbers are in the vendor tree. **Mobile data is a different class of work**:
writing IPA v2.6 support, or finding a non-IPA path the sdm660 modem firmware
will accept. I would not promise data.

This comes after display, touch and Wi-Fi: a phone that cannot show a screen
cannot tell us whether its modem came up.
