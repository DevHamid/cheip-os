# Razer Phone 2 (aura)

Host-side development only. The first milestone is an observable mainline
kernel boot into a RAM-only postmarketOS console. No hardware feature has
been validated under Cheip OS. The folder name is provisional.

## Install

There is no installable image. Do not flash the prototype DTB. Fastboot USB
enumeration failed on the development phone even though recovery ADB worked.
Establish a repeatable temporary boot and recovery path before on-device tests.

## Reproduce the board checks

Use Python 3, cpp and the device-tree-compiler tools. From this directory run

```sh
./check.sh "$LINUX/arch/arm64/boot/dts/qcom" "$LINUX/include"
python3 probe_dtbo.py /path/to/aura/dtbo.img
AURA_DTBO=/path/to/aura/dtbo.img python3 -B -m unittest
```

The check compiles a temporary DTB and validates the board identity.
The probe reads the [LineageOS aura](https://download.lineageos.org/devices/aura/builds)
22.2 nightly from 2026-12-11. It expects that build's overlay layout.
A newer build may reorder fragments. Keep images outside this repository.

| RC2 revision | FIH ID | Touch bus | IRQ / reset / power GPIOs |
| --- | --- | --- | --- |
| MP | 2 5 0 | SE14, address 0x20 | 31 / 32 / 44 |
| PVT | 2 4 0 | SE14, address 0x20 | 31 / 32 / 44 |

The Android base tree maps qupv3_se14_i2c to 0xa98000, which matches
mainline i2c14. Both overlays describe Synaptics DSX. They also include
NT36830 dual-DSI panel configurations. Confirm the active panel and board
revision from the running device before choosing timings or power sequences.

## Next hardware work

1. Compare live reserved-memory ranges and PMIC rails against sdm845.dtsi.
   Confirm the bootloader's DT selection and whether it applies vendor overlays.
2. Establish an early logging path and USB peripheral mode with storage
   disabled. Check the Type-C controller and redriver wiring first.
3. Validate the touch controller protocol, power rails and GPIO polarity.
   Bring up DRM/KMS at a conservative panel-supported refresh rate.
4. Test the [Cheip OS porting sequence](../../docs/PORTING.md) after the
   postmarketOS console boots reliably. Record each hardware result separately.
