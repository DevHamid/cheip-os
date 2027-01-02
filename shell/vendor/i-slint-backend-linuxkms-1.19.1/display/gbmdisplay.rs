// Copyright © SixtyFPS GmbH <info@slint.dev>
// SPDX-License-Identifier: GPL-3.0-only OR LicenseRef-Slint-Royalty-free-2.0 OR LicenseRef-Slint-Software-3.0

// cSpell: ignore SCANOUT
use gbm::AsRaw;
use i_slint_core::platform::PlatformError;

use crate::drmoutput::{DrmOutput, OwnedFramebufferHandle, SharedFd};

/// EGL fence entry points, resolved once on the render thread (the only
/// thread that creates and waits on the fence in deferred present).
#[derive(Clone, Copy)]
struct EglSync {
    display: usize,
    create: usize,
    wait: usize,
    destroy: usize,
}

fn egl_sym(name: &std::ffi::CStr) -> usize {
    use std::sync::OnceLock;
    static LIB: OnceLock<usize> = OnceLock::new();
    let lib = *LIB.get_or_init(|| unsafe {
        nix::libc::dlopen(c"libEGL.so.1".as_ptr(), nix::libc::RTLD_NOW | nix::libc::RTLD_GLOBAL)
            as usize
    });
    if lib == 0 {
        return 0;
    }
    unsafe { nix::libc::dlsym(lib as *mut _, name.as_ptr()) as usize }
}

/// A frame that has been drawn and swapped, waiting for its turn on screen.
struct PendingFrame {
    buffer: gbm::BufferObject<OwnedFramebufferHandle>,
    fb: drm::control::framebuffer::Handle,
    /// EGL fence of this frame's GPU work (0 = none)
    sync: usize,
}

pub struct GbmDisplay {
    pub drm_output: DrmOutput,
    gbm_surface: gbm::Surface<OwnedFramebufferHandle>,
    gbm_device: gbm::Device<SharedFd>,
    surface_format: drm::buffer::DrmFourcc,
    display_takes_modifiers: bool,
    /// Cheip OS: present the frame one frame behind, so the CPU draws the next
    /// frame while the GPU finishes this one (see finish_pending)
    deferred: bool,
    pending: std::cell::RefCell<Option<PendingFrame>>,
    /// EGL fence of the frame just drawn, set by the pre-present callback
    pending_sync: std::cell::Cell<usize>,
    egl_sync: std::cell::Cell<Option<EglSync>>,
}

impl GbmDisplay {
    pub fn new(drm_output: DrmOutput) -> Result<GbmDisplay, PlatformError> {
        //eprintln!("mode {}/{}", width, height);

        let gbm_device = drm_output.create_gbm_device()?;

        let surface_format = gbm::Format::Xrgb8888;

        let (width, height) = drm_output.size();
        let gbm_surface = gbm_device
            .create_surface::<OwnedFramebufferHandle>(
                width,
                height,
                surface_format,
                gbm::BufferObjectFlags::SCANOUT | gbm::BufferObjectFlags::RENDERING,
            )
            .map_err(|e| format!("Error creating gbm surface: {e}"))?;

        let display_takes_modifiers = drm_output.takes_modifiers();

        // 0 / empty means off, so shell.env can A/B it without editing the block
        let deferred = std::env::var_os("CHEIP_DRM_DEFERRED_PRESENT")
            .is_some_and(|v| !v.is_empty() && v != "0");

        Ok(GbmDisplay {
            drm_output,
            gbm_surface,
            gbm_device,
            surface_format,
            display_takes_modifiers,
            deferred,
            pending: Default::default(),
            pending_sync: Default::default(),
            egl_sync: Default::default(),
        })
    }

    /// True when frames are presented one frame behind (CHEIP_DRM_DEFERRED_PRESENT).
    pub fn deferred_present(&self) -> bool {
        self.deferred
    }

    /// Fence the frame that was just drawn (EGL_SYNC_FENCE_KHR). Called from
    /// the render thread, in the pre-present callback, with the GL context
    /// current. present() waits for it when the frame goes on screen.
    pub fn fence_frame(&self) {
        let cur_display = egl_sym(c"eglGetCurrentDisplay");
        let gpa = egl_sym(c"eglGetProcAddress");
        if cur_display == 0 || gpa == 0 {
            return;
        }
        let cur: extern "C" fn() -> usize = unsafe { std::mem::transmute(cur_display) };
        let dpy = cur();
        if dpy == 0 {
            return;
        }
        if self.egl_sync.get().is_none() {
            let gpa: extern "C" fn(*const std::ffi::c_char) -> usize =
                unsafe { std::mem::transmute(gpa) };
            let create = gpa(c"eglCreateSyncKHR".as_ptr());
            let wait = gpa(c"eglClientWaitSyncKHR".as_ptr());
            let destroy = gpa(c"eglDestroySyncKHR".as_ptr());
            if create == 0 || wait == 0 || destroy == 0 {
                return;
            }
            self.egl_sync.set(Some(EglSync { display: dpy, create, wait, destroy }));
        }
        let Some(e) = self.egl_sync.get() else { return };
        type Create = unsafe extern "C" fn(usize, u32, *const i32) -> usize;
        let create: Create = unsafe { std::mem::transmute(e.create) };
        // EGL_SYNC_FENCE_KHR
        let sync = unsafe { create(dpy, 0x30F9, std::ptr::null()) };
        if sync != 0 {
            let old = self.pending_sync.replace(sync);
            self.destroy_sync(old);
        }
    }

    fn destroy_sync(&self, sync: usize) {
        if sync == 0 {
            return;
        }
        let Some(e) = self.egl_sync.get() else { return };
        type Destroy = unsafe extern "C" fn(usize, usize) -> u32;
        let destroy: Destroy = unsafe { std::mem::transmute(e.destroy) };
        unsafe { destroy(e.display, sync) };
    }

    fn wait_sync(&self, sync: usize) {
        if sync == 0 {
            return;
        }
        let Some(e) = self.egl_sync.get() else { return };
        type Wait = unsafe extern "C" fn(usize, usize, i32, u64) -> i32;
        let wait: Wait = unsafe { std::mem::transmute(e.wait) };
        // EGL_SYNC_FLUSH_COMMANDS_BIT_KHR, at most 200 ms
        unsafe { wait(e.display, sync, 0x0001, 200_000_000) };
        self.destroy_sync(sync);
    }

    /// Put the frame held from the previous present() on the screen.
    /// Its GPU work ran while the CPU drew the frame after it, so the fence
    /// wait is short; the previous page flip is waited for before posting.
    pub fn finish_pending(&self) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
        let Some(p) = self.pending.borrow_mut().take() else {
            return Ok(());
        };
        self.wait_sync(p.sync);
        self.drm_output.wait_for_page_flip();
        self.drm_output.present(p.buffer, p.fb)
    }

    pub fn config_template_builder(&self) -> glutin::config::ConfigTemplateBuilder {
        let mut config_template_builder = glutin::config::ConfigTemplateBuilder::new();

        // Some drivers (like mali) report BAD_MATCH when trying to create a window surface for an xrgb backed
        // gbm surface with an EGL config that has an alpha size of 8. Disable alpha explicitly to accommodate.
        if matches!(self.surface_format, drm::buffer::DrmFourcc::Xrgb8888) {
            config_template_builder =
                config_template_builder.with_transparency(false).with_alpha_size(0);
        }

        config_template_builder
    }

    pub fn filter_gl_config(&self, config: &glutin::config::Config) -> bool {
        match &config {
            glutin::config::Config::Egl(egl_config) => {
                drm::buffer::DrmFourcc::try_from(egl_config.native_visual())
                    == Ok(self.surface_format)
            }
            _ => false,
        }
    }
}

impl super::Presenter for GbmDisplay {
    fn present(&self) -> Result<(), Box<dyn std::error::Error + Send + Sync>> {
        let mut front_buffer = unsafe {
            self.gbm_surface
                .lock_front_buffer()
                .map_err(|err| format!("Could not lock gbm front buffer: {err}"))?
        };

        // Reuse the framebuffer made for this buffer last time it was the front
        let fb = match front_buffer.userdata() {
            Some(u) => u.handle,
            None => {
                let fb = super::add_framebuffer(
                    &self.drm_output.drm_device,
                    &front_buffer,
                    self.display_takes_modifiers,
                )
                .map_err(|e| format!("Error adding gbm buffer as framebuffer: {e}"))?;
                front_buffer.set_userdata(OwnedFramebufferHandle {
                    handle: fb,
                    device: self.drm_output.drm_device.clone(),
                });
                fb
            }
        };

        if !self.deferred {
            return self.drm_output.present(front_buffer, fb);
        }

        // Cheip OS: deferred present. The frame drawn one present ago goes on
        // the screen now, after its GPU fence (which ran in parallel with the
        // CPU drawing this frame). This frame is kept for the next present.
        // The event loop flushes the last frame when no frame follows.
        let sync = self.pending_sync.replace(0);
        self.finish_pending()?;
        *self.pending.borrow_mut() = Some(PendingFrame { buffer: front_buffer, fb, sync });
        Ok(())
    }
}

impl Drop for GbmDisplay {
    fn drop(&mut self) {
        let _ = self.finish_pending();
    }
}

impl raw_window_handle::HasWindowHandle for GbmDisplay {
    fn window_handle(
        &self,
    ) -> Result<raw_window_handle::WindowHandle<'_>, raw_window_handle::HandleError> {
        Ok(unsafe {
            let gbm_surface_handle = raw_window_handle::GbmWindowHandle::new(
                std::ptr::NonNull::from(&*self.gbm_surface.as_raw()).cast(),
            );

            raw_window_handle::WindowHandle::borrow_raw(raw_window_handle::RawWindowHandle::Gbm(
                gbm_surface_handle,
            ))
        })
    }
}

impl raw_window_handle::HasDisplayHandle for GbmDisplay {
    fn display_handle(
        &self,
    ) -> Result<raw_window_handle::DisplayHandle<'_>, raw_window_handle::HandleError> {
        Ok(unsafe {
            let gbm_display_handle = raw_window_handle::GbmDisplayHandle::new(
                std::ptr::NonNull::from(&*self.gbm_device.as_raw()).cast(),
            );

            raw_window_handle::DisplayHandle::borrow_raw(raw_window_handle::RawDisplayHandle::Gbm(
                gbm_display_handle,
            ))
        })
    }
}
