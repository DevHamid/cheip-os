#!/bin/sh
# Print the part of pmbootstrap's log.txt that shows what actually failed.
#
#   show-build-error.sh <log.txt>
#
# A failed package build ends with "Couldn't build <arch>/<pkg>.apk!" but the
# reason is a few hundred lines up: the 150-line tail the workflows used before
# is mostly apk "Installing ..." noise. This prints the 60 lines before the
# last abuild error line. Exit 1 when nothing matched, so callers can fall
# back to their own tail:
#   sh tools/show-build-error.sh "$WORK/log.txt" || tail -n 150 "$WORK/log.txt"
set -eu
L="$1"
[ -f "$L" ] || exit 1
awk '
	/^>>> ERROR|^ERROR: |^>>> [a-zA-Z0-9_.-]+: (unpack|build|package|check).* failed|^>>> ERROR:/ { last = NR }
	{ line[NR] = $0 }
	END {
		if (!last) exit 1
		start = last - 60
		if (start < 1) start = 1
		for (i = start; i <= last + 1 && i <= NR; i++) print line[i]
	}
' "$L"
