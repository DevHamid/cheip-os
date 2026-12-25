# Mesa MR 45483 CP_BLIT fix — wayne (Xiaomi Mi 6X / Adreno 512)

## What

Mesa 26.3.3-r100 aarch64 APKs with Mesa MR 45483 backported:
*"freedreno/a5xx: fix silent blitter failures on a512 and other GPUs"*
(merged 2026-11-07; Dmitry Baryshkov et al.).

In `src/gallium/drivers/freedreno/a5xx/fd5_blitter.c` both emit sites change
from `CP_BLIT_0_OP(BLIT_OP_COPY)` to `CP_BLIT_0_OP(BLIT_OP_SCALE)`. The A512
2D blitter **silently ignores** `BLIT_OP_COPY`, so Skia glyph-atlas copies
failed without an error on wayne (glyph corruption), and
`FD_MESA_DEBUG=noblit` only masked it by routing those copies through the
3D path. With MR 45483 the blit engine is actually used.

Why r100: Alpine edge ships mesa 26.3.3-**r0**. The patched build is
26.3.3-**r100** so `apk add`/`apk upgrade` prefers it over the distro binary
of the same upstream version. A future upstream 26.3.4 supersedes it — that
is expected; rebuild this package when that happens.

## Credit

- Patch: Dmitry Baryshkov <dmitry.baryshkov@oss.qualcomm.com> and Mesa MR 45483
  contributors (`Part-of: mesa/mesa/-/merge_requests/45483`).
- Hardware verification on clover (Xiaomi Mi Pad 4, same SDM660 + Adreno 512):
  `dingyi222666/mi-pad-4-ubuntu` — 56/56 texture/FB copies pass with the
  noblit workaround removed (Mesa 26.3.1).
- Packaging: Cheip OS wayne port, kanban task t_4b956134
  (branch `dbg-mesa/t_4b956134` on github.com/DevHamid/cheip-os).

The unmodified patch is kept byte-identical to the clover port's
`mesa-26.3.1-mr45483.patch` (sha256 `0ca50c44…`, 3 commits, 629 lines) and
applies cleanly to mesa 26.3.3 — abuild logs `mesa-mr45483.patch: OK`.

## Assets

GitHub release **`mesa-mr45483-26.3.3`** on github.com/DevHamid/cheip-os,
built by `.github/workflows/mesa-apk.yml` (Alpine edge aarch64 chroot on a
native `ubuntu-24.04-arm` runner — never built locally):

| package | why wayne needs it |
|---|---|
| `mesa-26.3.3-r100.apk` | `libgallium-26.3.3.so` — the actual gallium compiler/state tracker core |
| `mesa-dri-gallium-26.3.3-r100.apk` | **the patched driver** — `libdril_dri.so` (132 KB loader stub) plus the driver symlinks into it, incl. `msm_dri.so` (Adreno 512) and `freedreno_dri.so` where present |
| `mesa-egl-26.3.3-r100.apk` | `libEGL.so` — cheip-shell renders through EGL |
| `mesa-gles-26.3.3-r100.apk` | `libGLESv1_CM.so`, `libGLESv2.so` |
| `mesa-gbm-26.3.3-r100.apk` | `libgbm.so` (KMS/DRM surface allocation) |
| `mesa-gl-26.3.3-r100.apk` | `libGL.so` (X11/GTK apps, harmless) |
| `mesa-vulkan-freedreno-26.3.3-r100.apk` | `libvulkan_freedreno.so` (tu) |
| `mesa-va-gallium-26.3.3-r100.apk` | VA-API gallium (video decode) |
| `mesa-vulkan-{ati,swrast,layers,asahi,broadcom,imagination,intel,nouveau,panfrost,virtio}-26.3.3-r100.apk` | shipped because the APKBUILD builds them; not needed on wayne |
| `mesa-rusticl-26.3.3-r100.apk` | OpenCL-on-Rust, freedreno enabled; optional |
| `mesa-dev-26.3.3-r100.apk` | headers/pkgconfig — only for building against it |
| `SHA256SUMS` | checksums for the whole set |

Verified against the phone's installed 26.3.2-r0 file list (`apk info -L`):
`mesa` ships `usr/lib/libgallium-26.3.2.so`; `mesa-dri-gallium` ships
`usr/lib/dri/libdril_dri.so` plus 56 symlinks to it (`msm_dri.so`,
`swrast_dri.so`, …). A megadriver rebuild therefore needs **both** `mesa` and
`mesa-dri-gallium`, and the 26.3.2 → 26.3.3 bump renames the shared library
(`libgallium-26.3.2.so` → `libgallium-26.3.3.so`), so all subpackages must go
in one transaction.

`mesa-dbg` is intentionally **not** published (hundreds of MB of debug info).

All packages are signed with the ephemeral CI build key, so the install needs
`--allow-untrusted`. They are only trusted by SHA256 here, not by an apk key.

## Install (phone, Alpine — done 2026-12-25)

Preconditions: phone charged and reachable (`ssh root@192.168.1.1` over
USB-ECM; if the SSH host key changed after a re-image, add
`-o UserKnownHostsFile=/dev/null -o StrictHostKeyChecking=no`).
**Nothing here flashes or writes userdata**; it is a package install into the
rootfs.

```sh
# 1. on the PC: fetch the release assets (one directory)
gh release download mesa-mr45483-26.3.3 -R DevHamid/cheip-os -D ~/mesa-mr45483
cd ~/mesa-mr45483 && sha256sum -c SHA256SUMS        # all "OK"

# 2. push to the phone (USB-ECM)
scp -O -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    *.apk SHA256SUMS root@192.168.1.1:/tmp/mesa/

# 3. on the phone: verify, then install the set in ONE apk transaction
ssh root@192.168.1.1
cd /tmp/mesa && sha256sum -c SHA256SUMS
# The cheip-os OTA index on the device may fail signature verification
# ("Refusing to use untrusted repository indexes: BAD signature"), which aborts
# any apk command that touches the repos. Install from the local files only:
apk --repositories-file /dev/null add --allow-untrusted --no-network \
    mesa-26.3.3-r100.apk mesa-dri-gallium-26.3.3-r100.apk \
    mesa-egl-26.3.3-r100.apk mesa-gles-26.3.3-r100.apk \
    mesa-gbm-26.3.3-r100.apk mesa-gl-26.3.3-r100.apk
# apk prints "OK: <n> packages ... upgraded"; pkgrel 100 beats r0.
# Add mesa-vulkan-freedreno / mesa-va-gallium if those packages are installed.

# 4. restart the shell (it holds libEGL/libGLESv2/libgallium open)
rc-service cheip-shell restart 2>/dev/null || pkill -TERM cheip-shell
```

Note: the 26.3.2 → 26.3.3 bump renames `libgallium-26.3.2.so` to
`libgallium-26.3.3.so`, so a partial install (e.g. only `mesa-dri-gallium`)
leaves the loader pointing at a library that no longer exists. Install all six
in one command.

Rollback: the distro 26.3.2-r0 apks are **not** left in the on-device cache on
this image (`/var/cache/apk/` is empty), and the repo index is unusable until
its signature is fixed. Keep the downloaded 26.3.2-r0 apks (or a copy of
`/usr/lib/libgallium-26.3.2.so` + `/usr/lib/dri/libdril_dri.so`) before
installing, and restore them with `apk --repositories-file /dev/null add
--allow-untrusted --no-network /tmp/mesa-old/*.apk`.

## Verify

Two levels — both needed. `eglinfo` only proves the driver loaded; the copy
probe proves the blitter actually copies.

### 1. Driver identity

```sh
eglinfo | egrep -i "vendor|version|mesa|adreno|512"
#   expect: FD512 (Adreno 512), Mesa 26.3.3
apk --repositories-file /dev/null info -v mesa mesa-dri-gallium
#   expect: mesa-26.3.3-r100 / mesa-dri-gallium-26.3.3-r100
ls -l /usr/lib/libgallium-26.3.3.so /usr/lib/dri/libdril_dri.so
```

### 2. The blitter copy itself (`tools/a512-blit-probe.py`)

`devices/xiaomi-wayne/tools/a512-blit-probe.py` is a self-contained ctypes
probe (no compiler needed on device). It copies a 64×64 red/blue checkerboard
into a texture prefilled opaque green through `glCopyTexSubImage2D`,
`glBlitFramebuffer` and `glCopyImageSubData`, and compares the destination
pixels — because the failure is silent (`glGetError=0`). It self-checks the
context/upload/`glClear` path first and reports `RESULT: INVALID` (exit 2)
rather than a false verdict.

Measured on wayne (2026-12-25), stock **26.3.2-r0**:

```
EGL 1.5 renderer: FD512  (GLES3)
[self-check]
  texture upload -> readback identical: True
  glClear(0,1,0,1) -> readback identical: True
  [glCopyTexSubImage2D] FAIL: copy did not reproduce the source (destination still holds the stale prefill)
      glGetError=0x0 got=00ff00ff00ff00ff want=ff0000ffff0000ff
  [glBlitFramebuffer] PASS: destination matches the source pattern
  [glCopyImageSubData] FAIL: copy did not reproduce the source (destination still holds the stale prefill)
RESULT: FAIL
```

Control: `FD_MESA_DEBUG=noblit python3 a512-blit-probe.py` → `RESULT: PASS`
(all three), i.e. without the 2D blitter the copy works. MR 45483 fixes the
blitter itself, so after the install the expected result is:

```sh
python3 a512-blit-probe.py          # RESULT: PASS, exit 0, WITHOUT noblit
```

Then look at rendered text in the cheip-shell UI — glyphs that were corrupted
before should be clean.

What CI proves (source level, from the same tree that produced the apks —
`abuild -r -K` keeps `src/mesa-26.3.3`, and the workflow asserts on it before
collecting the packages):

- `fd5_blitter.c` contains `CP_BLIT_0_OP(BLIT_OP_SCALE)` at both former
  `BLIT_OP_COPY` sites and **zero** `BLIT_OP_COPY` emits;
- the regenerated `output/…/adreno/a5xx.xml.h` carries the typed
  `RB_2D_BLIT_CNTL` bitset (`A5XX_RB_2D_BLIT_CNTL_IFMT`) and `adreno_2d_ifmt`;
- the apk payload contains base + egl/gles/gl/gbm/dri-gallium/vulkan-freedreno,
  with `SHA256SUMS` computed over exactly those files.

What it does not prove: that the A512 actually copies correctly — that is the
live phone step above.

## Rebuild

`.github/workflows/mesa-apk.yml` (workflow_dispatch, or a push that touches
this workflow or `devices/xiaomi-wayne/pmaports/mesa/**`). It bootstraps an
Alpine edge aarch64 minirootfs, installs abuild + the APKBUILD's makedepends,
builds `mesa` from `devices/xiaomi-wayne/pmaports/mesa/` (26.3.3 +
`mesa-mr45483.patch`) with `abuild -r -K`, asserts the patched blitter source
and the regenerated register header, copies every `mesa-*.apk` (minus `-dbg`)
plus `SHA256SUMS` into `apk-payload/`, and publishes them to the release.
Build time ~11–17 min on a native arm64 runner.

## Open items

- Done — live install + probe A/B ran on wayne 2026-12-25 (charged, reachable,
  no userdata written): `RESULT: PASS` on patched 26.3.3-r100 without `noblit`
  vs `RESULT: FAIL` on stock 26.3.2-r0. See PROGRESS.md "25 December 2026".
- If glyph corruption survives the install, the next suspects are the
  freedreno `fd5_emit.c` program-reload dirty bits (MR 45465, already in
  26.3.2) and the Skia atlas copy path itself.
