# WAY-013 / WAY-012 / WAY-014 - camera, sensors and LED flash

| Field | Value |
|---|---|
| Worker | fix worker (subagent) on WAY-013, covering WAY-012 and WAY-014 |
| Date | 2026-12-18 |
| Level | L2 |
| Scope | Camera (rear IMX376 on `camera@0`, rear IMX486 on `camera@1`, front IMX376), sensors (light, proximity, accelerometer, gyroscope, compass), LED flash (rear and front) |
| Method | Source and document analysis only. Upstream references from git.kernel.org, lore/mail-archive and GitHub. The phone is unreachable (SSH down, the serial console belongs to a different Wayne device), so nothing below is tested on hardware. |
| Rulings | CONFLICTS.md:21 row 8 says "Camera after DVFS, or accept and record the heat". CPU DVFS is now proven on hardware (PROGRESS.md:737-743), so the sequencing condition of row 8 is already met. |

Legend for citations: `path:line` relative to the Cheip OS repo or to the vendor kernel tree copied to scratch (see Appendix A). Vendor DTS citations are from the Xiaomi SDM660 kernel, branch `11-EAS`, head `5ce3bc43631dca83f6081757c8982c2d5f6e017c`.

## 1. Verified current status

### 1.1 Camera (WAY-013)

| Claim | Evidence |
|---|---|
| CAMSS and CCI are enabled in the board DTS by patch 0003. | `kernel/0003-arm64-dts-qcom-sdm660-enable-camss-and-cci.patch:55-61` (`&camss { status = "okay"; }`, `&cci { status = "okay"; }`). |
| The CAMSS capture engine is present in the built DTB with the SDM660 compatible string. | ASSESSMENT.md:97-99; `sdm630.dtsi:1972` (`camss@ca00020`), `camss.c:5752` (`qcom,sdm660-camss`), `camss.c:5600` (`sdm660_resources`, CAMSS_660). |
| The CCI bus controller is present in the built DTB. | ASSESSMENT.md:97-99; `sdm630.dtsi:2122` (`cci@ca0c000`, `qcom,msm8996-cci`), `sdm630.dtsi:2142` (CCI pinmux), enabled by the same patch. |
| The kernel driver binds and creates video nodes. | PROGRESS.md:746-747: `qcom-camss` bound, `/dev/media0`, `/dev/video0..7`. |
| The media graph has the CAMSS blocks but no sensor. | PROGRESS.md:831-835: 3 CSIPHY, 4 CSID, VFE0 RDI0..2, video0..7, and CCI buses `i2c-2`/`i2c-3`. PROGRESS.md:837-839: no sensor entity. |
| The CSID supplies are not described in the DTS, so the driver uses dummy regulators. | PROGRESS.md:836 (`supply vdda/vdd_sec not found, using dummy regulator`); `camss.c:886-887` (CSID resources request `vdda` and `vdd_sec`). |
| `CONFIG_I2C_QCOM_CCI` is set. | `kernel/config-additions:36` (`CONFIG_I2C_QCOM_CCI=m`). The WAY-013 card summary still says it is missing; that item is stale. |
| No mainline sensor driver exists for IMX376 or IMX486. | `drivers/media/i2c/` in the v7.2.15 tree contains `imx258.c` but no `imx376.c` or `imx486.c` (checked in the local kernel source). |
| The camera did not capture anything yet. | No frame capture appears anywhere in ASSESSMENT.md or PROGRESS.md; the CHECKLIST tile 13 (CHECKLIST.md:38) is still open. |

Documented discrepancy: FEATURES.md:24 cites the CCI node at `sdm630.dtsi:2027`. In the v7.2.15 tree it is at `sdm630.dtsi:2122`. The CAMSS line (`:1972`) still matches.

### 1.2 Sensors - light, proximity, accelerometer, gyroscope, compass (WAY-012)

| Claim | Evidence |
|---|---|
| The Android stack uses Qualcomm SSC (ADSP sensor service), not I2C IIO drivers. | Vendor `sdm660_defconfig:610` (`CONFIG_SENSORS_SSC=y`); the Wayne vendor tree ships the SSC registry `sensor_def_qcomdev.conf` (554 lines, axis mappings for accel/gyro/mag); TECHNICAL.md:145 says the ADSP firmware serves "audio, sensors, modem DSP". |
| No sensor nodes exist in the Wayne vendor device tree. | The Wayne DTS files inspected (camera, base, common) contain no accelerometer, gyroscope, magnetometer, light or proximity nodes; only the Hall switch (`sdm660-mtp-wayne.dts:108`, `hall-switch,och175`). |
| Nothing is implemented in mainline. | No IIO sensor nodes in `sdm660-xiaomi-jasmine.dts`; no driver was added by patches 0001-0010. |
| The actual part numbers are unknown. | They do not appear in any DTS or in the SSC registry, which only carries axis mappings and hardware IDs. |

### 1.3 LED flash - rear and front (WAY-014)

| Claim | Evidence |
|---|---|
| The PM660L flash controller node exists in mainline but is disabled. | `pm660l.dtsi:73-77`: `pm660l_flash: led-controller@d300 { compatible = "qcom,pm660l-flash-led", "qcom,spmi-flash-led"; status = "disabled"; }`. |
| The board DTS has no flash nodes. | `sdm660-xiaomi-jasmine.dts` has no reference to `&pm660l_flash` (grep). |
| The mainline driver supports the PM660L compatible string. | `drivers/leds/flash/leds-qcom-flash.c`; binding `Documentation/devicetree/bindings/leds/qcom,spmi-flash-led.yaml` lists `qcom,pm660l-flash-led`. Kconfig symbol `LEDS_QCOM_FLASH` at `drivers/leds/flash/Kconfig:78`. |
| The PM660L owns three flash channels, three torch channels and two switches. | `msm-pm660l.dtsi:276` (`flash_led: qcom,leds@d300`) with `pm660l_flash0/1/2` (`:295,308,321`), `pm660l_torch0/1/2` (`:334,346,358`), `pm660l_switch0/1` (`:370,377`). |
| Rear uses channels 0 and 1 through switch 0; front uses channel 2 through switch 1. | `wayne-camera-sensor-mtp.dtsi:16-23` (`led_flash0`: `flash0`, `flash1`, `torch0`, `torch1`, `switch0`), `:25-32` (`led_flash1`: `flash2`, `torch2`, `switch1`). The camera nodes link rear cameras to `led_flash0` (`:271`, `:313`) and the front camera to `led_flash1` (`:356`). |
| Current limits are board-tuned. | `longcheer-pm660.dtsi:69-95`: flash0/1 900 mA, flash2 90 mA (max 100 mA), torch0/1 100 mA (max 1000 mA), torch2 90 mA (max 150 mA). Defaults in `msm-pm660l.dtsi:301,314,327,340,352,364` are 1000/1000/500 mA flash and 300 mA torch per channel. |
| The driver is not known to be enabled in the pmOS config. | The current pmOS config was not available in the repo; nothing in `kernel/config-additions` sets `CONFIG_LEDS_QCOM_FLASH` or `CONFIG_LEDS_CLASS_FLASH`. |

## 2. Root-cause analysis

### 2.1 Camera, per sensor

The three cameras and their Wayne wiring (all from `wayne-camera-sensor-mtp.dtsi`):

| Camera | Role | CSI PHY / CSID | MCLK pin | Reset | VAF | AVDD | DVDD | CCI master | Downstream node |
|---|---|---|---|---|---|---|---|---|---|
| IMX376 | Rear 0 | CSIPHY0 / CSID0 | TLMM 32 (`:134`) | TLMM 48 (`:135`) | TLMM 45 (`:136`) | TLMM 46, 2.8 V (`:44-52`, `:275`) | PM660L GPIO3, 1.35 V (`:54-62`, `:276`) | 0 (`:299`) | `qcom,camera@0` `:264` |
| IMX486 | Rear 1 | CSIPHY1 / CSID1 | TLMM 35 (`:186`) | TLMM 52 (`:187`) | TLMM 50 (`:188`) | TLMM 51, 2.8 V (`:34-42`, `:317`) | PM660L GPIO4, 1.2 V (`:64-72`, `:318`) | 1 (`:341`) | `qcom,camera@1` `:306` |
| IMX376 | Front | CSIPHY2 / CSID2 | TLMM 33 (`:240`) | TLMM 47 (`:241`) | none | TLMM 46, 2.8 V (`:359`) | PM660L GPIO3, 1.35 V (`:360`) | 1 (`:380`) | `qcom,camera@2` `:349` |

VIO is PM660 L11 (1.8 V) for all three (`:274`, `:316`, `:358`); the downstream range is 1.78-1.95 V (`:231-232`).

Root causes, in the order they will block a capture:

1. **No sensor driver in the tree (all three sensors).** This is a port gap, not an enablement gap. Mainline has no IMX376 or IMX486 driver. The only Sony drivers in v7.2.15 are other models (`imx258.c` is the closest template).
2. **No sensor DT nodes, endpoints or supplies.** The board DTS has CSIPHY/CSID/VFE ports but nothing on `cci_i2c0`/`cci_i2c1`, so no sensor can be probed or linked. The CSID supplies are also absent, which is why the driver logs dummy regulators (PROGRESS.md:836).
3. **CAMSS driver defects that only appear once a sensor exists.** These are real in our tree and are fixed by the open PR #270:
   - `camss.c:5388-5392`: `camss->ispif` is allocated only for `CAMSS_8x16` and a few other versions, not `CAMSS_660`. The recorded media graph (PROGRESS.md:833-834) indeed has no ISPIF entity. The SDM660 resources declare an ISPIF (`camss.c:5604`), so the pipeline is incomplete. PR #270 commit `78366233873f` ("Fix ISPIF stream allocation").
   - `camss_vfe_parent_dev_ops_get()`/`put()` map a CSID index directly to a VFE. SDM660 has 4 CSIDs but 2 VFEs, so CSID2 (front camera) indexes past the VFE array. PR #270 commit `7bc1c5ef08e3` ("Fix CSID2/CSID3 to VFE mapping").
   - `camss_pm_domain_on()`/`off()` (`camss.c:4671-4689`) use the old VFE power-domain ops instead of runtime PM. PR #270 commit `d21378c7992e` ("Fix VFE genpd link").
   - `csiphy_set_clock_rates()` in `camss-csiphy.c` applies the timer clock rate to every clock in the list. PR #270 commit `7083263ebe2a` ("Fix CSIPHY clock rate").
   - `sdm630.dtsi` camss `power-domains` does not include `CAMSS_TOP_GDSC` while the CCI node does (`sdm630.dtsi:2122-2144`). PR #270 commit `6cbf8234beca` adds it to the camss node.
4. **Per-sensor specifics.**
   - IMX486 (rear 1): needs MCLK3 and CSID1. It has its own AVDD (TLMM 51) and DVDD (PM660L GPIO4). Its VCM is on TLMM 50.
   - IMX376 (rear 0): shares AVDD (TLMM 46) and DVDD (PM660L GPIO3) with the front IMX376. Regulator refcounting should keep the rails on when both stream, but the two instances can still power-cycle each other's shared rails during probe or suspend. This is a design risk, not a proven failure.
   - IMX376 (front): same driver as rear 0, but on CSID2, which is exactly the CSID affected by the VFE mapping bug above. Even with a working driver, the front camera cannot work before `7bc1c5ef08e3` is applied.

The CCI addresses used by the open PR are 0x1a for IMX376 and 0x10 for IMX486 (PR #267 jasmine DTS). They are not in the vendor DTS, so they are unverified for Wayne. The VCM addresses from the same PR (0x0c and 0x0e) are also unverified; the vendor actuator nodes carry no address (`wayne-camera-sensor-mtp.dtsi:80-108`).

### 2.2 Sensors (light, proximity, accelerometer, gyroscope, compass)

Root cause of "no sensors in Linux": the hardware is not exposed as I2C IIO devices that Linux could bind. Android reaches it through Qualcomm's SSC service on the ADSP, with the registry `sensor_def_qcomdev.conf` and the vendor HAL. Mainline has no SSC sensor interface, and the sensor chips themselves are not named anywhere in the available source.

Consequences:

- This is a **port** (new driver/service), not an enablement line.
- The chip identities must be established before any driver can be chosen. The two honest ways are (a) an Android baseline (`dumpsys sensorservice`, `/vendor/etc/sensors/*.json` or `sensors.txt`) or (b) reading strings from the ADSP firmware. Both need the phone or its vendor images.
- Some of these chips may also be on a normal I2C bus, in which case individual IIO drivers could work. Nothing in the available source proves or disproves that; the SSC registry only suggests the ADSP path.
- Do not invent part numbers. The SSC registry's numeric hardware IDs are not chip names.

### 2.3 Flash channels

The owner statement "two flash channels" is correct at the level of controllable groups, but the PM660L side has three channels:

- **Rear group:** PM660L flash channel 0 + channel 1, gated by switch 0, one LED class device. This is the dual-tone rear flash pair.
- **Front group:** PM660L flash channel 2, gated by switch 1, one LED class device.

Root causes of "no flash in Linux":

1. The controller node is disabled and has no child LED nodes, so `leds-qcom-flash` never probes.
2. `CONFIG_LEDS_QCOM_FLASH` (and `CONFIG_LEDS_CLASS_FLASH`) are not known to be enabled; the pmOS base config was not available to check, and `config-additions` does not set them.
3. The driver reads the flash module type/subtype at probe and rejects anything other than 3-channel PM8150-like (`0x04`), 3-channel PMI8998-like (`0x03`) or 4-channel (`0x07`). Whether PM660L reports one of these is unknown without the phone. If it rejects, the log line will be `flash LED subtype %#x is not yet supported`.
4. The downstream `switch0`/`switch1` have no mainline equivalent. The mainline driver enables channels directly, so the switch is not modelled. That is acceptable for a first test but must be recorded.
5. The torch/flash current ceilings are board-specific. Copying downstream values into the DT is required; using generic maxima could overdrive the front LED.

## 3. Comparable implementations and upstream references

| What | Where | State / hash |
|---|---|---|
| CAMSS SDM660 support upstream | https://www.mail-archive.com/linux-kernel@vger.kernel.org/msg2414642.html (AngeloGioacchino Del Regno, media pull for v5.11-rc1); `drivers/media/platform/qcom/camss/camss.c:5600` in our tree | Merged upstream, present in v7.2.15 |
| CAMSS SDM660 fixes (TOP GDSC, ISPIF, CSIPHY rate, CSID mapping, VFE genpd) | https://github.com/sdm660-mainline/linux/pull/270 | Open, head `7bc1c5ef08e3a7ff075cb9c25414794633b30a7d`; commits `7bc1c5ef08e3`, `7083263ebe2a`, `78366233873f`, `d21378c7992e`, `6cbf8234beca`, `e8c6bb56fb96`, `29e15573f6fa` |
| IMX376/IMX486 drivers, DW9763 binding, jasmine cameras | https://github.com/sdm660-mainline/linux/pull/267 | Open, head `a8353824cfea0f2ff4b92cf9ba2a3274dd97f13d`, base `7932d6f404dee758d47fd428c8ea7867b3202fb6` (branch sdm660-7.3.y); commits `7592f5aadd02`, `f1f1146135c3`, `15ae05f62d9f`, `f3636196ddcc`, `0dc4865b5a40`, `a8353824cfea` |
| Sensor driver template | `drivers/media/i2c/imx258.c` (v7.2.15) | In tree |
| VCM driver and DW9763 fallback | `drivers/media/i2c/dw9768.c`, binding `dongwoon,dw9768.yaml` | In tree; PR #267 adds the DW9763 compatible |
| Mainline flash driver | `drivers/leds/flash/leds-qcom-flash.c`, binding `Documentation/devicetree/bindings/leds/qcom,spmi-flash-led.yaml` | In tree; binding lists `qcom,pm660l-flash-led` |
| Libcamera work for these sensors | https://github.com/M0Rf30/libcamera/tree/sdm660-sensors | Unmerged branch, mentioned in the PR #267 context; not reviewed here |
| Hardware wiring truth | Vendor `wayne-camera-sensor-mtp.dtsi`, `msm-pm660l.dtsi`, `longcheer-pm660.dtsi` | Branch `11-EAS`, head `5ce3bc43631dca83f6081757c8982c2d5f6e017c` |

Note on the two PRs: PR #267 is based on sdm660-7.3.y (`7932d6f`), while this project builds `v7.2.15-sdm660`. Line numbers differ (`camss_probe` is at `camss.c:5355` in our tree). I checked the CSIPHY and ISPIF files: the PR hunks match our tree context exactly, and the `camss.c` "before" text for the ISPIF allocation (`:5388-5392`) and power-domain ops (`:4671-4689`) is also present verbatim. The rebase should be mechanical, but it is a rebase, not a clean apply.

## 4. Concrete next patch or experiment

Two independent changes are proposed. The flash patch is smaller and does not depend on the camera sensor drivers, so it can go first even though WAY-014 is listed as depending on WAY-013.

### 4.1 WAY-014: enable the PM660L flash/torch channels

**Files**

- `arch/arm64/boot/dts/qcom/sdm660-xiaomi-jasmine.dts` (the board DTS used by this port)
- `kernel/config-additions`

**Exact change**

Add the LED common include next to the existing includes (`sdm660-xiaomi-jasmine.dts:11-16`):

```dts
#include <dt-bindings/leds/common.h>
```

Add at the end of the board DTS, near the other PMIC peripherals (the WLED node is at `:319`):

```dts
/*
 * PM660L flash/torch. Rear group = downstream flash0+flash1 (switch0),
 * front group = downstream flash2 (switch1).
 */
&pm660l_flash {
	status = "okay";

	led-0 {
		label = "rear-flash";
		led-sources = <1 2>;
		led-max-microamp = <1000000>;
		flash-max-microamp = <2000000>;
		flash-max-timeout-us = <1280000>;
	};

	led-1 {
		label = "front-flash";
		led-sources = <3>;
		led-max-microamp = <150000>;
		flash-max-microamp = <100000>;
		flash-max-timeout-us = <1280000>;
	};
};
```

Why these values:

- `led-sources` are 1-based in the mainline driver (`leds-qcom-flash.c`, `qcom_flash_register_led()`: `chan_id = led_sources[j] - 1`). `<1 2>` therefore maps to downstream channels 0 and 1 (rear), `<3>` to channel 2 (front) (`wayne-camera-sensor-mtp.dtsi:16-32`).
- Rear torch ceiling 1,000,000 uA: two channels, driver cap `TORCH_CURRENT_MAX_UA * chan_count` = 500 mA x 2. Downstream torch0/1 max is 1000 mA each (`longcheer-pm660.dtsi:82-90`); the mainline driver's 500 mA per-channel cap is lower, so this value is the driver maximum, not the hardware maximum.
- Rear flash ceiling 2,000,000 uA: driver cap `FLASH_TOTAL_CURRENT_MAX_UA`. Downstream flash0/1 run at 900 mA each (`longcheer-pm660.dtsi:69-75`).
- Front torch 150,000 uA and flash 100,000 uA: downstream torch2 max 150 mA and flash2 max 100 mA (current 90 mA) (`longcheer-pm660.dtsi:77-80,92-95`).
- Timeout 1,280,000 us: downstream `qcom,duration-ms = <1280>` (`msm-pm660l.dtsi:302,315,328`), and it is the binding maximum.

`kernel/config-additions`:

```
# WAY-014 PM660L LED flash
CONFIG_LEDS_CLASS_FLASH=y
CONFIG_LEDS_QCOM_FLASH=m
CONFIG_V4L2_FLASH_LED_CLASS=m
```

`CONFIG_LEDS_QCOM_FLASH` depends on `MFD_SPMI_PMIC`, `LEDS_CLASS`, `OF` and `REGMAP` (`drivers/leds/flash/Kconfig:78`); those are already part of the SDM660 build. `CONFIG_V4L2_FLASH_LED_CLASS` is optional for sysfs torch but needed for camera flash control.

**CI verification (GitHub Actions build)**

1. The DTB compiles (`dtc` warning-free for the new nodes).
2. `fdtdump` (or `dtc -I dtb -O dts`) on `sdm660-xiaomi-jasmine.dtb` shows `led-controller@d300` with `status = "okay"`, two children `led-0`/`led-1`, and `led-sources = <0x01 0x02>` / `<0x03>`.
3. The build log or `.config` contains `CONFIG_LEDS_QCOM_FLASH=m`, `CONFIG_LEDS_CLASS_FLASH=y`, `CONFIG_V4L2_FLASH_LED_CLASS=m`.
4. The module is in the rootfs: `scan-image.py` on the release image lists `leds-qcom-flash.ko` under the kernel modules directory.

**Device verification (later, human with the phone)**

1. Boot the image; `ls /sys/class/leds/` must show `rear-flash` and `front-flash`.
2. `echo 1 > /sys/class/leds/rear-flash/brightness` (torch), then front. The human covers each LED and confirms which is which. Record it on the CHECKLIST tile 14.
3. Check `dmesg | grep -i flash` for the subtype message. If it says "not yet supported", stop and report the subtype value; that becomes a driver quirk task.
4. Only after torch works, test strobe via the V4L2 flash API.

### 4.2 WAY-013: CAMSS fixes plus sensor drivers

**Patch 0011 - CAMSS fixes (PR #270)**

Import the seven commits (`7bc1c5ef08e3`, `7083263ebe2a`, `78366233873f`, `d21378c7992e`, `6cbf8234beca`, `e8c6bb56fb96`, `29e15573f6fa`). Files:

- `drivers/media/platform/qcom/camss/camss.c`
- `drivers/media/platform/qcom/camss/camss-csiphy.c`
- `drivers/media/platform/qcom/camss/camss-ispif.c`
- `arch/arm64/boot/dts/qcom/sdm630.dtsi`
- `Documentation/devicetree/bindings/media/qcom,sdm660-camss.yaml`

This patch alone should not change the booted media graph much (it adds the ISPIF entity and fixes CSID2/CSID3 mapping), but it is the prerequisite for the front camera.

**Patch 0012 - sensor drivers and board DT (PR #267)**

Import the six commits (`7592f5aadd02`, `f1f1146135c3`, `15ae05f62d9f`, `f3636196ddcc`, `0dc4865b5a40`, `a8353824cfea`). Files:

- `Documentation/devicetree/bindings/media/i2c/sony,imx376.yaml` (new)
- `Documentation/devicetree/bindings/leds/backlight/dongwoon,dw9768.yaml`
- `Documentation/devicetree/bindings/media/qcom,sdm660-camss.yaml`
- `MAINTAINERS`
- `drivers/media/i2c/imx376.c` (new), `drivers/media/i2c/imx486.c` (new)
- `drivers/media/i2c/Kconfig`, `drivers/media/i2c/Makefile`
- `arch/arm64/boot/dts/qcom/sdm630.dtsi`
- `arch/arm64/boot/dts/qcom/sdm660-xiaomi-jasmine.dts`

If PR #267's diff repeats the CAMSS hunks from #270 (the GitHub file list showed identical `camss.c` counts), drop the duplicates during the rebase; do not apply them twice.

The PR's jasmine DT values match the Wayne downstream wiring exactly for every pin I checked: MCLK 32/33/35, reset 48/47/52, VAF 45/50, AVDD TLMM 46/51, DVDD PM660L GPIO 3/4. Source: PR #267's version of `sdm660-xiaomi-jasmine.dts` (`:85,98,111,124,137,150` for the regulator GPIOs, `:1032-1080` for the pinmux) against `wayne-camera-sensor-mtp.dtsi:34-72`, `:134-136`, `:186-188`, `:240-241`. The CCI addresses (0x1a, 0x10) and VCM addresses (0x0c, 0x0e) come only from the PR and must be validated on the phone.

`kernel/config-additions`:

```
# WAY-013 camera sensors
CONFIG_VIDEO_IMX376=m
CONFIG_VIDEO_IMX486=m
CONFIG_VIDEO_DW9768=m
# optional: sensor EEPROMs at 0x50, 0x51, 0x58
CONFIG_EEPROM_AT24=m
```

`CONFIG_I2C_QCOM_CCI=m` is already present (`config-additions:36`) and must not be added again.

**CI verification**

1. Kernel and DTB build with no new warnings.
2. `fdtdump` shows `cci_i2c0` children at 0x1a, `cci_i2c1` children at 0x10 and 0x1a, the four camera regulators, and `vdda-supply`/`vdd_sec-supply` under `camss`.
3. `.config` has `CONFIG_VIDEO_IMX376=m`, `CONFIG_VIDEO_IMX486=m`, `CONFIG_VIDEO_DW9768=m`.
4. `imx376.ko`, `imx486.ko`, `dw9768.ko` are present in the rootfs image.
5. No new FAIL in the parity run (L2 rule).

**Device verification (later)**

1. `dmesg | grep -iE "imx376|imx486|dw9768|cci|camss"`: all three sensors probe, no `-EPROBE_DEFER` loop.
2. `media-ctl -p -d /dev/media0`: sensor entities linked through CSIPHY to CSID to ISPIF to VFE.
3. Capture a frame with `libcamera-still` (if the libcamera branch is packaged) or `yavta`. The CHECKLIST tile 13 human check is image quality, focus and front+rear.

### 4.3 WAY-012: sensor baseline before any driver work

No kernel patch is justified yet. The next step is a baseline, which needs the phone or its vendor images:

1. On Android (or from a vendor image dump): `dumpsys sensorservice`, `/vendor/etc/sensors/sensors.txt` and the HAL JSON files. That names each chip and its bus.
2. Or: `strings` on the ADSP firmware for sensor part numbers.
3. Then decide: if a chip is on I2C, write an IIO driver; if it is only reachable through SSC, the card stays a port with a large scope and should be discussed with the owner.

## 5. Risks and rollback

**Flash (WAY-014)**

- The PM660L flash subtype may be unsupported; the driver then fails to probe. No boot risk.
- Wrong `led-sources` could light the front LED at rear current. Start with the front group and low brightness.
- The rear group can draw up to 2 A. Short tests only; record heat.
- `CONFIG_LEDS_QCOM_FLASH=m` as a module means a missing module in the rootfs only removes the feature, not the boot.
- Rollback: delete the DTS hunk and the three config lines, rebuild. No persistent state is changed.

**Camera (WAY-013)**

- The sensor drivers are from an open PR, not upstream. Pin the hashes and expect rebases.
- Shared rails between the front and rear 0 IMX376 can cause power sequencing conflicts when both stream.
- The CSID2/CSID3 mapping change affects all CSIDs; re-test the rear cameras after it.
- The VCM addresses are unverified; a wrong address only fails the VCM probe.
- CONFLICTS row 8: streaming at fixed CPU clocks is a heat source. DVFS is proven now, but keep the thermal check.
- Rollback: patches 0011/0012 are separate files in `kernel/`; remove them and rebuild. Keep the previous boot image and flash boot-only with the UUID-patched GPT image (PROGRESS.md:889-909) if the new boot does not come up.

**Sensors (WAY-012)**

- Nothing is flashed, so nothing can regress. The risk is wasted driver work on the wrong chip; the baseline is the mitigation.

## 6. Board card updates

These are proposed texts only. The cards are owned by another worker, so I did not edit them.

**WAY-012 (sensors)**

```
status: 00-backlog            # unchanged
summary: >
  Android uses Qualcomm SSC on the ADSP (CONFIG_SENSORS_SSC=y, sensor_def_qcomdev.conf);
  no I2C IIO nodes exist in the vendor Wayne DTS. Chip identities are unknown.
next_action: >
  Baseline first: dumpsys sensorservice / vendor sensor HAL configs or ADSP firmware strings,
  then decide IIO driver vs SSC port. No kernel patch before that.
```

**WAY-013 (camera)**

```
status: 01-ready              # unchanged; no fix applied in this report
summary: >
  CAMSS+CCI already enabled (0003) and bound on hardware; CONFIG_I2C_QCOM_CCI is already set
  (config-additions:36), so that card item is stale. Remaining: no IMX376/IMX486 driver, no
  sensor DT nodes/supplies. CAMSS fixes in sdm660-mainline PR #270 (head 7bc1c5ef08e3);
  sensor drivers + jasmine DT in PR #267 (head a8353824cfea).
next_action: >
  Import PR #270 then PR #267 as patches 0011/0012, add VIDEO_IMX376/486 + DW9768 to
  config-additions, build in CI, then device-test media topology and capture.
```

**WAY-014 (LED flash)**

```
status: 00-backlog            # unchanged
depends_on: []               # the flash patch does not need the camera sensor drivers
summary: >
  PM660L flash controller exists in mainline (pm660l.dtsi:73, leds-qcom-flash, pm660l-flash-led)
  but is disabled with no board nodes. Rear group = downstream flash0+flash1 (switch0);
  front group = flash2 (switch1). Flash/torch currents are board-tuned downstream.
next_action: >
  Add &pm660l_flash led-0 (led-sources <1 2>, label rear-flash) and led-1 (<3>, front-flash)
  to jasmine DTS plus LEDS_CLASS_FLASH/LEDS_QCOM_FLASH/V4L2_FLASH_LED_CLASS to config-additions;
  CI build; then human names the two LEDs.
```

## Appendix A - evidence locations

Downloaded to `/opt/data/cache/scratch/way013/`:

- PR #267 head sources: `drivers__media__i2c__imx376.c`, `drivers__media__i2c__imx486.c`, `Documentation__devicetree__bindings__media__i2c__sony,imx376.yaml`, `arch__arm64__boot__dts__qcom__sdm630.dtsi`, `pr267_jasmine.dts`
- PR #270 head sources: `pr270__drivers__media__platform__qcom__camss__camss-csiphy.c`, `...camss-ispif.c`
- Vendor tree: `vendor__longcheer__wayne__wayne-camera-sensor-mtp.dtsi`, `vendor__arch__arm__boot__dts__qcom__msm-pm660l.dtsi`, `vendor__longcheer__common__longcheer-pm660.dtsi`, `vendor_sdm660.dtsi`, `vendor_sdm660_defconfig`, `sensor_def_qcomdev.conf`, `vendor_leds-qpnp-flash-v2.c`
- Mainline: `leds-qcom-flash.c`, `led-class.c`, `qcom_spmi-flash-led.yaml`
- Local kernel source used for comparison: `/opt/data/cheip-os-work/t_45f80fdb/ksrc` (partial tree; `drivers/leds` is not present there, which is why the flash driver was fetched upstream)
