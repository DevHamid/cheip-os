# The ~185 s mpss firmware assert — offline diagnosis

Card: `t_47ff0d44` (Modem: diagnose the ~185 s mpss firmware assert
`ps_logging_helper.c:1043`). Date: 2026-12-25. Author: dbg-modem.

## Status: offline diagnosis complete (01-06 present); live capture blocked on phone access

**What is measured or read (offline, no phone writes):** all of files 01-06 below.

**What is blocked:** the discriminating measurement needs one boot of the
cheip-os image on handset 884402d accessed via `wayne-connect.sh ssh` (PC hop
`devhamid@100.86.22.114` -> `cheip@172.16.42.1`). In this run the PC hop was up
and TCP port 22 on 172.16.42.1 accepted connections but sent no SSH banner, so
the live capture could not run. Re-probe the hop at the start of the next live
call instead of rebooting or flashing (phone sshd may recover on its own; see
the wayne-live-debug skill "If phone SSH is unavailable").

**Not claimed here:** the root cause is *not* proven. Two mechanisms remain
live (H1 DIAG-log starvation vs. H2 missing IPA QMI handshake) and they are
separated by which SFR text a boot produces (04-hypotheses.md), not by
argument. Every sentence below is labelled **observed** or **inference**.

## The short version

The assert is the *firmware's own* assertion report. Mainline relays it
verbatim from SMEM item 421 (`qcom-q6v5-mss ...: fatal error received: <text>`),
so the text we see is the firmware's system-failure reason, not a kernel
message:

```
ps_logging_helper.c:1043:Assertion failed at C253DB0A, function: C253E165
```

`ps_logging_helper.c` is in the same firmware segment as the assert-format
strings and sits next to `diag:log_mask_change`; the firmware's whole logging
subsystem (DIAG over a glink/socket/SMD channel, `qshrink` compression, flow
control) lives in that image. So the failing path is the firmware's **log
delivery**, not PIL, clocks, carveouts or NV:

- **H1 (primary, inference):** the AP gives the modem's DIAG channel no
  consumer, so the firmware's log path fills up and asserts. The same firmware
  family is measured doing exactly this on the vendor kernel — `dog_hb.c:266
  Task starvation: diag` at 67–87 s — and the recorded mainline timings
  (185 s, 1944.9 s) vary with log production instead of following a fixed
  timer.
- **H2 (alternate, inference):** the AP never answers the modem's IPA QMI
  handshake, and this firmware reports that as an assert ~2 min after
  registration (`ipa_util.c:1089` on nitrogen/lavender). Every recorded assert
  predates the wayne IPA 2.6L patches, so this cannot be excluded from
  history alone.

The one-boot discriminator is the SFR text itself: H1 keeps
`ps_logging_helper.c`, H2 should reproduce `ipa_util.c:1089`.

## Files

| file | what it holds |
|---|---|
| `01-assert-identity.md` | where the string comes from in the mainline driver; firmware string evidence for `ps_logging_helper` and the DIAG subsystem |
| `02-boot-timeline.md` | every recorded mainline observation of this assert, with times, and why the sysfs restart hangs |
| `03-reference-comparison.md` | wayne vs. lavender vs. nitrogen vs. Nokia pl2: DTS, carveouts, clocks, firmware, IPA, DIAG |
| `04-hypotheses.md` | H1–H4 ranked, each with the measurement that would confirm or refute it |
| `05-experiment-matrix.md` | one variable per boot, with acceptance criteria |
| `06-capture-kit.sh` | read-only collector for the next mainline boot (BusyBox-safe, one round trip) |

## Scope and safety notes

- No partition, modem, NV/EFS or boot write was made by this card. Everything
  above is a read of a local firmware dump, local sources, or repo docs.
- The mainline handset was not reachable, so nothing here is device-verified
  for it. Before reading the owner's ImmortalWrt unit (serial `ed0cc268`,
  `root@192.168.1.1`) this run ran a few read-only probes; that unit is a
  different handset and outside this card — no writes, no reboots, and it is
  not used as evidence below.
- The firmware dump is from a Mi 6X modem partition of the same
  `MPSS.AT.3.1` family. The **cheip-os handset's own firmware version was not
  read in this run** — `01-assert-identity.md` §4 gives the one command that
  settles it at the next boot.
