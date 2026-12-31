# Dual-SIM level-1 write probe — dual provisioning session, live wayne phone, 2026-12-30

Follow-up to `dualsim-probe-2026-12-30.md` (level-0, read-only) and the
root-cause note `DUAL-SIM-ROOTCAUSE.md`. This run is the **write-side** test the
level-0 doc left open: *can this firmware hold a SECOND (Secondary GW)
provisioning session concurrently with the primary — the prerequisite for DSDS?*

Label legend: **[obs]** = what qmicli/mmcli actually returned this run;
**[inf]** = interpretation from the observation plus prior evidence.

## 0. Prerequisite: modem partitions backed up FIRST

All four modem-state partitions were copied to `/home/cheip/modem-backup-2026-12-30/`
as root before any provisioning write, with md5sums:

| Partition | Device | Size | md5 |
|---|---|---|---|
| modemst1 | /dev/mmcblk1p46 | 8388608 | `c6aacbb9dedb09981ad68337356de6f9` |
| modemst2 | /dev/mmcblk1p47 | 8388608 | `230be9bef700a4f4819b8ebe4f899e19` |
| fsg | /dev/mmcblk1p45 | 8388608 | `c41a5468c681060219d71b2f98e11a18` |
| persist | /dev/mmcblk1p53 | 33554432 | `0437e877d7b31a4ff1c43baa0006d178` |

**[obs]** The phone RTC reads `1970-01-03` (unset), so the backup dir was
renamed to `modem-backup-2026-12-30` to carry the real date. **[inf]** The
RTC-not-set is a separate device issue (no RTC backup cell / no time sync yet),
not related to the modem.

## 1. Before: single-active (the level-0 state reproduced)

```
$ qmicli -d qrtr://0 --uim-get-card-status
Provisioning applications:
	Primary GW:   slot '1', application '1'
	Primary 1X:   session doesn't exist
	Secondary GW: session doesn't exist
	Secondary 1X: session doesn't exist
Slot [1]:  Card state 'present'; Application [1] usim state 'ready'
Slot [2]:  Card state 'present'; Application [1] usim state 'detected'
```

**[obs]** Reproduced the 2026-12-30 morning state: exactly one GW session
(primary, slot 1), slot 2 USIM only `detected` (present, not provisioned).

## 2. The write: create a SECOND (Secondary GW) provisioning session

```
$ qmicli -d qrtr://0 --uim-change-provisioning-session \
    'session-type=secondary-gw-provisioning,activate=yes,slot=2,aid=A0000000871002F230FF018907020000'
[qrtr://0] Successfully changed provisioning session
```

**[obs]** The firmware **accepted it** — no QMI error. AID is the slot-2 USIM
Application ID from Get Card Status (colons stripped). This is the first time a
second concurrent session has been created on this modem by us; the level-0 doc
listed it as an unanswered write-side question.

## 3. After: the modem holds BOTH sessions (dual-provisioned)

```
$ qmicli -d qrtr://0 --uim-get-card-status
Provisioning applications:
	Primary GW:   slot '1', application '1'
	Primary 1X:   session doesn't exist
	Secondary GW: slot '2', application '1'
	Secondary 1X: session doesn't exist
Slot [1]:  Application [1] usim state 'ready'
Slot [2]:  Application [1] usim state 'ready'    <- was 'detected'
           Application [2] isim state 'detected'
```

**[obs]** Both sessions are now held **concurrently**:
`Primary GW: slot '1'` **and** `Secondary GW: slot '2'`. The slot-2 USIM app
moved `detected -> ready` (and `Personalization state: unknown -> ready`,
`PIN1 state: not-initialized -> disabled`). **[inf]** "Ready" tracks whether the
host has opened/provisioned the app, so the secondary USIM is now provisioned —
the firmware genuinely supports **two provisioning sessions** (DSDS at the UIM
layer). The ISIM (app 2) stays `detected` — it is not affected by the GW session.

## 4. Stable afterwards (re-checked after 20 s and after an idempotent re-assert)

- `--uim-get-card-status`: Primary GW slot 1, Secondary GW slot 2, both USIMs
  `ready` — unchanged. **[obs]**
- `--nas-get-serving-system`: `registered`, CS attached, PS attached, LTE,
  MCC 510 / MNC 11 (XL Axiata), TAC 12602 — unchanged. **[obs]**
- `--dms-get-operating-mode`: `online`, HW restricted `no`. **[obs]**
- `mmcli -m 0 -K`: `state: registered`, `power-state: on`, operator `IND XL`. **[obs]**
- Re-asserting the primary on slot 1 (`session-type=primary-gw-provisioning,
  activate=yes, slot=1, aid=A0000000871002FF86FFFF89FFFFFFFF`) returned
  `Successfully changed provisioning session` and left both sessions intact —
  the same write the recovery hook performs is accepted and idempotent. **[obs]**

**[inf]** Creating the second session does **not** destabilise the modem: it
stays online and registered, the primary subscription is untouched, and the
recovery-hook write is accepted. **The phone was left in this dual-provisioned
state** (the DSDS state the owner wants).

## 5. What is still single: the SERVING SYSTEM and ModemManager

```
$ qmicli -d qrtr://0 --nas-get-serving-system
	Radio interfaces: '1'  [0]: 'lte'
	Current PLMN: MCC '510' MNC '11' (XL Axiata)
	3GPP cell ID: '33812228'
$ qmicli -d qrtr://0 --nas-get-system-info
	LTE service: Status 'available', Cell ID '33812228', MCC '510', MNC '11'
$ mmcli -m 0 -K
	modem.generic.sim               : /org/freedesktop/ModemManager1/SIM/0
	modem.generic.primary-sim-slot  : --
	modem.generic.sim-slots         : --
```

**[obs]** Despite two provisioning sessions, `--nas-get-serving-system` and
`--nas-get-system-info` each report **one** serving system (one radio interface,
one PLMN) and ModemManager still exposes **one** SIM (`sim-slots: --`).

**[inf]** Two separate facts, not one:
1. **Firmware / NAS**: the dual-GW state is real at the UIM layer, but the
   standard NAS messages report a single serving system (the primary/data
   executor). Whether the secondary SIM is simultaneously **camped on a second
   network** (true dual-standby registration) is **not observable** through
   `--nas-get-serving-system` / `--nas-get-system-info` on this firmware and
   qmicli 1.39.1. Answering it needs a per-subscription NAS query this toolchain
   does not expose, or a stock-Android RIL capture — still open.
2. **ModemManager**: it enumerates slots with **UIM Get Slot Status (0x0046)**,
   which this firmware answers with QMI error 94 `NotSupported`
   (`dualsim-probe-2026-12-30.md` §2). So even with the modem dual-provisioned,
   MM falls back to single-SIM and never builds a second `MMSim`. No MM version
   fixes this — the firmware rejects the only enumeration message MM's QMI
   multi-SIM path knows.

**[inf]** The owner's "It SHOULD DSDS" therefore has two halves, and this run
moved one of them: **the modem CAN hold two SIMs (dual provisioning: PROVEN)**;
**surfacing both to userspace (MM/backend) is a host-side change, still to do**.

## 6. The recovery-hook write path, validated

The boot-time self-heal hook (`devices/xiaomi-wayne/pmaports/device-xiaomi-wayne/wayne-modem-recover`)
re-creates the missing primary-GW session exactly as §4's idempotent re-assert:
the firmware accepts it and the state is preserved. Its ModemManager restart was
verified live:

- `rc-service modemmanager restart` is a **no-op** here: the OpenRC service
  reports `status: stopped` even while ModemManager runs (the daemon is
  **dbus-activated**, not supervised), and `restart` returns `[ ok ]` without
  changing the live pid. **[obs]**
- `pkill -x ModemManager` **works**: a fresh pid appears within ~2 s (dbus
  re-activates on the next client connect), re-probes the modem and returns to
  `state: registered`, operator `IND XL`, `sim-slots: --` unchanged, and the
  modem itself is untouched. **[obs]**

**[inf]** The hook uses the proven mechanism (`pkill` + dbus re-activation), not
`rc-service`, because the latter does not actually restart the daemon here.

## 7. Achievable vs. not, after this run

**Achievable now (host-side, no firmware change):**
- Dual provisioning (two GW sessions, both USIMs `ready`) — proven this run.
- Android-like "use this SIM for calls/data" — primary-GW switch, proven before
  and re-proven idempotently here (`wayne-sim-switch`).
- Boot-time self-heal of the primary session + MM restart (`wayne-modem-recover`).
- Optional boot-time re-assertion of the SECOND session, gated on
  `/var/lib/cheip/dsds-secondary` (off by default): the hook re-creates the
  Secondary GW session so the dual-provisioned state survives a reboot.

**Still open / unproven:**
- ModemManager or a backend exposing BOTH SIMs as separate objects (design in
  §8). Until then the second SIM is provisioned but invisible to MM.
- Whether the secondary SIM **registers on a second network** (dual-standby
  camping) — not observable via NAS Get Serving/System Info (§5).
- Per-slot signal bars: the firmware reports no per-slot radio state.

## 8. Design: how to expose BOTH SIMs (given the firmware can hold both)

### Option A — ModemManager patch (a Get-Card-Status fallback for load_sim_slots)

`mm_shared_qmi_load_sim_slots()` (mm-shared-qmi.c) is the single funnel: it
queries UIM Get Slot Status (0x0046); on QMI error 94 it returns
`MM_CORE_ERROR_UNSUPPORTED` and MM takes the single-SIM path, which parses
Get Card Status but keeps only the primary-GW card. The patch is a fallback
between those two:

1. In `load_sim_slots`, when Get Slot Status is unsupported, issue
   **UIM Get Card Status (0x0043)** instead (this firmware answers it).
2. Iterate the returned slots; for each slot whose USIM app is present, create
   one `MMSim` and bind it to that slot (the per-slot `MMSim` creation is the
   same code the successful Get-Slot-Status path already uses).
3. Set `primary_sim_slot` to the slot the primary-GW session points at (read
   from the same Get Card Status response), and let
   `mm_modem_set_current_sim`/`sim_slot` track the active one. The existing
   `set_primary_sim_slot` / `sim_slot` logic in `mm-broadband-modem-qmi.c`
   already consumes `sim_slots`; with the fallback populated it should work as
   written, because MM's QMI multi-SIM code is slot-driven once `sim_slots`
   is non-empty.
4. **Registration / operator per SIM**: the modem reports ONE serving system
   (§5), so the per-SIM 3GPP properties (operator, registration state) can only
   be read for the active (primary) SIM. The secondary SIM object would report
   "no registration" / unknown operator unless a per-subscription NAS query is
   added (not exposed by qmicli 1.39.1). Cosmetic and network-state limitation,
   not a blocker for enumerating the SIM.
5. **Data / roaming on the secondary**: MM's multi-SIM data path keys the
   default bearer off the primary SIM slot. Making the second SIM the data/voice
   SIM is exactly the **primary-GW switch** (`wayne-sim-switch`, 0x0038) — the
   firmware's own active-SIM mechanism. Simultaneous dual-active data is **not**
   a firmware feature here (`DMS Get Capabilities`: Data Service
   `non-simultaneous-cs-ps`; one serving system), so even with the patch the
   achievable behaviour is "pick which SIM is active", not "both active".

**Verdict on Option A**: technically plausible and contained to
`mm-shared-qmi.c` + the UIM client, but **upstream-hostile** (it touches the
single-SIM fallback MM is documented to keep) and only cosmetic for the second
SIM until a per-subscription NAS query exists. **Not recommended** as the first
step; Option B delivers the owner-visible value without touching MM.

### Option B — host-side backend (recommended, no ModemManager patch)

A small daemon (`wayne-simd`) polls `--uim-get-card-status` every ~2 s and
models **one subscription per present USIM**; it exposes a JSON status file (or a
DBus interface) with `slots:[{slot, card_state, usim_ready, aid, active}]` plus
the provisioning sessions. The shell's SIM screen renders one row per slot from
this (MM's `SimSlots` stays empty, which the shell already handles by falling
back to `wayne-sim-status`). "Use SIM N for calls & data" maps to the primary-GW
switch. The recovery hook's optional secondary re-assertion keeps the modem
dual-provisioned at boot. No firmware, MM, or kernel change; reversible; the
only write is the already-proven provisioning-session change.

## 9. Artifacts / what changed

- `devices/xiaomi-wayne/pmaports/device-xiaomi-wayne/wayne-modem-recover` (new):
  boot-time self-heal — re-creates the missing primary-GW session and restarts
  ModemManager if stuck; one-shot per boot, logs to
  `/var/log/wayne-modem-recover.log`, no-op when healthy, optional secondary
  re-assertion via `/var/lib/cheip/dsds-secondary`.
- `devices/xiaomi-wayne/pmaports/device-xiaomi-wayne/wayne-modem-recover.start`
  (new): `/etc/local.d` hook that runs it detached at boot.
- `devices/xiaomi-wayne/pmaports/device-xiaomi-wayne/wayne-sim-switch` (fixed):
  the awk program contained literal single quotes inside a single-quoted shell
  string (`/slot '/`), so the shell split it and busybox awk 1.38 failed with
  `awk: {: No such file or directory`. Now quote-free; verified live on the
  phone (`status` prints both slots/AIDs, `can-switch` = yes).
- `devices/xiaomi-wayne/pmaports/device-xiaomi-wayne/APKBUILD`: ships the new
  hook + start script; sha512sums refreshed.
- Modem partitions backed up: `/home/cheip/modem-backup-2026-12-30/` (md5s §0).

## 10. Open questions carried forward

- Does the secondary SIM actually **camp on a second network**? Needs a
  per-subscription registration query (qmicli 1.39.1 exposes none) or a stock
  RIL capture. Until proven, the claim is "dual-provisioned", not "dual
  standby with two live registrations".
- Will the dual-provisioned state **survive a reboot** without the marker? The
  recovery hook re-asserts it only when `/var/lib/cheip/dsds-secondary` exists
  (off by default). Not reboot-tested here (no reboot permitted this run).
