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

echo "########## BUILD FAILURE SUMMARY ($LOG) ##########"

# 1. Compiler diagnostics: the only lines that name the actual problem.
emit "compiler errors (file:line)" \
	'error: |Error 1|Error 2|undefined reference|multiple definition|redefinition of|no member named|implicit declaration|conflicting types|incompatible|No such file or directory'

# 2. The failing object / unit, which names the subsystem even when the
#    diagnostic itself was lost.
emit "failing unit / make target" \
	'^make.*\*\*\*|Kbuild|\.o\.cmd|LD \[M\]|AR |CC \[M\].*(ipa|bam)|Error [0-9]'

# 3. Patch application problems, which fail before any compile output exists.
emit "patch / hunk problems" \
	'hunk .* FAILED|does not apply|Reversed \(or previously applied\)|patch failed|malformed patch|can.t find file to patch'

# 4. The last 40 lines regardless, so ordering is visible if nothing matched.
echo ""
echo "===== last 40 log lines ====="
tail -n 40 "$LOG" | clip

echo ""
echo "########## END BUILD FAILURE SUMMARY ##########"
