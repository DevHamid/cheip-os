#!/bin/sh
# Builds what the Mi 6X needs besides the shared system: its kernel (the
# postmarketOS sdm660 kernel plus the patches in kernel/) and device package.
#   build.sh <pmaports-dir> <repo-dir>
# pmbootstrap must be installed and initialised. Contains no vendor files.
set -eu
sh "$2/devices/xiaomi-wayne/build/prepare-aports.sh" "$1" "$2"
pmbootstrap config device xiaomi-wayne
pmbootstrap checksum linux-xiaomi-wayne device-xiaomi-wayne
# scratch branch t8ff2141a: the package cache restores a linux-xiaomi-wayne
# built from an older patch set, and pmbootstrap calls it "up to date" by
# version alone - so a changed kernel patch silently ships the old kernel
# (run 49702181188: green, and clk-cpu-osm-sdm660.c never compiled). Force it.
pmbootstrap -y build --force --arch aarch64 linux-xiaomi-wayne
pmbootstrap -y build --arch aarch64 device-xiaomi-wayne
