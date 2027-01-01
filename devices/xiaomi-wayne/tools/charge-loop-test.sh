#!/bin/sh
# Offline test for the charging loop in system/cheip-shell.initd.
#
# The loop cannot be exercised without a phone, and on wayne there is no
# charger at all to exercise it against (0% battery, handset off). This runs
# the REAL loop body - extracted from the init script, not retyped - against a
# fake /sys/class/power_supply tree, once per case:
#
#   wayne, cable in   -> pm660-charger/current_max = 1500000, both supplies logged
#   wayne, cable out  -> current_max untouched
#   Lumia             -> smbb-usbin/charge_control_limit and smbb-bif/current_max = 1000000
#
# usage: sh devices/xiaomi-wayne/tools/charge-loop-test.sh [repo root]
# exit 0 = every case passed.

ROOT=${1:-$(cd "$(dirname "$0")/../../.." && pwd)}
INIT=$ROOT/system/cheip-shell.initd
[ -r "$INIT" ] || { echo "FAIL: $INIT not readable"; exit 1; }

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
FAILS=0

# the loop body, verbatim: from the Lumia knobs to the driver-message grep
awk '/for p in smbb-usbin smbb-dcin; do/{f=1} f{print} /dmesg 2>\/dev\/null \| grep -iE/{exit}' \
	"$INIT" | sed 's#/sys/class/power_supply#${R}#g' > "$T/body.sh"
[ -s "$T/body.sh" ] || { echo "FAIL: could not extract the loop from $INIT"; exit 1; }
grep -q 'pm660-charger' "$T/body.sh" || { echo "FAIL: extracted body has no wayne knob"; exit 1; }

# run the body once, with the log path and dmesg redirected
{ echo 'R=$1; LOG=$2; dmesg() { :; }; for once in 1; do'
  sed 's#> /var/log/cheip-charger.txt#> "$LOG"#; s#>> /var/log/cheip-charger.txt#>> "$LOG"#' "$T/body.sh"
  echo 'done'; } > "$T/run1.sh"
sh -n "$T/run1.sh" || { echo "FAIL: extracted body does not parse"; exit 1; }

mk() { # mk <path> <content>
	printf '%s\n' "$2" > "$1"
}
wayne_tree() {
	R=$T/sys
	mkdir -p "$R/class/power_supply/pm660-charger" "$R/class/power_supply/qcom-battery"
	mk "$R/class/power_supply/pm660-charger/type" USB
	mk "$R/class/power_supply/pm660-charger/online" "$1"
	mk "$R/class/power_supply/pm660-charger/current_max" 500000
	mk "$R/class/power_supply/pm660-charger/current_now" 225000
	mk "$R/class/power_supply/pm660-charger/status" Charging
	mk "$R/class/power_supply/pm660-charger/usb_type" SDP
	mk "$R/class/power_supply/qcom-battery/type" Battery
	mk "$R/class/power_supply/qcom-battery/capacity" 0
	mk "$R/class/power_supply/qcom-battery/current_now" -185000
	mk "$R/class/power_supply/qcom-battery/voltage_now" 3778000
	mk "$R/class/power_supply/qcom-battery/status" Discharging
	chmod a+w "$R/class/power_supply/pm660-charger/current_max"
}
check() { # check <what> <got> <want>
	if [ "$2" = "$3" ]; then
		echo "PASS: $1 = $2"
	else
		echo "FAIL: $1 = $2 (want $3)"
		FAILS=$((FAILS + 1))
	fi
}

wayne_tree 1
sh "$T/run1.sh" "$T/sys/class/power_supply" "$T/log1"
check "wayne cable in, current_max" "$(cat "$T/sys/class/power_supply/pm660-charger/current_max")" 1500000
check "log has the charger line" "$(grep -c '^pm660-charger:' "$T/log1")" 1
check "log has the pack line" "$(grep -c '^qcom-battery:.*cap 0 in -185000uA' "$T/log1")" 1

wayne_tree 0
sh "$T/run1.sh" "$T/sys/class/power_supply" "$T/log2"
check "wayne cable out, current_max untouched" "$(cat "$T/sys/class/power_supply/pm660-charger/current_max")" 500000

rm -rf "$T/sys"
R=$T/sys
mkdir -p "$R/class/power_supply/smbb-usbin" "$R/class/power_supply/smbb-bif"
mk "$R/class/power_supply/smbb-usbin/type" USB
mk "$R/class/power_supply/smbb-usbin/online" 1
mk "$R/class/power_supply/smbb-usbin/charge_control_limit" 500000
mk "$R/class/power_supply/smbb-bif/type" Battery
mk "$R/class/power_supply/smbb-bif/current_max" 500000
mk "$R/class/power_supply/smbb-bif/voltage_max" 4400000
mk "$R/class/power_supply/smbb-bif/present" 1
mk "$R/class/power_supply/smbb-bif/status" Charging
chmod a+w "$R/class/power_supply/smbb-usbin/charge_control_limit" "$R/class/power_supply/smbb-bif/current_max"
sh "$T/run1.sh" "$T/sys/class/power_supply" "$T/log3"
check "Lumia charge_control_limit" "$(cat "$R/class/power_supply/smbb-usbin/charge_control_limit")" 1000000
check "Lumia smbb-bif current_max" "$(cat "$R/class/power_supply/smbb-bif/current_max")" 1000000
check "Lumia stop voltage logged" "$(grep -c 'stop voltage 4400000 uV, present 1' "$T/log3")" 1

[ "$FAILS" -eq 0 ] && echo "all cases passed" || echo "$FAILS case(s) failed"
exit "$FAILS"
