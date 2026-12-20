#!/bin/sh
# Print the part of a pmbootstrap build log that actually explains a failure.
#
# Why this exists: GitHub truncates a job log at ~100 KB and keeps the HEAD,
# so on a long kernel build the compiler error scrolls out of view and all that
# survives is "ERROR: linux-xiaomi-wayne: build failed". Reading such a run is
# guesswork (it cost two blind IPA2 retries). This prints a bounded, targeted
# window instead of `tail -n 150`: the compiler diagnostics, the failing
# translation unit, and the immediate context, with hard caps so the output can
# never itself blow the truncation limit.
#
#   show-build-error.sh <logfile> [context_lines]
set -u

LOG="${1:-}"
CTX="${2:-6}"
[ -n "$LOG" ] && [ -f "$LOG" ] || { echo "show-build-error: no log at '$LOG'"; exit 0; }

# Hard caps: at most 120 diagnostic lines, each clipped to 400 chars.
MAX=120
clip() { cut -c1-400; }

emit() { # emit <title> <grep-args...>
	title="$1"; shift
	echo ""
	echo "===== $title ====="
	# shellcheck disable=SC2086
	grep -n -i -E "$@" "$LOG" 2>/dev/null | head -n "$MAX" | clip
}

# Same, but with the surrounding lines: a one-line diagnostic like
# "bitfield.h:221: error: bad bitfield mask" is useless without the
# "In file included from ... / file.c:123:" line that names the real source.
emit_ctx() { # emit_ctx <title> <before> <after> <grep-args...>
	title="$1"; before="$2"; after="$3"; shift 3
	echo ""
	echo "===== $title ====="
	# shellcheck disable=SC2086
	grep -n -i -B"$before" -A"$after" -E "$@" "$LOG" 2>/dev/null | head -n "$MAX" | clip
}

echo "########## BUILD FAILURE SUMMARY ($LOG) ##########"

# 1. Compiler diagnostics, WITH the surrounding lines: the "In file included
#    from <real file>:<line>" line directly above a diagnostic is what names the
#    actual source, and it is the line a bare match throws away.
emit_ctx "compiler errors (file:line, with context)" 12 2 \
	'error: |undefined reference|multiple definition|redefinition of|no member named|implicit declaration|conflicting types|bad bitfield|No such file or directory'

# 2. The failing object / unit, which names the subsystem even when the
#    diagnostic itself was lost.
emit "failing unit / make target" \
	'^make.*\*\*\*|Kbuild|\.o\.cmd|LD \[M\]|AR |CC \[M\].*(ipa|bam)|Error [0-9]'

# 3. Patch application problems, which fail before any compile output exists.
emit "patch / hunk problems" \
	'hunk .* FAILED|does not apply|Reversed \(or previously applied\)|patch failed|malformed patch|can.t find file to patch'

# 4. The context right before the FIRST make error: whatever the failing rule
#    printed (a linker error, an assembler error, a missing tool) sits directly
#    above the first "Error N" line, even when no pattern in section 1 matches.
FIRST_ERR=$(grep -n -m1 -E 'Error [0-9]' "$LOG" 2>/dev/null | cut -d: -f1)
if [ -n "${FIRST_ERR:-}" ]; then
	echo ""
	echo "===== 40 lines before the first make error (log line $FIRST_ERR) ====="
	START=$(( FIRST_ERR > 40 ? FIRST_ERR - 40 : 1 ))
	sed -n "${START},${FIRST_ERR}p" "$LOG" | clip
fi

# 5. The last 40 lines regardless, so ordering is visible if nothing matched.
echo ""
echo "===== last 40 log lines ====="
tail -n 40 "$LOG" | clip

echo ""
echo "########## END BUILD FAILURE SUMMARY ##########"
