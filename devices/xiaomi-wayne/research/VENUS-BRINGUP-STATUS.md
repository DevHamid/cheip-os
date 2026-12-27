# Venus bring-up (t_37d1163b): DT node + firmware status

Prepared 2026-12-27 by deleg_bcb2f841 worker (offline source analysis).

## Verdict: no DTS patch needed — the DT node is present and enabled

`video-codec@cc00000` with compatible `qcom,sdm660-venus` is already present and
enabled in the wayne DTS through inclusion of `sdm660-xiaomi-jasmine.dts:847`
which sets `&venus { status = "okay"; }`. Verified present and enabled on the
real handset 2026-12-25.

Firmware `venus.mdt` + `venus.b00..b04` is shipped by the device APKBUILD from the
ASUS X00QD vendor blob (AndroidBlobs/vendor_asus_X00QD commit 594df8e, listed in
the APKBUILD source= and install= directives).

## Ranked remaining gates (all on-device / build, none DT)

1. **Firmware presence on device** after flash — `/usr/lib/firmware/qcom/venus-4.4/` must contain venus.mdt + b00-b04.
2. **`CONFIG_MEDIA_CONTROLLER` consistency** between kernel and rootfs modules (must come from the same CI run; a mismatch is the measured module-insert failure cause).
3. **Actual H.264 decode measurement** via the runner script on device (see H264-CLIP.md for the test clip).

## Proposed DT/patch

None. The node + firmware are already in place; the work is verify-on-device.
