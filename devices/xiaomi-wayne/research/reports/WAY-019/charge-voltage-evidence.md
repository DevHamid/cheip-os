# WAY-019 - Mi 6X charge voltage limit: evidence

- Worker: fix worker (subagent) / 2026-12-18
- Level: L3 (battery safety). **No limit was changed and no code was touched.**
  This file is evidence and one recommendation only.
- Question: the inherited jasmine profile makes the charger write a 4.4 V
  float voltage at probe. Is 4.4 V the designed limit of the Mi 6X battery,
  or an unsafe carry-over from another device?
- Method: source-only. Read the mainline fork at tag `v7.2.15-sdm660`, the
  Xiaomi downstream tree at `11-EAS`, the mainline charger driver, and public
  BN36 battery listings. The phone is unreachable, so no measurement was
  possible.

---

## 1. Where the 4.4 V comes from in our image

Our wayne board file includes jasmine:

- `devices/xiaomi-wayne/kernel/0001-arm64-dts-qcom-Add-Xiaomi-Mi-6X-wayne.patch:44`
  -> `#include "sdm660-xiaomi-jasmine.dts"` (only `:46-49` overrides model and
  compatible, `:51-57` sound and Wi-Fi).
- `arch/arm64/boot/dts/qcom/sdm660-xiaomi-jasmine.dts:50`
  -> `voltage-max-design-microvolt = <4400000>;` in `battery: battery`
  (`compatible = "simple-battery"`, `:45-51`).
- `arch/arm64/boot/dts/qcom/sdm660-xiaomi-jasmine.dts:251-255`
  -> `&pm660_charger { monitored-battery = <&battery>; status = "okay"; };`.
- `drivers/power/supply/qcom_smbx.c:1038-1047` reads
  `CONSTANT_CHARGE_VOLTAGE_MAX` first, else `VOLTAGE_MAX_DESIGN`;
  `:1050-1054` accepts anything in 3.4875-4.92 V
  (`:355-357`); `:1057-1063` writes `FLOAT_VOLTAGE_CFG`.
  So 4.4 V is programmed into the SMB2 CV register at probe.

## 2. Independent sources

### (a) Xiaomi downstream device tree (wayne, Android 11-EAS)

Repo: `github.com/xiaomi-sdm660/android_kernel_xiaomi_sdm660`, branch `11-EAS`.
Local copies of the fetched files: `/opt/data/cache/scratch/way019/`.

- `arch/arm/boot/dts/qcom/xiaomi/longcheer/wayne/wayne-common-base.dtsi:34-42`
  (`&pm660_charger`):
  - `:35` `qcom,usb-icl-ua = <2900000>;`
  - `:38` `qcom,fcc-max-ua = <2900000>;`
  - `:39` `qcom,fv-max-uv  = <4400000>;`  <- the float voltage, 4.4 V
- `.../wayne-common-base.dtsi:44-46` (`&pm660_fg`):
  - `:45` `qcom,fg-recharge-voltage = <4340>;`  <- recharge at 4.34 V
- `.../wayne-common-base.dtsi:79-83` includes the three BN36 battery
  profiles (`l8866sun`, `l8866cos`, `l8866default`).
- `arch/arm/boot/dts/qcom/xiaomi/longcheer/common/longcheer-pm660.dtsi`:
  - `:50-52` `&pm660_charger { qcom,sw-jeita-enable; };`
  - `:55` `qcom,fg-cutoff-voltage = <3400>;`
  - `:56` `qcom,fg-chg-term-current = <200>;` (mA)
  - `:57` `qcom,fg-sys-term-current = <300>;`
  - `:58` `qcom,fg-jeita-thresholds = <0 15 45 60>;` (C)
  - `:59` `qcom,fg-jeita-hyst-temp = <0>;`
- Battery profiles, all three cell vendors:
  - `.../wayne/fg-gen3-batterydata-l8866default-3000mah.dtsi:4-11`
    (`/* #3296509_Longcheer_BN36atl_3000mAh... */`):
    `:5` `qcom,max-voltage-uv = <4400000>;`,
    `:6` `qcom,fastchg-current-ma = <2900>;`,
    `:7` `qcom,fg-cc-cv-threshold-mv = <4390>;`,
    `:8` `qcom,nom-batt-capacity-mah = <3000>;`,
    `:11` `qcom,battery-full-design = <3010>;`
  - `.../fg-gen3-batterydata-l8866sun-3000mah.dtsi:5` and
    `.../fg-gen3-batterydata-l8866cos-3000mah.dtsi:5`
    -> `qcom,max-voltage-uv = <4400000>;` (same 4.4 V).
    `:11` in both -> `qcom,battery-full-design = <3010>;`

### (b) Mainline fork, `sdm660-mainline/linux` at `v7.2.15-sdm660`

There is no upstream wayne DTS at this tag; wayne is our patch (section 1).

- `arch/arm64/boot/dts/qcom/sdm660-xiaomi-jasmine.dts:45-51`:
  - `:48` `charge-full-design-microamp-hours = <3000000>;`
  - `:49` `voltage-min-design-microvolt = <3400000>;`
  - `:50` `voltage-max-design-microvolt = <4400000>;`
- `:251-255` enables the charger with `monitored-battery`;
  `:257-262` enables the gauge with `monitored-battery` and `power-supplies`.
- No JEITA ranges are described in the mainline DT. `qcom_smbx.c:87-92`
  only defines the JEITA register bits; the driver never writes
  `JEITA_EN_CFG` (no other reference in the file).
- Recharge is decided by the hardware: `qcom_smbx.c:815-821` selects
  VBAT-based auto-recharge; no recharge voltage is set from DT.

### (c) Battery model and public spec

- The downstream profiles name the pack `BN36` (`...l8866default...dtsi:4`,
  "Longcheer_BN36atl"), shared by Mi A2 and Mi 6X.
- Public BN36 listings agree on 3010 mAh (2910 mAh rated), Li-ion polymer,
  nominal 3.85 V, **charge voltage limit 4.4 V**:
  - https://mtstarindia.com/product/mi-bn36-battery-for-xiaomi-mi-a2-mi-6x-3010mah/
    ("Charge voltage limit: 4.4V", "Nominal voltage: 3.85V")
  - https://witrigs.com/products/oem-battery-for-xiaomi-mi-a2
    ("Charging Voltage Limit: 4.4VDC")
  - https://manuals.plus/ae/1005007354155097 (UVR BN36 manual:
    "Charging Voltage Limit: 4.40VDC", "Rated Voltage: 3.85VDC")
  - GSMArena lists the phone battery as Li-Po 3000 mAh
    (https://www.gsmarena.com/xiaomi_mi_a2_(mi_6x)-9140.php).
  These are commercial sources, not a Xiaomi datasheet, so they are the
  weakest of the three source classes; they agree with the downstream data.

## 3. Every limit found

All voltages in mV. "Mainline wayne" means jasmine inherited through our 0001
patch.

| limit | mainline wayne | Xiaomi downstream wayne | BN36 spec / profile | assessment |
|---|---|---|---|---|
| Float / CV charge voltage | 4400 (`sdm660-xiaomi-jasmine.dts:50` -> `qcom_smbx.c:1038-1063`) | 4400 (`wayne-common-base.dtsi:39`; `batterydata-*:5`) | 4400 | **all agree** |
| CV taper threshold | not set (driver/hw default) | 4390 (`batterydata-*:7`) | - | downstream only |
| Charge termination current | not set (hardware `I_TERM`) | 200 mA (`longcheer-pm660.dtsi:56`) | - | downstream only |
| Recharge voltage | not set; VBAT auto-recharge (`qcom_smbx.c:815-821`) | 4340 (`wayne-common-base.dtsi:45`) | - | downstream only |
| Cut-off / min design voltage | 3400 (`sdm660-xiaomi-jasmine.dts:49`) | 3400 (`longcheer-pm660.dtsi:55`) | - | **all agree** |
| Fast-charge current | not set in DT (driver defaults) | 2900 mA (`wayne-common-base.dtsi:38`, `batterydata-*:6`) | - | downstream only |
| USB input current limit | 1500 mA DCP default (`qcom_smbx.c:348-350`) | 2900 mA (`wayne-common-base.dtsi:35`) | - | differs |
| JEITA thresholds | none in DT; driver does not program JEITA (`qcom_smbx.c:87-92`) | SW JEITA on; FG thresholds 0/15/45/60 C (`longcheer-pm660.dtsi:50-52`, `:58`) | - | **downstream only - gap** |
| Design capacity | 3000 mAh (`sdm660-xiaomi-jasmine.dts:48`) | 3010 mAh (`batterydata-*:11`) | 3010 mAh | minor |

Note: the downstream battery profiles carry `qcom,battery-full-design = 3010`,
but the mainline gauge `pmi8998_fg.c` never calls
`power_supply_get_battery_info()` and exposes no `CHARGE_FULL_DESIGN`
(`pmi8998_fg.c:305-316`). That is why `battery.health` will WARN; it is a
driver gap, not evidence about the voltage limit.

## 4. Verdict

**4.4 V is the designed limit of the Mi 6X, not an unsafe carry-over.**

Reasons, strongest first:

1. Xiaomi's own wayne device tree sets both the charger float voltage
   (`qcom,fv-max-uv = 4400000`, `wayne-common-base.dtsi:39`) and the battery
   profile maximum (`qcom,max-voltage-uv = 4400000`,
   `fg-gen3-batterydata-l8866default-3000mah.dtsi:5`) to 4.4 V.
2. All three BN36 cell-vendor profiles (ATL, Coslight, Sunwoda) independently
   use 4.4 V, so it is a property of the pack, not of one charger config.
3. The BN36 is a 3.85 V nominal Li-ion polymer pack; 4.4 V is its published
   charge limit. 4.4 V CV is the normal cut-off for a 3.85 V cell.
4. Mi 6X and Mi A2 are the same hardware with the same BN36 battery, so
   inheriting jasmine's 4.4 V for this property is correct.

The value is also well inside what the SMB2 hardware accepts (3.4875-4.92 V,
`qcom_smbx.c:355-357`), so the driver will not refuse it.

## 5. Recommendation

**Keep 4400000 uV (4.4 V). Do not change any limit.** No measurement is
needed to justify the CV value; the vendor tree and the pack spec agree.

Secondary, not part of this recommendation and still L3: mainline does not
program JEITA at all and does not set a charge-termination current
(`qcom_smbx.c:87-92`, section 3). The 4.4 V CV is correct, but unattended
charging is still not covered by a temperature-dependent limit. That is a
separate follow-up before any long charging test, not a reason to lower 4.4 V.

## 6. What would change this answer

Only a physical pack marking or a Xiaomi datasheet saying otherwise, or a
measured CV of something other than 4.4 V on a stock device. Nothing in the
sources read here contradicts 4.4 V.
