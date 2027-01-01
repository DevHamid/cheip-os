# The modem on the Mi 6X — what mainline has, what it needs, what it costs

Status: **the control plane is in the image and checked there (ModemManager
1.25.95 over QRTR, runlevel hook included); the modem probe itself is still
waiting on a boot to observe it.** This file is the map, taken from the vendor tree
this phone actually shipped with (`DevHamid/LKGeek_sdm660`, branch
`cip136-boreonly`, `arch/arm64/boot/dts/vendor/qcom/sdm660.dtsi`) plus the
mainline tree, and corrected on 2026-12-15 after reading what the Mi A2 DTS and
the postmarketOS sdm660 packages actually do.

## Correction to an earlier claim

I said sdm660's IPA is v3.5.1 and therefore one data table away from working.
**Wrong.** The vendor DTS says:

```
ipa_hw: qcom,ipa@14780000 {
    qcom,ipa-hw-ver = <6>; /* IPA core version = IPAv2.6L */
```

sdm660 is **IPA v2.6L**. Mainline's IPA driver supports v3.1 and newer only
(`drivers/net/ipa/`). So the mobile data path is a new driver family, not a
table entry — see the verdict at the end.

## What mainline already has (checked in the 7.2.15 tree)

| piece | state |
|---|---|
| modem remoteproc | **present**: `qcom_q6v5_mss.c` has a `qcom,sdm660-mss-pil` compatible and a full `sdm660_mss` data block (mba.mbn, clocks, power domains, `need_mem_protection`) |
| glink + QRTR | present (`qcom_glink`, `qrtr`); edges exist for **CDSP and modem** |
| smp2p | present, both pairs (`smp2p-cdsp` and `smp2p-mpss` with smem `<435>, <428>`) |
| rmtfs, ModemManager, libqmi | packaged in pmaports / Alpine |
| modem node in DTS | **present and ENABLED on the Mi A2** — `sdm630.dtsi` (included by `sdm660.dtsi`) describes the MSS with `qcom,sdm660-mss-pil`, the vendor's halt offsets, carveouts and glink edge; `sdm660-xiaomi-jasmine.dts` turns it on with `firmware-name = "mba.mbn", "modem.mdt"`. wayne inherits that file |
| firmware delivery | **packaged**: `msm-firmware-loader` (a wayne dependency) mounts `apnhlos`, `bluetooth`, `modem`, `persist` read-only, symlinks `image/*` into a firmware path, creates `.mdt → .mbn` links and points `/sys/module/firmware_class/parameters/path` at it |
| modem userspace | **packaged**: wayne depends on `soc-qcom-sdm660-rproc`, whose dependencies are `rmtfs`, `rmtfs-openrc`, `tqftpserv`, `tqftpserv-openrc`, `msm-modem`, `qcom-diag`, `qcom-diag-openrc`, `bootmac` |
| rmtfs memory | **present**: `sdm630.dtsi` has `rmtfs_mem: memory@85e00000` (`compatible = "qcom,rmtfs-mem"`, `qcom,client-id = <1>`, `qcom,vmid = <QCOM_SCM_VMID_MSS_MSA>`) and the sdm660 config sets `CONFIG_QCOM_RMTFS_MEM=m` |
| IPA for data | **absent** for v2.x |

## The vendor map (values worth copying)

### Memory carveouts (no-map)

| region | address | size |
|---|---|---|
| modem firmware (`modem_fw_mem`) | `0x8ac00000` | `0x7e00000` (126 MiB) |
| mba (`pil_mba_mem`) | `0x94800000` | `0x200000` (2 MiB) |
| adsp | `0x92a00000` | `0x1e00000` |
| cdsp | `0x94a00000` | `0x600000` |

### MSS registers (`qcom,mss@4080000`)

| name | address | size |
|---|---|---|
| qdsp6_base | `0x04080000` | `0x100` |
| halt_q6 | `0x01f63000` | `0x8` |
| halt_modem | `0x01f65000` | `0x8` |
| halt_nc | `0x01f64000` | `0x8` |
| rmb_base | `0x04180000` | `0x40` |
| restart_reg | `0x00179000` | `0x4` |
| cxip_lm_vote_clear | `0x01fe5048` | `0x4` |

Mainline maps only two by name — `qdsp6` and `rmb` — and reaches the halt
registers through `qcom,halt-regs = <&syscon halt_q6 halt_modem halt_nc>`, so
those three go in as **offsets into a syscon**, not as their own `reg` entries.

### Clocks (vendor name → mainline name)

| vendor | mainline `clock-names` |
|---|---|
| `xo` (rpm XO) | `xo` (proxy) |
| `GCC_MSS_CFG_AHB_CLK` | `iface` |
| `GCC_BIMC_MSS_Q6_AXI_CLK` | `bus` |
| `GCC_BOOT_ROM_AHB_CLK` | `mem` (proxy) |
| `GPLL0_OUT_MSSCC` | `gpll0_mss` |
| `GCC_MSS_SNOC_AXI_CLK` | `snoc_axi` |
| `GCC_MSS_MNOC_BIMC_AXI_CLK` | `mnoc_axi` |
| `RPM_SMD_QDSS_CLK` | `qdss` (proxy) |

The driver's `sdm660_mss` data expects exactly `xo, qdss, mem` as proxy clocks
and `iface, bus, gpll0_mss, mnoc_axi, snoc_axi` as active clocks. The vendor
node has all eight. Voltage comes from `pm660l_s3` (cx) and `pm660l_s5` (mx),
i.e. `power-domains` on mainline.

### IPC

| what | value |
|---|---|
| ssctl instance id | `0x12` |
| watchdog interrupt | `GIC_SPI 448` |
| glink interrupt | `GIC_SPI 452`, mailbox `apcs_glb 15`, label `mpss` |
| smp2p interrupt | `GIC_SPI 451`, mailbox `apcs_glb 14`, smem `<435>, <428>` |
| glink channels | `IPCRTR` (this is QRTR — the QMI transport), `DS`, `glink_ssr` |
| firmware name | `modem` (`modem.mbn` + `mba.mbn`) |
| memory protect id | `0xF` |

## What the tree already has (and why my first attempt was wrong)

I first wrote a whole modem node into the board file. The device tree compiler
rejected it with `duplicate_label`: `sdm630.dtsi`, which `sdm660.dtsi`
includes, **already describes the MSS**, and its numbers match the vendor tree
exactly:

| item | upstream `sdm630.dtsi` | vendor `sdm660.dtsi` |
|---|---|---|
| compatible | `qcom,sdm660-mss-pil` | `qcom,pil-q6v55-mss` |
| qdsp6 / rmb | `0x04080000`, `0x04180000` | same |
| halt offsets | `<&tcsr_regs_1 0x3000 0x5000 0x4000>` | `0x1f63000`, `0x1f65000`, `0x1f64000` (same, as offsets) |
| mpss carveout | `mpss@8ac00000`, `0x7e00000` | same |
| mba carveout | `mba@94800000`, `0x200000` | same |
| glink edge | IRQ 452, `apcs_glb 15`, remote-pid 1, label `modem` | same |
| smp2p | smem `<435>, <428>`, IRQ 451, `apcs_glb 14` | same |
| clocks | iface, bus, mem, gpll0_mss, snoc_axi, mnoc_axi, qdss, xo | same eight |

So the platform description is not the gap, and neither is most of the
software. Corrected list of what is actually left, after reading the Mi A2 DTS
and the postmarketOS sdm660 packages on 2026-12-15:

1. ~~`status = "okay"` for this board~~ — **already done by the Mi A2 DTS**,
   which wayne includes. My first attempt wrote its own node with invented
   paths (`qcom/sdm660/wayne/mba.mbn`, `modem.mbn`); the correct values were
   already in the included file. Fixed on branch `wayne-modem`.
2. ~~Firmware placement~~ — `msm-firmware-loader` does it at boot from the
   phone's own `modem` and `apnhlos` partitions. Nothing to package.
3. ~~`rmtfs`~~ — pulled in by `soc-qcom-sdm660-rproc`, which wayne depends on.
4. ~~**`ModemManager`**~~ — **packaged on 2026-12-16**, see the section below.
   It is what turns a QRTR endpoint into a SIM, SMS and calls.
5. For calls: audio (voice runs through ADSP), which the port does not have.
   For data: IPA v2.6, which mainline does not have at all.

That is a much shorter road than "write a modem driver", and the honest risk is
unknown-unknowns in the firmware handshake, not missing code.

### The upstream node, verbatim (`sdm630.dtsi`)

```dts
remoteproc_mss: remoteproc@4080000 {
	compatible = "qcom,sdm660-mss-pil";
	reg = <0x04080000 0x100>, <0x04180000 0x40>;
	reg-names = "qdsp6", "rmb";
	qcom,halt-regs = <&tcsr_regs 0x3000 0x5000 0x4000>;

	interrupts-extended = <&intc GIC_SPI 448 IRQ_TYPE_EDGE_RISING>,	/* wdog */
			      <&modem_smp2p_in 0 IRQ_TYPE_EDGE_RISING>,	/* fatal */
			      <&modem_smp2p_in 1 IRQ_TYPE_EDGE_RISING>,	/* ready */
			      <&modem_smp2p_in 2 IRQ_TYPE_EDGE_RISING>,	/* handover */
			      <&modem_smp2p_in 3 IRQ_TYPE_EDGE_RISING>;	/* stop-ack */
	interrupt-names = "wdog", "fatal", "ready", "handover", "stop-ack";

	clocks = ...;		/* the eight above */
	clock-names = "xo", "iface", "bus", "mem", "gpll0_mss",
		      "snoc_axi", "mnoc_axi", "qdss";
	power-domains = <&rpmpd SDM660_VDDCX>, <&rpmpd SDM660_VDDMX>;
	memory-region = <&mpss_mem>;
	qcom,smem-states = <&modem_smp2p_out 0>;
	qcom,smem-state-names = "stop";
	qcom,ssctl-instance-id = <0x12>;
	qcom,sysmon-id = <0>;
	qcom,mem-protect-id = <0xf>;
	qcom,firmware-name = "modem";

	glink-edge {
		interrupts = <GIC_SPI 452 IRQ_TYPE_EDGE_RISING>;
		label = "modem";
		mboxes = <&apcs_glb 15>;
		qcom,remote-pid = <1>;
	};
};
```

Everything is a value from the table above; nothing here is guessed except the
exact `qcom,halt-regs` offsets, which need the TCSR syscon base confirmed in
the mainline tree first.

## Userspace (verified 2026-12-15, not assumed)

- `soc-qcom-sdm660-rproc` is a **subpackage of `soc-qcom-sdm660`** and describes
  itself as "Modem and Wifi services and configuration". Its dependencies:
  `bootmac`, `msm-modem`, `qcom-diag`, `qcom-diag-openrc`, `rmtfs`,
  `rmtfs-openrc`, `tqftpserv`, `tqftpserv-openrc`. wayne depends on it, so all
  of that is already installed.
- `rmtfs` serves the modem its storage partitions (`modemst1`, `modemst2`,
  `fsg`, `fsc`); `tqftpserv` serves firmware over TFTP as the modem requests
  it. Without the first the modem boots with empty radio config.
- Firmware comes from the phone's own partitions: `msm-firmware-loader` mounts
  `apnhlos`, `bluetooth`, `modem`, `persist` read-only under
  `/lib/firmware/msm-firmware-loader/mnt/`, symlinks `image/*` blobs into a
  target directory, and rewrites `/sys/module/firmware_class/parameters/path`.
  It also links every `*.mdt` to a matching `*.mbn`, which is why the DTS can
  say `modem.mdt` while some kernels ask for `modem.mbn`.
- `ModemManager` + `libqmi` talk QMI over the `IPCRTR` glink channel, i.e.
  QRTR. If `qrtr-lookup` does not list the modem, nothing else can work. This
  was the only userspace piece outside the dependency chain; it is now in it
  (next section).

## Control plane: ModemManager over QRTR (packaged 2026-12-16)

What was missing was not a driver. The kernel already carries everything the
modem needs to come up and be reachable; measured in the sdm660 config the port
builds from (`device/testing/linux-postmarketos-qcom-sdm660/config-postmarketos-qcom-sdm660.aarch64`
in pmaports, checked on 2026-12-16):

| symbol | line | meaning for this task |
|---|---|---|
| `CONFIG_QCOM_Q6V5_MSS=m` | 5989 | the modem remoteproc itself |
| `CONFIG_QCOM_RMTFS_MEM=m` | 6073 | the storage the modem asks for during boot |
| `CONFIG_QRTR=m`, `CONFIG_QRTR_SMD=m` | 1532–1533 | QRTR over the smp2p/glink edge — the QMI transport |
| `CONFIG_QRTR_TUN=m` | 1534 | not needed for the daemon, but `qrtr-lookup`'s helper path |
| `CONFIG_RPMSG_QCOM_GLINK_SMEM=y` | 6005 | the `IPCRTR` channel the qrtr node rides on |

No kernel change was made. The change is image-side, three files:

1. `pmaports/device-xiaomi-wayne/APKBUILD` — `depends` gains `modemmanager`
   **and** `modemmanager-openrc`, `dbus-openrc`, `polkit-openrc`. Evidence that
   this is the right package for QRTR and not MBIM: in the Alpine
   `edge/community` aarch64 index (`APKINDEX`, read 2026-12-16) `modemmanager`
   `1.25.95_git20261117-r0` depends on `so:libqrtr-glib.so.0`, and the packaged
   binary carries the QRTR bus watcher — `strings usr/sbin/ModemManager` in the
   downloaded apk prints `../src/mm-qrtr-bus-watcher.c`, `qrtr node %u added`,
   `qrtr services ready for node %u`, `qrtr node %u doesn't have required
   services to be considered a control node`. `mmcli` is in the same package
   (`cmd:mmcli` in the index `provides`). The three `-openrc` packages are
   listed by hand because their `install_if` did **not** fire in the image
   (see the scan below); `soc-qcom-sdm660-rproc-openrc` depends on
   `qcom-diag-openrc`/`rmtfs-openrc`/`tqftpserv-openrc` the same way.
2. `pmaports/device-xiaomi-wayne/device-xiaomi-wayne.post-install` — puts
   `dbus`, `polkit` and `modemmanager` in the `default` runlevel, makes the
   symlinks directly when `rc-update` is not on the path apk gives post-install
   scripts, and records what it did in `/etc/wayne-modem-control-plane`. The
   init scripts exist after the depends above but **no runlevel link comes with
   them**, and the ModemManager init script is `need dbus` and `need polkit`. Nothing in
   `postmarketos-base-openrc.post-install` enables dbus: its list is udev,
   devfs, bootmisc, hostname, hwclock, logbookd, modules, sysctl, tmpfs,
   unudhcpd, sshd, swapfile, zram, and the shutdown set. So the daemon would be
   installed, never started, and `mmcli -L` would say "No modems were found"
   with `remoteproc` reporting the modem `running` — a false negative that
   looks like a kernel fault. The hook is the same shape as
   `soc-qcom-sdm660-rproc-openrc.post-install`, which enables rmtfs, tqftpserv
   and diag-router for the modem's own file services.
3. `build.sh` — prints the built `device-xiaomi-wayne` apk's `depend` lines and
   its install hook into the run log. A green image is not proof that the
   dependency landed in the package the image installs.

### What the built image actually contains (scanned, not assumed)

Run 49715404651 published `xiaomi-wayne.img.xz` (117,362,276 B) and printed its
sha256 (`673ecf61…`); the copy that was scanned hashes to exactly that, so it is
that run's image. Streaming the decompressed 894 MB through a pattern search —
no mount, no root, nothing written to disk (`build/scan-image.py` in this
folder) — gives:

| bytes into the image | string | what it proves |
|---|---|---|
| 688,112,470 | `mm-qrtr-bus-watcher.c` | `/usr/sbin/ModemManager` is in the rootfs |
| 692,057,248 | `qrtr services ready for node` | the QRTR path is compiled into it |
| 517,511,932 | `mmcli` | the CLI for step 3 is there |
| 517,075,120 | `org.freedesktop.ModemManager1` | the D-Bus name it owns |

The first version of this change stopped at that evidence and would have failed
on hardware. The same scan found `/usr/sbin/ModemManager` present and
`/etc/init.d/modemmanager`, `/etc/init.d/dbus`, `/etc/init.d/polkit` **absent**
(no `ModemManager Daemon`, no `supervise-daemon`, no `/etc/init.d/dbus` anywhere
in the image) while the packages pulled in `apk-tools-static-3.0.12-r0`. The
`-openrc` subpackages carry `install_if` in the index
(`i: openrc modemmanager=1.25.95_git20261117-r0`) and were still not installed,
so the runlevel hook had nothing to link and the daemon would never have
started. That is why the three `-openrc` packages are now explicit depends
(`pkgrel=2`) — the lesson being that `install_if` is not a dependency, and a
package that is installed is not a service that runs.

### And the runlevel link, which a byte scan cannot see

A symlink lives in an inode, and inode data does not show up in the image
stream (control: `/etc/init.d/sshd`, which is in the default runlevel by
`postmarketos-base`, is not findable either). So the hook writes its own result
to `/etc/wayne-modem-control-plane`, and the scan reads that back. From run
49720443029 (image sha256 `2aa2e458…`, 894,435,328 B decompressed), verbatim:

```
wayne modem control plane
dbus: rc-update failed [/proc/self/fd/10: line 22: rc-update: not found]
dbus: linked -> /etc/init.d/dbus
polkit: rc-update failed [/proc/self/fd/10: line 22: rc-update: not found]
polkit: linked -> /etc/init.d/polkit
modemmanager: rc-update failed [/proc/self/fd/10: line 22: rc-update: not found]
modemmanager: linked -> /etc/init.d/modemmanager
```

Two things come out of that. `rc-update` is not on the `PATH` apk gives
post-install scripts in this image build, so **every** `rc-update add` in a
post-install — including the ones in `postmarketos-base-openrc.post-install` —
does nothing; that is a property of the builder, not of this device, and it is
worth knowing before blaming a service for not starting. And the runlevel entry
is one symlink, so the hook makes it directly when the helper declines. The
same image still carries all three init scripts, so the fallback has something
to link.

The last image built for this card, run 49722724070 (sha256 `f3f00974…`),
carries the same marker with all three `linked`, plus `qrtr-lookup`
(651,086,928) — the first command step 2 needs, which the earlier images did
not have, and `device-xiaomi-wayne-0.1-r5` in the apk database. That is the
state of the image side: everything a flash can show is in place, and nothing
in it has been seen on a phone yet.

### What is still unobserved (needs the flash)

The card's steps 2 and 3 are hardware observations and nothing here replaces
them. With a console image flashed:

```
cat /etc/wayne-modem-control-plane             # what the image build achieved
cat /sys/class/remoteproc/remoteproc*/state      # expect "running" for the modem
dmesg | grep -iE "remoteproc|q6v5|qrtr|glink"
qrtr-lookup                                      # expect a node for the modem, service 0x10 (CTL)
rc-status default | grep -E "dbus|polkit|modemmanager"
mmcli -L                                         # expect /org/freedesktop/ModemManager1/Modem/0
mmcli -m 0                                       # expect SIM slot + IMEI/IMSI; then --messaging-*
```

If `remoteproc` says running but `qrtr-lookup` is empty, the failure is on the
glink edge (DTS/smp2p), not in this package. If `qrtr-lookup` lists the modem
but `mmcli -L` does not, the first thing to check is the three services above.
If `rc-status default` does not list `modemmanager`, check that
`/etc/runlevels/default/modemmanager` exists — the marker file says whether the
image build linked it.

## Cross-check against the wayne-openwrt work (OpenWrt, vendor 4.19)

`DevHamid/wayne-openwrt` is the same phone running OpenWrt on the 4.19 vendor
kernel, where the modem has actually been brought up. Its `modem/README.md` and
the 2026-12-15 evidence note settle several questions — and one of them predicts
our failure mode before we hit it.

| what the OpenWrt work establishes | transfers to mainline 7.2.15? |
|---|---|
| transport is **QMI over QRTR** (glink `IPCRTR`), not MBIM: `uqmi` / `/dev/cdc-wdm` cannot work, you need libqmi over QRTR plus `qrtr-ns` | **yes** — same glink edge; `QRTR_SMD=m` is in our config |
| firmware is requested as `mba.mbn`, then `modem.mdt`, then `modem.bNN` segments | **yes, and it confirms the DTS** — jasmine's `firmware-name = "mba.mbn", "modem.mdt"` is exactly this convention |
| **without rmtfs the modem dies right after the MBA hand-off** — it asks for its RFSA/EFS files and gets nothing | **yes, and we are covered**: `rmtfs_mem: memory@85e00000` exists and `CONFIG_QCOM_RMTFS_MEM=m` |
| `rmtfs -s` fails on their kernel ("Failed to get rprocfd") because 4.19 boots the modem through PIL, not remoteproc; they run `-r -o /var/lib/rmtfs` and hand-build a `/dev/qcom_rmtfs_uio1` symlink | **no** — mainline's modem *is* a remoteproc, so `-s` is the right flag and `qcom_rmtfs_mem` creates `/dev/qcom_rmtfs_uio1` itself. Their `sdm660-rmtfs-fix.patch` (moving a zero-base sharedmem node) is not needed |
| mobile data is `rmnet` over **vendor IPA v2** (`drivers/platform/msm/ipa/ipa_v2/`) | **no** — that driver does not exist in mainline, and IPA v2.6L has no mainline driver. Data stays out |
| their instability: modem-SSR panic from a QMI client handle use-after-free in `ipa_qmi_service.c` during `SUBSYS_BEFORE_POWERUP` | **no** — the fault lives inside the vendor IPA v2 driver, so mainline cannot hit it. Our SSR path is `qcom_q6v5_mss` + `qcom_sysmon` |
| they carry `modem/registry` and `modem/radio-bin` blobs | **not needed** — our firmware comes from the phone's own partitions via `msm-firmware-loader` |

Net: the three hard-won findings (QRTR transport, the firmware naming, rmtfs
being mandatory) apply to us verbatim, and the two that do not (the IPA data
path and its SSR panic) are precisely the parts mainline does not contain.

## Order of work

1. Node above + smp2p pair + glink edge → build, flash, read dmesg.
   Success looks like: `remoteproc remoteproc1: remote processor modem is now up`
   and a `qrtr` node for the modem.
2. `rmtfs` + `ModemManager` → SIM detected, SMS works.
3. Calls need **audio** (voice runs through ADSP), which this port does not
   have yet either.
4. Mobile data needs **IPA v2.6**, which mainline does not have at all.

## Verdict

SMS and — once audio exists — calls are a realistic target, and the reason is
better than I first wrote: the node, the carveouts, the clocks and the QRTR
edge are **already upstream**, they simply have never been switched on for any
sdm660 phone. The work is turning it on, feeding it firmware, and serving its
storage from `rmtfs`.

**Mobile data is still a different class of work**: sdm660 is IPA v2.6L and
mainline has no v2.x IPA driver. I would not promise data.

This comes after display, touch and Wi-Fi: a phone that cannot show a screen
cannot tell us whether its modem came up.

- **2026-12-21 - modem on the running system: loads, then asserts.** Live probe of
  the booted system (serial 884402d, `7.2.15-sdm660`): `qcom-q6v5-mss
  4080000.remoteproc` boots MBA + mpss and the modem is "now up" at t=27 s
  (IPA receives the modem-running event), then at t=185 s the firmware hits a
  fatal error - `ps_logging_helper.c:1043:Assertion failed at C253DB0A,
  function: C253E165` - remoteproc handles crash #1 and IPA logs
  `transaction timeout (ch3, ...)` right after. `rmtfs` and `tqftpserv` are
  started; ModemManager runs as PID 3563 but `mmcli -L` reports "No modems
  were found" and `rc-service modemmanager status` says stopped; no
  `/dev/wwan*` exists. A manual restart (`echo start > .../remoteproc1/state`)
  blocked in the sysfs write for >180 s with the state stuck at `crashed`; the
  hung writer was killed. So the modem control plane is not a service-wiring
  problem alone: the modem firmware itself asserts ~2.5 min after boot.

## Live check on serial 884402d (2026-12-24)

Image side: done and proven live. `ModemManager` 1.25.95, `mmcli`, `qrtr-lookup`
and `libqrtr-glib` are installed, the runlevel links exist
(`/etc/wayne-modem-control-plane` records `dbus/polkit/modemmanager: linked`),
`org.freedesktop.ModemManager1` is on the bus, and the daemon runs since boot.

Read-only probes over `wayne-connect.sh ssh` (identity gate 884402d / product
wayne, kernel `7.2.15-sdm660 #3-xiaomi-wayne`):

- `cat /sys/class/remoteproc/*/state` → remoteproc1 `4080000.remoteproc`
  `running`; `qrtr-lookup` lists the modem's node-0 services (DMS service 2
  port 80, WDS service 1 port 71, UIM service 11 port 64, Voice service 9
  port 59, NAS service 3 port 60).
- `qmicli -d qrtr://0 --dms-get-ids` → IMEI `<redacted-imei>`, ESN `<redacted-esn>`,
  MEID `<redacted-meid>`.
- `mmcli -L` → `No modems were found`; `mmcli -m 0` prints nothing.

Why: `ModemManager --debug --log-file=/var/log/mm-debug2.log` shows it grabs
`qrtr/qrtr0` and `rpmsg/rpmsg_ctrl3`, opens the QMI port (`QMI port open
operation finished successfully`, libqrtr endpoint created, `Internal Proxy
Open` to `qrtr://0` ctl answered), selects plugin `qcom-soc`, then disposes
the modem:

    couldn't create modem for device 'qcom-soc': Failed to find a net port in the QMI modem

`/sys/class/net` has no `rmnet_ipa0` (only lo, usb0, usb1, wlan0), so MM drops
a QMI modem with no net port and `mmcli -L` lists nothing. This is the
data-path gap, not a control-plane one: QRTR itself is proven. The net port
needs IPA v2.6L (`ipa-hw-ver = <6>`), which mainline `drivers/net/ipa/` does
not have — that is task `t_dd344171` ("Mobile data: IPA v2.6L port", blocked),
first step `t_b8159b5a` ("IPA: load the matching ipa.ko ... then rmnet/data
test", ready). This card waits on `t_b8159b5a`; once `rmnet_ipa0` exists,
`mmcli -L` is expected to list `/org/freedesktop.ModemManager1/Modem/0` and
`mmcli -m 0` to read the SIM.

Not claimed: SIM contents (never reached `mmcli -m 0`), calls (audio —
separate task), data sessions (IPA — separate task). No phone write was
performed for this check; every line above came from read-only probes over the
USB cable.

## 2026-12-25 — why a netless QMI modem is rejected (source), and the whole control plane measured on the OpenWrt ROM

Two separate results, kept separate because they come from different images:
one is read from ModemManager source at the exact version, the other is measured
on the phone's other image (ImmortalWrt 24.10, vendor 4.19 kernel) which was the
only image reachable in this session. Raw output: `evidence/qmi-control-plane-20261225/`.

**1. The rejection cannot be configured away — it is a hard gate in MM core.**
`src/mm-base-modem.c`, `mm_base_modem_organize_ports()`:

```c
#if defined WITH_QMI
    /* On QMI-based modems, we need to have at least a net port */
    if (qmi && !data_net) { ... "Failed to find a net port in the QMI modem" ... return FALSE; }
#endif
```

Present verbatim at tag `1.22.0` (line 1519) and at `1.25.95-dev` (line 1688) —
the pmOS image's version. It runs on every QMI modem regardless of plugin, so
`qcom-soc`'s `create_modem()` succeeding (it only requires a QMI port) does not
help: the modem object is discarded right after. There is no environment
variable, plugin flag or udev property that skips it. **A netless QMI modem
cannot be accepted by ModemManager; it must wait for the net port.**

A second gate sits behind it, in the plugin: `plugins/qcom-soc/
mm-broadband-modem-qmi-qcom-soc.c` `peek_port_qmi_for_data()` accepts only
`net_port_driver` `"ipa"` or `"bam-dmux"` (identical at `1.22.0` line 128 and
`1.25.95-dev`). Any other driver name makes the modem usable for control but
fails every data-bearer connect with `Unsupported QMI kernel driver for
'net/<if>': <driver>`.

**2. Measured on the ImmortalWrt 24.10 ROM (kernel `4.19.325-LKGeek`, modem
`ONLINE`, uptime 13.7 h): the net port exists and everything above it works.**
`rmnet_ipa0` is parented (`/sys/class/net/rmnet_ipa0/device -> soc:qcom,rmnet-ipa`)
and its driver is named **`rmnet_ipa`**, i.e. exactly the name upstream MM
rejects at the second gate. This image therefore ships a locally patched MM
(`wayne-opkg-feed/files/wayne-mm-ep-fix.py`: accept `rmnet_ipa`, add a
`device/driver` fallback for the netdev's driver, force `EMBEDDED/0` on QRTR);
`strings /usr/sbin/ModemManager | grep -c '^rmnet_ipa$'` = 1 proves the patched
build is the installed one.

With the net port present, MM 1.22.0 lists the modem and the control plane is
complete, all read-only:

- `mmcli -m 0` → ports `qrtr0 (qmi)` + `rmnet_ipa0 (net)`, plugin `qcom-soc`,
  state `connected`, access tech `lte`, operator TELKOMSEL (510-10),
  signal 63 %; its own log says `SIM is ready, and no need for the after SIM
  unlock step`.
- `qmicli -d qrtr://0 --uim-get-card-status` → provisioning application
  slot 2 / app 1; slot 2 usim `ready`, isim `detected`, PIN1 `disabled`.
  Slot 1 reports a `detected` (never ready) usim application — no card there.
- `qmicli -d qrtr://0 --nas-get-serving-system` → `registered`, CS and PS
  `attached`, LTE; `--nas-get-signal-strength` → RSRP −107 dBm, SINR 9.0 dB.
- `qmicli -d qrtr://0 --wms-get-routes` → 6 routes (class 0/1 → `nv`
  store-and-notify, class 2 → `uim` store-and-notify).
  `--wms-get-supported-messages` answers QMI error 71 `InvalidQmiCommand`
  (firmware does not implement that Get) — a completed exchange with a
  protocol-level refusal, not a transport failure. This qmicli build (1.36.0)
  has no SMS list/send option at all.
- SMS is nevertheless proven end to end: `mmcli -m 0 --messaging-list-sms`
  lists 6 received messages and `mmcli -s 5` carries a timestamp inside this
  boot (`2026-12-25T04:54:30+07`), so a real SMS arrived, was stored and was
  read back through the control plane.
- The default-attach bearer is up on `rmnet_data0` with 10.129.106.149/30,
  gw .150, DNS 192.168.154.30, MTU 1500, 1 121 436 392 B rx / 113 180 690 B tx
  since boot, and a 15 s counter delta moved both directions (+2175 B rx,
  +2318 B tx, zero drops). That is interface traffic observed without
  generating any; it is **not** an end-to-end reachability test.

**3. Consequence for mainline.** The mainline IPA 2.6L port
(`kernel/0012-net-Add-the-Qualcomm-IPA-2.X-lite-driver.patch`) registers netdev
`rmnet_ipa0` with `SET_NETDEV_DEV(ndev, dev)` on a `platform_driver` whose
`.name` is **`ipa`** — so once that driver probes, upstream MM (1.25.95 included)
passes *both* gates without any local MM patch; only the ROM that keeps the
vendor driver name `rmnet_ipa` needs the MM patch. Nothing else in the control
plane is missing for `mmcli -m 0`.

**4. What to run on the next mainline boot, before IPA lands.** The SIM/SMS
proof does not need ModemManager and does not need the net port — it needs only
`qrtr://0`, which already answers on the mainline image:

```sh
qmicli -d qrtr://0 --dms-get-operating-mode
qmicli -d qrtr://0 --uim-get-card-status
qmicli -d qrtr://0 --nas-get-serving-system
qmicli -d qrtr://0 --nas-get-signal-strength
qmicli -d qrtr://0 --wms-get-routes
```

Expected on a healthy boot, by analogy with the measurement above: `online`,
slot 2 usim `ready`, `registered` + PS `attached`, and the six WMS routes. Those
five reads close "SIM readable" for the mainline image while `mmcli -L` stays
empty until `rmnet_ipa0` exists.

Correction to the 2026-12-24 entry: the `1.25.95` ModemManager version belongs
to the pmOS image; the image measured here is ImmortalWrt 24.10 with
**ModemManager 1.22.0** (`PKG_RELEASE` 23, wayne-patched).

## The IPA 2.6L module: where it comes from, and how a wrong one is caught (t_b8159b5a)

The driver that makes `rmnet_ipa0` exist is `drivers/net/ipa2-lite/` (patches
`0012`-`0017`), module **`ipa2_lite`**, `CONFIG_QCOM_IPA2_LITE=m` in
`kernel/config-additions`. `=m` is deliberate: a built-in IPA driver hung the boot
(bisect H). The consequence is the one this section is about — the module must come from
the *same* build as the running kernel, and it has to be carried onto the phone by hand.

The installed rootfs carries the **release** kernel's modules, so a test boot (RAM boot
of a CI `boot.img`) has to bring its own `ipa2_lite.ko`. Getting it does not need the
2.1 GB image: the `ports` release ships each image as 1 MiB chunks with a manifest of
offset/length/sha256, and `tools/pull-image-file.py` reads a single path out of it
(GPT, then ext4 — both block-map and extents, symlinks, `.ko.zst`).

```sh
gh release download ports --repo DevHamid/cheip-os -p xiaomi-wayne-manifest.json --clobber

# is the module in this image at all?
python3 tools/pull-image-file.py --manifest xiaomi-wayne-manifest.json \
    --ls /usr/lib/modules/7.2.15-sdm660/kernel/drivers/net/ipa2-lite

# lift it out, and check the stamp before it is loaded anywhere
python3 tools/pull-image-file.py --manifest xiaomi-wayne-manifest.json \
    --partition-scan /usr/lib/modules/7.2.15-sdm660/kernel/drivers/net/ipa2-lite/ipa2_lite.ko.zst \
    --out ipa2_lite.ko.zst --modinfo
#   vermagic=7.2.15-sdm660 SMP preempt mod_unload aarch64
#   name=ipa2_lite
```

The `vermagic` line is the mismatch check that used to cost a round trip: it must equal
the running kernel's release plus the same SMP/preempt/mod_unload flags. On the phone,
`uname -r` gives the release; if the two disagree the module cannot load and the test
would be measuring the wrong thing. Load it with `insmod /tmp/ipa2_lite.ko` (after
`zstd -d`), or `modprobe ipa2_lite` once the tree is in place; the DT node from `0017`
must be present or the driver never probes (`ls /sys/bus/platform/devices | grep -i ipa`).

The image published before run 51752745554 (`51677927038`, main `979cc36`) does **not**
contain it — its `modules.dep` has only mainline `ipa.ko` (v3.x, cannot bind v2.6L hw)
and `rmnet.ko`. That is the check that says "the build, not the driver, was missing".

Runbook for the live half, including why it is blocked (no cheip-os handset attached —
the phone in the cable is the 192.168.1.x ImmortalWrt unit): [IPA-DATA.md](IPA-DATA.md).
