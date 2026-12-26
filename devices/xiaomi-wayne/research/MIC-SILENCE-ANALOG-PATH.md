# Why the built-in mic captures silence on wayne

Measured on the phone, kernel `7.2.15-sdm660`, 2026-12-26. **No build, no flash.**
Every fact below is a device observation, not an inference, unless it is marked as a
hypothesis.

The short version: **the capture path is completely healthy and the ADC is genuinely
converting.** What is missing is the microphone's bias current path, and the codec
driver provides that path only through widgets that nothing in the audio graph turns on.

## 1. What was set

```
amixer -c 0 cset "name=MultiMedia2 Mixer LPI_MI2S_TX_3" 1
amixer -c 0 cset "name=Digital CIC1 MUX" AMIC
amixer -c 0 cset "name=Digital DEC1 MUX" ADC1
amixer -c 0 cset "name=ADC1 Volume" 8
arecord -D hw:0,1 -f S16_LE -r 48000 -c 1 -d 3 /tmp/a.wav
```

`hw:0,1` is the `int3-mi2s` capture PCM (`LPI_MI2S_TX_3`), which is the internal mic's
front end.

## 2. The ADC is converting — this is not a stuck-at-zero path

```
n=144000 min=-108 max=84 mean=0.28 distinct=171
top sample values: 2 (6986x), 0 (6937x), 1 (6917x), -1 (6672x), 3 (6558x)
```

171 distinct values with a mean near zero is a real, low-level noise floor. A path that
never ran would be a constant (all zeros) with 1 distinct value. So the front end, the
DSP port, the backend DAI and the DMA all work.

## 3. The DAPM path is fully powered

Read from `/sys/kernel/debug/asoc/Xiaomi Mi 6X/800f000.spmi:pmic@3:audio-codec@f000/dapm/`
while the capture stream was running:

| Widget | State | Register |
|---|---|---|
| `MIC_BIAS1` | **On** | `0xf140` bit 7 |
| `MIC BIAS External1` | **On** | `SND_SOC_NOPM` — writes nothing |
| `MIC BIAS Internal1` | **Off** | `0xf143` bit 7 |
| `ADC1` | On | `0xf160` bit 7 |
| `AMIC1` | On | — |
| `PDM_TX` | On | — |
| `TXD_CLK` | On | `0xf04a` bit 4 |
| `TXA_CLK25` | On | `0xf049` bit 5 |

And the bias *supply* really is switched on by the capture stream:

```
/sys/kernel/debug/regulator/regulator_summary
800f000.spmi:pmic@3:audio-codec@f000-vdd-micbias   0   ->   1     (idle -> capturing)
```

So the bias rail is on, the clocks are on, the ADC is on, and the ADC input is selected.

## 4. Every analog input is silent, and DMIC is dead

| Route | Peak / 32768 |
|---|---|
| AMIC1 → ADC1 (jasmine's shipped route) | 108 |
| AMIC2 → ADC2 `INP2` | 121 |
| AMIC3 → ADC2 `INP3` | 10 |
| `CIC1 MUX`=DMIC, `DEC1 MUX`=DMIC1 | **0** (96000 samples, no noise at all) |
| `CIC1 MUX`=DMIC, `DEC1 MUX`=DMIC2 | **0** |
| `CIC1 MUX`=AMIC, `DEC1 MUX`=DMIC1 | **0** |
| `CIC1 MUX`=AMIC, `DEC1 MUX`=DMIC2 | **0** |

All three analog inputs read the same noise floor — an input that is biased-but-open.
The DMIC routes produce hard zeros, which rules out a digital microphone on this board:
nothing is clocking a DMIC.

DAPM on the alternate routes confirms they were also fully powered, and that the
internal bias resistors stayed off there too:

```
AMIC2 route: MIC_BIAS2 On | MIC BIAS Internal2 Off (0xf143 bit 4) | ADC2_INP2 On | AMIC2 On | ADC2 On
AMIC3 route: MIC_BIAS1 On | MIC BIAS Internal3 Off (0xf143 bit 1) | ADC2_INP3 On | AMIC3 On
```

## 5. It is not a modified driver

The kernel's `sound/soc/codecs/msm8916-wcd-analog.c` is byte-identical to upstream
`torvalds/linux` master in every region that matters (routes, widgets, DAI table,
`micbias1_cap_mode` handling). The capture DAI is correct:

```
static struct snd_soc_dai_driver pm8916_wcd_analog_dai[] = {
    [0] = { .name = "pm8916_wcd_analog_pdm_rx", .id = 0, .playback = ... },
    [1] = { .name = "pm8916_wcd_analog_pdm_tx", .id = 1, .capture  = ... },
```

and the DT pairs it correctly:

```
int3-mi2s-dai-link {
    link-name = "Internal MI2S Capture";
    cpu      { sound-dai = <&q6afedai LPI_MI2S_TX_3>; };
    platform { sound-dai = <&q6routing>; };
    codec    { sound-dai = <&pm660l_codec 1>, <&lpass_codec 1>; };
};
```

So: DAI 1 *is* the capture DAI, the link *is* correct, and the driver *is* upstream.

## 6. The DT facts that matter

wayne includes jasmine's DT and changes only the model, the compatible string, the sound
card name and one Wi-Fi rail. Therefore wayne inherits jasmine's codec block:

```
&pm660l_codec {
    vdd-cdc-io-supply        = <&vreg_s4a_2p04>;
    vdd-cdc-tx-rx-cx-supply  = <&vreg_s4a_2p04>;
    vdd-micbias-supply       = <&vreg_l7b_3p125>;
    qcom,micbias-lvl         = <2600>;
    qcom,micbias1-ext-cap;            <-- external bypass capacitor mode
    status = "okay";
};
```

`qcom,micbias1-ext-cap` is read in probe:

```
if (of_property_read_bool(dev->of_node, "qcom,micbias1-ext-cap"))
        priv->micbias1_cap_mode = MICB_1_EN_EXT_BYP_CAP;   /* bit 6 of 0xf140 = 0 */
else
        priv->micbias1_cap_mode = MICB_1_EN_NO_EXT_BYP_CAP;
```

## 7. Ranked hypotheses

**H1 — the bias current path is never enabled (strongest).** The only bias elements in
this codec that program a register are `MIC BIAS Internal1/2/3` (`0xf143` bits 7/4/1).
No DAPM route connects any `AMIC` input to them, so they are all **Off**. The widgets
that *are* on — `MIC BIAS External1/2` — are `SND_SOC_NOPM` and write nothing. If the
Mi 6X relies on the codec's internal bias resistor (rather than an external resistor
network on the board), the mic is left polarized-but-open, which is exactly the noise
signature measured in §4. Boards that work upstream are the ones with an external bias
resistor, which is why upstream's graph is sufficient for them.

**H2 — the built-in mic is not on the input the DT uses.** All three analog inputs were
driven and all three were silent, which weakens this, but a switchable analog front end
or a GPIO-controlled mic path would not be modelled by this DT at all.

**H3 — the external-cap bias mode is wrong for wayne** (inherited from jasmine). This is
one bit (`0xf140` bit 6) and is cheap to test, but it changes the bypass capacitor mode,
not the bias resistor, so it is unlikely to be sufficient on its own.

**H4 — a board-level supply or switch is missing** from the DT (a mic-enable GPIO, or a
regulator that is off). Not observable from the current state because the analog codec's
regmap is not exposed in debugfs — only `152c0000.audio-codec` (the digital half) appears
under `/sys/kernel/debug/regmap/`.

**Ruled out by measurement:** DSP/ADSP, FE→BE routing, BE DAI pairing, DAI index, ADC
conversion, the `vdd-micbias` supply, clocks, and a DMIC misconfiguration.

## 8. Next steps, in cost order

1. **Decode the vendor DTB from the stock boot image** and read its codec and mic nodes.
   This is authoritative for which input and which bias mode wayne actually uses, and it
   costs nothing but a decompile. Nothing in this repo currently holds that DTB.
2. **Expose the analog codec's registers.** The SPMI regmap has no debugfs node, so
   `0xf143` cannot be read at runtime. A temporary `dev_dbg`/dump in probe, or a small
   debugfs hook, would settle H1 outright by showing whether the internal resistors are
   really off.
3. **Test H3 in the next consolidated build** — `&pm660l_codec { /delete-property/
   qcom,micbias1-ext-cap; };` in wayne's own DT. One line, no risk to playback.
4. **Test H1 with a candidate route patch** connecting `AMIC1` to `MIC BIAS Internal1`
   (and `AMIC2`/`AMIC3` to their internal biases). Needs a build; must be verified with
   the same sample-statistics method used here, not by ear alone.

## 9. State of the phone after this investigation

Playback was re-asserted and verified, so the device is left usable:

```
PRI_MI2S_RX Audio Mixer MultiMedia1 : values=on
speaker-test -D hw:0,0 -t sine -f 440 -p 960 -b 3840 -l 1  -> Time per period = 2.967311
Digital DEC1 MUX : ADC1        (capture left on AMIC1)
MultiMedia2 Mixer LPI_MI2S_TX_3 : values=on
```
