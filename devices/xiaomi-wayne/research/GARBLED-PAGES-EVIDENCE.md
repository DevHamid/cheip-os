# Garbled-pages evidence plan — evidence pattern (2026-12-27)

The A/B capture script notes "nothing on this image can grab the linuxkms scanout; use a phone photo" — so the **evidence pattern is two-part**:

1. **Shell screenshot** (`grim`/`wayland-screenshot` on the renderer's own buffer) — renderer-accurate; shows what the shell drew (glyph placement + color).
2. **Panel photo** (phone camera, aligned to the panel) — scanout ground truth; shows what actually hit the LCD.

If the shell screenshot shows correct text but the photo shows scrambled glyphs → the bug is in the **scanout/display pipeline** (FemtoVG draw correct → DRM/KMS composition wrong). If both show the same scramble → the bug is in the **renderer** (FemtoVG drew wrong). That A/B separates renderer vs scanout without a device capture path.

(From the interrupted worker deleg_cd5f7f2b task-0; the full on-device plan re-dispatching as deleg_4fcfb39f task-9.)
