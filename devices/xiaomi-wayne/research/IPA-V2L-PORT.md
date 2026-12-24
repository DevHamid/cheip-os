# IPA v2.6L on wayne — two ports, one working lineage

Wayne's modem data path needs the Qualcomm IPA v2.6L block (`qcom,ipa-hw-ver = <6>`
in the vendor device tree). Mainline `drivers/net/ipa/` is the GSI-era v3.1+
driver and has no sdm660 data table, so no amount of enablement makes it reach
this hardware: it is a different driver family. Two out-of-tree families exist.

## 1. The two series

| | lavender — 1DKT8H/linux-sdm660-lavender-modem | nitrogen — XerlB, cheip-os `device/xiaomi-nitrogen` |
|---|---|---|
| phone | Redmi Note 7 (SDM660) | Xiaomi Mi MAX 3 (SDM636) |
| size | 28 patches, ipa.c 2460 lines | 11 patches, ipa.c 1636 lines |
| state | boots, modem QMI handshake, PDP, `qmapmux0.0` gets IPv4; **uplink dies with an AP BAM bus access error on pipe 4**, downlink untested | **mobile data works**: 60 and 300 pings, 1300-byte packets both ways, no loss |

Both are the same base lineage (the PR-154 `ipa2-lite` driver) but the lavender
author then diverged from it. The divergence is exactly the part that fails, so
the delta table below is the reproduction baseline this card asks for.

## 2. Delta, TX path only (working vs failing)

Line references are to each series' final `ipa.c`.

| | nitrogen (data works) | lavender (uplink BAM error) |
|---|---|---|
| descriptor FIFO size | one size for every pipe: `IPA_FIFO_SIZE` = 256 × 8 = 0x800 (`ipa.c:30-32`, written at `ipa.c:330`) | per pipe: TX = 512 descriptors = 0x1000, everything else 0x800 (`ipa.c:33`, `ipa.c:832`; lavender patch 27 "match tx desc fifo size") |
| TX endpoint registers | HDR 0x44, HDR_EXT 1, STATUS 5, ROUTE 7, MODE 0x20 (`ipa.c:372-377`) | the same five, plus AGGR 0, CFG 0, NAT 0, DEAGGR 0 (`ipa.c:883-890`; lavender patch 09 "match downstream tx and ssr") |
| TX completion | BAM producer IRQ enabled, NAPI reap (`ipa.c:898`, `1081`, `1089`) | producer IRQ **not** enabled; reap by polling the BAM read offset (`ipa_poll_tx`, lavender patch 12 "poll the tx pipe like downstream") |
| system pipes | left as the base driver sets them | rewritten with `num_desc`/`idx_mask`/`fifo_size` per pipe (patch 13) |
| SMMU | both stream ids 0x19c0 (AP) and 0x19c2 (uC) on the one IPA device; no `arm-smmu-qcom.c` change | separate `ipa-smmu-uc` child + `qcom,ipa-smmu-uc-cb` + `arm-smmu-qcom.c` patches to force a translated AP domain and an identity uC domain (patches 03, 05, 16) |
| QMI filters | the modem configures its own; the AP answers `FILTER_INSTALLED` (patches 0050/0057 of our port) | the AP installs hardware filter rules itself, legacy zero-based enums, re-applied after each data call (patches 19-26) |
| TX buffer DMA | plain `dma_map_single` | plus an explicit `dma_sync_single_for_device(DMA_TO_DEVICE)` before the doorbell (patch 28) |

## 3. Ranked hypotheses for the lavender failure

The failure is a BAM AHB bus access error raised when the first uplink packet
enters pipe 4 (`APPS_LAN_WAN_PROD`), i.e. when the BAM fetches the descriptor the
driver just published. The deltas above rank as:

1. **Descriptor FIFO geometry (patch 27).** A 0x1000-byte descriptor FIFO is the
   largest the BAM allows and the only value that differs from the working
   driver. If the write pointer wraps past the FIFO the BAM reads unmapped
   memory and reports exactly this class of error. Cheapest test: set
   `IPA_TX_FIFO_NUM_DESC` back to `BIT(8)` in the lavender series and re-run the
   uplink.
2. **System pipe rewrite (patch 13).** The BAM's system pipes feed the IPA core;
   a wrong `fifo_size`/`num_desc` there makes the core fetch descriptors out of
   range on the first packet. Second cheapest: drop patch 13.
3. **No producer IRQ (patch 12).** Cannot itself cause a bus error, but it hides
   the completion that would have stopped the queue.
4. **SMMU (patch 16).** Only if the error address turns out to be an IOVA the AP
   domain does not map.
5. **Descriptor endianness** — both drivers build the same `le32 addr / le16
   size|opcode / le16 flags` word, so this is not a delta between the two.

## 4. What wayne builds

`dbg-modem/ipa-nitrogen` carries the nitrogen lineage (patches 0050-0061 of the
delivery directory) and `CONFIG_QCOM_IPA2_LITE=m`, with `# CONFIG_QCOM_IPA is
not set` so exactly one IPA driver can ever bind. The lavender series is kept in
`dbg-modem/ipa2-lite` as the comparison and the fallback experiment, not built
into the image.

Credit: the driver, the device-tree values and the working configuration are
XerlB's; the lavender series and its failure report are 1DKT8H's.

## 5. Test procedure (needs the phone on a cheip-os build)

```
# 0. the kernel must be the one with the IPA node: uname -v is the CI build
# 1. the driver loads from the device tree alias
modprobe ipa2_lite; dmesg | grep -i ipa          # expect the probe + QMI up
# 2. modem registration
mmcli -L && mmcli -m any --output-keyvalue | grep -E 'state|operator|signal'
# 3. data call
mmcli -m any --simple-connect="apn=<apn>"
ip -br addr show rmnet_ipa0 qmapmux0.0          # expect an IPv4 on qmapmux0.0
# 4. the actual observation: uplink
ping -c 20 -s 1300 <gateway-or-internet-ip>     # downlink-only would show rx>0 tx=0
cat /sys/class/net/qmapmux0.0/statistics/tx_packets
```

A probe message is not success: the observation that proves function is
`tx_packets` increasing **and** replies arriving, with no
`ipa2_lite ... bus error` line in `dmesg`.
