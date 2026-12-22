# Wi-Fi (WCN3990) — which board file this phone uses

**State: identified offline, not yet observed on hardware.** No phone is attached
to the bridge during this run (SSH to the PC at `100.86.22.114` times out), so
every claim below comes from the kernel at tag `v7.2.15-sdm660`, from the shipped
firmware packages, or from a named third-party hardware report. The one value
only the phone can supply is in §4, together with the exact dmesg line that
prints it.

## 1. The driver side is already right

- The node is enabled by the Mi A2 DTS that wayne includes:
  `arch/arm64/boot/dts/qcom/sdm660-xiaomi-jasmine.dts:851-858` (`&wifi`, four
  rails, `status = "okay"`); wayne adds only the second 3.3 V input, in
  `kernel/0001-arm64-dts-qcom-Add-Xiaomi-Mi-6X-wayne.patch:55-57`.
- `ath10k_snoc` is built: `linux-postmarketos-qcom-sdm660-7.2.15-r2.apk`
  contains `usr/lib/modules/7.2.15-sdm660/kernel/drivers/net/wireless/ath/ath10k/ath10k_snoc.ko.zst`
  (with `ath10k_core`, `ath`, `cfg80211`, `mac80211`).
- The firmware directory is fixed in code, not by the DTS: `hw.h:125`
  `#define WCN3990_HW_1_0_FW_DIR ATH10K_FW_DIR "/WCN3990/hw1.0"`, assigned to the
  chip at `snoc.c:871`.

## 2. What the port installs is not "jasmine's BDF"

`firmware-xiaomi-jasmine_sprout-2-r0` installs
`usr/lib/firmware/ath10k/WCN3990/hw1.0/board-2.bin` — 480048 bytes, sha256
`549f68bdc66440975c0578059e02bb56cf4466cc2dcd7a5c966e41aaef860a84`,
byte-identical to the blob in
`gitlab.com/m.01001101.01010110/firmware-xiaomi-jasmine_sprout`. Decoded with
`ath10k-bdencoder -e` (qca/qca-swiss-army-knife), it holds **25 images — one per
QMI board id — and nothing device-specific**:

```
bus=snoc,qmi-board-id= 4 7 9 a b d e f 14 30 31 32 33 34 35 36 37
                       102 104 105 106 107 108 109 ff
```

All 25 are 19152-byte WCN3990 hw1.0 images (`0x04040001`, length field
`0x4AD0`). None carries a `qmi-chip-id` and none carries a `variant=` name.

So the container is the generic QCA calibration package. "Reusing the Mi A2's
BDF" cannot be wrong in the way the feature table feared: there is no
jasmine-specific image inside it to reuse.

## 3. `c2-00369` and `c2-00811` are firmware releases, not board ids

They are the tail of the WLAN DSP build string, the `wlan` entry of
`/data/vendor/radio/ver_info.txt` on an SDM660 Xiaomi, e.g.
`"wlan": "WLAN.HL.1.0.1.c2-00369-QCAHLSWMTPLZ-1"` (xdaforums.com, thread
3831592, page 6). The Sonim XP8 (sdm630, same WCN3990) field table
(kerryhatcher.com/xp8/wireless) reports the same shape: firmware version
`WLAN.HL.1.0.1.c2-01187`, and **board id `0xff`**, "not programmed".

The board id is a different field entirely and it is not in the file tree at
all — the WLAN DSP reports it over QMI. Likewise the device-side `bdwlan.*`
copies (when a stock ROM has them) are not read by `ath10k`: it only ever opens
`ath10k/WCN3990/hw1.0/board-2.bin` from the filesystem, so `dd`-ing partitions
off the phone cannot change which image is picked. The phone-side number that
matters is the QMI board id, and the next section is how to read it.

## 4. What the phone will print — the reusable fact

- `qmi.c:635` logs the target info:
  `qmi chip_id 0x%x chip_family 0x%x board_id 0x%x soc_id 0x%x`.
- `qmi.c:613` and `qmi.c:619`: chip id and board id fall back to `0xFF` when the
  firmware does not report them.
- Name lookup order for this bus (`core.c:1624-1660`):
  1. `bus=snoc,qmi-board-id=<id>,qmi-chip-id=<chip>[,variant=<V>]` (`core.c:1584`)
  2. `bus=snoc,qmi-board-id=<id>,qmi-chip-id=<chip>`
  3. `bus=snoc,qmi-board-id=<id>` (`core.c:1590`)
- On this SoC family the pair is `board_id=0xff`, `chip_id=0x140`
  (`chip_family=0x4002`): hardware-read on jasmine_sprout and tulip
  (M0Rf30/wcn3990-regdomain §4) and on the Sonim XP8. Step 3 then lands on
  `bus=snoc,qmi-board-id=ff`, which the installed container has, so the fetch
  succeeds with no extra file.

Expected on wayne:
`ath10k_snoc …: qmi chip_id 0x140 chip_family 0x4002 board_id 0xff soc_id 0x…`,
then `firmware …/board-2.bin`, then `wlan0`. If `board_id` prints something
other than `ff`, step 3 still matches only when that id is one of the 25 in §2 —
that is the only case in which wayne needs a board file of its own, and then the
id itself tells which image to wrap.

## 5. The real defect: the `ff` image pins the regulatory domain to CN

Inside the 19152-byte image, the regdomain field is at `0x14`:

| image | `0x14` | meaning |
|---|---|---|
| `bus=snoc,qmi-board-id=ff` | `0x809C` | `COUNTRY_ERD_FLAG \| 156` = **CN** |
| the other 24 | `0x0000` | `CTRY_DEFAULT`, which ath maps to US |

With `0x809C` set, `ath` applies CN directly (`is_wwr_sku()` false), so
`iw reg get` reports CN on `phy#0` and `iw reg set <CC>` cannot move it — the
last acceptance criterion of this task fails even when the board fetch
succeeds.

The WLAN firmware also validates a whole-image XOR invariant: the XOR of every
little-endian u16 over the 19152 bytes must be `0xFFFF` (verified: 25 of 25
images). The u16 at `0x0A` exists to satisfy it, so it must be recomputed after
editing `0x14`; a bare regdomain patch makes the firmware re-init-loop
(M0Rf30/wcn3990-regdomain §2, hardware-verified on tulip).

The fix delivered with this task: `board-2.bin` with the `ff` image rewritten to
`0x6C` (ath world-roaming SKU, honours the country userspace sets). 4 bytes
change — the checksum at `0x0A` and the regdomain at `0x14` — sha256
`f19dc43070181390ad3b88f60cdcccbf0c65b172160453ae5a32e29678bbee7c`.
Verified offline by re-decoding with `ath10k-bdencoder` (25 images, same names
in the same order, only the `ff` image's data differs) and by the XOR invariant
on all 25. Generator: `wayne-wifi-bdf.py` (stdlib only) in
`/opt/data/cheip-os-work/t_a4a09514/`.

The DT route exists as well — `core.c:1158` `ath10k_core_check_dt()` reads
`qcom,calibration-variant` / `qcom,ath10k-calibration-variant` into
`ar->id.bdf_ext` — but it only helps if an image named `…,variant=wayne` is also
added to the container, which means editing the kernel DTS *and* the blob in the
same flash. The drop-in blob needs no kernel change, so it is the right first
variable.

## 6. What the image is still missing

`postmarketos-base-82-r0` depends on neither `iw` nor `wireless-regdb` (pmOS
master aarch64 `APKINDEX`), so on the current image `iw dev` and `iw reg get`
are `iw: not found` — the acceptance commands cannot even run. Alpine
edge/main aarch64 has `iw 6.17-r0` (`provides: cmd:iw`) and
`wireless-regdb 2025.10.07-r0`. Add at least `iw` to
`pmaports/device-xiaomi-wayne/APKBUILD` before the hardware test.

`firmware-5.bin` in the firmware package is a 60-byte stub and `wlanmdsp.mbn` is
not in it, so the WLAN DSP firmware has to come from the stock modem partition
through `msm-firmware-loader` (already a dependency). Consequence: Wi-Fi cannot
come up unless the MSS/remoteproc side is running; if `qcom_q6v5_mss` fails,
`ath10k_snoc` never reaches the board file, and that is a modem problem, not a
BDF problem.

## 7. On-device procedure — two variables, in this order

0. Preconditions: the wayne DTB booted, MSS running, `iw` present (§6).
1. **Variable A, board fetch.** Stock firmware package, nothing swapped.
   `dmesg | grep -i ath10k` must show the `qmi chip_id … board_id …` line, then
   reach `board-2.bin` with no `failed to fetch board data` (`core.c:1546`), and
   `iw dev` must list `wlan0`.
2. **Variable B, regulatory domain.** Swap only the blob:
   `cp board-2.bin /usr/lib/firmware/ath10k/WCN3990/hw1.0/` then
   `modprobe -r ath10k_snoc && modprobe ath10k_snoc` (or reboot). `iw reg get`
   must stop reporting CN; with `0x6C` it reports world-roaming until userspace
   sets a country, and then that country sticks.

Read-only probe, no writes to the device:
`/opt/data/cheip-os-work/t_a4a09514/wifi-probe.sh`.

- **2026-12-21 - Wi-Fi live probe (serial 884402d): works at boot, one-shot init.**
  `ath10k_snoc 18800000.wifi` loads wcn3990 hw1.0 firmware (api 5), associates to
  the owner's AP and obtains a DHCP lease; `iw` shows wlan0 UP with a default
  route. dmesg: `invalid MAC address; choosing random` - the QMI board MAC is
  not fetched, so the address is random per boot. A ping to the gateway stayed
  unanswered (ARP `probes 6 FAILED`; wlan0 tx_packets grew, rx_packets flat;
  station dump `inactive time` ~34 min) - inconclusive because the AP itself
  went silent. **Never take wlan0 down**: after `nmcli device disconnect`,
  re-enable fails with `failed to enable wcn3990: -110` / `Could not init hif:
  -110` and `failed to send qmi config: -110` - the QMI handshake works only
  once per boot. Unbinding `ath10k_snoc` completes (with `failed to flush
  transmit queue`), but rebinding hangs inside the QMI timeout; the phone needs
  a reboot to get Wi-Fi back.

- **2026-12-21 (later) - the "AP went silent" caveat is withdrawn: the phone's own
  data path is broken.** While the phone could not reach anything, the owner's PC
  on the same LAN (`192.168.8.105`, default via `192.168.8.1`) downloaded from the
  internet at ~1.3 MB/s, so the AP and the router were healthy at that moment.
  From the phone, with the station `authorized: yes`, `signal -62 dBm`,
  `beacon rx 18586`, `tx packets 655`, `tx failed 2`, `tx retries 0`:
  `ping 192.168.8.1` -> 100% loss with `ARP probes 6 FAILED`, and
  `ping 192.168.8.105` (the PC, same subnet) -> 100% loss with the neighbour in
  `INCOMPLETE`. `station dump` reported `inactive time: 23431360 ms` (6.5 h),
  i.e. no data frame has been received from the AP since association.
  Power-save was already `off`, so that is not the cause. The shape of the
  evidence (association and beacons fine, hardware TX accepted, zero data both
  ways) points at the encrypted data path - group/pairwise key installation or
  the ath10k TX/RX path with `hwcrypto 1` - not at the AP, not at DHCP and not
  at power management. `waydroid init` failed on this with
  `bad address 'ota.waydro.id'` (DNS has no working uplink).
  Practical consequence: treat wayne Wi-Fi as **association-only** until this is
  fixed; do not plan downloads on the phone. Also confirmed again, the hard way:
  after `nmcli con down`/`up` the interface cannot be re-enabled in the same boot
  (`failed to enable wcn3990: -110`, `Could not init hif: -110`), so a reboot is
  the only recovery.

## 2026-12-22 — root cause: the radio is killed ~35 minutes after boot, by the second owner of wlan0

The "association only, zero data" picture was taken after the radio was already dead.
Read from `/var/log/cheip-kmsg.log` on the phone (boot uptime in seconds, comma field 2):

```
t=747   wlan0: associated                                    (RX works: 18714 beacons, 3.8 MB)
t=2071  init: processing action (sys.boot_completed=1)        (Android finished booting)
t=2095  ath10k_snoc 18800000.wifi: failed to send qmi config: -110
t=2129  wlan0: deauthenticating ... by local choice (Reason: 3=DEAUTH_LEAVING)
t=2129  (call trace) ieee80211_mgd_deauth <- ieee80211_deauth <- cfg80211_mlme_deauth <- cfg80211_disconnect
t=2179  wlan0: failed to remove key (0, 94:83:c4:15:13:9a) from hardware (-5)
t=2276  ath10k_snoc 18800000.wifi: failed to flush transmit queue (skip 1 ar-state 0): 1250
t=2313  ath10k_snoc 18800000.wifi: failed to enable wcn3990: -110
t=2315  ath10k_snoc 18800000.wifi: Could not init hif: -110
```

What the device shows afterwards:

- `grep WLAN_CE /proc/interrupts` frozen: `CE_0=9 CE_1=1359 CE_2=19021 CE_3=225`, `CE_4..11=0`, and **none of them move during three pings to the gateway** (total 20614 before and after).
- `/sys/class/net/wlan0/statistics`: `tx_packets` 802 -> 805, `rx_packets` **1549 -> 1549**; `tx_errors`/`tx_dropped` 0.
- `iw dev wlan0 station dump`: `inactive time: 17775148 ms` (4.9 h) with uptime 19975 s — nothing has arrived since t≈2200.
- Any WMI command now times out: `ath10k_snoc ... wmi command 12289 timeout, restarting hardware`, `failed to start hw scan: -11`, `failed to request fw stats: -110`, while `fw_crash_counter 0` — the driver never saw a crash, it just stops being answered.
- `nmcli device status` shows `wlan0:disconnected` with no connection profile.

So: `cfg80211_disconnect` is a **userspace nl80211 request** (a scan or a deauth asked for from userspace), it WARNs in the ath10k key-removal path, and the re-init that follows hits the QMI timeout this chipset does not recover from in a boot. Everything measured before t=2129 was a working radio; everything measured after is a dead one.

The two owners: `/etc/wpa_supplicant/wpa_supplicant-wlan0.conf` associates at boot (the standalone `wpa_supplicant -u` service), and NetworkManager is what the shell drives (`nmcli` in `shell/src/system.rs`). NM takes the device over later, has no profile of its own (the PSK lives in the supplicant's config), and asks the station to leave.

### The fix
`wayne-wifi-nm.sh` (device package, `/etc/local.d/wayne-wifi-nm.start`) copies the PSK out of the supplicant config into an NM profile named after the SSID, sets autoconnect, then stops and disables the standalone supplicant so exactly one process owns `wlan0`. The secret never leaves the phone: the script reads it from the existing file and hands it to NM's own keyfile; nothing is printed and nothing is committed.

Not yet proven on hardware: the fix needs a reboot to be observed (a fresh boot must associate, and still be associated well past the 35-minute mark). Until that observation exists, Wi-Fi on this port stays **association-only** and large files still come over the USB gadget.
