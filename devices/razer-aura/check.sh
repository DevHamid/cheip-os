#!/bin/sh
# Compile in isolation without changing a kernel checkout.
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm "$tmp"/*.tmp; rmdir "$tmp"' EXIT
cpp -nostdinc -undef -D__DTS__ -x assembler-with-cpp \
    -I "${1:?path to directory with sdm845.dtsi}" \
    -I "${2:?path to kernel include directory}" \
    sdm845-razer-aura.dts > "$tmp/source.tmp"
dtc -I dts -O dtb -o "$tmp/tree.tmp" "$tmp/source.tmp"
test "$(fdtget "$tmp/tree.tmp" / compatible)" = "razer,aura qcom,sdm845"
test "$(fdtget -tx "$tmp/tree.tmp" / qcom,msm-id)" = "141 20000"
test "$(fdtget -tx "$tmp/tree.tmp" / qcom,board-id)" = "8 0"
python3 check_memory.py "$tmp/tree.tmp"
echo "Aura DTB compiled and identifiers verified"
