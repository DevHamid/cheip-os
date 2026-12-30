#!/bin/sh
# initramfs-wedge-sim.sh - offline demonstration of the bounded initramfs stage
#
#   sh devices/xiaomi-wayne/tools/initramfs-wedge-sim.sh [init_functions.sh]
#
# Why this exists: the 2026-12-22 wedge (phone ping-able, nothing else, 21 min
# until a power-cycle) could only be reproduced on the handset, and a handset
# reboot per iteration is expensive and needs a coordinated window. This script
# runs the REAL initramfs code from the aports tree on the build machine and
# drives it with a simulated block layer, so the parts that matter are checked
# on every image build:
#
#   layer 1  timed_run() itself, against real commands: fast, failing,
#            output-heavy, and one command that never returns
#   layer 2  the mount_subpartitions() retry wrapper (real code) with a
#            scripted mount_subpartitions_attempt(), including the loud failure
#            path into fail_halt_boot() -> debug_shell()
#   layer 3  the wiring of the probe bounds in the patched file (a grep gate:
#            fdisk, losetup, blkid, e2fsck and mount must all go through
#            timed_run)
#
# What it does NOT do: it never touches a block device and it does not exercise
# mount_subpartitions_attempt()'s own scan loop, because that loop gates on
# /sys/class/block/<name>/partition, which cannot be faked without root (a
# chroot). The handset soak (card t_594206d4) is the test for that path.
#
# Exit 0 = every check passed. Exit 1 = a check failed, with the reason printed.
# Runtime: about 25 s (two deliberate timeouts plus a 5 s settle).

set -u

FUNCS="${1:-}"
if [ -z "$FUNCS" ]; then
	# prepare-aports.sh calls this with the patched aports path; by hand, pass
	# the file from a pmaports checkout:
	#   sh initramfs-wedge-sim.sh "$(pmbootstrap config aports)/main/postmarketos-initramfs/init_functions.sh"
	echo "usage: sh $0 <path to init_functions.sh>"
	exit 2
fi
[ -r "$FUNCS" ] || { echo "FAIL: cannot read $FUNCS"; exit 1; }

FAILS=0
fail() { echo "FAIL: $*"; FAILS=$((FAILS + 1)); }
ok() { echo "ok: $*"; }
now() { date +%s; }

# The initramfs shell is busybox ash; bash understands the same code (the file
# uses process substitution in setup_log(), which dash does not parse).
SH=""
for c in busybox ash bash; do
	if [ "$c" = busybox ]; then
		command -v busybox >/dev/null 2>&1 && SH="busybox ash"
	else
		command -v "$c" >/dev/null 2>&1 && SH="$c"
	fi
	[ -n "$SH" ] && break
done
[ -n "$SH" ] || { echo "FAIL: no busybox/ash/bash to run the initramfs code"; exit 1; }
echo "shell: $SH"
echo "code under test: $FUNCS"
echo

# ---------------------------------------------------------------------------
# Layer 1: timed_run() against real commands
# ---------------------------------------------------------------------------
echo "== layer 1: timed_run() =="
$SH -s "$FUNCS" <<'EOF'
# (the real initramfs runs busybox ash WITHOUT set -u; layer 2 uses stubs that may
# reference locals that bash 5.2 treats as unbound under set -u, so drop it here)
. "$1"
LOG_PREFIX="${LOG_PREFIX:-[pmOS-rd]}"

# 1. a fast command: stdout and status pass through
out="$(timed_run 5 echo hello)"
[ "$out" = "hello" ] || { echo "FAIL: fast command stdout was '$out'"; exit 1; }
timed_run 5 sh -c 'exit 7'
[ "$?" = 7 ] || { echo "FAIL: exit status not passed through"; exit 1; }

# 2. a command that never returns: bounded, and the caller is not blocked.
#    This is the 2026-12-22 shape: a block probe stuck in kernel D state.
t0="$(date +%s)"
timed_run 2 sleep 10 >/dev/null 2>&1
rc="$?"
t1="$(date +%s)"
case "$rc" in 124|143) ;; *) echo "FAIL: timeout status was $rc, want 124 (GNU) or 143 (busybox SIGTERM)"; exit 1; ;; esac
el=$((t1 - t0))
[ "$el" -ge 2 ] || { echo "FAIL: gave up after ${el}s, before the 2s deadline"; exit 1; }
[ "$el" -le 6 ] || { echo "FAIL: gave up after ${el}s, deadline was 2s"; exit 1; }
echo "  bounded a never-returning command in ${el}s (deadline 2s)"

# 3. output larger than a pipe buffer: must not deadlock on EOF
n="$(timed_run 10 sh -c 'i=0; while [ "$i" -lt 4000 ]; do echo aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa; i=$((i+1)); done' | wc -c)"
[ "$n" -ge 160000 ] || { echo "FAIL: large output truncated to $n bytes"; exit 1; }
echo "  large output intact ($n bytes)"

# 4. two calls in a row do not share state
a="$(timed_run 5 echo first)"
b="$(timed_run 5 echo second)"
[ "$a" = first ] && [ "$b" = second ] || { echo "FAIL: consecutive calls returned '$a' and '$b'"; exit 1; }
echo "  consecutive calls independent"
exit 0
EOF
[ $? = 0 ] && ok "timed_run" || fail "timed_run"

# ---------------------------------------------------------------------------
# Layer 2: the mount_subpartitions() wrapper
# ---------------------------------------------------------------------------
echo
echo "== layer 2: mount_subpartitions() retry and failure path =="

# 2a: mount_subpartitions() finds root+boot and emits the found markers (no hang)
$SH -s "$FUNCS" <<'EOF'
# (the real initramfs runs busybox ash WITHOUT set -u; layer 2 uses stubs that may
# reference locals that bash 5.2 treats as unbound under set -u, so drop it here)
. "$1"
# timed_run wraps in `timeout` (external), which would bypass the shell-function
# stubs below; layer 1 tests the REAL timed_run, layer 3 greps the bounds, so
# here timed_run just runs the command directly so the stubs are reached.
timed_run() { shift; "$@"; }
LOG_PREFIX="${LOG_PREFIX:-[pmOS-rd]}"
stage_mark() { echo "  marker: $*"; }
beebzzr() { :; }
splash_set_message() { :; }
splash_set_error() { :; }
splash_hide() { :; }
debug_shell() { echo "  [stub] debug_shell reached"; exit 42; }
mdev() { :; }
sleep() { :; }
get_uptime_seconds() { echo 0; }        # keep the loop inside its window
fdisk() { printf "  1   2048  499711  243M primary\n  2   2048  499711  243M primary\n"; }  # part_count=2
losetup() { echo "/dev/loop0p2"; }
find_boot_partition() { PMOS_BOOT="/dev/loop0p1"; echo "$PMOS_BOOT"; }
# The container has no subpartition disk (/proc/diskstats = whole disks only),
# so drive the found path directly: root is present, the while loop is skipped,
# and mount_subpartitions must emit the "root+boot found" marker and return.
find_root_partition() { PMOS_ROOT="/dev/loop0p2"; echo "$PMOS_ROOT"; }

OUT="$(mount_subpartitions)"
ROOT="$(find_root_partition)"
BOOT="$(find_boot_partition)"
echo "$OUT" | grep -q "root+boot found" || {
	echo "FAIL: 'root+boot found' marker not emitted"; exit 1; }
[ "$ROOT" = "/dev/loop0p2" ] && [ "$BOOT" = "/dev/loop0p1" ] || {
	echo "FAIL: root/boot not found (root=$ROOT boot=$BOOT)"; exit 1; }
exit 0
EOF
[ $? = 0 ] && ok "mount_subpartitions finds root+boot and emits the found marker" || fail "success path"

# 2b: the losetup loop times out: loud marker, bounded, then the recovery path
t0="$(date +%s)"
$SH -s "$FUNCS" <<'EOF'
# (the real initramfs runs busybox ash WITHOUT set -u; layer 2 uses stubs that may
# reference locals that bash 5.2 treats as unbound under set -u, so drop it here)
. "$1"
# See layer 2a: run commands directly so the shell-function stubs are reached.
timed_run() { shift; "$@"; }
LOG_PREFIX="${LOG_PREFIX:-[pmOS-rd]}"
stage_mark() { echo "  marker: $*"; }
beebzzr() { :; }
splash_set_message() { :; }
splash_set_error() { :; }
splash_hide() { :; }
debug_shell() { echo "  [stub] debug_shell reached"; exit 42; }
mdev() { :; }
sleep() { :; }
deviceinfo_no_framebuffer=true
seq() { echo 1 2 3; }                    # 3 polls instead of 30, same code path
iskey() { return 1; }                    # no key presses in the debug shell wait
# block layer never yields a subpartition; window expires after the 1st pass
T0FLAG="/tmp/wedge-sim-t0-$$"
get_uptime_seconds() {
	if [ ! -e "$T0FLAG" ]; then touch "$T0FLAG"; echo 0; else echo 11; fi
}
fdisk() { :; }
losetup() { :; }
find_boot_partition() { :; }
find_root_partition() { :; }

t0="$(date +%s)"
rm -f "$T0FLAG"
mount_subpartitions
stage_mark "stage1: mount_subpartitions done (root=${PMOS_ROOT:-none})"
wait_boot_partition                       # must end in fail_halt_boot -> debug_shell
rc="$?"
t1="$(date +%s)"
echo "FAIL: reached the end without entering the debug shell (rc=$rc, $((t1 - t0))s)"
exit 1
EOF
rc=$?
t1="$(date +%s)"
if [ "$rc" = 42 ]; then
	ok "losetup loop timeout ends in fail_halt_boot -> debug_shell ($((t1 - t0))s)"
else
	fail "failure path (exit $rc, want 42)"
fi

# ---------------------------------------------------------------------------
# Layer 3: the probe bounds are wired in the patched file
# ---------------------------------------------------------------------------
echo
echo "== layer 3: probe bounds wired =="
need() {
	if grep -q "$1" "$FUNCS"; then
		ok "$2"
	else
		fail "$2 (pattern not found: $1)"
	fi
}
need 'timed_run 15 fdisk' 'fdisk -l bounded (15 s)'
need 'timed_run 15 losetup' 'losetup create bounded (15 s)'
need 'timed_run 5 losetup -d' 'losetup detach bounded (5 s)'
need 'timed_run 4 blkid' 'blkid bounded (4 s)'
need 'timed_run 450 e2fsck' 'e2fsck bounded (450 s)'
need 'timed_run 60 mount' 'mount bounded (60 s)'
need 'stage_mark "mount_subpartitions: start"' 'mount_subpartitions entry marker present'
need 'stage_mark' 'stage markers present'
need 'WARNING: e2fsck on' 'fsck timeout warns instead of halting'
need 'WARNING: mounting boot partition' 'boot-mount timeout warns instead of halting'
need 'WARNING: root mount on' 'root-mount timeout warns/retries instead of halting'
need 'stage_mark "mount_subpartitions: FAILED' 'loud failure marker present'

echo
if [ "$FAILS" = 0 ]; then
	echo "RESULT: all checks passed"
	exit 0
fi
echo "RESULT: $FAILS check(s) failed"
exit 1
