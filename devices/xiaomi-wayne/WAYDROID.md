# Android apps on the Mi 6X (Waydroid)

This is the wayne-specific page. The repo-wide design notes live in
[`docs/waydroid-sandboxed-play.md`](../../docs/waydroid-sandboxed-play.md) and the
step-by-step owner guide in [`docs/waydroid-play-user-guide.md`](../../docs/waydroid-play-user-guide.md);
what follows is only what is true on *this* phone.

## Where it stands on this device

| item | state |
|---|---|
| `waydroid` package | installed, **1.6.3** (`/usr/sbin/waydroid`) |
| container state | **boots**: stock arm64 LineageOS 20.0 images in `/var/lib/waydroid/images`, `sys.boot_completed=1`, launcher running, 94 processes |
| kernel prerequisites | present and verified (below) |
| system image | stock `lineage-20.0-20260927-VANILLA` (hash-verified); the sandboxed-Play build `waydroid-sandbox-1` is separate |
| container ever booted on wayne | **yes, 2026-12-22** — see "What it took to boot" |
| Play Store sign-in | not possible yet — needs the GmsCore compatibility layer, which does not exist |
| storage headroom | 2.25 GiB of images against a 5.6 GB rootfs: ~0.5 GiB left for apps |

## What it took to boot (2026-12-22, measured)

Three things, in this order:

1. **`cgroup:ro` → `cgroup:mixed`.** The live
   `/var/lib/waydroid/lxc/waydroid/config` (from the package's
   `/usr/lib/waydroid/data/configs/config_base`) mounted the container's
   `/sys/fs/cgroup` read-only, so Android init failed every
   `createProcessGroup` with `Read-only file system`. The template is shipped by
   the waydroid package, not by this repo: until it changes there, edit both
   files on the device.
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

Open issue: `com.android.systemui` raises an ANR dialog while the launcher is
focused — the display/present path, not the container.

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

## Next steps on this phone, in order

1. `waydroid init` on the phone with the system channel pointed at
   `VANILLA.json` from release `waydroid-sandbox-1`; vendor from upstream.
2. Confirm the container boots and that its window appears on the cheip shell
   (`linuxkms-femtovg`, renderer GPU).
3. Record what works and what does not inside the container: input/touch,
   network, audio, camera, sensors, and app launching.
4. Only then look at Play sign-in, which depends on the framework layer from
   `docs/waydroid-play-user-guide.md` §5, not on the image alone.

Nothing above has been run on wayne yet; steps 1-3 are the live test that is
still open.
