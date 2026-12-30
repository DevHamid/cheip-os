# Wayne Bluetooth stable BD-address fix — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: use `superpowers:executing-plans` (or `subagent-driven-development`). Steps use `- [ ]`.

**Goal:** Give `hci0` a stable, unique, locally-administered Bluetooth Device Address on the Xiaomi Mi 6X (`wayne`) unit whose QCA WCN3990 NVM carries no factory BD address, so the address is identical every boot and `bluetoothctl scan` returns peers.

**Architecture:** The kernel already implements the whole mechanism: the `local-bd-address` firmware-node property on the `bluetooth` node is read by `hci_dev_get_bd_addr_from_property()` and programmed into the QCA controller through `qca_set_bdaddr()` during `hdev->setup`. We only have to put the property (and the QCA byte-order quirk) in the wayne DTS. This is race-free: no init ordering, no userspace daemon, no bluez config. Userspace address-setting (`btmgmt public-addr`) is *not* usable on a cold boot because `hdev->set_bdaddr` is only wired inside `qca_setup()` (first open), so `SET_PUBLIC_ADDRESS` returns `NOT_SUPPORTED` until the adapter has been powered once.

**Tech Stack:** Linux 7.2.15 `sdm660-mainline` (DevHamid/linux-sdm660), `drivers/bluetooth/hci_qca.c` + `btqca.c`, `net/bluetooth/hci_sync.c`, QCA WCN3990 over serdev on `blsp2_uart1` (`c1af000.serial`), bluez 5.88, pmaports `device-xiaomi-wayne`.

**Spec / evidence:**
- `devices/xiaomi-wayne/PROGRESS.md` — 2026-12-25 entry "Bluetooth: controller up, HCI socket layer oopses (t_28250a59)" (the prerequisite regression) and 2026-12-24 feature probe (BD Address `02:00:5D:5E:9C:D2`).
- `devices/xiaomi-wayne/README.md` (status: hci0 up, BT data path open), `devices/xiaomi-wayne/WIFI.md` (the analogous "invalid MAC address; choosing random" QMI problem).
- Kernel: `drivers/bluetooth/hci_qca.c` (`bdaddr_property_broken`, `set_bdaddr`), `drivers/bluetooth/btqca.c` (`qca_check_bdaddr`, `qca_set_bdaddr`, `EDL_TAG_ID_BD_ADDR`), `net/bluetooth/hci_sync.c` (`hci_dev_get_bd_addr_from_property`, `hci_dev_setup_sync`, `hci_dev_init_sync`), `net/bluetooth/mgmt.c` (`set_public_address`).
- Base board: `arch/arm64/boot/dts/qcom/sdm660-xiaomi-jasmine.dts` `&blsp2_uart1 { bluetooth { compatible = "qcom,wcn3990-bt"; max-speed = <3200000>; }; };` (no `local-bd-address`, no quirk). wayne includes jasmine unchanged, so the bluetooth node is identical today.

**Note:** `devices/xiaomi-wayne/BT.md` does **not** exist in this checkout (Bluetooth state lives in `PROGRESS.md`/`README.md`/`WIFI.md`). Task 6 creates it in the repo; this plan itself is written outside the shared checkout at the path above.

## Global Constraints

- Never modify the shared checkout `/opt/data/cheip-os` from this planning task; executor edits happen in the isolated worktree / kernel tree.
- Phone writes are pinned to identity: `fastboot getvar product` → `wayne`, `adb shell getprop ro.product.device` → `wayne`, serial `884402d`. `userdata` (p64) is never written; `boot` = p58, `system` = p61.
- Kernel changes go through the CI build of the `sdm660-mainline` tree (see `wayne-rom-build-flash` / `android-kernel-ci`); never hand-flash a p58/p61 pair that was not produced by one CI run.
- The BD address must be **locally administered** (first octet `0x02`, U/L bit set, I/G bit clear) and never all-zero — the kernel rejects `00:00:00:00:00:00`.
- Do not reuse the placeholder `02:00:5D:5E:9C:D2` (it is not a real per-unit value).

## Review Focus

- **Cold boot / first-open ordering.** The property is only applied on the first `hdev->setup`; if anything powers the adapter before the DTB change is in place, verify the address actually changed rather than trusting `bluetoothctl show`.
- **Byte order.** `qcom,local-bd-address-broken` makes the driver `baswap()` the property, so the DTS array is written in *printed* order. If `hciconfig -a` prints the reverse, the quirk/value pairing is wrong — the test in Task 4 pins it.
- **Quirk latch.** `USE_BDADDR_PROPERTY` is only set when the controller's `READ_BD_ADDR` equals the NVM `EDL_TAG_ID_BD_ADDR` (or both are zero). If they differ, the property is silently ignored — Task 1's probe is the gate.
- **Image incoherence.** On the current image every HCI socket open oopses (`bt_sock_alloc` NULL deref) because the boot kernel and `/lib/modules` are from different CI runs; the address fix cannot be observed until that is resolved — Task 0 is the hard prerequisite.
- **Persistence across reboot and power cycle**, not just the first boot.

---

### Task 0: Restore a coherent boot+rootfs pair (hard prerequisite)

**Why:** PROGRESS.md `t_28250a59`: `hciconfig`/`btmgmt`/`bluetoothd` all segfault with `Oops ... bt_sock_alloc+0x90/0x144` because the 2026-12-24 boot kernel (port-images run 51677927038) was paired with the 2026-12-22 rootfs modules (`CONFIG_MODVERSIONS` unset, same `7.2.15-sdm660` localversion, so stale modules load silently). Until this is fixed, `hci0` cannot be read and no BD-address change can be validated.

**Files:** none (device state only).

- [ ] **Step 1: Confirm the mismatch.** On `wayne` (`uname -v` shows `#3-xiaomi-wayne SMP PREEMPT Thu Dec 24 22:59:32 UTC 2026`), run `sudo hciconfig -a; echo rc=$?`. Expected today: `Segmentation fault`, `rc=139`, and `dmesg | grep -i 'bt_sock_alloc\|Oops'` shows the NULL deref at `0x180`.
- [ ] **Step 2: Flash one coherent pair.** Either flash `boot` (p58) + `system` (p61) from the **same** CI run that matches the installed rootfs, or install `/lib/modules` from the boot image's run. Use `wayne-rom-build-flash` (identity checks, backup of p58). Do not write `userdata`.
- [ ] **Step 3: Prove HCI sockets work.** `sudo hciconfig -a` prints the adapter (no segfault, rc 0), `sudo btmgmt info` prints `hci0`, `bluetoothctl show` prints a `Controller` block. Record the printed `BD Address` (expected placeholder `02:00:5D:5E:9C:D2`).

### Task 1: Probe the controller/NVM — confirm the DT property will be honoured

**Why:** `qca_check_bdaddr()` (drivers/bluetooth/btqca.c) sets `HCI_QUIRK_USE_BDADDR_PROPERTY` only if the controller's `READ_BD_ADDR` equals `config.bdaddr`, which is the `EDL_TAG_ID_BD_ADDR` (tag `2`, 6 bytes) TLV in `crnv21.bin`. If this unit's NVM has no tag 2 (config.bdaddr = 0) the quirk is set only when the controller also reads back zero. The probe decides whether Task 2 works or the fallback is needed.

**Files:** read-only probe; write findings to `/opt/data/plans/wayne-bt-probe.txt`.

- [ ] **Step 1: Read the reported address.** On device: `sudo hciconfig -a | grep -i 'BD Address'` and `sudo btmgmt info | grep -i addr`. Record both.
- [ ] **Step 2: Read the NVM the kernel loads.** The file is `qca/crnv21.bin`, served from the phone's `bluetooth` partition by `msm-firmware-loader`. Dump it (`sudo dd if=/dev/disk/by-partlabel/bluetooth ...` to a tmpfs file, or read the staged copy under `/lib/firmware/qca/` if the loader materialises it) and scan for TLV type `2` carrying a 6-byte `EDL_TAG_ID_BD_ADDR`. `xxd` the 6 bytes and compare (accounting for byte order) to Step 1.
- [ ] **Step 3: Decide.** 
  - Reported == NVM tag-2 (or both zero) → `USE_BDADDR_PROPERTY` will latch → **Task 2 applies**.
  - Reported is a non-zero value that differs from NVM tag-2 → the controller is treated as already configured; the DT property will be ignored. Stop and escalate: patch `crnv21.bin`'s tag-2 to the per-unit value (separate card) or use the Task 5 rc path with the power-cycle dance. Record which branch was taken.

### Task 2: Add `local-bd-address` (+ QCA byte-order quirk) to the wayne DTS

**Files:**
- Modify: `devices/xiaomi-wayne/kernel/0001-arm64-dts-qcom-Add-Xiaomi-Mi-6X-wayne.patch` (the `sdm660-xiaomi-wayne.dts` hunk) — or edit the DTS in the kernel tree and regenerate the patch.
- The DTS source: `arch/arm64/boot/dts/qcom/sdm660-xiaomi-wayne.dts` in DevHamid/linux-sdm660.

**Interfaces:**
- Consumes: the per-unit address computed from the SoC serial (Step 1).
- Produces: a `bluetooth` node carrying `local-bd-address` and `qcom,local-bd-address-broken`.

- [ ] **Step 1: Compute the per-unit address** (run on the coherent device, Task 0). Locally-administered unicast `02:xx:xx:xx:xx:xx`; 5 low bytes from a hash of the SoC serial so it is unique and stable:
```sh
seed=$(cat /sys/devices/soc0/serial_number 2>/dev/null \
       || cat /sys/block/mmcblk0/device/serial 2>/dev/null \
       || tr -d '\0' </proc/device-tree/serial-number)
d=$(printf 'wayne-bt:%s' "$seed" | sha256sum | cut -d' ' -f1)
printf '02:%s:%s:%s:%s:%s\n' "${d:0:2}" "${d:2:2}" "${d:4:2}" "${d:6:2}" "${d:8:2}"
```
Record the output (e.g. `02:1a:2b:3c:4d:5e`). This is the value that goes in the DTS for this unit. For a multi-unit image, make it a CI build argument (one DTB per unit) — the DTS cannot be per-unit from a single build.
- [ ] **Step 2: Add the override** to `sdm660-xiaomi-wayne.dts` (append after the existing `&wifi` block). Write the 6 bytes in **printed order** and set the broken quirk so `qca_set_bdaddr` ends up sending them unchanged:
```dts
&blsp2_uart1 {
	bluetooth {
		/* Unit-assigned, locally administered (U/L bit set). */
		local-bd-address = [ 02 1a 2b 3c 4d 5e ];
		/* QCA stores the property big-endian; swap before programming. */
		qcom,local-bd-address-broken;
	};
};
```
- [ ] **Step 3: Confirm the base node has no conflicting property.** `grep -n 'local-bd-address\|local-bd-address-broken' arch/arm64/boot/dts/qcom/sdm660-xiaomi-jasmine.dts` → must be empty (it is today). The wayne override merges into the jasmine `bluetooth` node.
- [ ] **Step 4: Build.** Push the kernel patch through the port CI (`port-images.yml` / the `sdm660-mainline` build). Confirm the produced `Image.gz-dtb` contains the property: `dtc -I dtb -O dts <dtb> | grep -A3 bluetooth` shows `local-bd-address = [02 1a 2b 3c 4d 5e]` and `qcom,local-bd-address-broken`.

### Task 3: Flash the coherent boot image

**Files:** none (device state).

- [ ] **Step 1: Backup** p58 with `wayne-boot-flash`/`wayne-rom-build-flash` (identity `wayne`, serial `884402d`).
- [ ] **Step 2: Flash** the `boot` image (p58) produced in Task 2 Step 4, together with the matching `system` (p61) from the same run. `userdata` untouched.
- [ ] **Step 3: Boot** and confirm `uname -v` matches the new build.

### Task 4: Verify the fix (pass gate)

**Files:** none.

- [ ] **Step 1: Address is the assigned one and not the placeholder.** `sudo hciconfig -a | grep -i 'BD Address'` and `sudo btmgmt info | grep -i addr` both print `02:1a:2b:3c:4d:5e`. If they print the byte-reversed value, fix the byte order (drop `qcom,local-bd-address-broken` and reverse the array, or vice-versa) and rebuild — do not proceed.
- [ ] **Step 2: Stable across reboots.** `reboot`; after boot read the address again — identical. Repeat once more (two reboots). Also `sudo bluetoothctl power off; sudo bluetoothctl power on` and re-read — identical.
- [ ] **Step 3: No HCI oops.** `dmesg | grep -iE 'Oops|bt_sock_alloc|BUG:'` is empty; `sudo hciconfig -a` returns rc 0.
- [ ] **Step 4: Scan works.** `sudo bluetoothctl --timeout 30 scan on` prints at least one `[NEW] Device XX:XX:... Name` for a real nearby peer, and `sudo bluetoothctl devices` lists it. `rfkill list bluetooth` shows not blocked.
- [ ] **Step 5: Persistence artifacts.** `/var/lib/bluetooth/02:1A:2B:3C:4D:5E/` exists (bluez storage keyed by the stable address).

### Task 5 (alternative, only if Task 1 chose it): per-unit rc/udev script

**Use only** when a single image must serve many units and per-unit DTBs are not acceptable. This path is strictly worse (cold-boot `hdev->set_bdaddr` is NULL until the first open, so `SET_PUBLIC_ADDRESS` returns `NOT_SUPPORTED`; it needs a power-on/off/public-addr/power-on dance and re-runs the ~25 s firmware download).

**Files:**
- Create: `devices/xiaomi-wayne/pmaports/device-xiaomi-wayne/wayne-bt-addr` (`/usr/libexec/cheip/wayne-bt-addr`)
- Create: `devices/xiaomi-wayne/pmaports/device-xiaomi-wayne/wayne-bt-addr.start` (`/etc/local.d/`) **and** an OpenRC `before bluetooth` service for the OpenRC image
- Modify: `device-xiaomi-wayne/APKBUILD` (`source=`, `sha512sums=`, `depends` += `bluez-btmgmt` for `btmgmt`, `package()` installs)

- [ ] **Step 1:** Script derives the address from `/sys/devices/soc0/serial_number` (same formula as Task 2 Step 1), persists it to `/var/lib/wayne/bt-addr` (write-once), then: `btmgmt power on; btmgmt power off; btmgmt public-addr "$addr"; btmgmt power on`. Ordered `before bluetooth` so `bluetoothd` starts after.
- [ ] **Step 2:** Same Task 4 pass gate.
- [ ] **Step 3:** Note in `BT.md` that the DT path is preferred and this exists only for fleets.

### Task 6: Document

- [ ] **Step 1:** Create `devices/xiaomi-wayne/BT.md` (it does not exist): controller path (`hci_qca` on `blsp2_uart1`), the no-factory-value root cause, the `local-bd-address` + `qcom,local-bd-address-broken` mechanism, the per-unit derivation, and the pass criteria.
- [ ] **Step 2:** Add dated entries to `devices/xiaomi-wayne/PROGRESS.md` (technical: dmesg lines, the address, run id) and `CHANGELOG.md` (plain language), per AGENTS.md.
- [ ] **Step 3:** Commit and push each verified step.

---

## Pass criteria (all must hold)

1. **Prerequisite:** `sudo hciconfig -a` exits 0 (no segfault) and `dmesg` shows no `bt_sock_alloc` oops — i.e. boot and `/lib/modules` are from one CI run.
2. `hciconfig -a` and `btmgmt info` report the **same** address `02:xx:xx:xx:xx:xx` (locally administered, U/L bit set, not `00:00:00:00:00:00`, not the placeholder `02:00:5D:5E:9C:D2`).
3. The address is **identical after two reboots and a `bluetoothctl power off/on` cycle**.
4. The address equals the value derived from `/sys/devices/soc0/serial_number` by the documented formula (recompute and compare) — i.e. per-unit, not shared.
5. `bluetoothctl show` lists the controller, `Powered: yes`; `bluetoothctl scan on` prints ≥1 `[NEW] Device …` within 30 s and `bluetoothctl devices` lists it.
6. `dmesg` shows no oops/BUG during boot and scan; `rfkill list bluetooth` not blocked.
7. `/var/lib/bluetooth/<ADDR>/` exists for the assigned address.
