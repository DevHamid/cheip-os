#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Tests of the camera service on an ARM Linux computer (clang, libjpeg-turbo): pretend cameras, no phone needed.
cd "$(dirname "$0")" || exit 1
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; mkdir "$T/rear" "$T/front"; bad=0
c="clang -O2 -Wall -I ../service"
$c -o "$T/ref" ref.c -lm && $c -o "$T/ghost" ghost.c -lm && $c -DFRONT -o "$T/reff" ref-front.c -lm || exit 1
u="-fsanitize=undefined -fsanitize-trap=undefined"
j=${JPEG:--ljpeg}
$c -c -o "$T/full.o" ../service/full.c && $c -c -o "$T/out.o" ../service/out.c || exit 1
$c $u -o "$T/sim" sim.c "$T/full.o" "$T/out.o" $j -lm -lpthread && $c $u -DFRONT -o "$T/simf" sim.c "$T/out.o" $j -lm -lpthread || exit 1
for t in ref ghost reff; do "$T/$t" > "$T/$t.txt" 2>&1; echo $? > "$T/$t.rc"; done
export LUMIA_COLOURS="$T/none"
some() { side=$1; bin=$2; shift 2; for s in "$@"; do (LENSLOG=$T/$side/$s.lens OUTDIR=$T/$side timeout 55 "$T/$bin" $s > "$T/$side-$s.txt" 2>&1; echo $? > "$T/$side-$s.rc") & done; wait; }
some rear sim turns tap bright nolens photo; some rear sim busy life change wall; some rear sim faults window stuck early; some rear sim manual shot series big
some front simf turns bright photo busy life; some front simf change faults wall window stuck; some front simf manual shot series
for r in "$T"/*.rc; do n=$(basename "$r" .rc); if [ "$(cat "$r")" = 0 ]; then echo "ok    $n"; else echo "FAIL  $n"; tail -5 "$T/$n.txt"; bad=1; fi; done
exit $bad
