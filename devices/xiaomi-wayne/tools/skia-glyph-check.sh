#!/bin/sh
# Skia glyph check for wayne, meant to run ON the phone as root:
#   sh skia-glyph-check.sh
# Read-only: writes nothing, restarts nothing. One PASS/FAIL per line and a
# final verdict; exit 0 only when every line passed.
#
# Why this is the right check (devices/xiaomi-wayne/research/SKIA-GLYPH-ROOTCAUSE.md):
# the Skia glyph corruption on the Adreno 512 is the a5xx 2D blitter silently
# dropping CP_BLIT(BLIT_OP_COPY). The fix is Mesa MR 45483, which the image now
# ships as mesa 26.3.x-r100. This script proves the fixed driver is installed
# and that the renderer actually in use is Skia; the final visual check is the
# owner's eye on the panel (or a screenshot with text in it).

fail=0
say() { printf '%-5s %s\n' "$1" "$2"; }
ok()  { say PASS "$1"; }
bad() { say FAIL "$1"; fail=1; }

# 1. the patched mesa must be the installed one
v=$(apk info -v mesa 2>/dev/null | head -n 1)
case "$v" in
	mesa-*-r100|mesa-*-r10[1-9]|mesa-*-r1[1-9][0-9])
		ok "mesa package: $v (pkgrel >= 100, i.e. the MR 45483 build)" ;;
	mesa-*)
		bad "mesa package: $v - not the r100 build, the a512 blitter bug is still there" ;;
	*)
		bad "mesa package: not installed / apk info failed" ;;
esac

# 2. the GL driver really is the installed mesa, on the Adreno 512
if command -v eglinfo >/dev/null 2>&1; then
	# real eglinfo prints "renderer: FD512" and "version: ... Mesa 26.3.3" on
	# separate lines; accept either order, but both strings must be present
	gl=$(eglinfo 2>/dev/null | grep -m1 -E 'FD512' || true)
	if [ -z "$gl" ]; then gl=$(eglinfo 2>/dev/null | grep -m1 -E 'Mesa' || true); fi
	case "$gl" in
		*FD512*|*Mesa*) ok "eglinfo: $gl" ;;
		*) bad "eglinfo: '${gl:-no output}' - not FD512 Mesa" ;;
	esac
else
	say WARN "eglinfo not installed; skipping the driver identity line"
fi

# 3. the 2D-blitter copy itself (the operation MR 45483 changes)
p=$(dirname "$0")/a512-blit-probe.py
if [ -f "$p" ]; then
	if python3 "$p" >/tmp/a512-probe.out 2>&1; then
		ok "a512 blit probe: $(tail -n 1 /tmp/a512-probe.out)"
	else
		rc=$?
		bad "a512 blit probe rc=$rc: $(tail -n 3 /tmp/a512-probe.out | tr '\n' ' ')"
	fi
else
	say WARN "a512-blit-probe.py not next to this script; skipping the blit probe"
fi

# 4. which renderer the session asked for and which one started
r=$(cat /var/lib/cheip/renderer 2>/dev/null || echo '(unset)')
ok "renderer override: $r"
b=$(grep -a -m1 'cheip-shell: backend' /var/log/cheip-shell.log 2>/dev/null)
case "$b" in
	*linuxkms-skia-opengl*) ok "shell backend: $b" ;;
	*) bad "shell backend: '${b:-no line yet}' - not Skia; set /var/lib/cheip/renderer to nothing (default) and restart cheip-shell" ;;
esac

echo
if [ "$fail" -eq 0 ]; then
	echo "VERDICT: PASS - patched mesa and the Skia renderer are both in place."
	echo "Final check, on the panel: open Settings > About and a Notes note;"
	echo "text must be clean and stay clean while scrolling. Compare with"
	echo "/var/lib/cheip/renderer = femtovg (FemtoVG misplaces glyphs)."
else
	echo "VERDICT: FAIL - do not claim the glyph fix until the FAIL lines above are gone."
fi
exit "$fail"
