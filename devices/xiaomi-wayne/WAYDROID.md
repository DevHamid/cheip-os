# Android apps on the Mi 6X (Waydroid)

This is the wayne-specific page. The repo-wide design notes live in
[`docs/waydroid-sandboxed-play.md`](../../docs/waydroid-sandboxed-play.md) and the
step-by-step owner guide in [`docs/waydroid-play-user-guide.md`](../../docs/waydroid-play-user-guide.md);
what follows is only what is true on *this* phone.

## Where it stands on this device

| item | state |
|---|---|
| `waydroid` package | installed, **1.6.3** (`/usr/sbin/waydroid`) |
| container state | **boots**: stock arm64 LineageOS 20.0 images in `/var/lib/waydroid/images`, `sys.boot_completed=1` in ~50 s, launcher running, `com.android.settings` launches (`topResumedActivity`) |
| renderer | **GPU** — `ro.hardware.egl=mesa`, `ro.hardware.gralloc=gbm`, `minigbm_gbm_mesa` (`freedreno, FD512, Mesa 26.0.8`) |
| `/data` | the **48 GB userdata partition** (`mmcblk1p64`), mounted on the host at `/var/lib/waydroid/userdata` and bound into the container as `/data`; `/data/media/0` exists (media_rw) |
| kernel prerequisites | present and verified (below) |
| system image | stock `lineage-20.0-20260927-VANILLA` (hash-verified); the sandboxed-Play build `waydroid-sandbox-1` is separate |
| container ever booted on wayne | **yes, 2026-12-22** — see "What it took to boot" |
| Play Store sign-in | not possible yet — needs the GmsCore compatibility layer, which does not exist |
| storage headroom | apps live on the 48 GB `/data`, not on the 5.6 GB rootfs |

## What it took to boot (2026-12-22, measured)

Five things, in this order (all applied by
`pmaports/device-xiaomi-wayne/waydroid-wayne.sh`, run at boot by
`/etc/local.d/waydroid-wayne.start`):

1. **`cgroup:ro` → `cgroup:mixed`.** The live
   `/var/lib/waydroid/lxc/waydroid/config` (from the package's
   `/usr/lib/waydroid/data/configs/config_base`) mounted the container's
   `/sys/fs/cgroup` read-only, so Android init failed every
   `createProcessGroup` with `Read-only file system`. The template is shipped by
   the waydroid package, not by this repo: edit both files on the device.
2. **Start the session detached.** A `waydroid session start` launched from an
   SSH command dies with that command and takes the container with it
   (`setsid waydroid session start </dev/null` as `cheip`, with
   `XDG_RUNTIME_DIR=/run/user/10000`, `DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/10000/bus`,
   `WAYLAND_DISPLAY=wayland-1`).
3. **The shell's graphics-memory guard.** 45 s after `sys.boot_completed=1` the
   shell logged `android: graphics memory down to 0 MB, Android shut down`. The
   carveout defaults to 64 MB while mainline msm reports the whole CMA-backed
   working set (`Resident: 72 objects, 73625600 bytes` at idle), and the guard
   that suppresses the shutdown only fires when
   `/sys/module/msm/parameters/vram_overflow` exists — it does not on this kernel.
   Fixed in `shell/src/ctl_wl.rs` (PR #1). Until an image carries it,
   `/etc/local.d/waydroid-vram.start` writes `1024` to `/run/cheip-vram`, the
   knob the same function reads.
4. **`/proc/cmdline` must not say `androidboot.mode=charger`.** The bootloader
   appended `androidboot.mode=charger` to the kernel command line on the
   16:26 boot; a container sees the host `/proc/cmdline`, so Android init inside
   it set `ro.bootmode=charger` and queued only the `charger` trigger instead of
   `late-init`. `late-init` is what fires `early-fs`/`fs`/`post-fs`/`post-fs-data`/`boot`,
   so zygote and everything after never started and init sat in `epoll_wait`
   forever (last log line: `init: processing action (charger) from (/system/etc/init/hw/init.rc:1183)`).
   Fixed by bind-mounting `/var/lib/waydroid/cmdline` (host `/proc/cmdline`
   with `androidboot.mode=charger` replaced by `androidboot.mode=normal`) over
   `proc/cmdline` in the container. It must be a **read-write** bind: init's
   first stage does `chmod("/proc/cmdline", 0440)` and aborts the boot
   (`init: chmod("/proc/cmdline", 0440) failed Read-only file system`,
   `init: Init encountered errors starting first stage, aborting`,
   `init: InitFatalReboot: signal 6`) if the file is read-only.
5. **`/data` must be mounted somewhere waydroid does not unmount.** Waydroid's
   `container stop` calls `umount_all(args, tools.config.defaults["data"])`
   ("Backwards compatibility", `tools/actions/container_manager.py`), where
   `defaults["data"] = defaults["work"] + "/data"` = `/var/lib/waydroid/data`,
   and silently unmounts anything mounted there (kernel log:
   `EXT4-fs (mmcblk1p64): unmounting filesystem`). The 48 GB userdata
   partition is therefore mounted at `/var/lib/waydroid/userdata` (fstab entry)
   and bound into the container as `data` with
   `lxc.mount.entry = /var/lib/waydroid/userdata data none bind,create=dir 0 0`,
   written to both the live config and `config_base` (the live config is only
   updated by `waydroid upgrade`/init, not on every container start).

Also needed for the Home screen to work: `/data/media/0` (Android's internal
storage root) must exist — Waydroid formats `/data` but never creates it; PR #13
creates it with owner `media_rw` (1023:1023) and mode 2775.

Measured after all five: `waydroid status` → Session RUNNING, Container RUNNING,
IP `192.168.240.112`; inside the container `df -h /data` →
`/dev/mmcblk1p64 48G 21M 48G 1%`; `sys.boot_completed=1`; `screencap` of the
launcher is a normal Android 13 home screen (wallpaper, clock widget, dock,
status bar); `am start -n com.android.settings/.Settings` makes it
`topResumedActivity`.

Open issue: one `com.android.systemui` crash at boot (`AppOpsControllerImpl`
NullPointerException, pid 592) followed by a restart; systemui comes back and
the launcher renders. `com.android.systemui` had an ANR dialog while the launcher
is focused — the display/present path, not the container.

## Kernel prerequisites (measured on the phone, 2026-12-21)

Read from the running system, serial `884402d`, kernel `7.2.15-sdm660`
`#3-xiaomi-wayne`:

```
CONFIG_ANDROID_BINDER_IPC=y
CONFIG_ANDROID_BINDER_DEVICES="binder,hwbinder,vndbinder"
CONFIG_PSI=y            /proc/pressure has cpu, io, irq, memory
CONFIG_MEMCG=y
CONFIG_CGROUP_BPF=y
/dev/binder             crw------- root root 10,257
```

So nothing has to be added to the kernel for the container to start; the binder
device, PSI and memcg accounting are all there. If a container later fails to
start, the cause is userspace/configuration, not a missing kernel option.

## Which image, and where it comes from

- **Vendor** image stays upstream: `ota.waydro.id`.
- **System** image comes from this repo's own release `waydroid-sandbox-1`
  (published 2026-12-20T15:32:53Z):
  - `lineage-20.0-20260927-CHEIP-waydroid_arm64-system.zip`, 973 728 033 bytes
  - `VANILLA.json`, the channel file the setup helper reads (sha256 id, size,
    asset URL)
- Built by [`.github/workflows/waydroid-sandbox-image.yml`](../../.github/workflows/waydroid-sandbox-image.yml)
  (first successful run `50643788096`). The helper in this port already
  downloads the system image from that JSON; the vendor side is untouched.

The older trap is still worth knowing: the upstream setup helper picks the
**oldest** entry of the OTA list (`response[-1]`), which is why a fresh
`waydroid init` on a stock channel gives LineageOS 17.1 / Android 10 instead of
the Android 13 the channel publishes. Pointing the helper at our own
`VANILLA.json` is the way around it without patching the helper.

## Why Play cannot be switched on yet (checked 2026-12-21)

The compatibility layer is framework code, not an APK. GrapheneOS's current
source exposes only the `17` and `17-qpr2` branches for
`platform_packages_apps_GmsCompat`, `platform_bionic` and `platform_libcore`
(verified through the GitHub API), while Waydroid's arm64 image is LineageOS 20 /
Android 13, and `waydroid/android_vendor_waydroid` has no `lineage-24` branch.
So there is no maintained GrapheneOS lane for the Android version the container
actually runs, and the only Android-13 material is a 2023 snapshot that would
have to be forward-ported.

Full inventory, CI plan, and the list of things that stay impossible
(Play Integrity, hardware attestation) are in
[`docs/waydroid-gmscompat-feasibility.md`](../../docs/waydroid-gmscompat-feasibility.md).
That document is a plan, not a result - nothing has been built.

## Two placements, and what they do not buy

The sandboxed-Play plan has two ways to put the Play services app on the system
image: `user-app` (the GrapheneOS model) and `system-app`. Both are a system app
with the same non-privileged permission set, and neither writes
`privapp-permissions`. **Placement is not compatibility** — the compatibility
layer is framework code, so the image is the delivery vehicle with the right
privilege shape, not a working Play stack. Details and the go/no-go gate:
`docs/waydroid-sandboxed-play.md` §5.

## Starting Android in parallel with the shell ("Ready at start")

Android's cold boot on this SoC is about **98 s** from `lxc-start` to
`system_server` (measured on the phone, 2026-12-24). "Ready at start"
(Settings ▸ Android apps, `/var/lib/cheip/android-warm`, off by default) runs
that boot **while the user is on the home screen**, so the first app tapped
opens in seconds instead of starting the boot from zero.

The start point is the shell's **first presented frame + 4 s**, not a fixed
delay: the interface has the machine to itself until it has something on the
screen, then Android starts behind it. A 60 s fallback keeps the feature alive
if the first-frame signal never arrives. The 8-minute stop guard is unchanged
(a container left booting in a loop kept the CPU busy all night once).

Android runs *below* the shell, not beside it:

- container cgroup `cpu.weight` **40** against the shell's **100**
  (`/sys/fs/cgroup/openrc/lxc.payload.waydroid/cpu.weight`; the `android start`
  watcher writes it only when the file is writable, so a different cgroup
  layout on another install costs nothing);
- `lxc-start` re-niced to 8 and `oom_score_adj` 600, applied by a watcher that
  waits for the process to exist (the previous loop ran before `lxc-start`
  existed and hit nothing);
- no `lxc-attach` in the polling path at all — boot is read from our own
  `/proc` (`crate::system::android_booted()`).

### The three gates, and why they answer from the disk

Every one of these used to be answered by `lxc-attach` into the container, and
after a reboot the container is **stopped** — so the answers were "no apps" and
"not booted" forever, and on a **frozen** container the attach ignored SIGTERM
and never returned (two were found sitting for four hours, reparented to init).

| helper verb | answers from | works with the container stopped |
|---|---|---|
| `android havepkgs` | `/var/lib/waydroid/userdata/app` on disk (stale `*.tmp` install dirs ignored) | yes |
| `android running` | `lxc-info -sH` = `RUNNING` | yes (returns "no") |
| `android booted` / `pkgs` | state guard first, then `timeout -k 3` around the attach | yes (returns "no" in 0 s) |

`ensure_android()` counts Android as up only when the session process exists
**and** the container is running: a `waydroid session start` process outlives
its container, and trusting it made prewarm give up permanently.

### Checking all of this without the phone

`tools/waydroid/helper-android-gate-test.sh` runs the shipped `cheip-helper`
against a temporary `WAYDROID_DIR` and stub `lxc-info`/`lxc-attach` (one of
which can be told to hang), and asserts both that the gates are right with the
container stopped or frozen and that no gate waits on an attach:

```
sh tools/waydroid/helper-android-gate-test.sh     # 14 passed, 0 failed
```

`WAYDROID_DIR` exists only for this test (the same pattern as `CHEIP_DIR` in
`helper-channel-test.sh`); unset on the phone it is `/var/lib/waydroid`.

**Not measured yet:** boot → first app launch on a charged handset, and the
shell's frame rate while Android boots behind it. This unit also has no
third-party Android app installed, so the disk gate is correctly `false` and
prewarm does nothing until one is installed from the Store.

**Installing an app from the command line does not work while the shell runs.**
The shell freezes Android 8 s after an app window is hidden, and
`waydroid app install <apk>` from an SSH session is not covered by the
`ANDROID_BUSY` guard, so the install dies with
`Failed to get service waydroidplatform` (a 12.7 MB APK did not finish in
200 s). Install from the Store inside the shell, or with the shell stopped.

**The helper and the shell must be deployed together.** The `android running`
verb only exists from `ac54772` on; a helper from `6d4c855` answers `rc 2`
("unknown verb") and the shell then treats a running container as stopped on
every call. Check both md5s after any hand-install
(`md5sum /usr/libexec/cheip/cheip-helper /usr/bin/cheip-shell`).

## Next steps on this phone, in order

1. `waydroid init` on the phone with the system channel pointed at
   `VANILLA.json` from release `waydroid-sandbox-1`; vendor from upstream.
2. Confirm the container boots and that its window appears on the cheip shell
   (`linuxkms-femtovg`, renderer GPU).
3. Record what works and what does not inside the container: input/touch,
   network, audio, camera, sensors, and app launching.
4. Only then look at Play sign-in, which depends on the framework layer from
   `docs/waydroid-play-user-guide.md` §5, not on the image alone.

Done so far on the live phone (2026-12-22, stock images, nothing flashed):
container boots, launcher renders on the GPU, Settings launches, `/data` is the
48 GB userdata partition. Touch input, audio, camera, sensors and Play are
still open.
