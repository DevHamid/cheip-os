# Modem mpss assert (~185 s): ranked root cause (t_47ff0d44)

Prepared 2026-12-27 by deleg_bcb2f841 worker (offline source analysis).

## Verdict: the modem firmware asserts because the host IPA driver never completes its QMI handshake

This is **not** a q6v5/remoteproc bug. The observed `ps_logging_helper.c:1043`
is the firmware's generic fatal-error *printer*, not the failed check (addresses
stripped). The real check is documented in the vendor IPA driver:

    ipa_util.c:1089: IPA Assert: ipa_util.imm_cmd.clients[cmd_handle].init_done

quoted verbatim in `kernel/0012-net-Add-the-Qualcomm-IPA-2.X-lite-driver.patch`.
The IPA driver must set up the IPA block and answer the modem's QMI handshake
(INIT_DRIVER request, INDICATION_REGISTER, INIT_COMPLETE). Without one, the modem
stops and the firmware asserts.

## Why it is intermittent (the 2026-12-24 boot did NOT crash)

The 2026-12-24 boot (`triage/2026-12-24-baseline.txt`) kept the modem up: MBA
booted 23.26s, handover 24.68s, no crash. The assert at ~185s depends on whether
the QMI handshake completes in time; timing/ordering dependent. The fix removes
the dependence entirely.

## The fix is already staged

`devices/xiaomi-wayne/kernel/` already carries the IPA host driver chain:

- `0012-net-Add-the-Qualcomm-IPA-2.X-lite-driver.patch` (ipa2-lite, ~3400 lines: ipa.c, ipa-qmi.c, ipa.h, ipa-hw.h; from sdm660-mainline PR #154)
- `0013-net-ipa2-lite-Safety-switch-and-modem-ordering.patch`
- `0014-net-ipa2-lite-IPA-2.6L-hardware-setup-values.patch`
- `0015-net-ipa2-lite-Vote-the-IPA-bus-bandwidth.patch`
- `0016-net-ipa2-lite-Clear-the-microcontroller-loaded-mark.patch`
- `0017-arm64-dts-qcom-xiaomi-wayne-Add-the-IPA.patch` (DT node)
- config: `CONFIG_QCOM_IPA2_LITE=m` with `ipa2_lite.enable=0` keeping it off by default (safety switch)

## On-device verification (after flash)

Boot, let the modem settle >200s, confirm no assert (the ~185s window is the one
to watch). If the modem still asserts, check `dmesg | grep -i ipa` for the
handshake failure and confirm `ipa2_lite.enable` is set (the safety switch).

## Why qcom_q6v5_mss is not the cause

The modem remoteproc itself boots fine (MBA + handover at 23-24s). The assert is a
*firmware-side* check on the IPA host handshake — the host side (IPA) is what was
missing. The 0012-0017 chain supplies it.
