#!/bin/sh
# play-sandbox.sh - install GrapheneOS-mirrored Play apps as ORDINARY apps
# inside a running Waydroid container, then audit what they actually got.
#
# This is the half of "sandboxed Play" that does not need a rebuilt image:
# the APKs stay real Google-signed apps in /data/app, never in /system, never
# privileged.  On a stock LineageOS-based Waydroid image they will not run
# usefully without the GmsCompat layer (that is the other half, a framework
# patch set - see docs/waydroid-sandboxed-play.md).  What this script gives
# you today is the staging and the proof of what is and is not privileged.
#
# Run it ON the phone (cheip-os host, root), with the container booted:
#   play-sandbox.sh --dir /root/play [--dry-run] [--session N]
#
# Files expected in --dir (any subset; a package is installed when at least
# one file is named <package>-*.apk, base first):
#   com.google.android.gms-base.apk            Play services base
#   com.google.android.gms-split-*.apk         optional splits
#   com.android.vending-base.apk               Play Store
#   com.google.android.gsf-base.apk            only for Android 12/13 images
#   app.grapheneos.gmscompat.config-base.apk   optional, GOS config holder
#
# Exit: 0 = everything installed and audit produced, 1 = install failure,
#       2 = usage / environment error, 3 = container not booted.
#
# Deliberately absent: nothing is copied into /system, no remount, no
# privapp-permissions edit.  If an APK refuses to install as a normal app,
# that is a finding to record, not something to force.

set -u

LXC_P=/var/lib/waydroid/lxc
LXC_N=waydroid
ROOTFS=/var/lib/waydroid/rootfs
DIR=/root/play
DRY=0
SESSION=""
PKGS="com.google.android.gms com.android.vending com.google.android.gsf app.grapheneos.gmscompat.config"

while [ $# -gt 0 ]; do
	case "$1" in
		--dir) DIR=$2; shift 2 ;;
		--dry-run) DRY=1; shift ;;
		--session) SESSION=$2; shift 2 ;;
		-h|--help) sed -n '2,32p' "$0"; exit 0 ;;
		*) echo "unknown argument: $1" >&2; exit 2 ;;
	esac
done

say() { echo "$@"; }
LXC="lxc-attach -P $LXC_P -n $LXC_N --clear-env --"

# A() runs a shell command INSIDE the Android container and normalises CRLF.
A() {
	if [ "$DRY" = 1 ]; then
		say "    + android: $*"
		return 0
	fi
	$LXC /system/bin/sh -c "$1" 2>&1 | tr -d '\r'
}

if [ "$DRY" = 0 ]; then
	command -v lxc-attach >/dev/null 2>&1 || {
		echo "lxc-attach not found - this script runs on the Waydroid host" >&2
		exit 2
	}
	BOOTED=$(A 'getprop sys.boot_completed')
	if [ "$BOOTED" != "1" ]; then
		echo "waydroid container is not booted (sys.boot_completed='$BOOTED')" >&2
		echo "start it first: cheip-helper android start" >&2
		exit 3
	fi
	[ -d "$DIR" ] || { echo "missing $DIR (push the APKs there first)" >&2; exit 2; }
fi

say "== image =="
A 'getprop ro.lineage.version'
API=$(A 'getprop ro.build.version.sdk')
say "api level: ${API:-?}   privapp control: $(A 'getprop ro.control_privapp_permissions')"
case "${API:-0}" in
	''|0|*[!0-9]*) ;;
	*)
		if [ "$API" -lt 31 ]; then
			say ""
			say "WARNING: api $API is below minSdk 31 (Android 12) of every Play"
			say "         variant in the GrapheneOS repository today. Installs will"
			say "         fail with INSTALL_FAILED_OLDER_SDK - expected, not a bug."
		fi ;;
esac
say ""

say "== staging directory $DIR =="
[ "$DRY" = 1 ] && say "    + ls -l $DIR" || ls -l "$DIR" 2>/dev/null
say ""

# install_pkg PKG: one install session per package, base first, splits after.
# Files are staged into the container rootfs so nothing binary goes through a
# pipe that rewrites CR/LF.
install_pkg() {
	pkg=$1
	base=""
	splits=""
	for f in "$DIR"/"$pkg"-*.apk; do
		[ -f "$f" ] || continue
		case "$f" in
			*-base.apk) base=$f ;;
			*) splits="$splits $f" ;;
		esac
	done
	[ -n "$base" ] || return 0
	say "-- $pkg"
	if [ "$DRY" = 0 ]; then
		mkdir -p "$ROOTFS/data/local/tmp/play"
		for f in $base $splits; do
			cp "$f" "$ROOTFS/data/local/tmp/play/" || return 1
		done
	fi
	STAGE=/data/local/tmp/play
	FILES="$(basename "$base")"
	for f in $splits; do FILES="$FILES $(basename "$f")"; done
	[ -n "$SESSION" ] || {
		OUT=$(A "pm install-create -r -S \$(cat $STAGE/$(basename "$base") | wc -c)")
		if [ "$DRY" = 1 ]; then
			SESSION=dry
		else
			SESSION=$(echo "$OUT" | sed -n 's/.*\[\([0-9]*\)\].*/\1/p')
			[ -n "$SESSION" ] || { say "   install-create failed: $OUT"; return 1; }
		fi
	}
	say "   session $SESSION"
	for name in $FILES; do
		A "cat $STAGE/$name | pm install-write -S \$(cat $STAGE/$name | wc -c) $SESSION $name"
	done
	A "pm install-commit $SESSION"
	SESSION=""
	A "rm -f $STAGE/*.apk"
}

FAILED=0
for pkg in $PKGS; do
	install_pkg "$pkg" || FAILED=1
done
say ""

if [ "$DRY" = 1 ]; then
	say "== dry run: the commands above are what would run =="
	say "   real run also verifies: pm path <pkg> lands in /data/app, no privileged"
	say "   grants in dumpsys package, and whether GmsCompat is present in /system"
	exit 0
fi

say "== where did they land? (/data/app = user app; anything else is wrong) =="
for pkg in $PKGS; do
	P=$(A "pm path $pkg" | sed 's/^package://' | head -n 1)
	[ -n "$P" ] || continue
	case "$P" in
		/data/app*) say "  $pkg -> $P  (user app, sandboxed)" ;;
		*)          say "  $pkg -> $P  (NOT a user app!)" ; FAILED=1 ;;
	esac
done
say ""

say "== privileged permissions actually granted (expect: none) =="
for pkg in com.google.android.gms com.android.vending com.google.android.gsf; do
	A "dumpsys package $pkg | grep 'granted=true' | grep -Ei 'INSTALL_PACKAGES|READ_PRIVILEGED|WRITE_SECURE_SETTINGS|MANAGE_USERS|INTERACT_ACROSS_USERS|BIND_DEVICE_ADMIN|CAPTURE_AUDIO|MODIFY_PHONE_STATE'"
done
say ""

say "== compatibility layer =="
A 'pm list packages app.grapheneos.gmscompat'
A '[ -e /system/priv-app/GmsCompat ] && echo "GmsCompat system app present" || echo "GmsCompat system app absent - Play will not work usefully yet"'
say ""

if [ "$FAILED" = 1 ]; then
	say "RESULT: at least one package did not install or did not land in /data/app"
	exit 1
fi
say "RESULT: all requested packages are installed as ordinary user apps"
exit 0
