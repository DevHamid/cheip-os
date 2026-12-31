# Wayne (Mi 6X) IPA / mobile data — load-and-test runbook (for right after the next flash)

Status: **offline plan, nothing run on a phone.** Every command and path below is
quoted from the checked-out tree (`devices/xiaomi-wayne/kernel/0012..0017`,
`kernel/config-additions`, `MODEM.md`, `IPA-DATA.md`) or from the merged
modem-data kit (PR #90). No live measurement is claimed here.

## 0. Scope, and why this is not a duplicate of PR #90

PR #90 (merged, commit `28a560b7`) shipped two things:

- `devices/xiaomi-wayne/tools/modem-data-probe.sh` — the **diagnostic engine**: one
  ordered pass over 8 gates (root/identity, DT, firmware, modem remoteproc,
  services, QRTR/QMI, IPA load+bind, ModemManager), plus a `connect` mode that
  opens a bearer and pings. Exit codes `0/1/2/3/4/5`, report
  `/tmp/modem-probe-report.txt`.
- `devices/xiaomi-wayne/research/MODEM-DATA-BRINGUP-PLAN.md` — the quoted facts and
  the silence-vs-error table.

**This file is the short load-and-test runbook, not a second probe.** Its job is
the three decisions the probe assumes or leaves implicit:

1. **Which `.ko` is the matching one** (§1) — the trap that "load `ipa.ko`" is
   wrong on sdm660.
2. **An offline preflight that gates the flash** (§2) — confirm the image carries
   the DT node and the right module *before* spending a reboot.
3. **The minimal happy path** load → `rmnet_ipa0` attach → data test (§4–§6), for
   when you do not want to run the full gate matrix.

Where a step fails, **do not improvise here — run the probe** (§7). The probe owns
diagnosis; this file owns the correct module identity, the bring-up ordering, and
the data-test acceptance. Do not run both "blind": they both load `ipa2_lite`, and
the second one will only report "already loaded".

## 1. The module identity gate: `ipa2_lite.ko`, **not** `ipa.ko`

The shorthand "load the matching `ipa.ko`" is a naming trap. Two different
drivers exist in this tree, and only one binds sdm660's IPA:

| | `ipa.ko` (mainline) | `ipa2_lite.ko` (wayne) |
|---|---|---|
| Kconfig | `CONFIG_QCOM_IPA` | `CONFIG_QCOM_IPA2_LITE=m` |
| Source | `drivers/net/ipa/` | `drivers/net/ipa2-lite/` (patches 0012–0016) |
| Binds | mainline IPA v3.x/4.x compatibles | `qcom,ipa-lite-v2.6` (hw-ver 6) |
| Works on sdm660? | **no** — cannot drive IPA v2.6L | **yes** — this is the one |
| DT node | n/a | `ipa@14780000` from patch 0017 |

Loading `ipa.ko` on wayne does nothing for the data path: its `ipa_match[]` has no
`qcom,ipa-lite-v2.6` entry, so it never probes `14780000.ipa` and never creates
`rmnet_ipa0`. `CONFIG_QCOM_IPA2_LITE` is `=m` **on purpose** (a built-in IPA hung
this SoC's boot — `kernel/config-additions:94-106`), so the module must travel with
the boot and must come from the **same build** as the running kernel.

How to tell them apart without guessing:

```sh
uname -r                                   # must be 7.2.15-sdm660
zcat /proc/config.gz | grep -E '^CONFIG_QCOM_IPA2_LITE|^CONFIG_QCOM_IPA'
#   CONFIG_QCOM_IPA2_LITE=m        <- the one we want (drivers/net/ipa2-lite)
#   CONFIG_QCOM_IPA=...            <- mainline v3.x (drivers/net/ipa); it may be
#                                     =m in the base config (the 2026-12-25 image
#                                     shipped ipa.ko), but it does NOT bind
#                                     qcom,ipa-lite-v2.6 - ignore it
lsmod | grep -E 'ipa2_lite|^ipa '          # 'ipa2_lite' = ours; 'ipa' = mainline
modinfo <file> | grep -E '^name|^vermagic' # name: ipa2_lite
```

**Filename caveat.** The Kbuild in patch 0012 is
`obj-$(CONFIG_QCOM_IPA2_LITE) += ipa2-lite.o` with `ipa2-lite-y := ipa.o ipa-qmi.o`.
Kbuild names the composite module after that object, so the on-disk file is
`ipa2-lite.ko` while the **module name** (`lsmod`, `modinfo name:`) is `ipa2_lite`
(Kbuild maps `-`→`_` for `KBUILD_MODNAME`). The repo's docs write the file as
`ipa2_lite.ko`; both `insmod /tmp/<file>` and `modprobe ipa2_lite` work either way,
and modprobe normalises `-`/`_`. Do not hardcode the filename in the preflight —
`--ls` the directory (§2) and use the name it prints.

## 2. Offline preflight — run this on the dev box **before** flashing

A build without patch 0017 (or with 0017 that failed to apply) has no DT node, and
no amount of module pushing fixes that. Confirm both the node and the module from
the same published image, with no phone attached:

```sh
gh release download ports --repo DevHamid/cheip-os -p xiaomi-wayne-manifest.json --clobber

# (a) does the image's DTB carry qcom,ipa-lite-v2.6 ?
python3 tools/pull-image-file.py --manifest xiaomi-wayne-manifest.json \
    --partition-scan /dtbs/qcom/sdm660-xiaomi-wayne.dtb --out /tmp/wayne.dtb
grep -aq 'qcom,ipa-lite-v2.6' /tmp/wayne.dtb \
    && echo "DTB: IPA node present" \
    || { echo "DTB: NO IPA NODE - stop; this build cannot bring the data path up"; }

# (b) which module file is in the image? (ipa2-lite.ko or ipa2_lite.ko)
python3 tools/pull-image-file.py --manifest xiaomi-wayne-manifest.json \
    --ls /usr/lib/modules/7.2.15-sdm660/kernel/drivers/net/ipa2-lite

# (c) lift it out and check the stamp before it is loaded anywhere
python3 tools/pull-image-file.py --manifest xiaomi-wayne-manifest.json \
    --partition-scan /usr/lib/modules/7.2.15-sdm660/kernel/drivers/net/ipa2-lite/ipa2_lite.ko.zst \
    --out /tmp/ipa2_lite.ko.zst --modinfo
#   expect: name=ipa2_lite
#           vermagic=7.2.15-sdm660 SMP preempt mod_unload aarch64
```

If (a) prints "NO IPA NODE", or (c) reports no `ipa2-lite/` module, **stop**: the
build, not the driver, is missing. A `ipa.ko`-only module tree is exactly the
2026-12-25 baseline and is the wrong driver (§1).

**Vermagic is the second gate.** The rootfs on the phone carries the *release*
kernel's modules; a RAM-booted CI `boot.img` is a different build. The pulled
module must carry the same `vermagic` as `uname -r` on the phone, or `insmod`
refuses it (`module was built for X, this kernel is Y`). When in doubt, pull the
module from the **same run** as the boot image.

## 3. Flash, identity gate, boot

Per `AGENTS.md`, the target is pinned by identity, never by convenience:

```sh
fastboot getvar product          # -> wayne
fastboot getvar serialno         # -> 884402d
# both must match before ANY write; else STOP.
fastboot boot xiaomi-wayne-boot.img    # the build whose module you pulled in §2
```

SSH is through the owner's PC hop (`wayne-connect.sh`, from the `wayne-live-debug`
skill), never a `192.168.1.x` unit and never a serial console. After the phone
answers on `172.16.42.1`:

```sh
$S/wayne-connect.sh ssh 'uname -r'                 # must be 7.2.15-sdm660
$S/wayne-connect.sh ssh 'zcat /proc/config.gz | grep IPA2_LITE'   # =m
$S/wayne-connect.sh ssh 'ls /proc/device-tree/soc*/ | grep ipa'   # ipa@14780000
```

## 4. Load the matching module

`CONFIG_QCOM_IPA2_LITE=m` means udev may autoload it from the DT modalias; if it
did, `lsmod` already shows `ipa2_lite` and you can skip to §5. Otherwise carry the
module over (the phone has no scp; ~200 KB is a fine `cat` transfer):

```sh
$S/wayne-connect.sh ssh 'cat > /tmp/ipa2_lite.ko.zst' < /tmp/ipa2_lite.ko.zst
$S/wayne-connect.sh ssh 'md5sum /tmp/ipa2_lite.ko.zst'   # must equal local md5sum
$S/wayne-connect.sh ssh 'zstd -d -f /tmp/ipa2_lite.ko.zst -o /tmp/ipa2_lite.ko'
```

Load it as root (`modprobe ipa2_lite` if `depmod` already indexed it; otherwise
`insmod` the extracted file):

```sh
# name-based, robust to the ipa2-lite.ko / ipa2_lite.ko filename difference:
$S/wayne-connect.sh ssh 'modprobe ipa2_lite' \
  || $S/wayne-connect.sh ssh 'insmod /tmp/ipa2_lite.ko'
$S/wayne-connect.sh ssh 'lsmod | grep ipa2_lite'
```

What to expect in `dmesg` right after the load:

- If the modem remoteproc is **already running** (the normal post-flash case),
  patch 0013 logs `modem is already running, restarting it after the IPA setup`,
  stops it, lays out the IPA SRAM, and boots it again — **one modem bounce,
  ~20–30 s**. That is expected, not an error; any active data/call session drops.
- `ipa2_lite.enable=0` on the cmdline makes probe return `-ENODEV` before touching
  the block — use it only if you deliberately want the driver kept away.

Do **not** `rmmod`/unbind `ipa2_lite` afterwards: the driver sets
`suppress_bind_attrs` because removal stops the modem.

## 5. Bring up `rmnet_ipa0`

The netdev is created at probe (`ipa_create_netdev`, name `rmnet_ipa0`), but probe
then calls `ipa_modem_set_present(dev, false)` → `netif_device_detach`. It is
**re-attached only after the IPA QMI handshake completes** (`modem_ready` = the
INIT_DRIVER response received **and** `uc_loaded`; patch 0012 `ipa_qmi`). So:

- `rmnet_ipa0` exists in `/sys/class/net` as soon as probe registers it, but stays
  detached and `operstate down` until the handshake finishes. **Do not** read that
  as failure, and do not loop on `ip link set up` — the link is brought up by the
  bearer in §6, not by hand.
- Confirm the two things that *are* stable at this point: the platform device is
  bound to the driver named `ipa`, and the data netdev's parent driver is `ipa`
  (ModemManager's `qcom-soc` plugin accepts only a net port whose driver is `ipa`
  or `bam-dmux`; a netdev with any other driver is rejected even if the modem is
  listed). `ipa_lan%d` is the LAN endpoint, not the data port.

```sh
# if the load restarted the modem (patch 0013), give it ~30 s to come back
sleep 30
ls -l /sys/bus/platform/devices/14780000.ipa/driver   # must point at .../ipa
ls /sys/class/net | grep -E 'rmnet_ipa0|ipa_lan'
readlink /sys/class/net/rmnet_ipa0/device/driver       # basename must be "ipa"
dmesg | grep -iE 'ipa2|ipa-lite|14780000.ipa|IPA version|qmi' | tail -20
```

`mmcli -L` should now list `Modem/N`. Before `rmnet_ipa0` exists it is empty by
design (the net-port gate) — that is the documented pre-IPA state, not a second
bug. If `rmnet_ipa0` is present but `operstate` is still `down`, that is normal
before §6; only a missing bind or a non-`ipa` driver is a failure here.

## 6. Data test

Once the bind is `ipa` and `mmcli -L` lists the modem (§5). If
`--simple-connect` returns "not registered" / "no network", wait and retry — the
modem may still be registering after the patch-0013 restart:

```sh
mmcli -m 0 --simple-connect="apn=${APN:-internet},ip-type=ipv4"
ip -4 addr show dev rmnet_ipa0           # a 10.x/29 address must appear
ip route get 8.8.8.8
TX0=$(cat /sys/class/net/rmnet_ipa0/statistics/tx_packets)
RX0=$(cat /sys/class/net/rmnet_ipa0/statistics/rx_packets)
ping -c 20 -s 1300 8.8.8.8               # 20 x 1300 B: the uplink BAM reproduction
TX1=$(cat /sys/class/net/rmnet_ipa0/statistics/tx_packets)
RX1=$(cat /sys/class/net/rmnet_ipa0/statistics/rx_packets)
echo "tx_delta=$((TX1-TX0)) rx_delta=$((RX1-RX0))"
```

**Acceptance = both counters moved and the ping had 0% loss.** A packet up means
`tx_packets` rises **and** replies come back. Anything less is not a packet up:

- ping fails, `tx_delta > 0` → uplink left the phone, no return path (APN/routing/
  upstream), not an IPA bug.
- ping "succeeds" but `tx_delta`/`rx_delta` are 0 → the reply came from another
  interface; check `ip route get 8.8.8.8`.
- `tx_delta > 0`, `rx_delta == 0` → half path; `dmesg | grep -iE 'ipa2|BAM pipe'`.

`tx_packets` is frames the driver handed to IPA, not throughput — do not quote it
as a speed number; this is a reachability test.

**Run it a second time at t > 5 min.** The 2026-12-21 failure was the firmware
asserting at t=185 s (`ps_logging_helper.c:1043`), *after* a clean boot. A first
pass at t≈60 s can be green and the modem can still die later. Re-read the
remoteproc state and `mmcli -L` after the window:

```sh
cat /sys/class/remoteproc/*/state       # must still be "running"
mmcli -L
dmesg | grep -iE 'assert|ipa2|ipa-lite|transaction timeout'
```

## 7. If a step is not green — hand it to the probe (do not re-diagnose here)

```sh
# push once, then: probe first, connect second
CMD="echo $(base64 -w0 devices/xiaomi-wayne/tools/modem-data-probe.sh) | base64 -d > /tmp/modem-data-probe.sh; chmod 755 /tmp/modem-data-probe.sh"
$S/wayne-connect.sh ssh "$CMD"
$S/wayne-connect.sh ssh 'sh /tmp/modem-data-probe.sh; echo rc=$?'
$S/wayne-connect.sh ssh 'cat /tmp/modem-probe-report.txt' > modem-probe-report.txt
```

Read the probe's exit code and report, then the matching row of
`research/MODEM-DATA-BRINGUP-PLAN.md` §4 (silence vs error). The one mapping worth
memorising:

| Probe exit | Means | Where this runbook fits |
|---|---|---|
| 0 (probe) | stack objects present, MM accepted the modem | run the data test (§6), then its second pass |
| 0 (connect) | address + both counters moved | second pass at t > 5 min |
| 3 | no modem node (remoteproc absent/crashed, or QRTR empty) | modem/glink problem, not IPA; see PR #90 §4/§6 |
| 4 | no data node or a step failed (config, DT, module, bind, netdev, qmicli) | check §1/§2 first; then PR #90 §4/§7 |
| 5 | silence: every command returned 0 but nothing moved | net-port gate / no address / counters flat — PR #90 §4 |

The probe never unbinds the driver and writes only `/tmp`; it is safe to run on a
booted phone. If `ipa2_lite` is already loaded from §4, the probe reports
"already loaded" and moves on.

## 8. Safety / cleanup

- Probe and this runbook write only `/tmp`; delete `/tmp/modem-probe-report.txt`
  and `/tmp/ipa2_lite.ko*` if the phone's tmpfs is tight.
- Never `rmmod`/unbind `ipa2_lite` (stops the modem). `ipa2_lite.enable=0` on the
  kernel cmdline is the off switch if the driver must be kept away from the block.
- Loading the module after the modem is up restarts it once (§4) — do not do it
  during an active call/data session.
- `connect`/`--simple-connect` is state-changing: it creates a bearer and may add
  one host route; disconnect (`mmcli -m 0 --simple-disconnect`) and check
  `ip route` if the session is killed.

## 9. Open items this plan cannot close offline

1. Whether udev autoloads `ipa2_lite` from the platform modalias on this image
   (and how soon — the driver restarts a running modem).
2. Whether the next image's DTB actually carries `qcom,ipa-lite-v2.6` — §2(a) is
   the gate; the 2026-12-25 published image did not.
3. The real on-disk module filename (`ipa2-lite.ko` vs `ipa2_lite.ko`); §2(b)
   `--ls` is the authority, and both `insmod` and `modprobe ipa2_lite` work.
4. Whether the modem assertion disappears once IPA answers the handshake — the
   main thing the first run decides.
5. Which APN the SIM needs (`APN=...`) and whether the SIM is data-provisioned.
6. IPv6, suspend/resume of IPA, SSR recovery, throughput — out of scope.
