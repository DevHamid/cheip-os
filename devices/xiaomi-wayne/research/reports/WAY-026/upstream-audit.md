# WAY-026 — Kernel tree and upstream tracking: audit

- Worker: fix worker `worker-1-tree` (subagent) / 2026-12-18
- Level: L2 (standard). No hardware step in this report.
- Scope: the SDM660 kernel patch set in `devices/xiaomi-wayne/kernel/`, the base
  tree record, and the upstream series this port tracks (PR 239, PSCI idle
  domains, IPA).
- Method: source-only. Read the repo docs and patches; consulted upstream on
  GitHub and the LKML mirrors. The phone is unreachable (SSH down, serial
  console belongs to another Wayne), so nothing here is device-verified unless
  an existing `PROGRESS.md` entry is cited.

---

## 1. Verified current status (with citations)

### 1.1 Base tree, tag, commit

| item | value | source |
|---|---|---|
| tree | `DevHamid/linux-sdm660`, fork of `sdm660-mainline/linux` | `TECHNICAL.md:156-158` |
| branch | `wayne-cheip` | `TECHNICAL.md:156` |
| base tag | `v7.2.15-sdm660` (7.2.15 stable-based) | `TECHNICAL.md:157`, `CHECKLIST.md:16` |
| upstream tag commit | `1bb1c30`, tagged 2026-11-17 | sdm660-mainline/linux tags page (fetched 2026-12-18) |
| tag commit recorded locally | `4230b3d7516f…` | `research/idle-states-sdm630.md:9` |
| branch head recorded | `bf699c353223f1d647debc725c3b7d01e4b367bc` (recorded 2026-12-16) | `research/idle-states-sdm630.md:7` |
| upstream default branch | `sdm660-7.3.y` (updated 2026-12-08); `sdm660-7.4-rc7` exists (2026-12-15) | sdm660-mainline/linux branches page (fetched 2026-12-18) |

Two facts follow directly:

- The port is on a **7.2.15 release tag while upstream's default branch is
  7.3.y**, with a 7.4-rc7 test branch already open. The IPA series we track is
  explicitly based on 7.3.y (`research/staged/README-IPA.md:35`).
- The recorded tag commit (`4230b3d7…`) and the upstream tag page (`1bb1c30`)
  disagree. The likely explanation is an annotated tag whose tag object and
  peeled commit differ, but that is a hypothesis, not verified. The
  `wayne-cheip` head also could not be read live: the GitHub branch page shows
  only "updated Dec 15, 2026", not a commit id (fetched 2026-12-18). `bf699c35`
  is the last recorded value, not a fresh one.

`wayne-cheip` is not the only branch on the fork: `idle/t6e7290d5-interim`,
`wayne-modem`, `upstreaming/xiaomi-common-v1` and `upstream-xiaomi-common-v1`
also exist (branch page, fetched 2026-12-18). The last two matter for tracking:
a Xiaomi-common upstream series is being prepared, which is where `0001` would
eventually go.

### 1.2 The kernel source is not pinned by this repo

`build/prepare-aports.sh:9-12` copies the kernel package from the pmaports
clone (`$PMA/device/testing/linux-postmarketos-qcom-sdm660`) and renames it to
`linux-xiaomi-wayne`. That clone is created by `pmbootstrap init` from whatever
pmaports master is at build time (`port-images.yml:138-151`). The workflow logs
the **pmbootstrap** commit (`port-images.yml:141`) but not the pmaports commit
and not the kernel `_commit`/`pkgver` that is actually compiled.

So the exact tree/commit an image was built from is **not recoverable from this
repository**. It is only described in prose in `TECHNICAL.md` and one research
document. That is the record gap this card exists to close.

### 1.3 Patch set inventory (`kernel/`)

Ten patches plus a config fragment (`ls kernel/`):

| # | file | origin | upstream status |
|---|---|---|---|
| 0001 | wayne board DTS | local | not upstream; `upstreaming/xiaomi-common-v1` branch exists on the fork |
| 0002 | retention-only idle states | local, shaped after upstream commits `d7b264b1ba6f`, `04a148b9cdf6` | not upstream (see `PROGRESS.md:577-606`) |
| 0003 | enable camss + cci | local | not upstream |
| 0004 | OSM CPU clock driver | PR 239, sha256 `f01cf62a…` | PR **open**, head `9c7be88a099f`, updated 2026-12-12 |
| 0005 | wayne `qcom,osm-no-tz` | local (PR 239 does not set it for sdm660) | not upstream |
| 0006 | CPU thermal cooling maps | local | not upstream |
| 0007 | IPA v2 driver port (42 files) | derived from PR 280 snapshot | PR **open**, snapshot `d98ec4e4`, newer v3 series exists |
| 0008 | IPA v2.6L + BAM DT | derived from PR 280 snapshot | not upstream |
| 0009 | `DMA_PREP_IMM_CMD` flag | local, from an older BAM prerequisite series | not upstream; upstream direction changed (see 2.3) |
| 0010 | IPA cmd const tag mask | local build fix | not upstream |

`kernel/config-additions` enables six symbols (`THP_MADVISE`,
`BATTERY_PMI8998_FG`, `I2C_QCOM_CCI`, `SDM_CPU_OSM_660`, `QCOM_BAM_DMA`,
`RMNET`) and explicitly unsets three (`THP_ALWAYS`, `DEBUG_INFO_BTF`,
`DEBUG_INFO_BTF_MODULES`).

### 1.4 What is actually proven

- **CPU DVFS works on the phone.** `schedutil` ramps the big cluster
  300 MHz ↔ 2.34 GHz and the little cluster to 1.82 GHz; OSM no-TZ init is
  confirmed by dmesg (`CPUFREQ.md:129-149`, `TECHNICAL.md:170-174`). This was
  built from `0004` + `0005`.
- **IPA binds and sets up, but there is no netdev.** The BAM/SMMU fix is
  hardware-verified; `unexpected init_completed response` remains and no
  `rmnet*`/`wwan*` interface appears (`PROGRESS.md:899-939`,
  `TECHNICAL.md:183-188`).
- Everything else in the patch set is build-verified only, not boot-verified
  per patch.

### 1.5 Tracked upstream series, live status (2026-12-18)

- **PR 239 (OSM clock)** `https://github.com/sdm660-mainline/linux/pull/239`:
  **open**, 9 files +2602/-8, merge commit
  `0972217e859413a61544f96710e0c64421433909`, updated 2026-12-12. The review on
  the PR asks for exactly the thing `0005` works around: express the TZ
  assumption as `qcom,osm-no-tz` instead of always taking the no-TZ path.
- **PR 280 (IPA 2.x)** `https://github.com/sdm660-mainline/linux/pull/280`:
  **open**, 50 files +6286/-938, merge commit
  `f75ea2cffbbfc3aefcafbf14d89e975179961931`, updated 2026-12-16. The LKML
  series has moved past our snapshot: v1 16 patches (2026-12-07), v2 14
  patches (2026-12-10), **v3 16 patches (2026-12-14)**.
- **PSCI cluster idle domains:** no sdm660-specific series found in the search
  performed. The closest current work is the sm6125 hierarchical power-domain
  patch, 2026-12-17, `https://patchew.org/linux/20261217161628.18833-1-majidhhdri@gmail.com/`,
  which uses suspend params `0x41000023` (L2 GDHS) and `0x41000043` (L2 power
  collapse) — the latter is the value our own idle research names for a cluster.

---

## 2. Root-cause analysis

### 2.1 One patch can exist twice, and the two copies disagree about whether it is applied

`kernel/0004` is byte-identical to `research/staged/0001` (both sha256
`f01cf62a356a0b247de61e8db469b3d7bb7d4a9ed0f2e267f0fe2d686b164cea`), and
`kernel/0005` is byte-identical to `research/staged/0002` (both
`6a9675742000dda5307f574fc8f08325a81384e4fa69c809773ffa6abe7d3b79`). Yet:

- `CONFLICTS.md:15` (row 3) and `:46` still rule the OSM patch **held/staged**;
- `research/staged/README.md:25-40` says the same;
- `kernel/config-additions:53` labels `CONFIG_SDM_CPU_OSM_660=y` as
  "DVFS TEST BRANCH ONLY (dvfs-osm-test)" even though the file ships in every
  image;
- `CPUFREQ.md:129-149` and `TECHNICAL.md:170-174` record it as **landed and
  hardware-proven**.

All four statements cannot be true. The patches were copied from `staged/` to
`kernel/` without removing or annotating the originals, and each document was
updated by a different task at a different time. This is the classic
two-sources-of-truth failure: the next person who wants to "land the OSM patch"
will find it already applied, or will edit the staged copy and see no effect.

### 2.2 The record is prose, so it drifts and cannot be checked

There is no machine-readable manifest of `kernel/*.patch` (no README in
`kernel/`, no JSON, no checksum file). Every fact about the patch set lives in
narrative Markdown, and `PROGRESS.md` alone is 1040 lines. A checker cannot
tell that `0004 == staged/0001`; a human only notices by hashing by hand.
`TECHNICAL.md:154-160` also describes "two trees, kept in step" as if `kernel/`
mirrored the fork, which is no longer a meaningful statement now that the fork
has five branches and `kernel/` has ten patches.

### 2.3 Upstream moved under the snapshot

- Base: 7.2.15 (2026-11-17) vs default 7.3.y (2026-12-08) vs 7.4-rc7
  (2026-12-15).
- IPA: our `0007`/`0008`/`0009` are derived from the v2-era PR 280 snapshot.
  The current series is v3 (16 patches). The PR now carries commits
  "dmaengine: drop the DMA_PREP_CMD flag from the generic API" and
  "dmaengine: bam_dma: move the control-word flag into a vendor range" (PR 280
  timeline, fetched 2026-12-18). Our `0009` adds a *generic*
  `DMA_PREP_IMM_CMD` flag, i.e. the opposite direction from upstream. It works
  for us, but it is a local fork of the API that will conflict on every rebase.
- OSM: PR 239 is still open and being asked to change the exact property
  (`qcom,osm-no-tz`) that `0005` adds locally. If upstream accepts the
  reviewer's form, `0005` becomes redundant or conflicting.

### 2.4 The patch set cannot be sent upstream in its current form

`0007` has no commit message or `Signed-off-by` at all — it starts directly at
`diff --git a/drivers/dma/qcom/bam_dma.c`. `0006`, `0008`, `0009`, `0010` use
plain `--- a/ +++ b/` diffs with synthetic commit ids (for example
`0d1e6e3f6a8c7d1f0e3f1a2b3c4d5e6f7a8b9c0d`, an obviously sequential hex
string). All are authored by `Hermes dbg-kernel <shifu@hermes.local>`. They
are fine as internal patches, but "watch upstream" has no output path while
they look like this.

### 2.5 IPA DT differs from the reference implementation in two checkable ways

Comparing `kernel/0008` with the PR 280 `sdm630.dtsi` hunk in
`research/staged/0010-ipa-v2-sdm660-PR280.diff`:

- **Register windows match.** Upstream: `reg = <0x147c0000 0x2000>, <0x147c5000 0x2000>` (`:316-317`).
  Ours: identical (`0008-ipa-dts.patch:47-49`). Our patch's comment that the
  split is "illustrative -- verify against the SoC memory map"
  (`0008:45`) is therefore stale: the values are the ones the reference port
  uses, not an invention. The comment invites re-verifying something already
  sourced, and it is the kind of wording that later reads as "unverified value
  in a shipped patch".
- **Missing IOVA reservation and coherency attribute.** Upstream reserves the
  system window (`ipa_sys_window: ipa-system-window { iommu-addresses = <&ipa 0xfd900000 0x100000>; }`,
  staged diff `:302`) and references it with `memory-region = <&ipa_sys_window>;`
  (`:339`) plus `dma-coherent;` (`:341`). Our `0008` has neither. The upstream
  comment states the reservation exists so the DMA allocator "cannot hand out
  an overlapping IOVA" (staged diff `:297-301`).
- **Extra interrupt.** Upstream describes one interrupt, `"ipa"` GIC_SPI 333
  edge. Ours adds a second `"dma"` GIC_SPI 432 level (`0008:52-54`), which is
  the BAM's interrupt already present on the `ipa_bam` node (`0008:87`). No
  hunk in `0007` consumes an IRQ named `"dma"` (`grep` over the patch finds no
  `interrupt-names` handling). It is unused today.

These do not explain the missing `rmnet` netdev by themselves (`PROGRESS.md:899-939`
attributes that to modem startup-event ordering), but they are real deltas from
the implementation that was proven to pass traffic on clover-plus.

---

## 3. Comparable implementations and upstream references

| reference | what it shows | URL / commit |
|---|---|---|
| sdm660-mainline PR 239 | OSM CPU clock driver, the only public implementation; open, reviewer wants TZ path expressed in DT | https://github.com/sdm660-mainline/linux/pull/239 — head `9c7be88a099f`, merge commit `0972217e859413a61544f96710e0c64421433909` |
| sdm660-mainline PR 280 | IPA 2.x integration, tested on clover-plus ("Pings are working, and web pages can be fetched using browser") | https://github.com/sdm660-mainline/linux/pull/280 — merge commit `f75ea2cffbbfc3aefcafbf14d89e975179961931`, snapshot `d98ec4e40ccf` |
| LKML IPA2 v3 series | current upstream form, 16 patches, includes BAM runtime config and the vendor-range control word | `[PATCH v3 00/16] net: ipa: ipa2 support`, Nickolay Goppen, 2026-12-14 (lore/kernelthread; v2 was 2026-12-10, 14 patches) |
| sm6125 cluster idle states | closest PSCI hierarchical power-domain example, with the `0x41000043` L2 power-collapse value | https://patchew.org/linux/20261217161628.18833-1-majidhhdri@gmail.com/ (2026-12-17) |
| IPA2 sdm630 DT node | reference values for IPA/BAM registers and the system-window reservation | `research/staged/0010-ipa-v2-sdm660-PR280.diff:302-361` |
| IPA2 crash report on another device | a real failure mode after bring-up: `ipa_bam.c:732` assert on a call, asus-x00td | PR 280 comment by iAboothahir, 2026-12-16 |
| postmarketOS sdm660 kernel package | the actual source of the tree we compile | pmaports `device/testing/linux-postmarketos-qcom-sdm660`, copied at `build/prepare-aports.sh:9-12` |

Also relevant, already in the repo: `research/idle-states-sdm630.md` (base commit
and idle encoding), `research/AGENT-RUNBOOK.md` section 4 (the pack playbook the
card cites), and `research/CHECKLIST.md:16` (tells the operator to use the
7.2.15 tag).

---

## 4. Concrete next patch or experiment

WAY-026 is a record card, so the next change should make the record
authoritative and checkable, not add kernel features. Do it in this order.

### Experiment A (primary, repo-only): a kernel manifest and a checker

**New file** `devices/xiaomi-wayne/kernel/MANIFEST.md`:

```
# Applied kernel patch set
tree:    DevHamid/linux-sdm660
branch:  wayne-cheip
base:    sdm660-mainline/linux v7.2.15-sdm660
base tag commit (upstream page): 1bb1c30 (2026-11-17)
branch head (recorded 2026-12-16): bf699c353223f1d647debc725c3b7d01e4b367bc
upstream default branch at audit: sdm660-7.3.y (2026-12-08)

| file | sha256 | origin | upstream |
|---|---|---|---|
| 0001-... | <sha> | local | not submitted |
| 0004-... | f01cf62a... | PR 239 @ 9c7be88 | open |
...
```

Fill every row with `sha256sum kernel/*.patch`. Record `0004 ==
research/staged/0001` and `0005 == research/staged/0002` explicitly.

**New file** `devices/xiaomi-wayne/tools/patch-manifest-check.py` (about 40 lines,
stdlib only): parse the table, recompute sha256 for every `kernel/*.patch`,
exit non-zero on a missing file, an unlisted file, or a hash mismatch. Also fail
if a file listed as applied still exists under `research/staged/`.

**Exact changes to existing files:**

1. Delete `research/staged/0001-clk-qcom-sdm660-cpu-osm-driver.patch` and
   `research/staged/0002-wayne-osm-no-tz.patch` (or replace them with a
   one-line pointer to `kernel/0004`/`0005`), and rewrite
   `research/staged/README.md` sections 0001/0002 to say "applied, see
   `kernel/MANIFEST.md`".
2. `CONFLICTS.md` row 3: change "Not pushed — held for the owner" to "Landed
   2026-12-17 after on-device proof; upstream PR 239 still open". Keep the
   upstream caveat and the CPRh follow-up.
3. `kernel/config-additions:53`: replace "DVFS TEST BRANCH ONLY
   (dvfs-osm-test)" with the fact that it ships, and note it tracks PR 239
   plus local `0005`.
4. `TECHNICAL.md:154-160`: replace "Two trees, kept in step" with a pointer to
   `kernel/MANIFEST.md` as the single source of truth.

**How to verify in CI:** add one step before the image build:

```yaml
- name: Kernel patch manifest
  run: python3 devices/xiaomi-wayne/tools/patch-manifest-check.py
```

It is fast, needs no phone, and fails on exactly the duplicate/drift class
found here. A green run plus the checker's own output is the evidence.

### Experiment B (repo-only): log what the build actually compiled

In `devices/xiaomi-wayne/build.sh`, after `prepare-aports.sh`:

```sh
git -C "$1" rev-parse HEAD                 # pmaports commit
grep -E '^(_commit|pkgver|pkgrel)=' "$1/device/testing/linux-xiaomi-wayne/APKBUILD" || true
sha256sum "$1/device/testing/linux-xiaomi-wayne"/*.patch
```

This puts the tree commit, package version and patch hashes in the retained
Actions log next to the image that was built from them. If a pin is wanted
later, compare that output against `MANIFEST.md`; start as a warning, not a hard
failure, so a pmaports bump does not block builds.

### Experiment C (optional): an actual upstream watch

The card says "watch sdm660-mainline/linux" but nothing does. Add
`devices/xiaomi-wayne/research/scripts/upstream-status.sh`:

```sh
gh api repos/sdm660-mainline/linux/pulls/239 --jq '[.state,.head.sha,.updated_at]|@tsv'
gh api repos/sdm660-mainline/linux/pulls/280 --jq '[.state,.head.sha,.updated_at]|@tsv'
gh api repos/sdm660-mainline/linux/branches --jq '.[].name'
```

Run it manually when the base is touched, or wire it to a weekly scheduled
workflow (`on: schedule: - cron: "0 6 * * 1"`). Do not make it a gate.

### Follow-up kernel experiment (separate card, not this one)

On a scratch branch, bring `0008` in line with the reference: add the
`ipa_sys_window` reserved-memory node and `memory-region` property exactly as
in `research/staged/0010-ipa-v2-sdm660-PR280.diff:302-341`, and either drop the
unused `"dma"` interrupt or document what consumes it. Verify in CI by decoding
the DTB from the boot artifact (the `ipa_sys_window` node must be present).
Verify on device later with a fresh verified p58 backup, then `ip link` for a
`rmnet*` interface and `dmesg | grep -i ipa`. Keep the current p58 image; this
does not replace the modem-event work.

---

## 5. Risks and rollback

| action | risk | mitigation / rollback |
|---|---|---|
| Delete staged duplicates | Loses the "we decided" narrative if the README is not rewritten | Keep the reasoning in `CONFLICTS.md`; `git revert` restores the files |
| Manifest checker as a CI step | Fails on every intentional patch edit until the manifest is refreshed in the same commit | Refresh the manifest in the same commit; if it blocks an urgent build, remove the step (one line) |
| Log pmaports/kernel commit | None (read-only); a hard pin later could break on pmaports bumps | Start as logging only; pin only after a baseline run |
| Weekly watch workflow | Consumes a few minutes of CI on a schedule | Delete the workflow; nothing else depends on it |
| Follow-up `0008` DT change | IPA probe or DMA regression; boot is unaffected | Flash only p58 after a verified backup; restore the documented backup (the pre-ef2e8db image is `da28313f…`, `PROGRESS.md:1038`) |
| Upstream rebase to 7.3.y | PR 239/IPA hunks will conflict | Keep 7.2.15 as the shipped baseline until a 7.3.y build boots; do one change per flash |

What is **not** tested by any of this: boot, IPA traffic, standby current. A
manifest proves what we build, never that it runs.

---

## 6. Board card updates for WAY-026

Proposed edits to `board/linux-wayne-mainline/01-ready/WAY-026.md` (not applied
by this worker; the card is owned by its assignee):

**Summary** — keep, but add the concrete record:

```
Record tree, tag, commit for every image; watch sdm660-mainline/linux.
Current record (2026-12-18):
  DevHamid/linux-sdm660 wayne-cheip @ bf699c35 (recorded 2026-12-16)
  base sdm660-mainline/linux v7.2.15-sdm660 (tag page: 1bb1c30, 2026-11-17)
  upstream default: sdm660-7.3.y; tracked: PR 239 (open), IPA PR 280 (open) + LKML v3
  Applied patches: kernel/MANIFEST.md (10 patches, config-additions)
```

**Acceptance** — add two items that QC can verify without a phone:

- `tools/patch-manifest-check.py` exits 0 and `kernel/MANIFEST.md` lists all
  ten patches with hashes; no applied patch remains under `research/staged/`.
- A CI run logs the pmaports commit and the `linux-xiaomi-wayne` `_commit`/
  `pkgver` used for its image.

**Evidence** — add:

- `research/reports/WAY-026/upstream-audit.md` (this report)
- `research/staged/README-IPA.md`, `research/idle-states-sdm630.md` (tree record)

**Fix report** (from `research/templates/fix-report.md`):

```
- Worker / date: worker-1-tree / 2026-12-18
- Level: L2
- Failing check IDs: WAY-026 (tree/upstream record)
- Root cause: patch set duplicated in kernel/ and research/staged/ with
  contradictory docs; no machine-readable tree/tag/commit record; build
  source not pinned or logged.
- Change: this audit report; MANIFEST + checker proposed (not yet applied).
- Target IDs now PASS: no (record corrected, checker not yet installed)
- Regressions: none (no kernel change)
- Rollback: revert the manifest commit; restore staged files from git
- Human needed: approve deleting staged duplicates and rebasing to 7.3.y
```

**Status** — stays `01-ready` until the manifest checker is in CI; then
`02-in-progress` → QC. **Depends on:** none.

**Human decision needed:** whether to rebase the port to upstream `sdm660-7.3.y`
(the default branch, which the IPA and OSM work targets) or stay on
`v7.2.15-sdm660` until the next flash. That is a policy call, not a source
question, and it changes what "the tree" in this card means.
