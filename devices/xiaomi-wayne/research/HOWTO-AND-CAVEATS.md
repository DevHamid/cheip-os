# How-To and Caveats (Wayne / SDM660)

All commands assume a Linux host with `pmbootstrap`, `fastboot`, `adb`. Adjust names to your tree.
Never flash an image you have not first booted with `fastboot boot`.

## 1. Baseline and backup (do first, once)

```bash
# On a working Android/recovery session, back up the irreplaceable partitions
adb shell su -c 'ls /dev/block/bootdevice/by-name | grep -E "modemst|fsg|persist|efs"'
adb shell su -c 'dd if=/dev/block/bootdevice/by-name/modemst1 of=/sdcard/modemst1.img'
adb shell su -c 'dd if=/dev/block/bootdevice/by-name/modemst2 of=/sdcard/modemst2.img'
adb shell su -c 'dd if=/dev/block/bootdevice/by-name/fsg of=/sdcard/fsg.img'
adb shell su -c 'dd if=/dev/block/bootdevice/by-name/persist of=/sdcard/persist.img'
adb pull /sdcard/modemst1.img /sdcard/modemst2.img /sdcard/fsg.img /sdcard/persist.img .
```

Partition names vary; run the `ls` first. Store copies on two disks.

## 2. Safety rules (read before touching DT)

1. **Use `fastboot boot`, not `fastboot flash boot`.** A bad kernel then costs one reboot.
2. **Charger and fuel-gauge DT changes are the dangerous ones.** Wrong current/voltage
   limits can overcharge a Li-Po. Copy limits from the downstream DTS, never guess,
   and test on a bench supply or with the battery monitored, not while unattended.
3. **Regulator min/max voltages** must come from downstream; too high can damage the SoC or panel.
4. **No cpufreq means fixed clocks.** Avoid sustained heavy load without temperature monitoring.
5. **Do not write to modem partitions** from Linux experiments.
6. Keep a known-good boot image and a working recovery (TWRP) available.

## 3. Quick triage on the phone

```bash
adb push scripts/triage-dmesg.sh /tmp/
adb shell sh /tmp/triage-dmesg.sh > triage.txt   # or run over SSH
```

Review `triage.txt` for each feature section. Attach it to any upstream report.

## 4. Bring-up order and what to look for

### GPU (Adreno 512)
- Look for `msm_dpu`/`adreno` probe lines and `a5xx`; firmware load errors name the missing file.
- Typical fix: firmware files (`a530_pm4.fw`, `a530_pfp.fw`, zap shader) present in `/lib/firmware`.
- Test: `ls /dev/dri`, then `kmscube` or a Wayland compositor with GLES.

### Wi-Fi (WCN3990 / ath10k SNOC)
- Errors like `failed to fetch board data` mean wrong or missing `board-2.bin` for this device.
- Do not reuse jasmine's BDF blindly: calibration is per device family and regulatory data matters.
  Extract the BDF from the stock vendor image of your own phone (`/vendor/firmware/wlan/...`)
  and convert with the ath10k `ath10k-bdencoder` tool.
- Verify `iw reg get` after loading.

### Modem control plane
- Needs `rmtfs`, `tqftpserv`, `qrtr-ns`, and `ModemManager`.
- Check: `ls /sys/class/remoteproc/*/state` (modem should be `running`), `mmcli -L`.
- Mobile data is a separate problem (IPA). See E1; expect no packets until IPA TX is solved.

### Idle / suspend (replacing `cpuidle.off=1`)
1. Read `/sys/devices/system/cpu/cpu0/cpuidle/state*/usage` and `/time` with idle enabled.
2. Try the interim fix: remove cluster idle states from the CPU idle list (E7), keep CPU retention
   with the corrected parameter.
3. Measure: screen off, charger input suspended, read `current_now`
   under `/sys/class/power_supply/*/` before and after.
4. Proper fix (future): PSCI power domains with cluster and system states.
   Follow the linked series from Konrad Dybcio in E7.
5. Caveat: if the board hangs in deep idle, restore `cpuidle.off=1` and record the exact state index.

### CPU frequency (OSM)
- Build with PR #239 applied; read `dmesg | grep -i -E "osm|clk|cpufreq"`.
- Pass/fail test: set `scaling_max_freq` low and high and compare benchmark clocks
  (`7zz b` or similar). If frequencies do not change, the driver is not in control (E4).
- Report: SoC variant, board, kernel version, full dmesg.

### Audio
- Identify the codec path in downstream DTS (internal PM660L analog codec versus external WCD9335/WSA881x).
- Apply the sdm660 sound card series (E8) only if the board uses the internal codec.
- Test with `aplay -l` and `alsaucm`/`pipewire`.

### Camera
- Start with DT: CAMSS node, CCI, sensor regulators, clocks, GPIOs (reset/power).
- Per-sensor drivers may be needed; check mainline for the sensor (e.g. imx, ov, s5k) before writing.
- Test with `media-ctl -p` and `libcamera`'s `cam -l`.

### Battery / charger (last)
- Confirm fuel-gauge and charger hardware from downstream DTS compatibles before choosing mainline drivers.
- Start read-only: expose the gauge before enabling charging control.

## 5. Caveats

- **Mixed trees:** features may exist in `sdm660-mainline/linux` branches but not in the postmarketOS package. Always record which tree and commit you are on.
- **Board vs SoC:** a bug on jasmine/wayne may be absent on lavender and vice versa (different PMIC wiring, panel, codec).
- **Signed firmware:** you can reuse vendor firmware blobs for personal use; check redistribution terms before sharing images.
- **Do not claim success from a probe message.** "Driver bound" is not "works". Always test function (packets, sound, frames, frequency change).
- **LLM-decoded values:** verify against hardware behaviour before upstreaming (E7 shows this being done).

## 6. Reporting upstream

1. Reproduce on the latest tree.
2. Minimal dmesg and `/proc/cmdline`.
3. One problem per thread; link prior threads from EVIDENCE.md.
4. Small patches, `git format-patch`, `scripts/checkpatch.pl`, `scripts/get_maintainer.pl`.
