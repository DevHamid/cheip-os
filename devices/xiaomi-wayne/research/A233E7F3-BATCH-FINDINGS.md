# deleg_a233e7f3 batch findings (15 workers, devhamidrobot)

Landed 2026-12-27. Root causes, fixes, and status per card. The Mesa/Skia fix was
already in main; the havepkgs fix is a new branch; the touch patch from task 1 is
**rejected** (wrong mechanism, see below).

## Touch panel dead (t_9f310e3c / task 1 + task 8) — root cause, fix NOT yet landed

**Symptom:** `dd if=/dev/input/event3 bs=64 count=1` → 0 bytes; dmesg
`slot 14 out of range, ignoring`.

**Mechanism (from `drivers/input/touchscreen/novatek-nvt-ts.c`, base v7.2.15 tree):**
- `nvt_ts_irq()` line 15 reads `data->max_touches * NVT_TS_TOUCH_SIZE` bytes.
- line 19: `for (i = 0; i < data->max_touches; i++)`.
- line 25: `slot = touch[0] >> NVT_TS_TOUCH_SLOT_SHIFT` (byte0 >> 3).
- line 26: `if (slot < 1 || slot > data->max_touches)` → line 27 warns `slot %d out of range`, line 28 `continue` — **no `input_mt_sync_frame()`/`input_sync()` ever runs** for the frame.

**The `max_touches=0` hypothesis (task 1) is REJECTED.** If `max_touches` were 0,
the line-19 loop would never execute, so the "slot 14 out of range" message could
not appear. The dmesg proves `max_touches > 0`; the decode produced slot 14 and
`max_touches` was 10 (or below 14), so `slot > max_touches` fired. The task-1 patch
(`if (max_touches < 1) max_touches = 5;`) would make it WORSE (fewer slots), and it
was write-denied anyway (outside the safe root).

**Honest root cause (task 8):** the NT36672A firmware's record decode disagrees
with the driver's `byte0 >> 3` slot extraction (or the record size
`NVT_TS_TOUCH_SIZE` mis-aligns frames, or `max_touches` reads the wrong params
offset 0x09). Three sub-questions to validate **on device** (needs a raw frame
dump): (1) does `max_touches` read the wrong value from params offset 0x09,
(2) does the record size cause frame mis-alignment, (3) does the params read
layout differ from NT11205 (the driver was written for NT11205, reused for
NT36672A). **Landing a kernel patch now would be guessing — the frame dump must
pin the format first.**

## Shell text garbled (t_aeb81065) + Settings/Store garbled (t_a12b67f9) — FIXED

Root cause (both): Adreno 512 2D blitter silently drops `CP_BLIT(BLIT_OP_COPY)`
at `fd5_blitter.c` (`emit_blit_buffer()`/`emit_blit()`). Fix = Mesa MR 45483
commit 3/3: `CP_BLIT_0_OP(BLIT_OP_COPY)` → `CP_BLIT_0_OP(BLIT_OP_SCALE)`.
Already packaged: Mesa 26.3.3-r100 + `mesa-mr45483.patch` in
`devices/xiaomi-wayne/pmaports/mesa/`; renderer default reverted to Skia OpenGL
in `shell.env` (commit `e041e525`); FemtoVG remains fallback. MR measured a512
0/20 → 20/20 identity-blit success. **No action — already in main.**

## Android apps will not start (t_c479cb50) — FIXED, branch pushed

Root cause: `system/cheip-helper` `havepkgs` answered "no apps" when the durable
tree was empty even though packages were in Waydroid's SESSION tree (two-tree
bug). The app-start gate `ctl_wl.rs:233` (`!helper havepkgs`) aborted launching.
79c20c3f added a diagnostic warning but still exited 1.
**Fix:** `exit 0` in the session-tree branch (packages exist → success); `exit 1`
only when both trees are truly empty. Branch `fix/wayne-havepkgs-two-tree-t_c479cb50`.

## Touch input lag (t_e692c436) — hypothesis, needs gate located

Root cause (proposed): the GPU retry gate checks only
`/sys/module/msm/parameters/vram_overflow` (absent on wayne mainline), so a
SwiftShader (CPU) fallback never recovers to the GPU; the CPU renderer starves
the libinput thread → 20-344 ms lag. PROGRESS.md:736 confirms CPU rendering
starves the input thread. Fix (proposed): gate on `/dev/dri/renderD128` presence
instead. **Not landed as code** — the exact retry gate is not cleanly located
(the `ctl_wl.rs:1060` vram_overflow match is the freeze guard, which task 6
proved is a correct no-op on wayne via `Err(_) => return`). Needs the gate found
+ verified on device before patching.

## Freeze guard vs app crash (t_916cae49) — NOT the guard

`gpu_pressure_free()` at `shell/src/ctl_wl.rs:1060-1064` correctly disables the
guard on wayne: `Err(_) => return` (vram_overflow absent = "no fixed carveout to
run out of", so nothing to guard). **No code change needed.** If t_916cae49 is an
app crash, it's independent of the freeze guard.

## Bluetooth (t_28250a59) — FAILS, root cause = incoherent boot/rootfs

`hci0` exists + firmware init OK, but every HCI socket open oopses the kernel
(rc=139, `bt_sock_alloc+0x90`), bricking bluetoothctl. Root cause: boot kernel
from run 51677927038 + 22-Dec rootfs modules = mismatched `bt_sock_alloc`
structure views. Fix: flash a coherent boot+rootfs pair from run 51677927038 (or
install `/lib/modules` from that run + reboot).

## On-device test plans

Landed separately in `TEST-PLANS-ONDEVICE.md` (venus decode, modem control-plane,
GPS, deep-sleep, BT, deploy-shell, input-latency, single-variable experiments).
