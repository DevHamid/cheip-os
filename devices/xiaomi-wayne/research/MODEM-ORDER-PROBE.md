# wayne modem module-order probe (qrtr before rmtfs)

Card `t_45d15552`. Offline analysis, 2026-12-27 (`deleg_dcdcd7f2`).

## Verdict

**The order is already correct on the recorded boot** — no fix is needed for it now.

- dmesg shows `NET: Registered PF_QIPCRTR protocol family` at **t=19.504790 s** — `qrtr.ko` is a
  module, autoloaded during the rootfs udev coldplug from the ADSP/CDSP/modem rpmsg IPCRTR
  modalias, *before* the modem remoteproc even powers up (23.17 s).
- rmtfs starts in the `default` runlevel, and its init script orders it `after udev-settle`
  (`depend()`: before networkmanager ofono modemmanager; after udev-settle; use qrtr-ns), so it
  starts after qrtr.
- **BUT the guarantee is implicit**: no qrtr line in `/etc/modules` or `/etc/modules-load.d`, no
  `local.d`/rc hook modprobes it, and Alpine qrtr is built `-Dqrtr-ns=disabled`, so the
  `use qrtr-ns` soft dependency is a no-op.

## Fix (only if the probe reports ORDER BAD)

`qrtr_ts > rmtfs_start` → make it explicit: install `/etc/modules-load.d/wayne-modem.conf`
containing `qrtr`, `qrtr_smd`, `qcom_rmtfs_mem` (OpenRC `/etc/init.d/modules` reads it in the
`boot` runlevel, which precedes `default` where rmtfs lives).

**Do NOT put the modprobe in `/etc/local.d`** — OpenRC runs local.d at the END of the default
runlevel, i.e. after rmtfs has already started, so it cannot order the load.

## Run

`sudo sh tools/modem-order-probe.sh` — exit 0 = order OK, 3 = ORDER BAD, 4 = evidence missing.
The report is `/tmp/modem-order-report.txt`.

## Cross-reference (do not duplicate PR #90)

`tools/modem-data-probe.sh` only checks that `rc-service rmtfs` is started (sec 5) and that QRTR
answers (sec 6); it does **not** check order, so run this probe *alongside* it, not instead of it.
