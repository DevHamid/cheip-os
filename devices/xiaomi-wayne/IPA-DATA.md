# IPA 2.6L on wayne: get the matching module onto the phone, then rmnet/data

State: **offline half done, live half blocked on the handset.** No cheip-os phone is
attached (see "Why it is blocked" at the end). Nothing here is a live result.

## What the card actually needs now (plan changed since the card was written)

The card says "extract /lib/modules/7.2.15-sdm660 from xiaomi-wayne.img.xz of the G run,
copy to the phone, modprobe ipa". Two things moved since:

1. **The driver is not `ipa.ko` any more.** `drivers/net/ipa/` (mainline v3.x) cannot
   drive IPA v2.6L (`qcom,ipa-hw-ver = <6>`), which is what sdm660 has. The wayne
   patches `devices/xiaomi-wayne/kernel/0012..0017` add a separate driver,
   `drivers/net/ipa2-lite/`, module name **`ipa2_lite`**
   (`CONFIG_QCOM_IPA2_LITE=m`, `kernel/config-additions`).
2. **`=m` on purpose.** A built-in IPA driver hung this SoC's boot once (bisect H), and
   the config comment records it. So the module has to travel with the boot, which is
   exactly what this card is about.

The image on the `ports` release before this run (build 51677927038, main `979cc36`) was
built **before** the IPA series merged: its module tree has mainline `ipa.ko` and
`rmnet.ko` and no `ipa2-lite/` at all. Verified with the tool below:

```
$ pull-image-file.py --manifest xiaomi-wayne-manifest.json \
      --partition-scan /usr/lib/modules/7.2.15-sdm660/modules.dep --out modules.dep.txt
$ grep -iE 'ipa|rmnet' modules.dep.txt
kernel/drivers/net/ethernet/qualcomm/rmnet/rmnet.ko.zst:
kernel/drivers/net/ipa/ipa.ko.zst: kernel/drivers/soc/qcom/mdt_loader.ko.zst ...
```

So the missing artifact is the module tree of a build that contains 0012-0017.

## 1. Get the module out of the published image (no 2 GB download)

`tools/pull-image-file.py` reads a single file out of the chunked image on the `ports`
release. The release ships the image as 1 MiB chunks (`xiaomi-wayne-NNNN.gz`) plus a
manifest with offset/length/sha256 per chunk, so the tool fetches only the chunks a
path needs (single-digit MB) and parses the ext4 itself.

```sh
gh release download ports --repo DevHamid/cheip-os -p xiaomi-wayne-manifest.json --clobber

python3 tools/pull-image-file.py --manifest xiaomi-wayne-manifest.json \
    --ls /usr/lib/modules/7.2.15-sdm660/kernel/drivers/net/ipa2-lite

python3 tools/pull-image-file.py --manifest xiaomi-wayne-manifest.json \
    --partition-scan /usr/lib/modules/7.2.15-sdm660/kernel/drivers/net/ipa2-lite/ipa2_lite.ko.zst \
    --out ipa2_lite.ko.zst

# confirm it is the module for this kernel and not a stale one
zstd -dc ipa2_lite.ko.zst > ipa2_lite.ko && strings ipa2_lite.ko | grep -m1 vermagic
#   vermagic=7.2.15-sdm660 SMP preempt mod_unload aarch64
```

Notes learned while writing the tool (all handled): the image is a GPT disk image with
**two** ext4 filesystems (p1 boot 487 MiB, p2 `pmOS_root` 1512 MiB) — the module tree is
in the second; `/lib` is a symlink to `usr/lib`; the rootfs was made **without extents**
on p1 but with them on p2, so both mapping styles are supported; modules are `.ko.zst`.

## 2. Boot the matching kernel, then load the module

`=m` means the kernel in the CI boot image and the module must come from the **same**
build (the rootfs on the phone carries the release kernel's modules). cheip-os on wayne
is RAM-boot only for a test like this, so the sequence is:

```sh
# identity gate first (serial 884402d + product wayne), then:
fastboot boot xiaomi-wayne-boot.img          # same run as the module above
# on the phone, after it answers on 172.16.42.1:
uname -r                                     # must be 7.2.15-sdm660
zcat /proc/config.gz | grep IPA2_LITE        # CONFIG_QCOM_IPA2_LITE=m
ls /sys/bus/platform/devices | grep -i ipa   # the 0017 DT node must be present
```

Push the module and load it (the phone has no scp; ~200 KB is a fine `cat` transfer):

```sh
ssh phone 'cat > /tmp/ipa2_lite.ko' < ipa2_lite.ko
ssh phone 'md5sum /tmp/ipa2_lite.ko'         # must equal the local md5sum
ssh phone 'sudo insmod /tmp/ipa2_lite.ko'    # or: modprobe ipa2_lite once depmod ran
```

## 3. What to read afterwards (this is the card's result)

All of it is scripted: push `devices/xiaomi-wayne/tools/ipa2-live-test.sh` to the
phone and run `sh /tmp/ipa2-live-test.sh` (read-only probe) or `sh /tmp/ipa2-live-test.sh
connect` (also brings a bearer up and pings). Raw commands, in the order the script runs
them:

```sh
dmesg | grep -iE 'ipa2|ipa_lite|rmnet'          # probe, firmware/QMI handshake, no bus error
ls /sys/class/net                                # rmnet_ipa0 must appear
cat /sys/class/net/rmnet_ipa0/device/modalias    # parented on the IPA platform device
mmcli -L                                         # the MM net-port gate needs this netdev
mmcli -m 0                                       # SIM readable only after mmcli -L is non-empty
```

Then the data test itself (only after `rmnet_ipa0` exists):

```sh
mmcli -m 0 --simple-connect="apn=<apn>,ip-type=ipv4"
ip addr show                                     # a 10.x/29 address on rmnet_ipa0 or qmapmux0.0
ping -c 20 -s 1300 <ipv4>                        # the uplink BAM reproduction from t_dd344171
watch -n1 'cat /sys/class/net/rmnet_ipa0/statistics/tx_packets'
```

A packet up means tx_packets rises **and** replies come back. Anything less is not a
packet up. The known failure to reproduce/clear is the port author's lavender report:
`bus error` on pipe 4, `ctrl=0x3112`, descriptor/FIFO address-sizing at the AP→IPA DMA
boundary (baseline in PROGRESS.md, card t_dd344171).

## 4. Why it is blocked (2026-12-25 08:00 UTC)

The phone in the PC's USB cable is **not** the cheip-os handset:

```
$ wayne-connect.sh status
PC hop      : up (100.86.22.114)
adb         : (empty)          fastboot: (empty)
phone usb0  : 0 interface(s)   port 22: open   port 23: open
$ ssh pc 'ip -o -4 addr show'
346: enxcef32c0d6244    inet 192.168.1.214/24 ...
$ ssh pc 'ip route get 172.16.42.1'
172.16.42.1 via 192.168.1.1 dev enxcef32c0d6244      <- routed by the LAN router, not a gadget
```

`172.16.42.1` is answered through the owner's LAN (192.168.1.0/24 = the ImmortalWrt
unit), so the "port 22 open" line is a false positive and `ssh cheip@172.16.42.1`
returns nothing. Only one gadget NIC exists and it is the 192.168.1.x one. cheip-os
needs the phone at `172.16.42.1` and a 7.x kernel; neither is present, and per the
access rules the 192.168.1.x unit is never a target.

Unblock = plug the cheip-os phone in (and, for the RAM boot, have it in fastboot
mode with serial 884402d visible). Then this file is the runbook: steps 1-3 in order.
