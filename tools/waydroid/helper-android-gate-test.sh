#!/bin/sh
# helper-android-gate-test.sh - proves the Android gates in system/cheip-helper
# answer from the DISK and from lxc STATE, so that a stopped or frozen container
# can neither hang them nor make them lie about Android being up.
#
# Why this exists: after a reboot the container is stopped, and the old gates
# ran lxc-attach into it anyway. "Ready at start" asked the container whether
# any app was installed, got "no apps" from a container that was not running,
# and silently did nothing; a frozen container made lxc-attach ignore SIGTERM
# and sit for four hours. Both failures are invisible on a phone you cannot
# watch, so they are pinned here: no phone, no container, no root.
#
# The file under test is the SHIPPED system/cheip-helper (not a copy of it).
# The only things redirected are WAYDROID_DIR (a temporary tree) and lxc-info /
# lxc-attach (stubs on PATH that report a state and can be told to hang).
#
# Run from the repository root:  sh tools/waydroid/helper-android-gate-test.sh
# Exit: 0 all cases pass, 1 a case failed, 2 the helper could not be run.

set -u

HELPER=${HELPER:-system/cheip-helper}
[ -r "$HELPER" ] || { echo "missing $HELPER (run from the repo root)" >&2; exit 2; }

T=$(mktemp -d) || exit 2
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/nolxc" || exit 2

# lxc-info: prints the state it is told to report
cat > "$T/bin/lxc-info" <<'STUB'
#!/bin/sh
printf '%s\n' "${LXC_STATE:-STOPPED}"
STUB

# lxc-attach: answers getprop from LXC_BOOT, and hangs like the real one does
# against a frozen container when LXC_SLOW=1
cat > "$T/bin/lxc-attach" <<'STUB'
#!/bin/sh
[ "${LXC_SLOW:-0}" = 1 ] && sleep 30
case "$*" in
	*getprop*) printf '%s\n' "${LXC_BOOT:-}" ;;
esac
exit 0
STUB

chmod +x "$T/bin/lxc-info" "$T/bin/lxc-attach" || exit 2

ELAPSED=0
# call <state> <boot> <slow> <dir> [-- no lxc tools] -- <android args...>
call() {
	st=$1; bt=$2; sl=$3; d=$4; shift 4
	p=$T/bin
	[ "${1:-}" = "--" ] && { p=$T/nolxc; shift; }
	t0=$(date +%s)
	LXC_STATE=$st LXC_BOOT=$bt LXC_SLOW=$sl WAYDROID_DIR=$d PATH="$p:$PATH" \
		timeout 25 sh "$HELPER" android "$@" >"$T/out" 2>"$T/err"
	rc=$?
	t1=$(date +%s)
	ELAPSED=$((t1 - t0))
	# the clock can step backwards on a shared box; a negative number must not
	# read as a pass
	[ "$ELAPSED" -lt 0 ] && ELAPSED=0
	return $rc
}

pass=0
fail=0
n=0
# want <name> <0|1> <max seconds> <rc> <elapsed> [stderr substring]
want() {
	n=$((n + 1))
	ok=1
	[ "$4" = "$2" ] || ok=0
	[ "$5" -le "$3" ] || ok=0
	if [ "${6:--}" != "-" ]; then
		grep -qF -- "$6" "$T/err" || ok=0
	fi
	if [ "$ok" = 1 ]; then
		pass=$((pass + 1))
		printf 'ok   %-46s rc=%s %ss\n' "$1" "$4" "$5"
	else
		fail=$((fail + 1))
		printf 'FAIL %-46s want rc=%s in <=%ss, got rc=%s %ss\n' "$1" "$2" "$3" "$4" "$5"
		sed -n '1,3p' "$T/err" | sed 's/^/     /'
	fi
}

A=$T/waydroid
mkdir -p "$A" || exit 2

# --- havepkgs: the gate "Ready at start" asks before it starts anything.
# It has to answer from the disk, with the container stopped (every boot)
rm -rf "$A/userdata"
call STOPPED "" 0 "$A" havepkgs
want "havepkgs: no userdata tree at all" 1 5 $? $ELAPSED
mkdir -p "$A/userdata/app"
call STOPPED "" 0 "$A" havepkgs
want "havepkgs: empty app dir" 1 5 $? $ELAPSED
mkdir -p "$A/userdata/app/vmdl1234567.tmp"
call STOPPED "" 0 "$A" havepkgs
want "havepkgs: only a stale install tmp dir" 1 5 $? $ELAPSED
mkdir -p "$A/userdata/app/com.example.app-1"
call STOPPED "" 0 "$A" havepkgs
want "havepkgs: one installed app, container stopped" 0 5 $? $ELAPSED
call FROZEN "" 1 "$A" havepkgs
want "havepkgs: frozen container, hanging attach" 0 5 $? $ELAPSED

# --- havepkgs and the two /data trees (card t_c479cb50): packages in the
# session tree while the durable one is empty means Android's live /data is
# the wrong tree. Answer "no", but say why instead of looking like an empty
# phone
B=$T/waydroid-two-tree
mkdir -p "$B/userdata/app" "$T/session/app/com.shadow.app-1"
WAYDROID_SESSION_DATA=$T/session call STOPPED "" 0 "$B" havepkgs
want "havepkgs: packages only in the session tree" 1 5 $? $ELAPSED "two-tree bug"
mkdir -p "$B/userdata/app/com.example.app-1"
WAYDROID_SESSION_DATA=$T/session call STOPPED "" 0 "$B" havepkgs
want "havepkgs: durable tree has one too" 0 5 $? $ELAPSED

# --- running: lxc state only, so a leftover session process cannot pass for a
# running Android (that made prewarm give up forever)
call STOPPED "" 0 "$A" running
want "running: container stopped" 1 5 $? $ELAPSED
call FROZEN "" 0 "$A" running
want "running: container frozen" 1 5 $? $ELAPSED
call RUNNING "" 0 "$A" running
want "running: container running" 0 5 $? $ELAPSED
call "" "" 0 "$A" -- running
want "running: no lxc tools on PATH" 1 5 $? $ELAPSED

# --- pkgs / booted: a stopped container answers at once, never through an
# lxc-attach that waits (the 4 h attaches, 24/12)
call STOPPED "" 1 "$A" pkgs
want "pkgs: stopped container, hanging attach" 1 5 $? $ELAPSED
call STOPPED "" 1 "$A" booted
want "booted: stopped container, hanging attach" 1 5 $? $ELAPSED
call FROZEN "1" 0 "$A" booted
want "booted: frozen container, boot completed" 0 12 $? $ELAPSED
call RUNNING "1" 0 "$A" booted
want "booted: running container, boot completed" 0 12 $? $ELAPSED
call RUNNING "0" 0 "$A" booted
want "booted: running container, still booting" 1 12 $? $ELAPSED

printf '%s: %s passed, %s failed\n' "$0" "$pass" "$fail"
[ "$fail" = 0 ] || exit 1
exit 0
