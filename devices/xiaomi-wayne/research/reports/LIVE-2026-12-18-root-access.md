# Live test on the phone - 2026-12-18 (root access via NOPASSWD sudo)

Access: `ssh cheip@172.16.42.1` from the PC (key), `sudo -n` as root after
`/etc/sudoers.d/cheip`. Running system: kernel `7.2.15-sdm660 #3-xiaomi-wayne`
(boot-only flash) on the old rootfs (`device-xiaomi-wayne-0.1-r5`,
`linux-xiaomi-wayne-7.2.15-r2`, Nura edge).

## What works (observed)

- **Speaker playback**: `speaker-test -D plughw:0,0` plays after enabling the
  mixer switch `PRI_MI2S_RX Audio Mixer MultiMedia1`; the user confirmed the
  tone was audible. Without the switch the kernel says
  `ASoC: no backend DAIs enabled for MultiMedia1, possibly missing ALSA
  mixer-based routing or UCM profile`.
- **Bluetooth controller**: `hciconfig hci0 up` + `btmgmt power on` ->
  `UP RUNNING`, firmware `qca/crbtfw21.tlv` and `crnv21.bin` downloaded,
  `QCA setup on UART is completed`. BD address stays `02:00:5D:5E:9C:D2`
  (default - this rootfs carries no Mi 6X NVM).
- **Modem**: `mmcli -m 0 --enable` -> `state: registered`,
  `operator: IND TELKOMSEL (51010)`, `access tech: lte`,
  `signal quality: 71%`, `packet service state: attached`,
  IMEI `<redacted-imei>`.
- **Camera/GPU/display**: `/dev/video0-5`, `media0`, `iio:device2-5`,
  `card1` + `renderD128` + `card1-DSI-1`, MDP5 bound.
- TAS2557 speaker amp firmware loaded (`tas2557_uCDSP.bin`, PG2.1).

## What fails (observed)

- **Mobile data connect crashes the modem**:
  `mmcli -m 0 --simple-connect="apn=internet"` -> `Timeout was reached`;
  dmesg: `ipa 147c0000.ipa: received modem crashed event` followed by
  `ipa 147c0000.ipa: transaction timeout (ch3, N TREs)` (repeated);
  ModemManager: `port qrtr0 timed out 10 consecutive times, marking modem as
  invalid`. `rmnet_ipa0` exists but stays `DOWN`. This is exactly the failure
  class kernel patch `0011-ipa-uc-late-load.patch` targets; the running kernel
  predates 0011.
- **Recovery from the crash**: `remoteproc1` state is `crashed` and writing
  `stop` to `/sys/class/remoteproc/remoteproc1/state` **hangs** (the driver
  waits on the dead modem) - do not retry it, reboot the phone instead.
- `sudo reboot` fails with `Call to Reboot failed: The name is not activatable`
  (logind not reachable over this SSH session); use `reboot -f` or
  `systemctl reboot -i` from a local session.
- **GPU firmware missing in this rootfs**: `Direct firmware load for
  qcom/a530_pm4.fw failed with error -2` (the newer image contains it).
- Minor: `regulatory.db` not found (wifi regulatory), `sns.reg-xiaomi,wayne`
  not found (driver says it can be ignored), `[Firmware Bug]: Kernel image
  misaligned at boot`.

## Power

`/sys/power/mem_sleep` = `[s2idle]` only selected (deep available in
`/sys/power/state`: freeze mem disk). Battery 100%, 4382801 uV, Full.
`/sys/fs/pstore` empty.

## Next

After the 0.6.42 flash (kernel with 0011 + zap/BT firmware + UCM pkgrel 8):
retest BT address, GPU firmware, audio via UCM long-name profile, and the
modem data connect.
