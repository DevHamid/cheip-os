#!/bin/sh
set -eu
# Build patched soc-qcom (which provides soc-qcom-modem-openrc)
pmbootstrap checksum soc-qcom || true
pmbootstrap -y build --force --arch aarch64 soc-qcom
