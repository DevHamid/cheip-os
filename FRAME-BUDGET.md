# Frame budget of the cheip-shell Skia OpenGL path on wayne (Mi 6X, 1080x2160 @ 60 Hz)

Branch `frame/perf-probe` off `0eb81046`. Analysis only from the source in this
tree; no phone run was made for this file. Numbers quoted as "measured" are the
ones from the 2027-01-02 runs in `devices/xiaomi-wayne/PROGRESS.md`.

## 0. Answers in one screen

- **Partial rendering is on** (`OpenGLSurface::use_partial_rendering()` returns
  true unless `CHEIP_SKIA_NO_PARTIAL`, `opengl_surface.rs:296-312`), so
  `SkiaRenderer` always has a `PartialRenderingState` and the dirty region path
  runs. It is not the same thing as "the frame is clipped to what changed".
- **The buffer age is the only thing that makes partial rendering pay off**, and
  it comes from glutin, which returns **0 unless the EGL *display* extension
  string contains `EGL_EXT_buffer_age`** (`glutin-0.32.3/src/api/egl/surface.rs:336-343`).
  With age 0, or with age > 3, `lib.rs:867-878` sets the "existing buffer" dirty
  region to the **whole window**, i.e. the full 1080x2160 surface is repainted.
  The note in PROGRESS.md ("`EGL_EXT_buffer_age` is not in the logged
  EGL_EXTENSIONS string") cannot be checked from this repo; it may have been the
  *client* extension string (`eglQueryString(EGL_NO_DISPLAY, ...)`), which never
  lists it. Mesa's GBM/DRM platform sets the extension itself
  (`platform_drm.c`: `disp->Extensions.EXT_buffer_age = EGL_TRUE`; since Mesa 25
  a `gbm_device` display goes through that platform, `egldisplay.c:148-150`).
  A startup line + the `age` field added here settle it on the phone.
- **For the quick-settings sheet animation the buffer age does not matter**:
  the sheet's clip container changes height every frame, and Slint treats a
  `Clip` geometry change as "all children moved", so the dirty region is the
  **whole window** on every animation frame whatever the age (see §3).
- **The `cpu` number includes the present waits.** `present()` runs inside
  `Frame::start`; the deferred path waits there for the previous frame's EGL
  fence and for the previous page flip (`gbmdisplay.rs:159-166`). Blocking
  waits cost no *thread* CPU time, but the GL/EGL/DRM calls around them do, and
  the draw/present split from `0eb81046` is the only way to tell them apart.
- **Found and fixed (commit `fd9744a7`)**: the home screen's layer cache was
  never on, because its guard `!host.moving` is false by construction on the
  home screen. During the sheet slide the whole home (wallpaper, hero clock,
  widgets, app grid, dock) was drawn again every frame under the opaque plate.

## 1. What `render_transformed()` does per frame

Chain for the linuxkms Skia OpenGL backend (`SLINT_BACKEND=linuxkms-skia-opengl`):

```
SkiaRendererAdapter::render_and_present            renderer/skia.rs:281
  frame = Frame::start("skia"); cpu0 = cpu_ms()
  SkiaRenderer::render_transformed                 i-slint-renderer-skia lib.rs:1301
    internal_render_transformed                    lib.rs:746
      OpenGLSurface::render                        opengl_surface.rs:99
        buffer_age = glutin_surface.buffer_age()   opengl_surface.rs:139
        render_to_canvas                           lib.rs:778
          window_inner.draw_contents(...)          lib.rs:794
            render_components_to_canvas            lib.rs:820
              PartialRenderingState::apply_dirty_region   partial_renderer.rs:947
                compute_dirty_regions (walks EVERY item)  partial_renderer.rs:458
              clip to dirty region                 lib.rs:918-933
              window background clear              lib.rs:943 (SkCanvas::clear, kSrc)
              render_component_items per component lib.rs:963
                SkiaItemRenderer::draw_* / visit_* itemrenderer.rs
              ctx.flush(None)                      lib.rs:1015   -> GL calls, Mesa submit
        pre_present_callback: fence_frame()        opengl_surface.rs:144, gbmdisplay.rs:101
        swap_buffers (EGL, SwapInterval::DontWait) opengl_surface.rs:204
  cpu1 = cpu_ms(); presenter.present(); cpu2      renderer/skia.rs:292-299
    GbmDisplay::present (deferred)                 gbmdisplay.rs:193
      lock_front_buffer + framebuffer reuse
      finish_pending: eglClientWaitSync (frame N-1), wait_for_page_flip, atomic page flip
```

Where the draw CPU time can go, in the order the code runs:

| stage | code | cost scales with | note |
|---|---|---|---|
| dirty-region walk | `partial_renderer.rs:458-712` | item count of the whole tree (every item, every frame, visible or not) | cheap per item (geometry compare, property reads) |
| Skia recording of drawn items | `itemrenderer.rs` | drawn items in the dirty region ∩ clip | layers collapse to one image draw |
| Skia flush + Mesa command stream | `lib.rs:1015` | number of GL draw calls / batches | Mesa gallium validates state and builds the freedreno command stream per draw on the CPU |
| glyph runs | `itemrenderer.rs:1261-1302` | glyphs drawn outside cached layers | masks are cached in Skia's atlas once rasterized |
| `swap_buffers` | `opengl_surface.rs:204` | fixed per frame | flushes and submits the GPU submit |
| fence + present | `opengl_surface.rs:144`, `gbmdisplay.rs:159-231` | fixed + the waits | waits are sleeps (`wait_for_page_flip` blocks in `read` on a blocking DRM fd, `calloop_backend.rs:124-135`), not CPU |

So the draw CPU is roughly `fixed(flush+swap+submit) + N_draw_calls * per_call`,
and `N_draw_calls` is what the levers below change. The split line tells which
half of the frame the time is in; the `repaint` field tells whether the frame
was a full-window repaint at all.

## 2. Buffer age on this EGL/GBM setup

- `use_partial_rendering()` → true (`opengl_surface.rs:296-312`).
- `buffer_age()` → `glutin::surface::Surface::buffer_age()` (`opengl_surface.rs:139`)
  → 0 when the EGL display extensions lack `EGL_EXT_buffer_age`
  (`glutin-0.32.3/src/api/egl/surface.rs:336-343`).
- `lib.rs:867-878`: `age == 0` or `age - 1 >= 3` → `buffer_dirty_region` = full
  logical window. Otherwise it is the union of `dirty_region_history[0..age-1]`.
- With the deferred presenter the swap chain is 3 buffers deep in steady state
  (pending, on screen, and the one being rendered into), so an age of 3 is the
  expected value on a working stack, and 3 is the largest Slint handles
  (`dirty_region_history` has 3 entries, `lib.rs:450`). An age of 4 (quad
  buffering) also degenerates to a full redraw.
- Therefore: **"buffer age is 0" and "buffer age is 4" look the same from the
  frame stats** — a full-window repaint. The `age` field added in `b905c10f`
  distinguishes them, and the startup EGL extension line says whether the
  extension is advertised at all.

## 3. Why the sheet animation repaints the full window

`ui/main.slint` (lite theme is forced in `src/main.rs:50`, so the dim scrim at
`main.slint:727` and all drop shadows are off):

- `controls-slide.reveal` animates (`main.slint:719-720`, 340 ms `Theme.shade`
  in lite). The plate (`main.slint:730-734`) changes geometry every frame.
- The sheet's clip container (`main.slint:735-737`, `clip: true`, height =
  `reveal - corner`) changes geometry every frame.
- `i-slint-core` `partial_renderer.rs:584-595`: a `Clip` whose geometry changed
  sets `must_refresh_children`. `:597-612` returns early **without** updating
  `new_state.clipped` for the new clip geometry (it is still the parent's clip,
  i.e. the whole window). Its children (the cached `ControlsPanel` layer item,
  full-screen rect) then hit `moved` at `:619-641` and add their **unclipped**
  screen rect to the dirty region: the whole 1080x2160 window.
- The same `must_refresh_children` means the dirty region is the full window on
  *every* frame of the drag and of the open/close animation, independent of
  buffer age. The ControlsPanel itself is a cached layer (`main.slint:744`,
  `itemrenderer.rs:576-590`), so the panel costs one textured blit; the cost is
  everything else in the window.
- What else is in the window: the home screen (`HomeScreen`), the plate, the
  status bar with animated `fg`/alpha (`main.slint:748-755`). The home's layer
  hint was `root.controls-moving && !host.moving` (`main.slint:205/211` after this branch, was `198/204`) and
  `host.moving = dragging || t < 0.999 || dp > 0.001` (`main.slint:289`) with
  `t = Shell.app-open ? 1 : 0` (`main.slint:250`): on the home screen `t` is 0,
  so `host.moving` is true and the hint was **always false**. The comment at
  `main.slint:142-153` says the home is supposed to be one texture during the
  slide; it never was.

The same full-window dirty region is why partial rendering cannot help the
sheet animation: `SkCanvas::clear` is clipped (`SkCanvas.h`: `clear` =
`drawColor(kSrc)` = `drawPaint`), so the clip is the whole window.

## 4. Levers, ranked

### L1 — home layer cache was off by a broken guard (done: `fd9744a7`)

`shell/ui/main.slint:160` new property

```
property <bool> app-animating: (host.t > 0.001 && host.t < 0.999) || root.dragging;
```

and `cache-rendering-hint: root.controls-moving && !root.app-animating` at
`main.slint:205` (HomeScreen) and `:211` (TilesHome).

What it changes: while the sheet slides over the home at rest, the home is
rendered once into a layer texture and blitted (one draw call) instead of
drawing the wallpaper, hero clock, widgets, app grid and dock every frame under
the opaque plate. During an app open/close animation (`t` between 0.001 and
0.999) and while dragging an app closed the hint stays false, as before, because
the home reads `host.t` (`app-closing`, `main.slint:203`).
Why it is safe: the layer's dependency tracker is unchanged, so any change to
the home's inputs still re-renders it; the worst case is the old behaviour.
Cost: one more 1080x2160 RGBA8 texture (~9 MB) while the sheet moves, released
when `controls-moving` goes false (`itemrenderer.rs:1140`).

Proof with the split numbers: on the same 120-frame sheet run, `draw` should
drop and `repaint` stays ~100 % (the dirty region is unchanged, §3). `present`
and the vblank interval should follow the draw drop until the GPU or the
present wait becomes the limit. Revert = put `!host.moving` back.

### L2 — probe: buffer age + repainted share + EGL extensions (done: `b905c10f`)

- `lib.rs`: `SkiaRenderer.last_frame_info` (age, repainted share) recorded in
  `render_components_to_canvas` (`lib.rs:901-911`), exposed through
  `SkiaRendererExt::last_frame_info` (`lib.rs:1286-1306`).
- `renderer/skia.rs:293-299` passes it to `frame_stats::Frame::set_frame_info`.
- `renderer/frame_stats.rs`: line becomes
  `skia frames: cpu X ms, interval Y ms, draw A ms, present B ms, age N, repaint P%`.
- `opengl_surface.rs:401-424`: startup line `Skia OpenGL: EGL display extensions: ...`.

Proof/reading: `age 0.0` + `repaint 100%` = the extension is missing or Mesa
returns 0 (partial rendering is a no-op; L3 is the lever for idle frames);
`age 3.0` + `repaint` below 100 % on non-animation frames (clock tick) = partial
rendering works and only the sheet frames are full-window; `age 4.0` = quad
buffering, Slint refuses it.

### L3 — make the dirty region follow the clip instead of the window (not done)

Not fixable in this repo: `i-slint-core` is a crates.io dependency, not vendored
(`shell/Cargo.toml` patches only the linuxkms backend and the Skia renderer).
The upstream change would be in `partial_renderer.rs:597-612`: when a `Clip`'s
geometry changed, set `new_state.clipped` to the new clip rect (union with the
old one for the `moved` dirty rects) before returning, so the panel layer item's
dirty rect is the band (0..reveal) instead of the full window. Payoff after L1
is small for the sheet (the home is already one blit), but it would also stop
the `render_component_items` walk from redrawing the plate/status bar outside
the band. Worth an upstream issue, not a local hack.

Caution for whoever does it: `render_layer` bounds a layer with
`item_children_bounding_rect ∩ (clip ∪ geometry)` where the clip comes from
`SkiaItemRenderer::get_current_clip()` = `canvas.local_clip_bounds()`
(`item_rendering.rs:921-927`, `itemrenderer.rs:977-979`), which includes the
partial-renderer clip from `lib.rs:921`, and the layer cache does not track it
(`evaluate_no_tracking`). A layer first created on a frame whose dirty region is
a sub-rect gets a layer image only that large. With L1 this is safe today only
because the dirty region is the full window on the first slide frame; fixing L3
must create layers with a full-window clip or stop bounding layers by the clip.

### L4 — buffer age for idle frames (needs the L2 probe first)

If `age` reads 0, nothing in the shell can fix it (glutin only queries the
extension; Mesa's DRM platform should advertise it). If it reads 3, partial
rendering already works for idle frames (clock tick, status bar, notification
list) and the remaining full-window frames are the sheet ones (L3).

### Not levers (checked, no change)

- **Scale factor**: `SLINT_SCALE_FACTOR=3` only sets the logical size
  (360x720); the Skia surface is the physical 1080x2160 either way
  (`opengl_surface.rs:392-407`). Lowering it would blur, not save pixels.
- **Window background clear**: `lib.rs:943` is clipped to the dirty region.
- **Skia layer cache / font cache / glyph atlas**: the panel and the home are
  layer images, the glyph masks are cached in the atlas across frames
  (`itemrenderer.rs:1261-1302`); nothing per-frame shows up here that the
  split numbers could attribute before L1.
- **`drop-shadow-blur`**: 0 in the lite theme (forced in `src/main.rs:50`).

## 5. What still needs a phone measurement

1. Build this branch and read `/run/user/10000/cheip-frames.txt` during
   `perf-frames.sh` (2 cycles): `draw`, `present`, `age`, `repaint`.
2. `grep 'EGL display extensions' /var/log/cheip-shell.log` for
   `EGL_EXT_buffer_age`.
3. A/B L1 with the same binary is not possible (it is a UI binding); compare
   the run before/after this branch at the same 2-cycle sheet animation, and
   revert with `git revert fd9744a7` if `draw` does not move.
4. Idle check: with the screen on and nothing animating, `repaint` and `age`
   show whether partial rendering does anything outside the sheet.
