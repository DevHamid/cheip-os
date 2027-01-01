# Modem + mobile data — bring-up plan for wayne (Mi 6X)

Prepared 2026-12-26, **not executed on a phone**. Every number below is a line
quoted from the checked-out tree, from the IPA patches in this repo, or from a
dated evidence note; none of it is a live measurement of this build. The
companion probe `tools/modem-data-probe.sh` is `dash -n` clean, and thirteen
fixture scenarios plus one assertion (healthy probe/connect, crashed modem,
missing DT node, missing netdev, silent ModemManager, connect without an
address, failed connect, failed ping, zero-counter ping, failed QMI read, empty
QRTR, vermagic mismatch, and "insmod was not called on a vermagic mismatch")
were exercised on a PC against a fixture tree with stubbed tools. Nothing has
run on hardware.

Scope: the modem **control plane** (remoteproc, QRTR/QMI, ModemManager) and the
**IPv4 data path** through `ipa2_lite`/`rmnet_ipa0`. Not calls (voice needs
ADSP audio), not SMS delivery, not IPv6, not suspend/resume of IPA, not SSR
recovery, not throughput.

## 0. What can be read offline, and what cannot

| Source | Visible here? | Used for |
|---|---|---|
| `/opt/data/cheip-os-work/kernel-src` — Linux **7.2.15**, arm64 DTS | yes | `remoteproc_mss`, glink edge, smp2p, rmtfs carveout |
| `kernel/0012-net-Add-the-Qualcomm-IPA-2.X-lite-driver.patch` | yes | driver behaviour, netdev names, QMI service, probe messages |
| `kernel/0013-net-ipa2-lite-Safety-switch-and-modem-ordering.patch` | yes | `enable` switch, version-register guard, modem restart |
| `kernel/0017-arm64-dts-qcom-xiaomi-wayne-Add-the-IPA.patch` | yes | the `ipa@14780000` node (the node is **not** in mainline) |
| `kernel/config-additions` | yes | `CONFIG_QCOM_IPA2_LITE=m` and why it is a module |
| `MODEM.md`, `IPA-DATA.md` | yes | 2026-12-21 crash, 2026-12-24 ModemManager rejection, OpenWrt reference |
| `triage/2026-12-24-raw-status-page.txt` (serial 884402d) | yes | the last live state: remoteproc running, `qrtr-lookup` services, `mmcli -L` empty, no `rmnet_ipa0` |
| a phone, the flashed image, `rmnet_ipa0` traffic | **no** | everything the probe is for |

Anything marked **[audit]** is a claim from an earlier note whose source was not
re-read for this plan. The driver source is read from the patch text, not from a
built tree, so "what the driver does" is only as good as those patches.

## 1. The target, quoted

### 1.1 Modem remoteproc (`sdm630.dtsi`, in the 7.2.15 tree)

| Property | Value | Line |
|---|---|---|
| node | `remoteproc_mss: remoteproc@4080000` | 951 |
| compatible | `"qcom,sdm660-mss-pil"` | 952 |
| reg / reg-names | `<0x04080000 0x100>, <0x04180000 0x40>` / `qdsp6`, `rmb` | 953–954 |
| interrupts | wdog `GIC_SPI 448`, fatal/ready/handover/stop-ack/shutdown-ack from `modem_smp2p_in` 0/1/2/3/7 | 956–967 |
| clocks | `iface, bus, mem, gpll0_mss, snoc_axi, mnoc_axi, qdss, xo` | 969–984 |
| power domains | `RPMPD_VDDCX`, `RPMPD_VDDMX` | 994–996 |
| memory-region | `mba_region`, `mpss_region`, `mdata_mem` | 998 |
| status | `"disabled"` in the SoC dtsi | 1000 |
| glink-edge | IRQ `GIC_SPI 452`, label `modem`, mbox `apcs_glb 15`, remote-pid 1 | 1002–1007 |

Board enablement: `sdm660-xiaomi-jasmine.dts:351-355` sets
`firmware-name = "mba.mbn", "modem.mdt"` and `status = "okay"`; wayne includes
that file (`sdm660-xiaomi-wayne.dts:10`), so it inherits both. The modem's
storage carveout is `rmtfs_mem: memory@85e00000` (2 MiB, `qcom,rmtfs-mem`,
client-id 1, VMID MSS_MSA) at `sdm630.dtsi:369-376`; the smp2p pair is
`smp2p-mpss` (`qcom,smem = <435>, <428>`) at `sdm630.dtsi:465-481`.

### 1.2 The IPA node (patch 0017; not in mainline)

| Property | Value |
|---|---|
| node | `ipa: ipa@14780000` in `sdm630.dtsi`, `status = "disabled"` |
| compatible | `"qcom,ipa-lite-v2.6"` — matches `ipa_match[]` in patch 0012 |
| reg | `<0x14780000 0x4f000>` |
| clocks | `<&rpmcc RPM_SMD_IPA_CLK>` (one clock, name-less) |
| interrupts | SPI 333 edge (`ipa`), SPI 432 level (`dma`) |
| interconnects | `a2noc MASTER_IPA → bimc SLAVE_EBI`, `a2noc MASTER_IPA → snoc SLAVE_IMEM`, `gnoc MASTER_APSS_PROC → snoc SLAVE_IPA`; names `ipa-mem`, `ipa-imem`, `cpu-cfg` |
| iommus | `anoc2_smmu` stream IDs `0x19c0`, `0x19c2` |
| modem-remoteproc | `<&remoteproc_mss>` |
| board override | `&ipa { status = "okay"; }` in `sdm660-xiaomi-wayne.dts` |

The driver (`ipa2_lite`, `CONFIG_QCOM_IPA2_LITE=m`) registers a platform driver
named **`ipa`** and creates the netdev **`rmnet_ipa0`** (`ipa_create_netdev`,
patch 0012), plus `ipa_lan%d` (the LAN endpoint) and `ipa_lo%d` (test mode
only). ModemManager's `qcom-soc` plugin accepts only a
net port whose driver is `ipa` or `bam-dmux` **[audit: MODEM.md, 1.22.0:128 and
1.25.95-dev]** — the driver name is therefore part of the data path, not a
detail.

Two probe behaviours matter at run time (patch 0013):

- `ipa2_lite.enable=0` makes probe return `-ENODEV` before touching the block.
- If the modem remoteproc is already **running**, probe shuts it down, lays out
  the IPA SRAM, then boots it again; if the remoteproc does not exist yet,
  probe defers. So loading the module after boot costs one modem restart.

The driver answers the modem's IPA QMI handshake (host service `0x31`,
instance 1; modem service `0x31`, instance 2). The Kconfig help states the
point: without an IPA driver the SDM660 modem firmware "stops with an IPA
assertion some minutes after it has registered" (patch 0012, Kconfig). That is
exactly the 2026-12-21 observation below, and it is why a control-plane-only
boot is not a stable state.

### 1.3 What the last live sessions established

- **2026-12-21** (serial 884402d, `7.2.15-sdm660`): the modem booted
  ("remote processor modem is now up" at t=27 s), then at t=185 s the firmware
  hit `ps_logging_helper.c:1043:Assertion failed at C253DB0A, function:
  C253E165`, remoteproc handled crash #1 and IPA logged a `transaction timeout
  (ch3, ...)`. `mmcli -L` was empty; no `rmnet_ipa0`; no `/dev/wwan*`. The
  module was not in that image.
- **2026-12-24**: QRTR itself is proven on the mainline image. `qrtr-lookup`
  lists the modem's node-0 services (DMS 2:80, WDS 1:71, UIM 11:64, Voice 9:59,
  NAS 3:60); `qmicli -d qrtr://0 --dms-get-ids` answers. `mmcli -L` is empty
  and ModemManager's debug log says `couldn't create modem for device
  'qcom-soc': Failed to find a net port in the QMI modem`. That is a hard gate
  in `mm-base-modem.c` (line 1519 at 1.22.0, 1688 at 1.25.95), not a config
  knob: a QMI modem with no net port is discarded.
- **2026-12-25** (ImmortalWrt 24.10, vendor 4.19): the healthy reference. With
  a vendor IPA net port present, MM 1.22.0 lists the modem, `mmcli -m 0` shows
  `qrtr0 (qmi)` + `rmnet_ipa0 (net)`, `state connected`, `access tech lte`,
  and the default bearer is up on `rmnet_data0` with an address and traffic.
  That is the shape to expect here, not a promise of the same names.

## 2. Check order

Each gate is reported by the probe in this order; the exit code names the first
gate that failed, so a failure is unambiguous without reading the whole report.

1. **Root and identity.** Kernel release, cmdline, uptime, and the config
   symbols (`CONFIG_QCOM_IPA2_LITE`, `Q6V5_MSS`, `RMTFS_MEM`, `QRTR`,
   `QRTR_SMD`, `RMNET`, `QMI_HELPERS`).
2. **Device tree.** `ipa@14780000` with `qcom,ipa-lite-v2.6` and status okay;
   `remoteproc@4080000` with `qcom,sdm660-mss-pil`, firmware-name and glink
   edge; `smp2p-mpss`; `rmtfs_mem`.
3. **Firmware.** The `firmware_class` path and `modem.mdt`/`mba.mbn` under it
   (the loader mounts the phone's own `modem`/`apnhlos` partitions).
4. **Modem remoteproc.** The `4080000.remoteproc` state must be `running`;
   dmesg for "now up", the assertion signature, and the restart warning.
5. **Services.** `rmtfs`, `tqftpserv`, `dbus`, `modemmanager`; the
   `/etc/wayne-modem-control-plane` marker.
6. **QRTR/QMI.** `qrtr-lookup` must list nodes; `qmicli -d qrtr://0
   --dms-get-operating-mode` must answer. The IPA host service `0x31` can only
   appear after step 7.
7. **IPA.** Module loaded (udev or `/tmp`), vermagic matches, platform device
   `14780000.ipa` bound to `ipa`, `IPA version register` read, SSR notifier
   registered, netdev `rmnet_ipa0` with driver `ipa`.
8. **ModemManager.** `mmcli -L` must list `Modem/N`. With `rmnet_ipa0` present
   and this empty, the failure is the net-port gate (exit 5).
9. **Data (connect mode only).** `mmcli --simple-connect`, an IPv4 address on
   `rmnet_ipa0`, then 20 × 1300-byte pings with both counters moving.

Probe mode stops at 8. A probe-mode 0 means "the stack objects are present and
ModemManager accepted the modem" — **not** "data works". Only connect mode
proves packets.

## 3. Exact command sequence

The phone hop is `wayne-connect.sh ssh` (owner's PC → `cheip@172.16.42.1`,
identity-checked; see `AGENTS.md`). The runner is transferred base64-encoded so
no quoting layer can truncate it, the same pattern as `venus-decode-probe.sh`.

### 3.1 Before flashing: does the image even carry the node and the module?

`origin/main` has patch 0017 and the module config, but the published image is
only evidence after it is read. Both checks are offline (no phone):

```sh
gh release download ports --repo DevHamid/cheip-os -p xiaomi-wayne-manifest.json --clobber
python3 tools/pull-image-file.py --manifest xiaomi-wayne-manifest.json \
    --partition-scan /dtbs/qcom/sdm660-xiaomi-wayne.dtb --out /tmp/wayne.dtb
grep -aq 'qcom,ipa-lite-v2.6' /tmp/wayne.dtb && echo "DTB: IPA node present" \
    || echo "DTB: NO IPA NODE - do not expect step 7 to pass"

python3 tools/pull-image-file.py --manifest xiaomi-wayne-manifest.json \
    --ls /usr/lib/modules/7.2.15-sdm660/kernel/drivers/net/ipa2-lite
python3 tools/pull-image-file.py --manifest xiaomi-wayne-manifest.json \
    --partition-scan /usr/lib/modules/7.2.15-sdm660/kernel/drivers/net/ipa2-lite/ipa2_lite.ko.zst \
    --out /tmp/ipa2_lite.ko.zst --modinfo
#   vermagic=7.2.15-sdm660 SMP preempt mod_unload aarch64
#   name=ipa2_lite
```

The 2026-12-25 baseline found the installed image's DTB had **no** ipa node and
`/lib/modules` had only mainline `ipa.ko` (v3.x). That is what this preflight is
for: a build without 0017 will make the probe exit 4 with "no ipa@14780000
node", and no amount of module pushing fixes it.

### 3.2 Flash, boot, push the probe

```sh
# identity gate first: product wayne, serial 884402d (AGENTS.md)
fastboot boot xiaomi-wayne-boot.img        # same build as the module below
# on the phone, after it answers on 172.16.42.1:
uname -r                                   # must be 7.2.15-sdm660
zcat /proc/config.gz | grep IPA2_LITE      # CONFIG_QCOM_IPA2_LITE=m
ls /proc/device-tree/soc*/ | grep ipa      # ipa@14780000 must be there
```

```sh
S=/opt/data/skills/infrastructure/wayne-live-debug/scripts
CMD="echo $(base64 -w0 devices/xiaomi-wayne/tools/modem-data-probe.sh) | base64 -d > /tmp/modem-data-probe.sh; chmod 755 /tmp/modem-data-probe.sh"
$S/wayne-connect.sh ssh "$CMD"

# if udev did not autoload the module from the DT modalias, carry it over:
$S/wayne-connect.sh ssh 'cat > /tmp/ipa2_lite.ko.zst' < /tmp/ipa2_lite.ko.zst
```

`CONFIG_QCOM_IPA2_LITE=m` is deliberate (a built-in IPA hung this SoC's boot;
`kernel/config-additions:97-106`), and the config comment says udev loads it
from the device-tree modalias. The probe accepts either: already loaded, or a
`.ko`/`.ko.zst` in `/tmp`, or `modprobe ipa2_lite` when the installed tree
matches. It refuses a module whose vermagic is not this kernel.

### 3.3 Run it (probe first, then connect)

```sh
# probe: read-only plus the one module load; never prompts
$S/wayne-connect.sh ssh "printf '#!/bin/sh\necho <owner-password>\n' > /tmp/a.sh; chmod 700 /tmp/a.sh; SUDO_ASKPASS=/tmp/a.sh sudo -A sh /tmp/modem-data-probe.sh; echo rc=\$?"

# pull the report in the same session (phone /tmp is tmpfs)
$S/wayne-connect.sh ssh "cat /tmp/modem-probe-report.txt" > modem-probe-report.txt

# data test: creates a bearer, pings, disconnects unless KEEP=1
$S/wayne-connect.sh ssh "printf '#!/bin/sh\necho <owner-password>\n' > /tmp/a.sh; chmod 700 /tmp/a.sh; SUDO_ASKPASS=/tmp/a.sh sudo -A env APN=internet sh /tmp/modem-data-probe.sh connect; echo rc=\$?"
```

The script never prints the owner password; the `SUDO_ASKPASS` file is the same
pattern as `VENUS-DECODE.md`. Delete `/tmp/a.sh` after the session.

### 3.4 Run it a second time, at t > 5 min

The 2026-12-21 assertion happened at **t=185 s**, not at boot. A first pass at
t≈60 s can be green and the modem can still die later. After the first pass:

```sh
$S/wayne-connect.sh ssh "printf '#!/bin/sh\necho <owner-password>\n' > /tmp/a.sh; chmod 700 /tmp/a.sh; SUDO_ASKPASS=/tmp/a.sh sudo -A sh /tmp/modem-data-probe.sh; echo rc=\$?"
```

or, for one session that watches the whole window:

```sh
SOAK=180 sh /tmp/modem-data-probe.sh connect
```

`SOAK` sleeps after the ping and re-reads the modem state; a modem that leaves
`running` during the soak fails the run (exit 4) instead of passing quietly.

Exit codes: `0` stack ready (probe) / packets moved both ways (connect), `2`
not root, `3` no modem node, `4` no data node or a step failed, `5` silence.

Manual equivalent if the script cannot be pushed:

```sh
cat /sys/class/remoteproc/*/state
qrtr-lookup
qmicli -d qrtr://0 --dms-get-operating-mode
cat /sys/class/net/rmnet_ipa0/device/driver     # must say ipa
mmcli -L
mmcli -m 0 --simple-connect="apn=internet,ip-type=ipv4"
ip -4 addr show dev rmnet_ipa0
ip route get 8.8.8.8
ping -c 20 -s 1300 8.8.8.8
cat /sys/class/net/rmnet_ipa0/statistics/{tx,rx}_packets
dmesg | grep -iE 'ipa2|ipa-lite|14780000.ipa|rmnet|q6v5|assert'
```

## 4. Silence vs error — how to read the report

"Silence" is the dangerous outcome: every tool exits 0, the report looks calm,
and the layer that was supposed to work is absent. "Error" is the easy outcome.
Match the report against this table before drawing any conclusion.

| Observation | Meaning | Next step |
|---|---|---|
| exit 3, no `remoteproc@4080000`, no dmesg mention | the DTB has no modem node, or it is disabled | `ls /proc/device-tree/soc*/ \| grep remoteproc`; check the image DTB offline (§3.1); this is a DT/build problem, not a driver one |
| exit 3, state `crashed`/`attached`, dmesg has `Assertion failed`/`ps_logging_helper` | the firmware asserted — the 2026-12-21 signature, expected when no IPA driver answered the handshake | §7: get `ipa2_lite` loaded **before** judging the modem; rerun |
| exit 3, state `offline`/`attached`, no assertion | the modem never booted (MBA/firmware/rmtfs); the probe waits `WAIT_MODEM` (60 s) before saying so | dmesg `q6v5\|mba\|mpss`; `ls /lib/firmware/msm-firmware-loader/mnt/modem/image/`; `rc-service rmtfs status` |
| exit 3, state `running`, `qrtr-lookup` empty | the modem is up but the glink/smp2p edge is not carrying QRTR | dmesg `glink\|smp2p\|qrtr`; check `smp2p-mpss` in the DT; this is DTS/transport, not IPA |
| exit 3, `qrtr-lookup` non-empty but `qmicli --dms-get-operating-mode` fails | the node exists but the modem's QMI services are gone (crash after the state was read) | rerun once; if it repeats, dmesg assertion + §7 |
| exit 4, config has no `CONFIG_QCOM_IPA2_LITE` | wrong kernel: the image was built without 0012–0017 | flash a build whose config has `=m`; do not chase the driver |
| exit 4, no `ipa@14780000` / status `disabled` | patch 0017 missing from the DTB, or the `&ipa` override missing | preflight the DTB (§3.1); a module cannot create its own DT node |
| exit 4, no module in `/lib/modules` and none in `/tmp` | the module did not travel with the boot | pull it from the same build (`pull-image-file.py`), push to `/tmp`; check the vermagic line |
| exit 4, `module was built for X, this kernel is Y` | RAM-booting a CI boot image while the rootfs carries the release kernel's modules | use the module from the **same run** as the boot image; the probe refuses the mismatch instead of loading it |
| exit 4, `14780000.ipa` exists, no `driver`, dmesg `modem remoteproc not ready` | probe deferred because the remoteproc was not registered yet (patch 0013) | wait/rerun; check `/sys/kernel/debug/devices_deferred`; the driver retries when the rproc appears |
| exit 4, dmesg `IPA registers not readable` (`0xffffffff`) | the bus/clock does not reach the block; the driver stopped before writing | check the `ipa` clock in `clk_summary`, the a2noc/bimc interconnect votes, and the SMMU; do not retry blindly |
| exit 4, `14780000.ipa` bound but no `rmnet_ipa0` | netdev creation failed (IPA QMI setup or SSR notifier) | dmesg `failed to register SSR notifier\|qmi`; this is a driver bug to report, not a userspace fix |
| exit 4, netdev driver is not `ipa` | ModemManager's plugin gate will reject the data port even if MM lists the modem | check which build produced the netdev; upstream MM accepts only `ipa`/`bam-dmux` |
| exit 4, `mmcli -L` rc != 0 | ModemManager/dbus/polkit is not running | `rc-service dbus polkit modemmanager status`; `cat /etc/wayne-modem-control-plane` |
| exit 4, `mmcli --simple-connect` fails | no SIM, wrong APN, not registered, or the bearer was refused | `mmcli -m 0` (SIM/state), `qmicli --uim-get-card-status`, `--nas-get-serving-system`; the MM error text is in the report |
| exit 4, ping fails but `tx_packets` moved | uplink left the phone, no return path (APN/routing/upstream), not an IPA bug | check `ip route`, `ip -s link`, the APN, and whether the target is reachable from another interface |
| exit 5, `rmnet_ipa0` exists, `mmcli -L` says "No modems were found" | the netless-QMI gate: MM discarded the modem because it found no net port | check `readlink /sys/class/net/rmnet_ipa0/device/driver` (must be `ipa`); MM debug log `Failed to find a net port`; this is the current pre-IPA failure, now with the netdev present |
| exit 5, connect rc 0, no IPv4 address | MM says connected but no IP config landed on the interface | `mmcli -b <bearer>`; `ip addr`; the bearer may be IPv6-only or the IP config failed |
| exit 5, ping rc 0 but `tx_delta`/`rx_delta` 0 | the reply came from another interface, not `rmnet_ipa0` | `ip route get 8.8.8.8`; the script adds one host route when needed and removes it; if it could not, add it by hand and rerun |
| exit 5, probe mode, everything else PASS | objects present, but no proof of data | run `connect`; probe mode deliberately does not move packets |
| exit 0, probe mode | the stack objects are present and MM accepted the modem | run `connect`; then run the whole probe again after 5 min (§3.4) |
| exit 0, connect mode | address + both counters moved | run the second pass at t > 5 min to catch the delayed assertion |
| `modem is already running, restarting it after the IPA setup` in dmesg | expected when the module is loaded after boot (patch 0013) | not an error; the modem drops for ~20–30 s and comes back; the probe waits |
| `rmnet_ipa0` exists but operstate `down`, counters 0 | normal before the IPA QMI handshake completes (`netif_device_detach` until `modem_ready && uc_loaded`) | wait; if it never attaches, look for `error on BAM pipe`/`cmd ... unexpected status` |
| empty `dmesg` after a successful bind | normal: the driver logs the version register once and then is quiet | do not read silence as failure; use the sysfs/netdev evidence |
| `qmicli --wms-get-supported-messages` → QMI error 71 | the firmware does not implement that Get; a protocol refusal, not a transport failure | ignore for this kit; SMS is out of scope |

Silence that is **normal** and must not be read as failure:

- no `ipa` line in the boot dmesg before the module is loaded — the module is
  `=m` and may be loaded by udev later;
- `mmcli -L` empty **before** `rmnet_ipa0` exists — that is the documented
  net-port gate, not a second bug;
- no `venus`/IPA debugfs directory — this driver has no debugfs;
- `qrtr-lookup` not listing service 49 before step 7 — the IPA host service is
  registered by the module, not by the modem.

## 5. Reading the numbers

- `tx_packets` on `rmnet_ipa0` counts frames the driver handed to IPA, not
  frames the modem transmitted; `rx_packets` counts frames IPA delivered to the
  stack. Both moving is the pass; one moving is a half-path.
- The ping is 20 × 1300-byte ICMP (the uplink BAM reproduction from
  `t_dd344171`): `-s 1300` keeps the frame under the 1500 MTU while exercising
  the BAM descriptor path. 0% loss and both deltas > 0 is a real packet up.
  Anything less is not.
- `ip -s link show rmnet_ipa0` errors/dropped are worth quoting next to the
  counters; a rising `tx_errors` with a flat `tx_packets` is a driver problem,
  not an APN one.
- Do not quote `tx_packets` as throughput. A throughput number needs a larger
  transfer and a longer window; this kit is a reachability test.
- The first seconds after `mmcli --simple-connect` are not representative:
  MM sets the address, the modem may still be registering, and the counters
  start at whatever the boot left. The probe reads the counters immediately
  before the ping and immediately after it, so the delta is the test.

## 6. If the modem does not come up (exit 3)

```sh
cat /sys/class/remoteproc/*/state
dmesg | grep -iE 'q6v5|remoteproc|mba|mpss|modem|glink|smp2p|qrtr'
ls -l /sys/class/remoteproc/*/firmware
cat /sys/module/firmware_class/parameters/path
ls -l /lib/firmware/msm-firmware-loader/mnt/modem/image/ | head
rc-service rmtfs status; rc-service tqftpserv status
qrtr-lookup
```

The 2026-12-21 baseline: "now up" at t=27 s, assertion at t=185 s. If the
assertion is present **and** the probe reports no bound `ipa2_lite`, do not
conclude "the modem is broken": the firmware is reacting to a missing IPA
handshake (patch 0012 Kconfig). Load the module (§7) and rerun. If the modem is
`running` and QRTR is empty, the failure is the glink edge (`smp2p-mpss`,
`apcs_glb 15`, `GIC_SPI 452`) — a DTS/transport problem, and the IPA driver
cannot help.

A manual restart (`echo start > /sys/class/remoteproc/remoteprocN/state`) hung
for >180 s on 2026-12-21 while the state stayed `crashed`; do not run it
unbounded. Use `timeout 30 sh -c 'echo start > ...'` and treat a hang as
evidence, not as a fix.

## 7. If the data path is missing (exit 4)

```sh
zcat /proc/config.gz | grep IPA2_LITE
ls /proc/device-tree/soc*/ipa@14780000 2>/dev/null || echo "no DT node"
cat /proc/device-tree/soc*/ipa@14780000/status 2>/dev/null
lsmod | grep ipa
modinfo ipa2_lite | grep -E 'vermagic|name'
ls -l /sys/bus/platform/devices/14780000.ipa/driver
cat /sys/kernel/debug/devices_deferred 2>/dev/null | grep ipa
dmesg | grep -iE 'ipa2|ipa-lite|14780000.ipa|IPA version|IPA registers|BAM pipe|SSR'
```

Order of likelihood, from the 2026-12-25 baseline:

1. the DTB has no node (image built before 0017, or 0017 did not apply);
2. the module is absent or from another build (vermagic);
3. probe deferred because the modem remoteproc was not ready (patch 0013);
4. the IPA block is unreachable (`0xffffffff`), which is clock/interconnect/
   SMMU, not a retry candidate.

`clk_summary` and the interconnect state need debugfs; mount it by hand
(`mount -t debugfs none /sys/kernel/debug`) and look for the `ipa` clock and
`ipa-mem`/`ipa-imem` paths. The probe does not mount it for you.

## 8. Cleanup and safety

- The probe writes only `/tmp`: the report `/tmp/modem-probe-report.txt` and a
  temporary directory it removes on exit. Delete the report after pulling it if
  the phone's tmpfs is tight.
- It never writes a partition, never reboots, never unloads a module. Unbinding
  or removing `ipa2_lite` **stops the modem** (the driver sets
  `suppress_bind_attrs` for exactly that reason); do not do it.
- Probe mode's only state change is the module load, which may restart the
  modem once. That drops any active call/data session; do not run it during
  one.
- Connect mode creates a bearer, may add one host route for the target, and
  removes both on exit unless `KEEP=1` (the route is always removed). If the
  session is killed, check `mmcli -m 0 --simple-disconnect` and `ip route`.
- `ipa2_lite.enable=0` on the kernel command line is the off switch if the
  driver ever needs to be kept away from the hardware on a boot.

## 9. Open items this plan cannot close offline

1. Whether udev actually autoloads `ipa2_lite` from the platform modalias on
   this image, and how long after boot the probe runs (the driver restarts a
   running modem).
2. Whether the next image's DTB carries `qcom,ipa-lite-v2.6` — the 2026-12-25
   published image did not. §3.1 is the gate; it is not a substitute for
   reading the build's DTB.
3. Whether the modem assertion disappears once IPA answers the handshake. The
   Kconfig says it should; the 2026-12-21 crash is the counter-example that
   motivated the driver. This is the main thing the first run decides.
4. Whether ModemManager 1.25.95 accepts the netdev in practice. Source says the
   plugin accepts driver `ipa` and the core gate is satisfied by any net port;
   the phone has not shown it.
5. Which APN the SIM needs (`APN=...`), and whether the SIM is provisioned for
   data at all.
6. Whether `rmnet_ipa0` is the final name on this driver build; the probe
   accepts any netdev whose driver is `ipa` except `ipa_lan*` (the LAN
   endpoint), so a renamed data port is still found.
7. IPv6, suspend/resume of IPA, SSR recovery, and throughput — out of scope.
8. Whether `qcom_qmi_helpers` is built in or a module on this image; the probe
   modprobes it before `insmod` and ignores "already loaded".
