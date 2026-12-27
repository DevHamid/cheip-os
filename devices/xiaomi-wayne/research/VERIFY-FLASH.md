# Wayne camera-flash verify plan — t_843c69b7

Subject: `devices/xiaomi-wayne/kernel/0011-arm64-dts-qcom-wayne-enable-pm660l-flash-led.patch`
(enable the PM660L flash LED; DT-only, no config delta).

Driver: `drivers/leds/flash/leds-qcom-flash.c`, `CONFIG_LEDS_QCOM_FLASH=m` (module ships in the
image as `leds-qcom-flash.ko.zst`). Node: `pm660l.dtsi:73` `pm660l_flash: led-controller@d300`
(`compatible = "qcom,pm660l-flash-led", "qcom,spmi-flash-led"`), matched by `qcom,spmi-flash-led`
(`leds-qcom-flash.c` `qcom_flash_led_match_table[]`). Two children:
`led-0` = channels 1+2 → `flash_rear` (rear dual-tone pair, ganged), `led-1` = channel 3 →
`flash_front`. The `label` names the class device (`led-core.c`, `devicename = NULL`), so the
sysfs names are stable.

## 1. Build (GitHub Actions CI)

```sh
gh workflow run port-images.yml -f devices=xiaomi-wayne -f ui=none \
    -f runner=ubuntu-24.04-arm -f ref=<branch/sha that includes 0011>
gh run watch <run_id>   # wait for green
# artifact: image-xiaomi-wayne-<run_id> -> download boot.img
```

`build.sh` forces `--force` on `linux-xiaomi-wayne device-xiaomi-wayne` precisely so a `kernel/`
edit is never served from the package cache (silent-stale-image hazard documented in `build.sh`).

Offline artifact check before boot: decode the boot image's appended DTB and assert
`led-controller@d300` has `status = "okay"` with two children — `led-0` `led-sources = <1 2>`,
`led-1` `led-sources = <3>` (the `DTS check` run pattern, e.g. 51675420770). Also confirm the
kernel `Image` contains the `qcom,spmi-flash-led` string.

## 2. Boot (RAM only, zero partition writes)

```sh
fastboot boot boot.img
# identity gate first: serial 884402d / product wayne (owner-gated, never blind flash)
```

Do **not** header-edit the boot image — ABL rejects cmdline edits with error `00000050`.

## 3. On-device verification

```sh
# --- 3a. probe: driver binds, class devices appear ---
uname -r                                        # new build string (e.g. 7.2.15-sdm660 #N-xiaomi-wayne)
zcat /proc/config.gz | grep LEDS_QCOM_FLASH     # CONFIG_LEDS_QCOM_FLASH=m
modprobe leds-qcom-flash || true                # idempotent; cover a missed modalias autoload
sleep 1
ls /sys/class/leds/                             # must list mmc1::, flash_rear, flash_front
dmesg | grep -iE 'flash LED|leds-qcom-flash|led.*subtype|Register flash'   # must be empty

# --- 3b. parsed limits (proves the DT properties were read) ---
cat /sys/class/leds/flash_rear/max_flash_brightness    # 2000000  (µA, rear 2 A)
cat /sys/class/leds/flash_front/max_flash_brightness   # 500000   (µA, front 500 mA)
cat /sys/class/leds/flash_rear/flash_timeout           # 1280000  (µs, 1.28 s)
cat /sys/class/leds/flash_rear/max_brightness          # 255      (torch is the LED-class enum)

# --- 3c. torch (steady light, LED-class brightness; 255 = full torch) ---
echo 255 > /sys/class/leds/flash_rear/brightness       # rear pair on (~600 mA)
sleep 1
cat /sys/class/leds/flash_rear/brightness              # 255
cat /sys/class/leds/flash_rear/flash_fault             # 0
echo 0 > /sys/class/leds/flash_rear/brightness         # off

echo 255 > /sys/class/leds/flash_front/brightness      # front LED on (~300 mA)
sleep 1
cat /sys/class/leds/flash_front/brightness             # 255
cat /sys/class/leds/flash_front/flash_fault            # 0
echo 0 > /sys/class/leds/flash_front/brightness

# --- 3d. flash fire (strobe; flash_brightness is µA, strobe auto-times-out at 1.28 s) ---
echo 2000000 > /sys/class/leds/flash_rear/flash_brightness   # rear flash level
echo 1 > /sys/class/leds/flash_rear/flash_strobe             # fire
cat /sys/class/leds/flash_rear/flash_fault                   # 0 (during the burn)
sleep 3                                                      # let the 1.28 s strobe finish
echo 0 > /sys/class/leds/flash_rear/flash_strobe             # reset

echo 500000 > /sys/class/leds/flash_front/flash_brightness   # front flash level
echo 1 > /sys/class/leds/flash_front/flash_strobe            # fire
cat /sys/class/leds/flash_front/flash_fault                  # 0 (during the burn)
sleep 3
echo 0 > /sys/class/leds/flash_front/flash_strobe            # reset

# --- 3e. clean shutdown of every LED (idempotent) ---
for l in flash_rear flash_front; do
  echo 0 > /sys/class/leds/$l/brightness 2>/dev/null
  echo 0 > /sys/class/leds/$l/flash_strobe 2>/dev/null
done
```

## 4. Pass criteria

ALL must hold:

- **P1 probe**: `dmesg` has **no** `flash LED subtype ... is not yet supported`, no
  `type ... is not a flash LED module`, no `No child or child count exceeds`, no
  `Register flash LED classdev failed`. (The driver is silent on success — absence of its
  failure lines is the success signal. Probe reads `reg_base + 0x05` (`0xd305`) and requires the
  PMI8998 3-channel subtype `0x03`; anything else fails the probe with `-ENODEV`.)
- **P2 bind**: `ls /sys/class/leds/` lists **both** `flash_rear` **and** `flash_front`
  (plus `mmc1::`). A missing one means that child node was not registered (bad `led-sources`,
  or `label` not honored).
- **P3 limits**: `flash_rear/max_flash_brightness` = `2000000`, `flash_front/max_flash_brightness`
  = `500000`, `flash_rear/flash_timeout` = `1280000`. Any other value = the DT currents/timeout
  were not parsed as written.
- **P4 torch**: writing `255` then reading `255` from `.../brightness` for both LEDs, with
  `flash_fault` = `0`. Physical: the rear dual-tone pair (channels 1+2) and the front LED
  (channel 3) each light as a steady white light — **owner's eyes confirm which LED** (the
  rear camera module side vs the front/call side). This is the `flash.light.*` parity item.
- **P5 flash fire**: writing `flash_strobe = 1` produces a single white burst of about 1.28 s on
  the same physical LED, with `flash_fault` = `0` read during the burn. A post-burn
  `flash_fault` of `0x80` (`LED_FAULT_TIMEOUT`) is the safety timer having self-terminated the
  strobe — that is the completed-fire signal, **not** a failure. Any `0x01` (over-current),
  `0x02` (over-temperature), `0x04` (short-circuit) or `0x10` (input voltage) during/after the
  burn is a **fail**.
- **P6 clean**: every LED is back to `brightness = 0` / `flash_strobe = 0` at the end.

Blockers that mean the patch needs work, not a re-test: probe `-ENODEV` with
`flash LED subtype 0x.. is not yet supported` (driver register table lacks this PMIC revision —
needs a new `reg_field` table entry, not a DT change); a `-EPROBE_DEFER`/regmap failure in
dmesg (SPMI regmap/PMIC enumeration, not the flash node).

## 5. Notes

- The camera **torch** path (imx376/imx486 V4L2 flash subdev) is intentionally out of scope:
  `CONFIG_V4L2_FLASH_LED_CLASS` is not set, so there is no V4L2 flash wrapper and the sensor
  drivers have no flash ops. This card verifies the **LED is alive and sysfs-drivable**; the
  libcamera/V4L2 torch wiring is a separate gap (see `FEATURES.md`).
- `flash_max_microamp`/`flash-max-timeout-us` are clamped by the driver to its own constants
  (`FLASH_TOTAL_CURRENT_MAX_UA = 2000000`, `FLASH_TIMEOUT_MAX_US = 1280000`), so the requested
  and parsed values agree — P3 distinguishes a parse failure from a clamp.
- All writes are read-only-probe-safe; nothing is flashed to a partition. After the test, reboot
  back to the installed system.
