#!/bin/sh
# Stub harness for the wayne UUID-independent root/boot fallback (0003).
# Runs the REAL find_root_partition/find_boot_partition/find_labeled_* against a
# simulated block layer (fake /dev nodes, stub blkid/timed_run). No block device
# is touched.
set -u
FUNCS="${1:?usage: initramfs-uuid-fallback-stub.sh <init_functions.sh>}"
[ -r "$FUNCS" ] || { echo "cannot read $FUNCS"; exit 1; }

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"
for d in mmcblk1p61 loop1 loop1p1 loop1p2; do : > "$T/dev_$d"; done

cat > "$T/bin/blkid" <<'EOS'
#!/bin/sh
# stub blkid over $DB: "<dev> LABEL=<l> UUID=<u>" per line
lookup() {
	awk -v d="$1" -v f="$2" '$1==d{for(i=2;i<=NF;i++){split($i,a,"=");if(a[1]==f){print a[2];exit}}}' "$DB"
}
uuid=""; label=0; value=0; token=""; dev=""
while [ $# -gt 0 ]; do
	case "$1" in
	--uuid) uuid="$2"; shift 2 ;;
	-t) token="$2"; shift 2 ;;
	-s) [ "$2" = LABEL ] && label=1; [ "$2" = UUID ] && uuidflag=1; shift 2 ;;
	-o) [ "$2" = value ] && value=1; shift 2 ;;
	*) dev="$1"; shift ;;
	esac
done
if [ -n "$uuid" ]; then
	for d in $DEVS; do [ "$(lookup "$d" UUID)" = "$uuid" ] && { echo "$d"; exit 0; }; done
	exit 2
fi
if [ -n "$token" ]; then
	k="${token%%=*}"; v="${token#*=}"
	for d in $DEVS; do
		[ "$(lookup "$d" "$k")" = "$v" ] || continue
		[ -n "$dev" ] && [ "$dev" != "$d" ] && continue
		[ "$value" = 1 ] && { lookup "$d" LABEL; exit 0; }
		echo "$d"; exit 0
	done
	exit 2
fi
[ "$value" = 1 ] && { [ "$label" = 1 ] && lookup "$dev" LABEL; [ "$uuidflag" = 1 ] && lookup "$dev" UUID; exit 0; }
lookup "$dev" UUID
EOS
cat > "$T/bin/timed_run" <<'EOS'
#!/bin/sh
shift; exec "$@"
EOS
chmod +x "$T/bin/blkid" "$T/bin/timed_run"

FAILS=0
check() { # $1 expected $2 actual $3 label
	if [ "$2" = "$1" ]; then echo "ok: $3"
	else echo "FAIL: $3"; echo "  expected [$1]"; echo "  actual   [$2]"; FAILS=$((FAILS + 1)); fi
}
scenario() { # $1 db text, $2 devs, $3 snippet
	printf '%s\n' "$1" > "$T/db"
	# bash: the file uses process substitution in setup_log(), which dash does
	# not parse (it fails on the pristine file too). busybox ash is the real
	# initramfs shell and parses it as well.
	# stdout and stderr are kept apart: the functions log on stderr and the
	# caller captures only the device path on stdout (as in the real initramfs).
	printf '%s\n' '. "$FUNCS"; get_uptime_seconds() { echo 1; }' "$3" > "$T/scn"
	DB="$T/db" DEVS="$2" PATH="$T/bin:$PATH" T="$T" FUNCS="$FUNCS" LOG_PREFIX="[pmOS-rd]" \
		bash "$T/scn" 2>"$T/err"
	cat "$T/err"
}

ROOT_A=70fc6b79-3ac6-4db8-a76d-1367e63658bf
ROOT_WRONG=d8222616-f7cf-46b2-9054-a4240070991b
BOOT_WRONG=ae8bcff2-6475-43fc-a353-7458df21e603
DB_A="$T/dev_loop1p2 LABEL=pmOS_root UUID=$ROOT_A"
DB_B="$T/dev_loop1 LABEL=pmOS_boot UUID=91f7a8f6-0721-4269-b94c-67f0b2373e8b
$T/dev_loop1p2 LABEL=pmOS_root UUID=$ROOT_A"
DB_C="$T/dev_mmcblk1p61 LABEL=userdata UUID=11111111-2222-3333-4444-555555555555"

echo "== (a) matching UUID takes the fast path, no fallback message"
out="$(scenario "$DB_A" "$T/dev_loop1p2" "
	SUBPARTITION_DEV=\"\"; SUBPARTITION_LOOP=\"\"
	root_uuid=$ROOT_A; root_path=\"\"
	find_root_partition partition
	echo \"RESULT \$partition\"")"
check "$T/dev_loop1p2" "$(printf '%s\n' "$out" | grep '^RESULT ' | tail -n1 | sed 's/^RESULT //')" "(a) matching UUID resolves to loop1p2"
check "0" "$(printf '%s\n' "$out" | grep -c 'falling back')" "(a) no fallback message"

echo
echo "== (b) mismatched UUID falls back to LABEL and sets PMOS_ROOT"
out="$(scenario "$DB_B" "$T/dev_loop1 $T/dev_loop1p2" "
	SUBPARTITION_DEV=\"$T/dev_loop1\"; SUBPARTITION_LOOP=\"$T/dev_loop1\"
	root_uuid=$ROOT_WRONG; root_path=\"\"
	find_root_partition partition
	echo \"RESULT \$PMOS_ROOT\"")"
check "$T/dev_loop1p2" "$(printf '%s\n' "$out" | grep '^RESULT ' | tail -n1 | sed 's/^RESULT //')" "(b) root device is the fallback device"
check "WARNING: pmos_root UUID $ROOT_WRONG not found, falling back to LABEL=pmOS_root on $T/dev_loop1p2 (UUID $ROOT_A)" \
	"$(printf '%s\n' "$out" | sed 's/^\[pmOS-rd\] //' | grep WARNING)" "(b) warning names device, cmdline UUID and found UUID"
check "" "$(printf '%s\n' "$out" | grep '^RESULT ' | grep 'WARNING')" "(b) warning does not leak into the captured device path"

echo
echo "== (b2) mismatched boot UUID falls back to LABEL=pmOS_boot, warning logged once"
out="$(scenario "$DB_B" "$T/dev_loop1 $T/dev_loop1p2" "
	SUBPARTITION_DEV=\"\"; SUBPARTITION_LOOP=\"\"
	boot_uuid=$BOOT_WRONG; boot_path=\"\"; stowaway=\"\"
	find_boot_partition b1; find_boot_partition b2; find_boot_partition b3
	echo \"RESULT \$PMOS_BOOT\"")"
check "$T/dev_loop1" "$(printf '%s\n' "$out" | grep '^RESULT ' | tail -n1 | sed 's/^RESULT //')" "(b2) boot device is the fallback device"
check "1" "$(printf '%s\n' "$out" | grep -c 'WARNING: pmos_boot')" "(b2) boot warning printed once across three polls"

echo
echo "== (c) no match at all: empty result, no warning, returns 0"
out="$(scenario "$DB_C" "$T/dev_mmcblk1p61" "
	SUBPARTITION_DEV=\"\"; SUBPARTITION_LOOP=\"\"
	root_uuid=$ROOT_WRONG; root_path=\"\"
	find_root_partition partition
	rc=\$?
	echo \"RESULT rc=\$rc PMOS_ROOT=[\$PMOS_ROOT]\"")"
check "RESULT rc=0 PMOS_ROOT=[]" "$(printf '%s\n' "$out" | grep '^RESULT ' | tail -n1)" "(c) empty result and return 0 (no halt)"
check "0" "$(printf '%s\n' "$out" | grep -c 'WARNING')" "(c) no warning when nothing matches"

echo
echo "== (d) boot captured from the loop when root was found by LABEL"
printf '%s\n' "$DB_B" > "$T/db"
out="$(DB="$T/db" DEVS="$T/dev_loop1 $T/dev_loop1p2" PATH="$T/bin:$PATH" T="$T" FUNCS="$FUNCS" LOG_PREFIX="[pmOS-rd]" bash -c '
	. "$FUNCS"; get_uptime_seconds() { echo 1; }
	SUBPARTITION_DEV="$T/dev_loop1"; SUBPARTITION_LOOP="$T/dev_loop1"
	root_uuid=d8222616-f7cf-46b2-9054-a4240070991b; root_path=""
	find_root_partition partition
	echo "RESULT boot=$(find_labeled_subpartition "$SUBPARTITION_LOOP" pmOS_boot) root=$PMOS_ROOT"' 2>/dev/null)"
check "RESULT boot=$T/dev_loop1 root=$T/dev_loop1p2" "$(printf '%s\n' "$out" | grep '^RESULT ' | tail -n1)" "(d) pmOS_boot is readable on the loop that carries the fallback root"

echo
if [ "$FAILS" -eq 0 ]; then echo "RESULT: all checks passed"; else echo "RESULT: $FAILS check(s) failed"; exit 1; fi