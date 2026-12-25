# CI execution plan: LineageOS 20 sync + Waydroid system image

Scope: a full `repo sync` of LineageOS 20 (`lineage-20.0`, Android 13) with
Waydroid's local manifest, then `m systemimage` to produce the
`waydroid_arm64` system image. This is the build the sandboxed-Play lane needs;
the lane's workflow lives on branch `waydroid-sandboxed`
(`.github/workflows/waydroid-gmscompat-build.yml`), not on `main` (moved off in
`7144ff0`). This document is the sizing and execution contract for that build.

Everything below is grounded in one measured run, not estimates, unless marked
"estimate".

## 1. Ground truth (measured)

Run `51669369526`, `mode=sync-probe`, `lineage-20.0`, `ubuntu-24.04`, shallow
(`--depth 1`, `-j4`), 2026-12-24:

| quantity | measured |
|---|---|
| runner | 4 vCPU, 15 GB RAM, 145 GB disk, 89 GB free after freeing the image |
| hosted job cap | 6 h (360 min) |
| sync wall time | 615 s (~10 min) |
| `.repo` | 26 GB |
| checkout | 78 GB |
| tree total | 104 GB |
| free after sync | 3 GB (`SYNC_DONE free_gb=3`) |
| larger hosted runners | `ubuntu-latest-4-cores`, `ubuntu-latest-8-cores` queue forever: the account has none |

Earlier planning note in `devices/xiaomi-wayne/PROGRESS.md`: ~300 GB and ~5 h
for the source build; `ci/waydroid-gmscompat/README.md` says the full build
"needs a self-hosted/large runner (~300 GB, hours)". The sync probe shows the
tree alone already exceeds the hosted disk, so a 4-core hosted run is out on
disk before time even matters.

## 2. Sizing decision

| resource | minimum | recommended | rationale |
|---|---|---|---|
| free disk before sync | **400 GB** (hard fail below) | 500 GB | 104 GB tree + 160-200 GB `out/` for `systemimage` + 20-40 GB ccache + 5 GB artifact staging + 40 GB tmp/headroom |
| RAM | 16 GB | 32 GB | 15 GB on the hosted runner is the floor; `-j8` on 16 GB can OOM ninja |
| CPU | 8 vCPU | 16 vCPU | 4 vCPU works but turns a 5 h build into 8-12 h |
| job timeout | **600 min** | 720 min | 10-15 min sync + patch apply + 4-7 h cold build + verify/upload |
| swap | 8 GB | 16 GB | covers ninja link spikes at -j8 |

**Runner label:** `runs-on: [self-hosted, linux, x64, cheip-android]`.

**A self-hosted runner is required.** The account has no larger hosted runners
(they stay queued, measured), and the free `ubuntu-24.04` runner has 89 GB free
against a 104 GB tree and a 360 min cap against a 4-7 h build. A long timeout
alone is not enough: GitHub's hosted runners cannot raise the 360 min cap or the
145 GB disk, so both the timeout *and* the runner have to be self-hosted. The
label above is new: no self-hosted runner is registered on the repo today, so
the job will queue until one is registered with exactly the labels
`self-hosted`, `linux`, `x64`, `cheip-android`. The preflight step enforces the
numbers so a mislabeled/small runner fails in seconds instead of at 90% disk.

## 3. Time budget (wall clock)

| stage | 8 vCPU, 32 GB, cold ccache | notes |
|---|---|---|
| preflight | < 1 min | aborts on disk/RAM |
| repo init + local manifests | 1-2 min | |
| `repo sync` | 10-15 min | 615 s measured at `-j4`; `-j8` not faster (network bound) |
| Waydroid patch series + GmsCompat layer | 5-15 min | filesystem-bound overlay copy |
| `m systemimage -j8` | 4-6 h | estimate; earlier note ~5 h |
| verify + upload | 5-10 min | ~2 GB image |
| **total** | **~5-7 h** | fits 600 min cap; rerun with warm ccache 1.5-2.5 h |

On 4 vCPU: 8-12 h, over the 600 min cap — another reason for the 8 vCPU floor.

## 4. Exact commands

Run in one job on the self-hosted runner. Keep the tree **outside**
`$GITHUB_WORKSPACE` so `actions/checkout` does not `git clean` it and reruns
keep `.repo`, `out/` and ccache warm:

```bash
export ANDROID_TREE="$RUNNER_WORKSPACE/lineage-20"
export CCACHE_DIR="$RUNNER_WORKSPACE/ccache"
export CCACHE_EXEC=$(command -v ccache)
export USE_CCACHE=1
mkdir -p "$ANDROID_TREE" "$CCACHE_DIR"
```

Preflight (fail fast, before any download):

```bash
free_gb=$(df -BG --output=avail "$RUNNER_WORKSPACE" | tail -1 | tr -dc '0-9')
cores=$(nproc); ram_gb=$(free -g | awk '/^Mem:/{print $2}')
echo "free_gb=$free_gb cores=$cores ram_gb=$ram_gb"
[ "$free_gb" -ge 400 ] || { echo "::error::need >=400 GB free, have ${free_gb} GB"; exit 1; }
[ "$cores" -ge 8 ]     || { echo "::error::need >=8 vCPU, have $cores"; exit 1; }
[ "$ram_gb" -ge 16 ]   || { echo "::error::need >=16 GB RAM, have ${ram_gb} GB"; exit 1; }
```

Dependencies (LineageOS 20 list, same as the probe workflow):

```bash
sudo apt-get update -qq
sudo apt-get install -y -qq git-lfs bc bison build-essential ccache curl \
  flex g++-multilib gcc-multilib git gnupg gperf imagemagick lib32readline-dev \
  lib32z1-dev libelf-dev liblz4-tool libsdl1.2-dev libssl-dev libxml2 \
  libxml2-utils lzop pngcrush rsync schedtool squashfs-tools xsltproc zip \
  zlib1g-dev python3 unzip
git lfs install --skip-repo
```

Sync:

```bash
mkdir -p "$HOME/bin"
curl -s https://storage.googleapis.com/git-repo-downloads/repo > "$HOME/bin/repo"
chmod a+x "$HOME/bin/repo"; export PATH="$HOME/bin:$PATH"
cd "$ANDROID_TREE"
repo init -u https://github.com/LineageOS/android.git -b lineage-20.0 --git-lfs --depth 1
repo sync build/make -c -j8
wget -q -O /tmp/generate-manifest.sh \
  "https://raw.githubusercontent.com/waydroid/android_vendor_waydroid/lineage-20/manifest_scripts/generate-manifest.sh"
bash /tmp/generate-manifest.sh
ls -la .repo/local_manifests/
/usr/bin/time -f 'SYNC_WALL_SECONDS=%e' repo sync -c --no-clone-bundle --no-tags -j8
du -sh .repo .; df -h "$RUNNER_WORKSPACE"
```

Build:

```bash
cd "$ANDROID_TREE"
. build/envsetup.sh
apply-waydroid-patches
lunch lineage_waydroid_arm64-userdebug
# overlay the published gmscompat-layer-* tarball first, as ci/waydroid-gmscompat/apply-layer.sh does
/usr/bin/time -f 'BUILD_WALL_SECONDS=%e' m systemimage -j"$(nproc)"
ls -l "$OUT/system.img"
```

Verify (offline, before publish) with
`ci/waydroid-gmscompat/verify-image.py --search "$OUT"` from the lane branch.

## 5. Artifacts and retention

| artifact | path | retention |
|---|---|---|
| system image | `$ANDROID_TREE/out/target/product/waydroid_arm64/system.img` → artifact `lineage20-systemimg-<run_id>` | 14 days |
| build log | `/tmp/build.log` | 30 days |
| verify log | `/tmp/verify.log` | 30 days |
| sync/disk log | `/tmp/sync.log` | 30 days |

Logs upload with `if: always()` so failures are diagnosable. The image is ~2 GB
(raw ext4 was 1,994,985,472 B for the stock image); uploaded compressed it is
~0.9-1.2 GB. Publish to a release only after `verify-image.py` passes, with a
`.sha256` alongside. Retention matches the repo's existing pattern
(port-images 14 d, release logs 7-30 d); 14 d is enough for the on-device
trial before republishing.

## 6. Failure recovery

| failure | detection | recovery |
|---|---|---|
| runner too small / wrong label | preflight `::error::` | fix runner labels/disk; nothing was downloaded. Do not raise the thresholds. |
| `repo sync` interrupted (network, timeout) | non-zero exit, partial projects | `repo sync` resumes; rerun the job unchanged (tree persists). For one broken project: `repo sync -c --force-sync -j4 <path>`, then normal sync. Never delete `.repo` partially; delete the whole tree only to start clean. |
| disk below 40 GB during sync/build | monitor `df -BG` after each stage; abort before ENOSPC | `rm -rf "$ANDROID_TREE/out"`, `repo prune`, `ccache -C` if ccache > 60 GB, remove old `lineage20-systemimg-*` artifacts. Keep `.repo` and the checkout. |
| OOM (exit 137, ninja "Killed") | build log | ensure 8-16 GB swap; rerun `m systemimage -j4` (never below 4); warm ccache keeps the retry short. |
| Waydroid patch conflict | `apply-waydroid-patches` non-zero | inspect failing project; `git -C <project> checkout -- . && git clean -fd`, re-apply. If the series conflicts with the synced branch, pin the manifest revision that the lane was validated against and re-sync, or file the conflict rather than editing patches in CI. |
| build failure (compile) | `BUILD_WALL_SECONDS` absent, non-zero exit | logs are uploaded; fix on a branch, rerun. ccache makes the second run 1.5-2.5 h. |
| verify failure | `verify-image.py` non-zero | do not publish; artifact + verify log are kept for inspection. |
| job timeout at 600 min | run cancelled at cap | rerun; `out/` and ccache persist on the self-hosted tree, so the compiler resumes near where it stopped. If this repeats on 8 vCPU, raise the job cap to 720 min, not the threshold below 8 vCPU. |
| runner offline mid-job | job lost | rerun on the same runner; `repo sync` and ninja are both resumable. |

Cleanup after a green run: keep the tree for warm rebuilds; the next preflight
enforces 400 GB, and `out/` (~160-200 GB) is the first thing to delete if free
space is short. Remove artifacts older than 14 days automatically via artifact
retention rather than a script.

## 7. References

- run `51669369526` measurement: `devices/xiaomi-wayne/PROGRESS.md`
  (2026-12-24 entry, `SYNC_WALL_SECONDS=615.00`).
- probe workflow: `.github/workflows/runner-probe.yml` (asks for >=300 GB disk,
  >=16 GB RAM for an Android platform build).
- lane workflow: `.github/workflows/waydroid-gmscompat-build.yml` on
  `waydroid-sandboxed` (sync-probe/build modes, `timeout-minutes: 340`).
- image format and channels: `docs/waydroid-sandboxed-play.md`.
