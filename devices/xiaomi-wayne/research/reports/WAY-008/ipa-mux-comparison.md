# WAY-008: IPA v2.6L QMAP mux provisioning comparison

**Verdict:** the active mainline v2.6L port does program the basic QMAP endpoint registers. It is not missing QMAP support wholesale. The important difference is that downstream performs a second, runtime provisioning phase when rmnet negotiates the data format: it configures the WAN TX/RX system pipes, descriptor FIFOs, aggregation/deaggregation, metadata filtering, per-mux IPA headers, routing, and interface properties. Mainline uses a static endpoint table and the generic rmnet netlink layer; it does not have the downstream `ipa2_setup_sys_pipe()` / `ipa2_register_intf_ext()` equivalent.

That makes runtime endpoint/data-format divergence the leading kernel hypothesis, not the fact that `qmapmux0.0` is initially `DOWN` (a newly-created netdev is normally administratively down until userspace opens it).

## Source identities

- Exact upstream tag: `sdm660-mainline/linux:v7.2.15-sdm660`, commit `1bb1c3071574704f29e336a2a78f406a14ad9d12`.
  Its `drivers/net/ipa/data/` contains v3.1 and newer data files, but no v2.6L data file. The v2.6L implementation used by the phone is the Cheip/wayne port in `kernel/0007-ipa-v2-driver-sdm660.patch`; line-accurate extracted sources are under `/opt/data/ipa-port/src/drivers/net/ipa/`.
- Downstream reference: local clone of `DevHamid/LKGeek_sdm660`, `drivers/platform/msm/ipa/ipa_v2/`, branch `wayne/no-ipa-reboot`, commit `3c300893c`.

## What the mainline v2.6L port programs

### Static AP/modem endpoint definition

`kernel/0007-ipa-v2-driver-sdm660.patch:861-969` defines the AP BAM pipes:

- AP command TX: endpoint/channel 3.
- AP LAN RX: endpoint/channel 2, aggregation enabled, 8192-byte RX buffers, status enabled.
- AP modem TX: endpoint/channel 4, `qmap = true`, status enabled, status endpoint AP LAN RX.
- AP modem RX: endpoint/channel 5, `qmap = true`, aggregation enabled, 8192-byte RX buffers.

The two modem endpoints therefore match the observed DPM IDs 4/5. The port does not set checksum offload or aggregation on AP modem TX in this static table.

### QMAP register programming is present

`ipa_endpoint.c:712-839` (`/opt/data/ipa-port/src/drivers/net/ipa/`) computes and writes the QMAP header length, metadata offset, packet-length offset, and validity bits. For an RX endpoint it places the modem metadata mux ID at `offsetof(struct rmnet_map_header, mux_id)` and the packet length at `offsetof(..., pkt_len)`. `ipa_endpoint.c:842-912` sets big-endian header format and writes the QMAP metadata mask. For v2.6L the effective values are the expected 4-byte MAP header, mux ID offset 1, packet-length offset 2, and metadata mask equivalent to `0xff000000` in the register.

These writes are part of the endpoint programming sequence: `ipa_endpoint.c:1780-1811` calls the header, header-extension, metadata-mask, mode, aggregation, and status setup routines. The mainline driver is therefore not simply creating a netdev without touching the QMAP endpoint registers.

### Netdev and endpoint enable sequence

`ipa_modem.c:51-84` enables the AP modem TX/RX endpoints only when `rmnet_ipa0` is opened. `ipa_modem.c:298-348` allocates and registers the parent `rmnet_ipa%d` device after the IPA QMI handshake; it does not configure one IPA pipe per rmnet mux child. The transmit path rejects non-MAP frames when QMAP is enabled (`ipa_modem.c:130-136`), and the netdev advertises MAP headroom (`ipa_modem.c:230-239`).

## What downstream additionally does

### 1. Configures the WAN system pipes at runtime

`drivers/platform/msm/ipa/ipa_v2/rmnet_ipa.c:1262-1323` handles ingress data-format negotiation. It sets a 4-byte header, metadata offset 1, packet-length offset 2, big-endian header extension, and metadata mask `0xFF000000`, then calls `ipa2_setup_sys_pipe()` for `IPA_CLIENT_APPS_WAN_CONS`.

`rmnet_ipa.c:1571-1630` handles egress data-format negotiation. It sets a 4- or 8-byte header depending on checksum offload, metadata offset 0, aggregation enable/bypass, basic mode, and calls `ipa2_setup_sys_pipe()` for `IPA_CLIENT_APPS_LAN_WAN_PROD`.

`ipa_dp.c:1196-1476` shows what that call really does: it marks the endpoint valid, enables the data path, calls `ipa2_cfg_ep()` (`:1334-1343`), allocates a BAM/SPS descriptor FIFO (`:1348-1419`), connects/registers the transport event callback (`:1419-1433`), replenishes RX buffers (`:1453-1455`), and installs default filter rules for producer endpoints (`:1461-1468`).

`ipa_utils.c:2366-2420` shows that `ipa2_cfg_ep()` writes, in order, header, header extension, aggregation, checksum/config, NAT, mode, route/deaggregation, or RX metadata-mask registers. The individual register writers are:

- Header: `ipa_utils.c:2768-2804`.
- Header extension/endianness: `ipa_utils.c:2892-2930`.
- Metadata mask: `ipa_utils.c:2657-2681`.
- Aggregation/deaggregation: `ipa_utils.c:3252-3280`.
- Producer mode/pipe destination: `ipa_utils.c:3097-3147`.

Mainline has the first-level equivalent of these writes, but it has no downstream-style runtime `setup_sys_pipe()` call driven by rmnet data-format negotiation. Its descriptor rings and endpoint configuration are established by the IPA port's static BAM data and generic endpoint setup.

### 2. Installs an IPA QMAP header table and default WAN routes

At rmnet probe, downstream creates a default 4-byte A7 QMAP header and default IPv4/IPv6 WAN routing rules (`rmnet_ipa.c:139-178`, `:313-358`, and `:2047-2053`).

For each mux child, `ipa_add_qmap_hdr()` creates a committed 4-byte header template and writes the mux ID into byte 1 (`rmnet_ipa.c:256-302`). `wwan_register_to_ipa()` then registers per-interface TX, RX, and extended properties (`rmnet_ipa.c:792-885`):

- TX properties route IPv4/IPv6 to `IPA_CLIENT_APPS_WAN_CONS` and select the mux-specific header.
- RX properties match metadata `mux_id << 24` with mask `0xFF000000` and source `IPA_CLIENT_APPS_LAN_WAN_PROD`.
- Extended properties attach the modem's UL filter/routing rules to that mux ID.

Mainline does not create these per-mux IPA header-table entries or IPACM interface registrations. Instead, the generic rmnet mux layer supplies the UL MAP header and mainline's RX hardware header insertion extracts the mux ID from modem metadata. This is a deliberate architectural difference; copying downstream header-table code without first proving that the modem requires it would duplicate header insertion.

### 3. Uses downstream-specific data-path selection and flow control

`rmnet_ipa.c:1066-1148` sends QMAP/control packets through `IPA_CLIENT_Q6_LAN_CONS` with a remote-destination metadata flag, while ordinary packets use `IPA_CLIENT_APPS_LAN_WAN_PROD`. It also gates transmission on IPA resource-manager grants. Mainline sends the parent netdev's MAP frames directly through its AP modem TX endpoint (`ipa_modem.c:120-207`); it has no downstream Q6 resource-manager graph or `IPA_CLIENT_Q6_LAN_CONS` path.

### 4. Initializes modem-owned IPA local memory through the downstream API

Downstream calls `ipa_init_q6_smem()` during rmnet probe (`rmnet_ipa.c:2020-2024`), which sends DMA-shared-memory commands for modem, modem-header, processing-context, and compression/decompression regions (`ipa.c:1671-1718`). Mainline instead initializes the configured IPA-local regions in `ipa_mem_setup()` (`ipa_mem.c:61-124`) before the QMI handshake and reports the memory ranges in `ipa_qmi.c:279-410`. This is a different implementation of the same required memory contract, not evidence by itself that QMAP headers are absent.

## Difference table

| Function | Mainline v2.6L port | Downstream IPA 2.6 | Significance |
|---|---|---|---|
| QMAP RX header | Static EP5 programming: 4-byte header, mux metadata offset 1, length offset 2, big endian, mask | Same values supplied by `SET_INGRESS_DATA_FORMAT` and written by `ipa2_setup_sys_pipe()` | Values are comparable; verify actual EP5 registers rather than assuming the static path ran |
| QMAP UL header | Generic rmnet constructs MAP header; EP4 is statically `qmap=true` | Per-mux IPA header templates are added and committed; egress format sets offset 0 | Mainline lacks per-mux IPA table/routing state |
| Aggregation | EP5 static aggregation; EP4 static aggregation disabled | Runtime egress format selects aggregation/bypass; ingress format may update aggregation parameters | Potential mismatch if MM's negotiated format differs from static defaults |
| Metadata matching | Hardware RX mask is programmed once from the endpoint config | Per-mux RX metadata filters use `mux_id << 24`, mask `0xFF000000` | Mainline relies on generic rmnet and hardware header insertion, not per-mux IPA filters |
| BAM/descriptor setup | Ported IPA endpoint/BAM setup is static and tied to endpoint data | `ipa2_setup_sys_pipe()` allocates/connects a descriptor FIFO for each system pipe | Verify EP4/EP5 rings and enable state at WDS start |
| Runtime pipe open | Parent netdev open enables EP4/EP5 | Data-format ioctls explicitly call `ipa2_setup_sys_pipe()` | Most actionable architectural gap |
| Routing/filter rules | Mainline table setup/default exception route only | Default WAN routes, per-mux headers, UL filters, extended interface properties | Could matter if modem firmware expects IPACM-style registration before PDN activation |

## Ranked causes for the assert on WDS Start Network

1. **Runtime WAN-pipe/data-format contract is incomplete or differs from the modem's expectation.** Downstream's working path does more than create a mux netdev: it configures both WAN system pipes, their descriptor FIFOs, aggregation mode, metadata mask, route/filter properties, and per-mux interface state. Mainline's static EP4/EP5 configuration covers the basic QMAP register shape but has no equivalent runtime provisioning phase. The fact that the WDS response arrives and the modem asserts several seconds later is consistent with the modem accepting the control request and then touching a data-path object that is not in the expected state.

2. **Static aggregation/checksum defaults do not match the format negotiated by ModemManager.** Mainline's EP4 definition has `qmap=true` but no aggregation/checksum; downstream changes these fields from `SET_EGRESS_DATA_FORMAT` and `SET_INGRESS_DATA_FORMAT`. The failed WDA get/set calls mean the userspace/kernel format negotiation is not confirmed. This is the cleanest one-variable kernel experiment after register readback.

3. **Missing per-mux IPA metadata/filter/interface state.** Downstream installs mux-specific headers and RX metadata filters. Mainline's generic rmnet path may be sufficient if the modem supplies the expected metadata and the hardware inserts RX MAP headers, but this is unproven on this v2.6L firmware. It should be tested only after confirming EP4/EP5 register values and transport rings.

4. **BAM descriptor/endpoint or SMMU transport defect.** The post-crash `transaction timeout` makes this possible, but DPM open succeeds, the modem answers WDS Start Network, and no pre-crash SMMU fault was reported. Treat the timeout as likely fallout from the firmware crash until a pre-crash EP4/EP5 or BAM error is captured.

5. **Firmware DIAG/assertion handling.** The missing AP `diagchar` consumer explains why the assert has no useful DIAG dump; it does not explain why Android works or why a bogus APN reproduces the same failure. Do not rank DIAG absence as the initiating cause.

6. **`qmapmux0.0` being `DOWN`.** This is not sufficient evidence of bad IPA provisioning. A child netdev can remain administratively down until userspace opens it; downstream's `rmnet_ipa0` is also merely registered until `ipa_wwan_open()` runs (`rmnet_ipa.c:965-997`). Record carrier/admin state separately from IPA register state.

## Next kernel-level experiments / patches

Do these one at a time; do not build or flash as part of this report.

1. **Add a temporary EP4/EP5 register dump at three points:** after `ipa_endpoint_program()` (`ipa_endpoint.c:1780-1811`), after `rmnet_ipa0` open, and immediately before/after the WDS Start Network request. Dump `ENDP_INIT_HDR`, `ENDP_INIT_HDR_EXT`, `ENDP_INIT_HDR_METADATA_MASK`, `ENDP_INIT_AGGR`, `ENDP_INIT_CFG`, `ENDP_INIT_MODE`, `ENDP_STATUS`, and the BAM channel/ring state for endpoint IDs 4 and 5. This distinguishes “the static code is never reached” from “the programmed values are rejected later.”

2. **Compare the dump with the downstream expected values.** For no-checksum QMAP: EP4 should have a 4-byte MAP header and metadata offset 0; EP5 should have a 4-byte MAP header, metadata offset 1, packet-size offset 2 valid, big-endian header format, and metadata mask `0xFF000000` at the register level. Confirm that EP4/EP5 are enabled and have live descriptor rings before WDS.

3. **Single-variable aggregation experiment:** add the v2.6L equivalent of downstream egress QMAP aggregation/deaggregation configuration to EP4, or explicitly force the same aggregation mode that ModemManager requested. Do not also add per-mux headers in this first patch. Acceptance is “WDS start no longer asserts,” not merely “the register write succeeds.”

4. **Single-variable runtime pipe experiment:** add a small kernel-only helper called from the rmnet parent-open path that re-applies the EP4/EP5 header, header-extension, aggregation, and metadata-mask configuration and verifies the return/state. This tests whether the modem start races the static setup or whether netdev open is the missing transition. Keep it separate from aggregation changes.

5. **Only if 1–4 do not change the crash:** prototype the minimum downstream per-mux state, not the entire Android IPACM stack: create one committed 4-byte mux-1 header, install one RX metadata match for mux 1, and register the corresponding TX/RX interface properties. Remove it again if the assert remains. A full port of `ipa2_register_intf_ext()` would add routing/filter complexity and obscure the QMAP experiment.

6. **Capture the modem's expected mux metadata and MAP framing without a data call.** Instrument the mainline RX/TX submission path to log the first MAP header and metadata word (not payload contents) around WDS activation. Compare byte ordering and mux ID against downstream's `mux_id << 24` / `0xFF000000` convention. This directly tests the only remaining QMAP-header ambiguity.

Do not treat a surviving parent `rmnet_ipa0`, a `DOWN` mux child, or successful DPM open as proof that the modem data path is fully provisioned. The acceptance condition for the next patch remains: no firmware assert on a valid WDS start, modem remains running, and traffic passes through mux 1.