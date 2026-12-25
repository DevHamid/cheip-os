# pstore / ramoops on xiaomi-wayne — the region, and how to read the boot that died

2026-12-25, card `t_40af9fa7` (parent `t_2042d514`, "phone did not come back after a
warm reboot"). Phone: `cheip-os` wayne, serial `884402d`, kernel
`7.2.15-sdm660 #3-xiaomi-wayne` (built `Thu Dec 24 22:59:32 UTC 2026`), embedded
config sha256 `05ece4da…81fe35`, decompressed `Image` sha256 `4328661f…38dc41b`
(byte-identical to the artifact `xiaomi-wayne-boot.img`, see the `t_8fb1e435`
evidence file).

## Short version

Nothing has to be enabled, added or built: **wayne already reserves a 4 MiB
ramoops region at `0xa0000000` and the running kernel binds it**, because the
Mi 6X DTS includes the Mi A2 (jasmine) DTS, which has carried the node since the
board was upstreamed. What was missing was not the mechanism but a *record*: a
clean boot writes nothing to pstore, and `panic_timeout=-1` (the shipped value)
makes a panic hang instead of rebooting, so the dump would sit in RAM with no
way to read it. Both are handled below — one of them by a runtime knob, so no
rebuild is needed for the next test.

## The region

| property | value |
|---|---|
| physical address | `0xa0000000` (DT `reg` = `00 00 00 00 a0 00 00 00` / `00 00 00 00 00 40 00 00`) |
| size | `0x400000` = 4 MiB = 4 194 304 B |
| console zone | `0x20000` = 128 KiB (`console-ramoops-0`) |
| record zone | `0x20000` = 128 KiB (`dmesg-ramoops-0`) |
| pmsg zone | `0x20000` = 128 KiB (`pmsg-ramoops-0`, userspace `/dev/pmsg0`) |
| ftrace zone | `0x0` (off) |
| ECC | `ecc = 0` (none — no ECC bytes are taken out of the 4 MiB) |
| dump filter | `max_reason = 2` (panic and oops only; a clean `reboot` dumps nothing), `dump_oops = -1` |

Runtime view of the same numbers (`/sys/module/ramoops/parameters/`):

```
mem_address = 2684354560   mem_size = 4194304
record_size = 131072       console_size = 131072   pmsg_size = 131072
ecc = 0                    dump_oops = -1          max_reason = 2
```

The region sits in the hole the stock bootloader already leaves for this board
family: `0xa0000000..0xa03fffff` is the ramoops slot of the upstream jasmine
DTS and the vendor firmware uses the same one. Its neighbours in wayne's
`reserved-memory` are the framebuffer carve-out `memory@9d400000`
(`0x9d400000` + `0x23ff000`, which ends exactly at `0xa0000000`) and, above it,
nothing until `gpu@fed00000`. It is a reserved-memory child, so the kernel maps
it **non-reusable** and never hands those pages to an allocator:

```
[    0.000000] OF: reserved mem: 0x00000000a0000000..0x00000000a03fffff (4096 KiB) map non-reusable ramoops@a0000000
[    0.050417] pstore: Using crash dump compression: deflate
[    0.050431] printk: legacy console [ramoops-1] enabled
[    0.050788] pstore: Registered ramoops as persistent store backend
[    0.050797] ramoops: using 0x400000@0xa0000000, ecc: 0
```

## Where it comes from (no diff needed)

* **DTS**: `arch/arm64/boot/dts/qcom/sdm660-xiaomi-jasmine.dts` (upstream
  mainline, inside `reserved-memory` at lines 101-114, node
  `ramoops@a0000000` at 106-113). The wayne board file is
  `sdm660-xiaomi-wayne.dts` and it is `#include "sdm660-xiaomi-jasmine.dts"` —
  the Mi 6X is the Mi A2 with a different product name — so wayne inherits the
  node verbatim. Our own patch `kernel/0001-arm64-dts-qcom-Add-Xiaomi-Mi-6X-wayne.patch`
  adds 23 lines and touches neither `reserved-memory` nor pstore.
* **Config**: `CONFIG_PSTORE{,_RAM,_CONSOLE,_PMSG,_COMPRESS}=y` and
  `CONFIG_BOOTPARAM_HUNG_TASK_PANIC=1` come from the postmarketOS sdm660
  defconfig, which `build/prepare-aports.sh` renames to
  `config-xiaomi-wayne.aarch64`. They are therefore =y without any local edit;
  `kernel/config-additions` now pins them (a few lines, see that file) so a
  defconfig bump upstream cannot silently drop the crash channel.
* Runtime side: `hung_task_panic=1`, `hung_task_timeout_secs=120`,
  `panic_timeout=-1` (`/proc/sys/kernel/*`).

## Bootloader caveats

* The bootloader passes an appended DTB and **does not zero this region**. The
  evidence is in a status page captured on 2026-12-24
  (`triage/2026-12-24-raw-status-page.txt:560-564`):

  ```
  ramoops: found existing invalid buffer, size 0, start 2
  ramoops: found existing invalid buffer, size 64, start 4194306
  ramoops: found existing invalid buffer, size 320, start 4194306
  ```

  i.e. stale bytes from whatever ran before, not a record. That is the expected
  first-boot state and it is exactly what a warm-reset survival test relies on.
* **Warm reset keeps it.** `reboot`, and a panic followed by an automatic
  reboot, do not re-train or re-initialise DDR; the contents stay.
* **Cold reset may not.** Pulling the battery, a long power-press, or a
  `fastboot`/flash path that re-runs DDR initialisation can clear DRAM. Treat
  records seen after a cold boot as suspect until proven otherwise.
* **`panic_timeout=-1` hangs instead of rebooting.** The panic handler writes
  the dump and then waits forever. The record is in RAM, but nothing boots to
  read it, and getting the phone back means a hand on the power button.
  `echo 20 > /proc/sys/kernel/panic` before any crash test makes the panic
  reboot by itself — no rebuild, no flash.
* The phone's clock is **not synchronised** (no NTP): on 2026-12-25 it was
  2 h 54 min behind the PC (`06:13:15 UTC` on the phone vs `09:07:12Z` on the
  host). Timestamps inside the records are phone time.

## How to read it

`/sys/fs/pstore` is `dr-xr-x--- dev:1007` (files inside are `0444`), so
listing needs root:

```
echo <pw> | sudo -S -k ls -la /sys/fs/pstore/
echo <pw> | sudo -S -k cat /sys/fs/pstore/console-ramoops-0   # last 128 KiB of console, dying boot
echo <pw> | sudo -S -k cat /sys/fs/pstore/dmesg-ramoops-0     # full dmesg, dying boot
echo <pw> | sudo -S -k cat /sys/fs/pstore/pmsg-ramoops-0      # what userspace wrote to /dev/pmsg0
```

An empty directory means *this boot* has nothing to show — either the previous
boot ended cleanly (`max_reason = 2`: a clean reboot is not a dump reason) or
the region was cleared by a cold boot.

## The dump cycle (one deliberate panic)

`tools/pstore-dump-cycle.sh` (runs **on the phone as root**) has the three
phases; it refuses to run unless the identity gate passes
(`/proc/device-tree/model` = `Xiaomi Mi 6X`, `androidboot.serialno=884402d`,
`androidboot.hwdevice=wayne`, `/sys/module/ramoops` present):

```
sh /tmp/pstore-dump-cycle.sh arm       # identity gate, remember this boot id, panic=-1 -> 20
sh /tmp/pstore-dump-cycle.sh trigger   # echo c > /proc/sysrq-trigger
# ~20 s later the phone is rebooting; the USB-NCM mgmt path must answer on
# 172.16.42.1 within 3-4 min or stop cold and ask for a power press
sh /tmp/pstore-dump-cycle.sh collect   # read /sys/fs/pstore, compare boot ids
```

`collect` compares `/proc/sys/kernel/random/boot_id` with the one saved by
`arm`; only a *different* boot id makes the records evidence of a prior boot.

Risk, stated up front: this is a warm reset on a phone whose warm resets have
wedged in the initramfs 2 times out of 4 (2026-12-21 notes, `PROGRESS.md`).
A panic reboot is also the worst case for eMMC state (no clean shutdown), which
is the hypothesised trigger of that wedge. If the phone does not answer on
172.16.42.1 within 4 min: do not reflash, do not reboot again, ask the owner for
a power press — and if the wedge reproduced, the record that explains it is
already in the region and will be readable on the next successful boot.

## A marker that will fire on the next reboot anyway

`/dev/pmsg0` was written on 2026-12-25 (phone time `20261225T060756Z`, i.e.
`PSMSG-t40af9fa7-20261225T060756Z-warm-reset-persistence-probe`). The write
succeeded (`pstore`'s pmsg backend accepted 60 bytes into the reserved region);
the record is **not** visible in `/sys/fs/pstore` in the boot that wrote it,
because pstore only exports records that were saved before the current boot.
So the next time this phone reboots for any reason, `/sys/fs/pstore/` should
contain `pmsg-ramoops-0` with that line in it. That is a persistence proof that
costs nothing and needs no panic:

```
echo <pw> | sudo -S -k cat /sys/fs/pstore/pmsg-ramoops-0
```

## What is proven, and what is not

Proven on hardware: the node is in the DT, the driver binds, the region is
reserved and mapped non-reusable, the pmsg backend accepts a userspace write
into it, and the four config symbols plus the hung-task panic are live.

Not proven: that a record **survives a reset** and is readable afterwards.
That needs the dump cycle above. It was not run in this pass because four other
cards were live on the handset (9 established SSH sessions to `172.16.42.1:22`
at 09:05 UTC, load average 6.8) and a warm reboot is exactly what
`t_2042d514` says to schedule with `dbg-modem`.

## If a cold reset turns out to wipe the region

Fallbacks, in order of how much they cost:

1. `pstore` on a block device (`CONFIG_PSTORE_BLK` + `ramoops`-free
   `pstore-blk` on a spare partition) — survives a cold boot, needs a partition
   and a rebuild.
2. The same region but written by the bootloader: `lk2nd`/ABL can be told to
   keep its own last log (`lk2nd.pass-ramoops`, used by other ports in this
   tree); needs a bootloader change.
3. The initramfs timeout patch (`t_dfff6a47`, `0001-initramfs-bound-blocking-probes.patch`):
   turns the wedge into a reachable debug shell, which removes the need for a
   post-mortem dump in the first place.
