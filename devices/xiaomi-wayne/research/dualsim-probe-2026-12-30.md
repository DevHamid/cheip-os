# Level-0 dual-SIM firmware probe — live wayne phone, 2026-12-30

Read-only probe of the MPSS.AT.3.1 SDM660 modem over QRTR (qmicli 1.39.1,
mmcli 1.25.95), kernel 7.2.15-sdm660, cheip-os build. Every command below is a
read (no modem write, no PDC change, no provisioning-session change, no EFS
access). Identifiers (IMEI/ICCID/IMSI-shaped runs) are masked.

Label legend: **[obs]** = what qmicli/mmcli actually returned this run;
**[inf]** = interpretation from the observation plus prior evidence.

## Commands run (all read-only)

| # | Command | Result |
|---|---|---|
| 1 | `cat /sys/class/remoteproc/*/name` + `state` | adsp running; `4080000.remoteproc` (modem) running; cdsp running **[obs]** |
| 2 | `qmicli -d qrtr://0 --dms-get-revision` | `MPSS.AT.3.1-00777-SDM660_GEN_PACK-1.290939.2.294155.1  1  [Jun 02 2020 11:00:00]` **[obs]** |
| 3 | `qmicli -d qrtr://0 --dms-get-capabilities` | Max TX 50 Mbps / RX 100 Mbps; Data Service `non-simultaneous-cs-ps`; `SIM: supported`; Networks `cdma20001x, evdo, gsm, umts, lte, tds` **[obs]** |
| 4 | `qmicli -d qrtr://0 --dms-get-multisim-capability` | `error: Unknown option` — the message is NOT exposed by qmicli 1.39.1. No firmware answer obtained **[obs]** |
| 5 | `qmicli -d qrtr://0 --uim-get-card-status` | 2 slots, both `present`; slot 1 USIM `ready` (AID `A0:00:00:00:87:10:02:FF:86:FF:FF:89:FF:FF:FF:FF`); slot 2 USIM `detected` + ISIM `detected`; `Primary GW: slot '1'`; `Secondary GW: session doesn't exist` **[obs]** |
| 6 | `qmicli -d qrtr://0 --uim-get-slot-status` | `error: could not get slots status: QMI protocol error (94): 'NotSupported'` **[obs]** — reproduced |
| 7 | `qmicli -d qrtr://0 --uim-get-supported-messages` | `error: couldn't get supported UIM messages: QMI protocol error (71): 'InvalidQmiCommand'` **[obs]** |
| 8 | `qmicli -d qrtr://0 --nas-get-supported-messages` | `error: couldn't get supported NAS messages: QMI protocol error (71): 'InvalidQmiCommand'` **[obs]** |
| 9 | `qmicli -d qrtr://0 --dms-get-supported-messages` | `error: couldn't get supported DMS messages: QMI protocol error (94): 'NotSupported'` **[obs]** |
| 10 | `qmicli -d qrtr://0 --pdc-list-configs=software` | 25 software configs; **ROW_Commercial is Active** (v0x801080C, 46988 B, ID `7A:F5:2E:AA:...`); all 24 others Inactive (DT_Greece, Chile_Entel, Singtel, …) **[obs]** |
| 11 | `qmicli -d qrtr://0 --pdc-get-selected-config=software` | `error: Unknown option` — not in qmicli 1.39.1. Active config inferred from #10's `Status: Active` **[obs]** |
| 12 | `qmicli -d qrtr://0 --nas-get-serving-system` | registered; CS attached; PS attached; LTE; MCC 510 / MNC 11 (XL Axiata); roaming off; TAC 12602; cell ID 33812355; 3GPP timezone +480 min **[obs]** |
| 13 | `mmcli -L` | one modem: `/org/freedesktop/ModemManager1/Modem/0` **[obs]** |
| 14 | `mmcli -m 0` / `-m 0 -K` | registered, LTE, signal 63%, `lock: sim-pin2`; `modem.generic.sim = /…/SIM/0`; **`primary-sim-slot: --`, `sim-slots: --`**; IMEI present (masked here) **[obs]** |

## Observations vs inference

### 1. Level-0 message enumeration is IMPOSSIBLE on this firmware

The whole "which messages does the firmware implement" test (UIM/NAS/DMS
Get Supported Messages) is **answered with an error** on every service:

- UIM Get Supported Messages → **error 71 `InvalidQmiCommand`**
- NAS Get Supported Messages → **error 71 `InvalidQmiCommand`**
- DMS Get Supported Messages → **error 94 `NotSupported`**

**[inf]** So we cannot enumerate the implemented message set by asking. The
original level-0 test in `scripts/modem-probe.sh` ("does `uim-get-supported-messages`
contain 0x0046?") is therefore **unanswerable on this modem**. The behavioural
evidence is the only reliable probe: each candidate message is issued once and
the result is observed. That is what was done — see #2, #5, #6.

### 2. Get Slot Status (0x0046) is refused — definitive

`--uim-get-slot-status` → **QMI protocol error 94 `NotSupported`** (reproduced
this run, same as the 2026-12-29 record). **[inf]** Regardless of why the
firmware rejects it (the message set is not enumerable, so no table to check),
the behaviour is unambiguous: ModemManager's multi-SIM enumerator cannot use it
on this modem. This is the root of the single-SIM fallback (see #6).

### 3. Get Card Status is the working enumeration message

`--uim-get-card-status` → both slots, both cards `present`, both USIM
applications present. **[obs]** This message is supported and is the one a
host-side multi-SIM backend must build on. Note slot 2's USIM reports
`detected` (not `ready`) and slot 1 reports `ready`: only the provisioned
slot is `ready`. **[inf]** "Ready" tracks whether the host has opened the app
(provisioning), not whether the card is electrically present.

### 4. Only ONE provisioning session exists right now

Card status shows `Primary GW: slot '1'` and **`Secondary GW: session doesn't
exist`**. **[obs]** So today the modem is in a **single-active** state: exactly
one GW session, pointing at slot 1. This is consistent with the active-SIM
switch already proven via UIM Change Provisioning Session (0x0038) — the
"two SIMs, one active at a time" mode.

**[inf]** Whether the firmware can hold a *second* (Secondary GW) session
concurrently — true dual standby, both SIMs registered on two networks — is
**not proven by this run** and is a **write-side question** (creating a second
session). This is the level-1 black-box question; it must be answered against
stock Android's RIL, never by guessing here. The standard MBIM note applies:
even in dual standby, a single-radio modem can only carry traffic on one
executor at a time; Android behaves the same way on this class of device.

### 5. PDC config: ROW_Commercial (active), NOT a SIM-count switch

25 software configs; the active one is **ROW_Commercial** (generic
Global/ROW commercial config, version 0x801080C, 46988 bytes). The other 24
are carrier/region feature configs (Greece, Chile, Taiwan, Singapore, HK,
Thailand, …), all Inactive.

**[inf]** PDC configs on this modem are *feature/region* profiles (VoLTE,
band, network-feature enablement), not SIM-count switches. There is **no
evidence the modem is "configured single-SIM"** — the number of usable SIMs is
driven by the UIM service and by how many provisioning sessions the host
creates, not by the selected PDC config. Changing PDC config will NOT make
ModemManager see two SIMs (its enumerator is Get Slot Status, see #2). This
answers the old open question ("may be configured single-SIM") with: no, the
state is single-active because only one session is provisioned, and PDC is not
the lever.

### 6. Why ModemManager falls back to single-SIM (recap, now confirmed)

`mm_shared_qmi_load_sim_slots` (`mm-shared-qmi.c`) enumerates slots with
**UIM Get Slot Status (0x0046)**. On QMI error 94 it returns
`MM_CORE_ERROR_UNSUPPORTED`; MM then falls back to its single-SIM path, which
parses Get Card Status but keeps only the primary-GW card (upstream comment in
`mm-modem-helpers-qmi.c`: "We don't really support Dual Sim Dual Standby yet").
Result, reproduced here: `sim-slots: --`, `primary-sim-slot: --`, one SIM.

**[inf]** This is a firmware/MM interaction, not a configuration error. It is
also not fixed by a newer MM: every MM version drives multi-SIM through Get
Slot Status. **No firmware patch is possible** (authenticated blob), so the
second SIM can only be surfaced by a host-side backend that reads Get Card
Status (recommendation below).

### 7. DMS Multi SIM Capability: NOT queried (tooling gap, not a firmware answer)

`--dms-get-multisim-capability` is not a qmicli 1.39.1 option (message added to
libqmi later), and DMS Get Supported Messages is refused (#1), so the firmware's
multi-SIM capability value is **unknown**. The capability is not needed to
proceed: the behaviour (both slots visible, switchable active SIM) is what
matters, and that is established by #3–#5.

## Recommended backend: enumerate from Get Card Status, one subscription per SIM

**Goal:** surface both SIMs and track one subscription per SIM, on a modem whose
firmware rejects the only enumeration message ModemManager knows.

Design (contained, no ModemManager patch, no firmware change, reversible):

1. **Source of truth = `qmicli --uim-get-card-status`** (both slots, app state)
   plus `--nas-get-serving-system` (current registration) plus the provisioning
   session from the same card-status response. All are messages this firmware
   answers.
2. **Read-only helper `wayne-sim-status.sh`** (added this run,
   `devices/xiaomi-wayne/tools/wayne-sim-status.sh`): emits a per-slot
   inventory in human or JSON form —
   `slots: [{slot, card_state, apps:[{n,type,state}]}]`, `primary_gw_slot`,
   `secondary_gw_slot`, `registration`. Runs exactly two qmicli reads, masks
   15–20-digit runs, exits non-zero on QMI refusal. **Verified live on the
   phone** (2026-12-30): both slots, slot 1 USIM ready + active, slot 2 USIM +
   ISIM detected.
3. **Mapping to subscriptions:** one subscription object per slot whose USIM is
   present. The *active* subscription = where the primary-GW session points.
   Switching = existing `wayne-sim-switch` (UIM Change Provisioning Session
   0x0038), which is already live-verified. Nothing else writes to the modem.
4. **Where it plugs in:** the cheip shell's SIM UI already has a sim-slots loop
   (`shell/src/system.rs`, wired to `wayne-sim-switch` via `/usr/libexec/cheip/`).
   The new backend feeds that loop the per-slot inventory from
   `wayne-sim-status --json` instead of MM's `SimSlots` (which is empty).
   Minimal change: a poller/`busy_then` that reads the helper's JSON and renders
   one row per slot; an optional `wayne-simd` (2 s poll, inotify on QRTR) can
   emit a DBus/JSON status file so the UI refreshes without a manual trigger.
5. **What would need a shell change** (no MM change, no kernel change):
   - the shell's SIM screen must enumerate from the helper, not from MM;
   - the status bar can show both cards, but signal bars stay per-active-slot
     (the firmware reports no per-slot radio state) — cosmetic, unchanged.
   - A ModemManager patch is possible in principle (a card-status fallback for
     `load_sim_slots`) but is **not recommended**: it is upstream-hostile, and
     the single-SIM fallback path it would touch is the one MM is documented to
     keep. The helper keeps MM untouched and is trivially reversible.

**Achievable today:** Android-like "use this SIM for calls/data" (live via
`wayne-sim-switch`), plus a read-only per-slot inventory (`wayne-sim-status`).
**Not achievable:** simultaneous dual standby on two networks (unproven
write-side; firmware/MM path limited), per-slot independent signal bars
(firmware reports none).

## What is still unknown (level-1, write-side, out of scope here)

- Can this firmware be driven to a **second concurrent provisioning session**
  (true dual standby)? Requires capturing stock Android's RIL QMI sequence on
  this exact phone (level-1 black-box capture), then optionally replaying it
  (level-2) with `modemst1/2` backed up first. Not attempted: every such step is
  a write to modem state, forbidden by the read-only mandate.
- Firmware's DMS Multi SIM Capability value (tooling gap, #7).

## Artifacts

- New read-only helper: `devices/xiaomi-wayne/tools/wayne-sim-status.sh`
  (verified live: human + JSON modes both correct on the phone).
- Prior switch helper unchanged: `pmaports/device-xiaomi-wayne/wayne-sim-switch`.
- All probe commands above are reproducible with `qmicli -d qrtr://0 <op>`.
