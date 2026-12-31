#!/usr/bin/env python3
"""A512 2D-blitter copy A/B probe (freedreno / Adreno 512) -- ctypes, no compiler.

Exercises the operation MR 45483 changes: a GPU surface-to-surface copy routed
through freedreno's blitter (CP_BLIT_0_OP(BLIT_OP_COPY) on 26.3.x; BLIT_OP_SCALE
after the fix). The A512 blit engine silently ignores the copy, so the check is
the destination pixels, not the GL return code.

Self-checks run first (context up, texture upload/readback, glClear round trip);
copy verdicts are only reported when those pass, otherwise the probe declares
INVALID and exits 2.

  python3 a512-blit-probe.py           # glCopyTexSubImage2D + glBlitFramebuffer (+ glCopyImageSubData)
  python3 a512-blit-probe.py --gl2     # glCopyTexSubImage2D only
Exit: 0 all copies correct, 1 copy silently dropped, 2 probe self-check failed.
"""
import ctypes
import ctypes.util
import sys

# --- EGL ---------------------------------------------------------------------
EGL_PLATFORM_SURFACELESS_MESA = 0x31DD
EGL_OPENGL_ES_API = 0x30A0
EGL_NONE = 0x3038
EGL_RENDERABLE_TYPE = 0x3040
EGL_OPENGL_ES2_BIT = 0x0004
EGL_OPENGL_ES3_BIT = 0x0040
EGL_SURFACE_TYPE = 0x3033
EGL_PBUFFER_BIT = 0x0001
EGL_RGBA = 0x3024
EGL_WIDTH = 0x3057
EGL_HEIGHT = 0x3056
EGL_CONTEXT_CLIENT_VERSION = 0x3098
EGL_NO_SURFACE = ctypes.c_void_p(0)
EGL_NO_CONTEXT = ctypes.c_void_p(0)
EGL_DEFAULT_DISPLAY = ctypes.c_void_p(0)

# --- GL ----------------------------------------------------------------------
GL_TEXTURE_2D = 0x0DE1
GL_RGBA = 0x1908
GL_UNSIGNED_BYTE = 0x1401
GL_RGBA8 = 0x8058
GL_FRAMEBUFFER = 0x8D40
GL_READ_FRAMEBUFFER = 0x8CA8
GL_DRAW_FRAMEBUFFER = 0x8CA9
GL_COLOR_ATTACHMENT0 = 0x8CE0
GL_FRAMEBUFFER_COMPLETE = 0x8CD5
GL_TEXTURE_MIN_FILTER = 0x2801
GL_TEXTURE_MAG_FILTER = 0x2800
GL_TEXTURE_WRAP_S = 0x2802
GL_TEXTURE_WRAP_T = 0x2803
GL_NEAREST = 0x2600
GL_CLAMP_TO_EDGE = 0x812F
GL_NO_ERROR = 0
GL_COLOR_BUFFER_BIT = 0x4000
GL_RENDERER = 0x1F01

W = H = 64


def src_pattern():
    """8x8 checkerboard: opaque red / opaque blue."""
    px = bytearray()
    for y in range(H):
        for x in range(W):
            px += bytes((255, 0, 0, 255)) if ((x // 8) + (y // 8)) % 2 == 0 else bytes((0, 0, 255, 255))
    return bytes(px)


def stale_pattern():
    """Prefill that differs from both source colours: opaque green."""
    return bytes((0, 255, 0, 255)) * (W * H)


class GL:
    """EGL surfaceless GLES context with explicit ctypes signatures everywhere
    (on aarch64 an undeclared float/pointer arg silently becomes garbage)."""

    def __init__(self, gl3=True):
        egl = ctypes.CDLL(ctypes.util.find_library("EGL") or "libEGL.so.1")
        gl = ctypes.CDLL(ctypes.util.find_library("GLESv2") or "libGLESv2.so.2")
        self.egl, self.gl = egl, gl
        V, U, I, F = ctypes.c_void_p, ctypes.c_uint, ctypes.c_int, ctypes.c_float

        getdpy = getattr(egl, "eglGetPlatformDisplay", None) or egl.eglGetPlatformDisplayEXT
        getdpy.restype = V
        getdpy.argtypes = [U, V, ctypes.POINTER(ctypes.c_long)]
        egl.eglInitialize.argtypes = [V, ctypes.POINTER(I), ctypes.POINTER(I)]
        egl.eglBindAPI.argtypes = [U]
        egl.eglChooseConfig.argtypes = [V, ctypes.POINTER(I), ctypes.POINTER(V), I, ctypes.POINTER(I)]
        egl.eglCreateContext.restype = V
        egl.eglCreateContext.argtypes = [V, V, V, ctypes.POINTER(I)]
        egl.eglMakeCurrent.argtypes = [V, V, V, V]
        egl.eglCreatePbufferSurface.restype = V
        egl.eglCreatePbufferSurface.argtypes = [V, V, ctypes.POINTER(I)]

        self.dpy = getdpy(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, None)
        if not self.dpy:
            raise RuntimeError("eglGetPlatformDisplay(SURFACELESS) returned NULL")
        maj, mnr = I(), I()
        if not egl.eglInitialize(self.dpy, ctypes.byref(maj), ctypes.byref(mnr)):
            raise RuntimeError("eglInitialize failed")
        self.version = f"{maj.value}.{mnr.value}"
        if not egl.eglBindAPI(EGL_OPENGL_ES_API):
            raise RuntimeError("eglBindAPI(GLES) failed")
        cfg_attr = (I * 7)(EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
                           EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT if gl3 else EGL_OPENGL_ES2_BIT,
                           EGL_RGBA, 8, EGL_NONE)
        cfg, n = V(), I()
        if not egl.eglChooseConfig(self.dpy, cfg_attr, ctypes.byref(cfg), 1, ctypes.byref(n)) or n.value < 1:
            raise RuntimeError("eglChooseConfig found no config")
        ctx_attr = (I * 3)(EGL_CONTEXT_CLIENT_VERSION, 3 if gl3 else 2, EGL_NONE)
        self.ctx = egl.eglCreateContext(self.dpy, cfg, EGL_NO_CONTEXT, ctx_attr)
        if not self.ctx:
            raise RuntimeError("eglCreateContext failed")
        if not egl.eglMakeCurrent(self.dpy, EGL_NO_SURFACE, EGL_NO_SURFACE, self.ctx):
            pb_attr = (I * 5)(EGL_WIDTH, 1, EGL_HEIGHT, 1, EGL_NONE)
            surf = egl.eglCreatePbufferSurface(self.dpy, cfg, pb_attr)
            if not surf or not egl.eglMakeCurrent(self.dpy, surf, surf, self.ctx):
                raise RuntimeError("eglMakeCurrent failed (no surfaceless, no pbuffer)")

        for fn in ("glGenTextures", "glGenFramebuffers"):
            getattr(gl, fn).restype = U
            getattr(gl, fn).argtypes = [I, ctypes.POINTER(U)]
        gl.glBindTexture.argtypes = [U, U]
        gl.glTexImage2D.argtypes = [U, I, I, I, I, I, U, U, V]
        gl.glTexParameteri.argtypes = [U, U, I]
        gl.glBindFramebuffer.argtypes = [U, U]
        gl.glFramebufferTexture2D.argtypes = [U, U, U, U, I]
        gl.glCheckFramebufferStatus.restype = U
        gl.glCheckFramebufferStatus.argtypes = [U]
        gl.glReadPixels.argtypes = [I, I, I, I, U, U, V]
        gl.glClearColor.argtypes = [F, F, F, F]
        gl.glClear.argtypes = [U]
        gl.glFinish.argtypes = []
        gl.glGetError.restype = U
        gl.glGetError.argtypes = []
        gl.glGetString.restype = ctypes.c_char_p
        gl.glGetString.argtypes = [U]
        gl.glCopyTexSubImage2D.argtypes = [U, I, I, I, I, I, I, I]
        gl.glBlitFramebuffer.argtypes = [I, I, I, I, I, I, I, I, U, U]
        if hasattr(gl, "glCopyImageSubData"):
            gl.glCopyImageSubData.argtypes = [U, U, I, I, I, I, U, U, I, I, I, I, I, I, I]
        else:
            gl.glCopyImageSubData = None

        self.renderer = (gl.glGetString(GL_RENDERER) or b"?").decode()

    def glerr(self, where):
        e = self.gl.glGetError()
        if e != GL_NO_ERROR:
            print(f"    GL error 0x{e:x} after {where}")
        return e

    def tex(self, pixels):
        t = ctypes.c_uint(0)
        self.gl.glGenTextures(1, ctypes.byref(t))
        self.gl.glBindTexture(GL_TEXTURE_2D, t.value)
        buf = ctypes.create_string_buffer(pixels, len(pixels))
        self.gl.glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, W, H, 0, GL_RGBA, GL_UNSIGNED_BYTE, buf)
        for pname, val in ((GL_TEXTURE_MIN_FILTER, GL_NEAREST), (GL_TEXTURE_MAG_FILTER, GL_NEAREST),
                           (GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE), (GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE)):
            self.gl.glTexParameteri(GL_TEXTURE_2D, pname, val)
        self.glerr("glTexImage2D")
        self.gl.glBindTexture(GL_TEXTURE_2D, 0)
        return t.value

    def fbo(self, tex):
        f = ctypes.c_uint(0)
        self.gl.glGenFramebuffers(1, ctypes.byref(f))
        self.gl.glBindFramebuffer(GL_FRAMEBUFFER, f.value)
        self.gl.glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, tex, 0)
        st = self.gl.glCheckFramebufferStatus(GL_FRAMEBUFFER)
        if st != GL_FRAMEBUFFER_COMPLETE:
            raise RuntimeError(f"FBO incomplete: 0x{st:x}")
        return f.value

    def read(self, fbo):
        out = ctypes.create_string_buffer(W * H * 4)
        self.gl.glBindFramebuffer(GL_FRAMEBUFFER, fbo)
        self.gl.glReadPixels(0, 0, W, H, GL_RGBA, GL_UNSIGNED_BYTE, out)
        self.glerr("glReadPixels")
        return out.raw

    def clear(self, fbo, rgba):
        self.gl.glBindFramebuffer(GL_FRAMEBUFFER, fbo)
        self.gl.glClearColor(*rgba)
        self.gl.glClear(GL_COLOR_BUFFER_BIT)
        self.gl.glFinish()
        self.glerr("glClear")


def selftest(gl: GL) -> bool:
    """Context, upload, readback and clear must all be exact before any verdict."""
    print("[self-check]")
    t = gl.tex(src_pattern())
    f = gl.fbo(t)
    same = gl.read(f) == src_pattern()
    print(f"  texture upload -> readback identical: {same}")
    gl.clear(f, (0.0, 1.0, 0.0, 1.0))
    clr = gl.read(f) == stale_pattern()
    print(f"  glClear(0,1,0,1) -> readback identical: {clr}")
    return bool(same and clr)


def copy_test(gl: GL, label: str, mode: str) -> bool:
    want = src_pattern()
    src = gl.tex(src_pattern())
    src_fbo = gl.fbo(src)
    dst = gl.tex(stale_pattern())
    dst_fbo = gl.fbo(dst)

    if mode == "copytex":
        gl.gl.glBindFramebuffer(GL_FRAMEBUFFER, src_fbo)
        gl.gl.glBindTexture(GL_TEXTURE_2D, dst)
        gl.gl.glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, W, H)
        gl.gl.glBindTexture(GL_TEXTURE_2D, 0)
    elif mode == "blit":
        gl.gl.glBindFramebuffer(GL_READ_FRAMEBUFFER, src_fbo)
        gl.gl.glBindFramebuffer(GL_DRAW_FRAMEBUFFER, dst_fbo)
        gl.gl.glBlitFramebuffer(0, 0, W, H, 0, 0, W, H, GL_COLOR_BUFFER_BIT, GL_NEAREST)
    elif mode == "copyimagedata":
        gl.gl.glBindFramebuffer(GL_FRAMEBUFFER, 0)
        gl.gl.glCopyImageSubData(src, GL_TEXTURE_2D, 0, 0, 0, 0,
                                 dst, GL_TEXTURE_2D, 0, 0, 0, 0, W, H, 1)
    gl.gl.glFinish()
    err = gl.glerr(label)
    got = gl.read(dst_fbo)
    if got == want:
        print(f"  [{label}] PASS: destination matches the source pattern")
        return True
    state = "destination still holds the stale prefill" if got == stale_pattern() else \
            f"{sum(1 for a, b in zip(got, want) if a != b)} of {len(want)} bytes differ"
    print(f"  [{label}] FAIL: copy did not reproduce the source ({state})")
    print(f"      glGetError=0x{err:x} got={got[:8].hex()} want={want[:8].hex()}")
    return False


def main():
    gl3 = "--gl2" not in sys.argv
    try:
        gl = GL(gl3=gl3)
    except Exception as exc:
        print(f"RESULT: INVALID (context setup failed: {exc})")
        return 2
    print(f"EGL {gl.version} renderer: {gl.renderer}  (GLES{3 if gl3 else 2})")
    if not selftest(gl):
        print("RESULT: INVALID (probe self-check failed — copy verdicts would be meaningless)")
        return 2
    results = [copy_test(gl, "glCopyTexSubImage2D", "copytex")]
    if gl3:
        results.append(copy_test(gl, "glBlitFramebuffer", "blit"))
        if gl.gl.glCopyImageSubData is not None:
            results.append(copy_test(gl, "glCopyImageSubData", "copyimagedata"))
    ok = all(results)
    print("RESULT:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
