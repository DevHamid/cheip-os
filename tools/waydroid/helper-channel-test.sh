#!/bin/sh
# helper-channel-test.sh - checks which system-image channel cheip-helper's
# Android setup would download from, without a phone and without the network.
#
# The function under test is EXTRACTED from system/cheip-helper (not retyped),
# so this test follows the shipped code instead of a copy of it. The only
# thing it redirects is CHEIP_DIR, which is how the override file is found.
#
# Run from the repository root:  sh tools/waydroid/helper-channel-test.sh
# Exit: 0 all cases pass, 1 a case failed, 2 the function could not be read.

set -u

HELPER=${HELPER:-system/cheip-helper}
UP64=https://ota.waydro.id/system/lineage/waydroid_arm64/VANILLA.json
REL=https://github.com/DevHamid/cheip-os/releases/download/waydroid-sandbox-1/VANILLA.json

[ -r "$HELPER" ] || { echo "missing $HELPER (run from the repo root)" >&2; exit 2; }
FN=$(sed -n '/^wd_system_json() {$/,/^}$/p' "$HELPER")
[ -n "$FN" ] || { echo "wd_system_json() not found in $HELPER" >&2; exit 2; }

T=$(mktemp -d) || exit 2
trap 'rm -rf "$T"' EXIT

# call <cheip-dir> <arch>  -> prints the channel the helper would use
call() {
	CHEIP_DIR=$1
	export CHEIP_DIR
	sh -c "$FN"'
wd_system_json "$1"' sh "$2"
}

fail=0
n=0
check() { # name expected actual
	n=$((n + 1))
	if [ "$2" = "$3" ]; then
		printf 'ok   %-34s %s\n' "$1" "$3"
	else
		printf 'FAIL %-34s want %s got %s\n' "$1" "$2" "$3"
		fail=$((fail + 1))
	fi
}

mkdir -p "$T/a" "$T/b" "$T/c" "$T/d" "$T/e"

# 1. no override file at all: upstream, per architecture
check "no file, arm64" "$UP64" "$(call "$T/a" waydroid_arm64)"
check "no file, arm" https://ota.waydro.id/system/lineage/waydroid_arm/VANILLA.json "$(call "$T/a" waydroid_arm)"
check "no file, arm64_only" https://ota.waydro.id/system/lineage/waydroid_arm64_only/VANILLA.json "$(call "$T/a" waydroid_arm64_only)"

# 2. the release JSON we publish for the sandboxed-Play image
printf '%s\n' "$REL" > "$T/b/waydroid-system.json"
check "release VANILLA.json" "$REL" "$(call "$T/b" waydroid_arm64)"

# 3. a file with CRLF and surrounding spaces still yields a usable URL
printf '  %s  \r\n' "$REL" > "$T/c/waydroid-system.json"
check "CRLF + spaces trimmed" "$REL" "$(call "$T/c" waydroid_arm64)"

# 4. an empty file is not an override
: > "$T/d/waydroid-system.json"
check "empty file -> upstream" "$UP64" "$(call "$T/d" waydroid_arm64)"

# 5. junk (not a URL) is ignored instead of breaking the setup
printf 'file:///srv/waydroid/VANILLA.json\n' > "$T/e/waydroid-system.json"
check "non-http value ignored" "$UP64" "$(call "$T/e" waydroid_arm64)"

# 6. the override applies to the system image only: the vendor line is still
#    hardcoded upstream, and this is the check that keeps it that way.
n=$((n + 1))
if grep -q 'vendor) J=https://ota.waydro.id/vendor/$A/MAINLINE.json ;;' "$HELPER"; then
	printf 'ok   %-34s %s\n' "vendor stays on upstream MAINLINE" "yes"
else
	printf 'FAIL %-34s %s\n' "vendor stays on upstream MAINLINE" "the vendor channel moved - there is no CHEIP vendor build"
	fail=$((fail + 1))
fi

if [ "$fail" = 0 ]; then
	echo "PASS: $n checks"
	exit 0
fi
echo "FAIL: $fail check(s)"
exit 1
