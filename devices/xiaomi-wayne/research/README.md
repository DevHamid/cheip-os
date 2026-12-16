# Research pack — sources, and what we confirmed or rejected

These files came in as an uploaded archive (`EVIDENCE 1.zip`, 2026-12-16) from an
independent research pass on SDM660 mainline support. They are kept here verbatim because
they carry something we did not have: a source ledger with confidence tags and dates.

**Provenance, stated plainly.** The owner announced two archives ("EVIDENCE 1 and 2").
Both attachments turned out to be byte-identical — same MD5
(`f910461e6e1b5191135748e45e73743b`), same 22,352 bytes, same eight files. So there is one
pack here, not two, and the "second point of view" never arrived. If a second pack exists,
it is not in this repo.

| File | What it is |
|---|---|
| `EVIDENCE.md` | The ledger: claims E1–E15 with source, date and confidence (H/M/L) |
| `RESEARCH.md` | Per-feature answers, effort/odds, and the "new possibilities" list |
| `PMAPORTS-ANALYSIS.md` | What the two pmaports snapshots actually show (6.14.6 vs 7.2.15) |
| `HOWTO-AND-CAVEATS.md` | Bring-up order, safety rules, reporting upstream |
| `AGENT.md` | The playbook the research pass itself followed — reusable |
| `scripts/triage-dmesg.sh` | Read-only device triage; produces the baseline dataset |

## What we checked, and what happened to it

Three of its claims matter to us, so each was tested against the tree we build
(`sdm660-mainline/linux@v7.2.15-sdm660`), not accepted on reputation:

| Claim in the pack | Result | Evidence |
|---|---|---|
| "CAMSS for SDM630/636/660 was accepted upstream in 2020; what is missing is DT and sensors" (E6) | **Confirmed, and stronger than stated** — the driver and a complete `camss` node are both in our tree, `disabled` | `camss.c:5600` `sdm660_resources`, `:5752` compatible; `sdm630.dtsi:1972` node, `:2027` CCI node |
| "Idle states are mis-encoded and the firmware is OSI-only" (E7) | **Consistent with our DTS** — `sdm630.dtsi:197` `entry-method = "psci"`, `perf_cpu_sleep_1`/`pwr_cpu_sleep_1` at `0x40000003` | still needs a phone measurement |
| "A 28-patch IPA v2.6L port exists and is blocked on uplink TX" (E1) | **Not contradicted** — mainline `drivers/net/ipa/` has no v2.x data, matching our own reading | `drivers/net/ipa/data/` has no sdm660 entry |

What we rejected, and why (this is the part that saves build cycles):

- Its thermal claim ("no `thermal-zones` node exists") is **wrong**: `sdm630.dtsi:2588`
  has nine zones and `:2742` binds `&adreno_gpu` to `gpu_alert0`. The true and useful part
  is narrower — the CPU zones have no cooling map at all.
- Any suggestion that a defconfig change explains a boot failure has to survive
  `prepare-aports.sh`, which copies `config-postmarketos-qcom-sdm660.aarch64` and appends
  `config-additions`. The defconfig is not what we build.

## How to use it

Read `EVIDENCE.md` first; it is the only file where claims carry confidence. Treat
`RESEARCH.md`'s effort estimates as inference — the pack labels them that way itself.
`scripts/triage-dmesg.sh` is the one thing to run on the phone before believing anything
in any of these files, including ours.
