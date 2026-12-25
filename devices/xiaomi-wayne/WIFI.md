# Wi-Fi (WCN3990) — which board file this phone uses

**State: observed on hardware, 2026-12-22.** Both variables were proven on serial
`884402d`, kernel `7.2.15-sdm660` `#3-xiaomi-wayne`, over `wayne-connect.sh ssh`:
the board fetch (the QMI pair and the CN regdomain) and the patched-blob boot
(phy `99`, world-roaming, CN gone). The evidence is in the dated sections at the
bottom; §1-§5 are the offline analysis that produced the change and §7 is the
procedure with the one step hardware contradicted already corrected.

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
master aarch64 `APKINDEX`), so the first image could not run the acceptance
commands at all (`iw: not found`). **Fixed:** `iw` and `wireless-regdb` are in
`pmaports/device-xiaomi-wayne/APKBUILD` `depends` on `main`, and the running
image proves it - `apk info -W /usr/sbin/iw` answers
`/usr/sbin/iw is owned by iw-6.17-r0`.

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
   `cp board-2.bin /usr/lib/firmware/ath10k/WCN3990/hw1.0/` and then
   **reboot**. `iw reg get` must stop reporting CN; with `0x6C` it reports
   world-roaming until userspace sets a country, and then that country sticks.
   **Do not try `modprobe -r ath10k_snoc` (2026-12-22):** the *unload* hangs
   forever in `ath10k_snoc_free_resources` ->
   `qcom_unregister_ssr_notifier` -> `synchronize_srcu`, leaves a D-state
   writer that stalls module autoload for the whole system, and needs a reboot
   anyway. An earlier reload did complete, so it is not even a reliable test -
   treat a board-file change as boot-time, or install it at build time (§8).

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

## 8. 2026-12-22 — on the phone: the board fetch, and the CN pin removed

Card `t_d415f0be`. Live, serial `884402d`, kernel `7.2.15-sdm660`
`#3-xiaomi-wayne`, over `wayne-connect.sh ssh`.

### Variable A — board fetch, passed with no flash and no writes

`/var/log/cheip-kmsg.log`, comma field 2 = uptime seconds:

```
6,736,27682407,-;ath10k_snoc 18800000.wifi: qmi chip_id 0x140 chip_family 0x4002 board_id 0xff soc_id 0x40050000
6,737,27682433,-;ath10k_snoc 18800000.wifi: qmi fw_version 0x101c821a fw_build_timestamp 2019-07-25 03:17 fw_build_id QC_IMAGE_VERSION_STRING=WLAN.HL.1.0.1.c2-00538-QCAHLSWMTPLZ-1.214870.1
6,750,29605133,-;ath10k_snoc 18800000.wifi: wcn3990 hw1.0 target 0x00000008 chip_id 0x00000000 sub 0000:0000
6,753,29636297,-;ath10k_snoc 18800000.wifi: htt-ver 3.58 wmi-op 4 htt-op 3 cal file max-sta 32 raw 0 hwcrypto 1
7,755,29721409,-;ath: EEPROM regdomain: 0x809c
```

- The QMI pair, verbatim: `board_id 0xff chip_id 0x140 chip_family 0x4002
  soc_id 0x40050000`. §4's expected pair, so step 3 of the name lookup lands on
  `bus=snoc,qmi-board-id=ff`, which the installed container has.
- No `failed to fetch board data` (`core.c:1546`) anywhere in the log, and the
  firmware reaches `htt-ver 3.58`. The positive value is
  `EEPROM regdomain: 0x809c`: that number exists only in the `ff` image's header
  (`0x14`), so the container was fetched and parsed. There is no "board fetched"
  banner to look for — `ath10k_dbg(..., "using board api %d")` is a `dev_dbg`
  and is compiled out of this build.
- `iw dev` lists `wlan0`, associated (`ssid Dev Hamid`, channel 11).
  `iw reg get`: global `country US`, `phy#0 country CN: DFS-FCC` — the pin is
  real, so Variable B has a defect to fix.
- The prerequisite of the card was already satisfied by the running image:
  `apk info -W /usr/sbin/iw` -> `/usr/sbin/iw is owned by iw-6.17-r0` (§6).

### The blob, regenerated rather than copied

Pulled the installed file (`sha256 549f68bd…`, §2) and ran the generator now in
`devices/xiaomi-wayne/tools/wayne-wifi-bdf.py`:

```
$ wayne-wifi-bdf.py decode stock-board-2.bin
stock-board-2.bin: 480048 bytes, 25 images
  bus=snoc,qmi-board-id=ff   len=19152 off=0x070860 regd@0x14=0x809c chk@0x0a=0x8255 ok
xor invariant: 25/25 images pass
$ wayne-wifi-bdf.py patch stock-board-2.bin board-2.bin bus=snoc,qmi-board-id=ff 0x6C
patched bus=snoc,qmi-board-id=ff: regd 0x809c -> 0x006c, chk 0x8255 -> 0x02a5
xor invariant: 0xffff ok, 480048 bytes
sha256 f19dc43070181390ad3b88f60cdcccbf0c65b172160453ae5a32e29678bbee7c
```

That hash is byte-identical to the offline artifact from card `t_a4a09514`, so
the 4 changed bytes are exactly the intended two u16 words.

### `modprobe -r` is the wrong lever — the unload hangs

First attempt (see the push pitfall below) installed an empty file and reloaded
cleanly; second attempt installed the verified blob and `modprobe -r
ath10k_snoc` never returned:

```
27843 D     7:00   modprobe -r ath10k_snoc
# /proc/27843/stack
__synchronize_srcu <- synchronize_srcu <- srcu_notifier_chain_unregister
  <- qcom_unregister_ssr_notifier [qcom_common] <- ath10k_snoc_free_resources
  <- ath10k_snoc_remove <- platform_remove <- driver_detach <- bus_remove_driver
```

`wlan0` was already gone, and a D-state writer stalls module autoload for every
other subsystem, so the reboot that Wi-Fi needed anyway also cleared it. The
lesson: on this port a board-file change is a **boot-time** test (or a build-time
install), never a reload — and it is not even a reliable A/B, because the reload
that ran with a 0-byte file completed in seconds.

**Push pitfall:** `wayne-connect.sh ssh "cat > /tmp/f" < local` does *not* carry
stdin over the two hops — the file arrived **0 bytes with rc=0**. Ship a
compressed blob as an argument (`echo <b64 of gzip -9> | base64 -d | gunzip >
/tmp/f`, 39 KB of base64 for 480 KB) and check `sha256sum` on the phone before
installing. That accident produced a useful negative: with no board file at all
the driver logs `failed to fetch board-2.bin or board.bin from
ath10k/WCN3990/hw1.0` and *still* reports `EEPROM regdomain: 0x809c` /
`Country alpha2 being used: CN`, i.e. the CN value survives with nothing on
disk — which is why the boot with the patched file is the decisive test.

### Variable B — regdomain, passed on the next boot

Patched blob installed at `/lib/firmware/ath10k/WCN3990/hw1.0/board-2.bin`
(`sha256 f19dc430…` confirmed on the device), then `sync; echo b >
/proc/sysrq-trigger`:

```
7,741,31314021,-;ath: EEPROM regdomain: 0x6c
7,742,31314028,-;ath: EEPROM indicates we should expect a direct regpair map
7,743,31314037,-;ath: Country alpha2 being used: 00
7,744,31314042,-;ath: Regpair used: 0x6c
7,751,37409629,-;ath: EEPROM regdomain: 0x8348
7,752,37409642,-;ath: EEPROM indicates we should expect a country code
7,757,37409681,-;ath: regdomain 0x8348 dynamically updated by country element
```

`iw reg get`:

```
global
country US: DFS-FCC            (userspace / the AP's country element)
phy#0
country 99: DFS-UNSET
	(2402 - 2472 @ 40), (N/A, 20), (N/A)
	(2457 - 2482 @ 40), (N/A, 20), (N/A), PASSIVE-SCAN
	(5140 - 5360 @ 80), (N/A, 30), (N/A), PASSIVE-SCAN
	(5460 - 5860 @ 80), (N/A, 30), (N/A), PASSIVE-SCAN
```

- `0x6C` is a world SKU: `is_wwr_sku()` (`regd.c:198`) accepts any
  `WORLD_SKU_PREFIX` value, and `ath_world_regdomain()` maps `0x67/0x68/0x6A/0x6C`
  to `ath_world_regdom_67_68_6A_6C` (`regd.c:107`) — alpha2 `"99"`,
  `ATH_2GHZ_CH01_11 + ATH_2GHZ_CH12_13 + ATH_5GHZ_ALL`, exactly the four rules
  printed above. CN is gone.
- The mechanism, so nobody expects the phy to follow `iw reg set`: ath registers
  the wiphy `REGULATORY_STRICT_REG | REGULATORY_CUSTOM_REG` and, for a world SKU,
  applies its own `ath_world_regdomain()` plus `REGULATORY_COUNTRY_IE_FOLLOW_POWER`
  (`regd.c:633-654`). The phy therefore keeps ath's world rule set and follows
  the AP's country element; the country a user sets lands in the **global**
  regdomain. Before the patch the same phy was `country CN` and the global was
  overridden by it.
- `iw reg set` is no longer refused: `iw reg set DE` moved the global rule set to
  an ETSI one (`2400-2472 @20`, `5150-5250 @100`, `5850-5875 @25`) and cfg80211
  kept it — later `iw reg set US` and `iw reg set 00` still printed
  `country 98: DFS-UNSET` with the same rules, i.e. the user's country sticks
  instead of being replaced by a pinned CN regdomain.
- The radio still works with the patched blob: `iw dev` -> `wlan0` associated to
  `Dev Hamid`, channel 11, and the AP's country element is applied
  (`regdomain 0x8348 dynamically updated by country element`).

### Device state this left behind

- `/lib/firmware/ath10k/WCN3990/hw1.0/board-2.bin` on the phone is the patched
  blob. Restore copies live on the rootfs, not in tmpfs:
  `/root/board-2.bin.stock` (`549f68bd…`) and `/root/board-2.bin.patched`
  (`f19dc430…`). A reflash puts the stock file back, which is why step 4 of the
  card — generating the blob in `build()` and installing it from the device
  package — is the change that makes this survive, and why it is its own card:
  it touches the shared `device-xiaomi-wayne/APKBUILD` that the modem and
  Bluetooth work also edits.

### 2026-12-23 — the blob now ships in the image

Card `t_9aac33d8` (packaging half of the `t_d415f0be` result), `device-xiaomi-wayne`
`pkgrel 10 → 11`, merged to `main` as commits `effcaa5` / `01ebb4b`. CI:
`port-images.yml` run **51137823362** — shell-aarch64, matrix, and image
(xiaomi-wayne) all green, image `0.6.42` published in the `ports` release.

- `source=` pins the stock jasmine container (gitlab commit `b23003b2`, sha512
  pinned) plus `wayne-wifi-bdf.py` (raw at `41d83ad`, sha512 pinned). `build()`
  runs the generator on the `bus=snoc,qmi-board-id=ff` image — regdomain `0x14`
  → `0x6C`, checksum `0x0A` recomputed — then asserts sha256
  `f19dc43070181390ad3b88f60cdcccbf0c65b172160453ae5a32e29678bbee7c`
  before anything is installed, so an upstream container change fails the build
  instead of shipping different calibration bytes.
- `package()` installs only `/usr/share/wayne/ath10k/board-2.bin` — never
  `/lib/firmware/ath10k/WCN3990/hw1.0/board-2.bin`, which belongs to
  `firmware-xiaomi-jasmine_sprout` and would be an apk file conflict.
- The `post-install` / `post-upgrade` hooks copy the generated file over the
  firmware path idempotently (a firmware-package upgrade restores the stock
  file, so the hook re-runs safely).
- Verified from the CI-built image itself: extracted the ext4 rootfs from the
  published `0.6.42` image (run 51137823362 artifact) —
  `/usr/share/wayne/ath10k/board-2.bin` is 480048 bytes, sha256
  `f19dc43070181390ad3b88f60cdcccbf0c65b172160453ae5a32e29678bbee7c`,
  byte-identical to the blob proven live on serial `884402d` in §8 Variable B.

Outstanding: flash `0.6.42` on the handset (`fastboot boot` before
`fastboot flash boot`, never write `userdata` p64, one variable per flash) and
re-run the Variable B checks on a fresh image —
`/lib/firmware/ath10k/WCN3990/hw1.0/board-2.bin` sha256 `f19dc430…`,
`iw reg get` → `phy#0 country 99: DFS-UNSET`, `ath: EEPROM regdomain: 0x6c`
in dmesg. Boot-time test only — `modprobe -r ath10k_snoc` hangs in the unload
path (§7), driver reload is not an option.


## 9. MAC address — stable across boots, per device

### Root cause

`dmesg` prints `invalid MAC address; choosing random` at every boot, and
`wlan0` associates with a fresh locally-administered address each time
(captured on the device: `wlan0: authenticate with ...
(local address=02:00:89:e4:8f:9f)`; association and beacons work, the
address changes per boot).

The failure is in the driver, not the board file:

- `ath10k_core` calls `device_get_mac_address(ar->dev, ar->mac_addr)`
  (`drivers/net/wireless/ath/ath10k/core.c:3452`), which reads DT
  `mac-address`/`local-mac-address`/`address` and an nvmem cell named
  `mac-address`. Wayne's `&wifi` node has none of these
  (`sdm660-xiaomi-wayne.dts:21-23` only adds a supply;
  `sdm660-xiaomi-jasmine.dts:851-858` has no MAC property), so
  `ar->mac_addr` stays all-zero.
- `mac.c:9992-9995` then rejects the zero address and picks
  `eth_random_addr()` — "invalid MAC address; choosing random" — once per
  boot, before NetworkManager ever touches `wlan0`.
- The WCN3990 firmware build (WLAN.HL.1.0.1.c2-00538) does not deliver a
  usable MAC through the WMI READY event in this path, so nothing
  reprograms `wlan0` either.

### Rejected approaches

- **DT `local-mac-address`** would silence the warning, but it hardcodes
  one address for every wayne unit — all Mi 6X units would collide on the
  same MAC. Rejected: the address must remain per-device unique.
- **Hardcoding any address** (random-looking or not): explicitly ruled out
  by the task ("Do not hardcode a random address"), and it cannot be
  verified against this unit without device access anyway.

### Fix: deterministic set-macaddr from persist

Stock Android/QCA provisions this phone's WLAN MAC in the persist
partition (`wlan_mac.bin`, `Intf0MacAddress=...`). `msm-firmware-loader`
(already a device-xiaomi-wayne dependency) mounts persist read-only at
boot, so the provisioned MAC is available to userspace.

New device package files:

- `pmaports/device-xiaomi-wayne/wayne-wifi-mac` — reads the provisioned
  MAC from persist (`/persist/wlan_mac.bin`,
  `/persist/WCNSS/wlan_mac.bin`, `/run/persist/wlan_mac.bin`), validates
  it, and runs `ip link set dev wlan0 address $mac`. No valid MAC found
  -> exit 0, behaviour identical to today. Nothing secret is printed or
  committed; only the interface is touched.
- `pmaports/device-xiaomi-wayne/wayne-wifi-mac.start` — `/etc/local.d/`
  starter that runs the setter. OpenRC executes `/etc/local.d/*.start`
  alphabetically, so `wayne-wifi-mac.start` runs before
  `wayne-wifi-nm.start`: `wlan0` is still down (driver-created at boot,
  brought up by NetworkManager) when the MAC is set, and NM does not
  change the MAC on activation, so the provisioned address is what the
  phone associates with for the rest of the boot.

Packaging: `APKBUILD` gained the two new sources + install lines
(`pkgrel` 15 -> 16). No kernel or DT change; the board file and
regdomain fix from `t_d415f0be`/`t_9aac33d8` are untouched.

### Verification (blocked on device access this session)

The handset currently boots the ImmortalWrt image and is not reachable as
mainline, so the live proof is deferred to the next flash. On a fresh
mainline boot:

1. `dmesg` must NOT contain `invalid MAC address; choosing random`.
2. `cat /sys/class/net/wlan0/address` shows the provisioned MAC — the same
   value stock Android reports in `/sys/class/net/wlan0/address` and the
   value found in persist — across **two reboots** (stable).
3. That address differs from other wayne units (unique); association and
   DHCP still work.

If persist is mounted somewhere other than `/persist` on the running
image (`mount | grep persist`), add that path to the search list in
`wayne-wifi-mac` — one line, no behaviour change when absent.
