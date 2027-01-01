#!/bin/sh
# Inside alpine:edge (bridge-engine.yml): the engine just built (/out/<arch>)
# opens free apps from F-Droid the way the shell does (bridge.rs, ctl_wl.rs
# spawn_app), then taps go over the screen. OPEN = still there after all of
# them, TAP = opened but closed by a tap, SHUT = no window. Arguments: other
# packages
set -eu
if [ $# = 0 ]; then
	# the Store's own list, then some more
	set -- $(sed -n 's/^    ("\([a-zA-Z0-9_.]*\)", .*/\1/p' /src/scripts/store-catalog.py) jwtc.android.chess \
		org.scoutant.blokish org.secuso.privacyfriendlydicer org.billthefarmer.editor org.billthefarmer.tuner \
		com.xmission.trevin.android.todo net.gsantner.markor app.comaps.fdroid org.fossify.calculator org.fossify.notes \
		com.ichi2.anki org.mozilla.fennec_fdroid com.junkfood.seal me.zhanghai.android.files
fi
A=$(apk --print-arch)
case $A in aarch64) ABI=arm64-v8a ;; armv7) ABI=armeabi-v7a ;; *) ABI=$A ;; esac
M=https://dl-cdn.alpinelinux.org/alpine/edge
printf '%s\n' "$M/main" "$M/community" > /etc/apk/repositories
apk update -q
apk add -q bash bubblewrap sway grim jq curl dbus font-dejavu mesa-dri-gallium mesa-egl mesa-gles adwaita-icon-theme procps imagemagick imagemagick-jpeg unzip build-base pkgconf wayland-dev libxkbcommon-dev linux-headers
# --allow-untrusted: files built a minute ago on this very machine, with a
# throwaway key. Phones get them signed with the Cheip OS key
apk add --allow-untrusted /out/$A/*.apk | tail -n 1
E=/usr/bin/android-translation-layer; test -x $E
# one pointer that stays for the whole run (the engine's own tool): wlrctl
# makes a new one each time and GTK never saw the clicks
mkdir -p /tmp/wp && for x in wlr-virtual-pointer-unstable-v1 virtual-keyboard-unstable-v1; do
	wayland-scanner client-header /src/tools/bridge/$x.xml /tmp/wp/$x-client-protocol.h
	wayland-scanner private-code /src/tools/bridge/$x.xml /tmp/wp/$x-protocol.c
done
cc -O2 -I/tmp/wp -o /usr/bin/wl-pointer /src/tools/bridge/wl-pointer.c /tmp/wp/*.c $(pkg-config --cflags --libs wayland-client xkbcommon)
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
# WhatsApp from its own site, the way ctl_store.rs finds it. Not kept anywhere
U=
for ua in 'Mozilla/5.0 (compatible)' curl/8; do
	[ -z "${NO_RUN:-}" ] || break
	curl -sSL -A "$ua" -o /tmp/wa.html -w "whatsapp.com: %{http_code}, %{size_download} bytes\n" 'https://www.whatsapp.com/android/?lang=en' || true
	U=$(sed 's/&amp;/\&/g; s#\\/#/#g; s/\\u0026/\&/g' /tmp/wa.html | tr "\"'" '\n\n' | grep -m1 -E '^https://[a-z0-9.-]+\.(whatsapp\.net|whatsapp\.com|fbcdn\.net)/[^?]*\.apk(\?|$)' || true)
	[ -z "$U" ] || break
done
if [ -n "$U" ]; then
	su cheip -c "mkdir -p ~/bridge/com.whatsapp ~/own/com.whatsapp/.local/share"
	curl -fsSL "$U" -o /home/cheip/bridge/com.whatsapp/app.apk && ls -la /home/cheip/bridge/com.whatsapp/ || rm -rf /home/cheip/bridge/com.whatsapp
else
	echo "NONE com.whatsapp: no link in its page"
fi
# bridge_phone_test.sh: only the apps and the engine, they open elsewhere
[ -z "${NO_RUN:-}" ] || exit 0
cat > /home/cheip/run.sh <<'R'
#!/bin/bash
E=/usr/bin/android-translation-layer
export XDG_RUNTIME_DIR=/tmp/run WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1
mkdir -p $XDG_RUNTIME_DIR; chmod 700 $XDG_RUNTIME_DIR
printf 'output HEADLESS-1 resolution 720x1280 scale 2\nxwayland disable\ndefault_border none\n' > ~/sway.conf
sway -c ~/sway.conf > /tmp/sway.log 2>&1 &
sleep 3
export WAYLAND_DISPLAY=$(cd $XDG_RUNTIME_DIR && ls -d wayland-? | head -n 1) SWAYSOCK=$(ls $XDG_RUNTIME_DIR/sway-ipc.* | head -n 1)
export GDK_BACKEND=wayland GTK_A11Y=none NO_AT_BRIDGE=1 ATL_DISABLE_WINDOW_DECORATIONS=1 ATL_NAVIGATION=buttons GSK_RENDERER=cairo
ids() { swaymsg -t get_tree | jq -r '.. | .app_id? // empty'; }
now() { cut -d' ' -f1 /proc/uptime | tr -d .; }
box() { local pkg=$1; shift; exec bwrap --die-with-parent --dev-bind / / --bind ~/own/$pkg ~ --ro-bind ~/bridge/$pkg ~/bridge/$pkg -- "$@"; }
# a window may be between two screens, and some apps start themselves again
alive() { for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16; do [ -n "$(ids)" ] && return 0; sleep 0.5; done; return 1; }
for d in ~/bridge/*/; do
	pkg=$(basename $d); s=$(now)
	(box $pkg timeout 400 $E --compile-only ~/bridge/$pkg/app.apk) > /tmp/$pkg.compile.log 2>&1
	c=$(( ($(now) - s) / 100 )); s=$(now)
	(set +e; (box $pkg $E ~/bridge/$pkg/app.apk -w 360 -h 640); echo "ended with code $?") > /tmp/$pkg.log 2>&1 &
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
		pss=$(ps -o rss= -C android-translation-layer -C main-thread 2>/dev/null | sort -n | tail -n 1); [ -n "$pss" ] || pss=$(for a in $(pgrep -f "translation-layer /home"); do awk '/^VmRSS:/ {print $2}' /proc/$a/status 2>/dev/null; done | sort -n | tail -n 1)
		grim /tmp/$pkg.png
		at=
		for xy in "180 600" "180 560" "300 600" "180 480" "330 70" "30 70" "180 320" "90 320" "270 320" "180 200" "330 600" "60 600"; do
			set -- $xy
			wl-pointer -s 360x640 tap $1 $2 wait 900
			alive || { at="$xy"; break; }
		done
		[ -n "$at" ] || { grim /tmp/$pkg-after.png; wl-pointer -s 360x640 swipe 180 500 180 200 300 wait 500; alive || at="a swipe"; wl-pointer -s 360x640 key Escape wait 1000 2>/dev/null; [ -n "$(ids)" ] && back= || back=", Back leaves it"; }
		if [ -n "$at" ]; then echo "TAP  $pkg: '$id' in $t/10 s, $((${pss:-0} / 1024)) MB, closed at $at; $(why)"
		else echo "OPEN $pkg: '$id' in $t/10 s (prepared in $c s), $((${pss:-0} / 1024)) MB$back"; fi
	fi
	pkill -f 'translation-layer /home'; kill $p 2>/dev/null; sleep 1.5
	# nothing opens: no need to wait for the others
	tried=$((${tried:-0} + 1)); [ -z "$id" ] && shut=$((${shut:-0} + 1)); [ $tried != 6 ] || [ ${shut:-0} != 6 ] || break
done
du -sh ~/own/* | sort -h | tail -n 6
R
chmod +x /home/cheip/run.sh; chown -R cheip:cheip /home/cheip
su cheip -c 'dbus-run-session ~/run.sh' 2>&1 | tee /out/result.txt || true
for f in /tmp/*.png; do [ -s "$f" ] || continue; echo "PIC $(basename $f .png) $(magick $f -resize 240x -quality 50 jpg:- | base64 -w 0)"; done
for p in $(grep -E "^(SHUT|TAP)" /out/result.txt | awk '{print $2}' | tr -d :); do echo "== $p"; grep -vE "Gtk-WARNING|^$" /tmp/$p.log | grep -nE "Error|Exception|Caused|cannot|abort|signal|at (android|androidx|org|com)\." | grep -v "WindowInsets\|AsynchronousClose" | head -n 12 | cut -c1-200; grep -n -B30 -m1 "Fatal signal" /tmp/$p.log | cut -c1-200; grep -A60 "Fatal signal" /tmp/$p.log | grep -vE "^     ?x[0-9]|pstate" | head -n 40 | cut -c1-200; echo "-- its last words"; grep -vE "Gtk-WARNING|^$" /tmp/$p.log | tail -n 12 | cut -c1-200; done
# what the apps' own libraries ask for and nobody has
for l in $(apk info -qL $(apk info | grep -E "^(android-translation-layer|bionic_translation|art_standalone|libopensles-standalone|mesa-gles|mesa-egl|musl|zlib|libvulkan|vulkan-loader)$") | grep "\.so"); do nm -D --defined-only /$l 2>/dev/null | awk '{print $NF}'; done | sed 's/@.*//; s/^bionic_//' | sort -u > /tmp/have
for d in /home/cheip/bridge/*/; do
	p=$(basename $d); mkdir -p /tmp/so; (cd /tmp/so && unzip -qoj $d/app.apk "lib/$ABI/*" 2>/dev/null || true); find /home/cheip/own/$p -name '*.so' -size +1k -exec cp -n {} /tmp/so/ \; 2>/dev/null || true
	nm -D --defined-only /tmp/so/* 2>/dev/null | awk 'NF==3{print $3}' | sed 's/@.*//' | sort -u | cat - /tmp/have | sort -u > /tmp/all
	m=$(nm -D --undefined-only /tmp/so/* 2>/dev/null | awk '$1=="U"{print $2}' | sed 's/@.*//' | sort -u | comm -23 - /tmp/all | tr '\n' ' ')
	[ -z "$m" ] || echo "MISS $p: $m" | cut -c1-1500
	w=$(nm -D --undefined-only /tmp/so/* 2>/dev/null | awk '$1=="w"{print $2}' | sed 's/@.*//' | sort -u | comm -23 - /tmp/all | tr '\n' ' ')
	[ -z "$w" ] || echo "WEAK $p: $w" | cut -c1-700
	rm -rf /tmp/so
done
# an engine that opens less than half of them is not one for phones
n=$(grep -c "^OPEN" /out/result.txt); echo "$n open"; [ $n -ge 15 ]
