# Live subsystem status, 2026-12-26 (kernel 7.2.15-sdm660, "Nura edge")

Snapshot taken over SSH on the phone after the boot-image UUID repair, so this is a
real userspace boot, not a debug shell. Every line below is a command output, not an
inference. Subsystems the phone cannot exercise without the owner present (sound
actually audible, a call being placed) are marked as such.

```
Linux 7.2.15-sdm660 aarch64          PRETTY_NAME="Nura edge"
/          /dev/loop0p2 ext4        /boot  /dev/loop0p1
/home      cheip dev (intact)       load average 0.00
rc-service cheip-shell -> started   card1-DSI-1 status connected
```

## Working

| Subsystem | Evidence |
|---|---|
| Boot / rootfs | `/` on `/dev/loop0p2` ext4, `/boot` on `/dev/loop0p1`, 14 min uptime, load 0.00 |
| Display panel | `card1-DSI-1 status connected`, shell unblanked fb (log: `fb blank was 4, unblanking`) |
| UI shell | `supervise-daemon cheip-shell` running `/usr/bin/cheip-shell`, "169 MB of LLVM unlocked" |
| GPU nodes | `/dev/dri/card1`, `/dev/dri/renderD128` (mainline msm DRM; no `/sys/class/kgsl`) |
| Camera nodes | `/dev/media0` + `/dev/video0`..`/dev/video7` - camss bound and enumerating |
| Sensors (IIO) | `pm660-rradc`, `800f000.spmi:pmic@0:adc@3100`, `qcom-smgr-mag`, `qcom-smgr-prox`, `qcom-smgr-gyro`, `qcom-smgr-accel` |
| Bluetooth (transport) | `hci0 Type: Primary Bus: UART`, `UP RUNNING`, `errors:0`, 1658 commands sent |
| RTC | `rtc-pm8xxx 800f000.spmi:pmic@0:rtc@6000` present |
| Thermal | zone0 44 C at idle |
| ADSP / audio DSP | `remoteproc0 (4080000) running`, `remoteproc1 adsp running`, `remoteproc2 cdsp running`; `q6asm_dai`, `q6routing`, `q6adm`, `q6afe_dai`, `q6afe_clocks`, `q6asm` loaded |

## Broken or incomplete

| Subsystem | Measured failure | Note |
|---|---|---|
| **Audio playback** | **works once the route is applied** - see below; the failure is the installed route script, not the driver | `speaker-test -D hw:0,0` -> `Time per period = 5.226846`, tone audible to the owner |
| Audio routing config | `/usr/share/alsa/ucm2/Xiaomi/wayne/` **does not exist** | the UCM2 files are in the repo; the installed rootfs predates their packaging fix, so `alsaucm` has nothing to load. The `/etc/local.d/wayne-audio-route.start` route script is what covers this gap |
| Audio capture | not yet tested | playback path proven; capture controls (`MultiMedia1 Mixer LPI_MI2S_TX_3`, `Digital CIC1 MUX`, `Digital DEC1 MUX`) still to be confirmed on the live card |
| UCM route names | `HiFi.conf` routes `Speaker` through `PRI_MI2S_RX Audio Mixer MultiMedia1`, and 16 `PRI_MI2S` controls do exist, but the amp path is on SLIMBUS (`MultiMedia1 Mixer SLIMBUS_0_TX`..`_6_TX` present) | the UCM's device routes need auditing against the controls the kernel actually registers |
| Haptics / vibration | `/sys/class/leds/` contains only `mmc1::` - no vibrator device | haptics not wired up yet |
| Bluetooth address | `BD Address: 02:00:5D:5E:9C:D2` - first octet `0x02` is a locally-administered placeholder, not a Xiaomi OUI | controller works, identity is fake; factory address lives in `persist` |
| CPU frequency control | `policy0 scaling_cur_freq = 1324800`, `policy1 = 1344000` at idle | the known cluster-ignores-request problem; the OPP-speed-bin kernel patch is not in this boot image |
| RTC wakealarm | `cat /sys/class/rtc/rtc0/wakealarm` empty | no alarm armed; suspend/resume test not yet run |
| Modem / mobile data / calls | `qmicli --dms-get-operating-mode -> 'shutting-down'`, `mmcli -L -> No modems were found` | unchanged; gated on IPA, needs the newer kernel |

## Audio: the driver is fine, the installed route script is not

First measurement said "every PCM open fails EINVAL". That was the symptom. The cause is
one API mistake in the route script that ships in this rootfs (dated Dec 22):

```
/usr/libexec/wayne-audio-route.sh          # installed, Dec 22
  if amixer -c 0 sget "PRI_MI2S_RX Audio Mixer MultiMedia1" >/dev/null 2>&1; then
      amixer -c 0 sset "PRI_MI2S_RX Audio Mixer MultiMedia1" 1 >/dev/null 2>&1 || true
      echo "enabled: ..."                  # printed regardless
```

`amixer sset` addresses ALSA *simple* controls. The FE->BE routing switches on this card
are plain mixer controls, so the command returns **`amixer: Invalid command!`** - and the
`>/dev/null 2>&1 || true` throws that away, so the script reports success while the route
stays off. With no backend DAI enabled, opening MultiMedia1 fails with EINVAL, and because
the failure happens at open, even `--dump-hw-params` could not list constraints.

The current repo version of the same file already uses `amixer cset "name=..."`. Run on the
phone:

```
wayne-audio-route: PRI_MI2S_RX Audio Mixer MultiMedia1 = 1
wayne-audio-route: Speaker Playback Volume = 14
wayne-audio-route: Digital RX1 Digital Volume = 84
wayne-audio-route: card 0, mode playback, 3 applied, 0 failed
speaker-test -D hw:0,0 -t sine -f 660 ...  ->  Time per period = 5.226846
```

The tone was audible. The card's own constraints are healthy: `FORMAT S16_LE S24_LE`,
`CHANNELS [1 8]`, `RATE [8000 192000]`, `PERIOD_SIZE [480 32640]`.

So: **no kernel or driver change is needed for playback**, and the fix is already in the
repo - it simply is not on the phone yet, because the installed rootfs is older than it.
The remaining audio work is capture (untested) and the UCM route audit.

## What this boot is, and what it is not

This is the **Dec 22 kernel** with the **Dec 24 rootfs**, made consistent by patching the
boot image's cmdline UUIDs (see `BOOT-ROOT-UUID-MISMATCH.md`). Everything merged after
Dec 22 - the IPA DT node, the bounded flip wait, the initramfs fixes, the ucm2 packaging -
is therefore **not** on this phone. Conclusions above are valid for this kernel only.

Next measurement to run once a build from current `main` is installed: confirm the route
script applies at boot by itself (no hand-run needed), test capture, then
`qmicli --dms-get-operating-mode` after IPA loads, and the cpufreq clusters under load.
