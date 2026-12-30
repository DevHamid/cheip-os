# USB-C port, charging and data (wayne / Mi 6X)

Scope: CHECKLIST tile 7 - USB/mains supply, Type-C role, UDC; charging and data
in **both cable orientations**, compared with the Android baseline.

Status: the kernel side is settled and explained below. The only open item is
the per-orientation human test, which needs the handset plugged in twice; the
device was not attached to the PC when the audit was written (2026-12-25).

Labels: **OBSERVED** = a line read on the phone or on the PC that talks to it.
**INFERENCE** = the mechanism believed to explain it, not yet proven by an A/B.

## 1. What the port actually is

Tree: `DevHamid/linux-sdm660` at `1c243445d` (kernel 7.2.15); wayne's board file
is jasmine's plus three deltas (`kernel/0001-arm64-dts-qcom-Add-Xiaomi-Mi-6X-wayne.patch`),
so everything below applies to both boards.

- **Controller**: `usb3: usb@a8f8800` (`qcom,sdm660-dwc3`, `sdm630.dtsi:1236`)
  with the dwc3 core at `usb@a800000` (`sdm630.dtsi:1272`).
- **USB2 only on this board**: `sdm630.dtsi:1282` gives both PHYs, but jasmine
  overrides `phys = <&qusb2phy0>` and `maximum-speed = "high-speed"`
  (`sdm660-xiaomi-jasmine.dts:838-845`), and the SuperSpeed PHY stays
  `status = "disabled"` (`sdm630.dtsi:1288`, `:1311`). There is no SS pair, so
  the cable's SuperSpeed rows are not used at all.
- **Data role**: `dr_mode = "peripheral"` plus an extcon built from one GPIO -
  `extcon_usb` with `id-gpios = <&tlmm 58 GPIO_ACTIVE_HIGH>`
  (`sdm660-xiaomi-jasmine.dts:125-127`), wired in at `:844`. The board comment
  above that node is explicit: *"Until we hook up type-c detection, we have to
  stick with this. But it works."*
- **Charger / CC detection**: PM660 SMB2 at `pm660.dtsi:77-90`
  (`qcom,pm660-charger`, interrupts `usb-plugin`, `usbin-icl-change`,
  `chg-state-change`), driver `drivers/power/supply/qcom_smbx.c`. It owns the
  Type-C CC comparators (`UFP_TYPEC_*`/`DFP_TYPEC_*` register fields,
  `qcom_smbx.c:141-190`) and the resulting cable type is what userspace sees as
  `POWER_SUPPLY_USB_TYPE` (`qcom_smbx.c:419`, `:472-505`). The power supply is
  named `<model>-charger` (`qcom_smbx.c:1092-1098`, compatibles at `:1213-1214`),
  i.e. **`/sys/class/power_supply/pm660-charger`** on this board.

## 2. Why `/sys/class/typec` is empty (and what to read instead)

**OBSERVED (phone, 2026-12-27, `7.2.15-sdm660`, `/proc/config.gz`)**: the config
is not the gap — `CONFIG_TYPEC=y`, `CONFIG_TYPEC_TCPM=y` and
`CONFIG_TYPEC_QCOM_PMIC=y` are all set, and the platform driver
`/sys/bus/platform/drivers/qcom,pmic-typec` is registered. Its match table at
`drivers/usb/typec/tcpm/qcom/qcom_pmic_typec.c:148-149` accepts only
`qcom,pm8150b-typec` and `qcom,pmi632-typec`, so it never binds on PM660; the DT
has no `typec` node either (`pm660.dtsi:77-96` is just `charger@1000`,
`compatible = "qcom,pm660-charger"`, driven by `qcom_smbx`). `/sys/class/typec`
stays empty (`charge.typec  WARN  no typec class`, parity run1
`research/parity/run1/results.tsv`), and no node under `/proc/device-tree` has
the string `typec`.

That is a kernel-driver blocker, not a config or DT toggle: mainline 7.2.15 has
no PM660 port controller (the PM8150B port resource at
`qcom_pmic_typec_port.c:787` uses a different register block than PM660's SMB2
CC registers, `qcom_smbx.c:139-190`). Upstream work exists but is not merged: an
RFC series ("Qualcomm Type-C support for 1st generation", David Heidelberg,
2026-09-26, 12 patches adding a gen1 port driver) was still under review on
2026-12-20, and `sdm660-mainline/linux` has a draft PR #214
(`alexeymin/7.2-pm660-typec-usbpd`) porting PM660 support.

Read these instead, all in one snapshot with
`sh tools/probe-usb-port.sh <tag>`:

| Question | File |
|---|---|
| mains present, and what the port negotiated | `/sys/class/power_supply/pm660-charger/{online,status,usb_type,current_max,current_now,voltage_now}` |
| pack side (for mA-in vs mA-out) | `/sys/class/power_supply/battery/{capacity,current_now,voltage_now,temp}` |
| gadget bound and enumerated | `/sys/class/udc/a800000.usb/{state,current_speed,maximum_speed}` |
| what the host sees | `/sys/kernel/config/usb_gadget/*/UDC`, `/sys/class/net/usb0/{carrier,statistics}` |
| kernel lines | `/var/log/cheip-kmsg.log` (`grep -iE 'smb|typec|dwc3|qusb2|extcon'`) |

## 3. What has already been observed

- **OBSERVED (phone, 2026-12-24)**: `charge.supply` PASS, `charge.online` PASS,
  `usb.udc` PASS (`udc: a800000.usb`), `charge.typec` WARN; charger online at
  3.66 V / -127 mA on the pack side (`PARITY-MATRIX.md`, tile 7).
- **OBSERVED (PC dmesg, 2026-12-25)**: the handset enumerated as
  `1d6b:0104`, `Product: Cheip OS`, `SerialNumber: cheip-735`, interfaces
  `cdc_acm` + `cdc_ether`; three plug events between 631173 s and 631195 s
  uptime, with a disconnect at 633133 s.
- **OBSERVED**: that enumeration ran at **full speed (12 Mbps)** -
  `not running at top speed; connect to a high speed hub` - because the phone
  hangs off a hub that itself enumerates at 12 M (`lsusb -t`: `Dev 026 ... Hub 12M`).
  Data works through it, but every measurement made over that link (SSH latency,
  transfer rate) is capped by the hub, not by the phone. **For the orientation
  test, plug the phone straight into a 480 Mbps port.**

Nothing above records *which* orientation the cable was in, which is exactly why
tile 7 is still at level A.

## 4. The per-orientation test (needs the owner)

Physical actions only the person holding the phone can do; the agent cannot plug
or flip a cable. One row per orientation, in this order:

1. **Unplugged** - `sh tools/probe-usb-port.sh unplugged`.
   Expect `online=0`, `usb_type` empty/Unknown, `udc ... state=not attached`
   (the configfs gadget stays bound), `usb0 carrier=0`.
2. **Orientation A** - plug into the PC (directly, no 12 Mbps hub).
   `sh tools/probe-usb-port.sh orient-A`, and on the PC
   `dmesg | grep -E 'idVendor=1d6b|cdc_ether' | tail -4; lsusb -d 1d6b:0104`.
3. **Unplug**, wait for the PC to log `USB disconnect`, then
   **Orientation B** (cable flipped 180 degrees, same port, same cable).
   `sh tools/probe-usb-port.sh orient-B` + the same two PC commands.
4. Put the numbers in the table below. A pass needs, **in each of A and B**:
   `online=1`; `usb_type` SDP (PC port) or DCP (mains charger); a non-zero
   `current_max` and a pack current that moves toward positive; `udc state=configured`;
   `usb0 carrier=1`; the PC lists `1d6b:0104`; and `ssh cheip@172.16.42.1` or
   `adb` still answers.

| | unplugged | orientation A | orientation B |
|---|---|---|---|
| `pm660-charger online` | | | |
| `usb_type` | | | |
| `current_max` / `current_now` (mA) | | | |
| `battery current_now` (mA) | | | |
| `udc state` / `current_speed` | | | |
| `usb0 carrier` | | | |
| PC sees `1d6b:0104` | | | |
| data path answers (ssh/adb) | | | |

Expected result (**INFERENCE**, from the topology in section 1): A and B are
identical. USB2 uses one D+/D- pair that is wired to the same pins in both
receptacle orientations, the data role comes from a single ID GPIO rather than
from CC, and the CC comparators that distinguish the two orientations only pick
the current budget (`usb_type`). A measurable difference between A and B would
therefore point at the cable/port contacts or at the charger's CC front end -
hardware, not kernel config.

## 5. Autonomy boundary

Reading any of the files above is L0. **Changing a current limit is L3**: any
`current_max` override, `charge_behaviour`/charge-limit write, or charger
register poke needs the downstream values plus explicit owner approval, and must
record mA in / mA out / capacity delta before and after. Nothing in this audit
wrote to the phone.
