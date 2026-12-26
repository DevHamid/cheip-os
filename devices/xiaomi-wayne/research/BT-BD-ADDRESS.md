# hci0 BD address: no factory value exists on this unit

Status: **open, blocked on a value.** The controller runs on a default address and
the phone does not carry the factory one anywhere we can read. Nothing was written
to the phone.

Measured 2026-12-26 12:18 UTC on serial `884402d`, `uname -srm` =
`Linux 7.2.15-sdm660 aarch64`, `uname -v` =
`#3-xiaomi-wayne SMP PREEMPT Sun Dec 20 07:20:10 UTC 2026`, uptime 1:07.
`ip route get 172.16.42.1` answers `local` (not `via`), so this is the wayne handset
on the USB gadget, not the owner's ImmortalWrt unit.

```
hciconfig hci0  ->  Type: Primary  Bus: UART
                    BD Address: 02:00:5D:5E:9C:D2  ACL MTU: 1024:7  SCO MTU: 60:8
                    UP RUNNING
rfkill          ->  hci0: Soft blocked: no, Hard blocked: no
```

`02:00:5D:5E:9C:D2` is not a Xiaomi OUI and the first octet is a
locally-administered bit (`0x02`), i.e. the wcn3990 is reporting the address it
holds when the host has not programmed one. This note records why it cannot be
replaced yet, and what would settle it.

## 1. Where the address was looked for, and what is actually there

| Store | What it is | Result |
|---|---|---|
| `persist` (`mmcblk1p53`, 32 MiB) | ext4 (magic `0x53ef` at offset 1080) | `/persist/bluetooth` **exists and is empty**; no ASCII MAC; no Xiaomi OUI in either byte order in the whole 32 MiB |
| `persistbak` (`mmcblk1p54`, 32 MiB) | backup copy | same, nothing |
| `bluetooth` (`mmcblk1p38`, 1 MiB) | FAT16, `/IMAGE` | only `APBTFW1{0,1}.TLV`, `APNV1{0,1}.BIN`, `CRBTFW{11,20,21}.TLV`, `CRNV{11,20,21}.BIN`; no Xiaomi OUI, no ASCII MAC, and the placeholder `02:00:5d:5e:9c:d2` does not occur in the partition at all |
| `cust` (18,999,808 B) | Xiaomi device config | no OUI hit, no ASCII MAC, no `wlan_mac`/`bt_mac`/`bd_addr` string |
| `fsg`, `modemst1`, `modemst2` (first 8 MiB each) | modem EFS / QCN | 18 / 10 / 20 OUI-shaped hits, but the intersection across all three partitions is **0** — those are random 3-byte coincidences, not a replicated NV item |
| `devinfo`, `misc`, `frp` | misc factory | nothing |
| `/etc` | userspace | no `bdaddr`/`bd_addr` key anywhere; `main.conf` (BlueZ 5.88) has no address option |
| device tree | `soc@0/serial@c1af000/bluetooth` | `compatible`, `max-speed`, `name`, `vddch0-supply`, `vddio-supply`, `vddrf-supply`, `vddxo-supply` — **no `local-bd-address`, no `nvmem-cells`** |
| nvmem | `/sys/bus/nvmem/devices/` | only `qfprom0`; no nvmem provider over `persist` or `bluetooth` |

Read method: the persist and bluetooth partitions are `root:disk 0660` and not
readable as `cheip`, so the ext4 tree and the FAT16 `/IMAGE` directory were walked
read-only from the raw block devices with a small Python parser (`SUDO_ASKPASS`
+ `sudo -A`), and every candidate partition was scanned for 60 Xiaomi OUIs in both
byte orders plus an ASCII-MAC regex.

The important negative: **`/persist/bluetooth` is empty and no partition on this
phone contains a Xiaomi-OUI address.** The usual Android home for the value
(`/persist/bluetooth/bdaddr.txt`, `.bt_nv.bin`) was never populated on this unit,
and the `bluetooth` partition holds generic QCA firmware/NV — the same blobs the
controller downloads every boot, which is why it keeps coming up with the default.

## 2. Which mechanism this image would use

The kernel is wired for a device-tree address, but the driver never opts in, so a
DT property alone would be dead on this image:

- `drivers/bluetooth/hci_qca.c:2076-2080` — for wcn399x, `hu->hdev->set_bdaddr = qca_set_bdaddr`.
- `drivers/bluetooth/btqca.c:1023` — `qca_set_bdaddr()` does `baswap()` and sends
  `EDL_WRITE_BD_ADDR_OPCODE` (`0xFC14`) with 6 bytes, i.e. the parameter bytes are
  the address **least-significant octet first**.
- `net/bluetooth/hci_sync.c:3747` — `hci_dev_get_bd_addr_from_property()` reads
  `local-bd-address` from the serdev firmware node (the `bluetooth` node).
- `net/bluetooth/hci_sync.c:5208-5216` — that read happens **only** inside
  `hci_test_quirk(hdev, HCI_QUIRK_USE_BDADDR_PROPERTY)`.
- `grep -n USE_BDADDR_PROPERTY drivers/bluetooth/hci_qca.c` → no match. The driver
  only handles the opposite knob, `qcom,local-bd-address-broken`
  (`hci_qca.c:2420`, quirk `HCI_QUIRK_BDADDR_PROPERTY_BROKEN`).

So the boot-time path needs two things, not one: the DT property **and** a
`hci_set_quirk(hdev, HCI_QUIRK_USE_BDADDR_PROPERTY)` in `qca_setup()`.

The second, no-reboot path is already in the tree: `hci_sync.c:5266-5276` programs
`hdev->public_addr` through `set_bdaddr` whenever `HCI_CONFIG` is set — that is the
MGMT "Set Public Address" flow. `btmgmt` is **not installed** on this image
(`hciconfig` and `hcitool` are; `btmgmt`, `bluetoothctl` are absent), so the flow
can only be driven today with a raw vendor command.

## 3. Ranked options

1. **DT property + driver quirk (boot-time, survives reboots, upstream shape).**
   Add `local-bd-address = [ .. 6 bytes .. ];` to the `bluetooth` node in
   `arch/arm64/boot/dts/qcom/sdm660-xiaomi-wayne.dts` and set
   `HCI_QUIRK_USE_BDADDR_PROPERTY` in `qca_setup()`. **Blocked: needs a real value**,
   and it can only be verified across a reboot.
2. **Runtime vendor write (no reboot).** `qca_set_bdaddr()`'s own command, driven by
   `hcitool`:
   `sudo hcitool cmd 0x3f 0x0014 <o5> <o4> <o3> <o2> <o1> <o0>` for a MAC
   `o0:o1:o2:o3:o4:o5` (byte order taken from the `baswap()` in `qca_set_bdaddr`).
   Verifiable immediately with `hciconfig hci0`, but **it is volatile**: nothing
   re-applies it at boot, and the NVM write path is not proven for wcn3990 here.
3. **Derive a stable locally-administered address** from a per-unit identifier
   (e.g. the eMMC CID or the modem serial) and label it as such. Honest and
   repeatable, but it is *not* the factory address — do not call it one.
4. **Read the controller's NVM for a stored address.** No documented read opcode
   exists in this driver: `drivers/bluetooth/btqca.h` defines `EDL_NVM_ACCESS_OPCODE`
   (`0xFC0B`, set-tag-2, ROME only) and `EDL_WRITE_BD_ADDR_OPCODE` (`0xFC14`). Both
   are writes; there is no read-bd-addr command to try, and inventing one risks the
   BT NVM.

## 4. The command that would settle it

Everything above says the value is absent, not merely hidden, so the question to
answer is "did this unit ever have one?". The single check that answers it is to
boot the stock MIUI image once and look at the directory Android would populate:

```
adb shell 'ls -la /persist/bluetooth; cat /persist/bluetooth/* 2>/dev/null'
```

If that prints a `bdaddr.txt`/`.bt_nv.bin`, its 6 bytes are the factory address and
option 1 is the fix. If it is empty there too — as it already is on this unit — then
no factory address exists for this handset, and option 3 is the only remaining
answer that is not a placeholder.

A cheaper corroboration that does not need a reboot: any second wayne unit that
still runs MIUI can be checked the same way and compared.

## 5. Resolution (2026-12-26): option 3, derived and applied at boot

Option 1 and 4 are closed - there is no factory value on this unit and the driver
exposes no read-bd-addr opcode. Option 3 is implemented:

`/usr/libexec/wayne-bt-addr.sh` derives six bytes from the eMMC serial
(`/sys/class/mmc_host/mmc1/mmc1:0001/serial`, `0x0884402d` here) plus the first two
bytes of `/etc/machine-id`, sets the locally-administered bit (`| 0x02`) and clears the
multicast bit, then applies the result with `btmgmt public-addr` (BlueZ 5.88, MGMT
`public-address` is in the controller's supported options). `/etc/local.d/wayne-bt-addr.start`
runs it at boot, because `/etc/init.d/local` is what actually executes on this image.

Measured on the phone:

```
hciconfig hci0            -> BD Address: 0A:84:40:2D:2B:75, UP RUNNING, errors:0
btmgmt -i 0 info          -> addr 0A:84:40:2D:2B:75, supported options: public-address
btmgmt -i 0 find          -> dev_found: B8:53:84:73:63:EA ... name Xiaomi Band 9 Active 63EA
```

Two things this deliberately does **not** do:

- it does not write the controller NVM (`EDL_WRITE_BD_ADDR_OPCODE`) - that path is
  unproven on wcn3990 and a failed write risks the BT firmware;
- it never presents the derived address as the factory one, in logs or docs.

The address is stable across boots because both inputs are persistent per unit, and it is
unique per handset rather than the model-wide `02:00:5D:5E:9C:D2`.

One bug found and fixed while verifying: `hciconfig` prints the address in upper case, so
a case-sensitive compare reported failure on a successful apply. The script now normalises
before comparing, and a disturbed address is corrected back (tested: set to `...2B:99`,
script restored `...2B:75`, rc=0).
