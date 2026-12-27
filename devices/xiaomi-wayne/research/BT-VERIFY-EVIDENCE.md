# BT verification-evidence plan (t_b3a212ce) — 2026-12-27

**Status: acceptance NOT MET / blocked** (offline source analysis; no fresh device capture).

## Commands (run on the phone, in this order)
1) Coherence precheck: `uname -v | tee run-<n>-uname.txt` and `stat -c '%y %n' /lib/modules/$(uname -r)`
2) Controller init: `sudo dmesg | grep -E 'Bluetooth: hci0' | tee run-<n>-dmesg-hci0.txt` (the card's `dmesg | grep -i hci_qca` is always empty — driver logs as `Bluetooth: hci0:`; grep both, record the miss)
3) BD address: `sudo hciconfig -a hci0 | tee run-<n>-hciconfig.txt`
4) Controller object: `bluetoothctl show | tee run-<n>-bluetoothctl-show.txt`
5) Scan: `timeout 30 bluetoothctl scan on 2>&1 | tee run-<n>-scan.txt`

## Pass criteria
1) PASS: `uname -v` build time inside the same CI run as `/lib/modules/$(uname -r)` mtime (kernel newer than rootfs was the observed oops cause).
2) PASS: lines include `setting up wcn399x`, `QCA SOC Version 0x40020140`, `Downloading qca/crbtfw21.tlv`, `Downloading qca/crnv21.bin`, `QCA setup on UART is completed`.
3) PASS: `BD Address: XX:XX:XX:XX:XX:XX` present, `UP RUNNING`, OUI NOT `02:00:5D:5E:9C:D2` (wcn3990 default with locally-administered bit — not a factory address).
4) PASS: `Controller XX:... Powered: yes` matching step 3.
5) PASS: >=1 `[NEW] Device ...` within 30s plus `Discovery started`.

## Current verdict (source-proven, no fresh capture)
- hci0 BD address is the **default `02:00:5D:5E:9C:D2`** — not a factory address.
- `hciconfig -a` **segfaults rc=139** with a `bt_sock_alloc+0x90` oops; `bluetoothctl show`/`scan` return nothing.
- BT-BD-ADDRESS.md §1 shows **no factory BD address exists** on this unit (/persist/bluetooth empty, no Xiaomi OUI on any partition).
- Steps 1–2 pass on a coherent image; **steps 3–5 cannot pass** until (a) image incoherence (coherent boot+rootfs flash, t_f6c8ccee) and (b) the BD-address decision (DT `local-bd-address` + `HCI_QUIRK_USE_BDADDR_PROPERTY`, or a derived per-unit address) both land.

(From the completed worker deleg_2068075d task-5.)
