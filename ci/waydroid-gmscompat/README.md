# Waydroid GmsCompat backport — target: LineageOS 20 / Android 13

The sandboxed-Play compatibility layer (GrapheneOS GmsCompat) ported onto
Waydroid's LineageOS base, so a Waydroid system image can run Google-signed
Play services and Play Store without special privileges. Nothing here pretends
the layer is flashable: it is framework code, and the whole point is to build
it into the Waydroid system image.

## Base

The target is **LineageOS 20.0 / Android 13 (API 33)**:

- The phone's vendor image stays `ota.waydro.id` MAINLINE (`lineage-20.0-20261022-MAINLINE`), so the system image must be API 33.
- Every Play package on apps.grapheneos.org is minSdk 31 → A13 is the right floor.
- GrapheneOS Android 13 source exists as release tags: `2023100300` = `TQ3A.230901.001` (last A13), ancestor AOSP `android-13.0.0_r75`.
- `sn-00-x/lineage-gmscompat`, quoted in the card, is a LineageOS 18.1 / microG series from 2021 — not an API 33 port, not used.

The card's piece list (`GmsCompatLib`, `IGmsCompatLib`, `AppCompatConfig`,
`AppStore`, `vanadium`) describes GrapheneOS's **A14+** shape. At A13 there is
no `GmsCompatLib` and no `IGmsCompatLib` (verified against the tagged source):
the compat implementation is **in-framework** (`android.app.compat.gms.GmsCompat`,
`com.android.internal.gmscompat.*`, `Binder`, `Instrumentation`,
`ActivityThread` hooks) and the Play side talks to the `GmsCompat` app over
`RpcProvider`. Layer-5+ is built for A13 on that basis; see the audit below.

## Pieces

| file | what it does |
|---|---|
| `layerlib.py` | shared static index/resolver for the overlay tree (classes, imports, GOS-namespace symbols) |
| `close-deps.py` | adds GrapheneOS files the merge references but never mapped (dependency closure, fetched from the tag the layer derives from; iterates to a fixed point) |
| `audit-layer.py` | static audit: manifest <-> files, unresolved symbols, product glue vs `product-fragment.mk`/`external-modules.txt`, compat entry points present **and called** |
| `integrate-product.sh` | copies `product-fragment.mk` into `device/waydroid/waydroid/gmscompat.mk` and adds one inherit line to `device.mk`; refuses if the product never inherits `device.mk` |
| `gen-series.py` / `series.yaml` | patch inventory from the reference A17 port (kept for reference; A13 uses the per-file layer, not the series) |
| `extract-a16-layer.py` | per-file derivation of the layer from GrapheneOS release tags (3-way merge with the AOSP ancestor) |
| `make-layer.sh` | turns an extractor run into the publishable overlay tree + `layer-manifest.tsv`, applying `fixes/` last |
| `apply-layer.sh` | overlays the published layer onto a synced checkout (manifest-driven, idempotent, fails on a missing repo) |
| `fixes/` | hand-reviewed resolutions for the files the 3-way merge could not settle |
| `verify-image.py` | checks a built Waydroid image for the layer, the app, the config, and that Google packages stay unprivileged |
| `manifest.xml` | pinned GrapheneOS projects to add to `.repo/local_manifests/` |
| `product-fragment.mk` | product integration for the GmsCompat app |
| `external-modules.txt` | product packages the base must supply (empty: `GmsCompat` is the only one and the layer provides it) |
| `.github/workflows/waydroid-gmscompat-layer.yml` | CI: derive + assemble + close + audit the layer; publish as `gmscompat-layer-<n>` release asset |
| `.github/workflows/waydroid-gmscompat-build.yml` | CI: `mode=sync-probe` measures the tree; `mode=build` applies waydroid patches + layer + product fragment, gates `GmsCompat` in `PRODUCT_PACKAGES`, then `m systemimage` |

## Run it

```sh
# static audit of an extracted layer (published or local): fast, offline after
# the tarball is downloaded; exits nonzero if the layer cannot compile
ci/waydroid-gmscompat/audit-layer.py --layer <dir> --strict

# dependency closure on a local copy of the layer (fetches missing GOS files
# from GitHub at --tag; add those files to fixes/ or rerun the layer CI)
ci/waydroid-gmscompat/close-deps.py --layer <copy> --tag 2023100300

# verify a built Waydroid image
ci/waydroid-gmscompat/verify-image.py --search out/
```

## How the CI calls these scripts

Every helper is `100755` in git **and** invoked through its interpreter
(`python3 …`, `bash …`) in both workflows. A checkout that lost an executable
bit then still runs the pipeline; the layer workflow's first branch run died
with `Permission denied` (exit 126) on exactly that before the modes were fixed.

The `run:` steps do not inherit `pipefail` (this repo's steps log
`shell: /usr/bin/bash -e {0}`), so every step whose output is piped through
`tee`/`tail` sets `set -euo pipefail` itself. Without it a failing
`audit-layer.py` or `verify-image.py` reported green behind the pipe — the
step that produces the image evidence is the one that matters most.
`integrate-product.sh` is called as `bash ../ci/…` from inside the Android
checkout (the `ci/` tree is a sibling of `android/`, not a child), and the step
asserts its own post-conditions: `gmscompat.mk` exists and `device.mk` carries
the inherit line.

## Decision summary

- **Rebuilding the framework on GitHub Actions does not fit a free runner.**
  Measured 2026-12-24 (run 51669369526, lineage-20.0, ubuntu-24.04): sync 615 s,
  `.repo` 26 GB, checkout 78 GB, 3 GB free left on the 145 GB disk; on 4 vCPU a
  full A13 source build takes multiple hours against the 6 h job cap. `mode=build`
  needs a larger or self-hosted runner (`>= 250 GB disk`, `>= 8 h`), dispatched as
  `gh workflow run waydroid-gmscompat-build.yml -f mode=build -f runner=<label>`.
- **Patch gate fits a free runner** (`waydroid-gmscompat-gate.yml`): selftest +
  series-application on synced LineageOS repos, per-repo clean/conflict report.
- **The layer must be in the image.** A zip payload (NikGApps-style) can never
  carry it: the compat code is framework code. No waydroid fork; only the image
  content changes.
- Layer `gmscompat-layer-7` is published on `DevHamid/cheip-os` (run
  51710481854, 380 manifest rows, sha256 verified after download). It is the
  first layer that carries the dependency closure, so `framework-minus-apex`
  has everything it imports; `audit-layer.py --strict` on the extracted release
  exits 0 with 13/13 mechanism checks. Layer-5 (run 51673874889, 376 rows) is
  kept only as the pre-closure reference.

## Evidence the build is expected to produce

- build log: `get_build_var PRODUCT_PACKAGES` lists `GmsCompat` (product gate in
  `waydroid-gmscompat-build.yml`), plus the `m systemimage` log line.
- on the phone: `pm path app.grapheneos.gmscompat` and
  `dumpsys package app.grapheneos.gmscompat | grep -E "versionCode|signatures"`;
  Play Store reaching its sign-in page inside Waydroid.

Full reasoning and sources: `docs/waydroid-gmscompat-feasibility.md`.
