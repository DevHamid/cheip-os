
## Cheip patch: wait for the GPU before every present (CHEIP_GPU_FINISH)

### Why

wayne's shell renders through Skia Ganesh-on-freedreno (linuxkms-skia-opengl),
or FemtoVG, into GBM buffers handed straight to KMS via gbm_surface.lock_front_buffer()
and drmoutput::post() -> drmDevice.page_flip(EVENT). Nothing makes the display
wait for the GPU: the kernel's DPU planes expose no IN_FENCE_FD (checked on the
device with `modetest -M msm -p`; scanout fb 69 = XR24, modifier 0x0 linear), so
the fenced flip path in drmoutput.rs (cfg'd to skia_wgpu_30 only) cannot be used
here. If the panel reads the buffer while freedreno is still writing, glyph rows
(drawn late and small) come out garbled on the panel while an independent
take_snapshot() render stays clean — exactly the owner's symptom ("really tiny"
garble after a clean reboot, screenshots clean).

### What changes

shell/vendor/i-slint-renderer-skia-1.19.1/opengl_surface.rs
shell/vendor/i-slint-backend-linuxkms-1.19.1/renderer/femtovg.rs
- After the render flush, right before eglSwapBuffers, call glFinish() (resolved
  through the EGL loader; eglWaitClient() as fallback) when CHEIP_GPU_FINISH is
  set in the shell environment. unset/0 = unchanged behaviour, so one binary runs
  both halves of the A/B: control (unset) vs wait (CHEIP_GPU_FINISH=1).
- The first enabled frame prints "Cheip: waiting for the GPU before every present
  (CHEIP_GPU_FINISH)" so the shell log proves the gate took effect.
- use_partial_rendering() stays false (full frames were already confirmed by code
  review), so partial rendering/buffer age is not the cause.

### Cost

glFinish serialises CPU and GPU work: GPU time no longer overlaps recording of
the next frame. On wayne that trades occasional stalls against garble; if the
wait lowers fps too far, the follow-up is posting the previous frame instead
(flip one frame late on the three-GBM-buffer ring).

### Drop back

Delete the added blocks; env unset restores the old behaviour exactly.
