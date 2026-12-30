# Dual-SIM (DSDS) root cause on the Xiaomi Mi 6X (wayne)

Status: root-caused and, at the UIM layer, resolved. The modem is genuinely
dual-SIM capable AND can hold TWO provisioning sessions at once (proven live
2026-12-30: `Secondary GW: slot '2'` created alongside the primary, both USIMs
`ready` — see `dsds-secondary-session-2026-12-30.md`). ModemManager still
exposes one SIM because the firmware rejects the only enumeration message MM
knows (UIM Get Slot Status, error 94); the fix is a userspace active-SIM switch
(proven) plus a boot-time self-heal hook, with a host-side backend (Option B in
the level-1 doc) to surface both SIMs. See the fix plan below.

## Observed (2026-12-29, cheip-os build, kernel 7.2.15-sdm660)

Both physical slots are populated and both USIM applications are READY:

```
$ qmicli -d qrtr://0 --uim-get-card-status
Provisioning applications:
	Primary GW:   slot '1', application '1'   <- active data/voice subscription
	Secondary GW: slot '2', application '1'
Slot [1]: Card state 'present'
	Application type:  'usim (2)'   Application state: 'ready'
	Application ID: A0:00:00:00:87:10:02:FF:62:F0:01:89:00:00:01:FF
	PIN1 state: 'disabled'   PIN2 state: 'enabled-not-verified'
Slot [2]: Card state 'present'
	Application type:  'usim (2)'   Application state: 'ready'
	Application ID: A0:00:00:00:87:10:02:FF:86:FF:FF:89:FF:FF:FF:FF
	PIN1 state: 'disabled'   PIN2 state: 'enabled-not-verified'
```

But ModemManager (1.25.95) exposes ONE SIM and reports no slots:

```
$ mmcli -m 0 -K
modem.generic.sim               : /org/freedesktop/ModemManager1/SIM/0
modem.generic.primary-sim-slot  : --
modem.generic.sim-slots         : --
modem.generic.unlock-required   : sim-pin2
modem.generic.state             : registered   (IND TELKOMSEL, LTE)
```

The modem is on the network (registered, PS attached, signal 65) — the single
exposed SIM works for data/voice. The second slot is only cosmetic today.

## Why ModemManager exposes one SIM

ModemManager's QMI multi-SIM path (`mm_shared_qmi_load_sim_slots` in
`mm-shared-qmi.c`) enumerates the slots with **UIM Get Slot Status (0x0046)**.
This modem answers that operation with QMI protocol error 94:

```
$ qmicli -d qrtr://0 --uim-get-slot-status
error: could not get slots status: QMI protocol error (94): 'NotSupported'
```

On `QMI_PROTOCOL_ERROR_NOT_SUPPORTED` (or DEVICE_UNSUPPORTED /
INVALID_QMI_COMMAND) `mm_shared_qmi_load_sim_slots` returns
`MM_CORE_ERROR_UNSUPPORTED`, so ModemManager falls back to its single-SIM
path, which parses Get Card Status but takes only the primary-GW card
(upstream comment in `mm-modem-helpers-qmi.c`: "We don't really support Dual
Sim Dual Standby yet"). Result: `SimSlots=[]`, `PrimarySimSlot=0`.

This is a **firmware limitation** (MPSS.AT.3.1 SDM660), not an MM bug and not
something a newer ModemManager fixes: every MM version drives the QMI
multi-SIM path through Get Slot Status, which this firmware rejects. Upgrading
ModemManager will not expose the second SIM.

### Level-0 probe (2026-12-30) confirms and narrows the cause

A full read-only probe was run on the live phone (kernel 7.2.15-sdm660,
qmicli 1.39.1, mmcli 1.25.95). Evidence:
`devices/xiaomi-wayne/research/dualsim-probe-2026-12-30.md`.

- **Message enumeration is impossible on this firmware.** `--uim-*` and
  `--nas-get-supported-messages` answer QMI error **71 `InvalidQmiCommand`**,
  `--dms-get-supported-messages` answers error **94 `NotSupported`**. The old
  "does supported-messages contain 0x0046?" test cannot be answered by asking;
  per-message behaviour is the only probe.
- **Get Slot Status is refused** (error 94, reproduced) — the behavioural
  answer stands: MM's enumerator cannot use it.
- **Get Card Status is the working enumeration message** — both slots present,
  both USIMs reported; slot 1 `ready`, slot 2 `detected`. Only the provisioned
  slot reports `ready`.
- **The modem is single-active today, not dual-provisioned**: card status shows
  `Primary GW: slot '1'`, `Secondary GW: session doesn't exist`. Exactly one
  GW session exists; the other card is present but not provisioned.
- **PDC is not the lever.** Active software config is **ROW_Commercial**
  (v0x801080C, 46988 B) — a generic region/feature profile, not a SIM-count
  config. No evidence the modem is "configured single-SIM"; the single-active
  state is the provisioning-session state. Changing PDC will not make MM see
  two SIMs.
- **DMS Multi SIM Capability value is unknown**: `--dms-get-multisim-capability`
  is not a qmicli 1.39.1 option and DMS Get Supported Messages is refused. Not
  needed to proceed — the behaviour is established by the messages above.
- **MM fallback confirmed live**: `modem.generic.sim = /…/SIM/0`,
  `primary-sim-slot: --`, `sim-slots: --`, registered LTE (XL Axiata 51011).

## What the modem DOES support: active-SIM switch

The firmware honours the separate **UIM Change Provisioning Session (0x0038)**
operation: activating the destination slot's USIM moves the primary-GW
(data + voice) subscription to that card. This is verified live on the SAME
modem/hardware (wayne-openwrt, 2026-12-07, both directions, read back each
time, data reconnected, registered home, reversible, no reboot):

```
qmicli -d qrtr://0 --uim-change-provisioning-session \
    'session-type=primary-gw-provisioning,activate=yes,slot=1,aid=A0000000871002F230FF018907020000'
-> Successfully changed provisioning session
readback --uim-get-card-status -> Primary GW: slot '1', application '1'
```

So the achievable Android-like behaviour is a **switchable active SIM**: the
owner picks SIM1 or SIM2 for calls/SMS/data, and the modem registers the
chosen card. This is exactly how Android's "use this SIM for calls / data"
works on DSDS devices.

### And the firmware CAN hold TWO sessions (dual provisioning) — proven 2026-12-30

The level-1 write probe (`dsds-secondary-session-2026-12-30.md`) created a
**second** session concurrently with the primary:

```
qmicli -d qrtr://0 --uim-change-provisioning-session \
    'session-type=secondary-gw-provisioning,activate=yes,slot=2,aid=A0000000871002F230FF018907020000'
-> Successfully changed provisioning session
readback --uim-get-card-status -> Primary GW: slot '1'  AND  Secondary GW: slot '2'
slot 2 USIM state: 'detected' -> 'ready'
```

So the modem is **dual-provisioned** (both SIMs' USIM applications open/ready)
and the state is stable (still online/registered after 20 s and after an
idempotent primary re-assert; the phone was left in this DSDS state).
**[inf]** The firmware is NOT limited to one session; the earlier
single-active observation was the *host* having created only one session.
What is still NOT proven is whether the secondary SIM *registers on a second
network* (dual-standby camping): `--nas-get-serving-system` /
`--nas-get-system-info` report a single serving system on this firmware and
qmicli 1.39.1 exposes no per-subscription NAS query (§5 of the level-1 doc).
A boot-time hook now re-asserts both sessions (`wayne-modem-recover`, opt-in
secondary via `/var/lib/cheip/dsds-secondary`) so the DSDS state survives a
reboot.

## Why `unlock-required: sim-pin2`

Both cards report `PIN2 state: 'enabled-not-verified'`. In
`mm-broadband-modem-qmi.c` (get_enabled_facility_locks_via_get_card_status),
a PIN2 in `ENABLED_VERIFIED|ENABLED_NOT_VERIFIED|BLOCKED` sets the
`MM_MODEM_3GPP_FACILITY_FIXED_DIALING` lock, which ModemManager reports as
`unlock-required: sim-pin2`. This is a **card property** (the owner's cards
have PIN2 enabled but never verified), not a ModemManager misread and not a
dual-SIM blocker: the modem is registered, PS attached, calls/SMS/data work.
It only means "fixed dialling needs its PIN2". Harmless; disabling PIN2 on
the cards (a card operation, owner's choice) would clear it.

## Fix plan (staged)

No kernel change. The modem, QRTR, IPA and qmicli are already up. The fix is
userspace, ported from wayne-openwrt:

1. **`wayne-sim-switch`** device helper (`/usr/libexec/cheip/wayne-sim-switch`):
   - `status` / `can-switch` (read-only): which SIM is active, both slots.
   - `switch [N]`: drop the data bearer (NM `Mobile data`), run
     `qmicli --uim-change-provisioning-session 'session-type=primary-gw-provisioning,activate=yes,slot=N,aid=<AID>'`
     with the AID read live from Get Card Status, read the card status back to
     confirm the primary-GW moved, then re-establish data. Reversible, no
     reboot.
2. **`wayne-sim-status`** read-only inventory helper
   (`devices/xiaomi-wayne/tools/wayne-sim-status.sh`, verified live 2026-12-30):
   enumerates **both slots from UIM Get Card Status** (the message this firmware
   does answer) and reports, per slot, card state and USIM/ISIM app state plus
   which provisioning session (primary/secondary GW) points at which slot.
   Human or `--json`. This is the enumeration source a "one subscription per
   SIM" backend must use, because MM's `SimSlots` is empty on this modem.
3. **Device package** (`APKBUILD`): ship the helper to `/usr/libexec/cheip/`.
4. **Shell** (`shell/src/system.rs`, `shell/src/ctl_settings.rs`): a
   "Use SIM N for calls & data" action row under Settings > Network & internet
   > SIM on the present non-active slot, wired to the helper via `busy_then`;
   the status bar and SIM rows refresh through the existing sim-slots loop. The
   SIM screen should enumerate slots from `wayne-sim-status --json` instead of
   MM's `SimSlots` (empty), rendering one row per card; signal bars remain
   per-active-slot only (the firmware reports no per-slot radio state).
5. **`wayne-modem-recover`** (added 2026-12-30, `pmaports/device-xiaomi-wayne/`):
   boot-time self-heal hook (via `/etc/local.d/wayne-modem-recover.start`) that
   runs once the modem rproc is up and re-creates the primary-GW session if the
   firmware booted with it lost (the owner's "NO SIM CARD / NO REGISTRATION"
   symptom), restarts ModemManager if it is stuck, and optionally re-asserts the
   Secondary GW session (`/var/lib/cheip/dsds-secondary`) so the dual-provisioned
   DSDS state survives a reboot. One-shot per boot, logs to
   `/var/log/wayne-modem-recover.log`, no-op when healthy. See
   `dsds-secondary-session-2026-12-30.md` §6.

Staged patch: `cheip-os-work/duosim/duosim.patch` (applies cleanly to
origin/main; helper validated in simulation).

## Recommendation: achievable backend ("one subscription per SIM")

- **Enumeration**: a host-side backend that reads `--uim-get-card-status`
  (both slots, both USIMs) and models one subscription per present USIM. The
  active subscription is where the primary-GW session points; switching is the
  live `wayne-sim-switch` (0x0038). No ModemManager change and no kernel change
  required — MM keeps handling the primary SIM for data/voice, the helper
  layers the second SIM on top (see `dualsim-probe-2026-12-30.md`, section
  "Recommended backend").
- **A ModemManager patch** (a card-status fallback in
  `mm_shared_qmi_load_sim_slots`) is theoretically possible but **not
  recommended**: it is upstream-hostile and touches the single-SIM fallback
  path MM is documented to keep. The helper is contained and reversible.
- **Achievable**: Android-like "use this SIM for calls/data" (live), a per-slot
  inventory (new helper), and **dual provisioning** (both GW sessions, proven
  2026-12-30). **Not achievable / unproven**: simultaneous dual standby with two
  live *network registrations* (the modem holds both sessions but reports one
  serving system; per-subscription registration is not queryable here),
  per-slot signal bars (firmware reports none).

## Upstream-blocked / not achievable now

- Exposing BOTH SIMs simultaneously as ModemManager objects (true `SimSlots`
  with two live SIMs): blocked by the firmware rejecting Get Slot Status (94),
  which is the only enumeration message MM's QMI multi-SIM path knows. A
  Get-Card-Status fallback is possible in principle (design: the level-1 doc,
  §8 Option A) but is upstream-hostile; the host-side backend (Option B) is
  recommended instead.
- **Simultaneous dual-standby registration on two networks**: the modem now
  holds two provisioning sessions (proven 2026-12-30), but a second *network
  registration* is NOT proven — `--nas-get-serving-system` /
  `--nas-get-system-info` report a single serving system, and qmicli 1.39.1 has
  no per-subscription NAS query. A stock-Android RIL capture (level-1
  black-box) is still the only way to answer it.
- The shell status bar showing the second slot's OWN signal bars: the firmware
  reports no per-slot radio state, so the second slot has no independent signal
  reading. Cosmetic only.

## Evidence

- `cheip-os-work/duosim/evidence/uim-get-card-status.txt`
- `cheip-os-work/duosim/evidence/uim-get-slot-status.txt`
- `cheip-os-work/duosim/evidence/uim-get-configuration.txt`
- `cheip-os-work/duosim/evidence/mmcli-version-and-sim.txt`
- `cheip-os-work/duosim/evidence/dms-nas-probes.txt`
- `cheip-os-work/duosim/evidence/wayne-openwrt-live-verified.txt` (on-device proof, same modem)
- `devices/xiaomi-wayne/research/dsds-secondary-session-2026-12-30.md` (level-1 write probe: second session created, dual provisioning proven)
