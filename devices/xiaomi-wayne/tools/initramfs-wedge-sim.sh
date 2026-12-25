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
#            timed_run, and the fallback attempt must drop --direct-io=on)
#
# What it does NOT do: it never touches a block device and it does not exercise
# mount_subpartitions_attempt()'s own scan loop, because that loop gates on
# /sys/class/block/<name>/partition, which cannot be faked without root (a
# chroot). The handset soak (card t_594206d4) is the test for that path.
#
# Exit 0 = every check passed. Exit 1 = a check failed, with the reason printed.
# Runtime: about 4 s (two short deliberate timeouts; the settle is stubbed).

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
set -u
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
[ "$rc" = 124 ] || { echo "FAIL: timeout status was $rc, want 124"; exit 1; }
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

# 5. a shell that refuses fractional sleep (busybox needs FLOAT_DURATION for
#    "sleep 0.05"; dash and some ash builds refuse it). The poll must fall back
#    to whole seconds - if it spun, it would abandon a healthy command in
#    milliseconds, which is worse than the wedge it is meant to prevent.
(
	sleep() { case "$1" in *.*) return 1 ;; *) command sleep "$1" ;; esac; }
	TIMED_RUN_TICK=""
	out2="$(timed_run 5 echo still-here)"
	[ "$out2" = still-here ] || { echo "FAIL: integer-sleep fallback lost the output ('$out2')"; exit 1; }
	t2="$(date +%s)"
	timed_run 2 sleep 10 >/dev/null 2>&1
	rc2="$?"
	t3="$(date +%s)"
	[ "$rc2" = 124 ] || { echo "FAIL: integer-sleep fallback returned $rc2, want 124"; exit 1; }
	[ "$((t3 - t2))" -ge 2 ] || { echo "FAIL: integer-sleep fallback expired after $((t3 - t2))s, before the deadline"; exit 1; }
) || exit 1
echo "  whole-second fallback keeps a healthy command alive"
exit 0
EOF
[ $? = 0 ] && ok "timed_run" || fail "timed_run"

# ---------------------------------------------------------------------------
# Layer 2: the mount_subpartitions() wrapper
# ---------------------------------------------------------------------------
echo
echo "== layer 2: mount_subpartitions() retry and failure path =="

# 2a: attempt 1 fails, attempt 2 succeeds (the fallback path is taken)
$SH -s "$FUNCS" <<'EOF'
set -u
. "$1"
LOG_PREFIX="${LOG_PREFIX:-[pmOS-rd]}"
stage_mark() { echo "  marker: $*"; }
beebzzr() { :; }
splash_set_message() { :; }
splash_set_error() { :; }
splash_hide() { :; }
debug_shell() { echo "  [stub] debug_shell reached"; exit 42; }
mdev() { echo "  [stub] mdev -s"; }
sleep() { :; }        # do not sit out the 5 s settle in the test

attempts=0
mount_subpartitions_attempt() {
	attempts=$((attempts + 1))
	echo "  [stub] attempt $attempts, window $2s"
	if [ "$1" -ge 2 ]; then
		PMOS_ROOT="/dev/loop0p2"
	fi
}

mount_subpartitions
[ "$attempts" = 2 ] || { echo "FAIL: ran $attempts attempts, want 2"; exit 1; }
[ "$PMOS_ROOT" = "/dev/loop0p2" ] || { echo "FAIL: root not kept from attempt 2"; exit 1; }
exit 0
EOF
[ $? = 0 ] && ok "retry reaches the fallback attempt and keeps the result" || fail "retry/fallback"

# 2b: both attempts fail: loud marker, bounded, then the documented recovery
t0="$(date +%s)"
# The ERROR lines printed below are the failure this check asks for; they are
# not a build error. Say so, because CI logs get grepped for ERROR.
echo "  (the two ERROR lines below are the scripted failure, expected)"
$SH -s "$FUNCS" <<'EOF'
set -u
. "$1"
LOG_PREFIX="${LOG_PREFIX:-[pmOS-rd]}"
stage_mark() { echo "  marker: $*"; }
beebzzr() { :; }
splash_set_message() { :; }
splash_set_error() { :; }
splash_hide() { :; }
debug_shell() { echo "  [stub] debug_shell reached"; exit 42; }
mdev() { :; }
sleep() { :; }
seq() { echo 1 2 3; }                    # 3 polls instead of 30, same code path
iskey() { return 1; }                    # no key presses in the debug shell wait
find_boot_partition() { partition=""; }  # nothing on the block layer

mount_subpartitions_attempt() {
	echo "  [stub] attempt $1, window $2s, failing"
	return 0
}

t0="$(date +%s)"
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
	ok "two failed attempts end in fail_halt_boot -> debug_shell ($((t1 - t0))s)"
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
need 'timed_run 10 losetup' 'losetup attach bounded (10 s)'
need 'timed_run 5 losetup -d' 'losetup detach bounded (5 s)'
need 'timed_run 4 blkid' 'blkid bounded (4 s)'
need 'timed_run 450 e2fsck' 'e2fsck bounded (450 s)'
need 'timed_run 15 mount' 'mount bounded (15 s)'
need 'losetup_args="--show -Pf"' 'fallback attempt drops --direct-io=on'
need 'stage_mark' 'stage markers present'
need 'stage_mark "mount_subpartitions: FAILED' 'loud failure marker present'

echo
if [ "$FAILS" = 0 ]; then
	echo "RESULT: all checks passed"
	exit 0
fi
echo "RESULT: $FAILS check(s) failed"
exit 1
