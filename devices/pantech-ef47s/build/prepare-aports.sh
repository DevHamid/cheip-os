#!/bin/sh
set -eu
APORTS="$1"
REPO="$2"
DEVDIR="$REPO/devices/pantech-ef47s"

rm -rf "$APORTS/device/testing/linux-postmarketos-qcom-apq8064"
mkdir -p "$APORTS/device/testing/linux-postmarketos-qcom-apq8064"
cp -r "$DEVDIR/kernel/." "$APORTS/device/testing/linux-postmarketos-qcom-apq8064/"

rm -rf "$APORTS/device/testing/device-pantech-ef47s"
mkdir -p "$APORTS/device/testing/device-pantech-ef47s"
cp -r "$DEVDIR/device-pantech-ef47s/." "$APORTS/device/testing/device-pantech-ef47s/"
