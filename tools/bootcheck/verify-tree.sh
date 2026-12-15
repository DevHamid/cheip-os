#!/bin/sh
# Verify what one read of this tree says, without needing the full Android
# build tree. Cheap and fast: it verifies the symbols we claim to ship, the
# driver sources the modem needs, and the DTS node, all straight from the
# checked-out sources. Run before each build and every time a DTS or config
# change lands.

set -u
fail=0
line() { printf '\n### %s\n' "$1"; }

line "needed config symbols"
# These are the majority of the modem+network path. A symbol can be =y without
# its driver =y when it is built as module; that is fine as long as the device
# package is not hiding it. We only fail on a genuine =y absence.
for s in \
  REMOTEPROC QCOM_Q6V5_MSS QCOM_Q6V5_PAS QCOM_Q6V5 \
  QCOM_QMI_HELPERS QCOM_SMD_RPM QCOM_GLINK_SSR QCOM_SMEM \
  QCOM_WCNSS_PIL QCOM_Q6V5_WCSS QCOM_SYSMON \
  QCOM_IPA QCOM_RMNET QCOM_MODEM_QMI QCOM_MSS_QMI \
  QCOM_SSCTL QCOM_APCS_IPC QCOM_CPM \
  QCOM_Q6V5_MSS; do
  if grep -q "^CONFIG_${s}=y" .config 2>/dev/null; then
    printf '  %-24s =y (present)\n' "$s"
  else
    printf '  %-24s MISSING (config line or =m?)\n' "$s"
    fail=1
  fi
done

if [ ! -f .config ]; then
  echo "no .config in $(pwd); run this from an unpacked kernel build"
  fail=1
fi

line "modem driver source"
for f in \
  drivers/remoteproc/qcom_q6v5_mss.c \
  drivers/remoteproc/qcom_q6v5_pas.c \
  drivers/remoteproc/qcom_q6v5.c \
  drivers/remoteproc/qcom_common.c \
  drivers/soc/qcom/qmi_interface.c \
  drivers/soc/qcom/smd-rpm.c \
  drivers/soc/qcom/glink_ssr.c \
  drivers/net/ipa/ipa_main.c \
  drivers/connector/cn_proc.c; do
  if [ -f "$f" ]; then printf '  %s present\n' "$f"; else printf '  %s MISSING\n' "$f"; fail=1; fi
done

line "device tree modem node"
grep -q 'remoteproc_mss' arch/arm64/boot/dts/qcom/sdm630.dtsi \
  && echo "  remoteproc_mss in sdm630.dtsi (ok)" \
  || { echo "  remoteproc_mss MISSING from sdm630.dtsi"; fail=1; }
grep -q 'firmware-name' arch/arm64/boot/dts/qcom/sdm660-xiaomi-wayne.dts \
  && echo "  firmware-name in wayne.dts (ok)" \
  || { echo "  firmware-name MISSING from wayne.dts"; fail=1; }

line "userspace expectations (from the device package)"
grep -q 'modemmanager' APKBUILD 2>/dev/null && echo "  modemmanager in APKBUILD" \
  || echo "  modemmanager NOT in APKBUILD (add when the package exists)"
grep -q 'qmi' APKBUILD 2>/dev/null && echo "  qmi tools referenced" \
  || echo "  qmi tools NOT referenced (ok for console stage)"

printf '\n%s\n' "verification ${fail:+FAILED}${fail:-PASSED}"
exit $fail