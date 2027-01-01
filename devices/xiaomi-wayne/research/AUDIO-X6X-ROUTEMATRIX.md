# wayne audio route matrix (X6X) — ranked plan

Analysis date: 2026-12-26. Offline source analysis (no device). This is the plan for the live audio
test card `t_408630e8` (audio live: build mainline image, boot wayne, run X6X route matrix).

## Card / streams

X6X card: driver `sdm660` (`sound/soc/qcom/sm8250.c`, compatible `qcom,sdm660-sndcard`);
`MM1=hw:0,0`, `MM2=hw:0,1`.

- Speaker = external TAS2557 on `PRI_MI2S_RX` (`blsp_i2c6@0x4c`).
- Earpiece / headphones / mic = PM660L analog + LPASS digital on `LPI_MI2S_RX_0` / `LPI_MI2S_TX_3`.
- `q6routing` keeps **one backend per front end** (`session->port_id`) — so playback must be on MM1
  and capture on MM2; that is the only way speaker and mic run together.

### Playback
- **Speaker**: `PRI_MI2S_RX Audio Mixer MultiMedia1`=1; `Speaker Playback Volume`=9 (−10 dB ceiling,
  #78). Audible 2026-12-20.
- **Earpiece**: `LPI_MI2S_RX_0 Audio Mixer MultiMedia1`=1; `Digital RX1 MIX1 INP1`=RX1;
  `RDAC2 MUX`=RX1; `EAR_S`=Switch.
- **Headphones**: `LPI_MI2S_RX_0 Audio Mixer MultiMedia1`=1; `Digital RX1 MIX1 INP1`=RX1;
  `Digital RX2 MIX1 INP1`=RX2; `HPHL`=Switch; `HPHR`=Switch.
- Output stage defaults: `Digital RX1 Digital Volume`=84, `Digital RX2 Digital Volume`=84.

### Capture (both on MM2 / hw:0,1)
- **Mic**: `MultiMedia2 Mixer LPI_MI2S_TX_3`=1; `Digital CIC1 MUX`=AMIC; `Digital DEC1 MUX`=ADC1;
  `ADC1 Volume`=8 (routing proven, audio still silent — bias is the blocker).
- **Headset Mic**: `MultiMedia2 Mixer LPI_MI2S_TX_3`=1; `Digital CIC1 MUX`=AMIC; `Digital DEC1 MUX`=ADC2;
  `ADC2 MUX`=INP2; `ADC2 Volume`=8.

### Enums (driver-declared)
`Digital DEC1 MUX`=ZERO|ADC1|ADC2|ADC3|DMIC1|DMIC2; `ADC2 MUX`=ZERO|INP2|INP3;
`Digital CIC1 MUX`=AMIC|DMIC; `RDAC2 MUX`=RX1|RX2; `HPHL`/`HPHR`/`EAR_S`=ZERO|Switch.

### Jack
Mixer controls are `Headphone Jack` and `Mic Jack` (`qcom_headset_jack_pins` ->
`snd_jack_add_new_kctl`). `snd_soc_card_jack_new_pins` passes `initial_kctl=false`, so **no `Headset
Jack` mixer control is ever created** — `Headset Jack` is only the input-device name. MBHC IRQs
(`mbhc_switch_int`, `mbhc_but_press_det`, `mbhc_but_rel_det`) are wired in pm660l.dtsi.

### Call
No `q6voice`/CVP DAI in `sound/soc/qcom/qdsp6` — no VoiceCall route exists.

## Gaps (ranked by what unblocks the most)

1. **Mic bias current path** — the blocker for real mic audio. DAPM shows `MIC_BIAS1` On but
   `MIC BIAS Internal1/2/3` (0xf143 bits 7/4/1) Off; the only bias widgets On are
   `MIC BIAS External1/2`, which are `SND_SOC_NOPM` and write nothing. All analog inputs are
   biased-but-open. `SND_SOC_DAPM_SUPPLY` widgets carry `num_kcontrols=0`, so no mixer control exists
   for the internal bias — UCM/amixer **cannot** fix this; it needs a DTS/codec route and a build.
2. **UCM JackControl names**: `HiFi.conf` uses `Headset Jack`, but the card's mixer controls are the
   pin kcontrols `Headphone Jack` / `Mic Jack` — alsaucm/amixer cannot bind the jack.
3. **UCM Verb EnableSequence**: sets `LPI_MI2S_RX_0 Audio Mixer MultiMedia1`=1 on the same MM1 the
   Speaker uses for `PRI_MI2S_RX`; `q6routing` keeps one port_id per FE, so a verb re-enable silently
   drops the speaker. The playback BE must move out of the Verb into each device.
4. **Speaker volume**: UCM default is still 14 (0 dB) in wayne.conf BootSequence; #78 capped only
   `wayne-audio-route.sh` at 9. With UCM/PipeWire the speaker runs at 0 dB.
5. **MM1/MM2**: `wayne-audio-route.sh` before #79 wrote capture on MultiMedia1 (switched the speaker
   off); #79/#82 moved capture to MultiMedia2. The shared checkout still shows the old MM1 line, so
   the shipped image must carry pkgrel>=18.
6. **Mic input identity**: unproven — AMIC1/ADC1 and AMIC2/INP2 both read the same noise floor; which
   input is wired is a hardware fact. Decode the stock wayne DTB to settle it.
7. **Jack insert/remove** — never observed on wayne. If `Headphone Jack`/`Mic Jack` do not flip on a
   plug, capture dmesg for `mbhc switch irq` / `Failed to set jack`.
8. **Call audio**: no `q6voice`/CVP driver in the tree — a port (lavender
   0012-asoc-qdsp6-add-q6voice), not a config toggle.
9. **Earpiece/headphones routes** derived from jasmine/clover — never observed on wayne.

## Plan (run in order on t_408630e8)

**RANK 0 (precondition)** — make the card appear without manual insmod. Live probes found
`modprobe snd-soc-sm8250` fails because a stale mc.ko in `/lib/modules` has symbols built into the
kernel; the chain had to be insmod'd by hand. Rebuild the module tree against the exact kernel, or
keep the insmod chain in the boot hook. Verify: `cat /proc/asound/cards` -> `0 [X6X]: sdm660`;
`lsmod | grep -E 'snd_soc_sm8250|tas2557|msm8916_wcd'`.

**RANK 1 — exact UCM changes, no rebuild** (highest value per minute):
1a. `/usr/share/alsa/ucm2/Xiaomi/wayne/HiFi.conf`: `Headset Jack` -> `Headphone Jack` (playback),
    `Headset Jack` -> `Mic Jack` (capture). Verify: `amixer -c 0 controls | grep -iE 'Headphone
    Jack|Mic Jack'`.
1b. `SectionVerb`: delete the `LPI_MI2S_RX_0 Audio Mixer MultiMedia1` cset (keep `MultiMedia2 Mixer
    LPI_MI2S_TX_3`). Each playback device already sets its own BE.
1c. `Mic`: add `ADC1 Volume 8`; `Headset Mic`: add `ADC2 Volume 8`.
1d. `wayne.conf BootSequence`: `Speaker Playback Volume` 14 -> 9 (match the #78 −10 dB cap).

**RANK 2 — prove the matrix live (mixer only, no rebuild)**: run the amixer cset sequence for
speaker (MM1) + capture (MM2), then `aplay -D hw:0,0 /tmp/tone.wav & arecord -D hw:0,1 ...`.
Then the acoustic loopback + Goertzel at 1 kHz — expect the noise floor (peak ~100-200/32768) which
proves routing, not the mic. Repeat Earpiece + Headphones.

**RANK 3 — mic bias (needs a build)**: try H3 first (1 line: `/delete-property/ qcom,micbias1-ext-cap`
in pm660l_codec), then H1 (main fix): `audio-routing = "AMIC1","MIC BIAS Internal1", ...` in the wayne
DTS, or H1b (codec patch, board-agnostic): add the `MIC BIAS External1/2 -> Internal1/2` routes to
`pm8916_wcd_analog_audio_map`. Accept when DAPM shows `MIC BIAS Internal1 On` (0xf143 bit 7) and
arecord gives RMS > −60 dBFS with a real tone. Cross-check the input with the stock DTB decompile.

**RANK 4 — jack events (verify, maybe rebuild)**: plug/unplug with evtest on the `Headset Jack`
input device; `Headphone Jack`/`Mic Jack` must flip. If silent, `dmesg | grep -i mbhc`.

**RANK 5 — call audio (port, out of scope)**: no q6voice/CVP; port the lavender
0012-asoc-qdsp6-add-q6voice patch.

**ACCEPTANCE** (record in PROGRESS.md, do not infer): card X6X; speaker audible; earpiece audible
from the earpiece; headphones tone + evtest insert/remove; mic non-silent (RMS > −60 dBFS, currently
blocked by Rank 3); jack control flips; call both ways (blocked).
