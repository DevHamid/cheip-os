# Cheip OS patch on femtovg 0.28.0

Vendored only for this change; drop the directory and the
`femtovg = { path = "vendor/femtovg-0.28.0" }` line in
`[patch.crates-io]` (`shell/Cargo.toml`) to go back to crates.io.

Upstream crate: `femtovg 0.28.0`, sha256
`bdd6dfbb6f827356c8a284b9b7ab83828d6d630fe5457aa59f56092ee49f407a`
(unchanged files are the crates.io tarball as-is).

## The patch: LRU eviction of the persistent glyph atlas

`GlyphAtlas` keeps `rendered_glyphs` and `glyph_textures` for the lifetime of
the `Canvas`, and `find_texture_or_alloc()` (`src/text.rs`) only ever appends a
new 512x512 RGBA8 atlas (1 MiB) when no existing one has room. Upstream never
frees an atlas. Two consequences:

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

The initial Cheip patch capped the atlas at 32 (`MAX_GLYPH_ATLASES`) and
cleared the whole atlas on overflow. That stopped unbounded growth but
**thrashed**: the next frame re-rasterised every glyph, a visible hiccup, and
the text that the owner still saw missing ('Ac e ibil t') proved a full reset
does not save a glyph that a cap's frame already failed to place.

This patch replaces the whole-atlas reset with **LRU eviction**:

* `FontTexture` gains `last_used: Cell<u64>`, touched per frame.
* `GlyphAtlas` gains a monotonically increasing `frame` clock
  (`Canvas::frame()` is never invoked by upstream).
* `render_atlas()` touches the atlas each time a cached glyph in it is drawn.
* At the end of both `flush()`/`flush_to_output()` implementations, once the
  atlas count is at the cap, `evict_to(MAX_GLYPH_ATLASES - 1)` frees only the
  **coldest** atlas (smallest `last_used`). Glyphs that lived in the freed
  atlas are dropped from `rendered_glyphs`; surviving glyphs are reindexed.
  Hot glyphs stay resident; only rarely used atlases churn.

Files touched:

* `src/text.rs` — `FontTexture.last_used`, `GlyphAtlas.frame`, `begin_frame()`,
  `touch_texture()`, `evict_one_lru()`, `evict_to()`; mark new atlases as
  touched at allocation.
* `src/lib.rs` — both `flush()`/`flush_to_output()` call `begin_frame()` then
  `evict_to()` at the cap instead of `clear()`.

Cost: at most 32 MiB of glyph textures live (unchanged from the cap), churn is
now per-atlas, and the re-rasterisation burst is limited to the evicted cold
glyphs, not the whole face. The eviction reuses `Canvas::delete_image`, which
defers the GL deletion to the next flush's `release_pending_images()`.

Verified: the crate compiles clean under `cargo check --no-default-features`;
the eviction policy is exercised by a standalone model of the exact algorithm
(evict coldest, drop its glyphs, reindex) over a 5000-frame simulated session —
hot glyphs all survive, cold resident set stays bounded, and no stale
`texture_index` escapes. The on-device glyph-dropout check is owned by QC
board `t_d3f8f433`.

Nothing else was changed: the silent-`glTexImage2D`-failure and the
`debug = cfg!(debug_assertions)` gate in `renderer/opengl.rs` are untouched.

## Re-landed on current main (t_8eb5e841, 2026-12-27)

The LRU patch sat unmerged on `ui-femtovg-atlas` (commits `71b4eba4`,
`9ae785e8`) and was absent from `main`: `shell/Cargo.toml` patched only
`i-slint-backend-linuxkms`, `i-slint-renderer-skia` and `smithay`, so the
shipped shell linked stock femtovg 0.28.0. Branch
`orch/t_8eb5e841-femtovg-atlas-lru` brings the same crate and the
`femtovg = { path = "vendor/femtovg-0.28.0" }` patch line onto current
`origin/main` (the only `Cargo.lock` edit is dropping the `source`/`checksum`
lines of the `femtovg` entry, matching the old branch). No code change since
`9ae785e8`; **not built or run yet** — it is the run 6 candidate of
`devices/xiaomi-wayne/research/GLYPH-EXPERIMENT-MATRIX.md` and needs a shell
CI build (`device` features keep femtovg) before the on-phone A/B.
