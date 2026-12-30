#!/bin/sh
# modem-data-probe.sh - one runnable pass over the wayne (Mi 6X) modem and
# mobile-data stack, meant to run right after a flash.
#
#   sudo sh modem-data-probe.sh              # probe: read, then load ipa2_lite
#   sudo sh modem-data-probe.sh connect      # also open a bearer and ping
#
# Runs ON THE PHONE. Root-safe: with no root it re-executes itself through
# passwordless doas/sudo and otherwise exits 2 (it never prompts). Idempotent:
# every run overwrites its report, modprobe/insmod are no-ops once the module
# is loaded, and the trap removes everything it created in /tmp. The one
# exception is /tmp/modem-probe-report.txt, which is the point of the run;
# delete it yourself. It writes nothing outside /tmp and never writes a
# partition, never reboots and never unloads a module (unbinding ipa2_lite
# stops the modem: the driver sets suppress_bind_attrs for that reason).
#
# Loading ipa2_lite after the modem is already up makes the driver stop and
# restart the modem once (patch 0013, "modem ordering"); the probe waits for
# it and says so in the report. That is the only state change in probe mode.
# "connect" is explicitly state-changing: it creates a bearer, may add one
# host route for the test, pings, and disconnects again unless KEEP=1.
#
# Report: /tmp/modem-probe-report.txt. Exit codes:
#   0  the whole stack is there: modem remoteproc running, QRTR answers,
#      ipa2_lite bound, rmnet_ipa0 present and ModemManager listed it; in
#      connect mode also an address and both packet counters moved.
#   1  the probe could not start (no /tmp, no report file) or was interrupted
#   2  not root and no passwordless doas/sudo
#   3  no modem node: the 4080000 remoteproc is absent or not running, or it
#      is running but nothing answers on QRTR (glink/smp2p edge)
#   4  no data node or a step failed: CONFIG_QCOM_IPA2_LITE missing, the
#      ipa-lite-v2.6 DT node absent/disabled, ipa2_lite not loadable (vermagic
#      mismatch included), 14780000.ipa not bound, rmnet_ipa0 absent, qmicli
#      refused, or (connect) mmcli/ping failed
#   5  silence: every command returned 0 but nothing moved - mmcli -L lists no
#      modem although rmnet_ipa0 exists, no address appeared after a successful
#      connect, or ping returned 0 while tx_packets did not move
#
# Env: APN=internet PING_TARGET=8.8.8.8 PING_COUNT=20 PING_SIZE=1300 SOAK=0
#      WAIT_IPA=30 WAIT_MODEM=60 KEEP=1 MODEM_PROBE_REPORT=<path>
#      PROBE_ROOT=<dir> PROBE_RELEASE=<release> are for the offline self-test
#      only: PROBE_ROOT makes every path relative to a fixture tree and
#      suppresses module loading; "connect" still runs the fixture's stubs.

REPORT=${MODEM_PROBE_REPORT:-/tmp/modem-probe-report.txt}
MODE=probe
APN=${APN:-internet}
PING_TARGET=${PING_TARGET:-8.8.8.8}
PING_COUNT=${PING_COUNT:-20}
PING_SIZE=${PING_SIZE:-1300}
SOAK=${SOAK:-0}
WAIT_IPA=${WAIT_IPA:-30}
WAIT_MODEM=${WAIT_MODEM:-60}
KEEP=${KEEP:-0}
ROOT=${PROBE_ROOT:-}
RELEASE=${PROBE_RELEASE:-}

for a in "$@"; do
	case $a in
	connect) MODE=connect ;;
	probe) MODE=probe ;;
	-h|--help)
		sed -n '2,45p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	*)
		echo "modem-data-probe: unknown argument: $a (use 'connect' or nothing)" >&2
		exit 1
		;;
	esac
done

# ---------- root ------------------------------------------------------------
if [ -z "$ROOT" ] && [ "$(id -u)" != 0 ]; then
	SUDO=""
	for c in doas sudo; do
		if command -v "$c" >/dev/null 2>&1 && $c -n true 2>/dev/null; then
			SUDO=$c
			break
		fi
	done
	if [ -z "$SUDO" ]; then
		echo "modem-data-probe: not root and no passwordless doas/sudo; rerun as root" >&2
		exit 2
	fi
	exec $SUDO sh "$0" "$@"
fi

SYS=$ROOT/sys
PROC=$ROOT/proc
ETC=$ROOT/etc
LIB=$ROOT/lib
BOOT=$ROOT/boot
[ -n "$RELEASE" ] || RELEASE=$(uname -r)

TMP=/tmp/modem-probe.$$
mkdir -p "$TMP" || exit 1
ROUTE_ADDED=0
BEARER_UP=0
cleanup() {
	[ "$ROUTE_ADDED" = 1 ] && [ -n "$IFACE" ] && \
		ip route del "$PING_TARGET/32" dev "$IFACE" 2>/dev/null
	[ "$BEARER_UP" = 1 ] && [ "$KEEP" != 1 ] && [ -n "$MODEM_IDX" ] && \
		mmcli -m "$MODEM_IDX" --simple-disconnect >/dev/null 2>&1
	rm -rf "$TMP"
}
trap cleanup EXIT
trap 'cleanup; exit 1' INT TERM

: >"$REPORT" || exit 1
say() { printf '%s\n' "$*" | tee -a "$REPORT"; }
pass() { say "PASS  $*"; }
fail() { say "FAIL  $*"; }
skip() { say "SKIP  $*"; }
note() { say "NOTE  $*"; }

have() { command -v "$1" >/dev/null 2>&1; }
to() { # to SECONDS CMD... - run CMD under timeout when timeout(1) exists
	t=$1; shift
	if have timeout; then timeout "$t" "$@"; else "$@"; fi
}
redact() { sed -E 's/(IMEI|MEID|ESN|IMSI|ICCID|MSISDN)([^,;]*)/\1 <redacted>/g'; }
kmsg() { dmesg 2>/dev/null || cat /var/log/cheip-kmsg.log 2>/dev/null; }
now() { cut -d' ' -f1 "$PROC/uptime" 2>/dev/null || echo 0; }

MODEM_OK=1	# 0 = no modem node (exit 3)
DATA_OK=1	# 0 = no IPA data node or the module cannot load (exit 4)
CMD_OK=1	# 0 = a required command/state check failed (exit 4)
SILENT=0	# 1 = everything answered but nothing moved (exit 5)
TRAFFIC_OK=0
LOADED_NOW=0
MODEM_IDX=""
IFACE=""

say "== wayne modem/data bring-up probe  $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
say "mode   : $MODE"
say "kernel : $RELEASE / $(uname -v 2>/dev/null)"
say "cmdline: $(tr '\000' ' ' <"$PROC/cmdline" 2>/dev/null)"
say "uptime : $(now)s"

# ---------- 1. kernel config ------------------------------------------------
say ""
say "-- 1. kernel config --"
CFG=""
CFGZ=0
if [ -r "$BOOT/config-$RELEASE" ]; then
	CFG=$BOOT/config-$RELEASE
elif [ -r "$PROC/config.gz" ]; then
	CFGZ=1
else
	skip "no $BOOT/config-$RELEASE and no $PROC/config.gz - config not checkable"
fi
cfg_get() {
	if [ -n "$CFG" ]; then
		grep -E "^$1=" "$CFG" 2>/dev/null
	elif [ "$CFGZ" = 1 ]; then
		zcat "$PROC/config.gz" 2>/dev/null | grep -E "^$1="
	fi
}
cfg_unset() {
	if [ -n "$CFG" ]; then
		grep -qE "^# $1 is not set" "$CFG" 2>/dev/null
	elif [ "$CFGZ" = 1 ]; then
		zcat "$PROC/config.gz" 2>/dev/null | grep -qE "^# $1 is not set"
	else
		return 1
	fi
}
IPA_CFG=""
if [ -n "$CFG" ] || [ "$CFGZ" = 1 ]; then
	for sym in CONFIG_QCOM_IPA2_LITE CONFIG_QCOM_Q6V5_MSS CONFIG_QCOM_RMTFS_MEM \
		   CONFIG_QRTR CONFIG_QRTR_SMD CONFIG_RMNET CONFIG_QCOM_QMI_HELPERS; do
		line=$(cfg_get "$sym")
		if [ -n "$line" ]; then
			say "  $line"
			[ "$sym" = CONFIG_QCOM_IPA2_LITE ] && IPA_CFG=$line
		elif cfg_unset "$sym"; then
			say "  # $sym is not set"
		else
			say "  $sym: not in this config"
		fi
	done
	if [ -z "$IPA_CFG" ]; then
		fail "CONFIG_QCOM_IPA2_LITE is not set - this kernel cannot carry the data path"
		DATA_OK=0
	elif [ "${IPA_CFG##*=}" = m ] || [ "${IPA_CFG##*=}" = y ]; then
		pass "the IPA 2.6L driver is built (${IPA_CFG##*=})"
	else
		fail "CONFIG_QCOM_IPA2_LITE=${IPA_CFG##*=} is neither m nor y"
		DATA_OK=0
	fi
fi

# ---------- 2. device tree --------------------------------------------------
say ""
say "-- 2. device tree --"
DT=$PROC/device-tree
IPA_DT=""
for d in "$DT"/soc*/ipa@14780000 "$DT"/ipa@14780000; do
	[ -d "$d" ] && { IPA_DT=$d; break; }
done
if [ -n "$IPA_DT" ]; then
	compat=$(tr '\000' ' ' <"$IPA_DT/compatible" 2>/dev/null)
	say "  node        : $IPA_DT"
	say "  compatible  : $compat"
	st=$(tr -d '\000' <"$IPA_DT/status" 2>/dev/null)
	[ -n "$st" ] || st=okay
	say "  status      : $st"
	for prop in reg clocks interrupts interconnects iommus modem-remoteproc; do
		if [ -e "$IPA_DT/$prop" ]; then
			say "  $prop: present ($(wc -c <"$IPA_DT/$prop" 2>/dev/null) bytes)"
		else
			say "  $prop: ABSENT"
		fi
	done
	case $compat in
	*qcom,ipa-lite-v2.6*) pass "compatible is qcom,ipa-lite-v2.6" ;;
	*) fail "compatible is not qcom,ipa-lite-v2.6 - the ipa2_lite driver will not bind"; DATA_OK=0 ;;
	esac
	if [ "$st" = okay ] || [ "$st" = ok ]; then
		pass "IPA node is enabled"
	else
		fail "IPA node status=$st - patch 0017's &ipa override is missing from the wayne DTS"
		DATA_OK=0
	fi
	[ -e "$IPA_DT/modem-remoteproc" ] || note "no modem-remoteproc phandle: the driver cannot order itself against the modem"
else
	fail "no ipa@14780000 node under $DT/soc* - this DTB does not carry patch 0017"
	note "check the image's DTB offline before flashing: tools/pull-image-file.py --partition-scan /dtbs/qcom/sdm660-xiaomi-wayne.dtb"
	DATA_OK=0
fi

MSS_DT=""
for d in "$DT"/soc*/remoteproc@4080000 "$DT"/remoteproc@4080000; do
	[ -d "$d" ] && { MSS_DT=$d; break; }
done
if [ -n "$MSS_DT" ]; then
	compat=$(tr '\000' ' ' <"$MSS_DT/compatible" 2>/dev/null)
	st=$(tr -d '\000' <"$MSS_DT/status" 2>/dev/null)
	[ -n "$st" ] || st=okay
	say "  modem node  : $MSS_DT"
	say "  compatible  : $compat"
	say "  status      : $st"
	[ -e "$MSS_DT/firmware-name" ] && \
		say "  firmware    : $(tr '\000' ' ' <"$MSS_DT/firmware-name")"
	[ -d "$MSS_DT/glink-edge" ] && pass "glink-edge present (label $(tr -d '\000' <"$MSS_DT/glink-edge/label" 2>/dev/null))" \
		|| { fail "no glink-edge under the modem node - QRTR cannot come up"; MODEM_OK=0; }
	if [ "$st" = okay ] || [ "$st" = ok ]; then
		pass "modem node is enabled"
	else
		fail "modem node status=$st - the board DTS did not enable &remoteproc_mss"
		MODEM_OK=0
	fi
else
	fail "no remoteproc@4080000 node - this DTB has no modem"
	MODEM_OK=0
fi
if [ -d "$DT/smp2p-mpss" ]; then
	pass "smp2p-mpss present (qcom,smem = the modem pair <435>, <428>)"
else
	fail "no smp2p-mpss node - the modem's ready/fatal/stop signals are missing"
	MODEM_OK=0
fi
if [ -d "$DT"/soc*/memory@85e00000 ]; then
	pass "rmtfs_mem present (memory@85e00000)"
else
	note "no rmtfs_mem at 0x85e00000 - rmtfs will have nothing to serve"
fi

# ---------- 3. firmware -----------------------------------------------------
say ""
say "-- 3. firmware the modem asks for --"
FWP="$SYS/module/firmware_class/parameters/path"
if [ -r "$FWP" ]; then
	FWDIR=$(cat "$FWP" 2>/dev/null)
	say "  firmware_class path: ${FWDIR:-<empty>}"
	for f in modem.mdt mba.mbn image/modem.mdt modem/modem.mdt; do
		if [ -e "${FWDIR:-/nonexistent}/$f" ]; then
			pass "  ${FWDIR}/$f readable ($(wc -c <"${FWDIR}/$f" 2>/dev/null) bytes)"
			break
		fi
	done
	[ -d "$FWDIR" ] && { say "  $FWDIR:"; ls "$FWDIR" 2>/dev/null | head -12 | sed 's/^/    /' | tee -a "$REPORT"; }
else
	skip "no $FWP - msm-firmware-loader is not installed"
fi
ML=$LIB/firmware/msm-firmware-loader/mnt
if [ -d "$ML" ]; then
	say "  loader mounts: $(ls "$ML" 2>/dev/null | tr '\n' ' ')"
	[ -e "$ML/modem/image/modem.mdt" ] && pass "modem.mdt is under the loader mount" \
		|| note "no modem/image/modem.mdt under $ML - check apk info -L msm-firmware-loader"
else
	skip "no $ML - firmware comes from somewhere else"
fi

# ---------- 4. modem remoteproc --------------------------------------------
say ""
say "-- 4. modem remoteproc --"
RP=""
for r in "$SYS"/class/remoteproc/*; do
	[ -d "$r" ] || continue
	nm=$(cat "$r/name" 2>/dev/null || basename "$r")
	say "  $(basename "$r"): name=$nm state=$(cat "$r/state" 2>/dev/null)"
	case $nm in *4080000*|*modem*) RP=$r ;; esac
done
if [ -n "$RP" ]; then
	st=$(cat "$RP/state" 2>/dev/null)
	if [ "$st" = running ]; then
		pass "modem remoteproc is running"
	elif [ "$st" = crashed ]; then
		fail "modem remoteproc state=crashed (the firmware died)"
		MODEM_OK=0
	else
		# A boot or an IPA-triggered restart may still be in progress; a
		# crashed state above is the one that fails without waiting.
		say "  state=${st:-unknown}; waiting up to ${WAIT_MODEM}s for running"
		i=0
		while [ "$i" -lt "$WAIT_MODEM" ]; do
			sleep 1
			i=$((i + 1))
			st=$(cat "$RP/state" 2>/dev/null)
			[ "$st" = running ] && break
		done
		if [ "$st" = running ]; then
			pass "modem remoteproc reached running"
		else
			fail "modem remoteproc state=${st:-unknown} after ${WAIT_MODEM}s (need running)"
			MODEM_OK=0
		fi
	fi
	[ -e "$RP/firmware" ] && say "  firmware: $(cat "$RP/firmware" 2>/dev/null)"
else
	fail "no remoteproc named *4080000*/*modem* - the modem node did not register"
	MODEM_OK=0
fi

K=$(kmsg)
say "  dmesg (modem/q6v5/remoteproc), tail 25:"
echo "$K" | grep -aiE 'q6v5|remoteproc|mba|mpss|modem' | tail -25 | tee -a "$REPORT"
if echo "$K" | grep -qa 'remote processor modem is now up'; then
	pass "dmesg: the modem reported 'now up'"
fi
if echo "$K" | grep -qaE 'Assertion failed|ps_logging_helper|fatal error|remoteproc.*crash'; then
	fail "dmesg carries the firmware assertion/crash signature - the modem died"
	note "the 2026-12-21 baseline: up at t=27 s, ps_logging_helper.c:1043 assertion at t=185 s without an IPA driver"
	MODEM_OK=0
fi
if echo "$K" | grep -qa 'modem is already running, restarting it after the IPA setup'; then
	note "ipa2_lite was loaded after the modem was up: the driver stopped and restarted the modem (patch 0013)"
fi
if echo "$K" | grep -qa 'modem remoteproc not ready'; then
	note "ipa2_lite probe deferred: 'modem remoteproc not ready'"
fi

# ---------- 5. services -----------------------------------------------------
say ""
say "-- 5. services --"
[ -r "$ETC/wayne-modem-control-plane" ] && \
	say "  $(tr '\n' ';' <"$ETC/wayne-modem-control-plane")"
for s in rmtfs tqftpserv dbus modemmanager; do
	if have rc-service; then
		if rc-service "$s" status >/dev/null 2>&1; then
			pass "rc-service $s: started"
		else
			rc-service "$s" status 2>&1 | head -2 | sed 's/^/    /' | tee -a "$REPORT"
			fail "rc-service $s: not started"
			[ "$s" = modemmanager ] && CMD_OK=0
		fi
	elif have pgrep; then
		case $s in
		modemmanager) pat=ModemManager ;;
		*) pat=$s ;;
		esac
		if pgrep -f "$pat" >/dev/null 2>&1; then pass "$s process is running"
		else fail "$s process is not running"; [ "$s" = modemmanager ] && CMD_OK=0; fi
	else
		skip "neither rc-service nor pgrep - $s state unknown"
	fi
done
for u in "$ROOT"/dev/qcom_rmtfs* "$ROOT"/dev/qrtr*; do
	[ -e "$u" ] && say "  $(basename "$u") present"
done

# ---------- 6. QRTR ---------------------------------------------------------
say ""
say "-- 6. QRTR / QMI --"
QRTR_NODE=0
if have qrtr-lookup; then
	QL=$(to 10 qrtr-lookup 2>&1)
	QRC=$?
	say "  qrtr-lookup (rc=$QRC):"
	echo "$QL" | head -25 | sed 's/^/    /' | tee -a "$REPORT"
	if [ "$QRC" != 0 ]; then
		fail "qrtr-lookup failed - the QRTR name service is not answering"
		CMD_OK=0
	elif [ -n "$QL" ]; then
		QRTR_NODE=1
		note "service 49 (0x31) is the IPA host QMI service; it can only appear after ipa2_lite binds (section 7)"
	else
		fail "qrtr-lookup returned nothing - no node on the QRTR bus"
		MODEM_OK=0
	fi
else
	skip "qrtr-lookup missing (apk add qrtr)"
fi

if have qmicli; then
	for c in --dms-get-operating-mode --uim-get-card-status \
		 --nas-get-serving-system --nas-get-signal-strength; do
		out=$(to 20 qmicli -d qrtr://0 "$c" 2>&1)
		rc=$?
		if [ "$rc" = 0 ]; then
			pass "qmicli $c"
			echo "$out" | redact | grep -vE '^$' | head -8 | sed 's/^/    /' | tee -a "$REPORT"
			if [ "$c" = --dms-get-operating-mode ]; then
				QRTR_NODE=1
				echo "$out" | grep -qi 'low-power' && \
					note "DMS says low-power: the modem is up but held in low power"
			fi
		else
			if [ "$c" = --dms-get-operating-mode ]; then
				fail "qmicli $c (rc=$rc) - the modem node exists but does not answer QMI"
				CMD_OK=0
			else
				note "qmicli $c not available (rc=$rc) - evidence only, not a gate"
			fi
			echo "$out" | redact | tail -4 | sed 's/^/    /' | tee -a "$REPORT"
		fi
	done
else
	skip "qmicli missing (apk add libqmi-utils)"
fi
if [ "$QRTR_NODE" = 0 ] && [ "$MODEM_OK" = 1 ]; then
	note "no QRTR answer yet: the modem may still be booting, or its glink edge is down"
fi

# ---------- 7. ipa2_lite ----------------------------------------------------
say ""
say "-- 7. ipa2_lite module and platform device --"
if [ -d "$SYS/module/ipa2_lite" ]; then
	pass "ipa2_lite is loaded"
	for p in enable test_mode dump; do
		[ -r "$SYS/module/ipa2_lite/parameters/$p" ] && \
			say "  param $p = $(cat "$SYS/module/ipa2_lite/parameters/$p")"
	done
	[ "$(cat "$SYS/module/ipa2_lite/parameters/enable" 2>/dev/null)" = N ] && {
		fail "ipa2_lite.enable=0: the driver is switched off on the command line"
		DATA_OK=0
	}
else
	note "ipa2_lite is not loaded (udev may load it from the DT modalias; otherwise it must come from /tmp)"
	KO=""
	for f in /tmp/ipa2_lite.ko /tmp/ipa2_lite.ko.zst; do
		[ -s "$f" ] && { KO=$f; break; }
	done
	INSTALLED=""
	have modinfo && INSTALLED=$(modinfo -n ipa2_lite 2>/dev/null)
	if [ -z "$KO" ] && [ -z "$INSTALLED" ]; then
		INSTALLED=$(find "$LIB/modules/$RELEASE" -name 'ipa2_lite.ko*' 2>/dev/null | head -1)
	fi
	if [ -z "$KO" ] && [ -z "$INSTALLED" ]; then
		fail "no ipa2_lite.ko in /lib/modules/$RELEASE and none in /tmp"
		note "pull it from the same build: tools/pull-image-file.py --manifest xiaomi-wayne-manifest.json --partition-scan /usr/lib/modules/$RELEASE/kernel/drivers/net/ipa2-lite/ipa2_lite.ko.zst --out /tmp/ipa2_lite.ko.zst --modinfo"
		DATA_OK=0
	else
		[ -n "$KO" ] || KO=$INSTALLED
		case $KO in
		*.zst)
			if have zstd; then
				zstd -d -c "$KO" >"$TMP/ipa2_lite.ko" 2>/dev/null && KO=$TMP/ipa2_lite.ko \
					|| { fail "cannot decompress $KO"; DATA_OK=0; KO=""; }
			else
				fail "zstd missing, cannot decompress $KO"
				DATA_OK=0
				KO=""
			fi
			;;
		esac
		if [ -n "$KO" ]; then
			say "  candidate: $KO ($(wc -c <"$KO") bytes)"
			VM=""
			have modinfo && VM=$(modinfo -F vermagic "$KO" 2>/dev/null | head -1)
			[ -n "$VM" ] || VM=$(strings "$KO" 2>/dev/null | sed -n 's/^vermagic=//p' | head -1)
			say "  vermagic: ${VM:-<unreadable>}"
			if [ -n "$VM" ] && [ "${VM%% *}" != "$RELEASE" ]; then
				fail "module was built for ${VM%% *}, this kernel is $RELEASE - not loading it"
				DATA_OK=0
				KO=""
			fi
		fi
		if [ -n "$KO" ]; then
			if [ -n "$ROOT" ]; then
				skip "fixture mode: not loading $KO"
			else
				have modprobe && modprobe qcom_qmi_helpers 2>/dev/null
				if insmod "$KO" 2>"$TMP/insmod.err"; then
					pass "insmod $KO"
					LOADED_NOW=1
				else
					fail "insmod $KO: $(tail -2 "$TMP/insmod.err" | tr '\n' ' ')"
					kmsg | grep -aiE 'ipa2|ipa-lite|unknown symbol|disagrees' | tail -8 | tee -a "$REPORT"
					DATA_OK=0
				fi
			fi
		fi
	fi
fi

if [ -d "$SYS/module/ipa2_lite" ]; then
	# The probe may have been deferred because the remoteproc was not ready.
	i=0
	while [ "$i" -lt "$WAIT_IPA" ]; do
		[ -e "$SYS/bus/platform/devices/14780000.ipa/driver" ] && break
		sleep 1
		i=$((i + 1))
	done
fi

PD=$SYS/bus/platform/devices/14780000.ipa
if [ -d "$PD" ]; then
	pass "platform device 14780000.ipa exists"
	if [ -e "$PD/driver" ]; then
		pass "bound to $(basename "$(readlink "$PD/driver")")"
	else
		fail "14780000.ipa has no driver - probe deferred or failed"
		[ -r "$SYS/kernel/debug/devices_deferred" ] && \
			grep -a '14780000.ipa' "$SYS/kernel/debug/devices_deferred" | tee -a "$REPORT"
		DATA_OK=0
	fi
	for f in "$PD"/modem/rx_endpoint_id "$PD"/modem/tx_endpoint_id; do
		[ -r "$f" ] && say "  $(basename "$(dirname "$f")")/$(basename "$f") = $(cat "$f")"
	done
else
	fail "no 14780000.ipa platform device - the DT node did not become a device"
	DATA_OK=0
fi
say "  dmesg (ipa), tail 25:"
kmsg | grep -aiE 'ipa2|ipa-lite|14780000\.ipa|rmnet|IPA version|IPA registers|BAM pipe|SSR notifier' | tail -25 | tee -a "$REPORT"
if kmsg | grep -qa 'IPA version register'; then
	pass "the driver read the IPA version register (the block is reachable)"
fi
if kmsg | grep -qa 'IPA registers not readable'; then
	fail "the driver saw 0xffffffff from the IPA: the bus/clock does not reach the block"
	DATA_OK=0
fi
if kmsg | grep -qa 'failed to register SSR notifier'; then
	fail "ipa2_lite could not register its mpss SSR notifier"
	DATA_OK=0
fi
if kmsg | grep -qa 'could not start the modem again'; then
	fail "ipa2_lite could not restart the modem after its setup"
	MODEM_OK=0
fi
if [ "$LOADED_NOW" = 1 ] && [ -n "$RP" ]; then
	st=$(cat "$RP/state" 2>/dev/null)
	if [ "$st" != running ]; then
		say "  waiting up to ${WAIT_MODEM}s for the modem to come back"
		i=0
		while [ "$i" -lt "$WAIT_MODEM" ]; do
			sleep 1
			i=$((i + 1))
			st=$(cat "$RP/state" 2>/dev/null)
			[ "$st" = running ] && break
		done
	fi
	if [ "$st" = running ]; then
		pass "modem is running after the IPA probe"
	else
		fail "modem did not return to running after the IPA probe (state=${st:-unknown})"
		MODEM_OK=0
	fi
fi
if have qrtr-lookup; then
	ql=$(to 10 qrtr-lookup 2>/dev/null)
	if echo "$ql" | grep -qaE '(^|[^0-9])49([^0-9]|$)|0x31'; then
		pass "QRTR lists service 49 (0x31): the IPA host QMI server is up"
	else
		note "QRTR does not list service 49 (0x31) yet: the IPA QMI server is not registered"
	fi
fi

# ---------- 8. net devices --------------------------------------------------
say ""
say "-- 8. net devices --"
drv_of() { # drv_of /sys/class/net/IFACE -> driver name or empty
	d=$(readlink "$1/device/driver" 2>/dev/null) || { echo ""; return; }
	[ -n "$d" ] && basename "$d" || echo ""
}
for n in "$SYS"/class/net/*; do
	[ -d "$n" ] || continue
	nm=$(basename "$n")
	drv=$(drv_of "$n")
	case $nm in rmnet*|ipa*|qmap*) say "  $nm: driver=${drv:-none} operstate=$(cat "$n/operstate" 2>/dev/null) mtu=$(cat "$n/mtu" 2>/dev/null)" ;; esac
done
for n in rmnet_ipa0 ipa_lan0; do
	if [ -d "$SYS/class/net/$n" ]; then
		[ -z "$IFACE" ] && [ "$n" = rmnet_ipa0 ] && IFACE=$n
	fi
done
if [ -z "$IFACE" ]; then
	# The modem netdev is rmnet_ipa0; accept another rmnet/qmap name only if
	# the driver was renamed, never ipa_lan* (that is the LAN endpoint, not
	# the modem data port).
	for n in "$SYS"/class/net/*; do
		[ -d "$n" ] || continue
		nm=$(basename "$n")
		case $nm in ipa_lan*) continue ;; esac
		drv=$(drv_of "$n")
		[ "$drv" = ipa ] && { IFACE=$nm; break; }
	done
fi
if [ -n "$IFACE" ]; then
	pass "data interface: $IFACE"
	drv=$(drv_of "$SYS/class/net/$IFACE")
	say "  driver     : ${drv:-none}"
	[ "$drv" = ipa ] && pass "netdev driver is 'ipa' (ModemManager accepts this name)" \
		|| { fail "netdev driver is '${drv:-none}', ModemManager only accepts 'ipa' or 'bam-dmux'"; CMD_OK=0; }
	say "  operstate  : $(cat "$SYS/class/net/$IFACE/operstate" 2>/dev/null)"
	say "  mtu        : $(cat "$SYS/class/net/$IFACE/mtu" 2>/dev/null)"
	say "  tx_packets : $(cat "$SYS/class/net/$IFACE/statistics/tx_packets" 2>/dev/null)"
	say "  rx_packets : $(cat "$SYS/class/net/$IFACE/statistics/rx_packets" 2>/dev/null)"
	if have ip; then
		to 10 ip -d link show "$IFACE" 2>&1 | head -6 | tee -a "$REPORT"
		to 10 ip -4 -o addr show dev "$IFACE" 2>&1 | tee -a "$REPORT"
	fi
else
	fail "no rmnet_ipa0 (or any netdev whose driver is 'ipa') - the data path did not come up"
	DATA_OK=0
fi

# ---------- 9. ModemManager ------------------------------------------------
say ""
say "-- 9. ModemManager --"
MM_LISTED=0
if have mmcli; then
	out=$(to 20 mmcli -L 2>&1)
	rc=$?
	say "  mmcli -L (rc=$rc):"
	echo "$out" | head -8 | sed 's/^/    /' | tee -a "$REPORT"
	if [ "$rc" != 0 ]; then
		fail "mmcli cannot reach ModemManager (D-Bus/service)"
		CMD_OK=0
	elif echo "$out" | grep -qE '/Modem/[0-9]+'; then
		MODEM_IDX=$(echo "$out" | sed -n 's#.*/Modem/\([0-9][0-9]*\).*#\1#p' | head -1)
		MM_LISTED=1
		pass "ModemManager lists Modem/$MODEM_IDX"
		to 20 mmcli -m "$MODEM_IDX" 2>&1 | redact | head -25 | sed 's/^/    /' | tee -a "$REPORT"
	else
		note "ModemManager lists no modem ('No modems were found')"
		note "with rmnet_ipa0 present this is the netless-QMI gate; see MODEM.md, mm-base-modem.c"
	fi
else
	skip "mmcli missing (apk add modemmanager)"
fi

# ---------- 10. verdict (probe mode) ---------------------------------------
say ""
say "-- 10. verdict --"
if have mmcli && [ "$MM_LISTED" = 0 ] && [ "$MODE" = probe ] && [ "$DATA_OK" = 1 ] && [ "$MODEM_OK" = 1 ] && [ "$CMD_OK" = 1 ]; then
	SILENT=1
fi
[ "$MODEM_OK" = 0 ] && say "  modem layer : FAILED (sections 2/4)"
[ "$DATA_OK" = 0 ] && say "  data layer  : FAILED (sections 1/2/7/8)"
[ "$CMD_OK" = 0 ] && say "  commands    : FAILED (sections 5/6/9/11)"
[ "$SILENT" = 1 ] && say "  silence     : a command returned 0 but nothing moved"
if [ "$MODE" = probe ]; then
	say "  probe mode proves the stack objects only; run 'connect' to move packets"
fi

# ---------- 11. data session (connect mode only) ---------------------------
ADDR=""
TX0=0
RX0=0
TX1=0
RX1=0
PING_RC=""
if [ "$MODE" = connect ]; then
	say ""
	say "-- 11. data session (state-changing: APN $APN, target $PING_TARGET) --"
	if [ -z "$MODEM_IDX" ]; then
		fail "cannot connect: ModemManager has no modem"
		CMD_OK=0
	elif [ -z "$IFACE" ]; then
		fail "cannot connect: no data interface"
		CMD_OK=0
	else
		out=$(to 60 mmcli -m "$MODEM_IDX" --simple-connect="apn=$APN,ip-type=ipv4" 2>&1)
		rc=$?
		say "  mmcli --simple-connect (rc=$rc):"
		echo "$out" | redact | tail -6 | sed 's/^/    /' | tee -a "$REPORT"
		if [ "$rc" = 0 ]; then
			BEARER_UP=1
			i=0
			while [ "$i" -lt 30 ]; do
				ADDR=$(to 10 ip -4 -o addr show dev "$IFACE" 2>/dev/null | awk '{print $4}' | head -1)
				[ -n "$ADDR" ] && break
				sleep 1
				i=$((i + 1))
			done
			if [ -n "$ADDR" ]; then
				pass "address on $IFACE: $ADDR"
			else
				fail "connect returned 0 but no IPv4 address appeared on $IFACE"
				SILENT=1
			fi
		else
			fail "mmcli --simple-connect failed"
			CMD_OK=0
		fi
		if [ -n "$ADDR" ]; then
			TX0=$(cat "$SYS/class/net/$IFACE/statistics/tx_packets" 2>/dev/null || echo 0)
			RX0=$(cat "$SYS/class/net/$IFACE/statistics/rx_packets" 2>/dev/null || echo 0)
			if have ip; then
				rg=$(to 10 ip route get "$PING_TARGET" 2>/dev/null | head -1)
				say "  route: ${rg:-none}"
				case $rg in
				*"dev $IFACE"*) : ;;
				*)
					if [ -n "$ROOT" ]; then
						note "fixture mode: not adding a route"
					elif to 10 ip route add "$PING_TARGET/32" dev "$IFACE" 2>/dev/null; then
						ROUTE_ADDED=1
						note "added a host route to $PING_TARGET via $IFACE for the test"
					else
						note "could not add a host route; ping may leave via another interface"
					fi
					;;
				esac
			fi
			say "  ping -c $PING_COUNT -s $PING_SIZE $PING_TARGET:"
			pout=$(to $((PING_COUNT * 3 + 15)) ping -c "$PING_COUNT" -s "$PING_SIZE" -W 2 "$PING_TARGET" 2>&1)
			PING_RC=$?
			echo "$pout" | tail -6 | sed 's/^/    /' | tee -a "$REPORT"
			TX1=$(cat "$SYS/class/net/$IFACE/statistics/tx_packets" 2>/dev/null || echo 0)
			RX1=$(cat "$SYS/class/net/$IFACE/statistics/rx_packets" 2>/dev/null || echo 0)
			DTX=$((TX1 - TX0))
			DRX=$((RX1 - RX0))
			say "  counters: tx $TX0 -> $TX1 (delta $DTX), rx $RX0 -> $RX1 (delta $DRX), ping_rc=$PING_RC"
			if [ "$PING_RC" = 0 ] && [ "$DTX" -gt 0 ] && [ "$DRX" -gt 0 ]; then
				TRAFFIC_OK=1
				pass "packets moved both ways over $IFACE"
			elif [ "$PING_RC" = 0 ]; then
				fail "ping returned 0 but $IFACE did not move both counters - the reply came from somewhere else"
				SILENT=1
			else
				fail "ping failed (rc=$PING_RC)"
				CMD_OK=0
			fi
			if [ "$SOAK" -gt 0 ] 2>/dev/null; then
				say "  soaking ${SOAK}s"
				sleep "$SOAK"
				TX2=$(cat "$SYS/class/net/$IFACE/statistics/tx_packets" 2>/dev/null || echo 0)
				st2=$(cat "$RP/state" 2>/dev/null)
				say "  after soak: tx=$TX2 modem_state=${st2:-unknown}"
				if [ -n "$RP" ] && [ "$st2" != running ]; then
					fail "the modem left 'running' during the soak (state=$st2)"
					CMD_OK=0
				fi
			fi
		fi
	fi
fi

# ---------- 12. result ------------------------------------------------------
RC=0
if [ "$MODEM_OK" = 0 ]; then
	RC=3
elif [ "$DATA_OK" = 0 ] || [ "$CMD_OK" = 0 ]; then
	RC=4
elif [ "$SILENT" = 1 ]; then
	RC=5
elif [ "$MODE" = connect ] && [ "$TRAFFIC_OK" != 1 ]; then
	RC=5
fi
say ""
say "RESULT mode=$MODE modem=$([ "$MODEM_OK" = 1 ] && echo running || echo missing) qrtr=$([ "$QRTR_NODE" = 1 ] && echo ok || echo no) ipa=$([ "$DATA_OK" = 1 ] && echo bound || echo missing) iface=${IFACE:-none} mm=$([ "$MM_LISTED" = 1 ] && echo listed || echo none) addr=${ADDR:-none} tx_delta=$((TX1 - TX0)) rx_delta=$((RX1 - RX0)) ping_rc=${PING_RC:-na} rc=$RC"
say "report: $REPORT"
exit "$RC"
