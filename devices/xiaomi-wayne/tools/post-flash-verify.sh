#!/bin/sh
# post-flash-verify.sh - one ordered pass over everything the next wayne build
# must prove on the phone (Xiaomi Mi 6X), with one verdict per check and an
# exit code equal to the number of failed checks.
#
# WHY ONE SCRIPT
#   The next build carries eight independent changes: the rerolled initramfs
#   (bounded probes + stage markers), the audio route fix (#79: cset by name,
#   capture on MultiMedia2, speaker re-asserted last), the BT stable address
#   (#80), the mic bias analysis (#82), the Mesa/Skia fix (#83), the OSM cpufreq
#   patch (0022), the suspend harness and the Venus probe. Checking them in
#   separate ad-hoc sessions is how a regression hides: each check can pass on
#   its own while the boot markers say the image under test is not the image
#   that was flashed. This script runs them in the one order where an earlier
#   failure explains a later one, and writes the same report every time.
#
# ORDER (fixed; a check is never reordered, only selected with --only/--skip)
#   1  boot      cmdline, initramfs stage markers from dmesg, and the
#                mount_subpartitions found/FAILED line
#   2  mounts    / and /boot resolvable by LABEL (pmOS_root / pmOS_boot), plus
#                the cmdline UUIDs against the on-disk ones
#   3  audio     speaker route by name on PRI_MI2S_RX, one speaker-test period,
#                and the #79 property: the MultiMedia2 capture route must not
#                switch the playback route off
#   4  capture   hw:0,1 (MultiMedia2 / LPI_MI2S_TX_3) recorded with sample
#                statistics - the ADC must be converting, not stuck at zero
#   5  mic       the peak of that same capture: signal, or the bias noise floor
#   6  modem     remoteproc state, qmicli --dms-get-operating-mode, IPA, rmnet
#   7  bt        btmgmt public-addr / hciconfig against the derived address
#   8  cpufreq   policy0/policy1 caps AND whether the silicon clock follows them
#   9  suspend   tools/suspend-cycle.sh (a real cycle only with --suspend)
#  10  venus     tools/venus-decode-probe.sh
#  11  touch     /dev/input/event3 delivers events while the panel is touched
#
# VERDICTS (per check; the exit code counts FAIL, and OPEN only with --strict)
#   PASS  the check found what this build promises
#   FAIL  a regression - this build made something worse
#   OPEN  a known-unfixed item the build does not promise (mic bias current,
#         IPA v2.6L data). Listed in the report, not counted by default
#   SKIP  not runnable here (not root, no --suspend, tool missing, SSH session)
#
# IDEMPOTENT
#   Safe to re-run. One log per run, never overwritten; the report is rewritten.
#   A lock stops two copies. Every write to the system is restored in the exit
#   trap (cpufreq caps) or re-asserted to the state the next check expects
#   (mixer routes), and the card is left with the speaker route on - the same
#   state wayne-audio-route.sh leaves it in. Nothing outside the log directory
#   and /tmp is created; no partition is written, nothing is rebooted.
#
# BOUNDED
#   Every external call has a deadline (timeout N). No retry loop, no polling
#   loop. A full run is about 2-4 minutes; with --suspend, one alarm delay more.
#
# usage
#   sh tools/post-flash-verify.sh --self-test          # offline logic test
#   sudo sh tools/post-flash-verify.sh                 # full pass, no suspend
#   sudo sh tools/post-flash-verify.sh --suspend       # + a real suspend cycle
#   sudo sh tools/post-flash-verify.sh --only 3,4,5    # re-run the audio checks
#
# options
#   --skip LIST       comma-separated check numbers to skip (1..11)
#   --only LIST       run only these checks
#   --strict          count OPEN as a failure (exit code includes them)
#   --suspend         run a real suspend/resume cycle (needs a human at the phone)
#   --allow-remote    allow --suspend from an SSH session (you are holding it)
#   --delay N         seconds until the RTC alarm for the suspend check (default 30)
#   --min-peak N      mic peak of 32768 that counts as signal (default 300)
#   --cpu-iter N      iterations per cpufreq loop (default 0: auto-calibrated
#                     so one sample is about 1.5 s of work)
#   --touch-wait N    seconds to wait for touch events (default 5)
#   --dmesg FILE      read the kernel log from FILE instead of dmesg (a saved
#                     log from an earlier boot)
#   --bt-addr MAC     expected controller address (default 0A:84:40:2D:2B:75)
#   --out DIR         log directory (default /var/log/post-flash-verify)
#   --report FILE     report path (default /tmp/post-flash-verify-report.txt)
#   --self-test       run the offline logic test; no device is touched
#
# exit codes
#   0        every selected check PASSed (OPEN and SKIP do not count)
#   1..11    the number of FAILed checks (with --strict: FAIL + OPEN)
#   250      guard: more failures than the script has checks
#   3        usage error
#
# Expected values per check, and how to read each verdict:
#   devices/xiaomi-wayne/research/POST-FLASH-VERIFY.md

set -u

PROG=post-flash-verify
MODE=run
OUTDIR=/var/log/post-flash-verify
REPORT=/tmp/post-flash-verify-report.txt
SKIPLIST=
ONLYLIST=
STRICT=0
SUSPEND=0
ALLOW_REMOTE=0
DELAY=30
MIN_PEAK=300
CPU_ITER=0          # 0 = calibrate the loop so one sample is about 1.5 s
TOUCH_WAIT=5
BT_EXPECT=0A:84:40:2D:2B:75
DMESG_FILE=
SELF_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
LOGOPEN=0
LOG=
RESULTS=
AGG=PASS
NOTE=
NPASS=0
NFAIL=0
NOPEN=0
NSKIP=0
NCHECK=0
FINISHED=0
ORIG_MAX0=
ORIG_MAX1=

usage() {
    sed -n '/^# usage$/,/^# Expected values/p' "$0" | sed 's/^# \{0,1\}//'
}

# ---------------------------------------------------------------- arguments --
while [ $# -gt 0 ]; do
    case $1 in
        --skip) shift; SKIPLIST=${1:-} ;;
        --skip=*) SKIPLIST=${1#*=} ;;
        --only) shift; ONLYLIST=${1:-} ;;
        --only=*) ONLYLIST=${1#*=} ;;
        --strict) STRICT=1 ;;
        --suspend) SUSPEND=1 ;;
        --allow-remote) ALLOW_REMOTE=1 ;;
        --delay) shift; DELAY=${1:-} ;;
        --delay=*) DELAY=${1#*=} ;;
        --min-peak) shift; MIN_PEAK=${1:-} ;;
        --min-peak=*) MIN_PEAK=${1#*=} ;;
        --cpu-iter) shift; CPU_ITER=${1:-} ;;
        --cpu-iter=*) CPU_ITER=${1#*=} ;;
        --touch-wait) shift; TOUCH_WAIT=${1:-} ;;
        --touch-wait=*) TOUCH_WAIT=${1#*=} ;;
        --dmesg) shift; DMESG_FILE=${1:-} ;;
        --dmesg=*) DMESG_FILE=${1#*=} ;;
        --bt-addr) shift; BT_EXPECT=${1:-} ;;
        --bt-addr=*) BT_EXPECT=${1#*=} ;;
        --out) shift; OUTDIR=${1:-} ;;
        --out=*) OUTDIR=${1#*=} ;;
        --report) shift; REPORT=${1:-} ;;
        --report=*) REPORT=${1#*=} ;;
        --self-test) MODE=selftest ;;
        -h|--help) usage; exit 0 ;;
        *) echo "$PROG: unknown argument: $1 (try --help)" >&2; exit 3 ;;
    esac
    shift
done

for v in "$DELAY" "$MIN_PEAK" "$CPU_ITER" "$TOUCH_WAIT"; do
    case $v in ''|*[!0-9]*) echo "$PROG: numeric options must be integers (got '$v')" >&2; exit 3 ;; esac
done
[ "$DELAY" -ge 5 ] && [ "$DELAY" -le 600 ] || { echo "$PROG: --delay must be 5..600" >&2; exit 3; }
[ "$CPU_ITER" = 0 ] || [ "$CPU_ITER" -ge 100000 ] || { echo "$PROG: --cpu-iter must be 0 (auto) or at least 100000" >&2; exit 3; }
[ -n "$OUTDIR" ] || { echo "$PROG: --out needs a directory" >&2; exit 3; }
[ -n "$REPORT" ] || { echo "$PROG: --report needs a file" >&2; exit 3; }

# ------------------------------------------------------------------ helpers --
rd() { # rd FILE -> contents, empty when unreadable
    [ -r "$1" ] && cat "$1" 2>/dev/null || printf ''
}

have() { command -v "$1" >/dev/null 2>&1; }

num() { # num VALUE -> prints VALUE when it is an integer, nothing otherwise
    case ${1:-} in ''|*[!0-9]*) printf '' ;; *) printf '%s' "$1" ;; esac
}

now_ms() { # monotonic milliseconds from /proc/uptime (two decimals)
    awk 'BEGIN { getline l < "/proc/uptime"; split(l, a, " "); printf "%d\n", a[1] * 1000 }'
}

tmo() { # tmo SECONDS COMMAND... -> command with a hard deadline
    TMO_N=$1
    shift
    if have timeout; then timeout "$TMO_N" "$@"; else "$@"; fi
}

say() { # one line to the log and to the console
    printf '%s\n' "$*"
    [ "$LOGOPEN" = 1 ] && printf '%s\n' "$*" >&3
    return 0
}

sev() { # sev STATUS -> 0 PASS, 1 SKIP, 2 OPEN, 3 FAIL
    case ${1:-} in FAIL) echo 3 ;; OPEN) echo 2 ;; SKIP) echo 1 ;; *) echo 0 ;; esac
}

worst() { # worst A B -> the more serious of two statuses
    if [ "$(sev "$2")" -gt "$(sev "$1")" ]; then printf '%s' "$2"; else printf '%s' "$1"; fi
}

sub() { # sub STATUS TEXT - one finding inside the current check
    st=$1
    shift
    # through say(), so the console shows the findings and not only the verdicts
    say "$(printf '  [%s] %s' "$(printf '%s' "$st" | tr 'A-Z' 'a-z')" "$*")"
    AGG=$(worst "$AGG" "$st")
    [ "$st" = PASS ] || NOTE="${NOTE:+$NOTE; }$*"
    return 0
}

verdict() { # verdict N NAME STATUS [DETAIL]
    V_N=$1
    V_NAME=$2
    V_ST=$3
    V_DETAIL=${4:-}
    NCHECK=$((NCHECK + 1))
    case $V_ST in
        PASS) NPASS=$((NPASS + 1)) ;;
        FAIL) NFAIL=$((NFAIL + 1)) ;;
        OPEN) NOPEN=$((NOPEN + 1)) ;;
        *)    NSKIP=$((NSKIP + 1)) ;;
    esac
    printf 'CHECK %s %s %s %s\n' "$V_N" "$V_NAME" "$V_ST" "$V_DETAIL" >>"$RESULTS"
    say ""
    say "--> check $V_N $V_NAME: $V_ST${V_DETAIL:+ - $V_DETAIL}"
}

# ------------------------------------------------- sample statistics (pure) --
# pcm_stats FILE -> "samples=N peak=P rms_dbfs=X distinct=D mean=M"
# Reads signed 16-bit little-endian raw PCM. This is the measurement that
# separates "the ADC is converting" (hundreds of distinct values, a low noise
# floor) from "the path never ran" (one distinct value, all zeros) - the method
# used in research/MIC-SILENCE-ANALOG-PATH.md section 2.
pcm_stats() {
    if [ ! -s "$1" ]; then
        printf 'samples=0 peak=0 rms_dbfs=-inf distinct=0 mean=0.00\n'
        return 1
    fi
    od -An -td2 -v "$1" 2>/dev/null | awk '
        {
            for (i = 1; i <= NF; i++) {
                v = $i + 0
                n++
                s += v
                sq += v * v
                a = v < 0 ? -v : v
                if (a > pk) pk = a
                c[v] = 1
            }
        }
        END {
            d = 0
            for (k in c) d++
            rms = (n > 0) ? sqrt(sq / n) : 0
            db = (rms > 0) ? 20 * log(rms / 32768) / log(10) : -999
            printf "samples=%d peak=%d rms_dbfs=%.1f distinct=%d mean=%.2f\n", n, pk, db, d, (n > 0) ? s / n : 0
        }'
}

# -------------------------------------------------- boot-marker parsing (pure) --
stage_count() { # stage_count DMESG_FILE -> number of initramfs stage markers
    if [ ! -s "$1" ]; then
        printf '0'
        return 0
    fi
    # stage_mark() writes "[pmOS-rd] <text>" to /dev/kmsg (initramfs/0001), so
    # every marker line in dmesg starts with that tag. The older "<prefix> stage:
    # <text> (t=Ns)" form is matched too, so a log from an earlier build parses.
    c=$(grep -ci -e 'pmOS-rd' -e 'stage_mark' -e 'stage1: ' -e 'stage: ' "$1" 2>/dev/null)
    printf '%s' "${c:-0}"
}

markers_state() { # markers_state DMESG_FILE -> failed | found | none
    if grep -qi 'mount_subpartitions: FAILED' "$1" 2>/dev/null; then
        printf 'failed'
    elif grep -qi 'root+boot found' "$1" 2>/dev/null; then
        printf 'found'
    else
        printf 'none'
    fi
}

# ------------------------------------------------------- address helpers (pure) --
addr_norm() { # addr_norm MAC -> upper case, single spaces removed
    printf '%s' "${1:-}" | tr -d ' \t' | tr 'a-f' 'A-F'
}

addr_match() { # addr_match OBSERVED EXPECTED
    a=$(addr_norm "$1")
    b=$(addr_norm "$2")
    [ -n "$a" ] && [ "$a" = "$b" ]
}

# -------------------------------------------------------------- check 1: boot --
check_boot() {
    # cmd was read once at the top of the run (see the run section); reusing it
    # keeps the report and the checks on the same line even if it could change.
    say "cmdline: ${cmd:-<unreadable>}"
    case $cmd in
        '') sub FAIL "/proc/cmdline is unreadable" ;;
        *pmos_root_uuid=*|*pmos_root=*|*root=*) sub PASS "cmdline names a root source" ;;
        *) sub FAIL "cmdline names no root source (pmos_root_uuid=, pmos_root= or root=)" ;;
    esac
    case $cmd in
        *_oot=*) say "  note: the known '_oot=' mangling is present (PROGRESS 2026-12-24, not a bug)" ;;
    esac
    case $cmd in
        *pmos_boot_uuid=*) sub PASS "cmdline carries pmos_boot_uuid (boot image is the pmOS initramfs)" ;;
        *) sub OPEN "no pmos_boot_uuid in the cmdline: the initramfs is not the one this check knows" ;;
    esac

    if [ ! -s "$DMESG" ]; then
        sub SKIP "dmesg is empty or restricted, so the stage markers cannot be read (run as root)"
        return 0
    fi

    n=$(stage_count "$DMESG")
    case $n in
        0)  sub OPEN "no initramfs stage markers in dmesg: this build predates the reroll (initramfs/0001+0002), so a boot stop cannot be located" ;;
        *)  if [ "$n" -ge 5 ]; then
                sub PASS "$n stage markers (initramfs reroll is in the image)"
            else
                sub OPEN "only $n stage markers: the reroll is present but incomplete"
            fi ;;
    esac
    say "  stage markers:"
    say "$(grep -i -e 'pmOS-rd' -e 'stage_mark' -e 'stage1: ' -e 'stage: ' "$DMESG" 2>/dev/null | tail -n 12 | sed 's/^/    /')"

    st=$(markers_state "$DMESG")
    case $st in
        found)  sub PASS "mount_subpartitions: root+boot found" ;;
        failed) sub FAIL "mount_subpartitions: FAILED (boot image and rootfs disagree - research/BOOT-ROOT-UUID-MISMATCH.md)" ;;
        *)      if [ "$n" -gt 0 ]; then
                    sub OPEN "no mount_subpartitions verdict line, though stage markers exist"
                else
                    sub SKIP "no mount_subpartitions marker to read"
                fi ;;
    esac
    case $cmd in
        *pmos_rootfsopts=*'LABEL='*) sub PASS "cmdline asks for root by LABEL" ;;
    esac
}

# ------------------------------------------------------------ check 2: mounts --
by_label() { # by_label NAME -> device for a filesystem label, empty if none
    if [ -L "/dev/disk/by-label/$1" ]; then
        readlink -f "/dev/disk/by-label/$1" 2>/dev/null
        return 0
    fi
    if have blkid; then
        blkid -L "$1" 2>/dev/null
    fi
}

fs_uuid() { # fs_uuid DEVICE -> filesystem UUID
    [ -n "${1:-}" ] || return 0
    if have blkid; then
        blkid -s UUID -o value "$1" 2>/dev/null
    fi
}

is_mountpoint() { # is_mountpoint PATH -> true when PATH is itself a mount point
    if have findmnt; then
        findmnt -n -o TARGET --mountpoint "$1" >/dev/null 2>&1
    else
        awk -v p="$1" '$2 == p { f = 1 } END { exit f ? 0 : 1 }' /proc/mounts 2>/dev/null
    fi
}

mount_src() { # mount_src PATH -> the device mounted on PATH, empty if not a mountpoint
    if have findmnt; then
        findmnt -n -o SOURCE --target "$1" 2>/dev/null | head -n 1
    else
        awk -v p="$1" '$2 == p { print $1; exit }' /proc/mounts 2>/dev/null
    fi
}

check_mounts() {
    if ! have findmnt && [ ! -r /proc/mounts ]; then
        sub SKIP "neither findmnt nor /proc/mounts is available"
        return 0
    fi
    root_src=$(mount_src /)
    case ${root_src:-} in
        '') sub FAIL "cannot tell which device is mounted on /" ;;
        *)  sub PASS "/ is on $root_src" ;;
    esac

    lab_root=$(by_label pmOS_root)
    case ${lab_root:-} in
        '') sub FAIL "no filesystem is labelled pmOS_root: the initramfs LABEL fallback cannot find the root" ;;
        *)  sub PASS "LABEL=pmOS_root resolves to $lab_root" ;;
    esac
    lab_boot=$(by_label pmOS_boot)
    case ${lab_boot:-} in
        '') sub FAIL "no filesystem is labelled pmOS_boot: the initramfs LABEL fallback cannot find /boot" ;;
        *)  sub PASS "LABEL=pmOS_boot resolves to $lab_boot" ;;
    esac

    # the label must name the filesystem that is actually mounted as /
    if [ -n "${lab_root:-}" ] && [ -n "${root_src:-}" ]; then
        lu=$(fs_uuid "$lab_root")
        ru=$(fs_uuid "$root_src")
        case "${lu}${ru}" in
            '') sub OPEN "filesystem UUIDs unreadable (blkid missing): label-to-mount match not checked" ;;
            *)  if [ "$lu" = "$ru" ]; then
                    sub PASS "the mounted / is the pmOS_root filesystem (UUID $ru)"
                else
                    sub FAIL "the mounted / ($ru) is not the pmOS_root filesystem ($lu)"
                fi ;;
        esac
        # the cmdline UUID against the on-disk one: a mismatch means boot and
        # rootfs came from different builds and the phone booted on the fallback
        cu=$(printf '%s\n' "${cmd:-}" | tr ' ' '\n' | sed -n 's/^pmos_root_uuid=//p' | head -n 1)
        case ${cu:-} in
            '') sub SKIP "no pmos_root_uuid in the cmdline to compare" ;;
            *)  if [ -n "${ru:-}" ] && [ "$cu" != "$ru" ]; then
                    sub OPEN "cmdline pmos_root_uuid $cu != on-disk $ru: booted through the LABEL fallback (boot and system were not flashed from one build)"
                else
                    sub PASS "cmdline pmos_root_uuid matches the mounted root"
                fi ;;
        esac
    fi

    # /boot: in pmOS the initramfs mounts it, unmounts it and userspace copies
    # the files onto the rootfs, so it is a mountpoint only on some images. Only
    # a real mountpoint is compared; a plain directory is normal, not a failure.
    if is_mountpoint /boot; then
        boot_src=$(mount_src /boot)
        bu=$(fs_uuid "$boot_src")
        lu=$(fs_uuid "${lab_boot:-}")
        case "${bu}${lu}" in
            '') sub OPEN "/boot is on $boot_src but its UUID is unreadable" ;;
            *)  if [ "$bu" = "$lu" ]; then
                    sub PASS "/boot is mounted from the pmOS_boot filesystem"
                else
                    sub FAIL "/boot is on $boot_src ($bu), not on pmOS_boot ($lu)"
                fi ;;
        esac
    else
        say "  note: /boot is not a separate mountpoint (normal in pmOS after the initramfs stage)"
    fi
    if ls /boot/vmlinuz* /boot/initramfs* >/dev/null 2>&1; then
        sub PASS "kernel and initramfs are present under /boot"
    else
        sub OPEN "no vmlinuz*/initramfs* under /boot"
    fi
}

# ------------------------------------------------------------- check 3: audio --
amix() { # amix cset|cget NAME [VALUE]
    op=$1; name=$2; val=${3:-}
    if [ "$op" = cset ]; then
        amixer -c 0 cset name="$name" "$val" 2>&1
    else
        amixer -c 0 cget name="$name" 2>&1
    fi
}

amix_on() { # amix_on NAME -> true when the control reads back on
    out=$(amix cget "$1")
    case $out in
        *values=on*|*values=1*) return 0 ;;
        *) return 1 ;;
    esac
}

check_audio() {
    cards=$(rd /proc/asound/cards)
    say "/proc/asound/cards: $(printf '%s' "${cards:-<empty>}" | tr '\n' ' ')"
    case $cards in
        *X6X*) sub PASS "ALSA card X6X is registered" ;;
        '')    sub FAIL "no ALSA card at all (--- no soundcards --- means the machine driver did not bind; check lsmod for snd_soc_sm8250)" ; return 0 ;;
        *)     sub FAIL "no X6X card in /proc/asound/cards" ; return 0 ;;
    esac
    if ! have amixer; then
        sub SKIP "amixer is not installed (alsa-utils)"
        return 0
    fi

    if amix cset 'PRI_MI2S_RX Audio Mixer MultiMedia1' 1 >/dev/null; then
        sub PASS "cset name='PRI_MI2S_RX Audio Mixer MultiMedia1' 1"
    else
        sub FAIL "cset 'PRI_MI2S_RX Audio Mixer MultiMedia1' failed: the control name is wrong for this card"
    fi
    if amix_on 'PRI_MI2S_RX Audio Mixer MultiMedia1'; then
        sub PASS "the speaker route reads back on"
    else
        sub FAIL "the speaker route does not read back on"
    fi

    if have speaker-test; then
        tmo 25 speaker-test -D hw:0,0 -t sine -f 440 -p 960 -b 3840 -l 1 >"$WORK/speaker-test.log" 2>&1
        rc=$?
        if [ "$rc" = 0 ]; then
            sub PASS "speaker-test played one 440 Hz period on hw:0,0"
        else
            sub FAIL "speaker-test exited $rc (tail: $(tail -n 2 "$WORK/speaker-test.log" | tr '\n' ' '))"
        fi
    else
        sub SKIP "speaker-test is not installed (alsa-utils)"
    fi

    # the #79 property: the capture front end is MultiMedia2, so switching the
    # capture route on must leave the MultiMedia1 playback route on. Before the
    # fix the MM1 mixer switched the PRI_MI2S_RX route off (AUDIO-ROUTES.md 11).
    if amix cset 'MultiMedia2 Mixer LPI_MI2S_TX_3' 1 >/dev/null; then
        if amix_on 'PRI_MI2S_RX Audio Mixer MultiMedia1'; then
            sub PASS "the MultiMedia2 capture route leaves the speaker route on (#79 holds)"
        else
            sub FAIL "turning the capture route on switched the speaker route off: the #79 regression is back"
        fi
        amix cset 'MultiMedia2 Mixer LPI_MI2S_TX_3' 0 >/dev/null || true
    else
        sub OPEN "no 'MultiMedia2 Mixer LPI_MI2S_TX_3' control on this card"
    fi

    # leave the phone the way wayne-audio-route.sh leaves it: speaker last
    if amix cset 'PRI_MI2S_RX Audio Mixer MultiMedia1' 1 >/dev/null && amix_on 'PRI_MI2S_RX Audio Mixer MultiMedia1'; then
        sub PASS "speaker route re-asserted last (the card is left usable)"
    else
        sub FAIL "could not re-assert the speaker route at the end"
    fi
    say "  MANUAL: the tone has to be heard from the speaker. The script cannot judge that;"
    say "          record 'tone audible: yes/no' in PROGRESS.md next to this run."
}

# ----------------------------------------------------------- check 4: capture --
capture_builtin() { # record 2 s from the built-in mic front end into $CAP
    amix cset 'MultiMedia2 Mixer LPI_MI2S_TX_3' 1 >/dev/null 2>&1 || return 1
    amix cset 'Digital CIC1 MUX' AMIC >/dev/null 2>&1 || return 1
    amix cset 'Digital DEC1 MUX' ADC1 >/dev/null 2>&1 || return 1
    amix cset 'ADC1 Volume' 8 >/dev/null 2>&1 || true
    say "  capturing 2 s on hw:0,1 - speak, or tap the microphone area, now"
    tmo 20 arecord -D hw:0,1 -f S16_LE -r 48000 -c 1 -d 2 -t raw "$CAP" >"$WORK/arecord.log" 2>&1
}

check_capture() {
    if ! have arecord; then
        sub SKIP "arecord is not installed (alsa-utils)"
        return 0
    fi
    case $(rd /proc/asound/cards) in
        *X6X*) : ;;
        *) sub FAIL "no X6X card, so there is no hw:0,1 to record from"; return 0 ;;
    esac
    capture_builtin
    rc=$?
    say "  arecord: $(tail -n 2 "$WORK/arecord.log" 2>/dev/null | tr '\n' ' ')"
    if [ "$rc" != 0 ] || [ ! -s "$CAP" ]; then
        sub FAIL "the capture did not run: arecord exited $rc and wrote no data (the built-in mic chain or hw:0,1 failed)"
        return 0
    fi
    stats=$(pcm_stats "$CAP")
    say "  sample statistics: $stats"
    samples=$(printf '%s' "$stats" | sed -n 's/.*samples=\([0-9]*\).*/\1/p')
    distinct=$(printf '%s' "$stats" | sed -n 's/.*distinct=\([0-9]*\).*/\1/p')
    say "  (96000 samples expected for 2 s at 48 kHz mono)"

    samples=${samples:-0}
    distinct=${distinct:-0}
    if [ "$samples" -ge 90000 ]; then
        sub PASS "$samples samples captured (the PCM opened and the DMA ran)"
    else
        sub FAIL "only $samples samples in 2 s: the capture stream did not run at 48 kHz"
    fi
    if [ "$distinct" -ge 20 ]; then
        sub PASS "the ADC is converting ($distinct distinct values, not a stuck stream)"
    elif [ "$distinct" -le 1 ]; then
        sub FAIL "a constant stream ($distinct distinct value): the capture path never ran"
    else
        sub OPEN "$distinct distinct values: too few to call it a live path"
    fi
    # leave the capture front end where the next check and the mic script expect
    amix cset 'MultiMedia2 Mixer LPI_MI2S_TX_3' 1 >/dev/null 2>&1 || true
}

# --------------------------------------------------------------- check 5: mic --
check_mic() {
    if [ ! -s "$CAP" ]; then
        if ! have arecord; then
            sub SKIP "arecord is not installed and no capture file exists"
            return 0
        fi
        capture_builtin || { sub SKIP "no capture could be made"; return 0; }
    fi
    stats=$(pcm_stats "$CAP")
    peak=$(printf '%s' "$stats" | sed -n 's/.*peak=\([0-9]*\).*/\1/p')
    peak=${peak:-0}
    say "  peak $peak of 32768, threshold $MIN_PEAK ($stats)"
    if [ "$peak" -ge "$MIN_PEAK" ]; then
        sub PASS "microphone signal present (peak $peak >= $MIN_PEAK)"
    else
        sub OPEN "peak $peak < $MIN_PEAK: the bias noise floor only - the mic bias current path is still open (research/MIC-SILENCE-ANALOG-PATH.md, H1)"
    fi
    # leave the speaker route on, as the boot script does
    if amix cset 'PRI_MI2S_RX Audio Mixer MultiMedia1' 1 >/dev/null 2>&1; then
        say "  note: speaker route re-asserted after the capture route"
    fi
}

# ------------------------------------------------------------- check 6: modem --
check_modem() {
    up=$(cut -d. -f1 /proc/uptime 2>/dev/null)
    say "uptime: ${up:-?} s"
    rp=
    for d in /sys/class/remoteproc/remoteproc*; do
        [ -e "$d/state" ] || continue
        nm=$(rd "$d/name"); nm=${nm:-${d##*/}}
        stt=$(rd "$d/state")
        rp="$rp $nm=$stt"
        case $stt in
            running) sub PASS "remoteproc ${d##*/} ($nm) is running" ;;
            crashed) sub FAIL "remoteproc ${d##*/} ($nm) is crashed (the firmware asserted; see MODEM.md)" ;;
            *)       sub OPEN "remoteproc ${d##*/} ($nm) is '$stt'" ;;
        esac
    done
    [ -n "$rp" ] || sub FAIL "no remoteproc registered at all"

    if ! have qmicli; then
        sub SKIP "qmicli is not installed (libqmi)"
    else
        mode=
        for node in 0 1; do
            out=$(tmo 25 qmicli -d "qrtr://$node" --dms-get-operating-mode 2>&1)
            case $out in
                *[Oo]perating*[Mm]ode*) mode=$out; break ;;
            esac
        done
        if [ -z "$mode" ]; then
            sub FAIL "qmicli --dms-get-operating-mode did not answer on qrtr://0 or qrtr://1"
        else
            case $mode in
                *"'online'"*) sub PASS "qmicli: operating mode 'online'" ;;
                *)            sub FAIL "qmicli: $(printf '%s' "$mode" | tr '\n' ' ' | cut -c1-120)" ;;
            esac
        fi
    fi

    if ls /sys/bus/platform/devices 2>/dev/null | grep -qi 'ipa'; then
        sub PASS "IPA platform device present: $(ls /sys/bus/platform/devices | grep -i ipa | tr '\n' ' ')"
        if [ -s "$DMESG" ] && grep -qi 'ipa' "$DMESG"; then
            say "  ipa dmesg: $(grep -i 'ipa' "$DMESG" | tail -n 2 | tr '\n' ' ')"
        fi
    else
        sub OPEN "no IPA platform device (patch 0017 not in this build, or the node is disabled)"
    fi

    if ls /sys/class/net 2>/dev/null | grep -q '^rmnet'; then
        sub PASS "rmnet netdev present: $(ls /sys/class/net | grep '^rmnet' | tr '\n' ' ')"
        if have mmcli; then
            say "  mmcli -L: $(tmo 15 mmcli -L 2>&1 | tr '\n' ' ' | cut -c1-160)"
        fi
    else
        sub OPEN "no rmnet netdev: the data path is the IPA v2.6L gap (MODEM.md), control plane only"
    fi

    case ${up:-} in
        ''|*[!0-9]*) : ;;
        *) if [ "$up" -lt 240 ]; then
               say "  note: the modem firmware asserts about 185 s after boot (MODEM.md);"
               say "        this reading is taken at ${up} s - re-run check 6 after 240 s."
           fi ;;
    esac
}

# ---------------------------------------------------------------- check 7: bt --
check_bt() {
    obs=
    if have btmgmt; then
        obs=$(tmo 15 btmgmt -i 0 info 2>/dev/null | awk '/[Aa]ddr/ { print $2; exit }')
        case ${obs:-} in
            '') say "  btmgmt -i 0 info gave no address" ;;
            *)  say "  btmgmt -i 0 info: addr $obs" ;;
        esac
    else
        say "  btmgmt is not installed"
    fi
    hci=
    if have hciconfig; then
        hci=$(tmo 10 hciconfig hci0 2>/dev/null | awk '/BD Address:/ { print $3; exit }')
        case ${hci:-} in
            '') say "  hciconfig hci0 gave no address (is hci0 up?)" ;;
            *)  say "  hciconfig hci0: BD Address $hci" ;;
        esac
    else
        say "  hciconfig is not installed"
    fi

    if [ -z "${obs:-}" ] && [ -z "${hci:-}" ]; then
        sub SKIP "neither btmgmt nor hciconfig reported an address"
        return 0
    fi

    if addr_match "${obs:-}" "$BT_EXPECT" || addr_match "${hci:-}" "$BT_EXPECT"; then
        sub PASS "controller address is $BT_EXPECT (stable, derived per unit)"
    else
        got=${obs:-${hci}}
        case $(addr_norm "$got") in
            02:00:5D:5E:9C:D2)
                sub FAIL "controller address is the default 02:00:5D:5E:9C:D2: /usr/libexec/wayne-bt-addr.sh did not run or failed" ;;
            *)
                sub FAIL "controller address is $got, expected $BT_EXPECT" ;;
        esac
    fi

    if [ -x /usr/libexec/wayne-bt-addr.sh ]; then
        sub PASS "/usr/libexec/wayne-bt-addr.sh is installed and executable"
    else
        sub OPEN "/usr/libexec/wayne-bt-addr.sh is missing or not executable: the address will not be re-applied at boot"
    fi
    if [ -x /etc/local.d/wayne-bt-addr.start ]; then
        sub PASS "/etc/local.d/wayne-bt-addr.start is armed at boot"
    else
        sub OPEN "/etc/local.d/wayne-bt-addr.start is missing: the address survives this boot but not the next"
    fi
}

# ----------------------------------------------------------- check 8: cpufreq --
cpu_bench() { # cpu_bench CPU|- ITER -> "<iter/s> <elapsed_ms> <rc>"
    cb_cpu=$1
    cb_it=$2
    cb_loop='BEGIN { x = 1; for (i = 0; i < n; i++) x = (x * 16807 + 12345) % 2147483647 }'
    cb_t0=$(now_ms)
    if [ "$cb_cpu" = '-' ]; then
        awk -v n="$cb_it" "$cb_loop"
    else
        taskset -c "$cb_cpu" awk -v n="$cb_it" "$cb_loop"
    fi
    cb_rc=$?
    cb_t1=$(now_ms)
    cb_dt=$((cb_t1 - cb_t0))
    cb_rate=0
    [ "$cb_dt" -gt 0 ] && cb_rate=$((cb_it * 1000 / cb_dt))
    printf '%s %s %s\n' "$cb_rate" "$cb_dt" "$cb_rc"
}

cap_write() { # cap_write POLICY VALUE
    printf '%s\n' "$2" >"/sys/devices/system/cpu/cpufreq/$1/scaling_max_freq" 2>/dev/null
}

policy_rates() { # policy_rates POLICY -> "<first> <last>"
    f=/sys/devices/system/cpu/cpufreq/$1/scaling_available_frequencies
    set -- $(rd "$f")
    if [ $# -eq 0 ]; then
        echo "0 0"
    else
        first=$1
        for last in "$@"; do :; done
        echo "$first $last"
    fi
}

check_cpufreq() {
    if [ ! -d /sys/devices/system/cpu/cpufreq/policy0 ]; then
        sub FAIL "no cpufreq policy0: cpufreq-dt did not bind"
        return 0
    fi
    for p in policy0 policy1; do
        d=/sys/devices/system/cpu/cpufreq/$p
        [ -d "$d" ] || { sub OPEN "$p is missing"; continue; }
        drv=$(rd "$d/scaling_driver")
        mx=$(rd "$d/scaling_max_freq")
        cu=$(rd "$d/scaling_cur_freq")
        nf=$(tr ' ' '\n' <"$d/scaling_available_frequencies" 2>/dev/null | grep -c .)
        say "  $p: driver=${drv:-?} max=${mx:-?} cur=${cu:-?} rates=$nf"
        case ${nf:-0} in
            0) sub FAIL "$p advertises no rates" ;;
            *) case $p in
                   policy0) [ "$nf" -ge 15 ] && sub PASS "policy0 has $nf rates (pwrcl)" || sub OPEN "policy0 has only $nf rates" ;;
                   policy1) [ "$nf" -ge 20 ] && sub PASS "policy1 has $nf rates (perfcl)" || sub OPEN "policy1 has only $nf rates" ;;
               esac ;;
        esac
    done

    if [ -s "$DMESG" ]; then
        if grep -qi 'qcom-clk-cpu-osm' "$DMESG"; then
            sub PASS "the OSM clock driver is in the kernel log: $(grep -i 'osm' "$DMESG" | grep -ci 'LUT rows') LUT line(s)"
            say "  $(grep -i 'qcom-clk-cpu-osm' "$DMESG" | tail -n 3 | tr '\n' '|')"
        else
            sub OPEN "no qcom-clk-cpu-osm line in dmesg: the OSM patch (0022) is not in this build"
        fi
    fi

    if [ "$(id -u)" != 0 ]; then
        sub SKIP "not root: scaling_max_freq cannot be written, so the clock cannot be measured (sysfs alone is software state - CPUFREQ.md)"
        return 0
    fi

    # The honest test: a fixed integer loop at the floor cap and at the top cap.
    # Both clusters sat at a fixed clock on 2026-12-25 while sysfs reported every
    # requested rate (CPUFREQ.md), so a ratio near 1.0 means the cap is not
    # honoured by the silicon. The loop length is calibrated so one sample takes
    # about 1.5 s on the phone being measured, not on the machine that wrote this.
    it=$CPU_ITER
    if [ "$it" = 0 ]; then
        cb=$(cpu_bench - 1000000)
        dt=$(printf '%s' "$cb" | awk '{ print $2 }')
        dt=$(num "${dt:-0}")
        dt=${dt:-0}
        [ "$dt" -gt 0 ] || dt=1
        it=$((1000000 / dt * 1500))
        [ "$it" -lt 200000 ] && it=200000
        [ "$it" -gt 20000000 ] && it=20000000
        say "  loop calibrated to $it iterations (1000000 took ${dt} ms)"
    fi
    for p in policy0 policy1; do
        set -- $(policy_rates "$p")
        lo=$1
        hi=$2
        case "$lo$hi" in
            *[!0-9]*|'') sub OPEN "$p has no usable rate table"; continue ;;
        esac
        [ "$lo" -gt 0 ] || { sub OPEN "$p floor is 0"; continue; }
        d=/sys/devices/system/cpu/cpufreq/$p
        orig=$(rd "$d/scaling_max_freq")
        # pin to a CPU that belongs to this policy (wayne's DT order scrambles
        # the numbers: policy0 = cpu0,5,6,7, policy1 = cpu1..4 - CPUFREQ.md)
        cpu=$(rd "$d/affected_cpus" | awk '{ print $1 }')
        cpu=$(num "${cpu:-0}")
        cpu=${cpu:-0}
        if ! have taskset || ! taskset -c "$cpu" true 2>/dev/null; then
            cpu=-
        fi
        case $p in
            policy0) ORIG_MAX0=$orig ;;
            policy1) ORIG_MAX1=$orig ;;
        esac
        if ! cap_write "$p" "$lo"; then
            sub SKIP "$p/scaling_max_freq is not writable"
            continue
        fi
        sleep 1
        cb=$(cpu_bench "$cpu" "$it")
        r_lo=$(printf '%s' "$cb" | awk '{ print $1 }')
        d_lo=$(printf '%s' "$cb" | awk '{ print $2 }')
        rc_lo=$(printf '%s' "$cb" | awk '{ print $3 }')
        if ! cap_write "$p" "$hi"; then
            cap_write "$p" "$orig"
            sub SKIP "$p/scaling_max_freq could not be raised again"
            continue
        fi
        sleep 1
        cb=$(cpu_bench "$cpu" "$it")
        r_hi=$(printf '%s' "$cb" | awk '{ print $1 }')
        d_hi=$(printf '%s' "$cb" | awk '{ print $2 }')
        rc_hi=$(printf '%s' "$cb" | awk '{ print $3 }')
        cap_write "$p" "$orig"
        # a sample shorter than 200 ms is not a measurement: /proc/uptime is
        # only good to 10 ms, and an unpinned or failed run proves nothing
        if [ "$rc_lo" != 0 ] || [ "$rc_hi" != 0 ] || [ "${d_lo:-0}" -lt 200 ] || [ "${d_hi:-0}" -lt 200 ]; then
            sub SKIP "$p: the timing loop could not be run reliably (rc $rc_lo/$rc_hi, ${d_lo:-0}/${d_hi:-0} ms, cpu ${cpu})"
            continue
        fi
        ratio=$(awk -v a="$r_lo" -v b="$r_hi" 'BEGIN { printf "%.2f", (a > 0) ? b / a : 0 }')
        say "  $p: ${r_lo} iter/s at ${lo} kHz (${d_lo} ms), ${r_hi} iter/s at ${hi} kHz (${d_hi} ms), ratio $ratio"
        if awk -v r="$ratio" 'BEGIN { exit (r >= 1.3) ? 0 : 1 }'; then
            sub PASS "$p: the clock follows the cap (x$ratio between the floor and the top)"
        else
            sub FAIL "$p: the clock does not move (x$ratio): the cap is not honoured by the hardware, as on 2026-12-25 (CPUFREQ.md)"
        fi
    done
}

# ----------------------------------------------------------- check 9: suspend --
check_suspend() {
    sc=$SELF_DIR/suspend-cycle.sh
    if [ ! -f "$sc" ]; then
        sub SKIP "suspend-cycle.sh is not next to this script (copy the tools directory together)"
        return 0
    fi
    if [ "$SUSPEND" = 1 ]; then
        if [ -n "${SSH_CONNECTION:-}${SSH_TTY:-}" ] && [ "$ALLOW_REMOTE" != 1 ]; then
            sub SKIP "an SSH session cannot be used to test suspend (SUSPEND.md hard rule): run this at the phone's console, or pass --allow-remote while holding it"
            return 0
        fi
        say "  running one real suspend/resume cycle (alarm +${DELAY}s)"
        tmo $((DELAY + 180)) sh "$sc" --yes --delay "$DELAY" >"$WORK/suspend.log" 2>&1
        rc=$?
        v=$(sed -n 's/^verdict  *//p' "$WORK/suspend.log" | tail -n 1)
        say "  suspend-cycle verdict: ${v:-none} (rc=$rc)"
        if grep -q 'PM: suspend entry' "$DMESG" 2>/dev/null; then
            sub PASS "dmesg carries a PM: suspend entry line"
        else
            say "  note: no 'PM: suspend entry' in the current dmesg (it may have wrapped)"
        fi
        case $rc in
            0) sub PASS "verdict ${v:-PASS}: one suspend, one resume, woken by the RTC alarm" ;;
            2) sub FAIL "rc=2: suspend-cycle refused by its preflight, or the kernel did not suspend (verdict ${v:-none}); the preflight block in the log names the reason" ;;
            *) sub FAIL "verdict ${v:-?} (rc=$rc): see the log tail in $LOG" ;;
        esac
        return 0
    fi

    tmo 60 sh "$sc" --dry-run --delay "$DELAY" >"$WORK/suspend-dry.log" 2>&1
    rc=$?
    if [ "$rc" = 0 ]; then
        sub SKIP "not attempted (no --suspend): the preflight is clean, run 'sudo sh tools/suspend-cycle.sh --yes' at the phone's console"
    else
        why=$(grep -E '\[blocked\]' "$WORK/suspend-dry.log" | head -n 2 | tr '\n' ' ')
        sub SKIP "not attempted (no --suspend); the preflight would refuse now: ${why:-see the log}"
    fi
}

# ------------------------------------------------------------- check 10: venus --
check_venus() {
    vp=$SELF_DIR/venus-decode-probe.sh
    if [ ! -f "$vp" ]; then
        sub SKIP "venus-decode-probe.sh is not next to this script"
        return 0
    fi
    say "  running the decode probe (embedded 320x240 clip, ~30 s)"
    tmo 300 sh "$vp" >"$WORK/venus.log" 2>&1
    rc=$?
    res=$(grep '^RESULT ' /tmp/venus-probe-report.txt 2>/dev/null | tail -n 1)
    [ -n "$res" ] || res=$(grep '^RESULT ' "$WORK/venus.log" 2>/dev/null | tail -n 1)
    say "  ${res:-RESULT line missing}"
    case $rc in
        0) sub PASS "${res:-hardware decode}" ;;
        2) sub SKIP "the probe needs root and found no passwordless doas/sudo" ;;
        3) sub FAIL "no venus decoder node: the driver did not bind or the firmware is missing (VENUS-BRINGUP-PLAN.md 6)" ;;
        4) sub FAIL "the decode command failed (rc=4): see /tmp/venus-probe-report.txt" ;;
        5) sub FAIL "the decode returned 0 but no venus interrupt fired: software path, not the hardware decoder" ;;
        *) sub FAIL "the probe exited $rc" ;;
    esac
    if [ -s "$DMESG" ] && grep -qiE 'venus.*(timeout|fault)|iommu.*fault|smmu.*fault' "$DMESG"; then
        sub FAIL "dmesg has a venus/iommu fault: $(grep -iE 'venus.*(timeout|fault)|iommu.*fault|smmu.*fault' "$DMESG" | tail -n 1)"
    fi
}

# ------------------------------------------------------------- check 11: touch --
check_touch() {
    dev=/dev/input/event3
    name=
    if [ ! -e "$dev" ]; then
        for e in /sys/class/input/event*; do
            [ -e "$e/device/name" ] || continue
            if grep -qi 'nt36672a' "$e/device/name" 2>/dev/null; then
                dev=/dev/input/${e##*/}
                break
            fi
        done
    fi
    if [ ! -e "$dev" ]; then
        sub FAIL "no touchscreen input node (neither /dev/input/event3 nor an nt36672a-ts event device)"
        return 0
    fi
    name=$(rd "/sys/class/input/${dev##*/}/device/name")
    sub PASS "touch node $dev (${name:-unknown name})"

    if [ -s "$DMESG" ] && ! grep -qi 'nt36672a' "$DMESG"; then
        sub OPEN "no nt36672a line in dmesg: the digitizer may be bound by another name"
    fi

    say "  TOUCH THE SCREEN NOW: reading $dev for ${TOUCH_WAIT}s"
    bytes=$(tmo "$TOUCH_WAIT" dd if="$dev" bs=16 count=32 2>/dev/null | wc -c)
    bytes=$(printf '%s' "${bytes:-0}" | tr -d ' \t')
    bytes=$(num "${bytes:-0}")
    bytes=${bytes:-0}
    if [ "$bytes" -gt 0 ]; then
        sub PASS "$bytes bytes of input events while the panel was touched"
    else
        sub FAIL "no input events in ${TOUCH_WAIT}s: either nobody touched the panel, or the digitizer delivers nothing (repeat with a finger on the screen)"
    fi
    # the event node must not be left open: dd is bounded and exits on its own
}

# ------------------------------------------------------------- check driver ---
run_check() { # run_check N NAME FUNCTION
    CK_N=$1
    CK_NAME=$2
    CK_FN=$3
    case ",$SKIPLIST," in
        *",$CK_N,"*) verdict "$CK_N" "$CK_NAME" SKIP "skipped by --skip"; return 0 ;;
    esac
    if [ -n "$ONLYLIST" ]; then
        case ",$ONLYLIST," in
            *",$CK_N,"*) : ;;
            *) verdict "$CK_N" "$CK_NAME" SKIP "not selected by --only"; return 0 ;;
        esac
    fi
    AGG=PASS
    NOTE=
    say ""
    say "== $CK_N. $CK_NAME =="
    "$CK_FN"
    verdict "$CK_N" "$CK_NAME" "$AGG" "$NOTE"
}

# ---------------------------------------------------------------- self-test --
selftest() {
    T=${TMPDIR:-/tmp}/pfv-selftest.$$
    trap 'rm -rf "$T"' EXIT INT TERM HUP
    mkdir -p "$T" || { echo "cannot create $T"; return 1; }
    fails=0
    total=0
    p() { total=$((total + 1)); printf 'PASS %s\n' "$*"; }
    f() { total=$((total + 1)); printf 'FAIL %s\n' "$*"; fails=$((fails + 1)); }

    printf '== pcm_stats (sample statistics) ==\n'
    dd if=/dev/zero bs=2 count=1000 of="$T/silence.raw" 2>/dev/null
    i=0
    : >"$T/tone.raw"
    while [ $i -lt 1000 ]; do printf '\210\023' >>"$T/tone.raw"; i=$((i + 1)); done
    : >"$T/two.raw"
    i=0
    while [ $i -lt 500 ]; do printf '\210\023' >>"$T/two.raw"; printf '\170\354' >>"$T/two.raw"; i=$((i + 1)); done

    s=$(pcm_stats "$T/silence.raw")
    case $s in *'samples=1000'*'peak=0'*'distinct=1'*) p "silence: $s" ;; *) f "silence stats: $s" ;; esac
    s=$(pcm_stats "$T/tone.raw")
    case $s in *'samples=1000'*'peak=5000'*'distinct=1'*) p "tone: $s" ;; *) f "tone stats: $s" ;; esac
    s=$(pcm_stats "$T/two.raw")
    case $s in *'distinct=2'*) p "two-valued: $s" ;; *) f "two-valued stats: $s" ;; esac
    s=$(pcm_stats "$T/does-not-exist.raw")
    case $s in *'samples=0'*) p "missing file: $s" ;; *) f "missing file stats: $s" ;; esac

    printf '== stage markers ==\n'
    # the real format, written by stage_mark() in initramfs/0001
    printf '[    0.412345] [pmOS-rd] stage1: log up, cmdline parsed\n[    3.610000] [pmOS-rd] stage1: /boot mounted\n' >"$T/dm-none.txt"
    printf '[    0.412345] [pmOS-rd] stage1: log up, cmdline parsed\n[   12.100000] [pmOS-rd] mount_subpartitions: FAILED after 10s, boot partition wait follows\n' >"$T/dm-failed.txt"
    printf '[    0.412345] [pmOS-rd] stage1: log up, cmdline parsed\n[    3.020000] [pmOS-rd] mount_subpartitions: root+boot found (root=/dev/loop1p2 boot=/dev/loop1p1)\n' >"$T/dm-found.txt"
    # the form an earlier initramfs printed, still parsed
    printf 'wayne: stage: stage1: log up (t=1s)\n' >"$T/dm-legacy.txt"
    [ "$(stage_count "$T/dm-found.txt")" = 2 ] && p "stage_count counts 2" || f "stage_count: $(stage_count "$T/dm-found.txt")"
    [ "$(stage_count "$T/nothing.txt")" = 0 ] && p "stage_count on a missing file is 0" || f "stage_count on a missing file"
    [ "$(stage_count "$T/dm-legacy.txt")" = 1 ] && p "the older 'stage:' form still counts" || f "legacy marker form: $(stage_count "$T/dm-legacy.txt")"
    [ "$(markers_state "$T/dm-found.txt")" = found ] && p "markers_state found" || f "markers_state found: $(markers_state "$T/dm-found.txt")"
    [ "$(markers_state "$T/dm-failed.txt")" = failed ] && p "markers_state failed" || f "markers_state failed"
    [ "$(markers_state "$T/dm-none.txt")" = none ] && p "markers_state none" || f "markers_state none"

    printf '== address normalisation ==\n'
    addr_match '0a:84:40:2d:2b:75' '0A:84:40:2D:2B:75' && p "lower case matches upper case" || f "case-insensitive compare"
    addr_match '0A:84:40:2D:2B:99' '0A:84:40:2D:2B:75' && f "different address matched" || p "different address does not match"
    addr_match '' '0A:84:40:2D:2B:75' && f "empty address matched" || p "empty address does not match"

    printf '== status arithmetic ==\n'
    [ "$(worst PASS OPEN)" = OPEN ] && p "worst(PASS,OPEN)=OPEN" || f "worst(PASS,OPEN)"
    [ "$(worst OPEN FAIL)" = FAIL ] && p "worst(OPEN,FAIL)=FAIL" || f "worst(OPEN,FAIL)"
    [ "$(worst SKIP PASS)" = SKIP ] && p "worst(SKIP,PASS)=SKIP" || f "worst(SKIP,PASS)"
    [ "$(sev FAIL)" = 3 ] && [ "$(sev PASS)" = 0 ] && p "severity order" || f "severity order"

    printf '== exit-code arithmetic ==\n'
    NPASS=0; NFAIL=0; NOPEN=0; NSKIP=0
    RESULTS=$T/results.txt
    : >"$RESULTS"
    for row in 'PASS:0' 'FAIL:1' 'OPEN:1' 'SKIP:1' 'FAIL:2'; do
        st=${row%%:*}
        before=$NFAIL
        AGG=PASS
        sub "$st" "test" >/dev/null
        n=$((before + 1))
        verdict "$n" "synthetic" "$AGG" "self-test" >/dev/null
    done
    [ "$NFAIL" = 2 ] && p "two FAILs counted" || f "NFAIL=$NFAIL"
    [ "$NOPEN" = 1 ] && [ "$NSKIP" = 1 ] && p "one OPEN, one SKIP" || f "NOPEN=$NOPEN NSKIP=$NSKIP"
    grep -q '^CHECK 2 synthetic FAIL self-test$' "$RESULTS" && p "report line format" || f "report line format"
    [ "$(grep -c '^CHECK ' "$RESULTS")" = 5 ] && p "five report lines" || f "report line count"

    rm -rf "$T"
    trap - EXIT INT TERM HUP
    printf '\n%s: %s (%s of %s assertions)\n' "$PROG" \
        "$([ "$fails" -eq 0 ] && echo 'self-test PASS' || echo 'self-test FAIL')" \
        "$((total - fails))" "$total"
    [ "$fails" -eq 0 ] || return 1
    return 0
}

if [ "$MODE" = selftest ]; then
    selftest
    exit $?
fi

# ------------------------------------------------------------------- run ------
if ! mkdir -p "$OUTDIR" 2>/dev/null || [ ! -w "$OUTDIR" ]; then
    OUTDIR=/tmp/post-flash-verify
    mkdir -p "$OUTDIR" 2>/dev/null || { echo "$PROG: cannot create a log directory" >&2; exit 3; }
fi

# one instance at a time. A lock left by a dead pid is not a lock: it is
# removed once, never in a loop.
LOCK=${TMPDIR:-/tmp}/post-flash-verify.lock
if ! mkdir "$LOCK" 2>/dev/null; then
    old=$(rd "$LOCK/pid")
    if [ -n "$old" ] && kill -0 "$old" 2>/dev/null; then
        echo "$PROG: another run (pid $old) holds $LOCK" >&2
        exit 3
    fi
    rm -rf "$LOCK"
    mkdir "$LOCK" 2>/dev/null || { echo "$PROG: cannot take $LOCK" >&2; exit 3; }
fi
printf '%s\n' $$ >"$LOCK/pid"

WORK=${TMPDIR:-/tmp}/post-flash-verify.$$
mkdir -p "$WORK" || { echo "$PROG: cannot create $WORK" >&2; rm -rf "$LOCK"; exit 3; }
DMESG=$WORK/dmesg.txt
CAP=$WORK/cap.raw
RESULTS=$WORK/results.txt
: >"$RESULTS"

finish() {
    [ "$FINISHED" = 1 ] && return 0
    FINISHED=1
    # give the cpufreq caps back, whatever happened
    [ -n "${ORIG_MAX0:-}" ] && cap_write policy0 "$ORIG_MAX0"
    [ -n "${ORIG_MAX1:-}" ] && cap_write policy1 "$ORIG_MAX1"
    rm -rf "$WORK"
    rm -rf "$LOCK"
}

TS=$(date +%Y%m%d-%H%M%S 2>/dev/null || echo run)
LOG=$OUTDIR/post-flash-verify-$TS-$$.log
exec 3>&1
exec >>"$LOG" 2>&1
LOGOPEN=1
trap finish EXIT INT TERM HUP

cmd=$(rd /proc/cmdline)
if [ -n "$DMESG_FILE" ]; then
    cat "$DMESG_FILE" >"$DMESG" 2>/dev/null || :
else
    dmesg 2>/dev/null >"$DMESG" || true
fi

say "$PROG: $(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null) on $(uname -n 2>/dev/null) $(uname -r)"
say "$PROG: kernel $(uname -r 2>/dev/null); uid $(id -u); suspend=${SUSPEND} strict=${STRICT}"
say "$PROG: log $LOG"

run_check 1 boot check_boot
run_check 2 mounts check_mounts
run_check 3 audio check_audio
run_check 4 capture check_capture
run_check 5 mic check_mic
run_check 6 modem check_modem
run_check 7 bt check_bt
run_check 8 cpufreq check_cpufreq
run_check 9 suspend check_suspend
run_check 10 venus check_venus
run_check 11 touch check_touch

EXIT=$NFAIL
[ "$STRICT" = 1 ] && EXIT=$((NFAIL + NOPEN))
[ "$EXIT" -gt 250 ] && EXIT=250

{
    printf '# post-flash-verify report\n'
    printf 'date: %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null)"
    printf 'kernel: %s\n' "$(uname -r 2>/dev/null)"
    printf 'host: %s\n' "$(uname -n 2>/dev/null)"
    printf 'cmdline: %s\n' "${cmd:-}"
    printf 'log: %s\n' "$LOG"
    printf 'strict: %s  suspend: %s\n' "$STRICT" "$SUSPEND"
    printf '\n'
    cat "$RESULTS"
    printf '\n'
    printf 'RESULT checks=%s pass=%s open=%s skip=%s fail=%s exit=%s\n' \
        "$NCHECK" "$NPASS" "$NOPEN" "$NSKIP" "$NFAIL" "$EXIT"
} >"$REPORT" 2>/dev/null || say "$PROG: WARNING: could not write $REPORT"

say ""
say "================ RESULT ================"
say "  #    check     verdict"
while read -r tag cn cname cst cdetail; do
    [ "$tag" = CHECK ] || continue
    say "$(printf '  %-4s %-9s %-5s %s' "$cn" "$cname" "$cst" "$cdetail")"
done <"$RESULTS"
say "checks $NCHECK  pass $NPASS  open $NOPEN  skip $NSKIP  fail $NFAIL"
say "exit $EXIT  (0 = every selected check passed; OPEN counts only with --strict)"
say "report $REPORT"
say "log    $LOG"
say "========================================"
if [ "$NFAIL" -gt 0 ]; then
    say "$PROG: $NFAIL failed check(s). Read each one against research/POST-FLASH-VERIFY.md before changing anything."
else
    say "$PROG: no failed check. OPEN and SKIP lines are still findings - read them."
fi

finish
trap - EXIT INT TERM HUP
exit "$EXIT"
