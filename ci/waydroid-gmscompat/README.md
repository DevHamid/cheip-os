# Waydroid GmsCompat backport

The sandboxed-Play compatibility layer (GrapheneOS GmsCompat) ported onto
Waydroid's LineageOS base, with the target base being Waydroid's newest line
(`dev/lineage-23.2`, Android 16).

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
| `verify-image.py` | checks a built Waydroid image for the layer, the app, the config, and that Google packages stay unprivileged |
| `manifest.xml` | pinned GrapheneOS projects to add to `.repo/local_manifests/` |
| `product-fragment.mk` | product integration for the GmsCompat app |
| `config-requirements.txt` | classes/methods the config APK names (generated) |
| `../../.github/workflows/waydroid-gmscompat-gate.yml` | CI: selftest + patch gate on free runners; full build only on a self-hosted runner |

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
