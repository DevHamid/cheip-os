# Boot failure: repeating udevd/ueventd `No such file or directory` (offline diagnosis)

Status: analysis only, no source change. Phone unreachable, no build.

## What the log line actually is

The photo line `[ 1.700849] ueventd[185]: ctx=0xfff...` + `No such file or directory`
is eudev's kmod builtin failing to open a kernel module. The exact format is
already in this tree from a working boot of the same kernel:

    research/parity/run1/dmesg.txt:435  udevd[174]: ctx=0xffffb42bdc60 path=/lib/modules/7.2.15-sdm660/kernel/drivers/media/rc/rc-core.ko.zst error=No such file or directory

(15 such lines at 1.18–1.31 s, lines 435–463.) The missing path is always
`/lib/modules/7.2.15-sdm660/kernel/<dir>/<module>.ko.zst`.

## Ranked suspects

1. **Initramfs udev coldplug probing modules that are not copied into the
   initramfs** (high confidence, benign noise).
   - `research/parity/run1/dmesg.txt:435-463` lists rc-core, pinctrl-lpass-lpi,
     snd-soc-core, qcom_pil_info, ath10k_core, rng-core, qcom-vadc-common,
     snd-soc-qcom-sdw, v4l2-mem2mem, v4l2-fwnode, btqca.
   - Cause: the initramfs carries the full `modules.dep`/`modules.alias` index
     but only the modules named in
     `pmaports/device-xiaomi-wayne/modules-initfs` (msm,
     panel-novatek-nt36672a, novatek-nvt-ts, pmi8998_fg, qcom_smbx,
     qcom-spmi-rradc). Every other modalias match resolves in the index to a
     `.ko.zst` that was not copied, so kmod reports ENOENT. The same run then
     restarts udevd after switch_root (line 579) and loads those drivers from
     the rootfs (e.g. ath10k at line 710) normally. This is not the boot stop.

2. **New IPA module from the repaired patch chain** (expected new line, not a
   defect).
   - `kernel/0017-...Add-the-IPA.patch:38` enables `ipa@14780000` with
     `compatible = "qcom,ipa-lite-v2.6"`;
     `kernel/0012-...IPA-2.X-lite-driver.patch:1402,1424` exports
     `MODULE_DEVICE_TABLE(of, ipa_match)`; `kernel/config-additions:107` sets
     `CONFIG_QCOM_IPA2_LITE=m`.
   - Initramfs udev will therefore try
     `/lib/modules/7.2.15-sdm660/kernel/drivers/net/ipa2-lite/ipa2-lite.ko.zst`,
     which is absent from the initramfs for the same reason as (1). It is
     intentionally not in `modules-initfs` (the config note: a built-in IPA
     hangs this SoC's boot; it loads from the rootfs after switch_root).
     Do not add it to `modules-initfs` without live evidence.

3. **Device-package rule/script references — all resolve, no defect.**
   - `80-wayne-iio.rules:11` `RUN+="/usr/libexec/cheip/cheip-iio %k"` ->
     installed `APKBUILD:203-204`.
   - `wayne-audio-route.service:12`/`wayne-audio-route.start:14` ->
     `APKBUILD:149-150`.
   - `wayne-modem-watch.start:6` -> `APKBUILD:170-171`.
   - `waydroid-wayne.start:14` -> `APKBUILD:176-177`.
   - `wayne-wifi-nm.start:6` -> `APKBUILD:188-189`.
   - UCM conf.d -> `APKBUILD:159-165`; board-2.bin -> `APKBUILD:211-212`.
   - Note: `80-wayne-iio.rules` lives on the rootfs, so it cannot produce this
     initramfs message; a missing `cheip-iio` would log a different udev
     `RUN` failure, not `ctx=... path=...`.

4. **What actually stopped the boot (out of scope for ueventd).** The pmOS
   DEBUG SHELL is the initramfs `fail_halt_boot` path added by
   `initramfs/0001-initramfs-bound-blocking-probes.patch` (see
   `notes/2026-12-25-initramfs-bounded-mount.md`). The udevd lines are emitted
   at t~1.2-1.7 s while stage 1 is still up, above the prompt.

## Confirming evidence from the device

In the debug shell:

    journalctl -b | grep -i 'udevd\|ueventd'
    dmesg | grep -i 'udevd\|probe timed out\|fail_halt_boot\|stage1:'

- If every `path=` is `/lib/modules/7.2.15-sdm660/.../*.ko.zst` for a module
  not in `modules-initfs`, suspect (1)/(2) is confirmed and is noise.
- If a path is not under `/lib/modules` (e.g. `/usr/libexec/...` or
  `/lib/firmware/...`), capture it: that would be a different defect.
- If `probe timed out` / `fail_halt_boot` precedes the prompt, the boot stop is
  the stage-1 block probe wedge, not udev.
