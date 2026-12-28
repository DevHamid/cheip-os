# Kernel for Xiaomi Redmi Note 8 Pro (xiaomi-begonia)

The kernel is mainline Linux 6.16.4 from the postmarketOS mt6785-mainline tree,
plus the numbered patches in this folder and the out-of-tree modules tarball
in `../pmaports/linux-postmarketos-mediatek-mt6785/`.

## Pinned source

- Repository: https://gitlab.postmarketos.org/mt6785-mainline/linux
- Tag: `6.16.4-r0`
- Commit: `203a993f86cdd71d2936ee0f301f733f5a15afcd`
- Tarball:
  `https://gitlab.postmarketos.org/mt6785-mainline/linux/-/archive/203a993f86cdd71d2936ee0f301f733f5a15afcd/linux-203a993f86cdd71d2936ee0f301f733f5a15afcd.tar.gz`
- sha512 of that tarball:
  `c54b865b4de21b44d056083f29b6023546a449ec26be84c085679d1a16f291a18a20e6bd483daa039e96cbe5e9faa78a30c777056b2df444da40a6c9d7d37f5b`

The same commit and sha512 are in
`../pmaports/linux-postmarketos-mediatek-mt6785/APKBUILD`. `../build.sh`
checks the tarball sha512 before `pmbootstrap checksum` and stops if it does
not match. The older tag archive `linux-6.16.4-r0.tar.gz` has a different
top-level directory name and sha512 (`d65e1b9f...`); the build uses the
commit archive above, saved as `linux-203a993f...tar.gz`.

## Patches

There are 132 numbered patches (`0001-` to `0134-`; `0130` and `0132` are not
in this folder). Notes on the touchscreen patches, which changed during the
first days on the phone:

- `0129-input-touchscreen-novatek-nvt-ts-offset0-range-retry.patch` adds a
  retry of the SPI read and drops out-of-range points. It parses the frame
  from offset 0: the SPI helper reads the status byte in its own transfer,
  so `buf[0]` is the first point byte. An offset-1 variant (read
  `max_touches*6+1` bytes, parse from `buf[1]`, `buf` enlarged by 1 in the
  header) was accidentally in the tree for `r115`-`r117`: on the phone the
  parser only produced `slot N out of range` / `unknown state` messages and
  touch was dead. Disassembling the modules showed that `nvt_ts_irq` in
  `r111` (touch worked) read `max_touches*6` bytes from `buf[0]` and that
  the offset was the only difference. `r118` restores offset 0 and leaves
  `novatek-nvt-ts.h` untouched.
- `0130-...offset0...patch` was an intermediate revert patch. It is removed
  because `0129` now parses from offset 0 by itself.
- `0131-input-touchscreen-novatek-nvt-ts-clamp-coords.patch` clamps the
  right and bottom edge coordinates to `max - 1` so the compositor keeps
  them inside the window. It sits after the out-of-range check of `0129`.
  It was rebased on the offset-1 `0129` in `r112` and regenerated for the
  offset-0 `0129` in `r118` (no behaviour change).
- `0132-...use-Tianma.patch` (REMOVED in r117) changed `firmware-name` in
  the touchscreen node to `novatek/nt36672a_begonia_tianma.bin`. It is this
  unit that has the Tianma panel (`sys.panel.display=TIANMA` in stock), but
  flashed images that asked for the Tianma filename (kernel r115/r116)
  always left the touch dead on the phone. Reverted: the DTS asks for
  `novatek/nt36672a_begonia_csot.bin` again and the
  `firmware-xiaomi-begonia` overlay in `../sources/packages/` (commit
  `ea59e1c`) installs the Tianma blob under that CSOT filename, exactly like
  the manual initramfs test that worked.
- `0133-rtc-mt6397-stop-sys-off-chain-after-PWRHOLD.patch` makes the
  mt6397 power-off handler return NOTIFY_STOP after clearing PWRHOLD, so
  the non-working PSCI SYSTEM_OFF is not called. It was in image `r119`:
  the console still filled with lines and the phone did not turn off (that
  test had the USB cable connected, which keeps a MediaTek PMIC in charger
  mode). It stays under `0134`.
- `0134-rtc-mt6397-TMA-unlock-and-clear-SDN-DLY-before-PWRHOLD.patch`
  (rewritten for image `r120`) runs the whole vendor MT6359 power-off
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
  Built as kernel `6.16.4-r119` and flashed in image `r120`; on the phone
  dmesg shows `MT6359 power-off handler registered (toprgu ok, pwrap ok)`.
  With the USB cable connected, `poweroff` took the phone off Linux and
  off USB; the unplugged test on `r120` failed (the phone still does not
  turn off), so the handler is still not enough.

The touchscreen works very badly with the CSOT firmware. Tested on the phone
by putting the Tianma blob in the initramfs under the CSOT name (`mkinitfs`
and a reboot): the touch improved a lot, and the raw capture is still to be
analysed. The packaged variant with `0132` never made the touch work on a
flashed image, so `r117` goes back to the CSOT filename in the DTS with the
Tianma blob inside (firmware overlay `pkgrel 1`). See `../PROGRESS.md`.

The kernel packages built during the port are `6.16.4-r109` (image version 3),
`6.16.4-r111` (flashed later over apk, kernel `#112`, with the old `0131`),
`r114`/`r115` (performance config, `0132`, `0133`; first as `.ko.zst`),
`r116` (same with uncompressed `.ko`), `r117` (no `0132`; Tianma blob
under the CSOT name) and `r118` (offset-0 `0129` restored; `0129` renamed
from `offset1` to `offset0`). The graphics session works with `#112` and
later; touch worked on the phone in `r111` (offset-0 `0129`, Tianma blob
under the CSOT name via a manual initramfs test), which `r117` packages as
well; `r118` has the offset-0 parser that `r115`-`r117` had lost (that is
the one in image `r119`, touch confirmed on the phone), and `r119` (the
full MT6359 power-off sequence in `0134`; the kernel in image `r120`,
flashed on the phone, where a `poweroff` with the USB cable connected
took the phone off Linux and off USB).
