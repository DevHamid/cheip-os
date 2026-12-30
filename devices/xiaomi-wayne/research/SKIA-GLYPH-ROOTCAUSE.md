# Skia glyph corruption on wayne: root cause

Status 2026-12-26: **root cause identified and the driver fix is now part of
the image build; NOT yet re-verified on the phone.** The last observation of the
bug is the owner's 2026-12-24 Skia build (scrambled glyphs, Notes / Calculator /
About phone). The verification command is at the end; nobody has run it yet.

Symptom as reported: with `linuxkms-skia-opengl` the shell's text is garbled -
fragmented strokes, "rotated" keypad labels, a garbled app logo - while solid
fills (the blue `New` button, the clock `16:19`) are correct. The overlay in the
same screenshots read `Skia - 37/47/51 fps - cpu 9..13 ms`
(`devices/xiaomi-wayne/PROGRESS.md:2979-2993`).

## Verdict

The Adreno 512 2D blitter **silently ignores `CP_BLIT(BLIT_OP_COPY)`**, and
every tiled texture upload - Skia's glyph atlas among them - reaches that blit
through freedreno's staging path. Mesa 26.3.x (the version the image shipped)
still emits `BLIT_OP_COPY`; MR 45483 replaces it with `BLIT_OP_SCALE`. That is
the root cause. It is a driver bug, not a Skia bug and not a shell bug.

## The chain, with sources (Mesa `mesa-26.3.2`, fetched from gitlab.freedesktop.org)

1. Skia's Ganesh uploads a glyph mask with `glTexSubImage2D` (the vendored
   renderer never touches the atlas itself: `draw_glyphs_at` in
   `shell/vendor/i-slint-renderer-skia-1.19.1/itemrenderer.rs:1295`, atlas
   owned by Skia).
2. Mesa `st_texture_subdata` -> `u_default_texture_subdata`, registered for
   freedreno at `src/gallium/drivers/freedreno/freedreno_resource.c:1897`.
3. The map of the destination goes through `resource_transfer_map()`; a tiled
   resource gets a staging texture (`freedreno_resource.c:821`, staging map at
   `:757`).
4. The unmap sees `PIPE_MAP_WRITE` on the staging resource and calls
   `fd_blit_from_staging()` (`freedreno_resource.c:711-714`).
5. That builds a `pipe_blit_info` and calls `do_blit()` ->
   `fd_blit()` -> the a5xx hook `fd5_blitter_blit`, installed at
   `src/gallium/drivers/freedreno/a5xx/fd5_context.c:78`
   (`fd5_ctx->base.blit = fd5_blitter_blit`).
6. `fd5_blitter.c` emits the copy as
   `OUT_RING(ring, CP_BLIT_0_OP(BLIT_OP_COPY))` at **line 324** (buffer/buffer)
   and **line 444** (texture/general). On the A512 that op is dropped: no
   error, no exception, the destination keeps its previous contents.

So the glyph mask that Skia just rendered is never written into the atlas.
What the shader samples is stale texels from a previous atlas occupant - glyph
fragments in the wrong place, i.e. "wrong strokes" and "rotated" labels - while
anything drawn as geometry (rectangles, the clock) is unaffected. Solid fills
and text both look right on the CPU renderer and on FemtoVG because neither
uploads its masks through this path.

This is the same failure Mesa issue #8442 describes for the a508 ("letters
including T, F, G, Y, and k were not rendered"), and it matches the owner-side
shape of `FD_MESA_DEBUG=noblit` (reduces, does not remove: `noblit` only takes
*some* of these copies off the 2D engine).

Hardware evidence already on record: `tools/a512-blit-probe.py` run on wayne
2026-12-25 - `glCopyTexSubImage2D` and `glCopyImageSubData` silently drop the
copy on stock 26.3.2-r0 (`glGetError=0`), `glBlitFramebuffer` is fine; with
`FD_MESA_DEBUG=noblit` all three pass; with the patched 26.3.3-r100 all three
pass **without** noblit (`devices/xiaomi-wayne/PROGRESS.md`, 25 Dec 2026
section; `devices/xiaomi-wayne/MESA-MR45483.md`).

## Hypotheses, ranked, with what rules each one out

| rank | hypothesis | verdict | evidence |
|---|---|---|---|
| 1 | **atlas upload/subregion addressing wrong on this GL driver** (row alignment / stride / subregion) | **CONFIRMED** - via the driver, not via an addressing bug in the uploader: the subregion copy that lands the uploaded mask in the atlas is a `CP_BLIT` the A512 drops. | the six steps above; hardware probe; MR 45483 |
| 2 | GL fence + client-wait present path (PR #63/#71) interacting with the atlas | **RULED OUT** - the corruption is in the rendered buffer, not between the buffer and the panel. It is visible in the owner's 2026-12-24 *screenshots* (`PROGRESS.md:2979-2990`), which are rendered by an independent `take_snapshot()` pass (`lib.rs:1096-1119`), and a fresh GPU surface drawn minutes later shows the same garbled text. A present-timing race cannot do that. The fence is also on `main` now (`opengl_surface.rs:148-192`) and changes nothing about atlas contents. | `PROGRESS.md:2979-2993`; `opengl_surface.rs:148-199` |
| 3 | sRGB / premultiplied-alpha / texture-format mismatch between the atlas and the surface | **RULED OUT** - the render target is RGBA8888 + unorm with an sRGB tag (`opengl_surface.rs:577-583`, `lib.rs:105-108`), the glyph atlas is Skia-internal and format-correct; a mismatch here produces colour/edge artefacts (dark or inverted text), not missing strokes. The one premultiplication bug in the tree was in the *imported Wayland texture* path and was already fixed (`opengl_surface.rs:275-282`). | as cited |
| 4 | `glPixelStorei` / filter / mipmap state leaking between glyph uploads | **RULED OUT as the cause** - the shell's own GL users save and restore the unpack state before every upload: `upload_shm` reads and rebinds `GL_PIXEL_UNPACK_BUFFER_BINDING`, `GL_UNPACK_ROW_LENGTH`, `GL_UNPACK_ALIGNMENT`, the active texture and the 2D binding (`shell/src/ctl_wl.rs:1947-1966`) and restores them (`:2011-2016`); the EGL image import does the same for the texture binding (`ctl_wl.rs:1881-1904`). Skia sets its own unpack state per upload anyway. | `ctl_wl.rs:1947-2016` |
| 5 | the vendored crate diverges from upstream 1.19.1 in a glyph-related hunk | **RULED OUT** - diffed against `i-slint-renderer-skia-1.19.1.crate` from crates.io: only four hunks, none glyph-related (flush error handling `lib.rs:991-1005`, the GPU fence `opengl_surface.rs:145-199`, `AlphaType::Premul` for borrowed textures `opengl_surface.rs:275-282`, texture-cache limit `opengl_surface.rs:363-367`). `itemrenderer.rs`, `font_cache.rs` and `cached_image.rs` are byte-identical. | `diff -ru` of the crate vs `shell/vendor/...` |

## The fix

- Driver: Mesa **MR 45483** (merged 2026-11-07, Dmitry Baryshkov et al.) -
  `CP_BLIT_0_OP(BLIT_OP_COPY)` -> `BLIT_OP_SCALE` at both `fd5_blitter.c` emit
  sites, plus the a5xx 2D format-conversion register bits it needs.
- Packaging (already in this repo, verified on hardware): Mesa 26.3.3-r100 with
  the 3-commit backport, `devices/xiaomi-wayne/pmaports/mesa/`
  (`mesa-mr45483.patch`, sha256 `0ca50c44...`), CI
  `.github/workflows/mesa-apk.yml`, release `mesa-mr45483-26.3.3`.
- This branch makes it part of the **image** instead of a hand install:
  `build/prepare-aports.sh` drops `pmaports/mesa` into `main/mesa` (pkgrel 100
  beats Alpine's r0) and `build.sh` builds it with `--force`.
- `pmaports/device-xiaomi-wayne/shell.env` selects Skia again (it was pinned to
  FemtoVG in `d356aeb3` while the cause was unknown). FemtoVG remains the
  fallback for `/var/lib/cheip/renderer` = `femtovg`, a shell without the Skia
  renderer, or one recorded GPU failure; the CPU renderer after two.

## What is NOT proven

- **The fix is unverified on the phone for the shell's text.** The blit itself
  is proven fixed (probe A/B above), but the glyphs on the panel were not
  re-checked after the 26.3.3-r100 install. If text is still garbled after the
  check below, the remaining candidate is the a5xx **clear** path
  (`fd_blitter_clear` -> 3D `u_blitter`, not the 2D engine) and the next step is
  the `FD_MESA_DEBUG=inorder,gmem` matrix in
  `devices/xiaomi-wayne/research/A512-MESA-FLAG-MATRIX.md`.
- The aarch64 image build of the patched mesa is a first for the image lane
  (`mesa-apk.yml` built it standalone in a chroot); a failure there is a
  packaging problem, not a driver one.

## Verify on the phone (read-only; the owner runs this)

```sh
# 1. put the two scripts on the phone and run the check as root
scp devices/xiaomi-wayne/tools/skia-glyph-check.sh \
    devices/xiaomi-wayne/tools/a512-blit-probe.py root@<phone>:/tmp/
ssh root@<phone> 'sh /tmp/skia-glyph-check.sh'
# expect: PASS on mesa 26.3.3-r100 (or newer r100+), PASS on the blit probe,
#         PASS on "shell backend: ... linuxkms-skia-opengl", VERDICT: PASS
```

Then the part only eyes can do: open **Settings > About phone** and a **Notes**
note, scroll, and compare with the FemtoVG reference -

```sh
# FemtoVG for the A/B (misplaces glyphs: scrambled shapes, 2026-12-22)
echo femtovg > /var/lib/cheip/renderer && rc-service cheip-shell restart
# back to Skia (the default)
rm -f /var/lib/cheip/renderer && rc-service cheip-shell restart
```

Skia text must be clean and stay clean while scrolling; if it is, Skia stays the
default and this file's status line becomes "verified". If it is not, record a
photo of the panel plus `grep -a backend /var/log/cheip-shell.log` and re-open
the flag matrix - do not flip the default back without that evidence.
