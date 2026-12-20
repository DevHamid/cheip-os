# Cheip OS patch on femtovg 0.28.0

Vendored only for this change; drop the directory and the
`femtovg = { path = "vendor/femtovg-0.28.0" }` line in
`[patch.crates-io]` (`shell/Cargo.toml`) to go back to crates.io.

Upstream crate: `femtovg 0.28.0`, sha256
`bdd6dfbb6f827356c8a284b9b7ab83828d6d630fe5457aa59f56092ee49f407a`
(unchanged files are the crates.io tarball as-is).

## The patch: cap the persistent glyph atlas

`GlyphAtlas` keeps `rendered_glyphs` and `glyph_textures` for the lifetime of
the `Canvas`, and `find_texture_or_alloc()` (`src/text.rs`) only ever appends a
new 512x512 RGBA8 atlas (1 MiB) when no existing one has room. Nothing frees
an atlas: `clear()` exists but only the `debug_inspector` API and the
*ephemeral* atlas call it. Two consequences:

* the atlas grows with every distinct `(glyph, font, size, line width, mode,
  subpixel bucket, variation)` the process ever draws. On the phone the shell
  runs at `SLINT_SCALE_FACTOR=3` and every `animate x` on text sweeps the 21
  subpixel buckets, so one pass over the screens costs tens of MiB that are
  never returned;
* an atlas the GL driver refused to back is invisible: `GlTexture::new()`
  never looks at `glTexImage2D`'s result and `check_error()` is compiled out of
  release builds, so the incomplete texture is pushed as a good atlas and every
  glyph cached in it draws nothing, permanently (`mask.x` of an incomplete
  texture is 0). Symptom: a fresh shell is clean, the same process loses more
  and more letters, a restart fixes it.

The patch, in `src/text.rs` and both `flush()` implementations in `src/lib.rs`:

```rust
// text.rs
pub(crate) const MAX_GLYPH_ATLASES: usize = 32;

// lib.rs, after the ephemeral atlas is cleared at the end of flush()
let atlases = self.glyph_atlas.glyph_textures.borrow().len();
if atlases >= text::MAX_GLYPH_ATLASES {
    let atlas = self.glyph_atlas.clone();
    atlas.clear(self);
}
```

`clear()` also empties `rendered_glyphs`, so a glyph that failed placement
(`Option<RenderedGlyph>::None`, cached forever upstream) is retried.

Cost: 32 MiB of glyph textures at most (upstream: unbounded). At the cap the
frame that trips it still draws from the old atlases, and `clear()` only
defers the image deletions (`Canvas::delete_image` →
`defer_image_deletion`, released by `release_pending_images()` in the next
flush), so the peak is 2x the cap and there is no visible glitch; the price is
one re-rasterisation burst (a few tens of ms on an Adreno 330) per 32 MiB of
glyph variety.

Nothing else was changed: the silent-`glTexImage2D`-failure and the
`debug = cfg!(debug_assertions)` gate in `renderer/opengl.rs` are untouched.
