# wayne (Mi 6X) mobile data: root cause and the MM non-mux fix

## Root cause (2026-12-30)

`ModemManager` 1.25.95 refuses the data bearer because it **forces QMAP
multiplexing for the `ipa` net-driver** and the SDM660 modem refuses the
muxed call:

- `src/mm-bearer-qmi.c: load_settings_from_bearer()` — upstream (>= 1.24):
  `else if (!g_strcmp0 (data_port_driver, "ipa"))
      ctx->multiplex = MM_BEARER_MULTIPLEX_SUPPORT_REQUIRED;`
  The wayne data port is `rmnet_ipa0`, driver `ipa` (from the `ipa2_lite`
  kernel driver, patches 0012..0017). So MM connects via
  `WDS_BIND_MUX_DATA_PORT` (mux id 1) + `WDS_START_NETWORK`.
- `src/mm-port-qmi.c: load_current_kernel_data_modes()` / 
  `load_supported_kernel_data_modes()` — for `ipa` return
  `MM_PORT_QMI_KERNEL_DATA_MODE_MUX_RMNET`.
- The modem (SDM660, MPSS.AT.3.1) then refuses the muxed WDS call in its Call
  Manager: `WDS_START_NETWORK -> CallFailed`, verbose call end reason
  `(cm,2001) no-service`, while NAS is registered + PS attached.
- The **same modem+SIM+network works** on the vendor 4.19 kernel because its
  data netdev driver is `rmnet_ipa`, which MM maps to the generic path:
  RAW_IP data mode + multiplex default NONE -> `WDS_BIND_DATA_PORT` +
  `WDS_START_NETWORK` (non-muxed). Reference:
  `docs/evidence/wayne-lte-apn-stale-ip-rootcause-20261214.md` and
  `overlay-openwrt/usr/lib/wayne/wayne-modem-ctl.sh` in DevHamid/wayne-openwrt.

So the only difference that matters is mux vs non-mux, triggered by the
driver *name* (`ipa` vs `rmnet_ipa`). The endpoint info is not the blocker:
the mux bind itself returns SUCCESS.

## Fix

`wayne-mm-ipa-nonmux.patch` (applied by this APKBUILD, pkgrel 100, which
beats Alpine's `modemmanager-1.25.95_git20261117-r0`):

- `mm-bearer-qmi.c`: the `ipa` driver no longer forces multiplex REQUIRED;
  the default becomes NONE (like every other driver).
- `mm-port-qmi.c`: `ipa` uses RAW_IP instead of MUX_RMNET in both
  `load_current_kernel_data_modes()` and `load_supported_kernel_data_modes()`.

This reproduces exactly the vendor RAW_IP / non-mux data path. The build is
device-scoped (cheip-os ships one ModemManager for wayne), so the change is
scoped to this device, exactly like the vendor's `wayne-mm-ep-fix.py` patched
generic ModemManager 1.22.0 for wayne.

## Verify live (no build) — run on the phone before building

Proves the root cause and de-risks the build:

```sh
# identity + state first
uname -r                                        # 7.2.15-sdm660
mmcli -L
mmcli -m 0

# the discriminating test: force the non-mux path that the vendor uses
mmcli -m 0 --simple-disconnect 2>/dev/null
mmcli -m 0 --simple-connect="apn=www.xlgprs.net,ip-type=ipv4,multiplex=disabled"
#   SUCCESS + an address on rmnet_ipa0  => root cause confirmed (mux)
#   still CallFailed (cm,2001)          => not (only) mux; IPA handshake next

# and the control (what MM does today, mux REQUIRED for 'ipa'):
mmcli -m 0 --simple-connect="apn=www.xlgprs.net,ip-type=ipv4"
#   -> CallFailed, verbose (cm,2001) no-service   (reproduces the bug)

# handshake-completion probes (rules out the 'IPA handshake not done' branch):
dmesg | grep -iE 'ipa2|ipa_lite|rmnet|assert'   # no 'IPA Assert', no restart loop
qrtr-lookup | grep -iE '0x31'                    # IPA service 0x31 (AP + modem)
ip -br addr show rmnet_ipa0
```

After a build+flash with this overlay: same `mmcli` sequence must connect
with **no** `multiplex` key (the fix makes it the default).

## Code pointers (MM 1.25.95 source, commit 2c0ecd73)

- `src/mm-bearer-qmi.c` `load_settings_from_bearer()` — multiplex default
  (the 'ipa' -> REQUIRED special case, ~line 2441).
- `src/mm-port-qmi.c` `load_current_kernel_data_modes()` /
  `load_supported_kernel_data_modes()` — the 'ipa' -> MUX_RMNET branch
  (~lines 1181, 1220).
- `src/mm-port-qmi.c` `initialize_endpoint_info()` +
  `mm_port_net_driver_to_qmi_endpoint_type()` — 'ipa' -> EMBEDDED/interface 1
  (only used by the mux bind, which already succeeds, so not the blocker).
- `src/plugins/qcom-soc/mm-broadband-modem-qmi-qcom-soc.c`
  `peek_port_qmi_for_data()` — accepts net driver 'ipa' as the data port
  (must stay; do not rename the kernel driver).
