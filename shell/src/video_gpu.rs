//! A hardware video decoder's pictures on the screen without the CPU touching the pixels: its NV12
//! DMABuf goes into the GPU as an external texture, and one pass draws it into an RGBA texture no
//! wider than the software path would make. Software decoders keep the appsink's RGBA path, and so
//! does a renderer without EGL (software, or a GPU that cannot import NV12).
//!
//! The drawing has its own GL context, sharing textures with the renderer's, so none of the
//! renderer's GL state is touched.

use crate::ctl_wl::gpu::sym;
use gstreamer as gst;
use gstreamer::prelude::*;
use std::cell::RefCell;
use std::ffi::{c_char, c_void, CStr};
use std::num::NonZeroU32;
use std::ptr::null;

const NV12: i32 = 0x3231_564e; // DRM_FORMAT_NV12
const TEXTURE_2D: u32 = 0x0DE1;
const EXTERNAL: u32 = 0x8D65; // GL_TEXTURE_EXTERNAL_OES

fn find(name: &CStr) -> Option<usize> {
    let mut p = sym(c"libEGL.so.1", name);
    if p == 0 {
        p = sym(c"libGLESv2.so.2", name);
    }
    if p == 0 {
        p = sym(c"libgstallocators-1.0.so.0", name); // the decoders load it anyway
    }
    if p == 0 {
        let gpa = sym(c"libEGL.so.1", c"eglGetProcAddress");
        if gpa != 0 {
            let gpa: unsafe extern "C" fn(*const c_char) -> usize = unsafe { std::mem::transmute(gpa) };
            p = unsafe { gpa(name.as_ptr()) };
        }
    }
    (p != 0).then_some(p)
}

macro_rules! functions {
    ($($field:ident: $name:literal ($($a:ty),*) $(-> $r:ty)?;)*) => {
        struct Fns { $($field: unsafe extern "C" fn($($a),*) $(-> $r)?,)* }
        fn load() -> Option<Fns> {
            unsafe { Some(Fns { $($field: std::mem::transmute::<usize, unsafe extern "C" fn($($a),*) $(-> $r)?>(find($name)?),)* }) }
        }
    };
}

functions! {
    current_display: c"eglGetCurrentDisplay" () -> usize;
    current_context: c"eglGetCurrentContext" () -> usize;
    current_surface: c"eglGetCurrentSurface" (i32) -> usize;
    egl_string: c"eglQueryString" (usize, i32) -> *const c_char;
    egl_error: c"eglGetError" () -> i32;
    query_context: c"eglQueryContext" (usize, usize, i32, *mut i32) -> u32;
    choose_config: c"eglChooseConfig" (usize, *const i32, *mut usize, i32, *mut i32) -> u32;
    create_context: c"eglCreateContext" (usize, usize, usize, *const i32) -> usize;
    destroy_context: c"eglDestroyContext" (usize, usize) -> u32;
    make_current: c"eglMakeCurrent" (usize, usize, usize, usize) -> u32;
    formats: c"eglQueryDmaBufFormatsEXT" (usize, i32, *mut i32, *mut i32) -> u32;
    create_image: c"eglCreateImageKHR" (usize, usize, u32, usize, *const i32) -> usize;
    destroy_image: c"eglDestroyImageKHR" (usize, usize) -> u32;
    image_target: c"glEGLImageTargetTexture2DOES" (u32, usize);
    gl_string: c"glGetString" (u32) -> *const c_char;
    gen_textures: c"glGenTextures" (i32, *mut u32);
    delete_textures: c"glDeleteTextures" (i32, *const u32);
    bind_texture: c"glBindTexture" (u32, u32);
    tex_param: c"glTexParameteri" (u32, u32, i32);
    tex_image: c"glTexImage2D" (u32, i32, i32, i32, i32, i32, u32, u32, *const c_void);
    gen_framebuffers: c"glGenFramebuffers" (i32, *mut u32);
    bind_framebuffer: c"glBindFramebuffer" (u32, u32);
    framebuffer_texture: c"glFramebufferTexture2D" (u32, u32, u32, u32, i32);
    framebuffer_status: c"glCheckFramebufferStatus" (u32) -> u32;
    viewport: c"glViewport" (i32, i32, i32, i32);
    create_shader: c"glCreateShader" (u32) -> u32;
    shader_source: c"glShaderSource" (u32, i32, *const *const c_char, *const i32);
    compile_shader: c"glCompileShader" (u32);
    create_program: c"glCreateProgram" () -> u32;
    attach_shader: c"glAttachShader" (u32, u32);
    link_program: c"glLinkProgram" (u32);
    program_param: c"glGetProgramiv" (u32, u32, *mut i32);
    use_program: c"glUseProgram" (u32);
    attrib_pointer: c"glVertexAttribPointer" (u32, i32, u32, u8, i32, *const c_void);
    enable_attrib: c"glEnableVertexAttribArray" (u32);
    draw_arrays: c"glDrawArrays" (u32, i32, i32);
    finish: c"glFinish" ();
    get_error: c"glGetError" () -> u32;
    is_dmabuf: c"gst_is_dmabuf_memory" (*const c_void) -> i32;
    dmabuf_fd: c"gst_dmabuf_memory_get_fd" (*const c_void) -> i32;
}

fn fns() -> Option<&'static Fns> {
    static F: std::sync::OnceLock<Option<Fns>> = std::sync::OnceLock::new();
    F.get_or_init(load).as_ref()
}

/// The file descriptor behind a DMABuf memory
fn dmabuf_fd(f: &Fns, memory: &gst::MemoryRef) -> Option<i32> {
    let p = memory.as_ptr() as *const c_void;
    unsafe { ((f.is_dmabuf)(p) != 0).then(|| (f.dmabuf_fd)(p)) }
}

/// The picture's size on screen: at most `max` across, square pixels, never enlarged
fn fit(w: i32, h: i32, par: (i32, i32), max: i32) -> (i32, i32) {
    let shown = (w as i64 * par.0 as i64 / par.1.max(1) as i64).max(1);
    let out = shown.min(max as i64).max(1);
    (out as i32, ((h as i64 * out + shown / 2) / shown).max(1) as i32)
}

/// Binds a texture and makes it linear, clamped to the edge
unsafe fn sampling(f: &Fns, target: u32, texture: u32) {
    (f.bind_texture)(target, texture);
    for (param, value) in [(0x2801, 0x2601), (0x2800, 0x2601), (0x2802, 0x812F), (0x2803, 0x812F)] {
        (f.tex_param)(target, param, value);
    }
}

struct Painter {
    /// the renderer's context, and ours that shares its textures
    theirs: usize,
    ours: usize,
    /// the decoder's picture, as an external texture
    input: u32,
}

/// One player's pictures: two textures drawn in turns, because the renderer redraws only when the
/// texture changes. They go with the player
#[derive(Default)]
pub struct Output {
    /// one of this player's frames could not be drawn: it goes back to the software path
    pub failed: bool,
    textures: [u32; 2],
    size: [(i32, i32); 2],
    next: usize,
    /// the renderer's context the textures were made for
    context: usize,
}

/// Runs `run` with our context current, then puts the renderer's back
fn within<R>(f: &Fns, ours: usize, theirs: usize, run: impl FnOnce() -> R) -> Option<R> {
    unsafe {
        let dpy = (f.current_display)();
        let (draw, read) = ((f.current_surface)(0x3059), (f.current_surface)(0x305A)); // EGL_DRAW, EGL_READ
        if (f.make_current)(dpy, draw, read, ours) == 0 {
            return None;
        }
        let r = run();
        (f.make_current)(dpy, draw, read, theirs);
        Some(r)
    }
}

fn has(list: *const c_char, name: &str) -> bool {
    !list.is_null() && unsafe { CStr::from_ptr(list) }.to_string_lossy().split(' ').any(|e| e == name)
}

impl Painter {
    /// Only with the renderer's context current, on a GPU that samples NV12 DMABufs
    fn new(f: &Fns, theirs: usize) -> Option<Painter> {
        unsafe {
            let dpy = (f.current_display)();
            let egl = (f.egl_string)(dpy, 0x3055); // EGL_EXTENSIONS
            let gl = (f.gl_string)(0x1F03); // GL_EXTENSIONS
            if !has(egl, "EGL_EXT_image_dma_buf_import_modifiers") || !has(gl, "GL_OES_EGL_image_external") {
                return None;
            }
            let mut formats = [0i32; 128];
            let mut n = 0;
            if (f.formats)(dpy, formats.len() as i32, formats.as_mut_ptr(), &mut n) == 0 || !formats[..(n as usize).min(128)].contains(&NV12) {
                return None;
            }
            // our context takes the renderer's config, so it can sit on the same surfaces
            let (mut id, mut config, mut found) = (0, 0usize, 0);
            (f.query_context)(dpy, theirs, 0x3028, &mut id); // EGL_CONFIG_ID
            if id != 0 {
                (f.choose_config)(dpy, [0x3028, id, 0x3038].as_ptr(), &mut config, 1, &mut found);
            }
            let ours = (f.create_context)(dpy, config, theirs, [0x3098, 2, 0x3038].as_ptr()); // GLES 2
            if ours == 0 {
                return None;
            }
            let mut p = Painter { theirs, ours, input: 0 };
            if within(f, ours, theirs, || p.set_up(f)) != Some(true) {
                (f.destroy_context)(dpy, ours);
                return None;
            }
            Some(p)
        }
    }

    /// Once, in our context: everything stays bound for the draws
    unsafe fn set_up(&mut self, f: &Fns) -> bool {
        let program = (f.create_program)();
        for (kind, source) in [
            (0x8B31, c"attribute vec2 p; varying vec2 uv; void main() { uv = p * 0.5 + 0.5; gl_Position = vec4(p, 0.0, 1.0); }"),
            (0x8B30, c"#extension GL_OES_EGL_image_external : require\nprecision mediump float; uniform samplerExternalOES t; varying vec2 uv; void main() { gl_FragColor = texture2D(t, uv); }"),
        ] {
            let shader = (f.create_shader)(kind);
            (f.shader_source)(shader, 1, &source.as_ptr(), null());
            (f.compile_shader)(shader);
            (f.attach_shader)(program, shader);
        }
        (f.link_program)(program);
        let mut linked = 0;
        (f.program_param)(program, 0x8B82, &mut linked); // GL_LINK_STATUS
        (f.use_program)(program);
        // one triangle that covers the whole target; `p` is the only attribute, so location 0
        static CORNERS: [f32; 6] = [-1.0, -1.0, 3.0, -1.0, -1.0, 3.0];
        (f.attrib_pointer)(0, 2, 0x1406, 0, 0, CORNERS.as_ptr() as *const c_void); // GL_FLOAT
        (f.enable_attrib)(0);
        (f.gen_textures)(1, &mut self.input);
        sampling(f, EXTERNAL, self.input);
        let mut framebuffer = 0;
        (f.gen_framebuffers)(1, &mut framebuffer);
        (f.bind_framebuffer)(0x8D40, framebuffer);
        linked != 0
    }

    fn draw(&mut self, f: &Fns, to: &mut Output, sample: &gst::Sample, max_width: u32) -> Result<slint::Image, String> {
        let odd = || "unexpected frame layout".to_string();
        let caps = sample.caps().and_then(|c| c.structure(0)).ok_or_else(odd)?;
        let (w, h) = (caps.get::<i32>("width").map_err(|_| odd())?, caps.get::<i32>("height").map_err(|_| odd())?);
        let par = caps.get::<gst::Fraction>("pixel-aspect-ratio").map(|p| (p.numer(), p.denom())).unwrap_or((1, 1));
        let color = caps.get::<&str>("colorimetry").ok().and_then(|c| c.parse::<gstreamer_video::VideoColorimetry>().ok());
        let matrix = match color.as_ref().map(|c| c.matrix()) {
            Some(gstreamer_video::VideoColorMatrix::Bt601) => 0x327F,
            Some(gstreamer_video::VideoColorMatrix::Bt2020) => 0x3281,
            Some(gstreamer_video::VideoColorMatrix::Bt709) => 0x3280,
            _ if h >= 720 => 0x3280,
            _ => 0x327F,
        };
        let full = color.is_some_and(|c| c.range() == gstreamer_video::VideoColorRange::Range0_255);
        let buffer = sample.buffer().ok_or_else(odd)?;
        let meta = buffer.meta::<gstreamer_video::VideoMeta>().ok_or("no VideoMeta")?;
        let plane = |i: usize| -> Option<(i32, i32, i32)> {
            let at = *meta.offset().get(i)?;
            let (range, skip) = buffer.find_memory(at..at + 1)?;
            let memory = buffer.peek_memory(range.start);
            let (_, start, _) = memory.sizes();
            Some((dmabuf_fd(f, memory)?, (start + skip) as i32, *meta.stride().get(i)?))
        };
        let ((fd0, off0, pitch0), (fd1, off1, pitch1)) = plane(0).zip(plane(1)).ok_or_else(odd)?;
        let attrs = [
            0x3057, w, 0x3056, h, 0x3271, NV12, // EGL_WIDTH, EGL_HEIGHT, EGL_LINUX_DRM_FOURCC_EXT
            0x3272, fd0, 0x3273, off0, 0x3274, pitch0, // plane 0: fd, offset, pitch
            0x3275, fd1, 0x3276, off1, 0x3277, pitch1, // plane 1
            0x327B, matrix, 0x327C, if full { 0x3282 } else { 0x3283 }, // YUV colour space and range
            0x3038, // EGL_NONE
        ];
        let size = fit(w, h, par, max_width as i32);
        let (theirs, input) = (self.theirs, self.input);
        let out = within(f, self.ours, theirs, || unsafe {
            let dpy = (f.current_display)();
            let image = (f.create_image)(dpy, 0, 0x3270, 0, attrs.as_ptr()); // EGL_LINUX_DMA_BUF_EXT
            if image == 0 {
                return Err(format!("eglCreateImageKHR: EGL error {:#x}", (f.egl_error)()));
            }
            while (f.get_error)() != 0 {}
            if to.context != theirs {
                // this player's first frame on this renderer: two textures of its own
                (f.gen_textures)(2, to.textures.as_mut_ptr());
                for texture in to.textures {
                    sampling(f, TEXTURE_2D, texture);
                }
                (to.context, to.size) = (theirs, [(0, 0); 2]);
            }
            let (i, out) = (to.next, to.textures[to.next]);
            if to.size[i] != size {
                (f.bind_texture)(TEXTURE_2D, out);
                (f.tex_image)(TEXTURE_2D, 0, 0x1908, size.0, size.1, 0, 0x1908, 0x1401, null()); // RGBA bytes
            }
            (f.framebuffer_texture)(0x8D40, 0x8CE0, TEXTURE_2D, out, 0); // colour attachment 0
            (f.bind_texture)(EXTERNAL, input);
            (f.image_target)(EXTERNAL, image);
            (f.viewport)(0, 0, size.0, size.1);
            (f.draw_arrays)(0x0004, 0, 3); // GL_TRIANGLES
            // the decoder takes the buffer back when the sample goes: the GPU must be done with it
            (f.finish)();
            (f.destroy_image)(dpy, image);
            let (error, status) = ((f.get_error)(), (f.framebuffer_status)(0x8D40));
            if error != 0 || status != 0x8CD5 {
                return Err(format!("GL error {error:#x}, framebuffer {status:#x}"));
            }
            (to.size[i], to.next) = (size, 1 - i);
            Ok(out)
        })
        .ok_or("eglMakeCurrent failed")??;
        let texture = NonZeroU32::new(out).ok_or("no texture")?;
        Ok(unsafe { slint::BorrowedOpenGLTextureBuilder::new_gl_2d_rgba_texture(texture, (size.0 as u32, size.1 as u32).into()).build() })
    }
}

/// The painter for the renderer's current context, made on first use
fn with_painter<R>(run: impl FnOnce(&Fns, &mut Painter) -> Option<R>) -> Option<R> {
    thread_local! {
        /// the renderer's context and its painter; None stays, so a GPU is asked only once
        static P: RefCell<Option<(usize, Option<Painter>)>> = const { RefCell::new(None) };
    }
    let f = fns()?;
    let theirs = unsafe { (f.current_context)() };
    if theirs == 0 {
        return None;
    }
    // try_with: a player can be dropped while the thread ends
    P.try_with(|p| {
        let mut p = p.borrow_mut();
        if p.as_ref().is_none_or(|p| p.0 != theirs) {
            // the renderer has a new context: ours for the old one goes
            if let Some((_, Some(old))) = p.take() {
                unsafe { (f.destroy_context)((f.current_display)(), old.ours) };
            }
            *p = Some((theirs, Painter::new(f, theirs)));
        }
        run(f, p.as_mut()?.1.as_mut()?)
    })
    .ok()?
}

/// Whether hardware decoders may hand their buffers over. Asked on the UI thread
pub fn available() -> bool {
    with_painter(|_, _| Some(())).is_some()
}

impl Output {
    /// On the UI thread: the sample's DMABuf as a picture at most `max_width` across
    pub fn image(&mut self, sample: &gst::Sample, max_width: u32) -> Option<slint::Image> {
        if self.failed {
            return None;
        }
        with_painter(|f, p| Some(p.draw(f, self, sample, max_width)))
            .unwrap_or_else(|| Err("no GL context".into()))
            .inspect_err(|why| {
                eprintln!("video: the GPU could not draw the decoder's frame ({why}), using the software path");
                self.failed = true;
            })
            .ok()
    }
}

impl Drop for Output {
    fn drop(&mut self) {
        if self.textures[0] == 0 {
            return;
        }
        with_painter(|f, p| {
            let same = p.theirs == self.context;
            same.then(|| within(f, p.ours, p.theirs, || unsafe { (f.delete_textures)(2, self.textures.as_ptr()) }))
        });
    }
}

/// A decoder gives its DMABufs only to a sink that says it reads VideoMeta
pub fn offer_video_meta(sink: &impl IsA<gst::Element>) {
    if let Some(pad) = sink.static_pad("sink") {
        pad.add_probe(gst::PadProbeType::QUERY_DOWNSTREAM, |_, info| {
            if let Some(gst::PadProbeData::Query(query)) = &mut info.data {
                if let gst::QueryViewMut::Allocation(a) = query.view_mut() {
                    // only for DMABuf: the RGBA path reads rows of the picture's own width
                    let dmabuf = a.get().0.and_then(|c| c.features(0)).is_some_and(|f| f.contains("memory:DMABuf"));
                    if dmabuf {
                        a.add_allocation_meta::<gstreamer_video::VideoMeta>(None);
                    }
                }
            }
            gst::PadProbeReturn::Ok
        });
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn fits_the_width_with_square_pixels() {
        assert_eq!(super::fit(1920, 1080, (1, 1), 720), (720, 405));
        assert_eq!(super::fit(640, 360, (1, 1), 720), (640, 360), "never enlarged");
        assert_eq!(super::fit(720, 576, (16, 15), 720), (720, 540), "anamorphic");
    }
}
