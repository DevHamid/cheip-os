# 04 — Hypotheses ranked

Date: 2026-12-25. Each hypothesis carries the measurement that would confirm or refute it. Nothing here is proven.

## H1 — DIAG log starvation (primary, inference)

Mechanism: the AP gives the modem's DIAG channel no consumer. Mainline has no Qualcomm diagchar and no /dev/diag drain (modem-data-isolation.md rule 4), so the firmware's logging path — ps_logging_helper.c, qshrink compression, diagcomm over glink/SMD/socket (all present in the MODEM.B17/B22 firmware segments per 01) — fills until ps_logging_helper.c:1043 asserts.

Fits: assert text lives in the logging file; timing varies with load (185 s vs 1944.9 s recorded); QRTR/glink was healthy before the assert (qrtr-lookup services listed, qmicli DMS worked).

Prediction: next boot's SFR text stays in ps_logging_helper.c (same file, possibly different address); time-to-assert moves with logging load.

## H2 — IPA QMI handshake unanswered (alternate, inference)

Mechanism: the firmware expects an IPA QMI handshake the AP never answers (no IPA driver proven live on wayne; no rmnet_ipa0) and reports it as an assert ~2 min after registration (ipa_util.c:1089 pattern cited for nitrogen/lavender in MODEM.md).

Fits: assert predates wayne's IPA patches; lavender runs IPA and does not crash per its README.

Weakness: correlation only; lavender's firmware/NV are unknown, so IPA presence is not isolated.

Prediction: SFR text reads ipa_util.c:1089 instead of ps_logging_helper.c; boot with IPA module present vs absent changes assert text or timing.

## H3 — rmtfs/tqftpserv not serving NV/RFSA/EFS (weak)

Weakness: qrtr-lookup already listed modem services (DMS, WDS, UIM, Voice, NAS) and qmicli DMS calls worked before the assert — basic firmware bring-up works; rmtfs was running on the 2026-12-24 live probe.

## H4 — Fixed watchdog/timer (dog_hb-style) (weak)

Weakness: two recorded asserts at 185 s and 1944.9 s — not a fixed interval; downstream `dog_hb` task starvation was seen at 67–87 s on the vendor kernel, a different path.

## Discriminator (one boot)

The SFR text itself. H1 keeps ps_logging_helper.c; H2 should reproduce ipa_util.c:1089. Everything else (timing, IPA on/off) supports but does not decide.
