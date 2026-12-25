#!/usr/bin/env bash
# Wire the GmsCompat product fragment into the Waydroid device tree.
#
#   integrate-product.sh --tree <android checkout> [--fragment <mk>]
#
# Why not "inherit it from the cheip-os repo": that repo is not inside the
# Android tree, so a product makefile cannot reach it. The fragment is therefore
# copied in as device/waydroid/waydroid/gmscompat.mk and inherited from
# device/waydroid/waydroid/device.mk - the one makefile every Waydroid product
# (lineage_waydroid_arm64 included) pulls in. That is two touched paths, no fork
# of Waydroid, and no change to the product mk itself.
#
# The failure this guards against is silent: a fragment that is copied but never
# inherited builds a perfectly good image with no GmsCompat in it, and the
# missing layer only shows up on the phone. So the script refuses to continue
# unless the product we build actually inherits device.mk.
set -euo pipefail

tree=""; fragment=""
while [ $# -gt 0 ]; do
  case "$1" in
    --tree) tree=$2; shift 2 ;;
    --fragment) fragment=$2; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
[ -n "$tree" ] || { echo "usage: integrate-product.sh --tree DIR [--fragment F]" >&2; exit 2; }
[ -z "$fragment" ] && fragment="$(dirname "$0")/product-fragment.mk"
[ -f "$fragment" ] || { echo "no fragment: $fragment" >&2; exit 2; }

device="$tree/device/waydroid/waydroid"
device_mk="$device/device.mk"
product_mk="$device/waydroid_arm64/lineage_waydroid_arm64.mk"

[ -d "$device" ] || {
  echo "::error::no Waydroid device tree at $device - the Waydroid local manifest did not sync" >&2
  exit 1
}
[ -f "$device_mk" ] || { echo "::error::no $device_mk" >&2; exit 1; }
[ -f "$product_mk" ] || {
  echo "::error::no $product_mk - lunch lineage_waydroid_arm64 would not work" >&2
  exit 1
}
# The product must reach device.mk, otherwise the fragment is dead weight.
grep -qE 'inherit-product.*\.\./device\.mk' "$product_mk" || {
  echo "::error::$product_mk does not inherit ../device.mk; the fragment would never be read" >&2
  exit 1
}

cp -f "$fragment" "$device/gmscompat.mk"

inherit_line='$(call inherit-product, device/waydroid/waydroid/gmscompat.mk)'
if grep -qxF "$inherit_line" "$device_mk"; then
  echo "product integration: already inherited"
else
  {
    echo ""
    echo "# GrapheneOS GmsCompat layer (cheip-os ci/waydroid-gmscompat), see gmscompat.mk"
    echo "$inherit_line"
  } >> "$device_mk"
  echo "product integration: added the inherit line to device.mk"
fi

echo "--- device.mk tail"
tail -4 "$device_mk"
echo "--- gmscompat.mk PRODUCT_PACKAGES"
grep -A2 '^PRODUCT_PACKAGES' "$device/gmscompat.mk"
