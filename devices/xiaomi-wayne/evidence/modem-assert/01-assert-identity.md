# 01 — Where `ps_logging_helper.c:1043` comes from

Date: 2026-12-25. Scope: offline evidence only; no phone writes.

## Observed on the phone (MODEM.md, live probe serial 884402d, kernel 7.2.15-sdm660 #3-xiaomi-wayne)

- dmesg: `ps_logging_helper.c:1043:Assertion failed at C253DB0A, function: C253E165`, followed by `received modem crashed event`, then IPA `transaction timeout (ch3, ...)`.
- `remoteproc 4080000.remoteproc`: `running` at t=27 s (MBA + mpss up; IPA received the modem-running event), `crashed` at t=185 s.
- Before the assert: `qrtr-lookup` listed the modem's node-0 services (DMS 2/80, WDS 1/71, UIM 11/64, Voice 9/59, NAS 3/60); `qmicli -d qrtr://0 --dms-get-ids` returned IMEI/ESN/MEID.

## How mainline relays it (primary source: torvalds/linux master read this session)

`drivers/remoteproc/qcom_q6v5.c`, `q6v5_fatal_interrupt()`:

    msg = qcom_smem_get(QCOM_SMEM_HOST_ANY, q6v5->crash_reason, &len);
    dev_err(q6v5->dev, "fatal error received: %s\n", msg);

`drivers/remoteproc/qcom_q6v5_mss.c`: `#define MPSS_CRASH_REASON_SMEM 421`, passed into `qcom_q6v5_init()` as `crash_reason`.

=> The dmesg text is the modem firmware's own system-failure reason, written by the firmware into SMEM item 421 and printed verbatim by mainline. It is **not** a kernel message, and not a PIL/clock/carveout/NV failure.

## Firmware dump evidence (primary source: /opt/data/wayne-openwrt/modem-firmware, Mi 6X modem partition dump, read this session)

- `QC_IMAGE_VERSION_STRING=MPSS.AT.3.1-00777-SDM660_GEN_PACK-1.290939.2.294155.1` (MODEM.B17; build paths dated 2020-06-02).
- MODEM.B22 contains `ps_logging_helper.c` adjacent to `diag:log_mask_change` and a `%s:%d` assert-format string — the file lives inside the firmware's DIAG/logging cluster.
- MODEM.B17 contains the full DIAG chain: diag.c, diagbuf.c, diaglog.c, diag_qshrink4.c, diagcomm_smd.c, diagcomm_io_socket.c, diagcomm_io_udp.c, micro_diagbuffer_drain.c, fs_diagd.c.

## Classification (inference)

The failing path is the firmware's log delivery — DIAG over glink/SMD/socket with qshrink compression — not PIL, clocks, carveouts, or NV. Root cause not proven; see 04-hypotheses.md.
