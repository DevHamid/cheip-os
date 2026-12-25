# Cheip OS patch: shell vendor crate `i-slint-backend-linuxkms 1.19.1`

## Why

Hotfix for the Wayne owner report "UI resolution wrong + touch dead" (t_95e62a85).
The shell turns the screen (auto-rotate) in one place and reads the rotation for
touch mapping in another; they could disagree, and a stale rotation with an
untransformed touch mapping makes the picture and the touch point disagree - the
screen looks wrong and taps land nowhere. The vendored backend had exactly that
split: rendering used `runtime_rotation() || self.rotation` (the latter from
`SLINT_KMS_ROTATION`), touch used `runtime_rotation().unwrap_or_default()` (always
`NoRotation` unless auto-rotate ran). One source of truth now.

## What changed

- `display.rs`: new `effective_rotation()` - `runtime_rotation()` wins over the
  power-on `SLINT_KMS_ROTATION` value; exactly the rotation the renderer draws
  with.
- `fullscreenwindowadapter.rs`: `current_rotation()` now calls `effective_rotation()`
  instead of `runtime_rotation().unwrap_or(self.rotation)`.
- `calloop_backend/input.rs`: touch Down and Motion transform with
  `effective_rotation()` instead of `runtime_rotation().unwrap_or_default()`.
- `lib.rs`: a renderer that fails in the `try_skia_then_femtovg_then_software`
  fallback now logs why (`slint linuxkms backend: <name> renderer failed: <err>`)
  instead of falling silently to FemtoVG.

## Cost / how to drop back

None beyond the vendor diff itself. To revert to crates.io: remove these files'
changes, delete the `[patch.crates-io]` line for `i-slint-backend-linuxkms` in
`shell/Cargo.toml`, restore `source` + `checksum` in `shell/Cargo.lock` for that
package.

## Verification

No rust toolchain on this host; the change compiles in CI via
`.github/workflows/shell-dev.yml` (`workflow_dispatch`, `ref = <branch>`,
`CHEIP_FEATURES: device`, `scripts/cross-shell.sh`). The touch transform is pure
unit-testable logic: `screen_to_window` already has tests in `display.rs`.
