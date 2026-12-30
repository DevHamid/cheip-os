# wayne initramfs patches

The Mi 6X boots the stock `postmarketos-initramfs`. Nothing in this folder is
vendored code: the patches are applied to the `main/postmarketos-initramfs`
package inside the pmaports clone at image-build time, by
[`../build/prepare-aports.sh`](../build/prepare-aports.sh).

| patch | what it does |
|---|---|
| `0001-initramfs-bound-blocking-probes.patch` | `timed_run()` helper; every stage-1 block probe (`fdisk -l`, `losetup`, `losetup -d`, `blkid`, `fsck`, `mount`) gets a hard deadline, and `mount_subpartitions()` (the losetup loop upstream `main` uses) carries entry/failure/found stage markers; `fail_halt_boot()` no longer dumps logs over the wedged block layer before the debug shell |
| `0002-initramfs-stage-markers.patch` | one `stage_mark` line per stage in `/init`, written to `/dev/kmsg` at `KERN_ERR` so it reaches `tty0` and the ramoops console zone (the upstream `logger` lines are level 6 and never left the ring buffer) |

The former `0003-initramfs-uuid-independent-root.patch` (LABEL= fallback for a
boot image whose cmdline UUIDs miss) is **no longer needed**: current
postmarketOS master already implements the `LABEL=pmOS_root`/`LABEL=pmOS_boot`
fallback inside `find_root_partition()` and `find_boot_partition()`. The
2026-12-26 boot fix (cmdline UUID mismatch vs on-disk UUIDs) is therefore
covered upstream; the diagnostic "cmdline UUID not found, falling back to
LABEL on <dev>" message it added can be re-added here if a future boot issue
needs it.

Background, evidence and the bounds table: [notes/2026-12-25-initramfs-bounded-mount.md](../notes/2026-12-25-initramfs-bounded-mount.md).
The failure that started this: [notes/2026-12-22-initramfs-wedge-analysis.md](../notes/2026-12-22-initramfs-wedge-analysis.md).

## Re-rolling a patch against a newer pmaports

The patches are context diffs against the pmaports `main` snapshot that
`prepare-aports.sh` applies to (2026-12-26: `mount_subpartitions()` uses the
losetup loop — `fdisk -l` counts subpartitions, `losetup --show -Pf` creates
the loop device; `find_root_partition()`/`find_boot_partition()` carry the
LABEL fallback). The CI pins pmaports to `86fd37f5fdd1` (see
`port-images.yml`, `APORTS_PIN`) so this snapshot is stable between runs.
When upstream moves and `prepare-aports.sh` fails with
`no longer applies`, regenerate them instead of hand-editing:

    # a scratch clone of the package, at the version pmaports now ships
    mkdir -p /tmp/ap/main && cp -r "$(pmbootstrap config aports)/main/postmarketos-initramfs" /tmp/ap/main/
    cd /tmp/ap && git init -q && git add -A && git commit -qm pristine
    # re-apply the two patches, resolve the conflicts by hand, then:
    git diff -- main/postmarketos-initramfs/init_functions.sh > .../initramfs/0001-initramfs-bound-blocking-probes.patch
    git diff -- main/postmarketos-initramfs/init.sh             > .../initramfs/0002-initramfs-stage-markers.patch

Then run the offline check, before pushing:

    sh devices/xiaomi-wayne/tools/initramfs-wedge-sim.sh /tmp/ap/main/postmarketos-initramfs/init_functions.sh

The stub harness drives the real `timed_run()`, the losetup
`mount_subpartitions()` flow (success marker path and the timeout path that
ends in `fail_halt_boot()` -> `debug_shell()`) and greps the
probe bounds, so a broken or half-applied patch is caught in seconds.

`prepare-aports.sh` runs the same script on the patched aports tree and treats
a failure as a hard error, so an unpatched initramfs never ships silently.

`prepare-aports.sh` is called twice in one image job (the Cheip OS packages
step and again through `build.sh`), so it probes
`git apply --reverse --check` first and skips a patch that is already applied.
A second call leaves the tree and `pkgrel` unchanged instead of failing with
`no longer applies` on an already patched tree.
