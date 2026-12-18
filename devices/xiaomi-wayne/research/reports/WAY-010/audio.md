# Audio stack on the Mi 6X (card WAY-010)

- Worker: fix worker (source-level only), 2026-12-18
- Card: WAY-010 "Audio (speaker, mic, earpiece, headset)", board
  `linux-wayne-mainline`, station S4 Audio/Haptics
- Phone state during this work: **unreachable**. SSH is down and the only serial
  console on the host belongs to a different Wayne running ImmortalWrt
  (`PROGRESS.md:1065`, `ASSESSMENT.md`). Nothing below is a new hardware
  observation; every on-device line is quoted from the project records.
- Method: read the device package, kernel patches, pmaports snapshot, the kernel
  at `sdm660-mainline/linux@v7.2.15-sdm660`, upstream mainline via
  git.kernel.org, and the SDM660 UCM repository at commit
  `99f1f6af11642c3305a4c2de7a21d9d0ae7b9197`. No phone was touched, no kernel
  was built.

Status words follow the project's meaning: **works** = seen on the phone;
**enablement** = code/DTS exists, not seen; **port** = code does not exist;
**unknown** = exists, nobody has watched it.

---

## 1. Verified current status

### 1.1 Kernel configuration (source-level, verified)

The image builds `linux-xiaomi-wayne` from the postmarketOS sdm660 config plus
`kernel/config-additions` (`build/prepare-aports.sh`). In the current pmaports
`main` config (`config-postmarketos-qcom-sdm660.aarch64`, 8191 lines):

| symbol | value | line |
|---|---|---|
| `CONFIG_SND_SOC_QDSP6` | `=m` (AFE/ASM/ADM/routing/APM/PRM all `=m`) | 4532 |
| `CONFIG_SND_SOC_SM8250` | `=m` (the machine driver, see 1.2) | 4535 |
| `CONFIG_SND_SOC_MSM8916_WCD_ANALOG` | `=m` (PM660L analog codec) | 4686 |
| `CONFIG_SND_SOC_MSM8916_WCD_DIGITAL` | `=m` (LPASS digital codec) | 4687 |
| `CONFIG_SND_SOC_TAS2557` | `=m` (speaker smart amp) | 4748 |
| `CONFIG_QCOM_Q6V5_PAS` | `=m` (ADSP/CDSP remoteproc) | 5990 |
| `CONFIG_QCOM_APR` | `=m` | 6086 |
| `CONFIG_PINCTRL_LPASS_LPI` / `..._SDM660_LPASS_LPI` | `=m` / `=m` | 2881 / 2884 |
| `CONFIG_SND_SOC_WCD9335`, `CONFIG_SND_SOC_WSA881X` | not set | 4778, 4808 |

`kernel/config-additions:1-63` adds no `SND_*` line: the base config already
has everything the tree needs. `CONFLICTS.md:20` (row 7) rules the internal
PM660L analog path only, and the config matches that ruling.

### 1.2 Machine driver and DAI links (verified in the fork)

- `sound/soc/qcom/sm8250.c:213` in `sdm660-mainline/linux@v7.2.15-sdm660`:
  `{ .compatible = "qcom,sdm660-sndcard", .data = "sdm660" }`. The sdm660
  machine driver lives in `sm8250.c`, gated by `CONFIG_SND_SOC_SM8250`
  (`PROGRESS.md:702-711`).
- Same file upstream (mainline master, fetched from git.kernel.org):
  `sm8250.c:232` has the identical match entry, and `:133`/`:141` handle
  `LPI_MI2S_RX_0` / `LPI_MI2S_TX_3`. The support is **merged upstream**, not
  only in the fork (see §3).
- The board DTS binds it: `sdm660-xiaomi-jasmine.dts:649-651`
  `&sound { compatible = "qcom,sdm660-sndcard"; model = "Xiaomi Mi A2"; ... }`.
- DAI links (`sdm660-xiaomi-jasmine.dts:673-737`):
  - `MultiMedia1` / `MultiMedia2` — front ends, cpu `&q6asmdai` (`:677`, `:685`)
  - `Internal MI2S Playback` — cpu `&q6afedai LPI_MI2S_RX_0`, platform
    `&q6routing`, codecs `&pm660l_codec 0` + `&lpass_codec 0` (`:689-704`)
  - `Primary MI2S Playback` — cpu `&q6afedai PRIMARY_MI2S_RX`, platform
    `&q6routing`, codec `&tas2557` (`:706-720`)
  - `Internal MI2S Capture` — cpu `&q6afedai LPI_MI2S_TX_3`, platform
    `&q6routing`, codecs `&pm660l_codec 1` + `&lpass_codec 1` (`:722-737`)
- `&q6afedai` port properties: `dai@16` = `PRIMARY_MI2S_RX` sd-lines 0,
  `dai@81` = `LPI_MI2S_RX_0` sd-lines 0 1, `dai@88` = `LPI_MI2S_TX_3` sd-lines
  0 1 (`sdm660-xiaomi-jasmine.dts:316-331`); `&q6asmdai` `dai@0`/`dai@1`
  (`:333-341`).

### 1.3 Codecs, ADSP and clocks (verified in the fork)

- **Analog codec:** `pm660l_codec: audio-codec@f000`, compatible
  `qcom,pm8916-wcd-analog-codec`, `#sound-dai-cells = <1>`,
  `status = "disabled"` (`pm660l.dtsi:90-128`). Enabled with supplies
  `vdd-cdc-io`/`vdd-cdc-tx-rx-cx` = `vreg_s4a_2p04`, `vdd-micbias` =
  `vreg_l7b_3p125`, `qcom,micbias-lvl = <2600>`, `qcom,micbias1-ext-cap`
  (`sdm660-xiaomi-jasmine.dts:277-286`).
- **Digital codec:** `lpass_codec: audio-codec@152c0000`, compatible
  `qcom,msm8916-wcd-digital-codec`, clocks `int_cdc_bclk` (fixed 1.536 MHz,
  `sdm630.dtsi:35-40`) and `&q6afecc LPASS_CLK_ID_INT_MCLK_0` (9.6 MHz assigned),
  `sound-name-prefix = "Digital"`, `status = "disabled"`
  (`sdm630.dtsi:2329-2344`); enabled at `sdm660-xiaomi-jasmine.dts:196-198`.
- **Speaker amp:** `tas2557: codec@4c` on `blsp_i2c6`, compatible
  `ti,tas2557`, reset GPIO 77, IRQ GPIO 73, supplies `vbat`/`iovdd`/`avdd`/
  `dvdd` (`sdm660-xiaomi-jasmine.dts:176-194`).
- **ADSP remoteproc:** `adsp_pil: remoteproc@15700000`, compatible
  `qcom,sdm660-adsp-pas`, glink edge with APR services `q6afe`/`q6asm`/
  `q6adm`/`q6routing` (`sdm630.dtsi:2346-2468`). The driver's match entry is
  `qcom_q6v5_pas.c:1678`, and `adsp_resource_init` requests `adsp.mdt` with
  `auto_boot = true` (`:965-973`).
- `sound: sound { };` is an empty node in the SoC dtsi (`sdm630.dtsi:2585`),
  filled in by the board DTS.

The wayne board file changes only the model and Wi-Fi rail:
`&sound { model = "Xiaomi Mi 6X"; }` (`kernel/0001-arm64-dts-qcom-Add-Xiaomi-Mi-6X-wayne.patch:51-53`).
All audio wiring is inherited from jasmine unchanged.

### 1.4 What has been seen on the phone (quoted from `PROGRESS.md`)

- **Card present:** `Card 0 [X6X]: sdm660 - Xiaomi Mi 6X` in
  `/proc/asound/cards` (`PROGRESS.md:748`).
- **PCMs and mixers:** `aplay -l` lists `MultiMedia1`/`MultiMedia2`;
  `/proc/asound/devices` lists playback + capture; **1209 mixer controls**
  (`PROGRESS.md:841-846`).
- **No tone test, no microphone test, no headphone test.** The speaker tone was
  attempted but needed interactive approval and was not completed
  (`PROGRESS.md:845-846`, `CHANGELOG.md:46-47`).

That is the entire on-device evidence. `aplay -l`, `arecord -l` and a mixer
surface are level A (hardware recognised), not level B (works) in
`CHECKLIST.md`.

**Inference, not measurement:** registering the card requires every component
of every DAI link to probe (`snd_soc_register_card()` defers otherwise). The card
therefore exists only if the ADSP is running and the APR services registered,
and if all three codecs (PM660L analog, LPASS digital, TAS2557) plus the
q6routing platform component bound. So ADSP boot and TAS2557 presence are implied by the card, but no dmesg
line for `15700000.remoteproc` or `tas2557` was ever recorded. That read is the
first thing to capture on the next boot.

### 1.5 Userspace: UCM (source-level, verified)

- `device-xiaomi-wayne` depends on `alsa-utils` but **not** on any UCM
  package (`pmaports/device-xiaomi-wayne/APKBUILD:34-64`, `alsa-utils` at
  `:61`). The jasmine device package does not either.
- pmaports carries `device/testing/alsa-ucm-conf-qcom-sdm660`
  (`pkgver=1.2.16_git20261118`, source commit `99f1f6a…`), built from
  `github.com/sdm660-mainline/alsa-ucm-conf`. It is a dedicated SDM660 UCM
  package, as `research/PMAPORTS-ANALYSIS.md:29` records.
- UCM lookup for a hardware card is
  `ucm2/conf.d/${CardDriver}/${CardLongName}.conf` (`ucm.conf:51`, `:75-78`).
  For this card `CardDriver` = `sdm660` and `CardLongName` = `Xiaomi Mi 6X`.
  The package has `conf.d/sdm660/Xiaomi Mi A2.conf ->
  ../../Xiaomi/jasmine/jasmine.conf` and the other sdm660 boards, but **no
  `Xiaomi Mi 6X.conf`**.
- The jasmine UCM content defines only three devices: `Earpiece`
  (`Xiaomi/jasmine/HiFi.conf:13`), `Mic` (`:39`) and `Speaker` (`:60`). There
  is **no `Headphones` and no `Headset Mic`**, although the PM660L analog
  codec exposes the headphone path and MBHC jack detection
  (`pm660l.dtsi` mbhc widgets).
- `parity-check.sh:150` only runs `alsaucm listcards | grep -q .`, which can
  pass merely because a card exists. The real check is
  `alsaucm -c X6X list _verbs` (see §4).

### 1.6 Firmware (verified from packages and the loader)

- `firmware-xiaomi-jasmine_sprout` ships **only** ath10k WCN3990 files and
  `postmarketos/a512_zap.mbn` (`pmaports`-equivalent APKBUILD `package()`).
  It ships **no ADSP firmware and no TAS2557 DSP firmware**.
- ADSP firmware comes from the phone's own stock partitions:
  `msm-firmware-loader` mounts `apnhlos bluetooth dsp modem persist vendor RADIO`
  read-only (`msm-firmware-loader.sh:45-58`), links `image/*` and
  `firmware/*` blobs into `/run/msm-firmware-loader/target` (`:163-187`) and
  points `/sys/module/firmware_class/parameters/path` there (`:296`). The
  initramfs hook reloads `qcom_q6v5_pas` after that
  (`00-msm-firmware-loader.sh`).
- The TAS2557 driver requests `tas2557_uCDSP.bin` (PG2.x) or
  `tas2557_pg1p0_uCDSP.bin` (PG1.0) and says plainly: *"Without loaded firmware
  the device produces no audio"* (`tas2557.c:8-10`, `MODULE_FIRMWARE` at
  `:2474`). Its `Speaker Playback Volume` control is `tas2557.c:2092`. No
  pmOS package provides that blob; only the stock vendor partition can.

---

## 2. Root-cause analysis: what is actually missing

Ordered by confidence and by what blocks what.

### 2.1 Primary cause: there is no UCM configuration for this card

The card is a DPCM card: the two `MultiMedia*` front-end PCMs only carry data
to a backend, and each backend must be connected through `q6routing` mixer
controls (`LPI_MI2S_RX_0 Audio Mixer MultiMedia1`, `PRI_MI2S_RX Audio Mixer
MultiMedia1`, …) and codec DAPM paths (`EAR_S`, `RDAC2 MUX`, `Digital RX1 MIX1
INP1`, `Digital CIC1 MUX`, …). With 1209 controls and no UCM, nothing in
userspace knows which ones to set. `aplay -D hw:0,0` opens a PCM but plays into
an unrouted backend.

Two independent defects create this:

1. the UCM package is not installed (not a dependency, §1.5);
2. even when installed, the entry is `Xiaomi Mi A2.conf`, and this card's long
   name is `Xiaomi Mi 6X` (set in `kernel/0001...patch:51-53`), so lookup
   fails.

That is why "card and PCMs present" and "no sound" are both true and not
contradictory.

### 2.2 UCM content gaps

Even after 2.1, the existing UCM covers only earpiece, mic and speaker. The
headphone and headset-mic paths (PM660L HPHL/HPHR + MBHC jack) are unconfigured,
and the call path is not addressed at all. The jack widget setup is done by
`qcom_snd_wcd_jack_setup()` in the machine driver (`sm8250.c` `snd_init`), so the
kernel side of jack detection exists.

### 2.3 Speaker amp firmware

The speaker link goes through the TAS2557, whose DSP firmware is not packaged.
If the vendor partition does not carry `tas2557_uCDSP.bin` (or the PG1.0 name),
the amp will register but stay silent (`tas2557.c:8-10`). This only affects
speaker playback; earpiece and mic go through the PM660L/LPASS codecs.

### 2.4 ADSP firmware source is implicit

Nothing in the pmOS packages ships `adsp.mdt`; it comes from the stock `dsp`
or `vendor` partition via `msm-firmware-loader`. This works as long as those
partitions are intact — this port never writes them (`TECHNICAL.md:85-101`) —
but it is an undeclared dependency: a device whose vendor partition is
different or wiped loses the whole card. The card having registered (§1.4)
suggests the firmware was found, but that is inference.

### 2.5 Codec compatibility hypothesis (unproven, do not act on it yet)

The PM660L analog codec is described as `qcom,pm8916-wcd-analog-codec`, and the
driver's match table accepts only `pm8916`, `pm8950` and `pm8953`
(`msm8916-wcd-analog.c:1391-1395`). The SDM660 sound-card series added a
PM660L compatible and a "cajon 2.0" quirk in its review history (§3); the fork's
driver does not have the PM660L entry. The node does probe today (the card
exists), so the register map is at least compatible enough to bind. Whether
PM660L-specific differences (headphone impedance/earpiece gain/mic bias)
matter is unknown and only a hardware test can say. Do not patch the
compatible string speculatively.

### 2.6 No voice-call path

Calls need `q6voice` (Q6 voice DAI) and the modem audio path, neither of which
is in the tree. `CONFLICTS.md:60-61` says this correctly. Out of scope for this
card's first sound.

### 2.7 Documentation inconsistency

`FEATURES.md:20` still calls audio a **port** ("no sdm660 machine driver")
and `FEATURES.md:59-61` repeats it. `ASSESSMENT.md:102-109` and
`PROGRESS.md:702-726` already corrected that. The machine driver is in the
tree and upstream. `CONFLICTS.md:60-61` ("until the machine driver series
lands") is likewise stale in wording. These should be corrected when the card
closes, not by this worker.

---

## 3. Comparable implementations and upstream references

| reference | what it establishes | URL / id |
|---|---|---|
| Upstream merge of the SDM660 sound card and internal MI2S series | The same machine-driver support we use (`sm8250.c`, LPI MI2S RX0/TX3, q6routing LPI MI2S, PM660L analog compatible) is in mainline. Merge commit `f3caa0b02455409eec4673ddd8df72d8bcad4e98`, 2026-08-01, authored by Mark Brown. | https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git/commit/?id=f3caa0b02455409eec4673ddd8df72d8bcad4e98 |
| `[PATCH v2 00/11] SDM660 sound card and internal MI2S support` (Richard Acayan) | The design rationale: SDM660 connects to a digital and an analog codec over "internal" MI2S, like MSM8916/MSM8953. Message-ID `20260304195815.52347-1-mailingradian@gmail.com`. | https://lwn.net/Articles/1061520 |
| `[PATCH v6 00/15]` of the same series (2026-07-31) | Final revision; patches 11-12 add `LPI_MI2S_RX_0`/`LPI_MI2S_TX_3` and the SDM660 compatible to `sm8250.c`. | https://lore.kernel.org/all/?q=SDM660+sound+card+and+internal+MI2S |
| Fork at our build tag | `sm8250.c:213` match entry; `sdm630.dtsi:2329` digital codec; `:2346` ADSP; `sdm660-xiaomi-jasmine.dts:649` sound node. | `sdm660-mainline/linux@v7.2.15-sdm660` |
| pmaports UCM package | `alsa-ucm-conf-qcom-sdm660` 1.2.16_git20261118, UCM from `sdm660-mainline/alsa-ucm-conf` at `99f1f6af11642c3305a4c2de7a21d9d0ae7b9197`. | https://gitlab.nura.eco/nura/pmaports/-/tree/main/device/testing/alsa-ucm-conf-qcom-sdm660 |
| UCM content for jasmine | The three use cases and the exact mixer names this card exposes; `conf.d/sdm660/Xiaomi Mi A2.conf` is the lookup entry we lack. | https://github.com/sdm660-mainline/alsa-ucm-conf |
| Same UCM repo: lavender, tulip, clover | Other SDM660 boards with their own lookup entries; pattern for adding a board. | https://github.com/sdm660-mainline/alsa-ucm-conf/tree/99f1f6af11642c3305a4c2de7a21d9d0ae7b9197/ucm2/conf.d/sdm660 |
| `apq8016_sbc.c`, `msm8916-wcd-analog.c`, `msm8916-wcd-digital.c` | The MSM8916 predecessor of the internal-MI2S card design (same codec pair, same q6 DSP). | `sound/soc/qcom/apq8016_sbc.c`; `sound/soc/codecs/msm8916-wcd-analog.c` |
| Q6 ADSP PAS driver | `adsp.mdt`, `auto_boot`, match at `qcom_q6v5_pas.c:1678`, `:965-973`. | `drivers/remoteproc/qcom_q6v5_pas.c` |
| Nura/community wiki claim (E8) | "internal codec (headphone out, internal mic) works since 6.17 in the community tree" — a community-tree claim, not upstream proof. | `research/EVIDENCE.md` E8 (wiki.nura.eco snippet, page bot-blocked) |

---

## 4. Concrete next patch or experiment

### Step 0 (no rebuild, L0/L1): manual route test on the next accessible boot

This isolates "UCM missing" from "hardware broken" without changing anything.
Record verbatim first:

```
cat /proc/asound/cards
cat /sys/class/remoteproc/remoteproc*/name
cat /sys/class/remoteproc/remoteproc*/state
cat /sys/class/remoteproc/remoteproc*/firmware
dmesg | grep -iE 'adsp|apr|q6|wcd|tas2557|lpass|asoc|snd'
ls -l /run/msm-firmware-loader/target/adsp.* /run/msm-firmware-loader/target/tas2557*
amixer -c0 contents > /tmp/mixers.txt      # needed to validate every UCM name
```

Then set the speaker route by hand, at low volume, and play a short tone:

```
amixer -c0 cset name='PRI_MI2S_RX Audio Mixer MultiMedia1' 1
amixer -c0 cset name='Speaker Playback Volume' 4        # low, not 14
speaker-test -D hw:0,0 -t sine -f 440 -c 2 -l 1
```

This is an L1 action (reversible userspace change on a running phone, no
rebuild); a tone at low volume is the only way to move `audio.speaker` from
MANUAL to a real answer. If the speaker is silent but `dmesg` shows a TAS2557
firmware error, the cause is §2.3.

### Step 1 (patch): install the UCM and add the card-name entry

File: `devices/xiaomi-wayne/pmaports/device-xiaomi-wayne/APKBUILD`

```
 depends="
 	...
+	alsa-ucm-conf-qcom-sdm660
 	alsa-utils
 	...
```

and in `package()`:

```
+	# The SDM660 UCM has entries for the Mi A2 and other sdm660 boards but
+	# not this one. UCM lookup is ucm2/conf.d/${CardDriver}/${CardLongName}.conf
+	# and our card is driver "sdm660", long name "Xiaomi Mi 6X" (the model
+	# set by &sound in the wayne DTS). The Mi A2 entry is the same hardware
+	# path; point ours at it instead of copying the file.
+	install -d "$pkgdir"/usr/share/alsa/ucm2/conf.d/sdm660
+	ln -s ../../Xiaomi/jasmine/jasmine.conf \
+		"$pkgdir"/usr/share/alsa/ucm2/conf.d/sdm660/"Xiaomi Mi 6X.conf"
```

Notes:
- `alsa-ucm-conf-qcom-sdm660` lives in pmaports `testing`. If the binary repo
  used by CI does not carry it, pmbootstrap builds it from the aports clone
  (tiny package, GitHub source). If that is unacceptable, the fallback is to
  vendor `Xiaomi/jasmine/{jasmine,HiFi}.conf` into the device package and own
  the copy; that is worse for upstream tracking and should only be done if the
  package cannot be resolved.
- Do not edit the UCM package itself from this repo; a symlink in our package
  is the smallest owned change.
- A second patch (after Step 0's mixer dump) can add `Headphones` and
  `Headset Mic` sections to a wayne-local UCM override. That needs the real
  control names; do not guess them.

### Step 2 (CI verification)

The UCM lives in the rootfs, not the boot image, so verify the published
`xiaomi-wayne.img.xz` with the existing scanner:

```
python3 build/scan-image.py xiaomi-wayne.img.xz \
  "Xiaomi Mi 6X.conf" "PRI_MI2S_RX Audio Mixer MultiMedia1" \
  "SectionDevice.\"Speaker\"" "alsa-ucm-conf-qcom-sdm660"
```

All four strings must be found. A green workflow run alone is not evidence
(`PROGRESS.md:507-533` records three silent-cache failures of exactly this
kind).

### Step 3 (device verification later, needs the phone)

```
alsaucm -c X6X list _verbs
alsaucm -c X6X list _devices
alsaucm -c X6X set _verb HiFi set _enadev Speaker
speaker-test -D hw:0,0 -t sine -f 440 -c 2 -l 1     # human hears it
alsaucm -c X6X set _verb HiFi set _enadev Earpiece # human at the earpiece
alsaucm -c X6X set _verb HiFi set _enadev Mic
arecord -D hw:0,1 -d 3 -f S16_LE -r 48000 -c 1 /tmp/mic.wav   # non-silent
```

Expected parity results: `audio.cards`, `audio.playback`, `audio.capture`,
`audio.ucm` PASS; `audio.speaker` and `audio.mic` become real MANUAL/PASS
answers instead of untested. Headphones/headset mic need the second UCM patch.

---

## 5. Risks and rollback

| change | risk | rollback |
|---|---|---|
| Add `alsa-ucm-conf-qcom-sdm660` + symlink | None to hardware; adds ~100 KB of text to the rootfs. A wrong UCM could set a bad mixer combination, but only when a verb/device is explicitly selected. | Remove the dependency and the symlink; reboot clears mixer state. |
| Manual mixer routing (Step 0) | Loud tone at full gain can damage the speaker or hearing; TAS2557 drives the speaker directly. | Start at `Speaker Playback Volume` 4 or below, use a short tone; `amixer ... 0` or reboot restores defaults. Do **not** run `alsactl store` with experimental values. |
| TAS2557 DSP firmware | If the vendor blob is missing or the wrong PG version, the amp may raise its IRQ or fail to enable; no permanent damage expected. | `rmmod tas2557` / reboot; never write the vendor partition. |
| ADSP firmware from stock partitions | Nothing is written; if the partition is absent the card disappears and the fallback is the previous image. | Reboot the previous image. |
| UCM override for headphones (later) | Wrong control names make `alsaucm` fail cleanly; wrong DAPM path could leave the codec biased. | Remove the override file. |

No step in this report writes a partition. The general rule from the port
still applies: a green CI run is not evidence until the artifact is read.

---

## 6. Board card updates for WAY-010

Proposed text (do not edit the card from this worker; paste when the card is
picked up):

**Summary**
> Machine driver is in the tree (`sm8250.c:213`) and merged upstream; the card,
> two front-end PCMs, capture and 1209 mixer controls were seen on the phone.
> What is missing is userspace routing: no UCM package is installed and the
> SDM660 UCM has no entry for card long name "Xiaomi Mi 6X". No tone, mic,
> earpiece or headset test has ever been done.

**Acceptance (QC)**
> - `alsaucm -c X6X list _verbs` shows HiFi and `list _devices` shows
>   Earpiece/Mic/Speaker.
> - Human hears a low-volume tone on the speaker and earpiece; `arecord` mic
>   peak > 50 (the `parity-check.sh:151-158` criteria).
> - `audio.ucm` PASS, not WARN; `audio.cards/playback/capture` still PASS.
> - No new FAIL elsewhere.

**Fix report** (per `research/templates/fix-report.md`)
> - Level used: L0/L1 source work only (phone unreachable).
> - Root cause: no UCM installed and no UCM entry for this card's long name;
>   speaker additionally needs TAS2557 DSP firmware that no package ships.
> - Change: none applied yet; exact APKBUILD patch is in
>   `research/reports/WAY-010/audio.md` §4.
> - Target IDs now PASS: none (nothing changed yet).
> - Human steps still needed: one boot with the new rootfs; `amixer -c0
>   contents`; a low-volume tone; a mic recording.

**Status**
> Keep `01-ready`; the report is source-level and the card cannot pass its
> acceptance criteria without a booted phone. Move to `02-in-progress` only
> when the APKBUILD patch is applied.
