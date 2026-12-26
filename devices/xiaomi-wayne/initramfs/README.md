# wayne initramfs patches

The Mi 6X boots the stock `postmarketos-initramfs`. Nothing in this folder is
vendored code: the patches are applied to the `main/postmarketos-initramfs`
package inside the pmaports clone at image-build time, by
[`../build/prepare-aports.sh`](../build/prepare-aports.sh).

| patch | what it does |
|---|---|
| `0001-initramfs-bound-blocking-probes.patch` | `timed_run()` helper; every stage-1 block probe (`fdisk`, `losetup`, `blkid`, `fsck`, `mount`) gets a hard deadline; `mount_subpartitions()` becomes two bounded attempts with a fallback (buffered loop I/O, mdev re-scan) and a loud failure marker; `fail_halt_boot()` no longer dumps logs over the wedged block layer before the debug shell |
| `0002-initramfs-stage-markers.patch` | one `stage_mark` line per stage in `/init`, written to `/dev/kmsg` at `KERN_ERR` so it reaches `tty0` and the ramoops console zone (the upstream `logger` lines are level 6 and never left the ring buffer) |
| `0003-initramfs-uuid-independent-root.patch` | last resort after the cmdline `pmos_root_uuid`/`pmos_boot_uuid` lookup failed: scan the candidate partitions and their loop subpartitions for `LABEL=pmOS_root`/`LABEL=pmOS_boot`, warn once with the cmdline UUID, the device and the UUID found, and boot on. A boot partition flashed without its matching rootfs no longer ends in the debug shell |

Background, evidence and the bounds table: [notes/2026-12-25-initramfs-bounded-mount.md](../notes/2026-12-25-initramfs-bounded-mount.md).
The failure that started this: [notes/2026-12-22-initramfs-wedge-analysis.md](../notes/2026-12-22-initramfs-wedge-analysis.md).

## Re-rolling a patch against a newer pmaports

The patches are context diffs against `3.12.9-r0` (which is byte-identical to
pmaports `main` as of 2026-12-25). When upstream moves and
`prepare-aports.sh` fails with `no longer applies`, regenerate them instead of
hand-editing:

    # a scratch clone of the package, at the version pmaports now ships
    mkdir -p /tmp/ap && cp -r "$(pmbootstrap config aports)/main/postmarketos-initramfs" /tmp/ap/
    cd /tmp/ap && git init -q && git add -A && git commit -qm pristine
    # re-apply the two patches, resolve the conflicts by hand, then:
    git diff -- main/postmarketos-initramfs/init_functions.sh > .../initramfs/0001-initramfs-bound-blocking-probes.patch
    git diff -- main/postmarketos-initramfs/init.sh             > .../initramfs/0002-initramfs-stage-markers.patch

Then run the offline checks, before pushing:

    sh devices/xiaomi-wayne/tools/initramfs-wedge-sim.sh /tmp/ap/main/postmarketos-initramfs/init_functions.sh
    sh devices/xiaomi-wayne/tools/initramfs-uuid-fallback-stub.sh /tmp/ap/main/postmarketos-initramfs/init_functions.sh

The stub harness drives the real `find_root_partition()`/`find_boot_partition()`
against fake `/dev` nodes and a stub `blkid`: a matching UUID must take the fast
path with no message, a mismatched UUID must fall back to the label, and no
match at all must warn nothing and return instead of halting.

`prepare-aports.sh` runs the same script on the patched aports tree, so a
half-applied patch fails the image build in seconds rather than producing a
boot image that quietly lacks the fix.

`prepare-aports.sh` is called twice in one image job (the Cheip OS packages
step and again through `build.sh`), so it probes
`git apply --reverse --check` first and skips a patch that is already applied.
A second call leaves the tree and `pkgrel` unchanged instead of failing with
`no longer applies` on an already patched tree.
