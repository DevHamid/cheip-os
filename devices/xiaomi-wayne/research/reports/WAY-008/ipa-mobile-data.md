# WAY-008: mobile data (IPA v2.6L) - technical report

- Worker: fix worker, IPA pack (wayne)
- Date: 2026-12-18
- Level: L2 (standard)
- Scope: source-level analysis only. The target phone is unreachable (SSH
  closed after the boot-only flash of build `50219120852`; the only serial
  console on the host belongs to a different Wayne running ImmortalWrt). No
  kernel build was run locally; the kernel builds only on GitHub Actions.

Citations are `file:line`. Device files are relative to
`devices/xiaomi-wayne/` unless a path is given. The ported kernel sources used
for line-accurate reading are the read-only copy at
`/opt/data/ipa-port/src/drivers/net/ipa/` (referred to as `ipa-src/` below);
they are the same driver the `0007` patch produces.

---

## 1. Verified current status

### 1.1 What is in the tree

| item | state | evidence |
|---|---|---|
| IPA v2.x driver | present as `kernel/0007-ipa-v2-driver-sdm660.patch` (8,232 lines), BAM DMA support plus the `gsi*` -> `ipa_dma*`/`ipa_trans*` rename | 0007:1-290 (bam_dma), 0007:319-840 (`bam.c`), 0007:5271-6071 (`ipa_trans.c`) |
| DT nodes | `ipa@147c0000` and `ipa_bam@14784000` in `sdm630.dtsi` | 0008:38-102 |
| BAM immediate-command flag | `DMA_PREP_IMM_CMD = (1 << 10)` | 0009:41 |
| tag-status mask | compile-time constant in `ipa_cmd_ip_tag_status_add()` | 0010:49-54 |
| config | `CONFIG_QCOM_BAM_DMA=y`, `CONFIG_RMNET=m`; pmOS base config has `QCOM_IPA=m` | `kernel/config-additions:59-63`, PROGRESS.md:300 |
| userspace | `ipa` in `modules-initfs`; ModemManager/qmi-utils packaged | `pmaports/device-xiaomi-wayne/modules-initfs:7`, `pmaports/.../APKBUILD:40-60` |
| branch | all of it on `ipa2-port` (HEAD `530d038`); IPA commits `e9bfa5f`, `12f77e6`, `f21dbd3`, `564264f`, `c0954b6`, `89ae339`, `5a8a9d1`, `1e888dc` | `git log main..ipa2-port` |

IPA is mutually exclusive with the mainline v3.1+ driver by compatible
(`qcom,msm8953-ipa` vs the mainline compatibles) and by data table; the ruling
in CONFLICTS.md row 6 is respected (CONFLICTS.md:19).

### 1.2 What has been observed on the phone

From the runs recorded on 2026-12-18 (PROGRESS.md:899-956, TECHNICAL.md:250-294):

- `ipa` binds after `modprobe`, IPA and BAM are in IOMMU group 0 with the same
  stream IDs (`0x19c0`, `0x19c2`), and dmesg shows `IPA driver initialized`
  and `IPA driver setup completed successfully` (PROGRESS.md:916-918).
- Zero SID `0x19c0` translation faults, channel-3 transaction timeouts or
  `-110` init-response timeouts in the observed window. The BAM/SMMU fix
  (`c0954b6`) is hardware-verified (PROGRESS.md:918-921).
- The driver still prints `unexpected init_completed response`
  (PROGRESS.md:920, TECHNICAL.md:271).
- No `rmnet_ipa*` and no `wwan*` netdev exists; ModemManager logs `Failed to
  find a net port in the QMI modem`; `mmcli -L` lists no modem
  (PROGRESS.md:923-928, TECHNICAL.md:274-280).
- Before the SSR probe: QMI DMS returned the IMEI, UIM reported SIM
  present/USIM ready, IPA sysfs reported v2.6L, modem TX/RX endpoint IDs 4/5
  and MAPv4 offload (PROGRESS.md:923-925).
- The modem remoteproc reached `running` at about 31 s; `ipa` was loaded by
  hand at about 150 s; no modem starting/running SSR notification arrived
  after that (PROGRESS.md:931-936, TECHNICAL.md:282-289).
- The remoteproc stop/start experiment hung and broke QMI until a full
  reboot. It must not be repeated (PROGRESS.md:930-939).

### 1.3 What is not verified

- The runtime state of the last boot-only flash (build `50219120852`, with
  `ipa` in the initramfs). Write and readback were verified; the target's
  runtime was not readable afterwards (PROGRESS.md:1040).
- Whether `rmnet_ipa0` appears once the IPA QMI handshake completes. That has
  never been observed on this phone.
- Whether a data call (WDS) then activates and passes traffic.

---

## 2. Root-cause analysis: why no `rmnet_ipa*` netdev appears

### 2.1 The netdev is created in exactly one place

`rmnet_ipa%d` is allocated and registered only in `ipa_modem_start()`
(ipa-src/ipa_modem.c:298-349, `alloc_netdev(..., IPA_NETDEV_NAME, ...)` at
:313 and `register_netdev()` at :332).

`ipa_modem_start()` has exactly one caller in the whole driver:
`ipa_qmi_ready()` (ipa-src/ipa_qmi.c:145).

### 2.2 `ipa_qmi_ready()` is gated on two flags

    if (!ipa_qmi->modem_ready || !ipa_qmi->uc_ready)
        return;

(ipa-src/ipa_qmi.c:128)

- `modem_ready` is set by `ipa_client_init_driver_work()` after the
  AP -> modem `INIT_DRIVER` request and its response complete
  (ipa-src/ipa_qmi.c:447-449).
- `uc_ready` is set either by the modem's `DRIVER_INIT_COMPLETE` QMI request
  (ipa-src/ipa_qmi.c:223-225) or by `ipa_qmi_signal_uc_loaded()`
  (ipa-src/ipa_qmi.c:540-550), which the port added because on v2 the modem
  is not required to send `DRIVER_INIT_COMPLETE` (0007:4697-4711).

### 2.3 Why `uc_ready` is never set: the uC response is discarded

`ipa_qmi_signal_uc_loaded()` is called from one place only, inside the
`ipa->uc_powered` branch of `ipa_uc_response_hdlr()` (0007:6435-6444;
ipa-src/ipa_uc.c:182-192):

    case IPA_UC_RESPONSE_INIT_COMPLETED:
        if (ipa->uc_powered) {
            ipa->uc_loaded = true;
            ipa_power_retention(ipa, true);
            (void)pm_runtime_put_autosuspend(dev);
            ipa->uc_powered = false;
            ipa_qmi_signal_uc_loaded(ipa);
        } else {
            dev_warn(dev, "unexpected init_completed response\n");
        }

`uc_powered` is set only by `ipa_uc_power()` (ipa-src/ipa_uc.c:236-254), and
that is called only from the `QCOM_SSR_BEFORE_POWERUP` case of
`ipa_modem_notify()` (ipa-src/ipa_modem.c:443-447). That notifier is
registered at probe (ipa-src/ipa_modem.c:472-485).

The sequence on the phone was:

1. Modem remoteproc starts at ~31 s, so `QCOM_SSR_BEFORE_POWERUP` fires before
   `ipa.ko` exists. The notifier is not registered, the event is lost, and
   `ipa_uc_power()` never runs (PROGRESS.md:931-936).
2. `ipa.ko` loads at ~150 s. `ipa_uc_config()` clears both flags and enables
   the two uC interrupts (ipa-src/ipa_uc.c:211-217).
3. The uC has already signalled `INIT_COMPLETED` (it is running). The
   interrupt fires, the handler reads the response, `uc_powered` is false, so
   it prints the warning and throws the response away. `uc_loaded` stays
   false and `uc_ready` is never set.
4. `ipa_qmi_ready()` therefore always returns at :128, `ipa_modem_start()`
   never runs, and no netdev is ever registered.

That is a complete, source-level explanation of the observed pair
"`unexpected init_completed response` + no `rmnet_ipa*`". It does not depend
on the SMMU, the DT, the endpoints or the module being present: those are all
known good (section 1.2), and the endpoints the netdev needs (`AP_MODEM_TX` id 4, `AP_MODEM_RX` id 5) do exist in the data table (0007:902-943).

### 2.4 A second, independent way the same response is lost

Even with `uc_powered` handled, the response may arrive before the interrupt
is enabled at `ipa_uc_config()`. The GIC SPI 333 is edge-rising (0008:52), so
an already-pending IPA status bit is not guaranteed to produce a new edge.
There is no code that reads the shared area once at config time; PR280 adds
exactly that (`ipa_uc_check_ready()`, see section 3).

### 2.5 A third gate that late loading can also miss (inference, not observed)

`ipa_qmi_ready()` additionally requires the `initial_boot` / indication
handshake with the modem (ipa-src/ipa_qmi.c:131-141). `indication_requested`
is set only when the modem's `INDICATION_REGISTER` QMI request reaches the AP's
server handle (ipa-src/ipa_qmi.c:194-196). If the modem sent it before
`ipa.ko` registered its server, the request is lost and `ipa_qmi_ready()`
returns at the `initial_boot` check even with both flags set. This is a
plausible consequence of the same late-load ordering, but it has not been
seen in a log; it is why the early-load test (IPA present before the modem)
is still worth running in parallel.

### 2.6 Correction of an earlier note

PROGRESS.md:885-887 says "the IPA's small microcontroller rejects the init
command (it is running firmware the driver does not expect...)". The observed
warning is not a rejection: it is a valid `INIT_COMPLETED` response that the
AP discarded because it had no power reference. The uC is operational. On
v2 the AP does not load uC firmware (the `INIT_DRIVER` request carries
`skip_uc_load`, ipa-src/ipa_qmi.c:289), so "no IPA firmware partition" is
expected, not a defect. TECHNICAL.md:271-272 already states the cause as
unresolved; this report resolves it.

---

## 3. Comparable implementations and upstream references

### 3.1 sdm660-mainline PR #280 (the same port we are carrying)

- `sdm660-mainline/linux` PR #280, "IPA 2.x integration to IPA driver",
  head `d98ec4e40ccf`, base `sdm660-7.3.y`, 22 commits, 50 files, open
  (research/staged/README-IPA.md:6-12).
- Same work as LKML `[PATCH v2 00/14] net: ipa: ipa2 support`, Nickolay
  Goppen, 2026-12-10, co-developed with Sireesh Kodali
  (research/staged/README-IPA.md:11-13).
- Tested on `sdm660-xiaomi-clover-plus`: "Pings are working, and web pages
  can be fetched using browser" (README-IPA.md:14-15).
- The local copy is `research/staged/0010-ipa-v2-sdm660-PR280.diff`
  (sha256 `698143a9...`).

Where our `0007` differs from PR280 in the paths that matter here:

| area | our 0007 | PR280 | consequence |
|---|---|---|---|
| uC `INIT_COMPLETED` when `uc_powered` is false | warns and discards (0007:6435-6444) | accepts it, sets `uc_loaded`, signals QMI (staged diff:10824-10852) | **the proven blocker** |
| recovering a response latched before the IRQ | absent | `ipa_uc_check_ready()` called from `ipa_uc_config()` (staged diff:10864-10899) | needed for a cold late load |
| SMP2P on v2 | `ipa_smp2p_init()` returns 0, no panic notifier (0007:4853-4860) | allocates the struct and keeps the uC panic notifier (staged diff:8178-8225) | a kernel panic cannot ask the uC to save state |
| QMI messages for v2 | only mem/zip fixes (0007:4584-4712) | ~200 lines: extra server handlers (filter-rule install, DPM/route notif), `modem_sq` locking and validation (staged diff:6535-7220) | second-order; matters once the handshake proceeds |
| IPA DT node | `status = "okay"`, two IRQs ("ipa", "dma"), BAM with the full two-SID fwspec (0008:38-102) | `status = "disabled"`, one IRQ, BAM with one SID, plus `memory-region = <&ipa_sys_window>` and `dma-coherent` (staged diff:288-386) | our SMMU fwspec is the hardware-verified one (PROGRESS.md:916-921); the missing `ipa_sys_window`/`dma-coherent` are unproven divergences |
| `ipa_hardware_config()` for v2 | software reset + `COMP_CFG = 1` (0007:4072-4084) | same plus DCMP fast clock (`0x11`) and aggregation-timer granularity, plus a `V2_ENABLED_PIPES` sanity check (staged diff:5766-5858) | not the current blocker; timing granularity could matter to aggregation later |

### 3.2 Other implementations

- Lavender 28-patch out-of-tree port: `github.com/1DKT8H/linux-sdm660-lavender-modem`
  (mainline 7.0.x, via postmarketOS). Modem boots, ModemManager registers on
  LTE, PDP context activates, `qmapmux0.0` gets IPv4. Blocked on uplink: AP
  BAM bus access error on pipe 4; downlink untested (EVIDENCE.md:9, E1).
  Our BAM/SMMU fix addresses that class of failure, which is why it is worth
  comparing dmesg with that project after the next run.
- Vendor downstream: `msm-4.4`, branch `LA.UM.7.2.c27-07400-sdm660.0`
  (EVIDENCE.md:18, E10), `drivers/platform/msm/ipa/ipa_v2/`. It is the source
  of the register/memory values and of the `ipa_qmi_service.c` SSR
  use-after-free that mainline cannot hit (MODEM.md:340).
- wayne-openwrt (vendor 4.19, IPA v2 working). Its evidence is the useful
  part, and it is structurally different from mainline:
  - `rmnet_ipa0` is a netdev created by the `rmnet_ipa` platform driver,
    parent of the QMAP mux-1 child `rmnet_data0`
    (`/opt/data/wayne-openwrt/docs/lte-parentless-ipa-r25-live-recovery.md:11-17,73-79`).
  - ModemManager opens the data port with DPM,
    `--dpm-open-port=...hw-data-rx-id=4,hw-data-tx-id=5` (:41-44) - the same
    endpoint pair our data table has.
  - So on vendor the netdev exists before the QMI data call; in mainline the
    netdev is created *by* the IPA QMI handshake. That difference is why
    "ModemManager finds no net port" is the expected symptom of our blocker
    rather than a separate ModemManager bug.

---

## 4. Concrete next patch or experiment

### 4.1 Patch `0011-ipa-uc-late-load.patch` (recommended, source-only)

Files: `drivers/net/ipa/ipa_uc.c`, `drivers/net/ipa/ipa_uc.h`.
Derived from PR280 (staged diff:10824-10899), re-based onto our `0007` text.
The hunks below were checked with `diff -u` against a modified copy of
`ipa-src` (they apply cleanly to the current file); they have **not** been
compiled - the kernel builds only in GitHub Actions.

```diff
--- a/drivers/net/ipa/ipa_uc.c
+++ b/drivers/net/ipa/ipa_uc.c
@@ -181,15 +181,24 @@
 	 */
 	switch (response) {
 	case IPA_UC_RESPONSE_INIT_COMPLETED:
-		if (ipa->uc_powered) {
-			ipa->uc_loaded = true;
-			ipa_power_retention(ipa, true);
+		if (ipa->uc_loaded)
+			break;
+		/* The modem can boot (and load the microcontroller) before
+		 * this driver probes, in which case no SSR "before powerup"
+		 * event has set uc_powered.  The uC-ready signal is what
+		 * completes the IPA QMI handshake on v2.x, so accept it
+		 * regardless, and only drop the power reference if we
+		 * actually took one.
+		 */
+		if (!ipa->uc_powered)
+			dev_dbg(dev, "uC ready before modem powerup event\n");
+		else
 			(void)pm_runtime_put_autosuspend(dev);
-			ipa->uc_powered = false;
-			ipa_qmi_signal_uc_loaded(ipa);
-		} else {
-			dev_warn(dev, "unexpected init_completed response\n");
-		}
+		ipa->uc_powered = false;
+		ipa->uc_loaded = true;
+		ipa_power_retention(ipa, true);
+		dev_dbg(dev, "microcontroller ready; signalling QMI\n");
+		ipa_qmi_signal_uc_loaded(ipa);
 		break;
 	default:
 		dev_warn(dev, "unsupported microcontroller response %u\n",
@@ -207,11 +216,32 @@
 		ipa_uc_response_hdlr(ipa);
 }
 
+/* Pick up a uC INIT_COMPLETED response that arrived before this driver
+ * enabled its interrupt (for example, the modem booted long before ipa.ko
+ * was loaded).  The response stays in the shared area until the AP writes
+ * a new command, so it can be recovered here.
+ */
+void ipa_uc_check_ready(struct ipa *ipa)
+{
+	if (UC_FIELD(ipa, response) != IPA_UC_RESPONSE_INIT_COMPLETED)
+		return;
+
+	/* Runs the normal handler: power reference, uc_loaded, QMI signal. */
+	ipa_uc_response_hdlr(ipa);
+}
+
 /* Configure the IPA microcontroller subsystem */
 void ipa_uc_config(struct ipa *ipa)
 {
 	ipa->uc_powered = false;
 	ipa->uc_loaded = false;
+
+	/* Recover a response that arrived before the interrupt was enabled,
+	 * while the UC interrupts are still masked (this keeps the handler
+	 * single-threaded).
+	 */
+	ipa_uc_check_ready(ipa);
+
 	ipa_interrupt_enable(ipa, IPA_IRQ_UC_0);
 	ipa_interrupt_enable(ipa, IPA_IRQ_UC_1);
 }
```

```diff
--- a/drivers/net/ipa/ipa_uc.h
+++ b/drivers/net/ipa/ipa_uc.h
@@ -42,6 +42,12 @@
 void ipa_uc_power(struct ipa *ipa);
 
 /**
+ * ipa_uc_check_ready() - Recover a missed uC INIT_COMPLETED response
+ * @ipa:	IPA pointer
+ */
+void ipa_uc_check_ready(struct ipa *ipa);
+
+/**
  * ipa_uc_panic_notifier()
  * @ipa:	IPA pointer
  *
```

Why it is safe: `ipa_uc_config()` runs after `ipa_mem_config()`
(ipa-src/ipa_main.c:543-570), so the shared area is mapped. At that moment
`modem_ready` is still false (QMI setup happens later, ipa-src/ipa_main.c:151),
so `ipa_qmi_ready()` returns immediately even if the response is accepted; the
flag is only consumed later. The `uc_loaded` guard prevents double handling,
and the power reference is dropped only when it was taken.

### 4.2 Optional companion: parity with PR280's SMP2P panic notifier

Our `ipa_smp2p_init()` returns 0 for v2, so `ipa_smp2p_exit()` has nothing to
unregister and the uC panic notifier is never registered (0007:4853-4860).
PR280 keeps it (staged diff:8178-8225) so a kernel panic asks the uC to save
state before reset. This is robustness, not the netdev; treat it as a separate
small patch, not part of 0011.

### 4.3 CI verification (no phone needed)

1. Commit `0011` on `ipa2-port` and push.
2. Wait for the `Port images` workflow run for `xiaomi-wayne` (the workflow
   now defaults to that one device; PROGRESS.md:967-975).
3. Read the run log, not just the status: `ipa_uc.c` must compile with no new
   warnings, and the `ipa.ko` artifact must be in the rootfs (the same
   artifact check used at PROGRESS.md:1029-1034).
4. Confirm `ipa` is still listed in `/usr/lib/modules/initramfs.load` if the
   early-load image is the one built.

### 4.4 Two experiments, in this order, once the phone is reachable

- E-A (already built, no new code): boot-only flash of a run-pinned image that
  loads `ipa` from the initramfs (`e5735a3`; build `50219120852` already has
  it). With IPA present before the modem, `BEFORE_POWERUP` sets `uc_powered`
  and the existing code takes the good path.
- E-B (needs 0011): boot-only flash of the 0011 image and load `ipa` late,
  reproducing today's ordering.

Device procedure for both (mirror of PROGRESS.md:1036-1038):

1. Fresh 64 MiB backup of p58 and hash check against the live partition.
2. `tools/patch-boot-cmdline.py` to match the installed root/boot UUIDs.
3. Write p58 only, readback of the exact length, hash match.
4. Never write p64/userdata.

Expected dmesg and shell results:

```
dmesg | grep -iE "ipa|modem"
  no "unexpected init_completed response"
  (dev_dbg) "microcontroller ready; signalling QMI"   # E-B
ip link | grep -E "rmnet|wwan"        # expect rmnet_ipa0
mmcli -L                              # expect a modem
cat /sys/class/remoteproc/remoteproc*/state
qmicli -d qrtr://0 --dms-get-ids
```

Then a data call (only after `rmnet_ipa0` exists):

```
qmicli -d qrtr://0 --wds-start-network=apn=internet --client-no-release-cid
```

### 4.5 If `rmnet_ipa0` still does not appear after 0011

Add temporary instrumentation (not upstreamable) printing `modem_ready`,
`uc_ready`, `indication_requested`, `initial_boot`, `indication_sent` on every
early return of `ipa_qmi_ready()` (ipa-src/ipa_qmi.c:122-148). That one log line
distinguishes section 2.5 (missed `INDICATION_REGISTER`) from a failed
`INIT_DRIVER` exchange, which the current log cannot. Then port PR280's
`ipa_qmi.c` hunk (staged diff:6535-7220) if that is where it stops.

---

## 5. Risks and rollback

Risks of `0011`

- Double power-reference drop: guarded by `uc_powered` (the reference is only
  dropped when it was taken). `ipa_uc_power()` also has a `static bool already`
  latch (ipa-src/ipa_uc.c:239-244), so a later modem reboot cannot take a new
  reference in the same boot; the guard is what keeps that from becoming a
  double put.
- Acting on a stale shared-area value at config time: the handler matches only
  the exact `IPA_UC_RESPONSE_INIT_COMPLETED` byte, and `ipa_qmi_ready()` cannot
  start the modem before QMI setup. Worst case is a spurious QMP retention
  request and a `uc_loaded` flag that is later ignored.
- It may be necessary but not sufficient (section 2.5). Do not mark WAY-008
  fixed on the dmesg warning disappearing alone; the acceptance is
  `rmnet_ipa0` plus a modem in `mmcli -L`.

Risks of the hardware tests

- Remoteproc stop/start hung the phone and broke QMI until a reboot
  (PROGRESS.md:930-939). Do not repeat it.
- `rmmod ipa` warns in `__netif_napi_del_locked()` until the BAM teardown fix
  (`1e888dc`) is built (PROGRESS.md:947-950). Do not unload the live module.
- A boot-only image must have its UUIDs patched, or the phone stops in the
  debug shell (PROGRESS.md:889-894).

Rollback

1. Reboot to the pre-test boot image from the verified p58 backup:
   `dd if=/boot/boot.p58.pre-<tag>.img of=/dev/mmcblk1p58 conv=fsync` then read
   it back and compare the hash with the recorded one.
2. Older fallbacks remain: the `pre-ipa2` backup and
   `/boot/boot.p58.pre-smmu-50189297953-...img` (PROGRESS.md:947-950).
3. Source rollback is `git revert <0011 commit>` on `ipa2-port`; `main` is
   unaffected by any of this work.

---

## 6. Board card updates for WAY-008

`board/linux-wayne-mainline/01-ready/WAY-008.md` - suggested edits for the
orchestrator (this worker does not edit the card):

- Summary: replace with
  "Out-of-tree IPA v2.6L port binds, sets up, and its BAM/SMMU fault is
  hardware-verified. Root cause of the missing `rmnet_ipa*` netdev is proven
  in source: the uC `INIT_COMPLETED` response is discarded when `ipa.ko`
  loads after the modem (`uc_powered` false), so `ipa_qmi_ready()` never
  reaches `ipa_modem_start()`, the only netdev creator. Next: patch 0011
  (uC late-load recovery, from PR280) plus the already-built initramfs
  early-load test."
- Evidence: add
  - `research/reports/WAY-008/ipa-mobile-data.md` (this report)
  - PROGRESS.md:899-956 (hardware runs), TECHNICAL.md:250-294
  - `kernel/0007` :6435-6444 vs `research/staged/0010-...PR280.diff` :10824-10899
  - commits `e9bfa5f`, `c0954b6`, `89ae339`, `e5735a3`, `1e888dc` on `ipa2-port`
- Acceptance note: the card's generic parity line should require
  `rmnet_ipa0` in `ip link` and a modem in `mmcli -L`; the warning
  disappearing is not acceptance.
- Dependency note: `depends_on: WAY-007` covers the DMS-online unit only.
  Netdev creation is independent of DMS state (PROGRESS.md:977-987 shows DMS
  recovery succeeded and the netdev still did not appear).
- Status: keep `01-ready`/`02-in-progress` until 0011 is built; `04-fix-done-awaiting-qc`
  only when an on-device run shows `rmnet_ipa0`. Currently blocked on target
  SSH access (PROGRESS.md:1040), which is a human step.
