#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Install the Lumia 830 cameras on Cheip OS. Undo: /usr/local/lib/lumia-cam/undo.sh
D=/usr/local/lib/lumia-cam; I=/etc/init.d/lumia-cam; E=/var/lib/cheip/shell.env
P=$(dirname "$(readlink -f "$0")"); PROC=${PROC:-/proc}
stop() { echo "STOPPED, nothing changed: $*"; exit 1; }
back() { trap - EXIT; echo "FAILED at: $1. Taking it out again."; sh "$P/files/undo.sh"; exit 1; }
main() {
	[ "$(id -u)" = 0 ] || stop "run as root"
	[ "$(uname -r)" = 6.16.12 ] || stop "made for kernel 6.16.12, this is $(uname -r)"
	tr '\0' '\n' < $PROC/device-tree/compatible 2>/dev/null | grep -qx 'microsoft,tesla' || stop "this is not a Lumia 830"
	[ -e $PROC/device-tree/soc/camss@fda00000 ] || stop "the device tree has no camera (kernel patch 0019)"
	(cd "$P/files" && sha256sum -c ../SUMS >/dev/null 2>&1) || stop "the package is damaged"
	for c in python3 rc-update rc-service supervise-daemon awk insmod; do command -v $c >/dev/null || stop "missing: $c"; done
	[ -x "$P/files/bin/media-ctl" ] || command -v media-ctl >/dev/null || stop "missing: media-ctl (package v4l-utils)"
	[ "$(df -m /usr/local | awk 'END { print $(NF-2) }')" -ge 20 ] || stop "less than 20 MB free"
	for i in $I $I-early $I-front; do [ -e $i ] && ! grep -q '^# lumia-cam:' $i && stop "$i belongs to something else"; done
	[ -e $D ] && ! [ -e $D/undo.sh ] && ! [ -e $D/SUMS ] && stop "$D belongs to something else"
	# an older version, or half of one: out first
	if [ -e $D ] || [ -e $D.new ] || [ -e $I ] || [ -e $I-early ] || [ -e $I-front ]; then sh "$P/files/undo.sh" >/dev/null || stop "could not remove the older version"; fi
	[ -e $E ] && grep -q 'CHEIP_CAMERA_DEV=' $E && stop "$E already names a camera"

	trap 'back "an interruption"' EXIT INT TERM HUP
	mkdir -p $D.new && cp -R "$P/files/." $D.new/ && cp "$P/SUMS" $D.new/ || back "copying"
	[ -e $E ] && { : > $D.new/had-shell-env || back "copying"; }
	(cd $D.new && sha256sum -c SUMS >/dev/null 2>&1) || back "checking the copy"
	chown -R root:root $D.new && chmod -R u=rwX,go=rX $D.new && chmod 755 $D.new/lumia-cam $D.new/lumia-cam-early $D.new/lumia-camd $D.new/lumia-camd-front $D.new/lens.py $D.new/lumia-cam-import $D.new/undo.sh || back "permissions"
	[ ! -d $D.new/bin ] || chmod 755 $D.new/bin/* || back "permissions"
	sync; mv $D.new $D || back "moving into place"

	n=; [ -s $E ] && [ -n "$(tail -c 1 $E)" ] && n=" no-newline"
	if [ -e $E ]; then cp -p $E $E.lumia-tmp || back "settings"; else : > $E.lumia-tmp && chmod 644 $E.lumia-tmp || back "settings"; fi
	{ [ -z "$n" ] || echo; echo "# lumia-cam begin$n"; echo "export CHEIP_CAMERA_DEV=/dev/video10"; echo "export CHEIP_CAMERA_ROTATE=0"; echo "export CHEIP_CAMERA_SIZE=1440x1920"; echo "export CHEIP_CAMERA_FRONT_DEV=/dev/video11"; echo "export CHEIP_CAMERA_FRONT_SIZE=720x960"; echo "export CHEIP_CAMERA_FRONT_ROTATE=0"; echo "export CHEIP_CAMERA_FRONT_MIRROR=1"; echo "# lumia-cam end"; } >> $E.lumia-tmp && sh -n $E.lumia-tmp && mv $E.lumia-tmp $E || back "settings"

	for s in lumia-cam-early lumia-cam lumia-cam-front; do
		i=/etc/init.d/$s
		cp $D/$s.initd $i.lumia-tmp && chmod 755 $i.lumia-tmp && mv $i.lumia-tmp $i || back "service"
		rc-update add $s default >/dev/null 2>&1 && [ -L /etc/runlevels/default/$s ] || back "start-up list"
	done
	sync; trap - EXIT INT TERM HUP
	echo "INSTALLED (starts with the next restart)"
}
main "$@"
