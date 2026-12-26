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
| **Audio playback/capture** | **every** PCM open fails `EINVAL`: `speaker-test -D hw:0,0 ... -> Playback open error: -22`; `arecord -D hw:0,1 ... -> audio open error: Invalid argument`; `aplay --dump-hw-params` also fails, so constraints cannot even be listed | card 0 `[X6X] sdm660` registers, 1209 mixer controls, `Speaker` control present, ADSP up - so this is a card/DAI-link level bug, not a missing driver. Under investigation. |
| Audio routing config | `/usr/share/alsa/ucm2/Xiaomi/wayne/` **does not exist** | the UCM2 files are in the repo; the installed rootfs predates their packaging fix, so `alsaucm` has nothing to load |
| UCM route names | `HiFi.conf` routes `Speaker` through `PRI_MI2S_RX Audio Mixer MultiMedia1`, and 16 `PRI_MI2S` controls do exist, but the amp path is on SLIMBUS (`MultiMedia1 Mixer SLIMBUS_0_TX`..`_6_TX` present) | the UCM's device routes need auditing against the controls the kernel actually registers |
| Haptics / vibration | `/sys/class/leds/` contains only `mmc1::` - no vibrator device | haptics not wired up yet |
| Bluetooth address | `BD Address: 02:00:5D:5E:9C:D2` - first octet `0x02` is a locally-administered placeholder, not a Xiaomi OUI | controller works, identity is fake; factory address lives in `persist` |
| CPU frequency control | `policy0 scaling_cur_freq = 1324800`, `policy1 = 1344000` at idle | the known cluster-ignores-request problem; the OPP-speed-bin kernel patch is not in this boot image |
| RTC wakealarm | `cat /sys/class/rtc/rtc0/wakealarm` empty | no alarm armed; suspend/resume test not yet run |
| Modem / mobile data / calls | `qmicli --dms-get-operating-mode -> 'shutting-down'`, `mmcli -L -> No modems were found` | unchanged; gated on IPA, needs the newer kernel |

## What this boot is, and what it is not

This is the **Dec 22 kernel** with the **Dec 24 rootfs**, made consistent by patching the
boot image's cmdline UUIDs (see `BOOT-ROOT-UUID-MISMATCH.md`). Everything merged after
Dec 22 - the IPA DT node, the bounded flip wait, the initramfs fixes, the ucm2 packaging -
is therefore **not** on this phone. Conclusions above are valid for this kernel only.

Next measurement to run once a build from current `main` is installed: re-check the audio
PCM open (the UCM2 files will be present), `qmicli --dms-get-operating-mode` after IPA
loads, and the cpufreq clusters under load.
