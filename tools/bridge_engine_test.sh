#!/bin/sh
# Inside alpine:edge (bridge-engine.yml): the engine just built (/out/<arch>)
# opens free apps from F-Droid the way the shell does (bridge.rs, ctl_wl.rs
# spawn_app), then taps go over the screen. OPEN = still there after all of
# them, TAP = opened but closed by a tap, SHUT = no window. Arguments: other
# packages
set -eu
[ $# -gt 0 ] || set -- org.happysanta.gd org.schabi.newpipe com.uberspot.a2048 jwtc.android.chess \
	com.simplemobiletools.calculator org.scoutant.blokish org.secuso.privacyfriendlydicer \
	org.billthefarmer.editor org.billthefarmer.tuner com.xmission.trevin.android.todo org.fdroid.fdroid \
	com.aurora.store org.tasks net.gsantner.markor de.danoeh.antennapod org.videolan.vlc \
	com.fsck.k9 app.comaps.fdroid
A=$(apk --print-arch)
case $A in aarch64) ABI=arm64-v8a ;; armv7) ABI=armeabi-v7a ;; *) ABI=$A ;; esac
M=https://dl-cdn.alpinelinux.org/alpine/edge
printf '%s\n' "$M/main" "$M/community" "@t $M/testing" > /etc/apk/repositories
apk update -q
apk add -q bash bubblewrap sway grim jq curl dbus font-dejavu mesa-dri-gallium mesa-egl mesa-gles adwaita-icon-theme procps imagemagick imagemagick-jpeg unzip wlrctl@t
# --allow-untrusted: files built a minute ago on this very machine, with a
# throwaway key. Phones get them signed with the Cheip OS key
apk add --allow-untrusted /out/$A/*.apk | tail -n 1
E=/usr/bin/android-translation-layer; test -x $E
adduser -D cheip
for p in "$@"; do
	J=$(curl -fsS "https://f-droid.org/api/v1/packages/$p") || { echo "NONE $p: not on F-Droid"; continue; }
	mkdir -p /tmp/dl/$p; got=
	for v in $(echo "$J" | jq -r '.suggestedVersionCode, (.packages[].versionCode)' | awk '!s[$0]++' | head -n 6); do
		curl -fsSL "https://f-droid.org/repo/${p}_$v.apk" -o /tmp/dl/$p/app.apk || continue
		l=$(unzip -Z1 /tmp/dl/$p/app.apk 'lib/*' 2>/dev/null | cut -d/ -f2 | sort -u)
		[ -z "$l" ] || echo "$l" | grep -qx "$ABI" || continue
		got=1; break
	done
	[ -n "$got" ] || { echo "NONE $p: nothing for $ABI"; continue; }
	su cheip -c "mkdir -p ~/bridge/$p ~/own/$p/.local/share"
	mv /tmp/dl/$p/app.apk /home/cheip/bridge/$p/app.apk; chmod 644 /home/cheip/bridge/$p/app.apk
done
cat > /home/cheip/run.sh <<'R'
#!/bin/bash
E=/usr/bin/android-translation-layer
export XDG_RUNTIME_DIR=/tmp/run WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1
mkdir -p $XDG_RUNTIME_DIR; chmod 700 $XDG_RUNTIME_DIR
printf 'output HEADLESS-1 resolution 720x1280 scale 2\nxwayland disable\ndefault_border none\n' > ~/sway.conf
sway -c ~/sway.conf > /tmp/sway.log 2>&1 &
sleep 3
export WAYLAND_DISPLAY=$(cd $XDG_RUNTIME_DIR && ls -d wayland-? | head -n 1) SWAYSOCK=$(ls $XDG_RUNTIME_DIR/sway-ipc.* | head -n 1)
export GDK_BACKEND=wayland GTK_A11Y=none NO_AT_BRIDGE=1 ATL_DISABLE_WINDOW_DECORATIONS=0 GSK_RENDERER=cairo
ids() { swaymsg -t get_tree | jq -r '.. | .app_id? // empty'; }
now() { cut -d' ' -f1 /proc/uptime | tr -d .; }
box() { local pkg=$1; shift; exec bwrap --die-with-parent --dev-bind / / --bind ~/own/$pkg ~ --ro-bind ~/bridge/$pkg ~/bridge/$pkg -- "$@"; }
for d in ~/bridge/*/; do
	pkg=$(basename $d); s=$(now)
	(box $pkg timeout 400 $E --compile-only ~/bridge/$pkg/app.apk) > /tmp/$pkg.compile.log 2>&1
	c=$(( ($(now) - s) / 100 )); s=$(now)
	(box $pkg $E ~/bridge/$pkg/app.apk -w 360 -h 640) > /tmp/$pkg.log 2>&1 &
	p=$!; t=-
	for i in $(seq 360); do
		[ -n "$(ids)" ] && { t=$(( ($(now) - s) / 10 )); break; }
		kill -0 $p 2>/dev/null || break
		sleep 0.25
	done
	sleep 12
	id=$(ids | head -n 1)
	why() { grep -m1 -oE '(NoSuchMethodError|NoClassDefFoundError|NoSuchFieldError|UnsatisfiedLinkError|AbstractMethodError|[A-Za-z]*Exception: |cannot locate|not linked)[^,]{0,150}' /tmp/$pkg.log || tail -n 1 /tmp/$pkg.log | cut -c1-160; }
	if [ -z "$id" ] || ! kill -0 $p 2>/dev/null; then
		echo "SHUT $pkg: prepared in $c s; $(why)"
	else
		pss=$(for a in $(pgrep -f "translation-layer /home"); do awk '/^Pss:/ {print $2}' /proc/$a/smaps_rollup 2>/dev/null; done | sort -n | tail -n 1)
		grim /tmp/$pkg.png
		at=
		for xy in "180 600" "180 560" "300 600" "180 480" "330 70" "30 70" "180 320" "90 320" "270 320" "180 200" "330 600" "60 600"; do
			set -- $xy
			wlrctl pointer move -2000 -2000; wlrctl pointer move $1 $2; wlrctl pointer click left; sleep 1.2
			[ -n "$(ids)" ] && kill -0 $p 2>/dev/null || { at="$xy"; break; }
		done
		if [ -n "$at" ]; then echo "TAP  $pkg: '$id' in $t/10 s, $((${pss:-0} / 1024)) MB, closed at $at; $(why)"
		else echo "OPEN $pkg: '$id' in $t/10 s (prepared in $c s), $((${pss:-0} / 1024)) MB"; grim /tmp/$pkg-after.png; fi
	fi
	pkill -f 'translation-layer /home'; kill $p 2>/dev/null; sleep 1.5
done
du -sh ~/own/* | sort -h | tail -n 6
R
chmod +x /home/cheip/run.sh; chown -R cheip:cheip /home/cheip
su cheip -c 'dbus-run-session ~/run.sh' 2>&1 | tee /out/result.txt || true
for f in /tmp/*.png; do [ -s "$f" ] || continue; echo "PIC $(basename $f .png) $(magick $f -resize 240x -quality 50 jpg:- | base64 -w 0)"; done
for p in $(grep -E "^(SHUT|TAP)" /out/result.txt | awk '{print $2}' | tr -d :); do echo "== $p"; grep -vE "Gtk-WARNING|^$" /tmp/$p.log | grep -nE "Error|Exception|Caused|cannot|abort|signal|at (android|androidx|org|com)\." | head -n 14 | cut -c1-220; done
grep -q "^OPEN" /out/result.txt
