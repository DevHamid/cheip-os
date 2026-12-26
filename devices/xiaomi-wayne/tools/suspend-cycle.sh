#!/bin/sh
# suspend-cycle.sh - ONE suspend/resume cycle on the wayne phone (Mi 6X),
# woken by the PM660 RTC alarm, with /sys/kernel/debug/suspend_stats recorded
# before and after. Runs ON the phone as root, from a local console.
#
# WHY ONE CYCLE
#   The phone has never recorded a suspend attempt (SUSPEND.md 2026-12-22:
#   success 0 / fail 0) and /sys/power/mem_sleep offers [s2idle] only. So the
#   question is not "is deep sleep good yet" but "can the kernel enter and leave
#   suspend at all". This harness answers that with the kernel's own counters,
#   and leaves a log that survives the cycle.
#
# ORDER (fixed; a step is never skipped or reordered)
#   1  preflight  root, /sys/power/state has mem, debugfs suspend_stats, rtc0
#                 wakealarm, remoteproc states, battery level, SSH guard
#   2  before     suspend_stats + dmesg tail + uptime + RTC clock, written to
#                 disk and synced, so a hang still leaves a post-mortem file
#   3  arm        /sys/class/rtc/rtc0/wakealarm = now + N seconds
#   4  suspend    echo mem > /sys/power/state   (blocks until the phone resumes)
#   5  after      suspend_stats + dmesg tail + uptime + wakealarm state
#   6  verdict    PASS / EARLY / ABORTED / FAIL, with an exit code
#
# IDEMPOTENT
#   Safe to re-run: a new log per run, a stale wakealarm is cleared before
#   arming, a lock file stops two copies, and nothing outside the log directory
#   is left changed (the RTC alarm is one-shot and disarms itself when it fires).
#
# BOUNDED
#   Exactly one attempt per invocation. No retry loop, no polling loop. The only
#   blocking call is the suspend write, and the only thing that can end it is the
#   RTC alarm. If the phone does not come back, the script is gone with it: that
#   is what the recovery plan in research/SUSPEND-HARNESS.md is for.
#
# usage
#   sh tools/suspend-cycle.sh --dry-run [--delay 60]     # validate only
#   sudo sh tools/suspend-cycle.sh --yes [--delay 60]    # actually suspend
#   sh tools/suspend-cycle.sh --self-test                # offline logic test
#
# options
#   --dry-run              check every path and print what WOULD happen.
#                          Never writes sysfs, never suspends.
#   --yes                  required for a real run (a real run suspends the phone)
#   --delay N              seconds until the RTC alarm (5..600, default 60)
#   --out DIR              log directory (default /var/log/suspend-cycle)
#   --min-battery PCT      refuse below this charge (default 25)
#   --allow-remote         allow a run whose stdin is an SSH session (only when a
#                          human is within reach of the power button)
#   --allow-crashed-rproc  do not refuse on a crashed remoteproc (test is then
#                          ambiguous - see research/SUSPEND-HARNESS.md)
#   --root DIR             prepend DIR to every sysfs path. Self-test only; a
#                          real run refuses any --root other than /
#
# exit codes
#   0  PASS (or a clean dry-run / self-test)
#   1  FAIL or EARLY (resumed, but not from the RTC alarm)
#   2  refused by preflight, or ABORTED (write returned, kernel did not suspend)
#   3  usage error
#
# Evidence format and recovery plan: devices/xiaomi-wayne/research/SUSPEND-HARNESS.md

set -u

PROG=suspend-cycle
MODE=real          # real | dry | selftest
CONFIRM=0
DELAY=60
OUTDIR=/var/log/suspend-cycle
MIN_BATT=25
ALLOW_REMOTE=0
ALLOW_CRASHED=0
ROOT=
SLACK=10           # seconds of slack when judging the wake time
BLOCKERS=0
LOG=
LOCK=

usage() {
    sed -n '/^# usage$/,/^# exit codes/p' "$0" | sed 's/^# \{0,1\}//'
}

# ---------------------------------------------------------------- arguments --
while [ $# -gt 0 ]; do
    case $1 in
        --dry-run) MODE=dry ;;
        --yes|-y) CONFIRM=1 ;;
        --delay) shift; DELAY=${1:-} ;;
        --delay=*) DELAY=${1#*=} ;;
        --out) shift; OUTDIR=${1:-} ;;
        --out=*) OUTDIR=${1#*=} ;;
        --min-battery) shift; MIN_BATT=${1:-} ;;
        --min-battery=*) MIN_BATT=${1#*=} ;;
        --allow-remote) ALLOW_REMOTE=1 ;;
        --allow-crashed-rproc) ALLOW_CRASHED=1 ;;
        --root) shift; ROOT=${1:-} ;;
        --root=*) ROOT=${1#*=} ;;
        --self-test) MODE=selftest ;;
        -h|--help) usage; exit 0 ;;
        *) echo "$PROG: unknown argument: $1 (try --help)" >&2; exit 3 ;;
    esac
    shift
done

case $DELAY in ''|*[!0-9]*) echo "$PROG: --delay must be an integer" >&2; exit 3 ;; esac
case $MIN_BATT in ''|*[!0-9]*) echo "$PROG: --min-battery must be an integer" >&2; exit 3 ;; esac
if [ "$DELAY" -lt 5 ] || [ "$DELAY" -gt 600 ]; then
    echo "$PROG: --delay must be 5..600 s (got $DELAY)" >&2
    exit 3
fi
[ -n "$OUTDIR" ] || { echo "$PROG: --out needs a directory" >&2; exit 3; }
[ -z "$ROOT" ] || [ "$ROOT" != / ] || ROOT=
if [ -n "$ROOT" ] && [ "$MODE" = real ]; then
    echo "$PROG: refusing a real run with --root (that only works on a fixture)" >&2
    exit 3
fi

# ------------------------------------------------------------------- helpers --
set_paths() {
    ST=$ROOT/sys/power/state
    MS=$ROOT/sys/power/mem_sleep
    WC=$ROOT/sys/power/wakeup_count
    RTCDIR=$ROOT/sys/class/rtc/rtc0
    WA=$RTCDIR/wakealarm
    RTC_EPOCH=$RTCDIR/since_epoch
    RTC_WAKEUP=$RTCDIR/device/power/wakeup
    STATS=$ROOT/sys/kernel/debug/suspend_stats
    DBG=$ROOT/sys/kernel/debug
    RPROC=$ROOT/sys/class/remoteproc
    PSY=$ROOT/sys/class/power_supply
    FB=$ROOT/sys/class/graphics/fb0/blank
}
set_paths

rd() { # rd FILE -> contents (empty if unreadable)
    [ -r "$1" ] && cat "$1" 2>/dev/null || printf ''
}

ok()      { printf '  [ok]      %s\n' "$*"; }
skip()    { printf '  [note]    %s\n' "$*"; }
warn()    { printf '  [warn]    %s\n' "$*"; }
blocked() { BLOCKERS=$((BLOCKERS + 1)); printf '  [blocked] %s\n' "$*"; }

stat_get() { # stat_get FILE KEY
    awk -v k="$1" '$1 == k ":" { print $2; exit }' "$2" 2>/dev/null
}

stats_ok() { # stats_ok FILE -> 0 when success/fail are both integers
    s=$(stat_get success "$1"); f=$(stat_get fail "$1")
    case "$s$f" in ''|*[!0-9]*) return 1 ;; esac
    return 0
}

dmesg_tail() { # dmesg_tail N
    if command -v dmesg >/dev/null 2>&1; then
        dmesg 2>/dev/null | tail -n "$1"
    else
        printf '(no dmesg on this system)\n'
    fi
}

batt_capacity() { # batt_capacity -> integer percent, or empty
    # first pass: a supply that calls itself a battery; second pass: any supply
    # with a capacity. Two bounded passes, never a retry loop.
    for d in "$PSY"/*; do
        [ -r "$d/capacity" ] || continue
        case ${d##*/} in *battery*) ;; *) continue ;; esac
        c=$(rd "$d/capacity")
        case $c in ''|*[!0-9]*) continue ;; esac
        printf '%s\n' "$c"
        return 0
    done
    for d in "$PSY"/*; do
        [ -r "$d/capacity" ] || continue
        c=$(rd "$d/capacity")
        case $c in ''|*[!0-9]*) continue ;; esac
        printf '%s\n' "$c"
        return 0
    done
    return 1
}

# ----------------------------------------------------------------- preflight --
# Prints one line per check and counts blockers. Called by dry-run, real run and
# the self-test, so the same ordered checks always run.
preflight() {
    printf 'PREFLIGHT (root=%s)\n' "${ROOT:-/}"
    BLOCKERS=0

    # 1. privileges
    if [ "$(id -u)" = 0 ]; then
        ok "root"
    elif [ "$MODE" = real ]; then
        blocked "not root: suspend needs write access to $ST and $WA"
    else
        skip "not root (a real run needs root; this is a validation only)"
    fi

    # 2. the suspend state the kernel offers
    state=$(rd "$ST")
    case " $state " in
        *" mem "*) ok "$ST offers mem ($state)" ;;
        *) blocked "$ST has no 'mem' entry (got '$state')" ;;
    esac

    # 3. which flavour of mem: s2idle is not deep sleep
    ms=$(rd "$MS")
    case $ms in
        *deep*) skip "mem_sleep=$ms (a real deep state is advertised)" ;;
        '')     blocked "$MS is unreadable, cannot tell what mem means" ;;
        *)      skip "mem_sleep=$ms -> 'mem' is suspend-to-idle, NOT deep sleep (SUSPEND.md)" ;;
    esac

    # 4. suspend_stats, the only source of truth for "did it suspend"
    if [ ! -r "$STATS" ] && [ "$MODE" = real ] && [ "$(id -u)" = 0 ]; then
        mount -t debugfs none "$DBG" 2>/dev/null || true
    fi
    if [ -r "$STATS" ]; then
        if stats_ok "$STATS"; then
            ok "$STATS readable (success $(stat_get success "$STATS"), fail $(stat_get fail "$STATS"))"
        else
            blocked "$STATS is readable but has no success/fail counters"
        fi
    elif [ "$MODE" = dry ]; then
        warn "$STATS not readable yet; a real run mounts debugfs on $DBG first"
    else
        blocked "$STATS not readable and debugfs could not be mounted on $DBG"
    fi

    # 5. RTC alarm: the only wake source this harness can rely on
    if [ -e "$WA" ]; then
        ok "$WA exists (currently '$(rd "$WA")')"
    else
        blocked "$WA does not exist: no RTC alarm to wake from"
    fi
    if [ -w "$WA" ]; then
        ok "$WA writable"
    elif [ "$MODE" = real ]; then
        blocked "$WA not writable"
    else
        skip "$WA not writable as this user (root needed for a real run)"
    fi

    # 6. is the RTC even registered as a wakeup source?
    wu=$(rd "$RTC_WAKEUP")
    case $wu in
        enabled)  ok "rtc0 is a registered wakeup source ($RTC_WAKEUP=enabled)" ;;
        disabled) skip "rtc0 wakeup is disabled; a real run enables it before arming" ;;
        '')       warn "no $RTC_WAKEUP: rtc0 is not registered as a wakeup source.
            The DT has no wakeup-source on rtc@6000 (research/suspend-standby-audit.md
            section 3), so the alarm may be armed and the phone may still not wake." ;;
        *)        warn "rtc0 wakeup state '$wu'" ;;
    esac

    # 7. remoteprocs: a crashed one makes the test ambiguous
    crashed=
    if [ -d "$RPROC" ]; then
        for d in "$RPROC"/remoteproc*; do
            [ -r "$d/state" ] || continue
            s=$(rd "$d/state")
            name=$(rd "$d/name"); name=${name:-${d##*/}}
            case $s in
                crashed) crashed="$crashed ${d##*/}($name)" ;;
            esac
        done
    fi
    if [ -z "$crashed" ]; then
        ok "no crashed remoteproc"
    elif [ "$ALLOW_CRASHED" = 1 ]; then
        warn "crashed remoteproc:$crashed - continuing because --allow-crashed-rproc"
    else
        blocked "crashed remoteproc:$crashed - stop it first (echo stop > $RPROC/<n>/state;
            the modem is already dead, see MODEM.md) or pass --allow-crashed-rproc"
    fi

    # 8. charge: a hung suspend with no watchdog drains the pack
    cap=$(batt_capacity)
    case ${cap:-} in
        '') skip "no battery capacity readable under $PSY" ;;
        *)  if [ "$cap" -lt "$MIN_BATT" ]; then
                blocked "battery at ${cap}% < ${MIN_BATT}%: charge first"
            else
                ok "battery at ${cap}%"
            fi ;;
    esac

    # 9. never test suspend across the network (SUSPEND.md, hard rule)
    if [ "$MODE" = real ] && [ "$ALLOW_REMOTE" != 1 ]; then
        if [ -n "${SSH_CONNECTION:-}" ] || [ -n "${SSH_TTY:-}" ]; then
            blocked "this shell is an SSH session; suspend must be tested with a human at
            the phone. Use the phone's own console, or --allow-remote if you are holding it."
        fi
    fi

    # 10. what the panel is doing (informational: resume must light it again)
    case $(rd "$FB") in
        '') skip "no $FB (no framebuffer console)" ;;
        0)  ok "panel unblanked (fb0/blank=0)" ;;
        *)  skip "fb0/blank=$(rd "$FB"): the panel is off; after resume see DEBUG-RUNBOOK.md" ;;
    esac

    printf 'PREFLIGHT RESULT: %s blocker(s)\n' "$BLOCKERS"
    return 0
}

# ------------------------------------------------------- verdict (pure logic) --
# classify SB SA FB FA ELAPSED DELAY SLACK -> PASS|EARLY|ABORTED|FAIL|ANOMALY
#   SB/SA = suspend_stats success before/after, FB/FA = fail before/after
#   PASS    exactly one suspend succeeded, no failure, and we were out about N s
#   EARLY   one suspend succeeded but we came back well before the alarm: some
#           other wakeup source resumed us, the RTC path is still unproven
#   ABORTED the write returned but no attempt was recorded: the kernel refused
#           before freezing (pending wakeup event, or a failed_freeze/prepare)
#   FAIL    the kernel recorded a failed attempt
#   ANOMALY more than one success: something else suspended too
classify() {
    sb=$1; sa=$2; fb=$3; fa=$4; el=$5; dl=$6; sk=$7
    ds=$((sa - sb)); df=$((fa - fb))
    if [ "$df" -gt 0 ]; then printf 'FAIL\n'; return 0; fi
    if [ "$ds" -gt 1 ]; then printf 'ANOMALY\n'; return 0; fi
    if [ "$ds" -eq 0 ]; then printf 'ABORTED\n'; return 0; fi
    if [ "$el" -ge $((dl - sk)) ]; then printf 'PASS\n'; else printf 'EARLY\n'; fi
}

# ------------------------------------------------------------------- dry run --
dry_run() {
    printf '%s: DRY RUN - nothing is written, nothing is suspended\n' "$PROG"
    printf 'uname: %s\n' "$(uname -r 2>/dev/null || echo unknown)"
    preflight
    # paths as the operator will see them: without the --root prefix
    sst=${ST#"$ROOT"}; sms=${MS#"$ROOT"}; sst2=${STATS#"$ROOT"}; swa=${WA#"$ROOT"}
    srwu=${RTC_WAKEUP#"$ROOT"}

    rtc=$(rd "$RTC_EPOCH"); case ${rtc:-} in ''|*[!0-9]*) rtc=0 ;; esac
    target=$((rtc + DELAY))

    printf '\nWOULD DO, in this order:\n'
    printf '  1. create %s/suspend-cycle-<timestamp>-<pid>.log\n' "$OUTDIR"
    printf '     and write into it: uname -r, /proc/cmdline, %s, %s,\n' "$sst" "$sms"
    printf '     /proc/uptime, %s, %s, dmesg tail, remoteproc states\n' "$sst2" "$swa"
    printf '     then sync (so the pre-suspend state survives a hang)\n'
    if [ "$rtc" -gt 0 ]; then
        printf '  2. echo 0 > %s ; echo +%s > %s   (alarm at RTC %s, %s s ahead)\n' \
            "$swa" "$DELAY" "$swa" "$target" "$DELAY"
    else
        printf '  2. echo 0 > %s ; echo +%s > %s   (RTC clock unreadable, relative alarm only)\n' \
            "$swa" "$DELAY" "$swa"
    fi
    if [ "$(rd "$RTC_WAKEUP")" = disabled ]; then
        printf '     first: echo enabled > %s\n' "$srwu"
    fi
    printf '  3. echo mem > %s   <-- the phone suspends here\n' "$sst"
    printf '     it should come back on its own after ~%s s\n' "$DELAY"
    printf '  4. on return: %s, %s, /proc/uptime, dmesg tail -> same log\n' "$sst2" "$swa"
    printf '  5. verdict from the suspend_stats delta, exit 0/1/2\n'
    printf '\nNOT DONE IN A DRY RUN: no wakealarm write, no suspend, no mount, no log file.\n'
    if [ "$BLOCKERS" -gt 0 ]; then
        printf 'VERDICT: would be REFUSED (%s blocker(s) above)\n' "$BLOCKERS"
        return 2
    fi
    printf 'VERDICT: preflight clean, ready for a real run:\n'
    printf '  sudo sh %s --yes --delay %s\n' "$0" "$DELAY"
    return 0
}

# ----------------------------------------------------------------- self-test --
selftest() {
    T=${TMPDIR:-/tmp}/suspend-cycle-selftest.$$
    trap 'rm -rf "$T"' EXIT INT TERM HUP
    fails=0
    p() { printf 'PASS %s\n' "$*"; }
    f() { printf 'FAIL %s\n' "$*"; fails=$((fails + 1)); }

    printf '== classify (verdict logic) ==\n'
    for row in \
        "PASS:0:1:0:0:61:60:10" \
        "EARLY:0:1:0:0:8:60:10" \
        "ABORTED:5:5:0:0:0:60:10" \
        "FAIL:5:5:0:1:0:60:10" \
        "ANOMALY:5:7:0:0:61:60:10"
    do
        want=${row%%:*}; rest=${row#*:}
        got=$(classify $(printf '%s' "$rest" | tr ':' ' '))
        [ "$got" = "$want" ] && p "classify $want" || f "classify: want $want got $got ($rest)"
    done

    printf '== preflight against a fixture ==\n'
    ROOT=$T/root
    mkdir -p "$ROOT/sys/power" "$ROOT/sys/kernel/debug" "$ROOT/sys/class/rtc/rtc0/device/power" \
             "$ROOT/sys/class/remoteproc/remoteproc1" "$ROOT/sys/class/power_supply/qcom-battery" \
             "$ROOT/sys/class/graphics/fb0" || { echo "cannot build fixture"; return 1; }
    printf 'freeze mem disk\n'  > "$ROOT/sys/power/state"
    printf '[s2idle]\n'         > "$ROOT/sys/power/mem_sleep"
    printf '0\n'                > "$ROOT/sys/class/rtc/rtc0/wakealarm"
    printf '1798000000\n'       > "$ROOT/sys/class/rtc/rtc0/since_epoch"
    printf 'enabled\n'          > "$ROOT/sys/class/rtc/rtc0/device/power/wakeup"
    printf 'remoteproc1: running\n' > "$ROOT/sys/class/remoteproc/remoteproc1/state"
    printf 'modem\n'            > "$ROOT/sys/class/remoteproc/remoteproc1/name"
    printf '80\n'               > "$ROOT/sys/class/power_supply/qcom-battery/capacity"
    printf '0\n'                > "$ROOT/sys/class/graphics/fb0/blank"
    printf 'success: 0\nfail: 0\nfailed_freeze: 0\nfailed_prepare: 0\nfailures:\n' \
                                > "$ROOT/sys/kernel/debug/suspend_stats"
    set_paths
    MODE=dry; BLOCKERS=0
    preflight >/dev/null 2>&1
    [ "$BLOCKERS" -eq 0 ] && p "clean fixture: 0 blockers" || f "clean fixture: $BLOCKERS blocker(s)"
    [ "$(rd "$WA")" = 0 ] && p "preflight wrote nothing to wakealarm" || f "wakealarm changed"

    # each broken variant must be refused
    cp -r "$ROOT" "$T/bak"
    printf 'freeze disk\n' > "$ST"
    BLOCKERS=0; preflight >/dev/null 2>&1
    [ "$BLOCKERS" -ge 1 ] && p "no mem in state -> refused" || f "no mem in state -> not refused"
    rm -rf "$ROOT"; cp -r "$T/bak" "$ROOT"; set_paths

    printf 'crashed\n' > "$RPROC/remoteproc1/state"
    BLOCKERS=0; preflight >/dev/null 2>&1
    [ "$BLOCKERS" -ge 1 ] && p "crashed rproc -> refused" || f "crashed rproc -> not refused"
    ALLOW_CRASHED=1; BLOCKERS=0; preflight >/dev/null 2>&1
    [ "$BLOCKERS" -eq 0 ] && p "crashed rproc + --allow-crashed-rproc -> allowed" \
                          || f "override did not clear the blocker"
    ALLOW_CRASHED=0
    rm -rf "$ROOT"; cp -r "$T/bak" "$ROOT"; set_paths

    rm -f "$WA"
    BLOCKERS=0; preflight >/dev/null 2>&1
    [ "$BLOCKERS" -ge 1 ] && p "missing wakealarm -> refused" || f "missing wakealarm -> not refused"
    rm -rf "$ROOT"; cp -r "$T/bak" "$ROOT"; set_paths

    printf 'nothing useful here\n' > "$STATS"
    BLOCKERS=0; preflight >/dev/null 2>&1
    [ "$BLOCKERS" -ge 1 ] && p "garbage suspend_stats -> refused" || f "garbage suspend_stats -> not refused"
    rm -rf "$ROOT"; cp -r "$T/bak" "$ROOT"; set_paths

    printf '10\n' > "$PSY/qcom-battery/capacity"
    BLOCKERS=0; preflight >/dev/null 2>&1
    [ "$BLOCKERS" -ge 1 ] && p "10% battery -> refused" || f "10% battery -> not refused"

    printf '== dry run against the fixture ==\n'
    rm -rf "$ROOT"; cp -r "$T/bak" "$ROOT"; set_paths
    MODE=dry
    dry_run >"$T/dry.out" 2>&1
    rc=$?
    [ "$rc" -eq 0 ] && p "dry run on clean fixture exits 0" || f "dry run exit $rc"
    grep -q 'DRY RUN' "$T/dry.out" && p "dry run says so" || f "dry run banner missing"
    grep -q 'echo mem >' "$T/dry.out" && p "dry run prints the suspend command" || f "plan incomplete"
    [ "$(rd "$WA")" = 0 ] && p "dry run left wakealarm alone" || f "dry run wrote wakealarm"
    [ -s "$T/dry.out" ] || f "no dry-run output"

    rm -rf "$T"
    trap - EXIT INT TERM HUP
    printf '\n%s: %s\n' "$PROG" "$([ "$fails" -eq 0 ] && echo 'self-test PASS' || echo "self-test FAIL ($fails)")"
    [ "$fails" -eq 0 ] || return 1
    return 0
}

if [ "$MODE" = selftest ]; then
    selftest
    exit $?
fi

if [ "$MODE" = dry ]; then
    dry_run
    exit $?
fi

# ------------------------------------------------------------------ real run --
if [ "$CONFIRM" != 1 ]; then
    echo "$PROG: a real run suspends the phone and needs --yes (use --dry-run first)" >&2
    exit 3
fi

# one instance at a time, taken before anything is armed. A lock left by a dead
# pid is not a lock: it is removed once, never in a loop.
LOCK=${TMPDIR:-/tmp}/suspend-cycle.lock
if ! mkdir "$LOCK" 2>/dev/null; then
    old=$(rd "$LOCK/pid")
    if [ -n "$old" ] && kill -0 "$old" 2>/dev/null; then
        echo "$PROG: another run (pid $old) holds $LOCK" >&2
        exit 2
    fi
    rm -rf "$LOCK"
    mkdir "$LOCK" 2>/dev/null || { echo "$PROG: cannot take $LOCK" >&2; exit 2; }
fi
printf '%s\n' $$ > "$LOCK/pid"
release() { rm -rf "$LOCK"; }
trap release EXIT INT TERM HUP

echo "$PROG: preflight" >&2
preflight
if [ "$BLOCKERS" -gt 0 ]; then
    echo "$PROG: refused, $BLOCKERS blocker(s) - nothing was armed, nothing was suspended" >&2
    exit 2
fi

mkdir -p "$OUTDIR" 2>/dev/null || OUTDIR=/tmp/suspend-cycle
mkdir -p "$OUTDIR" 2>/dev/null || { echo "$PROG: cannot create a log directory" >&2; exit 2; }
TS=$(date +%Y%m%d-%H%M%S 2>/dev/null || echo run)
LOG=$OUTDIR/suspend-cycle-$TS-$$.log

exec 3>&1
exec >>"$LOG" 2>&1
both() { printf '%s\n' "$*"; printf '%s\n' "$*" >&3; }

both "$PROG: log $LOG"
both "$PROG: preflight clean, delay ${DELAY}s, mem_sleep=$(rd "$MS")"

# the preflight above ran before the log existed; re-run it into the log and
# refuse if anything changed in between (same ordered checks, read-only)
preflight >/dev/null 2>&1
if [ "$BLOCKERS" -gt 0 ]; then
    both "$PROG: REFUSED: preflight now reports $BLOCKERS blocker(s); nothing armed"
    exit 2
fi

# --- 2. before ---------------------------------------------------------------
SUCC_B=$(stat_get success "$STATS")
FAIL_B=$(stat_get fail "$STATS")
UP_B=$(rd /proc/uptime)
WA_B=$(rd "$WA")
RTC_B=$(rd "$RTC_EPOCH")
SYS_B=$(date +%s 2>/dev/null || echo 0)

{
    printf '\n===== suspend-cycle %s =====\n' "$TS"
    printf -- '--- preflight, as it looked just before arming ---\n'
    preflight
    printf 'kernel: %s\n' "$(uname -r)"
    printf 'cmdline: %s\n' "$(rd /proc/cmdline)"
    printf 'state: %s\n' "$(rd "$ST")"
    printf 'mem_sleep: %s\n' "$(rd "$MS")"
    printf 'rtc_since_epoch: %s  system_epoch: %s  (delta %s s)\n' \
        "$RTC_B" "$SYS_B" "$((RTC_B - SYS_B))"
    printf 'wakealarm before: %s\n' "${WA_B:-none}"
    printf 'uptime before: %s\n' "$UP_B"
    printf 'battery: %s%%\n' "$(batt_capacity)"
    printf 'remoteproc:\n'
    for d in "$RPROC"/remoteproc*; do
        [ -e "$d/state" ] || continue
        printf '  %s %s=%s\n' "${d##*/}" "$(rd "$d/name")" "$(rd "$d/state")"
    done
    printf -- '--- suspend_stats before ---\n'
    cat "$STATS" 2>/dev/null
    printf -- '--- dmesg tail before ---\n'
    dmesg_tail 40
    printf -- '--- wakeup_sources (top active) ---\n'
    if [ -r "$DBG/wakeup_sources" ]; then
        awk 'NR == 1 { print; next } $0 ~ /^name/ { print; next } { print }' \
            "$DBG/wakeup_sources" 2>/dev/null | head -n 12
    else
        printf '(no %s)\n' "$DBG/wakeup_sources"
    fi
    printf 'PRE-SUSPEND success=%s fail=%s\n' "$SUCC_B" "$FAIL_B"
}

# the block above went to the log through the exec; make it durable, because a
# phone that never resumes leaves this file as the only evidence
sync
both "$PROG: before-state written and synced ($STATS success=$SUCC_B fail=$FAIL_B)"

# --- 3. arm ------------------------------------------------------------------
if [ "$(rd "$RTC_WAKEUP")" = disabled ]; then
    printf 'enabled\n' > "$RTC_WAKEUP" 2>/dev/null \
        && both "$PROG: enabled rtc0 wakeup ($RTC_WAKEUP)" \
        || both "$PROG: WARNING: could not enable $RTC_WAKEUP"
fi

printf '0\n' > "$WA" 2>/dev/null || true
printf '+%s\n' "$DELAY" > "$WA" 2>/dev/null || true
ALARM=$(rd "$WA")
case ${ALARM:-} in
    ''|0)
        # some RTC drivers only take an absolute time; try that once, never in a
        # loop, and only with a sane clock - an alarm in the past is worse than
        # no alarm at all
        case ${RTC_B:-} in
            ''|*[!0-9]*|0) : ;;
            *)
                abs=$((RTC_B + DELAY))
                printf '%s\n' "$abs" > "$WA" 2>/dev/null || true
                ALARM=$(rd "$WA")
                ;;
        esac
        ;;
esac
case ${ALARM:-} in
    ''|0)
        both "$PROG: REFUSED: wakealarm did not take an alarm (wrote +${DELAY})"
        both "$PROG: nothing was suspended; the log is $LOG"
        exit 2
        ;;
esac
both "$PROG: wakealarm armed at $ALARM (RTC), suspend in ${DELAY}s"

# --- 4. suspend --------------------------------------------------------------
printf 'SUSPENDING-NOW %s epoch=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)" "$(date +%s)"
sync
START=$(date +%s 2>/dev/null || echo 0)
printf 'mem\n' > "$ST"
SRC=$?
END=$(date +%s 2>/dev/null || echo 0)
ELAPSED=$((END - START))
printf 'AFTER-RESUME epoch=%s elapsed=%ss write_rc=%s\n' "$END" "$ELAPSED" "$SRC"

# --- 5. after ----------------------------------------------------------------
SUCC_A=$(stat_get success "$STATS")
FAIL_A=$(stat_get fail "$STATS")
WA_A=$(rd "$WA")
UP_A=$(rd /proc/uptime)

{
    printf -- '--- suspend_stats after ---\n'
    cat "$STATS" 2>/dev/null
    printf 'wakealarm after: %s\n' "${WA_A:-none}"
    printf 'uptime after: %s\n' "$UP_A"
    printf 'write_rc: %s  elapsed: %ss  (asked for %ss)\n' "$SRC" "$ELAPSED" "$DELAY"
    printf -- '--- dmesg: PM lines ---\n'
    dmesg 2>/dev/null | grep -iE 'PM: |suspend|resume' | tail -n 30
    printf -- '--- dmesg tail after ---\n'
    dmesg_tail 40
} >> "$LOG" 2>&1

# --- 6. verdict --------------------------------------------------------------
VERDICT=$(classify "${SUCC_B:-0}" "${SUCC_A:-0}" "${FAIL_B:-0}" "${FAIL_A:-0}" "$ELAPSED" "$DELAY" "$SLACK")

both ""
both "================ RESULT ================"
both "kernel           $(uname -r)"
both "mem_sleep        $(rd "$MS")"
both "suspend_stats    success ${SUCC_B} -> ${SUCC_A}   fail ${FAIL_B} -> ${FAIL_A}"
both "wall clock       ${ELAPSED}s out (alarm at +${DELAY}s)"
both "wakealarm after  ${WA_A:-none}"
both "verdict          $VERDICT"
both "log              $LOG"
both "========================================"

case $VERDICT in
    PASS)
        both "$PROG: PASS - one suspend, one resume, woken by the RTC alarm."
        both "$PROG: this proves s2idle works on this image; it does NOT prove deep sleep"
        both "$PROG: (mem_sleep still shows $(rd "$MS"))."
        rc=0 ;;
    EARLY)
        both "$PROG: EARLY - a suspend succeeded but the phone came back after ${ELAPSED}s,"
        both "$PROG: before the ${DELAY}s alarm: another wakeup source resumed it."
        both "$PROG: look at the wakeup_sources block in the log; the RTC path is unproven."
        rc=1 ;;
    ABORTED)
        both "$PROG: ABORTED - the write returned but no attempt was recorded, so the"
        both "$PROG: kernel refused before freezing (usually a pending wakeup event,"
        both "$PROG: or a failed_freeze/failed_prepare). Check last_failed_step, the"
        both "$PROG: failed_* counters and wakeup_sources above; nothing was suspended."
        rc=2 ;;
    ANOMALY)
        both "$PROG: ANOMALY - more than one suspend succeeded in this window;"
        both "$PROG: something else suspended the phone. Re-run on a quiet system."
        rc=1 ;;
    *)
        both "$PROG: FAIL - the kernel recorded a failed suspend. last_failed_dev /"
        both "$PROG: last_failed_step in the log name the device that refused."
        rc=1 ;;
esac

if [ "$ELAPSED" -gt $((DELAY + 60)) ]; then
    both "$PROG: note: resume took ${ELAPSED}s for a ${DELAY}s alarm (slow wake, still counted)."
fi

both "$PROG: done. If this line is missing from $LOG, the phone never resumed."
exit $rc
