# skia glyph corruption on a 60 Hz a5xx DPU panel

## root cause

The Skia OpenGL present path has no GPU-completion point between the render
flush and the KMS page flip.

- `shell/vendor/i-slint-renderer-skia-1.19.1/lib.rs:995` calls
  `ctx.flush(None)`, which only submits the Skia command batch to the GL
  context.
- `shell/vendor/i-slint-renderer-skia-1.19.1/opengl_surface.rs:167` calls
  `glutin_surface.swap_buffers(...)`. On EGL/GBM this returns once the buffer
  is handed over; it does not wait for freedreno to finish writing it.
- `shell/vendor/i-slint-backend-linuxkms-1.19.1/drmoutput.rs:394` then calls
  `page_flip(self.crtc, framebuffer_handle, PageFlipFlags::EVENT, None)`. The
  last argument is the in-fence, and it is `None`. a5xx DPU planes have no
  `IN_FENCE_FD` property (`drmoutput.rs:375`), so the fenced flip path cannot
  be used either.

The scanout can therefore read rows freedreno is still writing. Small, late
draws are hit hardest, which is why glyphs come out garbled on the physical
panel while `take_snapshot()` (an independent render) stays clean.

FemtoVG already waits for the previous flip at
`shell/vendor/i-slint-backend-linuxkms-1.19.1/renderer/femtovg.rs:131-138`
(`wait_for_page_flip()` before `swap_buffers()`). The Skia adapter had the
equivalent `set_pre_present_callback(wait_for_page_flip)` hook, but it was
deleted in `9cf638e7` (triple-buffered async DRM present queue) and stayed
deleted in `5612a585`; no call to `set_pre_present_callback` remains in
`renderer/skia.rs` on main. That deletion, never followed by restoring the
wait, is the regression the owner hit.

## history of the fix

`11d1df94` on branch `fix/skia-glfinish-present` added the wait to
`opengl_surface.rs` right after the pre-present callback and before
`swap_buffers`, gated by `CHEIP_SKIA_NO_GLFINISH=1` for an A/B. It was never
merged into `main`. A second attempt, `7af173a9` on
`ui/gpu-wait-before-present`, added an env-gated `CHEIP_GPU_FINISH` wait to both
the Skia surface and FemtoVG; it was also not merged. Because the owner's build
was off `main` (`8f29435e` and the following commits), it contained neither,
which is why the panel glitch was still present.

## what #67 carries

PR #67 (`acae7f86`) is `11d1df94` merged into main. It is a plain `glFinish`
at `opengl_surface.rs:148-160`: after the pre-present callback, before
`swap_buffers` at line 167, wait on by default and skipped when
`CHEIP_SKIA_NO_GLFINISH=1`. It is not a fence; it fully serialises CPU and GPU
work for every presented frame.

### on the 51 fps report

#67 fixes the corruption, but a plain `glFinish` removes CPU/GPU overlap: the
CPU cannot record frame N+1 until the GPU has finished frame N, so per-frame
time becomes record + render + swap instead of max(record, render). At a 60 Hz
panel that serialisation alone can cap the shell near 51 fps (about 19.6 ms
per frame) if those phases together exceed 16.6 ms. A steady "51 fps, smooth
but drops in some areas" is more consistent with this serialised frame budget
(or with dirty-area redraw cost) than with the unsynchronised flip itself,
which produces corrupted output rather than a clean steady cadence. Verify
with the A/B: set `CHEIP_SKIA_NO_GLFINISH=1` and compare fps; if the rate
recovers while corruption returns, the `glFinish` is the cap.

Proposed alternative (not implemented here): keep asynchronous present and
wait on a fence off the render-thread critical path. At the same spot in
`opengl_surface.rs` (around line 148) call `glFenceSync(
GL_SYNC_GPU_COMMANDS_COMPLETE, 0)` and store the fence with the front buffer
instead of calling `glFinish`; have the present/flip path in `drmoutput.rs`
(the `post()` -> `page_flip(..., None)` at line 394, or a flip thread around
`handle_drm_events()` at line 429+) call `eglClientWaitSyncKHR` /
`glClientWaitSync` on that fence before issuing the flip, the way
`renderer/skia_mdp.rs` already hands an EGL fence to its flip thread
(`skia_mdp.rs:57-76` and `skia_mdp.rs:134`). The render thread then returns
from `swap_buffers` and starts recording the next frame while the GPU drains
the current one on another ring buffer. If no flip thread is added, a
`glClientWaitSync(..., GL_SYNC_FLUSH_COMMANDS_BIT, ...)` right before
`swap_buffers` is still preferable to `glFinish` (it waits only on this
frame's sync point, not the whole GL queue) but still blocks the render
thread.

## verify on the phone

1. build/deploy `main` (with #67 `acae7f86`) through the normal `shell-dev`
   aarch64 lane (no local cargo build on this box).
2. confirm the Skia marker: `/run/cheip-renderer.txt` should say `skia` (the
   MDP path writes it; the settings page reads the same marker).
3. take a photo of the physical panel while text is moving/zooming, and
   compare it with a `take_snapshot()` screenshot. Before the fix the photo
   shows tiny garbled glyph rows while the screenshot is clean; after the fix
   the photo should match.
4. enable "Show frame rate" in shell settings (the fps overlay) and watch it
   while moving text; also read `/run/cheip-frames.txt` for the per-120-frame
   `cpu` / `interval` line. Compare with `CHEIP_SKIA_NO_GLFINISH=1` to see the
   `glFinish` cost.

## fence follow-up

#67's plain `glFinish` is replaced by `glFenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE)`
+ `glClientWaitSync(..., GL_SYNC_FLUSH_COMMANDS_BIT, 50ms)` + `glDeleteSync` before
`swap_buffers`, symbols via glutin `display().get_proc_address` (falls back to
`glFinish` if any is null). `CHEIP_SKIA_NO_GLFINISH=1` still skips the wait.
