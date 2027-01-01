#!/bin/sh
# Inside alpine:edge (bridge-engine.yml): builds Cheip Bridge's engine for the
# processor of the container. Packages land in /out/<arch>, /cache keeps what
# did not change since the last time (ART alone is a quarter of an hour).
set -eu
A=$(apk --print-arch)
apk add -q alpine-sdk sudo
[ -f /root/.abuild/abuild.conf ] || abuild-keygen -a -n -i -q
export REPODEST=/tmp/repo JOBS=$(nproc) MAKEFLAGS=-j$(nproc)
mkdir -p /tmp/repo/bridge/$A /out/$A /cache/$A
echo /tmp/repo/bridge >> /etc/apk/repositories
# a few things ART is built with (vixl, wolfssl-jni) are only in testing
T=https://dl-cdn.alpinelinux.org/alpine/edge/testing
echo $T >> /etc/apk/repositories
apk update -q --allow-untrusted
rm -rf /tmp/bridge && cp -r /src/packaging/bridge /tmp/bridge
# Java 17 for the engine's own build, on 32-bit ARM the one of the 64-bit
# system under it: its loader, its libraries in a folder of their own
java17() {
	[ "$A" = armv7 ] || return 0
	mkdir -p /a64/etc/apk/keys
	cp /usr/share/apk/keys/aarch64/* /a64/etc/apk/keys/
	apk add -q --root /a64 --arch aarch64 --initdb -X https://dl-cdn.alpinelinux.org/alpine/edge/main -X https://dl-cdn.alpinelinux.org/alpine/edge/community openjdk17-jdk
	ln -sf /a64/lib/ld-musl-aarch64.so.1 /lib/ld-musl-aarch64.so.1
	echo /a64/lib:/a64/usr/lib:/a64/usr/local/lib > /etc/ld-musl-aarch64.path
	mkdir -p /usr/lib/jvm && cp -r /a64/usr/lib/jvm/java-17-openjdk /usr/lib/jvm/
	# links that lead out of the folder (certificates, configuration)
	rm -rf /usr/lib/jvm/java-17-openjdk/lib/security/cacerts; cp -L /a64/etc/ssl/certs/java/cacerts /usr/lib/jvm/java-17-openjdk/lib/security/cacerts 2>/dev/null || true
	export JAVA_HOME=/usr/lib/jvm/java-17-openjdk PATH=/usr/lib/jvm/java-17-openjdk/bin:$PATH
	# the engine's native functions: float and double as ART passes them
	sed -i 's/^#define JNICALL$/#define JNICALL __attribute__((pcs("aapcs")))/' $JAVA_HOME/include/linux/jni_md.h
	grep -q pcs $JAVA_HOME/include/linux/jni_md.h
	java -version 2>&1 | head -n 1
}
before=""
for p in bionic_translation art_standalone libopensles-standalone android-translation-layer; do
	cd /tmp/bridge/$p
	# what it is built from: its own folder, and the commits of the ones before
	# it (a small patch in one of those does not ask for ART again)
	k=$(echo "$before$(cat * | sha256sum)" | sha256sum | cut -c1-16)
	before="$before$(sed -n 's/^_commit=//p' APKBUILD)"
	if [ -f /cache/$A/$p-$k.tar ]; then
		echo "== $p: as last time"
		tar -xf /cache/$A/$p-$k.tar -C /tmp/repo/bridge/$A
	else
		echo "== $p: building"
		[ $p != android-translation-layer ] || java17
		mkdir -p /tmp/one && rm -rf /tmp/one/*
		if ! REPODEST=/tmp/one abuild -F -r > /out/$A/$p.log 2>&1; then
			grep -nE "error:|Error |ERROR|undefined reference|multiple definition|FAILED|not found" /out/$A/$p.log | head -n 40
			tail -n 60 /out/$A/$p.log
			exit 1
		fi
		rm -f /cache/$A/$p-*.tar
		(cd /tmp/one/bridge/$A && rm -f APKINDEX.tar.gz && tar -cf /cache/$A/$p-$k.tar ./*.apk)
		tar -xf /cache/$A/$p-$k.tar -C /tmp/repo/bridge/$A
	fi
	(cd /tmp/repo/bridge/$A && apk index -q --allow-untrusted --rewrite-arch $A -o APKINDEX.tar.gz ./*.apk && abuild-sign -q APKINDEX.tar.gz)
	apk update -q --allow-untrusted
done
rm -f /out/$A/*.log
# what a phone needs: not the headers, not the debugging bridge
cd /tmp/repo/bridge/$A
for f in *.apk; do case "$f" in *-dev-[0-9]*|adbd-*|*-dbg-*) ;; *) cp "$f" /out/$A/ ;; esac; done
cd /out/$A
# what they need at run time and phones cannot get (their repositories have no
# testing) goes along: found by asking apk without it, one round at a time
sed -i "\#^$T#d" /etc/apk/repositories
for round in 1 2 3 4 5; do
	miss=$(apk add -s --allow-untrusted ./*.apk 2>&1 | sed -nE 's/^  ([^ ]+) \(no such package\):.*/\1/p' | sort -u)
	[ -n "$miss" ] || break
	echo "== from testing: $miss"
	for m in $miss; do apk fetch -q --repository $T "$m" || apk fetch -q --repository $T $(apk search -q --repository $T -x "$m") ; done
done
ls -la && sha256sum ./*.apk | sed 's# \./# #'
