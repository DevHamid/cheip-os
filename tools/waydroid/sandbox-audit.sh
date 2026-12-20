#!/bin/sh
# Waydroid sandbox audit - what Google code is on the device and what it can do.
#
# Runs ON the phone (the Waydroid host), not on a PC and not inside Android:
#   ssh root@192.168.1.1 'sh -s' < tools/waydroid/sandbox-audit.sh
# or copy it over and run it.  It only reads: pm/dumpsys inside the container,
# plus a few file tests.  Nothing is installed, removed or restarted.
#
# It answers the two questions the sandboxed-Play work turns on:
#   1. is Play services (or microG) present at all, and is it a user app?
#   2. does it hold any privileged/signature permission?  (it must not)
# Exit code: 0 = clean report produced, 1 = container not running.

LXC="lxc-attach -P /var/lib/waydroid/lxc -n waydroid --clear-env --"
A() { $LXC /system/bin/sh -c "$1" 2>/dev/null | tr -d '\r'; }

if [ "$(A 'getprop sys.boot_completed')" != "1" ]; then
	echo "waydroid container not booted - start it first (cheip-helper android start)" >&2
	exit 1
fi

echo "== image =="
A 'getprop ro.lineage.version'
A 'getprop ro.build.version.release' | sed 's/^/android release: /'
A 'getprop ro.build.version.sdk' | sed 's/^/api level:       /'
A 'getprop ro.build.type' | sed 's/^/build type:      /'
A 'getprop ro.control_privapp_permissions' | sed 's/^/privapp control: /'
echo

echo "== google / microG packages =="
PKGS=$(A 'pm list packages' | sed 's/^package://' |
	grep -Ei 'google\.android\.(gms|gsf|vending)|microg|grapheneos')
if [ -z "$PKGS" ]; then
	echo "  none - this is a Google-free image"
else
	for p in $PKGS; do
		where=$(A "pm path $p" | sed 's/^package://' | head -n 1)
		case "$where" in
			/data/app*) place="user app (sandboxed)" ;;
			/system/priv-app*) place="PRIVILEGED system app" ;;
			/system/app*) place="system app" ;;
			*) place="unknown" ;;
		esac
		echo "  $p"
		echo "      path: $where"
		echo "      kind: $place"
	done
fi
echo

echo "== privileged / signature grants held by google + microG packages =="
found=0
for p in $PKGS; do
	# permissions actually granted, then flag the dangerous protection levels
	grants=$(A "dumpsys package $p" |
		sed -n 's/^ *\([a-zA-Z0-9_.]*\): granted=true.*/\1/p')
	risky=$(echo "$grants" | grep -Ei 'INSTALL_PACKAGES|DELETE_PACKAGES|READ_PRIVILEGED|WRITE_SECURE_SETTINGS|MANAGE_USERS|INTERACT_ACROSS_USERS|BIND_DEVICE_ADMIN|CAPTURE_AUDIO|MODIFY_PHONE_STATE|READ_PHONE_STATE|ACCESS_FINE_LOCATION|PACKAGE_USAGE_STATS|RECEIVE_BOOT_COMPLETED|REQUEST_INSTALL_PACKAGES')
	if [ -n "$risky" ]; then
		found=1
		echo "  $p:"
		echo "$risky" | sed 's/^/      /'
	fi
done
[ "$found" = 1 ] || echo "  none"
echo

echo "== compatibility layer =="
for f in /system/lib64/libgmscompat.so /system/lib/libgmscompat.so \
	/system/priv-app/GmsCompat /system/etc/gmscompat; do
	if [ -n "$(A "[ -e $f ] && echo yes")" ]; then
		echo "  present: $f"
		found=1
	fi
done
if [ -z "$(A 'pm list packages app.grapheneos.gmscompat')" ]; then
	echo "  GmsCompat app: absent"
else
	echo "  GmsCompat app: present"
fi

echo
echo "Verdict: a sandboxed-Play setup needs Play services present as a USER app"
echo "(/data/app) with no signature|privileged grants, plus the compat layer."
echo "No GMS at all means there is nothing to sandbox yet - the image is VANILLA."
