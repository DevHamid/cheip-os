# Connectivity and firmware: Wi-Fi, Bluetooth, GPU, modem

- Worker: fix worker (source-level only), 2026-12-18
- Cards: WAY-003 (firmware loading), WAY-005 (Wi-Fi), WAY-006 (Bluetooth),
  WAY-007 (modem control plane), WAY-022 (GPU)
- Phone state during this work: **unreachable**. The last boot-only flash
  (build 50219120852) left the target with ping answering but SSH/debug ports
  closed; the only serial console on the host belongs to a different Wayne
  running ImmortalWrt (`PROGRESS.md:1032-1040`). Nothing below is a new hardware
  observation.
- Method: read the project records, the device package, the kernel patches,
  the shipped firmware APKs and the kernel sources at
  `sdm660-mainline/linux@v7.2.15-sdm660` (files cited by path:line). No phone
  was touched.

Status words follow the project's meaning: **works** = seen on the phone;
**enablement** = code/DTS exists, not seen; **port** = code does not exist.

---

## 1. Verified current status per subsystem

### 1.1 Firmware loading mechanism

- `msm-firmware-loader` is a device dependency (`pmaports/device-xiaomi-wayne/APKBUILD:42`).
  It mounts the phone's `apnhlos`, `bluetooth`, `modem` and `persist`
  partitions read-only, symlinks `image/*` blobs into a firmware directory,
  creates `.mdt -> .mbn` links and points
  `/sys/module/firmware_class/parameters/path` at it (`MODEM.md:33-34`,
  `MODEM.md:185-189`).
- The modem uses this path successfully: `mba.mbn` and `modem.mdt` are
  requested from the phone's own partitions, and the modem reached
  `remote processor 4080000.remoteproc is now up` with a working QMI DMS/UIM
  (`PROGRESS.md:754-757`, `PROGRESS.md:848-851`).
- The WLAN DSP firmware (`wlanmdsp.mbn`) is not in any of our packages and must
  also come from the modem partition through this loader (`WIFI.md:129-134`).
  Wi-Fi scanning works, so this path is proven for wlanmdsp as well
  (`PROGRESS.md:816-821`).
- Firmware compression is supported: the sdm660 config has
  `CONFIG_FW_LOADER_COMPRESS=y`, `..._XZ=y`, `..._ZSTD=y`
  (`config-postmarketos-qcom-sdm660.aarch64:1715-1717` from pmaports `main`).
  So Alpine's `.zst` firmware packages are usable.

### 1.2 Wi-Fi (WCN3990, ath10k SNOC)

**Works on the phone, with one open regulatory question.**

- `wlan0` came up managed; `ath10k_snoc 18800000.wifi: qmi chip_id 0x140 ...
  wcn3990 hw1.0 target`, firmware loaded, `country 00`
  (`PROGRESS.md:744-745`).
- `iw dev wlan0 scan` saw real APs on both bands (`Dev Hamid` -59 dBm,
  `5G Dev Hamid` -80 dBm, `Raudah&Rifqi` -74 dBm); `iw phy` reports both bands
  (`PROGRESS.md:816-821`). The radio, board data and antenna path work.
- The image only ran `wpa_supplicant -u`, which opens no interface. A hand
  start of `wpa_supplicant -B -i wlan0 -c <conf>` made `wpa_cli scan_results`
  return 5 APs (`PROGRESS.md:823-829`). The fix (`wpa_supplicant-wlan0.conf`,
  `wpa_supplicant@wlan0`) is now in the package
  (`APKBUILD:74`, `APKBUILD:94-95`, `APKBUILD:25`).
- `regulatory.db` was missing at that boot (`cfg80211: failed to load
  regulatory.db`), so the regdomain stayed `country 00`
  (`PROGRESS.md:871-877`). `wireless-regdb` and `iw` are now explicit
  dependencies (`APKBUILD:50`, `APKBUILD:52`), but no boot has read
  `iw reg get` with them installed.
- The BDF question is narrower than the feature table says. The installed
  `firmware-xiaomi-jasmine_sprout-2-r0` `board-2.bin` is 480048 B, sha256
  `549f68bd…60a84` (verified again from the APK in this session), and holds 25
  generic WCN3990 images, one per QMI board id, not a jasmine-specific image
  (`WIFI.md:25-43`). The `qmi ... board_id` line from the phone was not
  recorded, so which of the 25 images was used is unknown.
- Conditional defect: inside the `qmi-board-id=ff` image the regdomain field at
  `0x14` is `0x809C` (`COUNTRY_ERD_FLAG | 156` = CN); the other 24 images are
  `0x0000` (`WIFI.md:84-96`). If the phone reports board id `ff`, the domain is
  pinned to CN and `iw reg set` cannot move it. The observed `country 00` is
  consistent with either a different board id or the absent
  `regulatory.db`; it does not prove the CN pin away.

### 1.3 Bluetooth (WCN3990 over UART, hci_qca)

**Controller came up; the patch/NVM firmware is unproven and probably absent.**

- The mainline jasmine DTS enables the Bluetooth UART and the serdev node:
  `&blsp2_uart1 { status = "okay"; bluetooth { compatible =
  "qcom,wcn3990-bt"; ... max-speed = <3200000>; } }`
  (`sdm660-xiaomi-jasmine.dts:143-156`), and the built DTB carries
  `qcom,wcn3990-bt` with `serial@c1af000` (`ASSESSMENT.md:110-112`).
- On the phone, `hci0` existed (`hci_qca` probed, BD address
  `02:00:5D:5E:9C:D2`), but `bluez` itself was not installed, so
  `bluetoothd`/`bluetooth.service` were absent (`PROGRESS.md:771-777`).
  `bluez` and `bluez-openrc` are now dependencies (`APKBUILD:48-49`).
- No pairing or audio test has been done (`PROGRESS.md:787-788`).
- No dependency installs the QCA patch/NVM. In
  `sdm660-mainline/linux@v7.2.15-sdm660`, `btqca.c:822` requests
  `qca/crbtfw%02x.tlv` and `:923` requests `qca/crnv%02x.bin` for WCN3990;
  when the request returns `-ENOENT`/`-EAGAIN`, `hci_qca.c:2043-2050` sets
  `QCA_ROM_FW` and continues. That means `hci0` alone does not prove the
  firmware loaded. The BD address starting `02` (locally administered) is
  consistent with a default ROM address rather than the real allocation, but
  that is an inference, not a measurement.
- `firmware-xiaomi-jasmine_sprout-2-r0` contains only ath10k files and
  `a512_zap.mbn` (APK tar listing, this session) — no `qca/` files.

### 1.4 GPU (Adreno 512)

**Driver binds; firmware completion is unproven; one path bug is certain.**

- On the phone, `/dev/dri/card1` and `renderD128` were bound, recorded as
  `a3xx_ops`; `a530_pm4.fw` was missing, called "adreno firmware package gap,
  non-fatal" (`PROGRESS.md:749-750`, `PROGRESS.md:789-791`).
- The jasmine DTS enables the GPU and the zap shader:
  `&adreno_gpu { status = "okay"; }` and
  `&adreno_gpu_zap { firmware-name = "a512_zap.mbn"; }`
  (`sdm660-xiaomi-jasmine.dts:131-136`).
- Downstream confirms the naming for an A512: `.pm4fw_name = "a530_pm4.fw"`,
  `.pfpfw_name = "a530_pfp.fw"`, `.zap_name = "a512_zap"`
  (`adreno-gpulist.h` in `kernel/msm`, commit
  `5aab6d4f662b9f26f57bab0f044b461faf3e4d61`).
- `firmware-qcom-adreno-a530` (a dependency, `APKBUILD:37`) really contains
  `usr/lib/firmware/qcom/a530_pfp.fw`, `qcom/a530_pm4.fw` and
  `qcom/a530v3_gpmu.fw2` (APK tar listing of
  `firmware-qcom-adreno-a530-20260110-r1.apk`, this session). The driver tries
  `qcom/<name>` first (`adreno_gpu.c:526-592`), so the package path is right.
  If the file was really missing on the phone, the package was not in that
  image (the `--force` cache trap in `PROGRESS.md:482-531` is the likely
  explanation) or the module loaded before the file existed.
- The zap path is provably wrong: `zap_shader_load_mdt()` reads
  `firmware-name` and calls `request_firmware_direct(fwname)` with **no**
  `qcom/` or `postmarketos/` prefix (`adreno_gpu.c:75-78`). The device package
  installs the file at `/lib/firmware/postmarketos/a512_zap.mbn` (verified in
  the APK; sha256 `9f82d964…dbc82`), so the driver requests
  `/lib/firmware/a512_zap.mbn`, which does not exist. The zap load fails and
  `a5xx_gpu.c:984-1006` falls back to `SECVID_TRUST_CNTL`. This is why the GPU
  can "bind" while the zap shader never runs.

### 1.5 Modem (QRTR/QMI control plane, IPA data path)

**Control plane works; data netdev does not exist.**

- Modem remoteproc reaches `running`; QMI DMS returns IMEI `<redacted-imei>`,
  ESN `<redacted-esn>`; UIM reports SIM present and USIM ready
  (`PROGRESS.md:754-757`, `PROGRESS.md:848-851`, `PROGRESS.md:923-924`).
- ModemManager 1.25.95 is installed with the QRTR bus watcher and `mmcli`,
  and the three services are enabled in the image
  (`MODEM.md:195-241`, `PROGRESS.md:632-668`).
- `mmcli -L` is still empty and no `rmnet*`/`wwan*` interface exists.
  ModemManager logs `Failed to find a net port in the QMI modem`
  (`PROGRESS.md:781-786`, `PROGRESS.md:923-928`).
- IPA v2.6L driver binds and reports `IPA driver initialized` / `setup
  completed successfully` after the BAM/SMMU fix, with zero stream-id
  translation faults. It still prints `unexpected init_completed response`
  (`PROGRESS.md:916-921`).
- The modem's DMS mode was observed as `shutting-down`; setting it online
  succeeds and reads back `online`, but NAS stays `not-registered-searching`
  with CS/PS detached and data capability 0 (`PROGRESS.md:977-987`).
- Loading IPA after the modem has started shows no modem starting/running SSR
  notification. A stop/start of remoteproc hung and broke QMI until a reboot;
  it must not be repeated (`PROGRESS.md:928-939`, `PROGRESS.md:1032-1040`).
- The early-load change (`ipa` in `modules-initfs`,
  `pmaports/device-xiaomi-wayne/modules-initfs:7`) is source-only and unverified.
  The DMS oneshot and its preset are in the image
  (`PROGRESS.md:997-1030`).

### 1.6 Firmware inventory (card WAY-003)

Everything the kernel asks for, mapped to where it can come from. "Package
verified" means the APK was opened in this session.

| consumer | requested file | source | status |
|---|---|---|---|
| modem remoteproc | `mba.mbn`, `modem.mdt` + segments | phone `apnhlos`/`modem` via msm-firmware-loader | works |
| ath10k WCN3990 | `ath10k/WCN3990/hw1.0/firmware-5.bin` | `firmware-xiaomi-jasmine_sprout` (60-byte stub, sha256 `ac68225e…aab2d`) | works with wlanmdsp from modem partition |
| ath10k WCN3990 | `ath10k/WCN3990/hw1.0/wlanmdsp.mbn` | modem partition via msm-firmware-loader | works (Wi-Fi scans) |
| ath10k WCN3990 | `ath10k/WCN3990/hw1.0/board-2.bin` | `firmware-xiaomi-jasmine_sprout` (sha256 `549f68bd…60a84`) | works |
| cfg80211 | `regulatory.db` | `wireless-regdb` (now a dependency) | in package, not yet observed |
| hci_qca WCN3990 | `qca/crbtfw21.tlv`, `qca/crnv21.bin` | none in `depends`; possibly the `bluetooth` partition | **unresolved** |
| Adreno a5xx | `qcom/a530_pm4.fw`, `qcom/a530_pfp.fw` | `firmware-qcom-adreno-a530` | package has them; phone reported pm4 missing |
| Adreno zap | `a512_zap.mbn` (bare path) | package has `postmarketos/a512_zap.mbn` | **path mismatch, certain** |
| IPA v2.6L | microcontroller firmware | no IPA firmware partition on this phone | **absent**; `unexpected init_completed response` |
| panel/touch/fuel gauge | `nt36672a`, `pmi8998_fg`, `qcom_smbx`, `spmi-rradc` | modules-initfs + DTS | panel/touch work; gauge unread |

---

## 2. Root-cause analysis

### 2.1 Wi-Fi: the BDF is not the blocker; the regulatory domain is

The BDF is a generic 25-image QCA container; the Mi A2 package is not
"jasmine's calibration" that could poison wayne (`WIFI.md:41-43`). The radio
already scans both bands on wayne. What remains is the regulatory outcome:

1. Without `regulatory.db`, cfg80211 keeps the world domain, so `country 00`
   proves nothing about the BDF.
2. If (and only if) the QMI board id is `ff`, the image used pins the domain to
   CN (`0x809C` at offset `0x14`), and userspace cannot override it
   (`WIFI.md:84-96`). The `qmi board_id` value was never recorded.
3. The BDF also has a whole-image XOR invariant; a naive edit of `0x14`
   without recomputing the u16 at `0x0A` makes the firmware re-init-loop
   (`WIFI.md:98-102`).

So the next Wi-Fi step is a measurement, not a new driver: read the board id
and `iw reg get` on an image that has `wireless-regdb`.

### 2.2 Bluetooth: the patch/NVM is missing, and the driver hides it

`hci_qca` treats a missing `qca/crbtfw21.tlv` as "run ROM firmware"
(`hci_qca.c:2043-2050`), so a working `hci0` is expected even with zero
firmware package content. No package in `depends` provides the `qca/` files,
and the jasmine firmware APK does not either. The `bluetooth` partition is
mounted by msm-firmware-loader, but whether its files appear as
`qca/crbtfw21.tlv` is not established. The correct NVM is device-specific (it
carries the BD address), so copying the vendor `crnv21.bin` is preferable to
the generic one from linux-firmware.

### 2.3 GPU: two independent defects, one certain

- **Zap path (certain).** DT says `a512_zap.mbn`, the driver uses the name
  verbatim (`adreno_gpu.c:75-78`), the package installs
  `postmarketos/a512_zap.mbn`. The load always fails and the driver falls back.
  Fix is a one-line DT override or a package symlink.
- **PM4/PFP (needs a phone read).** The package contains the right files, and
  the names are right for an A512 (downstream `adreno-gpulist.h`). The phone's
  "missing" message therefore points at image contents, not at a wrong
  filename: either the package was not in that build (the silent-cache trap) or
  the module loaded before firmware was available.
- The recorded `a3xx_ops` is inconsistent with an Adreno 512 (A5XX family).
  That string should be re-read from dmesg; it may be a sub-block name or a
  transcription error, but it should not be used as proof of which GPU probed.

### 2.4 Modem: the control plane is a userspace/state problem, data is an IPA integration problem

Three distinct failures were being conflated:

1. **DMS state** (`shutting-down`): a modem power/state issue recovered by the
   oneshot. It is necessary but not sufficient (`PROGRESS.md:977-987`).
2. **No modem object in ModemManager**: MM's QMI plugin requires a net port to
   create the modem. With no `rmnet` netdev there is no net port, so `mmcli -L`
   is empty even though QMI DMS/UIM answer directly.
3. **No netdev**: IPA binds and configures, but the modem↔IPA endpoint setup is
   not completed. The `unexpected init_completed response` points at the IPA
   microcontroller running firmware the driver does not expect, and this phone
   has no IPA firmware partition to load it from. Loading IPA after the modem
   also misses the modem start event. The early-load test targets that ordering
   hypothesis, not the firmware mismatch.

### 2.5 Firmware loading in general

The mechanism is sound and proven by modem and Wi-Fi. The gaps are not in the
loader but in **what is packaged and where**: a BT firmware package that is not
a dependency, a zap blob installed under a path the DT does not use, and an IPA
microcontroller with no firmware source.

---

## 3. Comparable implementations and upstream references

| reference | what it establishes | URL / id |
|---|---|---|
| Vsmart Active 1 (zangyapro) postmarketOS port, SDM660, derived from jasmine | Same SoC and WCN3990: Wi-Fi, Bluetooth, GPU (Adreno 512/freedreno) and DSI all work. Its firmware recipe: `board-2.bin` self-hosted, `a512_zap.mbn` from TheMuppets, `firmware-5.bin` generated with `ath10k-fwencoder`. | https://github.com/fudio101/active1-pmos (README) |
| pmaports MR that upstreamed the Vsmart port | Kernel and device commits `400b925dec7c` and `ab4fa0908df9`; firmware package follows upstream. | https://gitlab.postmarketos.org/postmarketOS/pmaports/-/merge_requests/9720 |
| Downstream Adreno GPU list | A512 uses `a530_pm4.fw`, `a530_pfp.fw`, `a512_zap` — the names our DT and package must satisfy. | `kernel/msm` commit `5aab6d4f662b9f26f57bab0f044b461faf3e4d61`, `drivers/gpu/msm/adreno-gpulist.h` |
| Downstream SDM660 BT node | `bt_wcn3990 { compatible = "qca,wcn3990"; qca,bt-vdd-* }`, on `blsp2_uart1` (`0xc1b0000`). The supplies in the mainline jasmine node mirror these. | https://github.com/xiaomi-sdm660/android_kernel_xiaomi_sdm660/blob/11-EAS/arch/arm/boot/dts/qcom/sdm660.dtsi |
| M0Rf30/wcn3990-regdomain | The BDF regdomain encoding and the XOR invariant, hardware-tested on tulip. | https://github.com/M0Rf30/wcn3990-regdomain (cited in `WIFI.md:98-107`) |
| qca-swiss-army-knife | `ath10k-bdencoder`, used to decode/verify `board-2.bin`. | https://github.com/qca/qca-swiss-army-knife |
| Alpine `linux-firmware-qca` | Ships `qca/crbtfw21.tlv`, `qca/crnv21.bin` (and `crnv32*`) for WCN3990/3991 BT. | https://pkgs.alpinelinux.org/contents?name=linux-firmware-qca |
| Alpine `linux-firmware-ath10k` | Upstream alternative for `ath10k/WCN3990/hw1.0/{board-2,firmware-5}.bin` and `wlanmdsp.mbn`; we currently use the jasmine package instead. | https://pkgs.alpinelinux.org/contents?name=linux-firmware-ath10k |
| Debian `firmware-atheros` | Names the WCN3990 BT firmware explicitly: `qca/crbtfw21.tlv`, NVM `qca/crnv21.bin`. | https://packages.debian.org/bullseye/firmware-atheros |
| Debian `firmware-qcom-soc` | Ships `qcom/a530_pm4.fw` and `qcom/a530_pfp.fw`; confirms the a5xx family naming. | https://packages.debian.org/trixie/all/firmware-qcom-soc/filelist |
| Upstream kernel (our base) | `btqca.c:822,923` (BT file names), `hci_qca.c:2043-2050` (ROM fallback), `adreno_gpu.c:75-78` (bare zap path), `a5xx_gpu.c:984-1006` (SECVID fallback). | `sdm660-mainline/linux@v7.2.15-sdm660` |
| sdm660-mainline PR 239 | CPU OSM driver; context only, already landed and proven on wayne. | https://github.com/sdm660-mainline/linux/pull/239 |

---

## 4. Concrete next patch or experiment per card

Nothing here is dispatched while the phone is unreachable except the CI-checkable
parts. Levels follow `AGENT-RUNBOOK.md` §1.

### WAY-003 (firmware loading paths) — inventory, then one package decision

1. **No code change first.** On the next accessible boot collect, verbatim:
   `dmesg | grep -iE 'Direct firmware load|failed to load|QCA Failed'`,
   `ls -l /lib/firmware /lib/firmware/qcom /lib/firmware/qca
   /lib/firmware/postmarketos /lib/firmware/ath10k/WCN3990/hw1.0`,
   `cat /sys/module/firmware_class/parameters/path`,
   `ls -l /sys/class/remoteproc/*/firmware`.
   Map every requested name to §1.6. This is the card's literal acceptance
   criterion and cannot be done offline.
2. **APKBUILD change after that read** (`pmaports/device-xiaomi-wayne/APKBUILD`):
   add `linux-firmware-qca` if the `qca/` files are absent (this is also the
   WAY-006 fix). Do not add `linux-firmware-ath10k`: the jasmine package already
   supplies the WCN3990 board and firmware files, and two providers of the same
   path is a conflict.
3. **CI verification:** the normal image build must show the package in the
   rootfs; scan the published rootfs for `qca/crbtfw21.tlv` and
   `qca/crnv21.bin` (the existing `build/scan-image.py` approach) rather than
   trusting a green run.
4. **Device verification (later):** the `dmesg` inventory above has no
   `Direct firmware load` lines for files in the dependency closure.

### WAY-005 (Wi-Fi) — measure the regulatory domain; do not touch the BDF yet

1. **Experiment A (no source change).** Boot an image whose rootfs contains
   `wireless-regdb` and `iw` (the current build does; the rootfs installed on
   the phone may predate both), then record:
   `dmesg | grep -i ath10k` (the full `qmi chip_id … board_id …` line),
   `iw dev`, `iw reg get`, `iw list | grep -A2 'Frequencies'`,
   `cat /sys/module/ath10k_core/parameters/*` if any.
2. **Conditional patch B.** Only if `board_id` is `ff` **and** `iw reg get`
   reports CN: regenerate the BDF with the `ff` image's `0x14` set to `0x6C` and
   the checksum u16 at `0x0A` recomputed (`WIFI.md:98-111`). The previous blob
   and `wayne-wifi-bdf.py` lived in `/opt/data/cheip-os-work/t_a4a09514/`,
   which the scratch cleanup removed; regenerate from the spec in `WIFI.md`.
   Delivery: prefer a DT `qcom,calibration-variant` plus a `…,variant=wayne`
   image added to the container, or a wayne firmware subpackage that declares
   `replaces=` for the jasmine blob. Overwriting another package's file
   silently is an apk conflict and should not be the default.
3. **CI verification:** re-decode the blob with `ath10k-bdencoder -e` and assert
   25 images, same names/order, only the `ff` image changed, and the XOR
   invariant `0xFFFF` on all 25.
4. **Device verification:** `iw reg get` no longer CN; `iw reg set <CC>` sticks;
   scan and a real association/download on both bands.

### WAY-006 (Bluetooth) — supply the QCA patch/NVM

1. **Read first:** `dmesg | grep -iE 'qca|wcn399|bluetooth'` must be checked for
   `QCA Failed to request file: qca/crbtfw21.tlv` and the ROM fallback. Also
   list the mounted `bluetooth` partition contents.
2. **Change** (`pmaports/device-xiaomi-wayne/APKBUILD`): add
   `linux-firmware-qca` (provides `qca/crbtfw21.tlv`, `qca/crnv21.bin`). If the
   vendor partition has a device-specific `crnv21.bin`, prefer it (it carries
   the real BD address) by having msm-firmware-loader expose it as
   `qca/crnv21.bin`, or install it from a wayne firmware subpackage rather than
   the generic one.
3. **CI verification:** scan the rootfs for both `qca/` files.
4. **Device verification:** `hci0` with a non-`02:` BD address, no `QCA Failed`
   line, `bluetoothctl show` powered, then pair + A2DP playback. Without audio
   routing A2DP may fail for the separate audio reason; a BLE pair test is the
   meaningful first check.

### WAY-022 (GPU) — one DT line, then a file-presence read

1. **Patch** `kernel/0001-arm64-dts-qcom-Add-Xiaomi-Mi-6X-wayne.patch`
   (wayne DTS, which includes jasmine): add
   ```
   &adreno_gpu_zap {
           firmware-name = "postmarketos/a512_zap.mbn";
   };
   ```
   This matches the installed package path and the driver's bare-name lookup
   (`adreno_gpu.c:75-78`). Alternative: keep the DT and ship a symlink
   `/lib/firmware/a512_zap.mbn -> postmarketos/a512_zap.mbn` from the device
   package; the DT override is smaller and self-documenting.
2. **Read on device:** `ls -l /lib/firmware/qcom/a530_pm4.fw
   /lib/firmware/qcom/a530_pfp.fw`; if absent, the image was stale and a forced
   rebuild is the fix, not a patch. `dmesg | grep -iE 'adreno|a5xx|zap|gpu'`
   should show the a5xx GPU id and, after the fix, a successful zap load or an
   explicit SECVID fallback.
3. **CI verification:** `DTS check` decodes the built DTB and asserts the
   `zap-shader` child's `firmware-name` is `postmarketos/a512_zap.mbn` (same
   style as the modem-node assertion in `PROGRESS.md:241-251`).
4. **Device verification:** `/dev/dri/renderD128`, no firmware error in dmesg,
   `kmscube` or `glmark2-es2` renders. Level L2 for the DT change.

### WAY-007 (modem control plane) — restore access, then the early-IPA test

1. **Blocked on access.** The target answers ping but not SSH, and the host's
   serial is a different Wayne (`PROGRESS.md:1038-1040`). Human action is
   required before any further test: restore the target's SSH or attach serial
   to the target itself. Do not flash again blind.
2. **Already-staged change** (`modules-initfs:7`, `ipa`): build a run-pinned
   image and, before flashing, verify the stage-1 initramfs contains
   `ipa.ko.zst` and lists `ipa` in `initramfs.load` (the `PROGRESS.md:997-1030`
   method; the same check passed for build 50213470933).
3. **Flash procedure (L3, human gate):** fresh full 64 MiB `p58` backup,
   verify its hash against a fresh read, `tools/patch-boot-cmdline.py` for the
   live UUIDs, exact-length readback match. Never touch p61/p64 for this test.
4. **Device verification after boot:**
   - `dmesg | grep -iE 'ipa|rmnet|modem|q6v5|qrtr'` and check IPA loads
     **before** the modem starts;
   - `ip link` for `rmnet_ipa0`/`wwan0`;
   - `mmcli -L`, `mmcli -m 0`, and `qmicli -d qrtr://0 --dms-get-ids`;
   - if no netdev, capture `unexpected init_completed response` and the IPA
     sysfs endpoint table; do not unload the module until `1e888dc` (BAM
     teardown) is built.
5. **Independent control-plane check (no netdev needed):** SMS can be
   exercised directly with `qmicli --wms-...` against `qrtr://0` if the WMS
   service is present; that separates "MM won't create the modem without a net
   port" from "the modem services are broken".
6. **Do not** repeat the remoteproc stop/start experiment: it hung and broke
   QMI (`PROGRESS.md:928-939`).

---

## 5. Risks and rollback

| change | risk | rollback |
|---|---|---|
| Add `linux-firmware-qca` | Generic NVM may overwrite a device-specific BD address; a wrong NVM can make BT unstable | Remove the package and the `qca/` files; the vendor partition copy is untouched |
| Replace `board-2.bin` with the `0x6C` variant | A bad checksum makes the WLAN firmware re-init-loop; a wrong image could reduce TX power | Keep the original 480048-byte blob (sha256 `549f68bd…`) and restore it; it is also inside the jasmine APK |
| GPU zap DT override | If the file is wrong, the zap load fails exactly as today (driver falls back); low risk | Revert the one line; no partition is written |
| Early IPA in initramfs | IPA loading earlier can hang the boot or change modem init order; the previous test already hung once | Boot the verified backup p58; the 64 MiB pre-test image stays on `/boot`; never write p64 |
| Modem DMS oneshot | Changing modem state at boot could race ModemManager | Disable the unit; it only acts on an explicitly observed `shutting-down` state |

General rules that apply to all of the above: every flash is preceded by a full
`p58` backup whose hash is checked against a fresh read; no experiment writes
`p61`/`p64`; a green CI run is not evidence until the artifact is read.

---

## 6. Board card updates

Proposed text for each card's "Fix report" section (do not edit the cards from
this worker; this is the content to paste).

**WAY-003 (firmware loading paths)**
- Status: in progress, blocked on phone access for the acceptance inventory.
- Done offline: full requested-firmware → source map (report §1.6). Confirmed
  from APKs that the jasmine package ships a 60-byte `firmware-5.bin` stub and
  `a512_zap.mbn` under `postmarketos/`, and that `firmware-qcom-adreno-a530`
  ships `qcom/a530_pm4.fw`/`a530_pfp.fw`.
- Remaining: one on-device `dmesg | grep 'Direct firmware load'` inventory;
  then add `linux-firmware-qca` if BT files are absent.
- Needs a human: phone access.

**WAY-005 (Wi-Fi)**
- Status: driver/radio proven working on device; regulatory domain unmeasured.
- New evidence: BDF container is generic (25 images); the CN pin only applies
  if the QMI board id is `ff`. `wireless-regdb` and `iw` are now dependencies.
- Next: record `qmi ... board_id` and `iw reg get`; only then decide on the
  `0x6C` BDF.
- Needs a human: one booted image.

**WAY-006 (Bluetooth)**
- Status: controller proven (`hci0`, BD `02:00:5D:5E:9C:D2`); patch/NVM not
  proven and no package supplies it. `hci_qca` silently falls back to ROM
  firmware when `qca/crbtfw21.tlv` is missing.
- Next: add `linux-firmware-qca` (or vendor NVM), verify the files in the
  rootfs, then pair + audio.
- Depends on WAY-005 per the board, but the firmware fix is independent; do not
  wait for the BDF decision.

**WAY-022 (GPU)**
- Status: GPU binds; firmware incomplete.
- New finding (certain): DT requests `a512_zap.mbn` while the package installs
  `postmarketos/a512_zap.mbn`; the driver uses the name verbatim.
- Next: one-line wayne DT override, DTS-check assertion, on-device
  `ls` of `qcom/a530_pm4.fw` and dmesg.

**WAY-007 (modem control plane)**
- Status: QMI DMS/UIM/IMEI work; ModemManager cannot create the modem without
  an IPA net port; no rmnet/wwan netdev.
- Blocked: the target is unreachable after the last boot-only flash; the host
  serial belongs to another Wayne.
- Next: restore target access, then the staged early-IPA initramfs test with a
  fresh `p58` backup. Do not repeat remoteproc stop/start.
- Needs a human: restore SSH or attach serial to the target.
