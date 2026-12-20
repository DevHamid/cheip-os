#!/bin/sh
# Shared by cross-shell.sh and cross-app.sh: compiler wrappers and cargo
# variables for one target, picked by CHEIP_ARCH (armv7, the default, or
# aarch64). Sourced with SYSROOT set; sets RTARGET (the Rust target).
#
# armv7:   Lumia 735 and other Snapdragon 400 phones, Cortex-A7 with NEON
# aarch64: 64-bit phones (LG G8X, Snapdragon 855, Mi MAX 3). Tuned for
#          Cortex-A53: ARMv8.0, so it runs on every 64-bit ARM core. A
#          Cortex-A55 target (ARMv8.2) emits LSE atomics (ldadd, cas) that
#          crash with "Illegal instruction" on the Snapdragon 636/660 cores

CHEIP_ARCH=${CHEIP_ARCH:-armv7}
case "$CHEIP_ARCH" in
	armv7)
		T=armv7-alpine-linux-musleabihf
		RTARGET=armv7-unknown-linux-musleabihf
		CPUFLAGS="-mcpu=cortex-a7 -mfpu=neon-vfpv4 -mfloat-abi=hard"
		RUSTCPU="-C target-cpu=cortex-a7 -C target-feature=+neon,+vfp4"
		;;
	aarch64)
		T=aarch64-alpine-linux-musl
		RTARGET=aarch64-unknown-linux-musl
		CPUFLAGS="-mcpu=cortex-a53"
		RUSTCPU="-C target-cpu=cortex-a53"
		;;
	*) echo "CHEIP_ARCH must be armv7 or aarch64, not $CHEIP_ARCH" >&2; exit 1 ;;
esac

# libstdc++ for the target is the one in the sysroot, never the host's.
# skia-bindings (build_support/platform/alpine.rs) adds
#   -I/usr/include/c++/<host g++ -dumpversion>[-<arch>-alpine-linux-musl]
# to every Skia compile and bindgen run when the target ABI is musl, which
# assumes the build runs *on* Alpine. On an Ubuntu runner that is the host's
# glibc libstdc++ (13 there, while the sysroot has 15.2.0): Skia then compiles
# the host's <chrono>, which uses _GLIBCXX_TIME_BITS64_ABI_TAG, against the
# sysroot's <bits/c++config.h>, which never defines it, and the build stops at
# chrono.h:1242 "unknown type name _GLIBCXX_TIME_BITS64_ABI_TAG"
# (Port images run 50597004512). Alpine packages the headers under the full
# gcc version (c++/15.2.0) plus an <arch>-alpine-linux-musl subdirectory.
CV=
for d in "$SYSROOT"/usr/include/c++/*/; do
	[ -d "$d" ] && CV=${d%/}
done
CV=${CV##*/}
CXXINC=
if [ -n "$CV" ] && [ -d "$SYSROOT/usr/include/c++/$CV/$T" ]; then
	CXXINC="-nostdinc++ -isystem $SYSROOT/usr/include/c++/$CV -isystem $SYSROOT/usr/include/c++/$CV/$T"
else
	echo "cross-env.sh: no libstdc++ headers for $T in $SYSROOT" >&2
fi

# Our triple wins: cc-rs adds --target=<rust triple>, which clang can't
# match with the Alpine gcc install (no C++ headers)
for c in clang clang++; do
	o=/tmp/cc-$CHEIP_ARCH; [ $c = clang++ ] && o=/tmp/cxx-$CHEIP_ARCH
	cat > $o <<EOF
#!/bin/sh
# --target and --sysroot come from here: the Rust triple has no vendor infix
# that Alpine's gcc knows. -I/usr/include/c++/* on the command line is the
# HOST's libstdc++ (skia-bindings derives it from the host g++): dropped, the
# sysroot's headers are added instead, so <chrono> and <bits/c++config.h>
# always come from the same compiler.
for a do shift; case "\$a" in
	--target=*|-march=*|-mfpu=*|-mcpu=*|-I/usr/include/c++/*) ;;
	*) set -- "\$@" "\$a" ;;
esac; done
exec $c --target=$T --sysroot=$SYSROOT $CPUFLAGS $CXXINC -fuse-ld=lld "\$@"
EOF
	chmod +x $o
done

# skia-bindings asks the host g++ for its version to build those include
# paths. A version with no headers on the host makes them point at nothing,
# which is what we want: the sysroot's libstdc++ (CXXINC above) is the only
# one that can be found. Only -dumpversion is answered; anything else goes to
# the real compiler so the shim cannot hide a broken toolchain.
mkdir -p /tmp/gxx-$CHEIP_ARCH
cat > /tmp/gxx-$CHEIP_ARCH/g++ <<'EOF'
#!/bin/sh
[ "$1" = -dumpversion ] && { echo 0; exit 0; }
for g in /usr/bin/g++ /usr/bin/clang++; do [ -x "$g" ] && exec "$g" "$@"; done
echo "cross-env.sh: no real g++ behind the shim" >&2
exit 1
EOF
chmod +x /tmp/gxx-$CHEIP_ARCH/g++
PATH=/tmp/gxx-$CHEIP_ARCH:$PATH
export PATH

V=$(echo "$RTARGET" | tr - _)
U=$(echo "$V" | tr a-z A-Z)
export "CC_$V=/tmp/cc-$CHEIP_ARCH"
export "CXX_$V=/tmp/cxx-$CHEIP_ARCH"
export "AR_$V=llvm-ar"
# skia-bindings takes Skia's gn cc/cxx from CC/CXX (build_support/skia/
# config.rs) and falls back to a bare clang/clang++ that knows nothing of the
# target or the sysroot. cc-rs keeps using the CC_<triple> variables above.
export CC=/tmp/cc-$CHEIP_ARCH CXX=/tmp/cxx-$CHEIP_ARCH
export "CARGO_TARGET_${U}_LINKER=/tmp/cc-$CHEIP_ARCH"
export RUSTFLAGS="-C target-feature=-crt-static $RUSTCPU"
export CARGO_PROFILE_RELEASE_STRIP=false
export PKG_CONFIG_ALLOW_CROSS=1 PKG_CONFIG_SYSROOT_DIR=$SYSROOT
export PKG_CONFIG_LIBDIR=$SYSROOT/usr/lib/pkgconfig:$SYSROOT/usr/share/pkgconfig
# skia-bindings: the wrappers already carry target and sysroot
export SDKTARGETSYSROOT=$SYSROOT
export BINDGEN_EXTRA_CLANG_ARGS="--target=$T --sysroot=$SYSROOT $CXXINC"
