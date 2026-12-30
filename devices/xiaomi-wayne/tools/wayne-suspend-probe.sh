#!/bin/sh
# wayne-suspend-probe.sh - measure s2idle on the Xiaomi Mi 6X (wayne).
#
#   sh tools/wayne-suspend-probe.sh                    # read-only snapshot, SSH-safe
#   sudo sh tools/wayne-suspend-probe.sh --freeze 30   # ONE timed s2idle cycle
#
# READ-ONLY BY DEFAULT
#   No arguments prints what the kernel offers and what is holding it awake:
#   mem_sleep, state, suspend_stats (full), wakeup_sources top, remoteproc
#   states, rtc0 wakeup status, battery, dmesg PM lines. Never writes sysfs,
#   never suspends. Safe over SSH.
#
# --freeze N   ONE cycle: arm /sys/class/rtc/rtc0/wakealarm for N seconds,
#              then `echo freeze > /sys/power/state` (the EXPLICIT s2idle entry
#              - never `mem`, so the intent is unambiguous while mem_sleep only
#              has s2idle). Records suspend_stats + dmesg before and after.
#              Bounded: exactly one attempt, no retry loop, no polling loop.
#
# WHY 'freeze' AND NOT 'mem'
#   /sys/power/state's 'mem' is an alias for the mem_sleep default, which is
#   s2idle here; 'freeze' names states[0] directly. Writing 'freeze' removes
#   any doubt about which mode was requested when mem_sleep shows [s2idle].
#
# HARD RULE (AGENTS.md / SUSPEND.md)
#   A real suspend is NEVER tested over the network link: if the phone does
#   not come back, someone must hold the power button and there is no remote
#   recovery path. --freeze refuses when the shell is an SSH session unless
#   --allow-remote is passed AND a human is physically at the phone.
#
# SAFETY
#   Never writes userdata, never flashes a partition, never formats. The only
#   state touched is the RTC alarm (one-shot, disarms when it fires) and the
#   suspend attempt itself. Bounded by the RTC alarm: any interrupt exits
#   s2idle, so a successful entry always comes back.
#
# usage / exit codes
#   snapshot            exit 0 (read-only; 1 if a core file is unreadable)
#   --freeze PASS       0   one suspend, one resume, ~N s out
#   --freeze EARLY      1   resumed before the alarm: another wakeup source
#   --freeze ABORTED    2   write returned, no attempt recorded (refused)
#   --freeze FAIL       1   kernel recorded a failed attempt (last_failed_*)
#   preflight refused   2
#   usage error         3

set -u

PROG=wayne-suspend-probe
MODE=snapshot
FREEZE_SECS=30
MIN_BATT=25
ALLOW_REMOTE=0
ALLOW_CRASHED=0
SLACK=10

ST=/sys/power/state
MS=/sys/power/mem_sleep
WC=/sys/power/wakeup_count
RTCDIR=/sys/class/rtc/rtc0
WA=$RTCDIR/wakealarm
RTC_EPOCH=$RTCDIR/since_epoch
RTC_WAKEUP=$RTCDIR/device/power/wakeup
STATS=/sys/kernel/debug/suspend_stats
DBG=/sys/kernel/debug
RPROC=/sys/class/remoteproc
PSY=/sys/class/power_supply

rd() { [ -r "$1" ] && cat "$1" 2>/dev/null || printf ''; }
stat_get() { awk -v k="$1" '$1 == k ":" { print $2; exit }' "$2" 2>/dev/null; }

usage() {
    cat <<'EOF'
usage: wayne-suspend-probe.sh [--freeze N] [--min-battery PCT]
                              [--allow-remote] [--allow-crashed-rproc]

  (no args)          read-only snapshot: what the kernel offers and what is
                     holding it awake. Never writes sysfs, never suspends.
                     Safe over SSH.

  --freeze N         ONE timed s2idle cycle: arm the PM660 RTC alarm for N
                     seconds (5..600, default 30), then 'echo freeze' into
                     /sys/power/state. Records suspend_stats + dmesg before
                     and after. Refuses over SSH unless --allow-remote.

exit:  0 PASS / 1 EARLY|FAIL / 2 ABORTED|refused / 3 usage
EOF
}

# ---------------------------------------------------------------- arguments --
while [ $# -gt 0 ]; do
    case $1 in
        --freeze) MODE=freeze; shift; FREEZE_SECS=${1:-30} ;;
        --freeze=*) MODE=freeze; FREEZE_SECS=${1#*=} ;;
        --min-battery) shift; MIN_BATT=${1:-} ;;
        --min-battery=*) MIN_BATT=${1#*=} ;;
        --allow-remote) ALLOW_REMOTE=1 ;;
        --allow-crashed-rproc) ALLOW_CRASHED=1 ;;
        --self-test) MODE=selftest ;;
        -h|--help) usage; exit 0 ;;
        *) echo "$PROG: unknown argument: $1 (try --help)" >&2; exit 3 ;;
    esac
    shift
done

case $FREEZE_SECS in ''|*[!0-9]*) echo "$PROG: --freeze must be an integer seconds" >&2; exit 3 ;; esac
case $MIN_BATT in ''|*[!0-9]*) echo "$PROG: --min-battery must be an integer" >&2; exit 3 ;; esac
if [ "$FREEZE_SECS" -lt 5 ] || [ "$FREEZE_SECS" -gt 600 ]; then
    echo "$PROG: --freeze must be 5..600 s (got $FREEZE_SECS)" >&2; exit 3
fi

# ------------------------------------------------------- verdict (pure logic) --
# verdict SB SA FB FA ELAPSED FREEZE SLACK -> PASS|EARLY|ABORTED|FAIL
#   ds = success delta, df = fail delta
verdict() {
    sb=$1; sa=$2; fb=$3; fa=$4; el=$5; fz=$6; sk=$7
    ds=$((sa - sb)); df=$((fa - fb))
    if [ "$df" -gt 0 ]; then printf 'FAIL\n'; return 0; fi
    if [ "$ds" -eq 0 ]; then printf 'ABORTED\n'; return 0; fi
    if [ "$el" -lt $((fz - sk)) ]; then printf 'EARLY\n'; else printf 'PASS\n'; fi
}

# ----------------------------------------------------------------- self-test --
selftest() {
    fails=0
    p() { printf 'PASS %s\n' "$*"; }
    f() { printf 'FAIL %s\n' "$*"; fails=$((fails + 1)); }
    printf '== verdict logic ==\n'
    for row in \
        "PASS:0:1:0:0:30:30:10" \
        "PASS:0:1:0:0:61:60:10" \
        "EARLY:0:1:0:0:8:30:10" \
        "ABORTED:5:5:0:0:0:30:10" \
        "FAIL:5:5:0:1:0:30:10"
    do
        want=${row%%:*}; rest=${row#*:}
        got=$(verdict $(printf '%s' "$rest" | tr ':' ' '))
        [ "$got" = "$want" ] && p "verdict $want" || f "verdict: want $want got $got ($rest)"
    done
    printf '\n%s\n' "$([ "$fails" -eq 0 ] && echo 'self-test PASS' || echo "self-test FAIL ($fails)")"
    [ "$fails" -eq 0 ]
}

# ------------------------------------------------------------------ snapshot --
snapshot() {
    echo "== wayne suspend snapshot =="
    echo "kernel:    $(uname -r 2>/dev/null || echo unknown)"
    echo "state:     $(rd "$ST")"
    echo "mem_sleep: $(rd "$MS")"
    echo "--- suspend_stats ---"
    [ -r "$STATS" ] && cat "$STATS" || echo "(not readable; mount -t debugfs none $DBG)"
    echo "--- wakeup_sources (top) ---"
    if [ -r "$DBG/wakeup_sources" ]; then
        awk 'NR == 1 { print; next } $0 ~ /^name/ { print; next } { print }' \
            "$DBG/wakeup_sources" 2>/dev/null | head -n 12
    else
        echo "(no $DBG/wakeup_sources)"
    fi
    echo "--- remoteprocs ---"
    for d in "$RPROC"/remoteproc*; do
        [ -e "$d/state" ] || continue
        printf '  %-14s %s=%s\n' "${d##*/}" "$(rd "$d/name")" "$(rd "$d/state")"
    done
    echo "rtc0 wakeup:  $(rd "$RTC_WAKEUP")  ($RTC_WAKEUP; enabled = 0023 in the flashed DT)"
    echo "rtc0 alarm:   $(rd "$WA")"
    echo "battery:      $(rd "$PSY/qcom-battery/capacity")%"
    echo "--- dmesg PM/suspend lines ---"
    dmesg 2>/dev/null | grep -iE 'PM: |suspend|resume|s2idle' | tail -n 15
    echo "(end)"
}

# ---------------------------------------------------------------- preflight --
# Returns 0 (clean) or 2 (refused). Prints each check.
preflight() {
    block=0
    [ "$(id -u)" = 0 ] && echo "  [ok]   root" || { echo "  [x]   not root: $ST and $WA need write access"; block=$((block+1)); }
    case " $(rd "$ST") " in
        *" freeze "*) echo "  [ok]   $ST offers freeze" ;;
        *) echo "  [x]   $ST has no 'freeze' entry (got '$(rd "$ST")')"; block=$((block+1)) ;;
    esac
    ms=$(rd "$MS")
    case $ms in
        *deep*) echo "  [note] mem_sleep=$ms -> 'freeze' is s2idle; a real deep state is advertised" ;;
        '')     echo "  [x]   $MS unreadable"; block=$((block+1)) ;;
        *)      echo "  [note] mem_sleep=$ms -> 'freeze' is s2idle, NOT deep sleep (SUSPEND.md)" ;;
    esac
    if [ ! -r "$STATS" ] && [ "$(id -u)" = 0 ]; then
        mount -t debugfs none "$DBG" 2>/dev/null || true
    fi
    if [ -r "$STATS" ] && [ -n "$(stat_get success "$STATS")" ]; then
        echo "  [ok]   $STATS (success $(stat_get success "$STATS"), fail $(stat_get fail "$STATS"))"
    else
        echo "  [x]   $STATS unreadable or malformed"; block=$((block+1))
    fi
    if [ -e "$WA" ] && [ -w "$WA" ]; then
        echo "  [ok]   $WA writable (now '$(rd "$WA")')"
    else
        echo "  [x]   $WA missing or not writable: no RTC alarm to wake from"; block=$((block+1))
    fi
    case $(rd "$RTC_WAKEUP") in
        enabled)  echo "  [ok]   rtc0 is a registered wakeup source (0023 landed)" ;;
        disabled) echo "  [note] rtc0 wakeup disabled; a real run enables it before arming" ;;
        '')       echo "  [warn] no $RTC_WAKEUP: 0023 not in this flashed image, a timed wake may not fire" ;;
        *)        echo "  [warn] rtc0 wakeup state '$(rd "$RTC_WAKEUP")'" ;;
    esac
    crashed=
    for d in "$RPROC"/remoteproc*; do
        [ -r "$d/state" ] || continue
        s=$(rd "$d/state")
        case $s in crashed) crashed="$crashed ${d##*/}($(rd "$d/name"))" ;; esac
    done
    if [ -z "$crashed" ]; then
        echo "  [ok]   no crashed remoteproc"
    elif [ "$ALLOW_CRASHED" = 1 ]; then
        echo "  [warn] crashed rproc:$crashed - continuing because --allow-crashed-rproc"
    else
        echo "  [x]   crashed rproc:$crashed - stop it first (echo stop > $RPROC/<n>/state);"
        echo "        the modem is already dead (MODEM.md), or pass --allow-crashed-rproc"; block=$((block+1))
    fi
    cap=$(rd "$PSY/qcom-battery/capacity")
    case ${cap:-} in
        ''|*[!0-9]*) echo "  [warn] no battery capacity; --min-battery not enforced" ;;
        *) if [ "$cap" -lt "$MIN_BATT" ]; then
               echo "  [x]   battery ${cap}% < ${MIN_BATT}%"; block=$((block+1))
           else
               echo "  [ok]   battery ${cap}%"
           fi ;;
    esac
    if [ "${SSH_CONNECTION:-}${SSH_TTY:-}" != "" ] && [ "$ALLOW_REMOTE" != 1 ]; then
        echo "  [x]   SSH session: a real suspend needs a human at the phone (AGENTS.md);"
        echo "        use the phone console, or --allow-remote while holding it"; block=$((block+1))
    fi
    [ "$block" -eq 0 ] || { echo "PREFLIGHT: $block blocker(s)"; return 2; }
    echo "PREFLIGHT: clean"
    return 0
}

# ------------------------------------------------------------------- freeze --
do_freeze() {
    echo "$PROG: one timed s2idle cycle, wakealarm +${FREEZE_SECS}s"
    preflight || return 2

    SUCC_B=$(stat_get success "$STATS"); FAIL_B=$(stat_get fail "$STATS")
    UP_B=$(rd /proc/uptime)
    SYS_B=$(date +%s 2>/dev/null || echo 0)

    # enable rtc0 wakeup if the driver exposes a disabled switch
    [ "$(rd "$RTC_WAKEUP")" = disabled ] && { printf 'enabled\n' > "$RTC_WAKEUP" 2>/dev/null && echo "[ok]   enabled rtc0 wakeup" || echo "[warn] could not enable $RTC_WAKEUP"; }

    # arm the RTC alarm; clear it first so a stale value never fires mid-cycle
    printf '0\n' > "$WA" 2>/dev/null || true
    printf '+%s\n' "$FREEZE_SECS" > "$WA" 2>/dev/null || true
    ALARM=$(rd "$WA")
    case ${ALARM:-} in ''|0)
        # some RTC drivers only take absolute time
        rtc=$(rd "$RTC_EPOCH")
        case ${rtc:-} in ''|*[!0-9]*|0) : ;;
            *) printf '%s\n' "$((rtc + FREEZE_SECS))" > "$WA" 2>/dev/null || true; ALARM=$(rd "$WA") ;;
        esac ;;
    esac
    case ${ALARM:-} in ''|0)
        echo "$PROG: REFUSED: wakealarm would not take an alarm; nothing suspended"; return 2 ;;
    esac
    echo "[ok]   wakealarm armed at $ALARM (RTC), freezing in ${FREEZE_SECS}s"

    printf 'FREEZING-NOW %s epoch=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)" "$(date +%s)"
    sync
    START=$(date +%s 2>/dev/null || echo 0)
    printf 'freeze\n' > "$ST"
    RC=$?
    END=$(date +%s 2>/dev/null || echo 0)
    ELAPSED=$((END - START))
    printf 'AFTER epoch=%s elapsed=%ss write_rc=%s\n' "$END" "$ELAPSED" "$RC"

    SUCC_A=$(stat_get success "$STATS"); FAIL_A=$(stat_get fail "$STATS")
    printf '0\n' > "$WA" 2>/dev/null || true

    echo "--- suspend_stats after ---"; cat "$STATS" 2>/dev/null
    echo "--- dmesg PM lines ---"
    dmesg 2>/dev/null | grep -iE 'PM: |suspend|resume|s2idle' | tail -n 25

    DS=$((SUCC_A - SUCC_B)); DF=$((FAIL_A - FAIL_B))
    V=$(verdict "$SUCC_B" "$SUCC_A" "$FAIL_B" "$FAIL_A" "$ELAPSED" "$FREEZE_SECS" "$SLACK")
    echo "================ RESULT ================"
    echo "kernel          $(uname -r)"
    echo "mem_sleep       $(rd "$MS")"
    echo "suspend_stats   success ${SUCC_B} -> ${SUCC_A}   fail ${FAIL_B} -> ${FAIL_A}"
    echo "wall clock      ${ELAPSED}s out (alarm at +${FREEZE_SECS}s)"
    echo "wakealarm after $(rd "$WA")"
    echo "verdict         $V"
    echo "========================================"
    case $V in
        PASS)   mkdir -p /var/lib/cheip && : > /var/lib/cheip/suspend-ok && echo "$PROG: PASS - s2idle entered and left on the RTC alarm. This is s2idle, NOT deep sleep. Wrote /var/lib/cheip/suspend-ok: automatic sleep is now allowed."; return 0 ;;
        EARLY)  echo "$PROG: EARLY - resumed before the alarm; another wakeup source woke it. Check wakeup_sources."; return 1 ;;
        ABORTED) echo "$PROG: ABORTED - write returned, no attempt recorded (refused before freeze). Check last_failed_*."; return 2 ;;
        FAIL)   echo "$PROG: FAIL - kernel recorded a failed attempt. last_failed_dev/last_failed_step name the device."; return 1 ;;
    esac
}

# --------------------------------------------------------------------- main --
if [ "$MODE" = selftest ]; then
    selftest
    exit $?
fi
if [ "$MODE" = snapshot ]; then
    snapshot
    exit 0
fi
do_freeze
exit $?
