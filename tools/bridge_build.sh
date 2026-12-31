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
rm -rf /tmp/bridge && cp -r /src/packaging/bridge /tmp/bridge
before=""
for p in bionic_translation art_standalone libopensles-standalone android-translation-layer; do
	cd /tmp/bridge/$p
	# what it is built from: its own folder and that of the ones before it
	before="$before$(cat * | sha256sum | cut -c1-16)"
	k=$(echo "$before" | sha256sum | cut -c1-16)
	if [ -f /cache/$A/$p-$k.tar ]; then
		echo "== $p: as last time"
		tar -xf /cache/$A/$p-$k.tar -C /tmp/repo/bridge/$A
	else
		echo "== $p: building"
		mkdir -p /tmp/one && rm -rf /tmp/one/*
		if ! REPODEST=/tmp/one abuild -F -r > /out/$A/$p.log 2>&1; then
			grep -nE "error:|Error |ERROR|undefined|FAILED|not found" /out/$A/$p.log | head -n 40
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
cd /out/$A && ls -la && sha256sum ./*.apk | sed 's# \./# #'
