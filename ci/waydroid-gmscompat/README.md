# Waydroid GmsCompat backport (experiment - kept off main)

The sandboxed-Play compatibility layer (GrapheneOS GmsCompat) ported onto
Waydroid's LineageOS base. **Target base: LineageOS 20.0 / Android 13 (A13,
API 33)** - the same base as Waydroid's MAINLINE vendor image on wayne - from
GrapheneOS's last Android 13 release tag `2023100300` (`TQ3A.230901.001`),
built on AOSP `android-13.0.0_r75`. (LineageOS 23.2 / Android 16 and
GrapheneOS A17 are reference sources only; there is no server to build the
full Android image, so this lane stays on its own branch until a build
machine exists.)

This directory holds the plan as executable pieces. Nothing here pretends the
layer is flashable: it is framework code, and the whole point is to build it
into the Waydroid system image.

## Pieces

| file | what it does |
|---|---|
| `gen-series.py` | reads the reference A17 port and writes `series.yaml` (292 patches, 33 repos) |
| `series.yaml` | the ordered patch inventory, each patch mapped to its AOSP repo and GrapheneOS source commit |
| `apply-series.sh` | applies the series to a tree, strictly: a conflict stops that repo and is reported |
| `patch-gate.sh` | clones LineageOS repos at one branch and runs `apply-series.sh` - the cheap "how far is A17 from A16" experiment |
| `selftest.sh` | offline test of `apply-series.sh` on synthetic git repos |
| `extract-a16-layer.py` | derives the layer from GrapheneOS A16 source (release tags) per file: NEW / MERGE / SAME / A17_ONLY |
| `make-layer.sh` | turns an extractor run into the publishable overlay tree + `layer-manifest.tsv`, applying `fixes/` last |
| `apply-layer.sh` | overlays the published layer onto a synced checkout (manifest-driven, idempotent, fails on a missing repo) |
| `fixes/` | hand-reviewed resolutions for the files the 3-way merge could not settle |
| `verify-image.py` | checks a built Waydroid image for the layer, the app, the config, and that Google packages stay unprivileged |
| `manifest.xml` | pinned GrapheneOS projects to add to `.repo/local_manifests/` |
| `product-fragment.mk` | product integration for the GmsCompat app |
| `config-requirements.txt` | classes/methods the config APK names (generated) |
| `../../.github/workflows/waydroid-gmscompat-gate.yml` | CI: selftest + patch gate on free runners; full build only on a self-hosted runner |
| `../../.github/workflows/waydroid-gmscompat-layer.yml` | CI: derive + assemble the layer and publish it as a `gmscompat-layer-<n>` release asset |
| `../../.github/workflows/waydroid-gmscompat-build.yml` | CI: `mode=sync-probe` measures the tree; `mode=build` applies waydroid patches + layer and builds `systemimage` |

## Run it

```sh
# offline: the applier's own test
ci/waydroid-gmscompat/selftest.sh

# regenerate the inventory (needs a clone of the reference port)
git clone --depth 1 https://github.com/coffeegrind123/cancunf-lineage24-hardened /tmp/port
python3 ci/waydroid-gmscompat/gen-series.py --port /tmp/port --out ci/waydroid-gmscompat/series.yaml

# the gate: apply the core series to an A16 LineageOS tree (needs disk + network)
ci/waydroid-gmscompat/patch-gate.sh --work /tmp/gate --base lineage-23.2

# verify a built image
ci/waydroid-gmscompat/verify-image.py --search out/
```

## Decision summary

- Rebuilding the framework on GitHub Actions: the **patch gate** fits a free
  runner; the **full build** (~300 GB, hours) does not - it needs a
  self-hosted/large runner.
- Flashable like NikGApps: only the Play payload can be. The layer must be in
  the image; a zip can never carry it (verified, see the skill).
- Backport: A17 -> A16 is one release, with Waydroid's own base as the target.
  The patch gate measures the real conflicts repo by repo.

Full reasoning and sources: `docs/waydroid-gmscompat-feasibility.md`.

## Base correction (2026-12-24)

The target is **LineageOS 20.0 / Android 13**, not A16: the vendor image this
phone runs comes from `ota.waydro.id/vendor/waydroid_arm64/MAINLINE.json`, whose
newest entry is `lineage-20.0-20261022-MAINLINE`, and the card keeps that vendor
image. GrapheneOS's Android 13 source exists as release tags; the last A13
release is `2023100300` (`TQ3A.230901.001`), built on AOSP
`android-13.0.0_r75`. `sn-00-x/lineage-gmscompat`, quoted in the card, is a
LineageOS 18.1 / microG series from 2021 and is not an API 33 port.

Derive the layer for that base with:

```sh
python3 ci/waydroid-gmscompat/extract-a16-layer.py --port /tmp/port \
  --tag 2023100300 --aosp-ref android-13.0.0_r75 --base lineage-20.0 \
  --out a13-layer --materialize a13-tree
ci/waydroid-gmscompat/make-layer.sh --report a13-layer/report.tsv \
  --tree a13-tree --out layer --fixes ci/waydroid-gmscompat/fixes
```

Measured on 2026-12-24: 579 files -> 84 copied, 106 take-GrapheneOS, 45 clean
merges, 12 conflicts, 33 take-LineageOS, 90 identical, 209 A17-only.
