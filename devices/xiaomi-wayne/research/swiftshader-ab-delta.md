# swiftshader-container A/B — input lag delta report (LIVE-PENDING)

**Task:** t_faed7385 — "stop swiftshader container and measure input lag"  
**Parent baseline:** t_794a7e88 (cheip OS phone, kernel 7.2.15-sdm660, shell PID 3906)  
**Status:** offline half delivered; live half blocked — see **Unblock condition** below.  
**Artifacts:** `input-lag-container-ab.sh` (on-device probe, verified offline), `run-input-lag-container-ab.sh` (PC-side runner)

## Acceptance criteria (template — live numbers not yet captured)

| metric | before (container running) | after (container stopped) | delta | result line |
|---|---|---|---|---|
| worst-case input lag (ms) | **332** (baseline) | LIVE-PENDING | ? | `lag_max_ms=` |
| steady-state input lag (ms) | 27–29 | LIVE-PENDING | ? | `lag_min_ms=` / `lag_avg_ms=` |
| frame time steady (ms) | 16.67 (60 Hz fixed) | LIVE-PENDING | ? | `frame_fixed_hz=` / perf `frame_avg_ms=` |
| worst frame time (ms) | not observable (no instrumentation) | LIVE-PENDING | ? | perf `frame_max_ms=` |

Conclusion field: LIVE-PENDING.

## Baseline (parent task t_794a7e88, captured on device)

- Worst-case input lag: **332 ms**; steady-state 27–29 ms (floor ~28 ms); `fps: fixed 60 (panel 60 Hz)` → frame time 16.67 ms.
- Idle CPU: system 96% idle; `touch-watch` ~5%, shell threads 3–7%, no scheduling starvation.
- Renderer: FemtoVG OpenGL (GPU) active; `SLINT_DEBUG_PERFORMANCE` overlay NOT emitted by shipped 0.6.42 shell (env reverted, system pristine).
- No Waydroid container on that boot (`waydroid status: not initialized`, no `/var/lib/waydroid/images/`), so **worst-case lag reproduced with no container at all**.
- libinput `lagging behind by Nms` lines on `event3 - nt36672a-ts`; log carries no timestamps; libinput rate-limits its own warnings to 5 per 60 min per client — log says `WARNING: log rate limit exceeded (5 msgs per 60min)`.

## Offline evidence: the test variable is already neutralized

1. **SwiftShader is already off.** 2026-12-22 (live, serial 884402d, kernel 7.2.15-sdm660, cards t_c7ea1a70 + the 2026-12-24 13:05 feature probe): `dumpsys SurfaceFlinger | grep -m1 GLES:` → `GLES: freedreno, FD512, OpenGL ES 3.1 Mesa 26.0.8` — no SwiftShader string. Waydroid props `ro.hardware.gralloc=gbm`, `ro.hardware.egl=mesa` are durable in `waydroid_base.prop`/`waydroid.cfg`/generated `waydroid.prop` (repo `waydroid-wayne.sh` pkgrel 10, commit 947444f). The CPU renderer returns only if `/var/lib/cheip/android-soft` exists (gate in `system/cheip-helper android start`, retained from 0.6.13).
2. **Container idles FROZEN.** `suspend_action = freeze` in `waydroid.cfg`; the 2026-12-24 probe shows the session staying RUNNING while the container goes FROZEN — zero CPU when Android is idle.
3. **Container is deprioritized vs the shell.** `cheip-helper android start` renices `lxc-start`/container to nice 8 and sets `oom_score_adj=600` so Android goes first under memory pressure.
4. **Input lag is not CPU starvation.** `INPUT-LAG-DIAGNOSTICS.md`: ftrace of the shell main thread shows wake→run max 0.24 ms, p99 0.11 ms; the thread is always runnable instantly. The event loop is the render thread (`calloop_backend.rs run_event_loop`: timers → render + present → dispatch libinput), so a touch waits the rest of the current frame plus the next loop iteration — exactly what libinput reports as "event processing lagging behind by Nms". DPU `recover_worker 05010200` wedging (cheip-shell named as offender) causes the 300–1300 ms spikes, renderer-independent.

**Expected result:** stopping the container will not reduce the 332 ms worst case (baseline had no container) and should not move the ~28 ms steady floor materially (container frozen, nice 8, already GPU). The residual measurable question is only the floor under an *active* Android app — which requires a running container and an app visible (not possible on the boot where the baseline was taken, per t_794a7e88).

## Measurement method (probe: input-lag-container-ab.sh)

Runs on the phone as root via `wayne-connect.sh ssh` (PC hop 100.86.22.114 → cheip@172.16.42.1). Refuses to run unless `cheip-helper` exists and `uname -r` is 7.x — never targets the OpenWrt unit at 192.168.1.1.

Arms: `as-found` | `stopped` (`cheip-helper android stop` → `rc-service waydroid-container stop`) | `swiftshader` (touch `/var/lib/cheip/android-soft`, restart container, forces the CPU renderer) | `restore` (removes the gate file, restarts container, verifies renderer is not SwiftShader).

Per arm:
1. record `LOG=/var/log/cheip-shell.log` byte offset; restart `cheip-shell` (new libinput client → fresh 5-line/60-min warning window; offset separates this arm's lines from the previous arm's).
2. wait for `fps: fixed` line; drive touch for `$SECS` s — headless if a `cheip-drive-touch` uinput device exists (`/sys/class/input/event*/device/name`), else manual taps on the panel.
3. capture `top -H -b -n 2` per-thread CPU (busybox `ps` has no tid/pcpu on this board).
4. parse this arm's segment of the log: libinput lag count/max/min/avg, perf counter lines (`frame avg/max ms`, `input lag max ms`) if an instrumented shell is deployed, `fps: fixed` → frame budget, renderer line, libinput rate-limit hits.

Every arm prints machine-readable `KEY=VALUE` lines (`lag_max_ms=`, `frame_avg_ms=`, `cpu_*_max_pct=`, `system_idle_pct=`, `container_before/after=`, `gate_file_*`, `android_gles=`) so the delta is computed from output.

Restore is enforced at the end of every run; `restore` verifies `RESTORE=ok gate file gone` and Android renderer not SwiftShader before exiting.

## Unblock condition

The handset (serial `deadbeef001155`, iProduct "Wayne M5") is reachable on the PC hop's USB but booted into **ImmortalWrt 25.12.1** at 192.168.1.1 (`adb devices` empty; `enxcef32c0d6244`/`cdc_ether`, `192.168.1.1` REACHABLE in ARP). There is **no** `172.16.42.x` interface and port 22 on 172.16.42.1 is closed — the Cheip OS (postmarketOS) rootfs is not running. Live measurements require the owner to boot the Cheip OS image (USB gadget brings up `cheip@172.16.42.1`, password 147147 via SSH_ASKPASS). The tooling guardrail forbids treating 192.168.1.1 as a target, so I will not flash/reboot it from here.

Once reachable:
1. `wayne-connect.sh status` → confirm serial 884402d / product wayne.
2. `psh.sh "sh /tmp/input-lag-container-ab.sh as-found 10"` (staged first by `run-input-lag-container-ab.sh`).
3. `psh.sh "sh /tmp/input-lag-container-ab.sh stopped 10"`.
4. `psh.sh "sh /tmp/input-lag-container-ab.sh restore"`.
5. Combine the two KEY=VALUE blocks into this table; replace LIVE-PENDING cells; conclusion per the decision rule above.

No device state was changed in this run; nothing was written to the phone.
