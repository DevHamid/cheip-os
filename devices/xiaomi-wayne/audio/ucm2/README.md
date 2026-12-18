# UCM2 profile for the Xiaomi Mi 6X (wayne, SDM660)

ALSA Use Case Manager profile for the Mi 6X sound card. Without it the card
registers and exposes 1209 mixer controls, but nothing in userspace knows
which ones to set, so `aplay` and `arecord` open a PCM that is routed nowhere.

Card identity as reported by `/proc/asound/cards`:

```
Card 0 [X6X]: sdm660 - Xiaomi Mi 6X
```

- short name (`CardName`): `X6X`
- driver (`CardDriver`): `sdm660`
- long name (`CardLongName`): `Xiaomi Mi 6X` (from `&sound { model = ... }` in the wayne DTS)

## Install map

The files are shipped by `pmaports/device-xiaomi-wayne` (pkgrel 9). abuild splits
`source=` on whitespace, so the copies in the package directory carry safe
names and are renamed at install time:

| source in the package | path in the image | mode |
|---|---|---|
| `ucm-X6X-longname.conf` | `/usr/share/alsa/ucm2/conf.d/sdm660/Xiaomi Mi 6X.conf` | 0644 |
| `ucm-X6X-HiFi.conf` | `/usr/share/alsa/ucm2/X6X/HiFi.conf` | 0644 |

The `package()` lines are in `pmaports/device-xiaomi-wayne/APKBUILD`.

### Why the entry is not called `X6X.conf`

alsa-lib looks up a hardware card as
`ucm2/conf.d/${CardDriver}/${CardLongName}.conf`, with
`ucm2/conf.d/${CardDriver}/${CardDriver}.conf` as the only fallback
(`ucm2/ucm.conf`). The short name `X6X` is not part of the lookup, so
`conf.d/sdm660/X6X.conf` would never be read. The correct name is
`Xiaomi Mi 6X.conf`. A `sdm660.conf` fallback is deliberately not shipped:
it would also apply to every other SDM660 board.

## Requirements

- `alsa-ucm-conf` (or any package providing `/usr/share/alsa/ucm2/ucm.conf`).
- No dependency on `alsa-ucm-conf-qcom-sdm660`: this profile is standalone and
  does not include the Mi A2 files, so it keeps working if that package is
  absent or changes. It is derived from `/Xiaomi/jasmine/HiFi.conf` at commit
  `99f1f6af11642c3305a4c2de7a21d9d0ae7b9197` of
  `sdm660-mainline/alsa-ucm-conf`.

## Routes enabled

All PCMs are front-end PCMs of the DPCM card; each device connects a backend
through `q6routing` mixer controls.

| UCM device | route |
|---|---|
| `Speaker` | `MultiMedia1` -> `PRI_MI2S_RX` -> TAS2557 smart amp -> speaker. Enabled with `PRI_MI2S_RX Audio Mixer MultiMedia1`. Boot default `Speaker Playback Volume` 8 (-12 dB, up to 14 = 0 dB). |
| `Earpiece` | `MultiMedia1` -> `LPI_MI2S_RX_0` -> `Digital RX1` -> `RDAC2` -> `EAR_S`. |
| `Headphones` | `MultiMedia1` -> `LPI_MI2S_RX_0` -> `Digital RX1/RX2` -> `HPHL`/`HPHR`, `RDAC2 MUX` RX2. |
| `Mic` | `MultiMedia2` <- `LPI_MI2S_TX_3` <- `Digital CIC1` AMIC <- `ADC1` (built-in mic). |
| `Headset Mic` | same capture backend, `ADC2 MUX` INP2 (3.5 mm headset mic). |

`JackControl "Headset Jack"` is only used if the control exists
(`ControlExists` guard), so a card without MBHC jack still loads.

## Verified offline

Run from a checkout of this repository, against a staged copy of the ucm2 tree:

- Every file loads with alsa-lib's configuration parser and passes the ALSA
  project's own UCM validator (`alsa-tests/python/ucm-validator2`), the tool
  used by upstream CI:
  `python3 ucm.py configs --ucmdir=<staged ucm2 tree>` -> no errors.
- Every mixer control name used here also appears in the pinned sdm660 UCM
  tree (cross-checked mechanically, no typos).
- Every `File "/..."` reference resolves (`/X6X/HiFi.conf` exists once staged).
- Every `ConflictingDevices` entry names a device defined in the verb, and
  every device has a `PlaybackPCM` or `CapturePCM`.

`alsaucm -c X6X ...` cannot run offline: it needs the real card in `/dev/snd`.

## Only verifiable on the phone

- The real mixer control names: `amixer -c0 contents > mixers.txt` and compare
  with every `cset` name here. This is the first thing to capture.
- Whether `Headset Jack` exists and what it is called, and whether plugging a
  headset actually reports it.
- Speaker playback: a low-volume tone must be heard, and the TAS2557 needs its
  DSP firmware (`tas2557_uCDSP.bin` or `tas2557_pg1p0_uCDSP.bin` from the
  vendor partition). Without it the amp is silent.
- Headphone output and headset-mic capture (the `RDAC2 MUX`/`ADC2 MUX` values
  are taken from sibling SDM660 boards, not measured on the Mi 6X).
- Microphone level (the profile sets no ADC gain).
- Click/pop behaviour when switching between devices.

Suggested test sequence (low volume first):

```sh
alsaucm -c X6X list _verbs
alsaucm -c X6X list _devices
amixer -c0 cset name='Speaker Playback Volume' 4
alsaucm -c X6X set _verb HiFi set _enadev Speaker
speaker-test -D hw:0,0 -t sine -f 440 -c 2 -l 1
alsaucm -c X6X set _verb HiFi set _enadev Mic
arecord -D hw:0,1 -d 3 -f S16_LE -r 48000 -c 1 /tmp/mic.wav
```

## Rollback

Delete the two installed files and reboot. A reboot also resets the mixer
state; do not run `alsactl store` while experimenting.
