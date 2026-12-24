#!/bin/sh
# waydroid-live-test.sh - the on-device acceptance test for a Waydroid image:
# install it, boot the container, prove the session, open Play, install one
# app. Every step writes its own evidence file, and a step only prints PASS
# when the proof string was actually read back from the device.
#
# Runs ON the phone (cheip-os, root) - not on the dev box, not over adb:
#   waydroid-live-test.sh --zip /root/wd/lineage-20.0-*-CHEIP-waydroid_arm64-system.zip \
#                         --json /root/wd/VANILLA.json \
#                         --apk /root/wd/app.apk
#
# The image comes from the release `waydroid-sandbox-1` (see
# docs/waydroid-sandboxed-play.md). Download it on the PC, carry it over the
# USB gadget, and check its sha256 here against the release's VANILLA.json -
# --json does that check, and a mismatch aborts before anything is unpacked.
#
# What this script does NOT do, on purpose:
#   * sign in to Play. Sign-in needs the owner's Google account and a human
#     tapping the screen; the script stops at a signed-out Store with the
#     evidence captured and prints the exact human step.
#   * write userdata (p64) or touch boot/system partitions. Everything it
#     changes lives in /var/lib/waydroid, /etc/waydroid-extra and the running
#     container.
#
# Exit: 0 every step proven, 1 a step failed, 3 the container never booted,
#       4 image install failed, 2 usage/environment.
#
# STATUS 2026-12-24: written against the shipped helper path
# (system/cheip-helper android setup) but NOT yet run on a phone - the handset
# was unreachable from the dev box (see devices/xiaomi-wayne/PROGRESS.md).
# Treat the first run as the test of this script too.

set -u

LXC_P=/var/lib/waydroid/lxc
LXC_N=waydroid
IMAGES=/var/lib/waydroid/images
EXTRA=/etc/waydroid-extra/images
ZIP=
JSON=
APK=
PLAYDIR=
OUT=/var/log/waydroid-live-test-$(date -u +%Y%m%dT%H%M)
TIMEOUT=420
TO=25
SKIP_INSTALL=0

while [ $# -gt 0 ]; do
	case "$1" in
		--zip) ZIP=$2; shift 2 ;;
		--json) JSON=$2; shift 2 ;;
		--images) IMAGES=$2; shift 2 ;;
		--apk) APK=$2; shift 2 ;;
		--play) PLAYDIR=$2; shift 2 ;;
		--out) OUT=$2; shift 2 ;;
		--timeout) TIMEOUT=$2; shift 2 ;;
		--skip-install) SKIP_INSTALL=1; shift ;;
		-h|--help) sed -n '2,30p' "$0"; exit 0 ;;
		*) echo "unknown argument: $1" >&2; exit 2 ;;
	esac
done

mkdir -p "$OUT" || exit 2
LOG=$OUT/run.log
say() { echo "$@" | tee -a "$LOG"; }
step() { echo "== $*" | tee -a "$LOG"; }
# run a command inside the container (root, no waydroid's argparse in the way)
A() { timeout "$TO" lxc-attach -P "$LXC_P" -n "$LXC_N" --clear-env -- "$@"; }
booted() {
	[ "$(A /system/bin/getprop sys.boot_completed 2>/dev/null | tr -d '\r\n ')" = 1 ]
}
dmesg_snap() { (dmesg | tail -n 400) > "$OUT/$1.dmesg.txt" 2>/dev/null; }
logcat_snap() { A /system/bin/logcat -d -t 800 > "$OUT/$1.logcat.txt" 2>&1; }

PASS=0
FAILED=0
UNPROVEN=0
verdict() { # name result
	case "$2" in
		PASS) PASS=$((PASS + 1)) ;;
		FAIL) FAILED=$((FAILED + 1)) ;;
		*) UNPROVEN=$((UNPROVEN + 1)) ;;
	esac
	printf '%-38s %s\n' "$1" "$2" | tee -a "$LOG"
}

step "0 preflight"
{
	echo "date: $(date -u)"
	echo "kernel: $(uname -r) $(uname -v)"
	echo "cmdline: $(cat /proc/cmdline)"
	echo "uid: $(id -u)"
	echo "waydroid: $(waydroid --version 2>/dev/null || echo missing)"
	df -h / "$IMAGES" /var/lib/waydroid 2>/dev/null
} > "$OUT/step-00-preflight.txt" 2>&1
cat "$OUT/step-00-preflight.txt" >> "$LOG"

case "$(uname -r)" in
	7.*) verdict "0 preflight: kernel 7.x mainline" PASS ;;
	*)   verdict "0 preflight: kernel 7.x mainline" FAIL ;;
esac
[ "$(id -u)" = 0 ] && verdict "0 preflight: running as root" PASS || verdict "0 preflight: running as root" FAIL
command -v waydroid >/dev/null 2>&1 && verdict "0 preflight: waydroid present" PASS || verdict "0 preflight: waydroid present" FAIL
if [ "$FAILED" != 0 ]; then say "aborting: the phone is not in a state where this test means anything"; exit 2; fi

step "1 image"
if [ "$SKIP_INSTALL" = 1 ]; then
	say "--skip-install: using the images already installed"
	verdict "1 image: install skipped on request" UNPROVEN
else
	[ -n "$ZIP" ] || { say "no --zip given: cannot install an image"; verdict "1 image: zip provided" FAIL; exit 2; }
	[ -s "$ZIP" ] || { say "zip not found: $ZIP"; verdict "1 image: zip provided" FAIL; exit 2; }
	{
		echo "zip: $ZIP"
		echo "size: $(stat -c %s "$ZIP")"
		echo "sha256: $(sha256sum "$ZIP" | cut -d' ' -f1)"
		unzip -l "$ZIP"
	} > "$OUT/step-01-image-source.txt" 2>&1

	ok=1
	if [ -n "$JSON" ]; then
		# the release's own OTA entry: sha256 of the zip, size, url
		python3 - "$JSON" "$ZIP" > "$OUT/step-01-ota-check.txt" 2>&1 <<'PY' || ok=0
import hashlib, json, os, sys
j, z = sys.argv[1], sys.argv[2]
r = json.load(open(j))["response"][0]
h = hashlib.sha256()
with open(z, "rb") as f:
    for b in iter(lambda: f.read(1 << 20), b""):
        h.update(b)
size = os.path.getsize(z)
print("ota filename:", r["filename"])
print("ota size    :", r["size"], "zip size:", size, "match:", size == r["size"])
print("ota sha256  :", r["id"])
print("zip sha256  :", h.hexdigest(), "match:", h.hexdigest() == r["id"])
sys.exit(0 if (size == r["size"] and h.hexdigest() == r["id"]) else 1)
PY
		[ "$ok" = 1 ] && verdict "1 image: zip matches its OTA entry" PASS || verdict "1 image: zip matches its OTA entry" FAIL
	fi
	[ "$ok" = 1 ] || { say "aborting: the zip is not the file the channel publishes"; exit 4; }

	# Two images need ~2.4 GB and the rootfs is small: refuse instead of
	# filling it (a full rootfs on this phone breaks the next boot).
	FREE=$(df -k "$IMAGES" 2>/dev/null | awk 'NR==2{print $4}')
	if [ -n "$FREE" ] && [ "$FREE" -lt 2600000 ]; then
		say "only $((FREE / 1024)) MB free on $IMAGES, need ~2600 MB for system+vendor"
		verdict "1 image: rootfs space for both images" FAIL
		say "reclaim first: /var/lib/waydroid/cache_http, staged shell builds in /usr/bin and ~"
		exit 4
	fi
	mkdir -p "$IMAGES" "$EXTRA"
	( cd "$IMAGES" && unzip -o "$ZIP" ) >> "$OUT/step-01-unzip.txt" 2>&1 || { verdict "1 image: unzip" FAIL; exit 4; }
	for k in system vendor; do
		[ -s "$IMAGES/$k.img" ] && ln -sf "$IMAGES/$k.img" "$EXTRA/$k.img"
	done
	{
		ls -l "$IMAGES" "$EXTRA"
		for k in system vendor; do
			echo "$k sha256: $(sha256sum "$IMAGES/$k.img" 2>/dev/null | cut -d' ' -f1)"
		done
	} > "$OUT/step-01-image-files.txt" 2>&1
	verdict "1 image: system.img + vendor.img unpacked" PASS

	waydroid init -f -i "$IMAGES" > "$OUT/step-01-init.txt" 2>&1
	rc=$?
	cat "$OUT/step-01-init.txt" >> "$LOG"
	[ "$rc" = 0 ] && verdict "1 image: waydroid init -f -i $IMAGES" PASS || verdict "1 image: waydroid init -f -i $IMAGES" FAIL
	grep -E '^(images_path|system_datetime|vendor_datetime)' /var/lib/waydroid/waydroid.cfg > "$OUT/step-01-cfg.txt" 2>&1
	cat "$OUT/step-01-cfg.txt" >> "$LOG"
	[ "$rc" = 0 ] || exit 4
fi

step "2 container and session"
rc-service waydroid-container start > "$OUT/step-02-service.txt" 2>&1
cat "$OUT/step-02-service.txt" >> "$LOG"
# A session started from an ssh/shell call dies with it: detach it.
if ! pgrep -f '[w]aydroid session start' >/dev/null 2>&1; then
	setsid su -s /bin/sh cheip -c 'XDG_RUNTIME_DIR=/run/user/10000 \
DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/10000/bus \
WAYLAND_DISPLAY=wayland-1 \
waydroid session start' </dev/null > "$OUT/step-02-session.txt" 2>&1 &
fi
i=0
while [ "$i" -lt "$TIMEOUT" ]; do
	booted && break
	sleep 5
	i=$((i + 5))
done
{ waydroid status; echo "--- boot_completed: $(A /system/bin/getprop sys.boot_completed 2>&1)";
  echo "--- processes: $(A /system/bin/sh -c 'ps -A | wc -l' 2>&1)"; } > "$OUT/step-02-status.txt" 2>&1
cat "$OUT/step-02-status.txt" >> "$LOG"
dmesg_snap step-02
if booted; then
	verdict "2 session: sys.boot_completed=1 (${i}s)" PASS
else
	verdict "2 session: sys.boot_completed=1" FAIL
	# init stalls after apexd/logd when the host cmdline says charger
	grep -q 'androidboot.mode=charger' /proc/cmdline \
		&& say "host cmdline carries androidboot.mode=charger: see references/waydroid-on-device.md"
	say "not booted - stopping here, the later steps would only measure a dead container"
	exit 3
fi

step "3 renderer and focus"
{ A /system/bin/dumpsys SurfaceFlinger | grep -m1 'GLES:'
  A /system/bin/dumpsys window | grep -m2 -i 'mCurrentFocus\|mFocusedApp'
  A /system/bin/getprop ro.hardware.egl
  A /system/bin/getprop ro.hardware.gralloc; } > "$OUT/step-03-renderer.txt" 2>&1
cat "$OUT/step-03-renderer.txt" >> "$LOG"
grep -qi 'freedreno' "$OUT/step-03-renderer.txt" \
	&& verdict "3 renderer: GLES on freedreno" PASS || verdict "3 renderer: GLES on freedreno" FAIL

step "4 Play Store"
{ A /system/bin/pm list packages | grep -E 'com\.android\.vending|com\.google\.android\.(gms|gsf)|gmscompat'
  A /system/bin/pm list packages -3; } > "$OUT/step-04-packages.txt" 2>&1
cat "$OUT/step-04-packages.txt" >> "$LOG"
if grep -q 'com.android.vending' "$OUT/step-04-packages.txt"; then
	verdict "4 play: vending installed" PASS
elif [ -n "$PLAYDIR" ]; then
	say "vending absent, installing the Play APKs from $PLAYDIR"
	( cd / && sh "$(dirname "$0")/../../../tools/waydroid/play-sandbox.sh" --dir "$PLAYDIR" ) > "$OUT/step-04-install.txt" 2>&1
	cat "$OUT/step-04-install.txt" >> "$LOG"
	grep -q 'com.android.vending' "$OUT/step-04-install.txt" \
		&& verdict "4 play: vending installed" PASS || verdict "4 play: vending installed" FAIL
else
	verdict "4 play: vending installed" UNPROVEN
	say "no Play package in the image and no --play dir given; this image has no Play layer"
fi

CMP=$(A /system/bin/cmd package resolve-activity --brief com.android.vending 2>/dev/null | tail -n 1 | tr -d '\r')
say "resolve-activity com.android.vending -> ${CMP:-none}"
if [ -n "$CMP" ] && [ "$CMP" != none ]; then
	A /system/bin/am start -W -n "$CMP" > "$OUT/step-04-start.txt" 2>&1
	cat "$OUT/step-04-start.txt" >> "$LOG"
	logcat_snap step-04
	{ A /system/bin/dumpsys window | grep -m2 -i 'mCurrentFocus\|mFocusedApp'; } >> "$OUT/step-04-start.txt" 2>&1
	grep -q 'Status: ok' "$OUT/step-04-start.txt" && grep -q 'com.android.vending' "$OUT/step-04-start.txt" \
		&& verdict "4 play: Store opens (am start -W)" PASS || verdict "4 play: Store opens (am start -W)" FAIL
	verdict "4 play: sign-in (owner's account, by hand)" UNPROVEN
	say "HUMAN STEP: on the phone, open Play, sign in with the owner's account, then re-run with --skip-install"
else
	verdict "4 play: Store opens (am start -W)" UNPROVEN
fi

step "5 one app installs and runs"
if [ -z "$APK" ]; then
	verdict "5 app: apk provided (--apk)" UNPROVEN
	say "no --apk given: nothing to install"
else
	# /data inside the container is the userdata partition, bound rbind, so a
	# file copied to the host side is /data/local/tmp inside Android.
	D=$(sed -n 's/^lxc.mount.entry = \([^ ]*\) data none.*/\1/p' /var/lib/waydroid/lxc/waydroid/config 2>/dev/null | head -n 1)
	[ -n "$D" ] || D=/var/lib/waydroid/userdata
	mkdir -p "$D/local/tmp"
	cp "$APK" "$D/local/tmp/live-test.apk" || { verdict "5 app: apk copied in" FAIL; }
	chmod 644 "$D/local/tmp/live-test.apk" 2>/dev/null
	A /system/bin/pm install -r -g /data/local/tmp/live-test.apk > "$OUT/step-05-install.txt" 2>&1
	cat "$OUT/step-05-install.txt" >> "$LOG"
	grep -q '^Success' "$OUT/step-05-install.txt" && verdict "5 app: pm install Success" PASS || verdict "5 app: pm install Success" FAIL
	PKG=$(A /system/bin/pm list packages -3 2>/dev/null | tail -n 1 | sed 's/package://' | tr -d '\r')
	say "third-party package: ${PKG:-none}"
	if [ -n "$PKG" ]; then
		A /system/bin/monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 > "$OUT/step-05-start.txt" 2>&1
		sleep 8
		{ A /system/bin/dumpsys activity activities | grep -m3 -i 'topResumedActivity\|ResumedActivity'
		  A /system/bin/pidof "$PKG"; } > "$OUT/step-05-running.txt" 2>&1
		cat "$OUT/step-05-running.txt" >> "$LOG"
		grep -q "$PKG" "$OUT/step-05-running.txt" \
			&& verdict "5 app: runs ($PKG in the foreground)" PASS || verdict "5 app: runs ($PKG in the foreground)" FAIL
		A /system/bin/dumpsys gfxinfo "$PKG" > "$OUT/step-05-gfxinfo.txt" 2>&1
	fi
	logcat_snap step-05
fi

dmesg_snap step-99
step "summary"
{
	echo "kernel: $(uname -r) $(uname -v)"
	echo "renderer: $(grep -m1 GLES: "$OUT/step-03-renderer.txt" 2>/dev/null)"
	echo "PASS=$PASS FAIL=$FAILED UNPROVEN=$UNPROVEN"
	echo "evidence: $OUT"
} | tee -a "$LOG"
[ "$FAILED" = 0 ] || exit 1
exit 0
