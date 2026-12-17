# IPA v2.x for sdm660 — staged, with the real port cost

`0010-ipa-v2-sdm660-PR280.diff` (sha256 `698143a9…`, 375537 bytes) is the current
answer to the one gap the port has left: **mobile data**.

## Where it came from

- **sdm660-mainline PR #280**, "IPA 2.x integration to IPA driver", head
  `d98ec4e40ccf`, base `sdm660-7.3.y`, 22 commits, 50 files, **open**.
  `gh api repos/sdm660-mainline/linux/pulls/280 -H "Accept: application/vnd.github.v3.diff"`
- The same work as an LKML series: **[PATCH v2 00/14] net: ipa: ipa2 support**,
  Nickolay Goppen, 2026-12-10 (`kernelthread.org`/lore), co-developed with
  Sireesh Kodali.
- **It has been tested on `sdm660-xiaomi-clover-plus`**: the cover letter says
  "Pings are working, and web pages can be fetched using browser."

That sentence is the whole reason this file exists. Mobile data on an SDM660 Xiaomi
is *demonstrated working* by someone else's tree, twelve days ago. It is not a
research unknown any more; it is a port.

## Why it cannot just be applied

Three hard prerequisites, all **absent** from our `wayne-cheip` tree (7.2.15):

1. **`bam_dma` immediate commands.** IPA v2.x must push commands to its
   microcontroller through BAM immediate descriptors; the mainline `bam_dma.c`
   has no immediate-command support. The series depends on a separate
   `20261115-qcom-bam-dma-immediate` series (v3).
2. **`bam_dmux` / QMAP.** Prerequisite change-id
   `20261201-qcom-bam-dmux-qmap`. Not in our tree.
3. **IPA v2.x data + version files.** `drivers/net/ipa/data/ipa_data-v2.5.c` and
   `ipa_data-v2.6L.c` return 404 on our tree; `ipa_version.h` exists but has no
   v2 entries. `ipa_main.c` has no `msm8953-ipa` / `msm8996-ipa` compatibles.

Also: the PR is based on **7.3.y**, we are on **7.2.15**. The IPA driver changed
between those, so even with prerequisites this is a forward-port, not `git apply`.

## What the port involves (honest estimate)

| piece | work |
|---|---|
| bam_dma immediate commands | prerequisite series; touches `drivers/dma/qcom/bam_dma.c` (+273/-59 in PR) |
| bam_dmux qmap | prerequisite series |
| IPA driver v2.x | 14 patches, ~6000 insertions across `drivers/net/ipa/` (bam.c new 834 lines, ipa_table.c +1188) |
| GSI→DMA abstraction refactor | renames `gsi*` → `ipa_dma*`/`ipa_trans*`; this is the risky part, it touches the code that already works for other SoCs |
| DT node | `arch/arm64/boot/dts/qcom/sdm630.dtsi` +61: `ipa@147c0000`, `qcom,msm8953-ipa` (v2.6L), BAM DMA controller, interconnects, clocks, IMEM/smem regions, `status = "disabled"` (boards enable) |
| board enablement | wayne needs `status = "okay"` + `firmware-name` for `ipa_fws.mdt` (v2.x has **no** GSI firmware to load, so this is simpler than v3+) |
| userspace | `rmnet_ipa`/`rmnet` modules + `libqmi` data calls; ModemManager already installed |

This is days of work, not a patch-and-flash, and the GSI refactor means it can
regress the IPA path for other devices — so it must land on its own branch with
the existing image kept as fallback.

## Suggested order

1. Apply the two prerequisite series to a scratch branch of
   `DevHamid/linux-sdm660`; build for wayne (`ui=none`) and confirm nothing
   regresses in dmesg (IPA still absent, but nothing else breaks).
2. Apply `0010` on top (expect rejects against 7.2.15; resolve by hand against
   the 7.3.y versions of `drivers/net/ipa/*`).
3. Add the wayne enablement: `&ipa { status = "okay"; }` and any
   `firmware-name` the v2 firmware loader wants.
4. Flash and check, in this order: `qmicli -d qrtr://0 --dms-get-ids` (already
   works), then `ip link` for a `rmnet*` interface, then `qmicli --wds-*` to
   bring up a data call, then ping.

## What is already proven

The control plane does not need this patch. On the device today:
`remoteproc1` boots the modem (`MBA booted ... loading mpss`), and
`qmicli -d qrtr://0 --dms-get-ids` returns IMEI `869067034084599`. What is
missing is only the data path (IPA → rmnet netdev).

## Status

Staged, **not applied**. Nothing here is built or flashed. `main` is unaffected.
