#!/bin/sh
set -eu
PMA="$1"
# Find the exact soc-qcom package directory (provides soc-qcom-modem-openrc)
MODEM_DIR=$(find "$PMA" -maxdepth 4 -type d -name "soc-qcom" | head -n 1 || true)
if [ -n "$MODEM_DIR" ] && [ -f "$MODEM_DIR/APKBUILD" ]; then
	echo "Patching $MODEM_DIR"
	ls -la "$MODEM_DIR"
	for f in "$MODEM_DIR"/*.post-install "$MODEM_DIR"/*.post-upgrade; do
		[ -f "$f" ] || continue
		# Skip symlinks (patching target covers both)
		[ -L "$f" ] && continue
		echo "--- before $f ---"
		cat "$f"
		sed -i 's/^\([[:space:]]*rc-update .*\)$/\1 || true/' "$f"
		sed -i 's/^set -e/# set -e/' "$f"
		printf '\nexit 0\n' >> "$f"
		echo "--- after $f ---"
		cat "$f"
	done
	sed -i 's/^pkgrel=.*/pkgrel=99/' "$MODEM_DIR/APKBUILD"
	echo "Bumped pkgrel in $MODEM_DIR/APKBUILD"
else
	echo "WARNING: soc-qcom directory not found in $PMA"
fi
