# Touch-panel regression root cause — slot 14 out of range (2026-12-27)

## Symptom
- Touch panel is NOT mis-mapped: input device declared correctly (MT-B, slot + X/Y + tracking, PROP_DIRECT).
- The panel IS interrupting: ~4 interrupts/second, 666 → 2092 over six minutes.
- **Nothing reaches userspace**: a root `dd of=/dev/input/event3` for six minutes gave **0 bytes**.

## Smoking gun (current-boot dmesg)
```
[   2.151585] novatek-nvt-ts 0-0001: probing in follower mode
[   2.151604] novatek-nvt-ts 0-0001: on_novatek_panel_prepared
[   2.259745] input: nt36672a-ts as /devices/platform/soc@0/c175000.i2c/i2c-0/0-0001/input/input3
[  55.417225] novatek-nvt-ts 0-0001: slot 14 out of range, ignoring
```
(Evidence: `devices/xiaomi-wayne/research/parity/run1/dmesg.txt` line 731; `triage/2026-12-24-raw-status-page.txt` line 1116.)

## Root cause
`drivers/input/touchscreen/novatek-nvt-ts.c`, `nvt_ts_irq()`:

```c
slot = touch[0] >> NVT_TS_TOUCH_SLOT_SHIFT;        /* >> 3 */
if (slot < 1 || slot > data->max_touches) {
    dev_warn(dev, "slot %d out of range, ignoring\n", slot);
    continue;                                       /* <-- DROPS the touch */
}
```

`byte0 >> 3` decodes to `slot 14` for the NT36672A frame, which is `> data->max_touches` (NVT_TS_MAX_TOUCHES = 10). So the IRQ handler reads every frame, rejects it, and **never calls `input_mt_sync_frame()`/`input_sync()`** — the panel interrupts, the driver acknowledges, but no event reaches userspace. Exactly matches the 0-byte symptom.

## Why it's not a simple format swap
The NT36xxx-family driver (xiaomi-sky `kernel/0004-input-nt36xxx-spi-touchscreen.patch`) uses the **same** `input_id = point[ppos + 0] >> 3` decode, and handles NT36672A_IC. So the `>>3` slot decode is correct for the family — the problem is **what `byte0` contains for the wayne NT36672A frame**, and/or what `data->max_touches` reads from the params (offset 0x09 at `NVT_TS_PARAMETERS_START` 0x78).

Open sub-questions for the fix (offline analysis, on-device confirmation on next build):
1. **max_touches**: does the NT36672A params block report 10 (NVT_TS_MAX_TOUCHES) while the firmware addresses slots 0–15 (16 slots)? If so, `slot 14` is a legal contact and the cap is wrong.
2. **Record size**: the driver reads `max_touches * NVT_TS_TOUCH_SIZE` (6 bytes each). If the NT36672A record is a different size, the frame mis-aligns and `byte0` decodes to garbage (14).
3. **Coordinate scale**: the nt36xxx driver notes Xiaomi firmware reports 16-bit coords at 10× resolution (`NVT_SUPER_RESOLUTION_N` 10) and divides by 10. The nvt-ts driver does NOT divide — the coordinates are 10× too large, but that alone would not cause slot-14 drops.
4. **Params read**: `nvt_ts_read_data(client, NVT_TS_PARAMETERS_START, buf, NVT_TS_PARAMS_SIZE)` — if the NT36672A params layout differs from NT11205, `max_touches` (offset 0x09) may read the wrong value.

## Candidate fix (to be validated by the hotfix worker)
Make the slot bound respect the actual frame/slot encoding for NT36672A — either raise the accepted slot range to the firmware's real slot count, or correct the params/record decode so `byte0 >> 3` and `max_touches` agree. The touch worker (deleg_4fcfb39f task-0) is producing the exact kernel patch.

## Test (next build)
After the fix: boot, confirm `dmesg | grep -E 'novatek-nvt-ts.*(slot|input)'` shows no "out of range", then `dd if=/dev/input/event3 bs=64 count=1` returns data on a touch, and the shell responds to taps.
