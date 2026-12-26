# Wayne audio: machine driver, routes, UCM — audit and live-verification recipe

Card `t_6ea77747`. Scope: is the sdm660 ASoC machine driver built, which mixer
routes exist on the `X6X` card, and what is proven vs. still unproven for
speaker / earpiece / headphones / mic / headset jack / call audio.

Evidence tags: **[H]** read from source or a live system, **[D]** derived by
reading source (not yet observed on the card), **[open]** needs the phone.

Tree audited: `github.com/sdm660-mainline/linux` tag `v7.2.15-sdm660`
(commit `1bb1c30`, 2026-10-10) — the exact tag pmaports builds — plus this
repo's `devices/xiaomi-wayne/kernel/*.patch` and the pmaports `main` branch
`device/testing/linux-postmarketos-qcom-sdm660` (`pkgver=7.2.15`, `pkgrel=2`).

## 1. Verdict

* There is **no `CONFIG_SND_SOC_SDM660` and no `sound/soc/qcom/sdm660.c`** in
  this tree. The sdm660 machine driver is `sound/soc/qcom/sm8250.c`: it carries
  `{ .compatible = "qcom,sdm660-sndcard", .data = "sdm660" }` (line 213) and is
  gated by `CONFIG_SND_SOC_SM8250`. **[H]**
* The pmOS 7.2.15 config **does** build it: `CONFIG_SND_SOC_SM8250=m`, together
  with `CONFIG_SND_SOC_TAS2557=m`, `CONFIG_SND_SOC_MSM8916_WCD_ANALOG=m`,
  `CONFIG_SND_SOC_MSM8916_WCD_DIGITAL=m`, `CONFIG_SND_SOC_QDSP6=m`,
  `CONFIG_PINCTRL_SDM660_LPASS_LPI=m`; `WCD9335`/`WSA881X` off. So the machine
  driver **is built, as a module**. **[H]**
* The card's internal codec path is therefore the PM660L analog codec
  (`msm8916-wcd-analog`) + LPASS digital codec (`msm8916-wcd-digital`), and the
  speaker is the external **TAS2557** amplifier — not an internal codec PA.
* `CONFIG_SND_SOC_SDM660_INT` exists in an **older** pmaports snapshot
  (7.0.14, config dated 2026-10-26): that snapshot sets `SDM660_INT=m` and
  leaves `SM8250` unset. Applying that config to the 7.2.15 tree drops the
  unknown symbol and produces a kernel with **no machine driver at all** —
  i.e. `--- no soundcards ---`. Any image built from a stale pmaports snapshot
  is expected to show exactly the symptom the mic-capture card found on
  2026-12-25. **[H for both configs, D for the consequence]**
* Routes are **not** self-evident from the DTS, and the first version of
  `wayne-audio-route.sh` used names that do not exist on this card
  (`ADC2 MUX AMIC2`, `Digital DEC MUX`, `MultiMedia1 Mixer PRI_MI2S TX`).
  Correct names, with the enum values the drivers actually declare, are in §5.
  The script and the UCM profile have been rewritten from the driver sources
  and from the four sdm660-mainline UCM profiles (§6).

## 2. What the kernel side consists of

| Piece | Where | Symbol / compatible | State |
|---|---|---|---|
| Machine driver | `sound/soc/qcom/sm8250.c` | `CONFIG_SND_SOC_SM8250`, `qcom,sdm660-sndcard` | built `=m` |
| Front-end DAIs | `q6asm-dai.c` | `q6asmdai` (`MultiMedia1`, `MultiMedia2`) | `QDSP6_ASM_DAI=m` |
| Back-end DAIs | `q6afe-dai.c` | `q6afedai` (`PRIMARY_MI2S_RX`, `LPI_MI2S_RX_0`, `LPI_MI2S_TX_3`) | `QDSP6_AFE_DAI=m` |
| Routing | `q6routing.c` | `q6routing` mixer controls | `QDSP6_ROUTING=m` |
| Analog codec | `codecs/msm8916-wcd-analog.c` | `qcom,pm8916-wcd-analog-codec` (`&pm660l_codec`) | `MSM8916_WCD_ANALOG=m` |
| Digital codec | `codecs/msm8916-wcd-digital.c` | `&lpass_codec`, `sound-name-prefix = "Digital"` | `MSM8916_WCD_DIGITAL=m` |
| Speaker amp | `codecs/tas2557.c` | `ti,tas2557` on `&blsp_i2c6` (0x4c, reset GPIO 77) | `TAS2557=m` |
| Voice-call DSP | — | `q6voice` / CVP | **absent from the tree** |

The wayne DTS (`0001-arm64-dts-qcom-Add-Xiaomi-Mi-6X-wayne.patch`) is a
23-line file that `#include`s `sdm660-xiaomi-jasmine.dts` and changes only the
machine model, the compatible and the Wi-Fi 3.3 V rail. Every audio node,
DAI link, pinctrl state and codec supply is therefore **jasmine's**, byte for
byte. **[H]**

DAI links in that DTS (`&sound`):

| Link | FE | BE | Codec DAIs |
|---|---|---|---|
| MultiMedia1 / MultiMedia2 | `q6asmdai` MM1/MM2 | — | (FE only) |
| Primary MI2S Playback | MM* | `PRIMARY_MI2S_RX` | `&tas2557` |
| Internal MI2S Playback | MM* | `LPI_MI2S_RX_0` | `&pm660l_codec 0`, `&lpass_codec 0` |
| Internal MI2S Capture | MM* | `LPI_MI2S_TX_3` | `&pm660l_codec 1`, `&lpass_codec 1` |

## 3. Card identity: `X6X`

ALSA derives the card id from the **last word** of the short name, and prefixes
the first letter when that word starts with a digit
(`sound/core/init.c:retrieve_id_from_card_name()` +
`copy_valid_id_string()`). **[H]**

```
model = "Xiaomi Mi 6X"  ->  last word "6X" -> starts with a digit
                        ->  'X' + "6X"      ->  card id "X6X"
```

Observed on the phone on 2026-12-17/20: `0 [X6X]: sdm660 - Xiaomi Mi 6X`
(id `X6X`, driver `sdm660`, long name `Xiaomi Mi 6X`). The id is deterministic,
so a UCM profile may rely on it.

## 4. Why `alsaucm` could not find the old template

UCM2 lookup (alsa-lib `ucm/parser.c`, driven by `ucm2/ucm.conf`) probes, in
order: `ucm2/conf.d/<CardDriver>/<CardLongName>.conf`, then
`ucm2/conf.d/<CardDriver>/<CardDriver>.conf`, then the obsolete
`ucm2/<CardDriver>/<CardDriver>.conf`. **[H]**

For this card that is `conf.d/sdm660/Xiaomi Mi 6X.conf`. The template that was
shipped at `ucm2/X6X/HiFi.conf` is **not on any probed path**, and it also used
UCM1-style `sectionDevice` keys under a `#!exconf` header instead of UCM2
`Syntax 7`/`Syntax 3` sections, so `alsaucm -c X6X` could never have loaded it.
**[H]**

What the package ships now (§6): a one-line mapping file on the real probe
path plus a `Xiaomi/wayne` profile directory, mirroring the layout upstream
uses for `Xiaomi/jasmine` (`conf.d/sdm660/Xiaomi Mi A2.conf` →
`../../Xiaomi/jasmine/jasmine.conf`).

## 5. Route matrix

Backend names matter: the speaker is on **PRI_MI2S_RX** (external TAS2557),
everything internal (earpiece, headphones, mic) is on **LPI_MI2S** (`INT0`/`INT3`
in downstream terms). The earlier script's comment calling PRI_MI2S "the
internal PM660L/WCD codec path" is wrong. **[H]**

Control naming rule (`soc-dapm.c:dapm_create_or_share_kcontrol`): a mux
widget's control is named after the widget (`"Digital DEC1 MUX"`), a mixer's
control is `"<widget> <control>"` (`"PRI_MI2S_RX Audio Mixer MultiMedia1"`), and
`sound-name-prefix = "Digital"` on `&lpass_codec` prefixes every digital-codec
control. **[H]**

| Route | Controls (name → value) | Status |
|---|---|---|
| **Speaker** (TAS2557) | `PRI_MI2S_RX Audio Mixer MultiMedia1` → 1; `Speaker Playback Volume` → 14 (0 dB) | playback **proven audible 2026-12-20**; volume control **[open]** |
| **Earpiece** | `LPI_MI2S_RX_0 Audio Mixer MultiMedia1` → 1; `Digital RX1 MIX1 INP1` → `RX1`; `RDAC2 MUX` → `RX1`; `EAR_S` → `Switch`; `Digital RX1 Digital Volume` → 84 | **[D]**, identical sequence shipped for jasmine/tulip |
| **Headphones** | `LPI_MI2S_RX_0 Audio Mixer MultiMedia1` → 1; `Digital RX1 MIX1 INP1` → `RX1`; `Digital RX2 MIX1 INP1` → `RX2`; `HPHL` → `Switch`; `HPHR` → `Switch` | **[D]**, identical sequence shipped for clover/lavender |
| **Built-in mic** | `MultiMedia1 Mixer LPI_MI2S_TX_3` → 1 (or `MultiMedia2 Mixer LPI_MI2S_TX_3` for `hw:0,1`); `Digital CIC1 MUX` → `AMIC`; `Digital DEC1 MUX` → `ADC1` | **[D]**, jasmine's shipped sequence; not yet captured on wayne |
| **Headset mic** | `Digital DEC1 MUX` → `ADC2`; `ADC2 MUX` → `INP2`; `ADC2 Volume` → 8 | **[D]**, clover's shipped sequence |
| **Headset jack detect** | kcontrol `Headset Jack`; `SND_JACK_HEADSET\|LINEOUT\|MECHANICAL\|BTN_0..5`; MBHC IRQs from `&pm660l_codec` | **[D]** — `qcom_snd_wcd_jack_setup()` creates the jack for the `LPI_MI2S_RX_0` link and calls the codec's `set_jack()`; the analog codec reports insert/remove/buttons |
| **Call audio** | needs `q6voice` (CVS/CVP) + voice-call FE/BE routes | **missing**: `sound/soc/qcom/qdsp6/` in this tree has no `q6voice*` at all |

Notes that cost time if rediscovered:

* Enum values are what the drivers declare, not guesses:
  `ADC2 MUX` = `ZERO|INP2|INP3` (`adc2_mux_text`), `DEC1/DEC2 MUX` =
  `ZERO|ADC1|ADC2|ADC3|DMIC1|DMIC2` (`dec_mux_text`), `CIC1/CIC2 MUX` =
  `AMIC|DMIC` (`cic_mux_text`), `HPHL/HPHR/EAR_S` = `ZERO|Switch`. **[H]**
* `MultiMedia1 Mixer LPI_MI2S_TX_3` — underscores, and `LPI_`, not
  `PRI_MI2S`. `q6routing.c` registers TX mixers for `PRI_MI2S_TX`,
  `SEC/QUAT/QUIN/TERT_MI2S_TX`, `SLIMBUS_*_TX`, `*_TDM_TX_*` and
  `LPI_MI2S_TX_0..6`; the internal mic ADC sits on `LPI_MI2S_TX_3` in this DTS.
  **[H]**
* PCM indices: `MultiMedia1` = `hw:<card>,0` (playback and capture),
  `MultiMedia2` = `hw:<card>,1`. The upstream profiles capture on
  `hw:<card>,1`, so the FE mixer they open is `MultiMedia2 Mixer ...`.

## 6. What this repo ships now (UCM + boot script)

`devices/xiaomi-wayne/pmaports/device-xiaomi-wayne/`:

| File | Installs to | Purpose |
|---|---|---|
| `ucm2/Xiaomi/wayne/wayne.conf` | `/usr/share/alsa/ucm2/Xiaomi/wayne/wayne.conf` | use-case → `HiFi.conf`, boot volume defaults |
| `ucm2/Xiaomi/wayne/HiFi.conf` | `/usr/share/alsa/ucm2/Xiaomi/wayne/HiFi.conf` | `Speaker`, `Earpiece`, `Headphones`, `Mic`, `Headset Mic` devices |
| (generated in `package()`) | `/usr/share/alsa/ucm2/conf.d/sdm660/Xiaomi Mi 6X.conf` | one-line include, the only path alsa-lib probes for this card |
| `wayne-audio-route.sh` | `/usr/libexec/wayne-audio-route.sh` | applies the speaker route and the mic chain at boot, for images that do not run a UCM session |

The mapping file is generated with `printf` in `package()` on purpose: its
name must be exactly `Xiaomi Mi 6X.conf` (space included) and a space in an
abuild `source=` line is not safe to parse.

Every `cset` line in `HiFi.conf` is a verbatim line from a profile that
sdm660-mainline ships for the same codec family (`Xiaomi/jasmine`,
`Xiaomi/clover`, `Xiaomi/lavender`, `Xiaomi/tulip`); the check that enforces
this is in §8. That is the strongest offline evidence available for control
names — wayne's DTS is jasmine's.

`alsa-ucm-conf-qcom-sdm660` (provides `alsa-ucm-conf`) is now a dependency, so
the `ucm2` tree and `alsaucm` exist on the image at all. Without it
`/usr/share/alsa/ucm2` is absent and UCM cannot be used whatever we ship.

## 7. Device state on 2026-12-25 — why the live half is still open

The handset is **not running the mainline image**:

```
NAME="ImmortalWrt"  VERSION="25.12.1"
Linux devhamid 4.19.325-LKGeek-perf-devhamid #1 SMP PREEMPT Tue Dec 22 ...
root=/dev/dm-0 dm="system none ro,0 1 android-verity /dev/mmcblk0p61"
/proc/asound/cards -> --- no soundcards ---   (on that 4.19 kernel, no /usr/share/alsa)
GPT: boot / recovery / cache / system(p61) / vendor(p62) / cust(p63) / userdata(p64)
```

There is no `pmOS_boot`/`pmOS_root` partition on the phone, so the mainline
card cannot be reached without building an image and flashing it — an
owner-gated step, and out of scope for a read-only card. Everything in §1–§6
is therefore offline evidence; §8 is the test that turns it into measured
facts the moment a mainline image is booted.

## 8. Live verification recipe (run when mainline is booted)

Read-only except where marked. Paste as one block.

```sh
# 0. card exists and the machine driver bound
cat /proc/asound/cards                     # expect "0 [X6X]: sdm660 - Xiaomi Mi 6X"
lsmod | grep -E 'snd_soc_sm8250|tas2557|msm8916_wcd'   # all three must be present
dmesg | grep -iE 'asoc|snd-soc|sm8250|tas2557' | tail -30
# if the card is missing but the module is installed:
modprobe snd-soc-sm8250 && dmesg | tail -20

# 1. what the card really exposes (this is what the script/UCM assume)
amixer -c 0 controls | grep -iE 'ADC2 MUX|DEC1 MUX|CIC1 MUX|HPHL|HPHR|EAR_S|RDAC2|PRI_MI2S_RX|LPI_MI2S|Headset Jack|Speaker Playback'
amixer -c 0 cget name='ADC2 MUX'          # ZERO|INP2|INP3
amixer -c 0 cget name='Digital DEC1 MUX'  # ZERO|ADC1|ADC2|ADC3|DMIC1|DMIC2

# 2. UCM (needs alsa-ucm-conf-qcom-sdm660, which this package now pulls in)
alsaucm -c X6X list _verbs               # expect: HiFi
alsaucm -c X6X set _verb HiFi list _devices

# 3. speaker (audible check by the owner)
amixer -c 0 cset name='PRI_MI2S_RX Audio Mixer MultiMedia1' 1
aplay -D hw:0,0 -f S16_LE -r 48000 -c 2 -d 3 /usr/share/sounds/alsa/Front_Center.wav

# 4. earpiece
amixer -c 0 cset name='LPI_MI2S_RX_0 Audio Mixer MultiMedia1' 1
amixer -c 0 cset name='Digital RX1 MIX1 INP1' RX1
amixer -c 0 cset name='RDAC2 MUX' RX1
amixer -c 0 cset name='EAR_S' Switch
aplay -D hw:0,0 -f S16_LE -r 48000 -c 2 -d 3 /usr/share/sounds/alsa/Front_Center.wav
# undo: EAR_S ZERO, RDAC2 MUX RX2, LPI_MI2S_RX_0 ... 0

# 5. headphones: plug the jack, expect a jack event, then the same playback
evtest --grab /dev/input/event*          # one device reports SW_HEADPHONE_INSERT
amixer -c 0 cset name='Digital RX1 MIX1 INP1' RX1
amixer -c 0 cset name='Digital RX2 MIX1 INP1' RX2
amixer -c 0 cset name='HPHL' Switch ; amixer -c 0 cset name='HPHR' Switch

# 6. mic capture (internal), then play it back
amixer -c 0 cset name='MultiMedia1 Mixer LPI_MI2S_TX_3' 1
amixer -c 0 cset name='Digital CIC1 MUX' AMIC
amixer -c 0 cset name='Digital DEC1 MUX' ADC1
arecord -D hw:0,0 -f S16_LE -r 48000 -c 1 -d 5 /tmp/mic.wav
aplay -D hw:0,0 /tmp/mic.wav
# headset mic instead: Digital DEC1 MUX ADC2 + ADC2 MUX INP2 + ADC2 Volume 8

# 7. call audio
#    expected to fail today: no q6voice in the tree -> no voice-call DAI.
#    what to capture if it is attempted: dmesg from q6asm/q6afe while a call
#    is up, plus `alsaucm -c X6X list _devices` (no VoiceCall device exists).
```

Acceptance per row (record in PROGRESS.md, do not infer):

| Row | Passes when |
|---|---|
| card | `/proc/asound/cards` shows `X6X`, `snd_soc_sm8250` in `lsmod` |
| speaker | owner hears the tone, `PRI_MI2S_RX` route set without error |
| earpiece | tone audible **from the earpiece**, not the speaker |
| headphones | insert/remove reported by `evtest`; tone in the jack |
| mic | `arecord` produces a non-silent file (`sox stat` RMS > -60 dB) and playback is intelligible |
| jack | `Headset Jack` control present and switches with the plug |
| call | voice both ways during a real call (blocked: no `q6voice`) |

## 9. Gaps (open)

* **G1 — live verification.** Blocked on device state (§7): the phone runs
  ImmortalWrt 25.12.1 / LKGeek 4.19 and has no mainline partition. Needs a
  mainline image build + flash (owner-gated), then §8.
* **G2 — call audio.** No `q6voice`/CVP driver in the tree, so no voice-call
  DAI, no `VoiceCall` UCM device. The lavender port carries such a patch
  (`devices/xiaomi-lavender/kernel/0012-asoc-qdsp6-add-q6voice-for-sdm660-lavender.patch`);
  wayne has no equivalent. This is a port, not a config toggle.
* **G3 — speaker volume.** `Speaker Playback Volume` (TAS2557) is set to 14 by
  the UCM boot sequence but has never been observed on wayne.
* **G4 — mic source.** The built-in mic is assumed to be AMIC1→ADC1 (jasmine's
  shipped route). If it is silent, the alternate AMIC2→ADC2 (`ADC2 MUX INP2`)
  is one line away; which one is wired is a hardware fact nobody has measured.
* **G5 — jack.** Jack creation and the `Headset Jack` control are derived from
  `qcom_snd_wcd_jack_setup()` + the codec's MBHC; no jack event has ever been
  observed on wayne.
* **G6 — 24-bit / high-rate.** Untested; the DTS links are 48 kHz S16 today.

## 10. Checklist tile 9 (Speaker & Microphone)

Tile 9 asks for: ALSA card, playback + capture devices, UCM, mic non-silent,
human hears a tone, earpiece, headset jack, call routing.

| Item | Status today |
|---|---|
| ALSA card | kernel side complete (`SM8250=m`, DTS links, codecs) — **not observed on 7.2.15** |
| playback device | proven (speaker, 2026-12-20) |
| capture device | present in the card design; **never captured** |
| UCM | was unreachable (wrong path + wrong syntax) → fixed offline, unverified live |
| mic non-silent | open (G4) |
| tone heard | speaker yes; earpiece/headphones no |
| earpiece | route derived (jasmine sequence), unverified |
| headset jack | wired in code, unverified (G5) |
| call routing | **not possible today** (G2) |

Claim level: tile 9 stays **partial**. Speaker playback only.

## 11. 2026-12-26 live audit on `X6X`: capture records silence, one UCM control does not exist

Card `X6X` on 7.2.15-sdm660 #3, ADSP running, read over the cable on
2026-12-26. The repo's current `wayne-audio-route.sh` (mode `all`) applied
6/6 controls with `cset`, 0 failed: `PRI_MI2S_RX Audio Mixer MultiMedia1`,
`Speaker Playback Volume`, `Digital RX1 Digital Volume`,
`MultiMedia1 Mixer LPI_MI2S_TX_3`, `Digital CIC1 MUX = AMIC`,
`Digital DEC1 MUX = ADC1`. **[H]**

* **Capture records, but the data is silence.** `arecord -D hw:0,0 -f S16_LE
  -r 48000 -c 1 -d 2` (96000 frames): peak 6/32768, RMS -89.7 dBFS. `hw:0,1`
  after `MultiMedia2 Mixer LPI_MI2S_TX_3 1`: peak 7, RMS -90.3 dBFS. The
  alternate wiring `Digital DEC1 MUX ADC2` + `ADC2 MUX INP2` + `ADC2 Volume 8`
  on `hw:0,1`: peak 189, RMS -69.4 dBFS. All three are noise, not signal, so
  the ADC path is not carrying audio yet and neither AMIC1/ADC1 nor AMIC2/ADC2
  is confirmed as the wired source - G4 stays open. **[H]**
* **A front-end mixer takes one backend at a time.** Turning on
  `MultiMedia1 Mixer LPI_MI2S_TX_3` switched `PRI_MI2S_RX Audio Mixer
  MultiMedia1` back to off in the same run (read back `off`), so the script's
  default `all` mode leaves the card with a capture route and no playback
  route, and `mode=playback` leaves the speaker route on and playback plays.
  Whichever PCM is opened next needs the matching mode. **[H]**
* **UCM control audit.** Every mixer control `HiFi.conf` sets exists, and every
  enum value it uses is a real item name (`Digital DEC1 MUX` =
  ZERO|ADC1|ADC2|ADC3|DMIC1|DMIC2, `ADC2 MUX` = ZERO|INP2|INP3,
  `Digital CIC1 MUX` = AMIC|DMIC). The one control the profile references that
  the card does not create is `Headset Jack` (`amixer: Cannot find the given
  element`), used as `JackControl` in `Headphones` and `Headset Mic`: the jack
  is never registered on the `LPI_MI2S_RX_0` link. No other UCM control is
  missing, so nothing else in the profile is provably wrong. **[H]**
