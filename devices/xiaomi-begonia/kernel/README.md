# Kernel for Xiaomi Redmi Note 8 Pro (xiaomi-begonia)

The kernel is mainline Linux 6.16.4 from the postmarketOS mt6785-mainline tree,
plus the numbered patches in this folder and the out-of-tree modules built by
`../pmaports/linux-postmarketos-mediatek-mt6785/APKBUILD`.

## Pinned source

- Repository: https://gitlab.postmarketos.org/mt6785-mainline/linux
- Tag: `6.16.4-r0`
- Tarball: `https://gitlab.postmarketos.org/mt6785-mainline/linux/-/archive/6.16.4-r0/linux-6.16.4-r0.tar.gz`
  (kept in the pmbootstrap distfiles cache as `linux-6.16.4-r0.tar.gz`, top
  directory `linux-6.16.4-r0`)
- sha512 of that tarball:
  `d65e1b9fb3950b6535bbe8b901809f2ff790f52adadb3f0a6e1bb48c0b39949ef49e08bd9e5ba9f5f632a0ad1cd18abba5d8316d33ad1ebc887fce59a0a94489`

This is the same tarball Artur's `v0.126.145` builds. The same tag and sha512
are in `../pmaports/linux-postmarketos-mediatek-mt6785/APKBUILD`. `../build.sh`
checks the tarball sha512 before `pmbootstrap checksum` and stops if it does
not match. Earlier builds pinned the commit archive
`linux-203a993f86cdd71d2936ee0f301f733f5a15afcd.tar.gz` (sha512 `c54b865b...`);
the `v0.126.145` base goes back to the tag archive.

## Out-of-tree modules

The kernel package also builds Artur's `begonia-extmod-20261229` (replaces
`20261228`). It is not stored in this folder: the APKBUILD downloads it from
Artur's repo at tag `v0.126.145` (commit
`fd0c19caad0591fd4d8d2be1d78dfb3d99cac0c1`):

- URL: `https://raw.githubusercontent.com/darkonline/nura-xiaomi-begonia/fd0c19caad0591fd4d8d2be1d78dfb3d99cac0c1/sources/extmod/begonia-extmod-20261229.tar.xz`
- sha512: `aad090f012ec0c411b38cc204be58e2b97d111fffd82a1cb3233610db9e857cc587f2ab8cc897ce6b2360a8258a1e77d3aab49b2c03c15c3f0a70522e452892b`

I downloaded that URL on 2026-12-30 and its sha512 matches the APKBUILD.

## Patches

There are 150 consecutive numbered patches (`0001-` to `0150-`).

- `0001`-`0128` are the base port.
- `0129`-`0136` come verbatim from Artur's `darkonline/nura-xiaomi-begonia`
  tag `v0.120.136` (merged 2026-12-28): DTS BT SCO throttle, BTCVSD front end
  (`CONFIG_SND_SOC_MTK_BTCVSD=m`), real SOC again after charging, low battery
  voltage throttle (`CONFIG_MT6359_LBAT_THROTTLE=y`), SPM suspend watchdog
  log, OV8856 3264x2448 at 24 MHz XVCLK and active Bayer order, LVTS
  re-initialisation on resume.
- `0137`-`0145` come verbatim from his tag `v0.126.145` (merged 2026-12-29,
  HEAD `fd0c19ca`): touch firmware chosen by the panel the bootloader reports
  (`firmware-name` list + `mediatek,lcm-names`, reads `atag,videolfb` from
  `/chosen`), DTS with both firmwares, Tianma panel init, UI SOC at the rate
  of the charge, S5KGW1 9280x6944 mode, CAMSV pixels per clock, CAMSV link to
  the second node, AK09918 without fuse ROM, USB PD source caps after the
  negotiation.
- `0146`-`0150` are mine, renumbered so every patch stays consecutive.

The extmod tarball is Artur's `begonia-extmod-20261229` (replaces
`20261228`), fetched by abuild from the pinned URL above. The config is still mine (performance: no debug info, no ftrace,
HZ=1000, THP madvise, multi-gen LRU, builtin zram); Artur's config differs
from ours only in those performance options, so no option had to be added for
`v0.126.145`.

Notes on my five patches (numbers in the online history: image `r122` had
them as `0137`-`0141`, image `r120` as `0129`, `0131`, `0133` and
`0134`, image `r121` as `0137`-`0140`):

- `0146-input-touchscreen-novatek-nvt-ts-offset0-range-retry.patch` (was
  `0137`) adds a retry of the SPI read and drops out-of-range points. It
  parses the frame from offset 0: the SPI helper reads the status byte in
  its own transfer, so `buf[0]` is the first point byte. An offset-1 variant
  (read `max_touches*6+1` bytes, parse from `buf[1]`, `buf` enlarged by 1 in
  the header) was accidentally in the tree for `r115`-`r117`: on the phone
  the parser only produced `slot N out of range` / `unknown state` messages
  and touch was dead. Disassembling the modules showed that `nvt_ts_irq` in
  `r111` (touch worked) read `max_touches*6` bytes from `buf[0]` and that
  the offset was the only difference. `r118` restores offset 0 and leaves
  `novatek-nvt-ts.h` untouched. It applies cleanly on top of Artur's `0137`.
- `0147-input-touchscreen-novatek-nvt-ts-clamp-coords.patch` (was `0138`)
  clamps the right and bottom edge coordinates to `max - 1` so the
  compositor keeps them inside the window. It sits after the out-of-range
  check of `0146`.
- The old patch that made the DTS ask for `novatek/nt36672a_begonia_tianma.bin`
  (`0132` then) is no longer in the set: flashed images with it left the
  touch dead on the Tianma unit. With the `v0.126.145` base Artur's
  `0137`-`0139` and his `firmware-xiaomi-begonia` (installs both blobs,
  `pkgrel 2` here) replace the old overlay: the DTS lists both firmwares with
  `mediatek,lcm-names`, the package installs both blobs and the driver picks
  the one of the panel the bootloader reports.
- `0148-rtc-mt6397-stop-sys-off-chain-after-PWRHOLD.patch` (was `0148`)
  makes the mt6397 power-off handler return NOTIFY_STOP after clearing
  PWRHOLD, so the non-working PSCI SYSTEM_OFF is not called. It stayed under
  `0149` and `0150`.
- `0149-rtc-mt6397-TMA-unlock-and-clear-SDN-DLY-before-PWRHOLD.patch` (was
  `0149`, image `r120`: `0134`) runs the whole vendor MT6359 power-off
  sequence in the handler (LineageOS mt6785 `mt_power_off` ->
  `rtc_bbpu_power_down` -> `hal_rtc_bbpu_pwdn`, addresses from
  `upmu_6785.h`): EOSC32 clock on and DCXO 32K manual off; stop the 32K
  export if no RTC GPIO user is left; clear the alarm (IRQ_EN, PDN2, read
  IRQ_STA); BBPU = KEY|CLR|PWREN, AL_MASK = DOW, trigger and wait for CLR;
  TMA key `0x9ca6` (MT6359P, from mainline `mt6359p/registers.h`; not the
  MT6358 `0x9ca7`), clear `SDN_DLY_ENB` (bit 8 of `PSEQ_ELR1`, `0x0a56`),
  lock the TMA; BBPU |= KEY|RELOAD; then clear PWRHOLD (`0x0a08` bit 0).
  A `SYS_OFF_MODE_POWER_OFF_PREPARE` handler samples the charger
  (`CHR_CON0` `0xa88` bit 0). After PWRHOLD it behaves like `mt_power_off`:
  with a charger it resets through TOPRGU (vendor `wdt_arch_reset(0)`,
  `arch_reset(0, "charger")`: `watchdog@10007000`, bypass-power-key bit of
  NONRST_REG2 cleared, pwrap disabled, SWRST), without one it waits up to
  1.1 s and resets anyway; if still alive it waits 5 s and returns
  NOTIFY_STOP. Progress messages are `pr_emerg` (the cmdline has `quiet`).
  Built as kernel `6.16.4-r119` and flashed in image `r120`. With the USB
  cable connected, `poweroff` took the phone off Linux and off USB; the
  unplugged test on `r120` failed (the kernel stayed alive: only
  `[bm_update_status]` lines every 10 s, timestamps still going up).
  `0150` replaces the atomic sequence and the charger reset logic.
- `0150-rtc-mt6397-run-the-MT6359-power-off-sequence-in-the-prepare-handler.patch`
  (image `r122`: `0141`) moves the whole EOSC/F32KOB/alarm/RTC_BBPU/SDN_DLY/
  PWRHOLD sequence from the atomic power-off handler to the
  `SYS_OFF_MODE_POWER_OFF_PREPARE` handler (process context, sleeping
  allowed), uses the sleeping `regmap_read_poll_timeout()` and logs
  read-backs of `PSEQ_ELR1`, `PPCCTL0` and `RTC_BBPU` with `pr_emerg`. The
  `r121` `console-ramoops` of the poweroff attempt shows why: the atomic
  handler ran inside an RCU read-side critical section and called regmap ->
  `pwrap_read16()` -> `usleep_range_state()` -> `schedule()` ("Voluntary
  context switch within RCU read-side critical section!"), so `RTC_BBPU
  0x3 stuck, mask 0x2`, the PWRHOLD write never reached the PMIC (`PMIC
  interface CRC error`), the kernel hung and the watchdog reset after
  31 s. The atomic handler now only logs: with a charger it waits 100 ms
  and resets through TOPRGU to charger mode; without one it returns
  `NOTIFY_STOP` without a TOPRGU reset (no charger-mode loop). Without a
  charger the prepare handler waits up to 1.1 s for the PMIC to cut power.
  Built as `r122` and flashed: with a charger it takes the phone off Linux
  and USB; without one the PMIC cut power right after the PWRHOLD log
  (`PWRHOLD write ret=0, PPCCTL0=0x0 RTC_BBPU=0x3` is the last line of the
  console), but the next boot stayed in a loop at the Redmi logo (user
  report). The phone went to fastboot and came back to Linux with a cable
  (`androidboot.bootreason=PMIC_cold_reboot`). On `r127` (2026-12-29) the
  same patch cut power three times without a cable and the next cold boots
  (`androidboot.bootreason=PowerKey`) reached the session in 41-42 s, no
  loop. The menu Power off needed `KillMode=process` in
  `cheip-shell.service` (workaround for `cheip-helper` B10); see
  `../PROGRESS.md`.

## Touch history (Tianma unit)

The touchscreen worked very badly with the CSOT firmware. Tested on the phone
by putting the Tianma blob in the initramfs under the CSOT name (`mkinitfs`
and a reboot): the touch improved a lot. Flashed images that asked for the
Tianma filename left the touch dead; the dead touch on `r115`-`r117` was the
offset-1 parser, fixed in `r118`. Touch was confirmed on the phone with image
`r119` (kernel `r118`). Since the `v0.126.145` base the driver picks the
firmware by panel in `0137`-`0139`. See `../PROGRESS.md` for the full log.

## Kernel builds during the port

`6.16.4-r109` (image version 3), `6.16.4-r111` (`#112`), `r114`-`r118`
(performance config and the touch parser fixes; `r118` is image `r119`,
touch confirmed), `r119` (image `r120`, first full MT6359 sequence),
`r121` (merge of `v0.120.136`, 140 patches, extmod `20261228`, flashed
2026-12-28), `r122` (adds `0150`, flashed, SSH working), `r127` (merge of
`v0.126.145`, 150 patches, extmod `20261229`, `firmware-xiaomi-begonia`
`pkgrel 2`).
