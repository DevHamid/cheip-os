#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Take the Lumia 830 cameras out again. Safe to run twice, or after a half-finished install.
D=/usr/local/lib/lumia-cam; I=/etc/init.d/lumia-cam; E=/var/lib/cheip/shell.env
main() {
	[ "$(id -u)" = 0 ] || { echo "run as root"; exit 1; }
	bad=0
	for s in lumia-cam-front lumia-cam lumia-cam-early; do
		i=/etc/init.d/$s
		if [ -e $i ] && grep -q '^# lumia-cam:' $i; then
			rc-service $s stop >/dev/null 2>&1
			rc-update del $s default >/dev/null 2>&1
			rm -f $i
		fi
		[ -L /etc/runlevels/default/$s ] && ! [ -e $i ] && rm -f /etc/runlevels/default/$s
		rm -f $i.lumia-tmp
	done
	if [ -e $E ] && grep -q '^# lumia-cam begin' $E; then
		cp -p $E $E.lumia-tmp && awk '
			/^# lumia-cam begin/ { skip = 1; if ($0 ~ /no-newline/) nonl = 1; next }
			/^# lumia-cam end/   { skip = 0; next }
			!skip { if (have) print last; last = $0; have = 1 }
			END { if (have) printf "%s%s", last, nonl ? "" : "\n" }' $E > $E.lumia-tmp && mv $E.lumia-tmp $E || bad=1
		# the file did not exist before
		[ -e $E ] && ! [ -s $E ] && ! [ -e $D/had-shell-env ] && rm -f $E
	fi
	rm -f $E.lumia-tmp /var/log/lumia-cam.log /var/log/lumia-cam-front.log
	rm -rf $D $D.new
	# what lumia-cam-import copied out of Windows; Windows itself is never changed
	rm -rf /var/lib/lumia-cam; rm -f /lib/firmware/lumia830/front.bin; rmdir /lib/firmware/lumia830 2>/dev/null
	sync
	for f in $D $D.new $I $I-early $I-front /etc/runlevels/default/lumia-cam /etc/runlevels/default/lumia-cam-early /etc/runlevels/default/lumia-cam-front; do [ -e $f ] || [ -L $f ] && { echo "still there: $f"; bad=1; }; done
	grep -qs '^# lumia-cam' $E && { echo "still in $E"; bad=1; }
	[ $bad = 0 ] && echo "REMOVED (restart the phone to unload the drivers)" || echo "NOT FULLY REMOVED"
	exit $bad
}
main "$@"
