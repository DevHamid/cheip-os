#!/bin/sh
# Copies the OnePlus 5T pmaports packages into a pmbootstrap pmaports clone.
#   prepare-aports.sh <pmaports-dir> <repo-dir>
# Nothing in git contains proprietary firmware blobs: firmware-oneplus-msm8998
# fetches them at build time.
set -eu
PMA="$1"
REPO="$2"
SRC="$REPO/devices/oneplus-dumpling/pmaports"

for pkg in \
	linux-postmarketos-qcom-msm8998 \
	soc-qcom-msm8998 \
	firmware-oneplus-msm8998 \
	device-oneplus-dumpling
do
	rm -rf "$PMA/device/archived/$pkg" "$PMA/device/testing/$pkg"
	cp -r "$SRC/$pkg" "$PMA/device/testing/$pkg"
done
