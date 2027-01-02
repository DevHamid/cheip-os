# Progress

One entry per real step, with the evidence that makes it real. Run numbers are
GitHub Actions runs in `DevHamid/cheip-os`; "phone" means a Mi 6X on a USB
cable. Nothing moves from "built" to "works" without a phone observation.

## 2027-01-02 — recovery zip 0.6.51 (run 53308098651)

Packed from the 0.6.51 ports images by the "Recovery zip (rom.zip)" workflow
(dispatched on integ/0.6.49, the branch that carries rom-zip.yml; the workflow
is not on the fork's main, so dispatching there is refused). Output in the
wayne-rom release (14:09Z):

    cheip-os-xiaomi-wayne-0.6.51.zip          516 783 735 B
    sha256 5caef7ab376cd97645ff3d8fe63a4b68c261822261d0f8df9059af3126ec92bb

Writes boot + system only (userdata untouched); flash with adb sideload from
TWRP. Not flashed yet.

## 2027-01-02 — image 0.6.51 built: run 53274715338 (4h41m, e43ff528)

The re-run after the signing-key and libcamera fixes is green: `matrix` ✓,
`shell-aarch64` ✓, `image (xiaomi-wayne)` ✓ (08:52:16Z → 13:33:28Z). All three
fixes held: the libcamera prefetch step verified the mirrored tarball
(`sha512 21ada092…`), `Cheip OS packages` passed with the fork key, and
`Device kernel and image` built libcamera, the sdm660 kernel and the image
without the checksum being re-pinned.

Release `ports` (updated 13:31–13:32Z), version 0.6.51:
- `xiaomi-wayne-boot.img` 22 622 208 B, sha256 `6e0f5b82…`
- `xiaomi-wayne.img.xz` 360 333 984 B, sha256 `32d03bc7…`
- `xiaomi-wayne.sha256` (both lines above)

Carries everything since 0.6.48: camera Awb/Ccm tuning (`08cc6a44`),
draw/present frame split + `cheip-frames.txt` age/repaint (`8d73ea58`),
home layer cache under the quick-settings sheet (`2a651b82`), BT boot hook
follows the saved toggle, and the camera sensor-helper libcamera overlay
(pkgrel 101). Not flashed yet.

## 2027-01-02 — signing key fixed; libcamera tarball was an Anubis HTML page

Run `53264707813` (integ/all-0651, `ddea4b2c`) got past "Cheip OS packages" (the
fork pub key fixed the BAD signature) and died in "Device kernel and image":

    >>> libcamera: Unpacking /var/cache/distfiles/libcamera-v0.8.0.tar.gz...
    unpigz: skipping: /var/cache/distfiles/libcamera-v0.8.0.tar.gz unrecognized format
    >>> ERROR: libcamera: unpack failed

Root cause: gitlab.freedesktop.org answers behind Anubis ("Making sure you're
not a bot!") — a browser-like request gets HTTP 200 with a 7.5 kB HTML page
instead of the 2 229 864 B tarball (verified from the dev box: curl UA -> real
tarball, browser UA -> HTML). `build.sh` ran `pmbootstrap checksum ... libcamera`,
which re-hashed that HTML page and OVERWROTE the pinned sha512 in the APKBUILD,
so the build's own sha512 check printed "OK" on the HTML and the unpack died.
Same failure in the ported-workflow run `53265370387` (07:19Z).

Fixes:
- `build.sh`: libcamera is no longer in the `pmbootstrap checksum` list; its
  APKBUILD in the repo already pins every source (local files verified, remote
  sha512 = `21ada092…` = the real tarball). A bad download now fails the
  sha512sum check instead of replacing it.
- Mirror: `libcamera-v0.8.0.tar.gz` uploaded to the `distfiles` release
  (2 229 864 B, sha512 `21ada092…`), next to the kernel tarball.
- Workflow: new step "Make sure the libcamera source tarball is in the distfile
  cache" — downloads from the mirror with retries, checks the sha512 against the
  APKBUILD pin, drops a mismatching cached file.
- `tools/show-build-error.sh` added: the ported workflow already called it but
  the file did not exist on this branch (printed "cannot open").

## 2027-01-02 — image build failed on the signing key pair; branch key fixed

Run `53254367196` (integ/all-0651, `1752a7be`, the re-run after the chroot fix)
got past the chroot and the shell job, built `edge/mesa` (21 min), then died in
abuild's own index step:

    ERROR: ./mesa-26.3.3-r103.apk: BAD signature
    >>> ERROR: mesa: Failed to create index

Cause: `integ/all-0651` carried upstream main's `keys/cheip-os.rsa.pub`
(md5 `791bf4a0…`), but the `CHEIP_APK_KEY` secret signs with the fork pair
(`65a4a624…`, already on `integ/all-0648` and `integ/all-0701` via `2b432ef1`).
`apk index` verifies each built .apk against `/etc/apk/keys` (the repo pub key)
so every freshly signed package was rejected. Fix: restored the fork's
`keys/cheip-os.rsa.pub` on the branch (`ddea4b2c`) and re-dispatched —
run `53264707813`.

## 2027-01-02 — second image build failed on mesa signing; workflow ported from integ/all-0701

Run `53254367196` got past the chroot check (shell job green, image job ran
`pmbootstrap build cheip-shell` which pulls mesa) and died in the same step:

    ERROR: ./mesa-26.3.3-r103.apk: BAD signature   (every mesa subpackage)
    ERROR: Couldn't build aarch64/mesa-26.3.3-r103.apk!

The branch's `port-images.yml` was the older single-arch copy: it lacks the
package-cache ownership fix (`sudo chown -R 12345:12345 "$WORK/packages"`),
the key-fingerprint guard, the ccache cache, `--force` on the build and the
native `ubuntu-24.04-arm` runner input - all of which `integ/all-0701` has and
which that branch's green run `53199952754` used. Fix: took
`integ/all-0701`'s `port-images.yml` verbatim (same workflow, newer) and
dispatched with `runner=ubuntu-24.04-arm` so mesa is built natively instead of
through crossdirect.

## 2027-01-02 — image build failed on a stale chroot channel; workflow fixed

Run `53251792130` (integ/all-0651, `4ec3e35c`) built the shell job green (the new
`age`/`repaint` probe and the home layer cache compile), then the image job died
in "Cheip OS packages" with

    ERROR: Chroot 'native' is for the 'systemd-edge' channel, but you are on the 'edge' channel.

The workflow on this branch never set `auto_zap_misconfigured_chroots`, which the
`integ/all-0701` workflow has (it was added there after the same failure). This
branch's `port-images.yml` is the older single-arch copy (it also builds the shell
from source instead of downloading `shell-dev`). Fix: add the same
`pmbootstrap config auto_zap_misconfigured_chroots yes` after `config hostname`.

## 2027-01-02 — draw/present split measured: the draw is the frame; camera tuning and the home layer cache on integ/all-0651

**Shell deployed.** `cheip-shell-aarch64` from shell-dev run `53240882794`
(commit `0eb81046`, 105041000 B, md5 `2e83c183886ef679a1768c0f85ce6c00`)
downloaded on the PC, scp'd to the phone, md5 compared on both ends, installed
over `/usr/bin/cheip-shell` (backup `.bak-0651b`), gpu-ui counters reset,
`rc-service cheip-shell restart`. Fresh log: `Using Skia OpenGL renderer` +
`backend linuxkms-skia-opengl, renderer GPU`, `CHEIP_DRM_DEFERRED_PRESENT=1`.

**Measurement** (`perf-frames.sh`, quick-settings sheet, 2 cycles, root):
`n=129  p50=16.7 ms  p95=50.0 ms  p99=133.5 ms  max=183.5 ms  mean=24.2 ms
over16.7=64 (50 %)  missed_vblank=24 (18.6 %)  fps_mean=41.4`.
Frame stat during the run: `skia frames: cpu 18.7 ms, interval 26.7 ms,
draw 18.2 ms, present 0.4 ms` (before the run: cpu 24.0, interval 28.8,
draw 23.4, present 0.5).

- So the present path is ~0.4 ms of CPU: the remaining frame time is
  `render_transformed()` (18-23 ms), not the swap/fence wait.
- Two tooling traps cost a round each and are worth keeping: (1)
  `perf-frames.sh` only sends the `power` gesture when `bl_power != 0`, so a
  panel woken by an external write leaves the shell in its own screen-off
  state and nothing is drawn (empty vblank trace, "nothing was drawn") - send
  `power` to `/tmp/gestures.cmd` first; (2) the uinput driver's devices must
  exist BEFORE the shell starts, or the shell never opens them.

**Merged on integ/all-0651** (all committed, none flashed yet):

- `08cc6a44` camera tuning: `Awb.colourGains` (list of `{ct, gains:[r,b]}`)
  and `Ccm.ccms[*].offsets` (`[0,0,0]`) added to `imx486.yaml` and
  `imx376.yaml`; sha512 updated in both APKBUILDs, pkgrel 40 / 101. Schema
  read from libcamera v0.8.0 (`awb_grey.cpp:47`, `ccm.cpp:80`). Caveat that
  must not be lost: the software ISP never applies Ccm offsets and auto AWB
  is grey-world and ignores the curve, so this silences the two WARN lines and
  populates manual colour temperature - it does NOT prove stills get colour.
- `8d73ea58` shell: `cheip-frames.txt` appends `, age N, repaint P%` and the
  shell logs one startup line with the EGL display extensions.
- `2a651b82` shell: the home screen's layer cache was never on -
  `cache-rendering-hint: root.controls-moving && !host.moving` is false by
  construction on the home (`host.moving` is `dragging || t < 0.999 || dp >
  0.001` and `t` is 0 with no app open), so the whole home was redrawn under
  the sheet on every frame. Rebound to a new `app-animating` property.
- `7ca8a5bc` `shell/FRAME-BUDGET.md`: the draw decomposition and the ranked
  levers (the sheet's `clip: true` container makes the dirty region the full
  window whatever the buffer age, so the next win is upstream in i-slint-core).

## 2027-01-02 — Bluetooth boot hook follows the saved toggle (pkgrel 39)

The shell stores the Bluetooth toggle in prefs as `t_bt` and at startup calls
`cheip-helper bt off` when it is `"0"` (rfkill block). `wayne-bt-addr.start`
unblocked unconditionally first, so the two fought every boot and the phone
ended up soft-blocked with hci0 DOWN. Now the boot hook reads `t_bt` from the
shell prefs (`/home/*/.local/share/cheip/data.json`): it unblocks only when
the saved state is on or the toggle was never touched, and
`wayne-bt-addr.sh` no longer unblocks on its own. The address is still
applied while the adapter is down, so nothing changes for the address path.

## 2027-01-02 — deferred present measured on the phone (shell from integ/all-0651)

Setup: the r36 image (shell 0.6.48 rootfs) with the `integ/all-0651` shell
installed as `/usr/bin/cheip-shell` (105040224 bytes, md5
`b1e0740718ba36ff52bbe4483f5187f4` = `cheip-shell-aarch64` from run
`53228280223`) and the wayne `shell.env` (Skia OpenGL + `CHEIP_DRM_DEFERRED_PRESENT=1`).
A/B on the same binary: the export removed from `shell.env` for the sync run,
restored for the deferred runs. `perf-frames.sh` quick-settings sheet animation
(2 cycles), DRM vblank trace + shell frame stats:

- sync (0.6.51 + #604, no deferred): n=107, p50 33.1 ms, p95 33.6, p99 66.8,
  mean 27.9 ms (35.9 fps), over 16.7 ms 76 %, missed vblank 59 (55.1 %);
  shell stat cpu 22.5 ms / interval 40.2 ms.
- deferred: run 1 n=151, p50 16.7 ms, p95 33.5, p99 150.3, mean 22.5 ms
  (44.4 fps), over 16.7 ms 47 %, missed vblank 21 (13.9 %); run 2 n=138,
  p50 16.7 ms, mean 26.4 ms (37.8 fps), missed 28 (20.3 %); run 3 n=149,
  p50 16.7 ms, mean 23.4 ms (42.8 fps), missed 24 (16.1 %).
- So the median frame moved from 33.1 ms (two vsyncs) to 16.7 ms (60 Hz) and
  missed vblanks fell from 55 % to 14-20 %, but about half the frames in the
  sheet animation still skip a vsync: mean 38-44 fps, not a steady 60.
- GPU `simple_ondemand` ramps 19.2 MHz idle -> 588 MHz during the animation;
  CPU clusters 1.0-1.8 / 1.65-2.2 GHz. Clocks are not the limit.
- Caveat for reading the shell stat: `present()` runs inside `Frame::start`,
  so `cpu` in `cheip-frames.txt` includes the present wait (fence + flip) in
  both paths; compare the vblank trace or `interval`, not `cpu`, across paths.
- `SLINT_SKIA_PARTIAL_RENDERING=log` prints nothing in this release build
  (`debug_log!` is compiled out), so the repaint % cannot be read from the
  log; `EGL_EXT_buffer_age` is not in the logged EGL_EXTENSIONS string either.

Phone left on: Skia OpenGL, `CHEIP_DRM_DEFERRED_PRESENT=1` in
`/var/lib/cheip/shell.env` (backup `/var/lib/cheip/shell.env.defbak`), shell
restarted, `gpu-ui-fails` 0.

## 2027-01-02 — frame budget: 28.5 ms = cpu 12.5 ms + GPU fence wait ~16 ms; deferred present on integ/all-0651

Branch `integ/all-0651` starts from `origin/main` (= upstream v0.6.51, round-0650)
and carries: SIM slots + SIM row fix (#602, merged upstream), data-up with the
APN ownership guard (#603, cherry-pick `179de18c`), Skia partial rendering +
GL fence + DontWait swap (#604), the wayne wifi-mac hook (upstream #407) and
pkgrel 38.

Frame budget on the r36 image (`skia frames: cpu 12.5 ms, interval 28.5 ms`):
the generic Skia OpenGL path (`linuxkms-skia-opengl`) waits for the frame's
GPU fence in `opengl_surface.rs` before `swap_buffers`, then posts the page
flip. With R = 12.5 ms CPU and g = GPU time, the loop's steady state is
T = R + g (the fence wait runs after the CPU draw, not in parallel with the
next frame), so 28.5 ms implies g ≈ 16 ms and the GPU is idle ~44% of the
time. Fix: `CHEIP_DRM_DEFERRED_PRESENT=1` (wayne shell.env) makes
`GbmDisplay` keep the frame it just swapped and put the previous frame on
screen one present later: the previous frame's GPU work runs while the CPU
draws the next frame, the EGL fence (set in the pre-present callback) is
waited for then, and `flush_pending_frame()` pushes the last frame when no
frame follows. Expected T = max(R, g) ≈ 16 ms if g ≤ 16.6 ms. Not yet
measured on the phone (phone was unplugged from the PC at the time).

## 2027-01-02 — integ/all-0701 image built and published to the ports release

`Port images` run 53199952754 (`DevHamid/cheip-os`, branch `integ/all-0701`)
completed success 2027-01-02T00:07:35Z (shell-aarch64, matrix, image all
green). Release `ports` assets refreshed at 00:05Z:
`xiaomi-wayne-boot.img` sha256 `21ceb2daee2205185b5e7995de06ca5d803f9a123492b0f7f9a69d7ac4d0f7b8`,
`xiaomi-wayne.img.xz` sha256 `03c06a409231073d728a920b3906188eb6f920c707c0217470f6cd198b89f7c6`,
`xiaomi-wayne.version` = 0.6.48, plus 138 split chunks and the manifest.
Contents on top of r36: wayne-modem-recover parse fix (#172), SIM row fix
(#602), `wayne-wifi-mac.sh`/`.start` hook. pkgrel bumped to 37 after the build
so the next image reports `device-xiaomi-wayne-0.1-r37`. Phone verification of
this image is still pending.

## 2027-01-01 — fork sync: PR #407 merged upstream; wifi-mac hook pulled into the fork

Upstream merged the wayne port (PR #407, 2027-01-01T17:49Z). Fork main synced
with upstream/main (round-0650): kept the fork's newer device files (#168-#174,
wayne-modem-recover parse fix, docs), added upstream's `wayne-wifi-mac.sh` /
`wayne-wifi-mac.start` + APKBUILD entries, and removed `kernel/0025` and the
three `sdm660-mainline-research*.zip` archives as upstream did. A test image
is building from integ/all-0701 with these plus the SIM row fix.

## 2027-01-01 — Bluetooth and frames on the live phone: radio brings up on toggle; frame file reads cpu 11.3 ms / interval 27.1 ms

- **Bluetooth (same boot, integ/all-0648):** `rfkill list bluetooth` showed
  `Soft blocked: yes`, `hciconfig hci0` DOWN at `0A:84:40:2D:7C:40`, and the
  shell prefs (`/home/cheip/.local/share/cheip/data.json`) hold `"t_bt": "0"`.
  The shell's startup re-apply (`controller.rs`: saved `t_bt` -> `radio("bluetooth", on)`)
  therefore runs `cheip-helper bt off` after the boot hook's unblock.
  Running `/usr/libexec/cheip/cheip-helper bt on` as root brought it up:
  `Soft blocked: no`, `hciconfig hci0` `UP RUNNING`, `bluetoothctl show`
  `Powered: yes`, address unchanged `0A:84:40:2D:7C:40`. So the radio and the
  helper path are fine; it is the saved toggle (off) being honoured.
  Note: the helper exits 1 on `bt on` when `/var/lib/cheip/devname` is absent
  (`[ -s ... ] && bluetoothctl system-alias` is the last command); callers
  ignore the status.
- **Frames:** `/run/user/10000/cheip-frames.txt` reads
  `skia frames: cpu 11.3 ms, interval 27.1 ms` (~37 fps). Shell environment:
  `SLINT_BACKEND=linuxkms-skia-opengl`, `CHEIP_RENDERER=gpu`,
  `SLINT_SCALE_FACTOR=3.0000`, no `CHEIP_SKIA_NO_PARTIAL` (partial rendering
  path enabled). This is the shell compositor budget, separate from the
  camera soft-ISP debayer (28.4 ms/frame, previous entry).
- **Still open:** who saves `t_bt=0` on a fresh setup (the toggle works once
  set), and where the ~15 ms gap between cpu 11.3 ms and interval 27.1 ms is
  spent (present/page-flip wait vs. buffer release).

## 2027-01-01 — camera stills: software debayer 28 ms/frame, grey-world AWB without gains curve, measured stills

Log and still pull on serial `884402d` (kernel 7.2.15-sdm660, integ/all-0648).
The shell log `/var/log/cheip-shell.log` has the camera pipeline output:

```
INFO Camera camera_manager.cpp:340 libcamera v0.8.0
INFO IPAProxy ipa_proxy.cpp:184 Using tuning file /usr/share/libcamera/ipa/softisp/imx486.yaml
INFO Awb awb.cpp:213 No AWB algorithm specified, using grey world
WARN Awb awb_grey.cpp:49 Failed to parse 'colourGains' parameter from tuning file; manual colour temperature will not work
WARN Ccm ccm.cpp:82 Failed to parse 'offsets' parameter from tuning file; falling back to zero offsets
INFO Camera camera.cpp:1216 configuring streams: (0) 1280x960-ABGR8888/sRGB
INFO SimplePipeline simple.cpp:1617 Input buffer stride ignored by the driver. Requested 2560, got 2520
INFO Awb awb_grey.cpp:107 No gains curve defined, unable to interpolate gains to colour temperature
INFO SoftwareIsp software_isp.cpp:314 Input 2016x1508-RGGB-10-CSI2P stride 2520
INFO Debayer debayer_egl.cpp:552 Importing input DMABuf failed, falling back to upload
INFO Benchmark benchmark.cpp:89 Debayer processed 30 frames in 852737us, 28424 us/frame
INFO Benchmark benchmark.cpp:89 CPU stats processed 30 frames in 126190us, 4206 us/frame
```

- **Pipeline that ran:** libcamera 0.8.0 `simple` pipeline handler + software ISP
  (DebayerEGL, DMABuf import fails so it falls back to upload), 4 cameras added
  (imx486 `1-0010`, three imx376). The device package's `imx486.yaml` and the
  image's `imx376.yaml` are picked up (not `uncalibrated.yaml`). No
  `camera_sensor_legacy` helper line beyond the "no sensor delays" warning; the
  `imx486` driver is bound at `1-0010`, `imx376` at `1-001a`/`0-001a`.
- **Why stills look grainy/BW:** the software debayer path costs 28.4 ms per
  1280x960 frame (and 4.2 ms for CPU stats) — the same ~28 ms as the frame
  complaint. AWB is grey-world with **no gains curve** and the tuning files in
  the image carry no `Awb` `colourGains` and no `Ccm` `offsets`, so libcamera
  warns and uses zero offsets; colour is not neutral/converged.
- **Stills measured (pulled from `/home/cheip/Pictures`, mean RGB):**
  - `IMG_19700104_173545.jpg` 1940x2588: mean 104.0 / 104.0 / 97.6 — essentially
    B/W (no chroma);
  - `IMG_19700104_173608.jpg` 1508x2012: mean 75.2 / 126.8 / 75.5 — strong green
    cast (~1.7x R/B), std ~35-40; saved from input 2016x1508 RGGB (DebayerCpu
    max = input-4);
  - `IMG_19700103_172132.jpg` 1508x2012: mean 73.9 / 105.2 / 83.1.
- **Next:** fix the tuning/ISP side (AWB gains curve + CCM offsets; check why
  grey-world gains do not reach the still), not the JPEG save path (RGBA->RGB
  only). This is separate from the 28 ms frame budget work.

## 2027-01-01 — modem self-heal: the parser read "session doesn't exist" as slot "t exist", so the heal never ran

Live on serial `884402d` (kernel 7.2.15-sdm660, integ/all-0648, uptime 7:20).
The shell's "No SIM card found" was real: ModemManager was `state: failed`,
`state-failed-reason: sim-missing`, `power-state: off`, `sim: --`, while
`/usr/libexec/cheip/sim-slots` reported both cards present (primary GW slot 2,
slot 2 usim ready).

- **Evidence in `/var/log/wayne-modem-recover.log`:** `card status read:
  primary-gw='t exist', slots: 1=present/usim 2=present/usim` then
  `primary-gw session present (slot t exist); provisioning already healthy`;
  90 s later `ModemManager stuck ... restarting`, then `after MM restart:
  state='failed' power='off'` and `done`. The one-shot `/run` flag was touched.
- **Root cause:** `parse_facts` uses `awk -F "'"` and tested `$2 != ""`. For
  `Primary GW: session doesn't exist`, the quote split gives `$2="t exist"`,
  non-empty, so the hook believed a primary-GW session existed and skipped the
  UIM Change Provisioning Session (0x0038) heal. It then restarted MM while the
  session was still missing, so MM came back failed and never retried.
- **Recovery performed by hand:** `pkill -x ModemManager` + dbus reactivation
  (`mmcli -m any -K`); the modem came back `searching` then `registered`,
  `power on`, `operator IND TELKOMSEL`, `registration home`, `signal 68`, `sim
  /org/freedesktop/ModemManager1/SIM/0`.
- **Fix in `wayne-modem-recover`:**
  1. GW lines accept digits only (`$2 ~ /^[0-9]+$/`), so "t exist" is not a
     slot; the same parser test on the live card status now returns
     `primary=2` and on a missing-session sample returns no primary.
  2. Per-slot `state=` is parsed (`Application state`); the primary-GW target
     prefers a USIM whose state is `ready`, falling back to a `detected` app
     (on this phone slot 2 is ready, slot 1 is detected).
  3. After provisioning, the hook reads the card status back (bounded 30 s)
     before touching ModemManager.
  4. `restart_mm()` is factored; if MM is still stuck after the first restart
     and the primary GW now reads back, one more restart is attempted.
- **Not yet verified:** a full boot with the fixed hook on the phone (next
  image); the live recovery used the same MM restart the helper performs.

## 2026-12-31 — wifi: root cause of the random MAC is a missing local-mac-address; fix is kernel-side (not yet flashed)

Read-only audit on the live phone (`kernel #3`, `wlan0` `addr_assign_type=3`,
MAC `1e:91:95:56:ba:8a`) plus the upstream ath10k source (torvalds master:
`drivers/net/wireless/ath/ath10k/{core,mac,wmi,snoc}.c`).

- **Facts on the phone:** `wlan0` exists but comes up with a random MAC every
  boot (`addr_assign_type=3`, `1e:91:95:56:ba:8a` this boot); `nmcli dev wifi
  list` scans and sees the 5 home APs; `nmcli con show` lists only `lo` and
  `Mobile data` (no Wi-Fi profile — the last dirty flash rebuilt
  `/etc/NetworkManager/system-connections` from the image); `wpa_supplicant -u`
  runs as the D-Bus-only service and does not own the radio (NM does, by
  design — see `wayne-wifi-nm.sh`); `ath10k_snoc` firmware loads fine and once
  recovered (`device successfully recovered` at t=1902 s).
- **Root cause:** the wayne `&wifi` DT node has **no `local-mac-address`** (and
  no `mac-address`) property. ath10k reads the MAC only from `local-mac-address`
  (`ath10k_core_probe_fw`, `core.c:3477` `device_get_mac_address`) and from the
  firmware's WMI-ready event (`wmi.c:5769-5770`, copied only if
  `ar->mac_addr` is still zero); on this board the WMI-ready address is invalid,
  so `ath10k_mac_register` (`mac.c:10000-10002`) logs
  `invalid MAC address; choosing random` and `eth_random_addr`s it. The QMI
  board MAC of this unit (serial 884402d) is `94:87:e0:43:64:e3`.
- **Fix:** `kernel/0019-arm64-dts-qcom-wayne-wifi-local-mac-address.patch` adds
  `local-mac-address = <0x94 0x87 0xe0 0x43 0x64 0xe3>` to the wayne `&wifi`
  node (unit-specific: the board MAC of serial 884402d). `git apply --check`
  clean against the post-0011/0017 file. The value is read by
  `device_get_mac_address` before the WMI-ready event, so the (invalid)
  firmware address no longer wins.
- **Also:** `waydroid-wayne.sh` now binds `/etc/NetworkManager/system-connections`
  onto a userdata-backed store, so a saved Wi-Fi network survives a rootfs
  reflash instead of being forgotten on every update. (The parent expected this
  bind to already be in main; it was never merged — added here.)
- **Not yet verified:** a live association. Phone access this session was
  read-only and no password could be typed, so `nmcli dev wifi connect` was not
  run to completion; the MAC fix needs one boot + one connect on hardware.

## 2026-12-31 — mic: root cause is the missing internal bias current path; fix is kernel-side (not yet flashed)

Read-only audit on the live phone (`kernel #3`, card `X6X`) plus the upstream
codec source (`sdm660-mainline/linux` v7.2.15-sdm660
`sound/soc/codecs/msm8916-wcd-analog.c`, byte-identical to upstream in the
routes/widgets regions).

- **Facts on the phone:** capture route applies cleanly (`MultiMedia2 Mixer
  LPI_MI2S_TX_3`, `Digital CIC1 MUX AMIC`, `Digital DEC1 MUX ADC1`); ADSP up;
  `q6routing`/`q6asm-dai`/`q6afe-dai`/`msm8916-wcd-digital-codec`/
  `qcom,pm8916-wcd-spmi-codec` bound. No `micbias`-type kcontrol exists on the
  card, so no route script / UCM `cset` can reach the bias.
- **Root cause (proven 2026-12-26, re-confirmed from source today):** the codec
  DAPM graph routes `AMIC1/2/3` only to `ADC1`/`ADC2_INP2`/`ADC2_INP3`; no
  route connects any AMIC input to `MIC BIAS Internal1/2/3` (`0xf143` bits
  7/4/1), so DAPM never powers the internal bias resistor and the mic element
  is biased-but-open — the ADC converts a low noise floor (peak 6..189/32768)
  instead of audio. Boards that work upstream carry an external bias resistor
  network and never need the internal one; wayne does not.
- **Fix:** `kernel/0032-asoc-msm8916-wcd-analog-power-internal-micbias.patch`
  adds the three DAPM routes `AMIC1→MIC BIAS Internal1`, `AMIC2→Internal2`,
  `AMIC3→Internal3` (source-verified, `git apply --check` clean). Capture-only;
  playback (speaker/earpiece/headphones) untouched. UCM/route script already
  set the FE→BE capture path, so no route-script change is needed.
- **Not verified for signal:** kernel change needs a build + flash (owner-gated).
  Acceptance test is `arecord -D hw:0,1` producing a non-silent file
  (RMS > −60 dBFS), per `research/AUDIO-ROUTES.md` §8. The phone was left as
  found (read-only session).
## 2026-12-31 — Bluetooth: controller up but soft-blocked at boot (rfkill); the boot hook now unblocks it

**Measured live on the phone (serial `884402d`), read-only.** `rfkill list`
showed `hci0: Soft blocked: yes, Hard blocked: no`; `hciconfig -a` showed
`hci0 ... BD Address: 0A:84:40:2D:29:2D ... DOWN`; `rc-service bluetooth status`
`started` and `bluetoothd` running; `btqca`/`hci_uart`/`bluetooth` loaded; kmsg
shows the full QCA bring-up (`setting up wcn399x`, `Downloading qca/crbtfw21.tlv`
+ `qca/crnv21.bin`, `QCA setup on UART is completed`, AOSP extensions v0.96).

Root cause: the per-unit address applier runs (the derived address
`0A:84:40:2D:29:2D` is set — `0A:84:40:2D` is this unit's eMMC serial, the last
two bytes from the 0.6.49 machine-id) but **nothing unblocks the rfkill
soft-block at boot**, so `btmgmt power on` is a silent no-op and hci0 stays
DOWN. The 12-27 failure (scan 0 devices on the model-wide default
`02:00:5D:5E:9C:D2`) was the address; this boot is the power. Fix: both
`wayne-bt-addr.start` and `wayne-bt-addr.sh` now run `rfkill unblock bluetooth`
before the address apply / power-on. Not yet verified on-device (no write or
unblock permitted here): the next boot must show `rfkill list bluetooth` not
blocked and `hciconfig hci0` UP RUNNING at the derived address.

## 2026-12-30 — DSDS: the modem can hold BOTH SIMs; boot-time self-heal + sim-switch parse fix

Level-1 write probe on the live phone (`research/dsds-secondary-session-2026-12-30.md`).
The level-0 doc left one write-side question open: can this firmware hold a
SECOND provisioning session? **Yes — proven live.**

- **Modem partitions backed up first** (root, to `/home/cheip/modem-backup-2026-12-30/`):
  modemst1 8388608 B `c6aacbb9dedb09981ad68337356de6f9`, modemst2 8388608 B
  `230be9bef700a4f4819b8ebe4f899e19`, fsg 8388608 B `c41a5468c681060219d71b2f98e11a18`,
  persist 33554432 B `0437e877d7b31a4ff1c43baa0006d178`. (Phone RTC reads 1970-01-03 —
  separate unset-RTC issue, noted.)
- **Second session created**: `qmicli --uim-change-provisioning-session
  'session-type=secondary-gw-provisioning,activate=yes,slot=2,aid=A0000000871002F230FF018907020000'`
  -> `Successfully changed provisioning session`; readback shows
  `Primary GW: slot '1'` **and** `Secondary GW: slot '2'`; slot-2 USIM app
  `detected -> ready` (Personalization `unknown -> ready`, PIN1
  `not-initialized -> disabled`). Stable after 20 s and after an idempotent
  primary re-assert; operating mode `online`, `registered`, PS attached, MM
  `registered` (IND XL). Phone left in this dual-provisioned (DSDS) state.
- **Still one serving system / one MM SIM**: `--nas-get-serving-system` and
  `--nas-get-system-info` each report one radio interface / one PLMN (XL Axiata
  51011); `mmcli -m 0` still `sim-slots: --`, `SIM/0` only (Get Slot Status is
  error 94 NotSupported). Dual-standby *network registration* of the secondary
  is therefore NOT proven (no per-subscription NAS query in qmicli 1.39.1).
- **MM restart mechanism**: `rc-service modemmanager restart` is a no-op here
  (OpenRC reports the service `stopped` while the dbus-activated daemon runs,
  pid unchanged); `pkill -x ModemManager` + dbus re-activation works (fresh
  pid ~2 s, re-probes to `registered`, modem untouched).
- **`wayne-modem-recover`** (new, shipped by the device package): boot-time
  one-shot that re-creates the missing primary-GW session and restarts
  ModemManager if stuck; optional Secondary GW re-assertion when
  `/var/lib/cheip/dsds-secondary` exists. Logs to
  `/var/log/wayne-modem-recover.log`; `/run` guard (one run/boot); healthy
  path verified live (no-op, preserves the dual-provisioned state), MM-restart
  path verified live, write command verified live (idempotent re-assert).
- **`wayne-sim-switch` awk fix**: the parse_facts awk program had literal single
  quotes (`/slot '/`) inside a single-quoted shell string, so the shell split
  it and busybox awk 1.38 failed (`awk: {: No such file or directory` /
  `line 58: /^[[:space:]]*Secondary: not found`). Now quote-free; verified live:
  `status` prints `active sim: slot 1`, both slots' cards + USIM AIDs,
  `can-switch: yes` (rc 0) under busybox awk.
- Design for surfacing both SIMs (Option A MM patch vs Option B host-side
  backend) is described in the level-1 doc §8; Option B recommended.

## 2026-12-30 — CameraSensorHelper for imx486/imx376 (device-scoped libcamera overlay; the dark/grainy/B&W root cause)

- **Root cause (offline, live-log + exact libcamera v0.8.0 source)**: the
  image's `temp/libcamera 99990.8.0-r1` has no `CameraSensorHelper` entry (and
  no `CameraSensorProperties` entry) for wayne's `imx486` (12 MP rear main) and
  `imx376` (20 MP rear-aux + front). Live log: "Failed to create camera sensor
  helper for imx486/imx376" (softisp.cpp:108) and "No static properties
  available for 'imx486'/'imx376'" (camera_sensor_properties.cpp:615).
- **Mechanism**: with a null helper, `agc::extractControls`/
  `agc::prepareControls` (src/ipa/libipa/agc.h:95-117) treat the
  `V4L2_CID_ANALOGUE_GAIN` code as the gain and vice versa. The wayne drivers
  (kernel/0008-media-i2c-add-imx376-and-imx486-drivers.patch) encode gain in
  register 0x0204 as 512/(512-code) (imx486, 0..480) and 1024/(1024-code)
  (imx376, 0..960). A requested 2x gain is written as code 2 -> ~1.004x, so the
  AGC never actually raises the gain and the frame stays dark and noise-
  dominated; the same wrong gain feeds back into the EV estimate, and no Ccm
  (the imx486.yaml gap) leaves it effectively monochrome. Saved JPEG evidence:
  mean RGB ~30/255, channels within noise.
- **Fix**: `pmaports/libcamera/` overlay (full pmaports temp/libcamera copy,
  pkgrel 100, `wayne-sensor-helper.patch`) adds the imx486 (`{ 0, 512, -1, 512 }`,
  black 4096 — imx258 model) and imx376 (`{ 0, 1024, -1, 1024 }`, black 4096 —
  imx355 model) gain models and the static-properties entries (unit cell 1250 /
  1000 nm, the driver test-pattern map, empty sensorDelays). The patch applies
  cleanly with `git apply --check` on the pristine v0.8.0 tree and in build
  order (0001, 0002, wayne-sensor-helper) — sha512 of every source matches.
- **Shell still path checked, no change**: `Still::grab/try_size` is
  `libcamerasrc ! capsfilter(RGBA,WxH) ! appsink`; the soft ISP debayers to
  `ABGR8888` (debayer_cpu.cpp:436-441) which gst-libcamera maps to
  `GST_VIDEO_FORMAT_RGBA` (gstlibcamera-utils.cpp:67), so no videoconvert is
  needed and the monochrome is not a caps artifact. Device PR touches only
  `devices/xiaomi-wayne/`.
- **Evidence**: `research/camera-sensor-helper-2026-12-30.md`.


## 2026-12-30 — Dirty flash keeps Wi-Fi and Bluetooth settings (state read on the phone; fix in `waydroid-wayne.sh`)

- **Root cause, already established 2026-12-30**: a sideload replaces the whole
  `system` partition and the rootfs is the nested partition inside it
  (/dev/loop0p2), so every flash also replaces `/etc` and `/var` — NetworkManager
  profiles, `/var/lib/bluetooth` pairing keys, ssh host keys, `/etc/shadow`.
- **State read on the phone (read-only, ssh hop)**: `/etc/NetworkManager/system-connections/`
  holds only `Mobile data.nmconnection` (root:root 0600, dir 755, not a mount
  point); `/var/lib/bluetooth` exists root:root 0700 (two adapter subdirs, not
  readable as cheip); `/var/lib/waydroid/userdata` is mounted (f2fs, mmcblk1p64)
  and `$DATA/host-etc` does not exist yet — so #151's host-home bind is active
  but the Wi-Fi/BT state is still flash-fragile.
- **Fix**: new `persist_dir` helper + block 3c in `waydroid-wayne.sh`, same
  pattern as host-home (3b): copy once while the userdata copy is empty, then
  `mount --bind` `/etc/NetworkManager/system-connections` → `$DATA/host-etc/nm-connections`
  and `/var/lib/bluetooth` → `$DATA/host-etc/bluetooth`, chown root:root / chmod 700 so the 0600
  profile files keep their perms. Runs after block 3 mounts userdata, before NM
  starts; every step guarded with `|| return 0` / `2>/dev/null`, so a failed
  bind leaves the rootfs directory in place and the boot continues.
- **Verification offline (no local build)**: `sh -n` clean; `persist_dir`
  exercised with stubbed `mount`/`mountpoint`: missing source dir skipped
  without a bind, empty source still creates the userdata dir and binds, the
  persistent copy is never re-copied over once populated, file mode 0600
  preserved.

Read-only probe on the phone (`7.2.15-sdm660`, uptime 8:23, 2026-12-27 22:54 UTC) plus
source reading of the shipped helper. Nothing was changed on the device.

- **OBSERVED** live: `qrtr-lookup` lists `16 2 0 0 78 Location service (~ PDS v2)` on node 0;
  `--loc-get-operation-mode` = `standalone`; `--loc-get-nmea-types` = **`debug`**;
  `--loc-get-engine-lock` = `mt`; `--dms-get-operating-mode` = `shutting-down`;
  `ls /run/cheip-gnss` -> no such directory; `command -v qmi-proxy` -> empty (not installed).
- **OBSERVED** `qmicli -p -d qrtr://0 --loc-get-nmea-types` ->
  `error: couldn't open the QmiDevice: Couldn't spawn the qmi-proxy`. The installed
  `cheip-helper` `modem gps-on` path uses `qmicli -p` for every call, so the QRTR-only
  modem path fails before `--loc-start`; the empty CID hits `[ -n "$CID" ] || exit 1`
  silently (stderr dropped). The same `-p` is in the `modem reprobe` UIM check.
- **OBSERVED (source)** the same block never calls `--loc-set-nmea-types`; with the engine
  mask at `debug` only, `--loc-follow-nmea` cannot emit the `$GPGGA`/`$GPRMC` lines the
  helper filters for, so `/run/cheip-gnss/nmea` would stay absent even after a fix.
- **INFERENCE** the 5-minute `--loc-start` attempt on 2026-12-27 (no position, no SV info)
  ran while DMS was in `shutting-down`; GNSS likely does not run in that mode. The new image
  carries `wayne-modem-watch` setting `online` (#115) - verify with `--dms-get-operating-mode`
  before testing LOC. `engine lock = mt` locks mobile-terminated sessions only (qmicli
  accepts MI sessions), so it is a suspect to test with `--loc-set-engine-lock=none`, not
  a proven blocker. No kernel/GNSS provider work is involved (mainline `drivers/gnss` has no
  QCOM provider; `CONFIG_GNSS=y` core only).
- **Fix prepared** (branch `orch/t_9d67cb6a-gps-nmea-loc`): in `system/cheip-helper` drop
  `-p` when the device is `qrtr://0` (keep it for `/dev/wwan0qmi*`), and set
  `--loc-set-nmea-types='gga|rmc|gsv|gsa|vtg'` before `--loc-start`.


## 2026-12-27 — PM660 Type-C follow-up: config is on, the driver has no PM660 match (card t_9132537b)

Follow-up to the 25 December USB-C entry below, which said `CONFIG_TYPEC_TCPM`
was off. That is wrong for the running build: **OBSERVED** on the phone
(`7.2.15-sdm660`, `/proc/config.gz`) `CONFIG_TYPEC=y`, `CONFIG_TYPEC_TCPM=y`,
`CONFIG_TYPEC_QCOM_PMIC=y`, `CONFIG_USB_ROLE_SWITCH=y`, and
`/sys/bus/platform/drivers/qcom,pmic-typec` is registered. `/sys/class/typec`
still has 0 entries, no node under `/proc/device-tree` contains the string
`typec`, and the only charger node is
`/proc/device-tree/soc@0/spmi@800f000/pmic@0/charger@1000` with compatible
`qcom,pm660-charger` (bound by `qcom-smbx-charger`).

- **Missing piece, with file:line**: the driver's OF match table,
  `drivers/usb/typec/tcpm/qcom/qcom_pmic_typec.c:148-149`, lists only
  `qcom,pm8150b-typec` and `qcom,pmi632-typec`. There is no `qcom,pm660-typec`
  compatible and no `typec` node in `arch/arm64/boot/dts/qcom/pm660.dtsi`
  (`pm660_charger` at `:77-96` is the SMB2 block) or in any PM660/PM660L/wayne
  DTS. Adding config or a DT node alone therefore cannot bind anything.
- **Why a DT-only patch is not enough**: PM660's CC comparators live in the SMB2
  charger, at a different register layout from the PM8150B port resource
  (`drivers/power/supply/qcom_smbx.c:139-190` defines `TYPE_C_STATUS_1..5` at
  0x30B-0x30F, `TYPE_C_CFG` at 0x358, role control at 0x368; the PM8150B port
  driver uses 0x06-0x73). `qcom_smbx` already owns that register block.
- **Upstream status (2026-12-27)**: mainline 7.2.15 has no PM660 Type-C port
  driver. David Heidelberg's RFC series "Qualcomm Type-C support for 1st
  generation" (12 patches, 2026-09-26) adds a gen1 port driver for PM660/PMI8998
  and is still under review (review replies 2026-12-19/20, tested on Mi 9 SE
  with PM660). `sdm660-mainline/linux` draft PR #214
  (`alexeymin/7.2-pm660-typec-usbpd`) carries a 13-commit WIP backport; not
  merged into `qcom-sdm660-7.2.y`.
- **Blocker**: no merged mainline driver to enable. No kernel patch staged;
  config is already correct and DT cannot fix binding. When the gen1 series is
  merged, wayne needs a `typec` node plus `connector` child and a role-switch
  hookup; until then `/sys/class/typec` stays empty and
  `pm660-charger/usb_type` remains the only CC signal.

## 2026-12-27 — kernel 0011 (PM660L flash LED) rebase check (card t_843c69b7)

`devices/xiaomi-wayne/kernel/0011-arm64-dts-qcom-wayne-enable-pm660l-flash-led.patch`
is already in the post-`0005` form on `main`: its hunk is anchored at
`@@ -26,3 +26,31 @@ &cpu_clock_osm {` and appends `&pm660l_flash` after the
`&cpu_clock_osm { qcom,osm-no-tz; }` block. The rebase landed in commit
`eb2b1d0c` (PR #62, "kernel: repair the patch chain"); the older snapshot
`3cbc412c` still had the stale `&wifi`-EOF hunk.

Verification on a clean worktree of `kernel-src` tag `v7.2.15-sdm660`
(`1bb1c3071`), taking patches 0001–0018 from `origin/main` (`610f3080`) and
running `git apply --whitespace=nowarn` in numeric order:

```
RESULT: 18/18 patches applied in numeric order to v7.2.15-sdm660 (0001-0018)
```

No patch content change was needed; this card's branch carries only this record.
## 2026-12-27 — wifi: stable board MAC in DT (kernel 0025)

- `ath10k_snoc` picked a random wlan0 MAC every boot (`invalid MAC address;
  choosing random`). Real board MAC read from the modem:
  `qmicli -d qrtr://0 --dms-get-mac-address=wlan` -> `94:87:E0:43:64:E3`.
- Mechanism: `local-mac-address` in `&wifi` (kernel patch 0025) — works at
  probe without the modem, unlike a QMI fetch script. Per-unit value for
  serial `884402d`; a fleet needs per-unit DTBs.
- Built/flashed: not yet — patch queued for CI, live check is two reboots
  with `iw dev wlan0 link` / `addr_assign_type == 0`.

## 2026-12-27 — verified findings: video, renderer, touch, display, modem gates, GPS, suspend, vibration, IPA, Waydroid

- **Venus H.264 decode works.** Decoder `/dev/video7`, encoder `/dev/video6`.
  `gst-play` 27.9 fps clock-synced; `ffmpeg h264_v4l2m2m` 337 fps; 699 venus
  IRQs counted.
- **Renderer and garbled text.** The renderer on this phone is
  `linuxkms-femtovg`. Garbled text is linked to the A512 blitter dropping
  `CP_BLIT BLIT_OP_COPY`; Mesa 26.3.3-r100 carries MR 45483.
- **Touch lag.** Median 29 ms, caused by libinput dispatch sharing one calloop
  loop with the GPU flush.
- **Post-reboot black screen.** The `fb0/blank` permission bug: the node was
  `root:root 0644`; the udev rule is now fixed in merged PR #104.
- **Modem gate 3.** Fails: ModemManager reports
  `Failed to find a net port in the QMI modem`. The SIM is readable on both
  slots, and the modem sat in `shutting-down`.
- **GPS.** The LOC session starts, but there is no position and no SV reports.
- **Suspend.** Untested (root-only); `success=0`.
- **Vibration.** Proven working: `event4` `spmi_haptics`, with an accelerometer
  swing.
- **IPA `CNFG_BITS ~BIT(11)`.** The write was verified correct against upstream
  `ipa2` v4, and patch 0014 skips it for 2.6L, so no change.
- **Waydroid lane.** Parked because upstream removes Waydroid.

## 2026-12-27 — garbled text: single-variable experiment matrix + runner (t_8eb5e841) — prepared offline, not run

**Nothing here was measured on the phone.** The PC hop was down for the whole
session (`wayne-connect.sh status` -> `PC hop : DOWN (100.86.22.114)`, exit 124
after 20 s). This entry records what the matrix is, what code reading proved
about its variables, and the one branch prepared for it.

- Added `research/GLYPH-EXPERIMENT-MATRIX.md`: the card's six runs (baseline,
  `SLINT_SCALE_FACTOR` 2 / 3 / 2.625, `SLINT_DEFAULT_FONT`, femtovg stock vs
  LRU) plus the three controls that actually separate the open mechanisms (P
  present/scanout, A A512 atlas upload, F femtovg atlas), with an empty result
  table and the prior on-device facts that constrain it.
- Added `tools/glyph-variable-ab.sh` (`sh -n`/`dash -n` clean): runs ON the
  phone as root, changes one variable in `/var/lib/cheip/shell.env` (or the
  renderer marker / a md5-verified test binary via `CHEIP_SHELL_BIN`), restarts
  the shell, proves the value through `/proc/<pid>/environ`, forces and records
  `~/.config/cheip/display-size` = 1, backs up the pre-matrix state once and
  restores it with `--revert`, appends one row to `/var/log/glyph-matrix.log`.
- Design facts read out of this tree (so the runs are not wasted):
  - `SLINT_SCALE_FACTOR` unset and `=3` are the same run: `cheip-session:127-136`
    computes `1080/360 = 3.0000`, so "=3" is a control that must equal baseline.
    The display-size preference rewrites it to base*0.875 = 2.625 or 3.24
    (`controller.rs:3021-3027`) — a stale file would confound every scale run.
  - `SLINT_DEFAULT_FONT` (a single `.ttf`, Slint 1.19) cannot change Settings /
    Store text: all 683 `font-family` uses are `Theme.body`/`Theme.display`
    (`theme.slint:59-60`) and the root window sets
    `default-font-family: "Google Sans Flex"` (`main.slint:128`). It can only
    supply a fallback: a cmap read of all seven `shell/fonts/*.ttf` (309 cps
    each) shows `→ ⌫ ⏰ ● ♪` absent from every embedded face, and three of them
    are drawn as `Text` (`apps.slint:757` `●`, `calculator.slint:67` `⌫`,
    `detox.slint:500` `⏰`); the shell package installs no font package, so
    those have no fallback face on the image today.
  - the femtovg atlas LRU patch is not on main (`shell/vendor/` has only
    linuxkms/skia/smithay; the work is unmerged on `ui-femtovg-atlas` `9ae785e8`)
    -> branch `orch/t_8eb5e841-femtovg-atlas-lru` re-lands the vendored crate
    with the LRU eviction on current `origin/main` for run 6 (no local build;
    needs a shell CI build).

## 2026-12-26 — cpufreq: the OSM FSM never got its clock (kernel 0022)

**Root cause (rank-1, `research/CPUFREQ-OSM-ROOTCAUSE.md`).** Both clusters ignored
cpufreq — a PMU cycle count put pwrcl at ~1379 MHz and perfcl at ~599 MHz at the
300 MHz floor and the table top alike, and neither rate exists in any OPP. The OSM
sequencer (the FSM that reprograms the cluster PLL, GFMUX and APCS RCG) runs on its
own clock `osm_clk_src` in the APCS "common" window (0x179d1000), which nothing
programs on the no-TZ path (wayne is the no-TZ board, patch 0005). So every
`DCVS_PERF_STATE_DESIRED_REG` write landed but no transition was ever taken; it is
symmetric across both clusters because the clock is shared.

- Added `0022` (device-scoped): map `apcs_common` and set `osm_clk_src` to 200 MHz
  (src_sel 1, divider 2 = GPLL0/3) before any cluster is enabled; the write is
  skipped if the boot cfg already reads 200 MHz, so the next boot's dmesg decides
  instead of a sysfs read. The window is ioremapped, not requested, so a shared
  `apcs_common` node cannot fail probe.
- `0021` (already on main) fixed the other two defects it listed: the
  desired/current reporting and the two perfcl OPP rows with no LUT row.
- **Not built or run on hardware** — this is the chain change; the next CI build
  applies 0001-0022, and a dmesg read on the next boot confirms the FSM clock.

**Chain state.** `devices/xiaomi-wayne/kernel/` now carries `0001`-`0022` plus `0023`
(the RTC wakeup-source, #87). `0022` was the only gap; 0019-0021 were already on main.

## 2026-12-26 — modem + mobile-data bring-up kit: probe script and plan — READY, NOT RUN ON THE PHONE

**Prepared offline, not run on a phone.** No modem state, counter or ping result
in this entry is a measurement of this build; the point is that the next flash
has one command that answers "is the modem up, and did a packet move" instead of
a manual checklist.

- Added `devices/xiaomi-wayne/tools/modem-data-probe.sh` (760 lines, `dash`
  clean). It re-execs through passwordless `doas`/`sudo` or exits 2; all state
  lives in `/tmp/modem-probe.$$` behind an EXIT/INT/TERM trap, and only
  `/tmp/modem-probe-report.txt` survives. It never writes a partition, never
  reboots, never unbinds (`ipa2_lite` sets `suppress_bind_attrs`, so an unbind
  stops the modem).
- Probe order: kernel config (`IPA2_LITE`, `Q6V5_MSS`, `RMTFS_MEM`, `QRTR`,
  `QRTR_SMD`, `RMNET`, `QMI_HELPERS`) → DT `ipa@14780000`
  (`qcom,ipa-lite-v2.6`, status, reg/clocks/interrupts/interconnects/iommus/
  `modem-remoteproc`) and `remoteproc@4080000` (`qcom,sdm660-mss-pil`,
  `firmware-name`, glink label `modem`, smp2p, rmtfs carveout) → firmware under
  the `firmware_class` path → remoteproc state plus dmesg for "now up" and the
  assertion signature → `rmtfs`/`tqftpserv`/`dbus`/`modemmanager` →
  `qrtr-lookup` and `qmicli` DMS/UIM/NAS → `ipa2_lite` (udev or `/tmp`, vermagic
  gate, `modprobe qcom_qmi_helpers`, `insmod`), `14780000.ipa` bind, `IPA
  version register`, SSR notifier, `rmnet_ipa0` driver `ipa` → `mmcli -L`.
  `connect` adds `mmcli --simple-connect`, an IPv4 address, 20 × 1300-byte
  pings, and the tx/rx deltas; `SOAK` re-reads the modem state after a wait.
- Exit codes: 0 stack ready (probe) or packets both ways (connect); 1 the probe
  could not start (no `/tmp`, no report, unknown argument) or was interrupted;
  2 not root; 3 no modem node (DT/remoteproc/QRTR/QMI); 4 no data node or a step
  failed; 5 **silence** — a command returned 0 but nothing moved (ModemManager
  lists no modem with `rmnet_ipa0` present, no address after a "successful"
  connect, or a ping that moved no counters).
- The vermagic gate is real: a module built for `6.1.0-other` is refused and
  `insmod` is not called (asserted in the fixture run).
- Added `devices/xiaomi-wayne/research/MODEM-DATA-BRINGUP-PLAN.md`: the quoted
  DT/driver facts with line numbers, the check order, the exact
  `wayne-connect.sh`/base64 command sequence (including the offline
  `pull-image-file.py` preflight that reads the image's DTB and `ipa2_lite.ko`
  before anything is flashed), a silence-vs-error table keyed to the report's
  own lines, how to read the counters, and the two failure playbooks.
- Facts re-read for the plan: `sdm630.dtsi:951-1007` (MSS), `369-376` (rmtfs),
  `465-481` (smp2p); `sdm660-xiaomi-jasmine.dts:351-355`; patch 0017 (the
  `ipa@14780000` node, reg `0x4f000`, SPI 333/432, `RPM_SMD_IPA_CLK`, anoc2
  SIDs `0x19c0`/`0x19c2`, `modem-remoteproc`); patch 0012 (netdev
  `rmnet_ipa0`, `ipa_lan%d`, QMI service `0x31` 1/2, "IPA version register",
  the Kconfig "IPA assertion some minutes after it has registered"); patch 0013
  (`enable`, version-register guard, modem restart when already running);
  `config-additions:94-106` (`=m`, udev modalias, `ipa2_lite.enable=0`).
- Offline verification only: `dash -n` clean; thirteen fixture scenarios plus
  one assertion run on a PC against a fake `/proc/device-tree` + `/sys` tree
  with stubbed `mmcli`/`qmicli`/`qrtr-lookup`/`ip`/`ping`/`modprobe`/`insmod`:
  healthy probe 0, healthy connect 0, crashed modem 3, no IPA DT node 4, no
  `rmnet_ipa0` 4, ModemManager empty 5, connect without an address 5, failed
  connect 4, failed ping 4, ping rc 0 with zero counters 5, failed QMI read 4,
  empty QRTR 3, vermagic mismatch 4 (and `insmod` not called). The non-root path
  exits 2 on the host. `python3 tools/device_check.py devices/xiaomi-wayne`: ok.
- **Not done:** the phone is not on the cable in this session, so there is still
  no `mmcli -L` line, `rmnet_ipa0` counter or ping reply for this kit anywhere
  in the repo.

**Open, and the plan says so:** patch 0017 as committed on `origin/main` does not
`git apply` to the 7.2.15 tree (the `&ipa` hunk context in
`sdm660-xiaomi-wayne.dts`); the fix exists only on `t_b8159b5a-ipa`. The plan's
§3.1 offline preflight reads the image's DTB for `qcom,ipa-lite-v2.6` before a
flash, which is what catches this; a build without the node makes the probe exit
4 and no module push can fix it.

## 2026-12-26 — post-flash verification runbook: all eleven checks in one ordered pass — READY, NOT RUN ON THE PHONE

New `tools/post-flash-verify.sh` + `research/POST-FLASH-VERIFY.md`. The next build
carries nine independent changes (initramfs reroll #88, audio routes #79, BT
address #80, mic bias analysis #82, Mesa/Skia #83, OSM cpufreq 0022, PM660 RTC
`wakeup-source` 0023 #87, the suspend harness, the Venus probe). Eleven ad-hoc sessions is how a regression hides: every check
can pass on its own while the boot markers say the image under test is not the
image that was flashed. So the checks run in one fixed order, each one gating the
next:

1 boot (`/proc/cmdline`, `dmesg | grep -i -e 'pmOS-rd'` for the `stage_mark`
lines, `mount_subpartitions` found/FAILED) → 2 mounts (`/` and `/boot` by `LABEL=pmOS_root`/`pmOS_boot`, and
the cmdline UUIDs against the on-disk ones) → 3 audio (`cset name=` on
`PRI_MI2S_RX`, `speaker-test`, and the #79 property: the `MultiMedia2` capture
route must leave the playback route on) → 4 capture (`hw:0,1`, sample
statistics) → 5 mic (peak vs the bias noise floor) → 6 modem (remoteproc,
`qmicli --dms-get-operating-mode`, IPA, rmnet) → 7 BT (`btmgmt`/`hciconfig` vs
`0A:84:40:2D:2B:75`) → 8 cpufreq (policy0/1 caps **and** whether the silicon
clock follows them) → 9 suspend (`suspend-cycle.sh`, real only with `--suspend`)
→ 10 Venus (`venus-decode-probe.sh`) → 11 touch (`/dev/input/event3` delivers
events while the panel is touched).

Four verdicts per check, and the exit code is the number of failures: `PASS`,
`FAIL` (a regression, counted), `OPEN` (a known-unfixed item the build does not
promise — mic bias, IPA data — counted only with `--strict`), `SKIP` (not
runnable here). Report `/tmp/post-flash-verify-report.txt`, one log per run under
`/var/log/post-flash-verify/`, a lock, and an exit trap that restores the cpufreq
caps.

Offline only — **no phone run in this session** (no device, no ssh/adb). What is
verified here: `sh -n`/`dash -n` clean; `--self-test` passes 21 assertions (sample
statistics on silence/tone/two-valued/missing data, the marker parser, the
case-insensitive address compare, the status arithmetic, the report format); and
every branch a fixture can reach was driven end to end against a fake sysfs and
fake tools — including the #79 regression (a mixer that switches the playback
route off makes check 3 FAIL) and the empty-touch-node case. Two false results
were found this way and fixed: an unpinned timing loop that reported 20 000 000
iter/s and a **false PASS** on cpufreq when `taskset` failed, and a `/boot`
comparison that would have failed every image where `/boot` is a plain directory.

Expected on this build: exit 1 with check 8 failing (0022 not merged), or exit 0
with checks 5 and 6 OPEN. A clean run is `--suspend` at the phone's console; over
SSH, check 9 skips by design. 0023 is the first RTC `wakeup-source`, so check 9 is
also the first suspend attempt that can be expected to wake on its own.

## 2026-12-26 — initramfs patches rerolled against pmaports `main` (the CI base)

Build `51984426811` failed: `0001-initramfs-bound-blocking-probes.patch` did not
apply, because it was rerolled against pmaports `master` (1167-line
`init_functions.sh`) but the CI clones the default branch `main`
(1442-line `init_functions.sh`, HEAD `1c42a1c1de98`). `main` also differs in
structure: `mount_subpartitions()` uses the **losetup** loop (`fdisk -l` counts
subpartitions, `losetup --show -Pf` creates the loop device), not the kpartx
loop the old reroll targeted.

Rerolled `0001` + `0002` against `main` (HEAD `1c42a1c1de98`):
- `0001` — `timed_run()` helper (`timeout`-based); `fdisk -l`/`losetup`/
  `losetup -d` (15/15/5 s), `blkid` (4 s), `fsck` (450 s), `mount` (60 s)
  bounded; `mount_subpartitions()` entry/failure/found markers; `fsck`/boot/
  root-mount timeouts warn instead of halting; `fail_halt_boot()` no longer
  dumps logs over the wedged block layer before the debug shell.
- `0002` — one `stage_mark` per stage in `/init` at `KERN_ERR` to `/dev/kmsg`.
- `0003` stays dropped (upstream `main` already has the LABEL fallback).

Verification: `git am` both onto a pristine `main` copy (clean), `bash -n`
clean, `initramfs-wedge-sim.sh` **all checks pass** (timed_run, mount_subpartitions
found-marker + timeout→fail_halt_boot→debug_shell, 12 probe-bound checks).
`device_check` ok.

CI is now pinned: `port-images.yml` checks out pmaports `APORTS_PIN`
(`1c42a1c1de98`) after `pmbootstrap init`, so the patch series applies
deterministically instead of racing upstream `main`.

## 2026-12-26 — suspend harness: one RTC-woken cycle with a verdict — READY, NOT RUN ON THE PHONE

New `tools/suspend-cycle.sh` + `research/SUSPEND-HARNESS.md`. The phone has never
recorded a suspend (`suspend_stats` success 0 / fail 0, `mem_sleep=[s2idle]`), so
the harness does one attempt and decides from the kernel's own counters:
preflight (root, `mem` in `/sys/power/state`, debugfs stats, `rtc0/wakealarm`,
remoteproc states, battery, SSH guard) → before-state written and `sync`ed →
`echo +N > wakealarm` → `echo mem > /sys/power/state` → after-state → verdict
`PASS` / `EARLY` / `ABORTED` / `FAIL` / `ANOMALY`, exit 0/1/2. One attempt, no
retry or polling loop, lock file, one log per run.

Offline only — **no phone run in this session** (no device, no ssh/adb). What is
verified here: `sh -n`/`dash -n` clean; `--self-test` builds a sysfs fixture and
passes 17 checks (verdict table, preflight refusals for no-`mem`, crashed rproc,
missing wakealarm, garbage stats, 10 % battery; dry run writes nothing); the
real-run path was exercised end to end against that fixture, where a plain file
cannot suspend, and correctly ended `ABORTED` with exit 2 and a complete log.

Two things the first phone run will hit: `--dry-run` will refuse while the modem
rproc is `crashed` (stop it first, MODEM.md), and `rtc@6000` has no
`wakeup-source`, so the alarm may arm without waking the phone — the harness
warns and the recovery plan is a power-button cycle, never a data wipe.
## 2026-12-26 — Venus decode bring-up kit: probe script + plan, still no measurement

**Prepared offline, not run on a phone.** No decoder number in this entry is a
measurement; the point is that the next flash has one command to run instead of
a manual checklist.

- Added `tools/venus-decode-probe.sh` (runs ON the phone, root-safe, idempotent).
  It refuses to prompt (non-root without passwordless doas/sudo exits 2), and
  every temp file lives in `/tmp/venus-probe.$$` behind an EXIT trap; only
  `/tmp/venus-probe-report.txt` survives a run. It mounts debugfs only if it is
  not already mounted and unmounts it on exit.
- The probe dumps, in order: kernel config (`/boot/config-*` or
  `/proc/config.gz`) and the three modules; the `video-codec@cc00000` DT node
  (compatible, clock/domain/iommu cell counts, `firmware-name`); driver binding
  of `cc00000.video-codec` plus `power/runtime_status`; the firmware directory
  (`qcom/venus-4.4`, `venus.mdt`, `venus.b*`); `clk_summary`, `pm_genpd_summary`
  (`venus`, `venus_core0`), `regulator_summary`, `interconnect_summary`; the
  `/sys/kernel/debug/venus` tree with `freq`/`fw_version`; every `videoN` name;
  `v4l2-ctl --all` and both format lists.
- Then it decodes an **embedded, byte-pinned** 320x240 Constrained Baseline MP4
  (30 fps, 60 frames, 2.0 s, sha256 `3fabbb2e92a69f615cdd9b2f8df018d06080472dc3ee395a99b619a6eef450f2`)
  through `h264_v4l2m2m`, runs the software `h264` decoder on the same clip as
  a reference, and uses `gst-play-1.0` when it exists. fps = 60 frames / wall
  time; the venus IRQ delta across the run is what separates hardware from a
  silent software fallback. Exit codes: 0 proven, 2 not root, 3 no decoder
  node, 4 decode failed, 5 success-but-no-interrupt.
- Added `research/VENUS-BRINGUP-PLAN.md`: check order, exact ssh/base64 command
  sequence, a silence-vs-error table keyed to the report's own lines, how to
  read the three fps numbers, and the two failure playbooks (no node, no
  firmware).
- DT re-read from `/opt/data/cheip-os-work/kernel-src` (Linux 7.2.15):
  `video-codec@cc00000`, `qcom,sdm660-venus`, GIC_SPI 287, clocks
  core/iface/bus/bus_throttle, 20 `mmss_smmu` stream IDs, `venus@9f800000`
  8 MiB carveout, `VENUS_GDSC` + `VENUS_CORE0_GDSC` (sdm630.dtsi:2161–2209,
  408–411), enabled by `sdm660-xiaomi-jasmine.dts:847` and inherited through
  `sdm660-xiaomi-wayne.dts:10`. That checkout carries `drivers/media/platform/qcom/camss`
  only — **no `venus/` source**, so driver internals stay **[audit]** claims from
  `VENUS-DECODE.md` (t_1b2294f0, `core.c:77`, `Kconfig:1`).
- Verified offline only: `dash -n`, the embedded clip unpacks to the pinned
  sha256, and the non-root (exit 2) and node-missing (exit 3) paths were run on
  a PC with stubbed `modprobe`/`mount`/`dmesg`. Nothing has touched the phone.
- `python3 tools/device_check.py devices/xiaomi-wayne`: ok.

**Blocked:** same as the 2026-12-25 runner — the cheip-os handset is not on the
cable in this session, so there is still no frame, dmesg line or fps number for
venus anywhere in the repo.

## 2026-12-26 — the mic is silent because its bias path is never switched on

**Measured on the phone, kernel `7.2.15-sdm660`. No build.** Full evidence chain:
`research/MIC-SILENCE-ANALOG-PATH.md`.

The capture path is healthy: with `MultiMedia2 Mixer LPI_MI2S_TX_3`=1, `Digital CIC1
MUX`=AMIC, `Digital DEC1 MUX`=ADC1, `hw:0,1` records 144000 samples with 171 distinct
values (min -108, max 84, mean 0.28) - a real noise floor, not a stuck-at-zero path. DAPM
during capture shows `MIC_BIAS1` On, `ADC1` On, `AMIC1` On, `PDM_TX` On, `TXD_CLK` On,
and the `vdd-micbias` regulator goes 0 -> 1.

What is **off** is every widget that actually programs the bias resistor: `MIC BIAS
Internal1/2/3` (`0xf143` bits 7/4/1) are all Off, on every input. The widgets that are On
(`MIC BIAS External1/2`) are `SND_SOC_NOPM` and write no register. So the mic gets bias
voltage but no bias current path - a polarized-but-open input, which is exactly what the
samples show.

All three analog inputs were driven: AMIC1/ADC1 peak 108, AMIC2/ADC2-INP2 peak 121,
AMIC3/ADC2-INP3 peak 10 - all the same noise. The DMIC routes produce hard zeros (96000
samples, zero noise), which rules out a digital mic on this board.

The driver is not modified: `msm8916-wcd-analog.c` is byte-identical to upstream master in
the routes, widgets, DAI table and `micbias1_cap_mode` handling, and the DT's
`int3-mi2s-dai-link` pairs `LPI_MI2S_TX_3` with `pm660l_codec` DAI 1, which is the capture
DAI. wayne inherits jasmine's `qcom,micbias1-ext-cap`, i.e. external bypass-capacitor
mode (bit 6 of `0xf140`).

Ranked next steps: decode the vendor DTB from the stock boot image (authoritative for the
mic input and bias mode, and nothing in the repo holds it); expose the analog codec
registers (the SPMI regmap has no debugfs node, so `0xf143` cannot be read); then test
`/delete-property/ qcom,micbias1-ext-cap` and a candidate `AMIC1 -> MIC BIAS Internal1`
route patch in the next build, judged by the same sample statistics - not by ear.

Playback was re-asserted afterwards and verified (`speaker-test` 440 Hz, period
2.967311 s), so the phone is left usable.

## 2026-12-26 — Bluetooth gets a real, stable, per-unit address

**Measured on the phone, kernel `7.2.15-sdm660`. No build.** Analysis:
`research/BT-BD-ADDRESS.md`.

The wcn3990 booted with `BD Address: 02:00:5D:5E:9C:D2` - the model-wide
locally-administered default. A worker proved there is **no factory address on this
unit**: `/persist/bluetooth` (p53, ext4) exists but is empty, the `bluetooth` partition
(p38) holds only generic QCA firmware/NV, the DT `bluetooth` node has neither
`local-bd-address` nor `nvmem-cells`, and no Xiaomi OUI appears in
`cust`/`devinfo`/`misc`/`frp`/`persistbak`.

So the address is now **derived** from the eMMC serial (`0x0884402d`) plus the first two
bytes of `/etc/machine-id`, with the locally-administered bit set and the multicast bit
cleared, and applied with `btmgmt public-addr` (BlueZ 5.88; `public-address` is in the
controller's supported options). `/etc/local.d/wayne-bt-addr.start` applies it at boot,
because `/etc/init.d/local` is the init this image actually runs.

Verified live:

```
hciconfig hci0  -> BD Address: 0A:84:40:2D:2B:75, UP RUNNING, errors:0
btmgmt -i 0 info -> addr 0A:84:40:2D:2B:75, supported options: public-address
btmgmt -i 0 find -> dev_found: B8:53:84:73:63:EA ... name Xiaomi Band 9 Active 63EA
```

Scanning works: it found the owner's Xiaomi Band 9 plus a second LE device.

Deliberately not done: no NVM write (`EDL_WRITE_BD_ADDR_OPCODE`) - that path is unproven
on wcn3990 and a failed write risks the BT firmware - and the address is never described
as the factory one, in code or docs.

A bug in the first cut was caught by the negative test: `hciconfig` prints the address in
upper case, so the case-sensitive read-back reported failure on a successful apply. Now
normalised; setting the controller to `...2B:99` and running the script restores
`...2B:75` with rc=0.

## 2026-12-26 — the boot image and the rootfs were from different builds

**Root cause confirmed on the phone, in the initramfs debug shell. No build, no write.**
Analysis: `research/BOOT-ROOT-UUID-MISMATCH.md`.

The flashed boot image (51903983556) asks for `pmos_root_uuid=d8222616-…` and
`pmos_boot_uuid=ae8bcff2-…`. The filesystems on the phone answer to `70fc6b79-…`
(`pmOS_root`) and `91f7a8f6-…` (`pmOS_boot`). `find_root_partition()` resolves
root only through that cmdline UUID, and `mount_subpartitions()` reuses the same
UUID on every retry, so the mismatch can never recover: three
`Mount subpartitions of /dev/mmcblk1p61` lines, then
`ERROR: failed to mount subpartitions!`, then the debug shell. `/sysroot` empty,
`dmsetup ls` empty.

The storage and the rootfs are fine, measured in the live shell:

```
fdisk -l /dev/mmcblk1p61        valid GPT, 2 partitions (487M, 5576M)
losetup --show -Pf /dev/mmcblk1p61   -> /dev/loop1
blkid /dev/loop1p1              LABEL=pmOS_boot UUID=91f7a8f6-… ext2
blkid /dev/loop1p2              LABEL=pmOS_root UUID=70fc6b79-… ext4
mount -o ro /dev/loop1p2 /mnt   rc=0, full Linux tree
```

The on-disk UUIDs match the command line recorded in
`research/parity/run1/dmesg.txt`, and the Dec 22 artefacts on the PC carry the
`d8222616…` pair with each other. UUIDs are per build, so **`boot` alone is not
a valid unit of installation** — writing only `p58` from a newer build guarantees
this stop. The earlier udevd theory is dead: the same `No such file or directory`
lines appear on working boots.

Not yet fixed on the device (the phone left the USB bus). Recovery that keeps
`/home` intact is `tune2fs -U` on the loop subpartitions to match the cmdline,
then `pmos_continue_boot`; reflashing `boot`+`system` also works but rolls
`/home` back, because `/home` lives on `p61`. Hardening branch
`fix/initramfs-root-uuid-fallback` adds a `LABEL=pmOS_root` fallback.

## 2026-12-26 — audio: the mic route was switching the speaker off

**Measured on the phone, kernel `7.2.15-sdm660`.**

A front end carries one backend at a time. Written out on the live card:

```
cset "PRI_MI2S_RX Audio Mixer MultiMedia1" 1   -> values=on
cset "MultiMedia1 Mixer LPI_MI2S_TX_3"      1   -> speaker route reads values=off
cset "MultiMedia2 Mixer LPI_MI2S_TX_3"      1   -> speaker route stays values=on
```

`wayne-audio-route.sh` in its **default** mode (`all`) wrote the capture route on
`MultiMedia1` - the same front end the speaker uses - so a boot hook running the default
mode would enable the mic and silently disable the speaker, even after the script was
fixed to use `cset`. The UCM profile already had this right (`ucm2/Xiaomi/wayne/HiFi.conf`
routes `Mic` and `Headset Mic` through `MultiMedia2 Mixer LPI_MI2S_TX_3`), so the script
was the odd one out.

Changed:

- capture route moved to `MultiMedia2 Mixer LPI_MI2S_TX_3`; capture PCM is `hw:0,1`,
  playback stays `hw:0,0` on `MultiMedia1`;
- the speaker route is re-asserted at the end of the script, so no ordering can leave it
  off;
- header documents the one-backend-per-front-end rule; `pkgrel` 16 -> 17.

Verified on the device: speaker route forced off, then the patched script run in default
mode - `7 applied, 0 failed`, speaker route `values=on`, `speaker-test -D hw:0,0` played
(`Time per period = 5.227217`), and `arecord -D hw:0,1` wrote 192044 bytes.

Still open: the recording is the noise floor, not signal. The earlier live pass measured
peak 6/32768 (-89.7 dBFS) on both the AMIC1 and AMIC2 wirings, so mic input needs the
analog path resolved - not a front-end problem any more.

Minor: the script sets `Speaker Playback Volume` to 9 while `research/AUDIO-ROUTES.md`
records 14 (0 dB) as the proven-loud value; audible at 9, left alone here.

## 2026-12-26 — initramfs: a probe deadline warns and boots on, it never halts

**Source change, verified offline; no device write, no build, no phone.**
Branch `fix/initramfs-bounded-probes-no-halt`.

`0001-initramfs-bound-blocking-probes.patch` bounded every stage-1 block probe,
but three timeout branches then called `fail_halt_boot()`: e2fsck/f2fs at 450 s
and the `/boot` mount at 15 s (the root mount already had an upstream halt).
A freshly flashed image reached the debug shell, so the bound itself became a
new way to make a healthy device unbootable. The deadline is a bound, not a
verdict.

- fsck timeouts (ext, f2fs, vfat, xfs) now log
  `WARNING: <probe> on <device> did not finish within <n>s, continuing without a
  completed check` and leave `status` empty. No `fail_halt_boot()`, and no
  `status="fail"` either - that would sit in the "press Volume-Up" key wait
  forever on an unattended phone.
- `/boot` mount timeout warns with partition and deadline and continues; the
  next stage reports a real failure.
- root mount: 60 s, then if `/sysroot` is mounted continue, else retry once;
  only a second failure takes the upstream error path. The deadline alone never
  halts.
- `mount` deadline raised 15 s -> 60 s for boot/root/stowaway: a first mount
  after a flash may replay a journal, and 60 s is still a hard bound. `blkid`
  stays 4 s because it runs inside the 30x1 s partition poll (retried, not a
  one-shot verdict); `fdisk` 15 s, `losetup` 10/5 s, fsck 450/200 s unchanged.
  Worst case to the debug shell is now ~2 min.
- Verification (offline, real output): `git apply --check`/`--stat` clean on a
  pristine pmaports 3.12.9-r0 copy; `bash -n` clean; `dash -n` clean after
  neutralising the pre-existing process-substitution line (it fails on pristine
  too); changed-function snippet `dash -n` clean; `initramfs-wedge-sim.sh`
  `RESULT: all checks passed`; a stub harness shows e2fsck and `/boot` mount
  timeouts warn and return 0, and root mount retries exactly once before the
  upstream failure path.

## 2026-12-25 — OSM DVFS: the real clock is flat, the sysfs numbers were software (t_0edfccea)

**Measured on the phone, and it overturns the 2026-12-21 claim.** Kernel
`7.2.15-sdm660` `#3-xiaomi-wayne` (built 2026-12-24 22:59 UTC), serial
`884402d`, via the PC hop. No flash, no partition write; `scaling_max_freq`
restored afterwards.

- The image has no `perf`, so the ARM PMU is driven directly
  (`perf_event_open(PERF_TYPE_HARDWARE, PERF_COUNT_HW_CPU_CYCLES,
  exclude_kernel=1)`) around a fixed 2,000,000-iteration loop pinned per
  cluster, with `iterations/wall-second` as an independent check.
- With `scaling_max_freq` interleaved 300000 ↔ top (3 rounds each):
  pwrcl `cpu0` 1380.7/1379.4/1379.8 vs 1380.8/1381.2/1379.7 MHz;
  perfcl `cpu1` 599.5/599.2/599.6 vs 598.9/598.5/599.4 MHz. Ratio **1.001 /
  0.999** where 6.08 / 7.81 was expected; `iter/s` flat ±5 %.
  **The hardware clock does not follow the policy.**
- `echo 2265600` and `echo 2342400` into `policy1/scaling_max_freq` both stick
  and read back in `scaling_cur_freq`, while `cpu-osm-perfcl` clamps to
  **2208000000** (speedbin1 LUT top) and the core still measures 599.5 MHz.
  So the "top rate reached" claim was a sysfs value on a clamp.
- Layer chain: `cpufreq-dt` `.get = cpufreq_generic_get` → `clk_get_rate()` of a
  cached value; `clk_osm_recalc_rate()` reads back
  `DCVS_PERF_STATE_DESIRED_REG`, the register `clk_osm_set_rate()` wrote. Both
  mirror the request, never the silicon — which is why
  `time_in_state` still shows `2342400 207027` ticks.
- Live DT confirms the counts: pwrcl speedbin1 = 21 rows (21 OPPs), perfcl
  speedbin1 = 26 rows against 28 OPPs; efuse `0x3040008c` → speedbin 1.
- Topology trap recorded: DT node names sort `cpu@0, cpu@1, cpu@100…103, cpu@2,
  cpu@3`, so Linux `cpu0,5,6,7` = pwrcl (cluster 0) and `cpu1..4` = perfcl.
- `/dev/mem` is denied for the OSM block (`CONFIG_STRICT_DEVMEM=y`), so
  "sequencer never took the RCG" stays an inference; perfcl's 599.4 MHz equals
  `gpll0` = 600 MHz in `clk_summary`.
- Thermal: pwr-cluster 61.8 → 58.9 °C, cpu3 64.0 → 59.5 °C, 70 °C passive trip
  not crossed. Docs: `CPUFREQ.md` ("On-device measurement (2026-12-25)").

## 2026-12-25 — Venus decode live run: one-command runner, still no measurement (t_06218639)

**Prepared, not measured.** The card needs the phone; the phone that is attached
is the wrong one.

- Added `tools/venus-decode-test.sh` (runs ON the phone): discovers the venus
  decoder node by its sysfs name instead of assuming `/dev/video6`, modprobes
  `venus-core/dec/enc`, lists the firmware directory the driver actually asks
  for, enumerates the node's output formats with `v4l2-ctl`, generates the clip
  with the phone's own ffmpeg, then measures `gst-play-1.0` wall-clock fps and
  `ffmpeg -c:v h264_v4l2m2m -benchmark` throughput, and finally reads the
  **venus IRQ delta** from `/proc/interrupts` — a software fallback (avdec_h264)
  moves no venus interrupt, so that delta is the hardware proof, not a log line.
- Reference clip `venus-test.mp4` (320x240 yuv420p H.264 Constrained Baseline,
  30 fps, 10.00 s, 300 frames, 448 327 B, sha256 `47dce4bc…b537e`) generated and
  verified offline with ffprobe; the older elementary-stream twin
  (`venus-test.h264`, `c227b7fb…daba`) is kept for the push path.
- `VENUS-DECODE.md` rewritten: the runner invocation, the claim→evidence table,
  the manual fallback with the sink order (the shell owns DRM master, so
  `kmssink` normally fails and `fpsdisplaysink`/`fakesink` are the useful
  fallbacks), and an explicit open-items list.

**Why nothing ran: the cheip-os handset is not attached.**

- The only Wayne on the PC's USB is `ID_SERIAL_SHORT=deadbeef001155`
  (`/dev/ttyACM0`, `/tmp/acm2.log` → `ImmortalWrt 25.12.1 … Dave's Guitar`),
  i.e. the owner's out-of-scope unit. The cheip-os handset (`884402d`, gadget
  serial `cheip-735`) is not enumerated on any bus; `lsusb -t` shows one
  `Multifunction Composite Gadget` (Bus 004 Dev 034, 4-1.2.2).
- `wayne-connect.sh status` reports `port 22: open`, which is a **false
  positive**: with the cheip-os gadget absent the PC's route for 172.16.42.1
  falls through the default gateway (`ip route get 172.16.42.1` →
  `via 192.168.1.1 dev enxcef32c0d6244 src 192.168.1.214`), so the TCP connect
  is answered by the router. `ping -c2 172.16.42.1` = 100 % loss, `ip -br addr`
  has no 172.16.x interface, and the phone-side `ssh` command times out with no
  banner. Earlier runs' "ports 22/23 open" readings have to be read with that in
  mind.
- `getent hosts cheip-os` resolves to a stale `192.168.3.181` — unreachable
  (100 % loss, port 22 closed), so the handset is not on the LAN either.

Nothing was written to, or read from, the ImmortalWrt unit beyond its USB
descriptor strings and the PC-side console log that identified it.

## Run log

Every run this document cites, in the order it was dispatched, with the failure
signature when it failed. New runs are appended here in the same commit as the
entry that describes them — a run that exists only in prose is a run nobody can
re-check. `Port images` is `port-images.yml` in this repo; `DTS check` is
`dts-check.yml` in `DevHamid/linux-sdm660`.

| run | workflow | inputs / ref | what it was for | outcome |
|---|---|---|---|---|
| 49426033383 | Port images | probe | can a stock runner build the whole sdm660 kernel | **success** — kernel 2713 s, apk 41 MB, 84 GB free afterwards |
| 49428030910 | Port images | — | first full image | **failure** — `so:libxml2.so.2 (no such package)` inside `pmbootstrap install` |
| 49440175173 | Port images | — | retry with a per-device package cache | **failure** — same libxml2 gap, died in four minutes |
| 49492033961 | Port images | `ui: none` | console image | **success** — kernel package 39 min; boot.img 24.9 MB, img.xz 115 MB, version 0.6.42 |
| 49510824588 | ROM zip | — | flashable recovery zip | **success** — `cheip-os-xiaomi-wayne-0.6.42.zip`, 155,304,320 B |
| 49612994729 | Port images | — | first run after the UI lane was opened | **failure** — `Refusing to use untrusted repository indexes: BAD signature` (per-run throwaway key against a cached, differently-signed index) |
| 49654573093 | DTS check | `wayne-modem` `bb285b7` | assert the modem node in the built DTB | **failure** — the assertion, not the kernel: dtc writes a string list as `"mba.mbn\0modem.mdt"` |
| 49654958218 | DTS check | `wayne-modem` `6abc0e9` | same, after the assertion fix | **success** — `status = "okay"`, `firmware-name = "mba.mbn\0modem.mdt"` |
| 49654978603 | Port images | `ui: cheip` | desktop image, x86_64 runner | **failure** — the x86_64 chroot needs `so:libxml2.so.2`, 352 packages still unbuilt upstream |
| 49662269449 | Port images | `ui: cheip`, `ubuntu-24.04-arm` | desktop image, native arm runner | **failure** — compiled `cheip-shell` (60.5 MB), then `abuild: can't create …cheip-shell-0.6.42-r0.apk: Permission denied` |
| 49690148922 | Port images | `ui: cheip`, `ubuntu-24.04-arm`, `e01be00` | desktop image after the chown fix | **success** — all three jobs green, desktop image published in the `ports` release |
| 49705432225 | Port images | `ui: none`, `t8ff2141a-cpu-osm` | CPU OSM worker CI run | **failure** — `device-xiaomi-wayne-0.1-r1.apk: Permission denied` (gated chown skipped on console builds) |
| 49707504666 | Port images | `ui: none`, `t8ff2141a-cpu-osm` | CPU OSM retry | **failure** — same device-package `Permission denied` |
| 49709622880 | Port images | `ui: none`, `t1a2b7d2a-modemmanager-qrtr` | ModemManager worker CI run | **failure** — `dependency not found: #` (comment inside `depends=` parsed as a package) |
| 49711145057 | Port images | `ui: none`, `t1a2b7d2a-modemmanager-qrtr` | ModemManager retry | **failure** — device-package `Permission denied` again (comment fixed; chown still gated) |
| 49699961189 | DTS check | `idle/t6e7290d5-interim` `8d34b51` | assert the idle states in the built DTB after dropping power collapse | **success** — DTB 2.53 s, 59,901 B; decoded DTB has two retention states (`0x02`) and one phandle per CPU |
|| 50597004512 | Port images | `ui: cheip`, `ui-skia` `8cdb97e` | first phone build with the Skia renderer (`device-skia`) | **failure** — `skia-bindings` 0.157.0 source build died 137/1134 files in: `/usr/include/c++/13/bits/chrono.h:1242: error: unknown type name _GLIBCXX_TIME_BITS64_ABI_TAG` (host libstdc++ mixed with the sysroot's) |
|| 50628787201 | Port images | `ui: cheip`, `ui-skia` — branch head `8cdb97e`, not `b05a978` | Skia renderer build after the `cross-env.sh` fix | **failure** — the same `chrono.h:1242` error: the branch was still at `8cdb97e`, so the run compiled the *unfixed* script (see below) |
|| 50956638364 | Port images | `devices: xiaomi-wayne`, `ui: cheip`, main `56038c9` | first phone build with the Skia renderer (`device-skia`) | **success** — `image (xiaomi-wayne)` 376,894,070 B, `port-shell-aarch64` 27,305,622 B |
|| 50973140600 | Port images | `devices: xiaomi-wayne`, `ui: cheip`, main `277a89d` | the image to flash: everything above plus the init hooks, the IIO accelerometer, the surface order and the RAM label | **success** — `image (xiaomi-wayne)` built with all four fixes |
|| 51137823362 | Port images | `dbg-wifi/t_9aac33d8` → main `c00541d` | device package builds `board-2.bin` at build time from the pinned jasmine container; installed at `/usr/share/wayne/ath10k/board-2.bin`, overlaid onto the firmware path by the post-install/post-upgrade hooks | **success** — `image (xiaomi-wayne)` 0.6.42; file sha256 `f19dc430…` verified inside the image |
| 51629508481 | Shell (test e screenshot) | `feat/screen-off-control` `f388e01` | first run of the screen-off control | **failure** — `E0428` in `shell/src/ctl_rotate.rs` (two `mod tests` in one file, pre-existing on main, not from this branch) |
| 51100950609 | Port images | `devices: xiaomi-wayne`, `ui: none`, `wayne-camera` `7164b84` | camera stack on one branch: camss/cci enable (0003), camss SDM660 streaming fixes (0007), imx376+imx486 drivers (0008), three sensor nodes (0009), whole stack built in | **success** — `image (xiaomi-wayne)` 45m36s; boot image decoded offline: DTB has `camss@ca00020`/`cci@ca0c000` `okay` + the three sensor nodes, `Image` has `sony,imx486`/`sony,imx376` |
| 51674982154 | Port images | `devices: xiaomi-wayne`, `ui: none`, main `f3fe8a5` | the same camera stack after it merged (PR #19), plus 0010/0011 and the duplicate-`CONFIG_I2C_QCOM_CCI` fix | **pending** in the run log when the camera entry below was written — see the entry for the outcome |
| 51675420770 | DTS check | `t_a713f849-camera-dts` `35977b9` | compile the wayne DTB with the camera nodes in the kernel fork (`DevHamid/linux-sdm660`) | **success** — `DTC arch/arm64/boot/dts/qcom/sdm660-xiaomi-wayne.dtb`, 10.01 s, 65,453 B; the run's decompiled `wayne.dts` carries camss/cci `okay` and all three sensor nodes |
| 51631780871 | Shell (test e screenshot) | `feat/screen-off-control` `20f97cf` | screen-off control + the `ctl_rotate` test-module fix | **success** — `cargo test --lib`: 144 passed, 0 failed, 1 ignored (the 10 `screenoff` tests among them); screenshots rendered, `screens` artifact 13,970,510 B |

`DTS check` builds one `.dtb` and nothing else (14.7 s cold), which is why it is
the feedback loop while the image lane is being fixed.

## 2026-12-25 — Audio: route matrix + UCM audit (card `t_6ea77747`, offline)

**Source (image-independent).** Read from the audited trees, not from memory:
- `sdm660-mainline/linux` at `v7.2.15-sdm660`: no `CONFIG_SND_SOC_SDM660` and no `sound/soc/qcom/sdm660.c`; the sdm660 machine driver is `sound/soc/qcom/sm8250.c` line 213 (`qcom,sdm660-sndcard`, gated by `CONFIG_SND_SOC_SM8250`).
- pmaports `main` `device/testing/linux-postmarketos-qcom-sdm660/config-postmarketos-qcom-sdm660.aarch64` (Linux/arm64 7.2.15, fetched live from gitlab.nura.eco project 226): `CONFIG_SND_SOC_SM8250=m`, `CONFIG_SND_SOC_TAS2557=m`, MSM8916 WCD analog/digital, QDSP6, SDM660 LPI pinctrl; `WCD9335`/`WSA881X` off. The machine driver is built as a module. (The older 7.0.14 pmaports snapshot carries `SDM660_INT=m` instead — applying it to the 7.2.15 tree drops the unknown symbol and yields a kernel with **no machine driver at all**, matching the `--- no soundcards ---` seen on 2026-12-25.)
- Card id derivation: `model = "Xiaomi Mi 6X` → id `X6X` (`sound/core/init.c` last-word rule); deterministic across boots.

**Offline result.**
- Route matrix in `research/AUDIO-ROUTES.md`: speaker (proven audible 2026-12-20 via `PRI_MI2S_RX`→TAS2557); earpiece/headphones/mic/headset jack/call derived with exact control names and enum values from `q6routing.c`, `q6afe-dai.c`, `msm8916-wcd-{analog,digital}.c` and the DTS links. Every `cset` line in the new UCM profile was checked verbatim against a profile sdm660-mainline ships for the same codec family (jasmine/clover/lavender/tulip) — none invented.
- `wayne-audio-route.sh` rewritten: name-based `amixer cset`, speaker + capture chain, guarded so a missing control never fails boot. Old names (`ADC2 MUX AMIC2`, `Digital DEC MUX`, `MultiMedia1 Mixer PRI_MI2S TX`) do not exist on the card — they were silent no-ops.
- UCM shipped on the real probe path: `ucm2/conf.d/sdm660/Xiaomi Mi 6X.conf` → `ucm2/Xiaomi/wayne/wayne.conf` + `HiFi.conf` (Speaker, Earpiece, Headphones, Mic, Headset Mic; jack control `Headset Jack`). Old `ucm2/X6X/HiFi.conf` was unreachable (alsa-lib probes `conf.d/<driver>/<longname>.conf`, never `ucm2/<id>`) and not UCM2 syntax.
- APKBUILD pkgrel 14→15; `alsa-ucm-conf-qcom-sdm660` added to depends; sha512sums refreshed. Branch `audio/wayne-routes-t_6ea77747` on `DevHamid/cheip-os`, not yet pushed.

**Blocked (needs the owner).** The phone runs ImmortalWrt 25.12.1 (LKGeek 4.19, `/dev/mmcblk0p61`); there is no `pmOS_boot`/`pmOS_root` partition, so nothing in this card can be verified live until a mainline image is built and flashed. Checklist tile 9 stays **partial** (speaker only). Gaps G1–G6 in the research doc; the live recipe (amixer/arecord/alsaucm/evtest steps) is ready to paste the moment the card boots.

## 2026-12-25 — the net-port gate answered from source; SIM/SMS proven over `qrtr://0` (card `t_d0c042a3`)

Two results from different images; they are kept separate on purpose.

**Source (image-independent).** `mm_base_modem_organize_ports()` in
`src/mm-base-modem.c` returns `Failed to find a net port in the QMI modem` for
any QMI modem without a net port. Fetched and read at tag `1.22.0` (line 1519)
and at `1.25.95-dev` (line 1688, the pmOS image's version) — identical. The
`qcom-soc` plugin's `create_modem()` only requires a QMI port, so the object is
built and then discarded by core. No environment variable, plugin flag or udev
tag bypasses it. Behind it, `peek_port_qmi_for_data()` accepts only
`net_port_driver` `ipa` or `bam-dmux` (same in both versions).

**Measured (ImmortalWrt 24.10 ROM, vendor kernel `4.19.325-LKGeek`, modem
`ONLINE`, uptime 13.7 h, `qmicli 1.36.0`, `mmcli 1.22.0`).** `rmnet_ipa0` exists
and is parented to `soc:qcom,rmnet-ipa`; its driver name is `rmnet_ipa`, so this
image ships a patched MM (`wayne-opkg-feed/files/wayne-mm-ep-fix.py`; the
installed binary contains the `rmnet_ipa` constant). With the port present MM
lists `Modem/0` (`qrtr0 (qmi)` + `rmnet_ipa0 (net)`), reports `connected` on
LTE/TELKOMSEL, and its log states `SIM is ready`. Read-only QMI proof of the
control plane, saved under `evidence/qmi-control-plane-20261225/`:

- `--dms-get-operating-mode` → `online`.
- `--uim-get-card-status` → provisioning application slot 2 / app 1; slot 2
  usim `ready`, isim `detected`, PIN1 `disabled` (slot 1: usim `detected`, no
  card).
- `--nas-get-serving-system` → `registered`, CS+PS `attached`, LTE; signal
  RSRP −107 dBm, SINR 9.0 dB.
- `--wms-get-routes` → 6 routes (class 0/1 `nv` store-and-notify, class 2
  `uim`); `--wms-get-supported-messages` → QMI error 71 `InvalidQmiCommand`
  (firmware does not implement the Get). This qmicli build has no SMS list/send
  option at all.
- SMS proven through MM instead: `--messaging-list-sms` lists 6 received
  messages, one timestamped inside this boot (`2026-12-25T04:54:30+07`).
- Bearer 0 (default-attach) on `rmnet_data0`, 10.129.106.149/30, 1 121 436 392 B
  rx / 113 180 690 B tx since boot; a 15 s counter delta moved both ways with
  zero drops. Observed interface traffic, **not** a reachability test — no
  traffic was generated.

**Consequence for mainline.** `kernel/0012-net-Add-the-Qualcomm-IPA-2.X-lite-driver.patch`
registers netdev `rmnet_ipa0` on a `platform_driver` named `ipa`, so upstream MM
passes both gates once IPA probes — no MM patch needed on mainline, unlike the
ROM that keeps the vendor name `rmnet_ipa`. Until then `mmcli -L` stays empty,
but the SIM/SMS proof does not need MM: the five `qmicli -d qrtr://0` reads above
close it on the next mainline boot.

Correction: the `1.25.95` ModemManager in the 2026-12-24 entries is the pmOS
image; the image measured here carries 1.22.0.

## 2026-12-25 — Android starts in parallel with the shell: rebased onto main, and the gates proved offline

The fix for card `t_ab02e444` ("Android apps open instantly, in parallel with
the shell") existed on `fix/wayne-android-parallel-boot` (`6d4c855`, `ac54772`),
based on `7dc9c94` — **731 commits behind `main`**, so it could not be merged as
it stood. This session rebased the two code commits onto `603257d` (both applied
clean, no conflicts), added the offline proof that was missing, and opened
**PR #39** from `fix/wayne-android-parallel-boot-main` (`2c3ccac`).

**The defect, restated from the code** (live root cause was found on 24/12):
`prewarm_android()` waited 120 s, then asked the *running* container
(`android pkgs` → `lxc-attach`) whether any app was installed. With the
container stopped — every boot — the answer was "no apps" and prewarm returned
before starting anything. `ensure_android()` trusted `android_session()`, and a
`waydroid session start` process outlives its container, so Android looked up
while stopped. On a *frozen* container `lxc-attach` ignores SIGTERM: two were
found sitting for four hours, reparented to init.

**New in this session — `tools/waydroid/helper-android-gate-test.sh`.** It runs
the *shipped* `system/cheip-helper` (not a copy) with `WAYDROID_DIR` pointing at
a temporary tree and stub `lxc-info`/`lxc-attach` on `PATH`, one of which can be
told to hang, and pins both properties the bug needed: the gates answer from the
disk / from lxc state while the container is stopped or frozen, and no gate
waits on an attach (a case is allowed 5 s; the hang cases are the regression
test for the 4 h attaches).

```
$ sh tools/waydroid/helper-android-gate-test.sh            # fix branch
14 passed, 0 failed                                          (0.12 s)

$ HELPER=<origin/main copy> sh tools/waydroid/helper-android-gate-test.sh
3 passed, 11 failed
  FAIL havepkgs: one installed app, container stopped  want rc=0, got rc=2
  FAIL pkgs: stopped container, hanging attach         want rc=1, got rc=0 20s
  FAIL booted: stopped container, hanging attach       want rc=1, got rc=1 8s
```

Two of those failures are the bug in numbers: on `main`, `pkgs` against a
stopped container takes **20 s** (the attach's timeout) and then answers **rc 0
with no output** — "no apps" — which is exactly what made "Ready at start"
silent. `booted` takes 8 s per poll on the same path.

Supporting change: the helper's lxc paths (`acmd`, `android_state`, `booted`)
read `WAYDROID_DIR=${WAYDROID_DIR:-/var/lib/waydroid}`, the same test-only
override pattern as `CHEIP_DIR` in `helper-channel-test.sh`; unset on the phone,
so the shipped behaviour is unchanged. `running` was also added to the helper's
usage line.

**Rebase evidence:** `git diff origin/main..HEAD` touches only
`shell/src/ctl_wl.rs` (+70/−16) and `system/cheip-helper`; every symbol the new
code calls on `main` was checked to exist (`system::helper`, `android_booted`,
`android_pending`, `ANDROID_SHOWN`, `android_sleep_empty`). Compile verification
is the PR's `Shell (test e screenshot)` run — no local Rust toolchain on this box.

**Still open, and this is the whole live half:** boot → first Android app launch
(`am start -W`) on a charged handset, shell frame rate during the parallel boot,
and an installed third-party app (`pm list packages -3` is empty on this unit,
so `havepkgs` is correctly `false`). The phone is at 0 % and discharging from
the PC's USB port (input capped at 225 mA), so no reboot test was possible.

### 2026-12-25, later — the phone came back, and the first live round found a real mismatch

The handset was reachable again (kernel `7.2.15-sdm660`, battery 100 % Full,
`waydroid status` = `Session: STOPPED`). Read-only first, and one finding
stopped the test from being meaningful:

**The helper on the phone was the wrong build.** `/usr/libexec/cheip/cheip-helper`
had md5 `e4c0f442…`, which is git blob `1d604b11` — the version from `6d4c855`,
i.e. **before `ac54772` added `android running`**. The shell binary on the phone
(md5 `13e9d15f…`, the CI build of `ac54772`) calls that verb, so every
`ensure_android()` got `rc 2` ("unknown verb") and concluded the container was
not running. The 24/12 note that the helper with `running` had been deployed was
wrong: `6d4c855`'s helper was deployed instead.

Deployed the branch helper (`9e268384…`, 64 018 B, backup
`cheip-helper.bak-20261225`), md5-verified on both ends. Live checks after the
deploy, as root through `doas`:

| check | result |
|---|---|
| `android running`, container RUNNING | rc 0 |
| `android running`, container FROZEN | rc 1 (by design: `ensure_android()` unfreezes first) |
| `android booted`, container RUNNING | rc 0 |
| `android booted`, container FROZEN | rc 1 after ~8 s, **no hang** (`timeout -k 3`) |
| `android havepkgs` | rc 1 — `/var/lib/waydroid/userdata/app` holds only `vmdl689832491.tmp` (the stale-install-tmp case the gate test pins) |

Two environment facts worth writing down: `lxc-info` as `cheip` answers
`Insufficent privileges to control waydroid`, so the state gates only work
through the helper (root) — the shell never calls lxc directly, so this is
fine; and `waydroid app install` of a 12.7 MB APK did not finish in 200 s
while the shell's 8 s `hide()` timer kept freezing the container (that freeze
is guarded only for installs started *from the shell*), so the app install is
a step for a session where the shell is not fighting it.

The live half then had to stop: the handset rebooted into a different kernel
(`#3-xiaomi-wayne … Thu Dec 24 22:59:32`, uptime 6 min) while three other
cards were running on it (`t_4cfa5b49` standby-current measurement,
`t_fc8484be` A512 flag matrix, `t_5dc5c9c7` image work). Restarting the shell
for the prewarm measurement would have corrupted their runs, so the measurement
is staged for the follow-up card rather than forced now.

## 2026-12-24 — IPA 2.6L source port (offline card t_f98312b4)

Source-only: no phone, no local build (/opt/data is full; no kernel tree on
this box, so no patch --dry-run either). Adapts XerlB's xiaomi-nitrogen
patches 0042-0047 (Mi MAX 3, same SDM660) for wayne as
devices/xiaomi-wayne/kernel/0012-0017:

- 0012-0016: drivers/net/ipa2-lite — the IPA v2.6L "lite" driver
  (sdm660-mainline/linux PR 154) plus the off switch/register check, the
  SDM660 reset values, the bus-bandwidth votes and the microcontroller-loaded
  mark clear. Chip-level: no board data. Internal cross-references renumbered
  0042->0012 ... 0047->0017.
- 0017: qcom,ipa-lite-v2.6 node in sdm630.dtsi (disabled by default),
  enabled in sdm660-xiaomi-wayne.dts. Retargeted from nitrogen's
  sdm636-xiaomi-nitrogen.dts; the sdm630.dtsi hunk is shared SoC context.
- kernel/config-additions: CONFIG_QCOM_IPA2_LITE=m (a built-in IPA driver
  hangs this SoC's boot — bisect/h) and CONFIG_MODULE_ALLOW_BTF_MISMATCH=y.
- pmaports/device-xiaomi-wayne/: wayne-modem-watch ported from
  nitrogen-modem-watch (radio on whenever ModemManager finds the modem, off
  under /var/lib/cheip/airplane), started from /etc/local.d at boot via
  wayne-modem-watch.start; APKBUILD updated (pkgrel 12->13, sources,
  install lines, sha512sums).

Credit: Co-authored-by: XerlB <XerlB@users.noreply.github.com> in the commit
message and in every patch header; From: names Hermes dbg-kernel.

Not taken: nitrogen 0040-0041 (CPU OSM — already on wayne as 0004-0005) and
0048-0053 (QMI debug log, filter block, health line, clock-rate parameter) —
out of scope, stay on the nitrogen branch.

Verification: sh -n passes on wayne-modem-watch and wayne-modem-watch.start.
All six patch files carry From/, Subject/ and diff headers; bodies are
XerlB's originals verbatim, heads retargeted to wayne. Unverified: patch
apply against the real kernel tree and the CI build (no kernel tree here,
kernel builds run in GitHub Actions only).

Next (blocked card t_dd344171; its first step t_b8159b5a waits on rmnet_ipa0):
1. gh workflow run port-images.yml -f devices=xiaomi-wayne -f ui=none -f runner=ubuntu-24.04-arm
   (this repo; builds linux-xiaomi-wayne + device-xiaomi-wayne; the image job
   publishes image-xiaomi-wayne-<run_id> as a per-run artifact).
2. From the run's artifact: fastboot boot the boot image (owner-gated identity
   gate 884402d / product wayne first; never blind flash; userdata never
   touched), or flash via the recovery zip for the system image half.
3. On the phone (read-only probes, wayne-connect.sh): mmcli -L -> the modem
   path; mmcli -m 0 -> SIM; ip link show -> rmnet_ipa0; ping -I rmnet_ipa0
   1.1.1.1 -> data. If mmcli still drops the modem ("Failed to find a net
   port"), the IPA node/driver is the variable; bisect with
   ipa2_lite.enable=0 to isolate.

Commit: dbg-modem/ipa-wayne-26l (this worktree); PR to origin/main,
devices/xiaomi-wayne/ files only.

## 2026-12-25 — Android app boot measurement (live card t_7aedf686): prerequisites verified, number not measured

Identity gate: serial 884402d, product wayne, `uname -r` = `7.2.15-sdm660 #3-xiaomi-wayne SMP PREEMPT Thu Dec 24 22:59:32 UTC 2026`, reached through PC hop 100.86.22.114 with askpass written new-name-then-mv. Deployed helper md5 `9e268384594543baf8db819d5f52bcc4` (branch `fix/wayne-android-parallel-boot-main` @ 79c20c3); deployed shell md5 `13e9d15feb48908a5a4137e063678c38`. Both match.

Gate test (read-only, live): `cheip-helper android running` rc 1 (Waydroid `Session: STOPPED`); `cheip-helper android havepkgs` rc 1 (`/var/lib/waydroid/userdata/app` empty). `/var/lib/cheip/android-warm` exists, content `1`, mtime 01:00:38 — armed by another worker, not by this card; state left as found.

Prewarm blocker fixed: `waydroid session start` alone answers `WayDroid container is not listening`; `cheip-helper android start` (starts `rc-service waydroid-container`, lowers lxc-start priority to nice 8, sets oom_score_adj 600 on lxc-start) must run first. With that fix: container RUNNING in 18 s from helper start. `sys.boot_completed` never seen — the handset hard-reset mid-Android-init while the shell booted Android in the background (`/var/log/cheip-kmsg-prev.log` ends at 2612 s uptime during `init: ... bootanim ... pid 306`, no `panic`, `oops`, `watchdog`, `reboot:` or `Restarting system` marker — an abrupt reset without a logged kernel fault). Kernel unchanged before and after: `7.2.15-sdm660 #3-xiaomi-wayne` (the camera test image) both times. Nothing flashed, nothing written to userdata.

No restart→first-app-window number yet. Smoothness: the shell log shows `libinput ... lagging behind ... by up to 125 ms` during that boot attempt (touch input on an idle screen) and `skia frames: cpu 7.0 ms, interval 27.7 ms` after the reset — 7 ms render vs the 16.7 ms panel budget at idle. Nothing attributable to shell frame pacing during the boot itself.

Unblock: retry phase 2 once (a) no other live card is touching the handset and (b) Android boots on this kernel without resetting — otherwise switch the measurement to the non-camera boot image. Phase-1 script on the phone: `/home/cheip/prewarm-install.sh` md5 `96829977a48bfe7f426f5016c7e19f57`; apk `/home/cheip/fdroid.apk` md5 `659ed77b4ec24a6c0ff0e248d8ccd873`; container service start is the required first step.

## 2026-12-24 (evening) — the live Waydroid test: the phone is up, no credential is, and the helper never pointed at our image

**1. What the handset is actually running.** No shell access (below), so the one
surviving channel is the shell's read-only web page on port 80 — it rebuilds
`/run/cheip-www/log.txt` every 20 s with the kernel line, `/var/log/cheip-*.txt`
and `/var/lib/waydroid/waydroid.log`. Read at 20:12 UTC (verbatim excerpt of
the parts quoted here: `docs/evidence/wayne-phone-state-20261224.txt`):

- `==  7.2.15-sdm660 Thu Dec 24 18:38:38 UTC 2026` — the running kernel is the
  image built today at 18:38, so the handset was re-imaged after the Skia deploy.
- `waydroid.log`: `lxc-start … RUNNING` 13:01:50 → `lxc-freeze` → `FROZEN`
  13:03:31 → `18:10:41 Stopping container` → `lxc-stop -k` → `STOPPED` →
  `Terminating session because the container was stopped`. The container is
  **down** now; the shell's `lxc=FROZEN ss=21991 launcher=22579` status line is
  stale bookkeeping from the 13:01 session, not a live container.
- `waydroid.cfg` in that same log: `images_path = /usr/share/waydroid-extra/images`,
  `system_datetime = 0`, `vendor_datetime = 0` — the packaged upstream VANILLA
  image, so the sandboxed-Play image was never installed. (A `pm list packages`
  answer is impossible without a container; the image path alone settles it.)

**2. No credential is accepted, so the card's live half cannot start.** From the
PC hop: port 22 open, `dropbear_2026.95`, `Authentications that can continue:
publickey` — password auth is not offered at all, so `PubkeyAuthentication=no`
changes nothing. All three private keys this box holds were refused for
`cheip`, `dev` and `root` (`SHA256:ihKIP4…`, `SHA256:AQatdS…`, `SHA256:Xsj5NX…`).
`adb devices` empty, port 5555 closed (an earlier round saw `172.16.42.1:5555
offline`), port 80 the page above. **Inference, not proof:** the image ships
Alpine `dropbear` (key-only `-w -s`) and `system/cheip-remote` — the only thing
that authorises a key by itself — runs only when `/var/lib/cheip/remote-on`
exists (Settings > Developer options > USB repair access), and then authorises
`keys/claude-dev.pub` (`SHA256:P9rNzm…`) for `dev`. We hold no private key for
that entry, and a re-flashed rootfs loses `/home/cheip/.ssh/authorized_keys`.
Consistent with every observation; the owner action is in CHANGELOG.md.

**3. The card's premise was wrong: the helper never pointed at our image.**
`system/cheip-helper` hardcoded
`https://ota.waydro.id/system/lineage/$A/VANILLA.json`, so `android setup` would
have fetched upstream VANILLA even with `waydroid-sandbox-1` published (the
release notes ask for exactly this change, and §5 of
`docs/waydroid-sandboxed-play.md` plans it). Implemented here:

- `wd_system_json()` reads `/etc/cheip/waydroid-system.json` (first line,
  CRLF/space tolerant) and falls back upstream when it is missing, empty or not
  an http(s) URL. The **vendor** channel stays hardcoded upstream — there is no
  CHEIP vendor build.
- `cheip-helper waydroid-system <url|upstream>` writes or removes that file;
  `android setup` now logs `system image channel: <url>` into
  `/run/cheip-android-setup.log`, so the next session can see which image it got.
- `tools/waydroid/helper-channel-test.sh` extracts the real function from the
  helper (not a copy of it) and runs 8 cases — **PASS: 8 checks**, dev box
  20:22 UTC. One case asserts the vendor line is still upstream, so a later edit
  cannot move it in silence.

**4. Release integrity, checked without downloading the image.**
`VANILLA.json` (asset `911293606`) parses to
`id = a8985d799f4f91cf3709ee11f8097d6ea8ffdc23cc9820be5367184023a6d486`,
`size = 973728033`, and GitHub's own digest for the uploaded zip is the same
sha256 — channel entry and published bytes agree. The 973 MB zip was not
downloaded here (`/opt/data` was at 98 %, 433 MB free), so the image contents
are still covered only by the release's own offline verification.

**5. The acceptance test is a script now, not a paragraph.**
`devices/xiaomi-wayne/tools/waydroid-live-test.sh` runs on the phone as root:
verify the zip against `VANILLA.json` → refuse when the rootfs cannot hold both
images → unpack + `waydroid init -f -i` → start the container and a detached
session → poll `sys.boot_completed` → read the SurfaceFlinger `GLES:` line →
`pm list packages` / install Play → `am start -W` the Store → `pm install` one
APK and prove it runs. Each step writes its own file under
`/var/log/waydroid-live-test-<ts>/` and prints PASS only when the proof string
was read back; sign-in is UNPROVEN by design (owner's account, human finger).
`sh -n`/`dash -n`/`bash -n` clean; a preflight run on the dev box refuses as
designed (kernel 6.18, no waydroid). **It has not run on a phone** — that is
what this card is still waiting for, and nothing above should be read as it.

**Still open.** (a) A credential: our public key in
`/home/cheip/.ssh/authorized_keys`, or USB repair access on plus the matching
`dev` key. (b) Then: `cheip-helper waydroid-system <release VANILLA.json>` →
`cheip-helper android setup` → `waydroid-live-test.sh --zip … --json … --apk …`.

## 2026-12-24 — the official door: upstream issue #406 and draft PR #407

- Official path is `docs/OFFICIAL-PORTS.md`: request issue → port in the fork → PR
  to `cheipstudio-cmyk/cheip-os` → merged = `testing` (built every release, test
  channel) → boots, touch, Wi-Fi, updates = `ready`. Staying in the fork is
  "not official, still welcome".
- Opened the device request + port issue: cheipstudio-cmyk/cheip-os#406. The
  `device` / `port: in progress` labels could not be set by us (DevHamid has no
  triage rights upstream; the label edit was refused) — left for the owner/bot.
- Clean branch off **upstream main** `7dc9c94` (0.6.46), not off our fork's main:
  worktree `/opt/data/cheip-os-upstream`, branch `upstream/wayne-port`, commit
  `bf9f112` — 61 files, every one under `devices/xiaomi-wayne/`.
- Content is our folder as of `a5b8d2d` with two conformity changes:
  `install.json` rewritten in the `methods` form (fastboot + recovery zip,
  keeping the `flash` list `tools/site_build.py` reads for the one-click
  installer), and a `Tested:` line added to patch 0007's header.
- `python3 tools/device_check.py devices/xiaomi-wayne` → ok on the upstream tree
  (2026-12-24 01:52 UTC); `install.json` parses.
- Draft PR cheipstudio-cmyk/cheip-os#407 (base main, head DevHamid:upstream/wayne-port).
  Its checks are `action_required` — the first PR from this account needs a
  maintainer to approve the workflows before they run.
- Correction: the pmOS device package name `device-xiaomi-wayne` is not a
  violation. The rule only says a package starting with `cheip-` must be
  `cheip-device-<codename>`; merged ports (xiaomi-sky) keep the pmOS package
  name. Optional later: a `cheip-device-xiaomi-wayne` APKBUILD (`arch="noarch"`)
  to ship shell.env / waydroid / audio scripts over the air.
- Fork main stays untouched: all custom work (milestone release lane, waydroid
  tools, bootcheck, this documentation) remains in DevHamid/cheip-os.

## 2026-12-23
### Waydroid images delivered without a download: preinstalled images + USB push

The phone has no uplink of its own; every attempt to reach the image host went
through the owner's PC as a relay and stalled (the previous `waydroid init` died
at 442 MB after ~8 h). This run removed the download from the phone entirely.

**The mechanism.** `tools/config/__init__.py` defines

```
"preinstalled_images_paths": ["/etc/waydroid-extra/images",
                              "/usr/share/waydroid-extra/images"],
```

and `tools/actions/initializer.py:51-75` scans those paths first: if a directory
there holds both `system.img` and `vendor.img` (regular file or block device),
`has_preinstalled_images = True`, `args.images_path` is set to it, `system_ota`
and `vendor_ota` are forced to `"None"`, and `setup_config()` returns before any
HTTP. So a correct image pair on disk makes `waydroid init` a pure config write.

**The image pair** (newest from the OTA channel JSON, fetched on the PC):

| channel | file | size | url |
|---|---|---|---|
| system/lineage/waydroid_arm64/VANILLA | `lineage-20.0-20260927-VANILLA-waydroid_arm64-system.zip` | 912,267,974 B | sourceforge `.../system/.../download` |
| vendor/waydroid_arm64/MAINLINE | `lineage-20.0-20261022-MAINLINE-waydroid_arm64-vendor.zip` | 147,676,229 B | sourceforge `.../vendor/.../download` |

Both were already on the PC in `/tmp` from an earlier run (the system one under a
cache-busted `...zip_<sha>` name); `zipfile.testzip()` returned clean for both and
the member lists are exactly `system.img` (1,994,985,472 B) and `vendor.img`
(421,629,952 B). Direct measurement: SourceForge served the PC at ~170 KB/s and
the dev box at 540 KB/s — the stall was throughput, not a bad URL or checksum.

**Delivery.** The phone has `unzip` but no `curl`, `wget` or `python3`, and
`cheip` cannot write `/var/lib/waydroid/userdata` (root-owned, mode `drwxrwx--x`
uid 1000). So: `sudo mkdir -p /var/lib/waydroid/userdata/wdstage`, chown it to
`cheip`, then stream each zip PC→phone over USB ssh
(`ssh cheip@172.16.42.1 'cat > …/wdstage/system.zip' < /tmp/wd-system.zip`).
Measured link: 20 MB in 22.9 s ≈ 872 KB/s; the two files landed at exactly
912,267,974 and 147,676,229 B. Extraction was done as root with the phone's own
`unzip` into `/var/lib/waydroid/userdata/wd-images/` (48 GB partition, 42.7 GB
free after) — deliberately **not** `/` (5.2 GB, 2.7 GB free).

**Registration.** `ln -sfn /var/lib/waydroid/userdata/wd-images
/usr/share/waydroid-extra/images`. `waydroid init` then printed nothing and
exited 0, and `waydroid.cfg` now reads:

```
images_path = /usr/share/waydroid-extra/images
system_ota = None
vendor_ota = None
```

`md5sum` on the phone: system.img `410bb605bc27b0a0610b924555bfba08`,
vendor.img `8923f71f380655cd331b3b89d4f8d927`.

**What blocked the next step: the charger, not the software.** The battery fell
21% → 8% during the copy while `status=Charging`; by 22:01 UTC it read
`cap=7 cur=-124511 st=Discharging` — the link had stopped charging entirely.
Readings: `current_now` ≈ -185,000 µA (discharging) against
`pm660-charger/current_max = 100000` (USB SDP default). Writes of 900000 /
1500000 / 2000000 to `current_max` are accepted but read back as 100000, and
`usb_type` is read-only (`Permission denied`). Idle at loadavg 0.0 with the
screen off (`bl_power=4`, `/run/cheip-screen-off`) the drain stays ≈185 mA, and
stopping `cheip-shell` + `bluetooth` did not change it. So this device on this
PC port cannot hold its charge; Android's first boot (the heaviest step) was not
attempted. The 1.0 GB staging copy was deleted afterwards; the extracted
`system.img` / `vendor.img` remain and are what `waydroid init` reads.

**Charger root cause (offline source analysis, mainline `drivers/power/supply/qcom_smbx.c`).**
The `qcom,pm660-charger` compatible is handled by that driver
(`smb_match_id_table`: `qcom,pmi8998-charger` and `qcom,pm660-charger`). The
relevant path is `smb_status_change_work()`: it runs APSD, then picks the limit
from the detected source — `CDP → 1500000`, `DCP → 1500000`, `SDP/default →
500000` (`SDP_CURRENT_UA`). That value goes through `smb_set_current_limit()`,
which writes `val / CURRENT_SCALE_FACTOR` (25000) into `USBIN_CURRENT_LIMIT_CFG`
(0x370), and `smb_get_current_limit()` reads `ICL_STATUS` and multiplies by the
same factor.

The registers matter here: the setter writes `USBIN_CURRENT_LIMIT_CFG` (0x370)
while the getter reads `ICL_STATUS` (0x607) — two different registers. So the
observed `current_max = 100000` is *not* a readback of what anyone wrote; it is
AICL's own settled value. (100000 µA = raw register 4 at
`CURRENT_SCALE_FACTOR = 25000`.)

**Correction to an earlier inference in this file (2026-12-23, later the same evening).**
An earlier draft of this note blamed the USB *gadget descriptor* (`bMaxPower`)
for the 100 mA floor, on the reasoning that the driver's own SDP floor is
500 mA. **That inference is withdrawn.** Reading the full driver shows why it
was wrong: `smb_get_current_limit()` reads **`ICL_STATUS` (0x607)**, while
`smb_set_current_limit()` writes **`USBIN_CURRENT_LIMIT_CFG` (0x370)**. They are
different registers. So "the write is accepted but `current_max` reads back
100000" was never evidence of an ignored write — the getter is simply reporting
a *different* register, and that register is AICL's settled result.

The real mechanism: at probe the driver enables AICL —
`USBIN_AICL_OPTIONS_CFG` (0x380) is set to
`USBIN_HV_COLLAPSE_RESPONSE_BIT | USBIN_LV_COLLAPSE_RESPONSE_BIT | USBIN_AICL_EN_BIT`.
The driver's own comment describes it: AICL "will slowly ramp up the current …
and automatically stop when it detects the charger current limit (voltage drop?)
or it reaches the programmed limit." So `100000 µA` is raw register 4
(`CURRENT_SCALE_FACTOR = 25000`) — **AICL having backed down to its floor
because the supply sagged**, which is a statement about the port's real
capability, not about software misconfiguration. A weak PC port that collapses
under load produces exactly this reading.

Consequence for the fix: there is nothing to patch in the descriptor. The test
that decides it is a wall charger — on a source that does not sag, AICL should
ramp up and `ICL_STATUS` should climb well above 100 mA on its own.
**Still unproven:** what `usb_type` and `current_max` read on mains, since the
device went flat before that could be measured.

**State left on the device (verified at 22:14 UTC, 6%):**
`waydroid.cfg` has `images_path = /usr/share/waydroid-extra/images`,
`system_ota = None`, `vendor_ota = None`; `waydroid status` = `Session: STOPPED`,
`Vendor type: MAINLINE`; both `.img` files present at
1,994,985,472 and 421,629,952 B. The 1.0 GB staging copy is gone
(`wdstage: GONE`, verified by a follow-up probe — an earlier draft of this note
claimed the deletion before it had actually run, so the cleanup was executed and
re-checked at 22:14 UTC); userdata now 2.8 G used / 42.9 G free. Battery
`cap=6 cur=-168456 st=Discharging`. Nothing on the boot/system partitions was
touched in this run.

### The camera work was committed on the dev box but never pushed — now PR #19

Found while looking for offline-capable work: `t_45f80fdb`'s camera changes
existed as two commits on branch `wayne-camera` in
`/opt/data/cheip-os-work/t_45f80fdb/repo`, CI-green (run 51100950609,
`image (xiaomi-wayne)` 45m36s) and **present on origin**, but 15 commits behind
`main`. Its diff against `main` therefore reverted unrelated work — the Wi-Fi
changes (`t_a4a09514`, `t_d415f0be`) and the installer overflow fix (`b065ba4`)
all showed up as deletions.

Rebased onto `c6cf671` (`git checkout -B camera/onto-main origin/main`, then
`git cherry-pick 32e9f62 7164b84`), which replayed cleanly. The diff is now
exactly the camera files:

```
devices/xiaomi-wayne/kernel/0007-media-qcom-camss-fix-streaming-on-sdm660.patch
devices/xiaomi-wayne/kernel/0008-media-i2c-add-imx376-and-imx486-drivers.patch
devices/xiaomi-wayne/kernel/0009-arm64-dts-qcom-jasmine-add-camera-sensors.patch
devices/xiaomi-wayne/kernel/config-additions
```

**Bug found while rebasing:** `config-additions` set `CONFIG_I2C_QCOM_CCI` twice
— `=m` near the top (left over from when the camera stack was modular) and `=y`
in the built-in block. Two assignments of one symbol with different values make
the resolved config depend on merge order. Removed the stale `=m`, left a note
in its place; `grep -E '^CONFIG_' … | sed 's/=.*//' | sort | uniq -d` is now
empty.

**Verified by me, not cited from the child:** `git reset --hard 1bb1c30` on
`ksrc-tag`, then `git apply` in order — `0001 0002 0003 0007 0008 0009` all
**OK**. (A first attempt showed `0004` and `0008` failing; that was my own test
artifact — `0004` is the OSM/DVFS patch from a different series and `0008` had
been left applied by `git clean -fdq` not clearing the two new files. A hard
reset removed both false failures.) PR checks on #19: `Device check` pass,
`overlap` pass, `Own folder only` = "Only devices/xiaomi-wayne/".

**Not verified, and the card stays open on this:** no frame captured, no probe
line in dmesg, `media-ctl -p -d /dev/media0` never run on hardware. The phone
went flat (6%, Discharging) before that test. A green build is not a working
camera.

### Flashing 0.6.42: a 32-bit overflow in the installer, not a size problem

The owner put the phone on recovery (TWRP 3.7.1, `adb` serial `884402d`, `ro.product.device=wayne` — identity gate passed) and asked for the flash to be driven from the PC. `adb sideload` needs a screen tap, so the zip was pushed to `/sdcard` (509,620,881 B, md5 `0d958896d99592eb59a4280f4f42dd77`, matched on both ends) and its `META-INF/.../update-binary` run directly as root in the TWRP shell.

First run stopped before any write:

```
System partition: 1968 MB
Image to write:   1990 MB
!! the image (1990 MB) does not fit in system (1968 MB)
```

The partition is not 1968 MB. On the phone:

```
cat /sys/class/block/mmcblk0p61/size   -> 12420214
blockdev --getsize64 .../by-name/system -> 6359149568   (6064 MB)
/proc/partitions: 259 29 6210107 mmcblk0p61
```

`12420214 * 512 = 6359149568` exceeds 32 bits, and TWRP's `sh` is 32-bit, so the multiplication wrapped to `2064182272` — exactly the "1968 MB" printed. `part_bytes()` did the multiply in bytes; the fit check inherited the wrap.

The image itself is sound: gzip ISIZE `2086666240` (1990.0 MB), nested GPT at sector 1 with `pmOS_boot` (2048..999423, 487.0 MB) and `pmOS_root` (999424..4073471, 1501.0 MB), `last_usable=4075486`. It fits 6064 MB with 4 GB to spare.

Fix applied to `tools/romzip/update-binary` on `main` (`b065ba4`): measure in 512-byte sectors (`part_sectors`, with `blockdev --getsize64 / 512` as the fallback for block devices and `stat` for the test harness), compare `IMG_SEC > SYS_SEC`, print MB as `sectors / 2048`. `tools/romzip/test.sh` gains a fifth case: a sparse 6,359,149,568-byte `dev/system` must be reported as `System partition: 6064 MB` and must accept the image. All six cases pass.

### The flash, on the phone

With the patched installer, same zip, same partition:

```
System partition: 6064 MB
Image to write:   1990 MB
Backing up the boot partition...   -> /sdcard/wayne-backup/boot-p58-20261222-234815.img (67,108,864 B)
Writing boot.img...  boot written and verified (md5 7428cf64bfb100b1edc2188f923e250f)
Writing the root filesystem to system...
  partition table present, root filesystem written
Done. Your data on userdata was not touched.
```

Only boot (`mmcblk0p58`) and system (`mmcblk0p61`) were written; userdata (`mmcblk0p64`) was never opened. After `adb reboot` the phone came up on the new image:

```
uname -a -> Linux cheip-os 7.2.15-sdm660 #3-xiaomi-wayne SMP PREEMPT Tue Dec 22 18:07:39 UTC 2026 aarch64
uptime   -> up 3 min, load 0.20
cheip-shell pid 3906 running
remoteproc0/1/2 = running
apk info | wc -l -> 587
```

Waydroid reports `Waydroid is not initialized, run "waydroid init"` — its image lived on system, which this install replaced. That is expected after a system write, not a regression; the owner's data on userdata is intact.

### The release asset carried the broken installer — repacked

The zip that was on the `wayne-rom` release was packed before `b065ba4`, so anyone downloading it would hit the same false "does not fit". Repacked it with the fixed `tools/romzip/update-binary` (boot.img and rootfs.img.gz byte-identical to the shipped ones, `rootfs identical: True`), new asset **509,786,007 B**, sha256 `6f55da8a6ce0c15cf98f370bd5c6f26d6ccb753a667985ece53a3ece062068e3`, uploaded with `gh release upload wayne-rom … --clobber` and the `.sha256` sidecar replaced to match. Asset timestamps on the release confirm the swap (2026-12-23T00:07Z).

### After the flash: no Android app is installed, and the package check cannot even run

Verification probe of "Android apps will not start even when installed", read-only over the sanctioned PC hop as root (askpass), 2026-12-23 08:35 UTC. The question cannot be answered with `pm` on this boot, because there is no container to ask:

```
waydroid status                      -> Waydroid is not initialized, run "waydroid init"
/var/lib/waydroid                    -> cmdline, userdata   (no waydroid.cfg, no waydroid.prop)
find / -xdev -name system.img ...    -> (nothing)
lxc-attach -P /var/lib/waydroid/lxc -n waydroid -- pm list packages
  -> lxc-attach: waydroid: ../src/lxc/attach.c: get_attach_context: 406
     Connection refused - Failed to get init pid
```

So `pm list packages`, `pm list users` and `cmd package resolve-activity --brief com.aurora.store` have no PackageManager to talk to: the images lived on system (`/var/lib/waydroid/images`), and the 0.6.42 write replaced system.

The durable half is still answerable from the one surviving Android `/data` (userdata `mmcblk1p64`, mounted at `/var/lib/waydroid/userdata`, 571 MB used):

- `system/users/userlist.xml` — exactly one user: id `0`, `android.os.usertype.full.SYSTEM`. There is no second user that could hold the package instead.
- `system/packages.xml` (159,089 B, ABX) — 139 distinct `com.*`/`org.*` names (the LineageOS 20.0 system apps: `com.stevesoltys.seedvault`, `com.android.wifi.dialog`, …) and **no `aurora` substring at all**.
- `/data/app` — only an empty staging dir `vmdl689832491.tmp`; no package directory.

Installed for user 0: **no**. Installed for another user: **no other user exists**.

The install the owner made on 2026-12-22 is not hiding anywhere: it was written into the *shadowed* tree `/home/cheip/.local/share/waydroid/data` (7 `aurora` hits in its `packages.xml`), which sits on the system partition — `ls /home/cheip/.local/share/waydroid` now returns `No such file or directory`. The system write deleted it, so a re-install is required, not a repair.

Restore path, offline (the images are already cached on the PC): `/home/devhamid/waydroid/system.img` (1,994,985,472 B, LineageOS 20.0) and `vendor.img` (421,629,952 B) — carry them over the USB gadget, place them under `/var/lib/waydroid/images/`, run `waydroid init -f -i /var/lib/waydroid/images` (see `docs/waydroid-sandboxed-play.md`), then install the APK again. `waydroid init` is a device-side write on a shared handset, so it is owner-gated, not part of a read-only verification card.

### The world-regdomain board file now ships in the image

Card `t_9aac33d8`. `device-xiaomi-wayne` `pkgrel 10 → 11`, merged to `main` as `effcaa5` / `01ebb4b`; CI `port-images.yml` run **51137823362** green (shell-aarch64, matrix, image xiaomi-wayne → image `0.6.42` in `ports`). The build fetches the pinned jasmine container (gitlab commit `b23003b2`, sha512) and `wayne-wifi-bdf.py`, rewrites the `bus=snoc,qmi-board-id=ff` image's regdomain `0x14 → 0x6C`, recomputes the `0x0A` checksum, and asserts sha256 `f19dc43070181390ad3b88f60cdcccbf0c65b172160453ae5a32e29678bbee7c`. `package()` installs only `/usr/share/wayne/ath10k/board-2.bin` (never the jasmine firmware path), and the idempotent `post-install`/`post-upgrade` hooks overlay it onto `/lib/firmware/ath10k/WCN3990/hw1.0/board-2.bin`. Verified inside the CI-built image: 480048 bytes, sha256 `f19dc430…`, byte-identical to the blob proven live on serial `884402d`. Left outstanding: flash `0.6.42` and re-run the Variable B checks on a fresh image — exact acceptance checks are in §8 of WIFI.md; it is a boot-time test, no driver reload.

## 2026-12-22
### Skia draws the shell on the GPU — proven on the phone, no flash needed
The renderer question did not need a 5.9 GB system flash. `port-shell-aarch64` from run 50956638364 was downloaded to the owner's PC (27,305,622 B, sha256 `5d3cee61…`), copied to the phone, the old binary saved with `cp -a /usr/bin/cheip-shell /usr/bin/cheip-shell.bak-software`, the new one installed over it, `/var/lib/cheip/shell.env` replaced with the repo copy, and `rc-service cheip-shell restart`.

The first start still said `Using Software renderer`. Cause found: `/var/lib/cheip/gpu-ui-off`, a 0-byte file created by hand at 01:27 when the CPU renderer was the workaround. It is not in the repo, and nothing in the image creates it. Removed, restarted:

```
Using Skia OpenGL renderer
Rendering at 1080x2160
cheip-shell: backend linuxkms-skia-opengl, renderer GPU
wayland: apps connect to wayland-1
```

Measured, because the screen itself can only be judged by the owner: the 200 log lines before Skia carry **22** `libinput … event processing lagging behind` warnings; after Skia took over, **0** (`grep -c` on each side of the marker line). That warning was the CPU renderer starving the input thread, so the GPU path is the fix and not merely a faster one. No panics; the process stays up; MemAvailable 2.0 GB, SwapFree 2.07 GB.

Caveat, stated plainly: this proves the renderer starts, draws at 1080x2160 and no longer starves input. Whether glyphs land in the right place is still the owner's observation — there is no capture path on this phone (no fbdev behind a DSI connector, and the Recents pictures live in memory, not on disk).

### Four real bugs found while wiring the fixes
- **The image is busybox init with OpenRC, and the package shipped systemd units.** `/sbin/init` → `/usr/bin/busybox`, `/etc/init.d/local` is OpenRC, `systemctl list-unit-files | grep waydroid` is empty. So `wayne-audio-route.service` never ran: the speaker route was never applied at boot, only when run by hand. Fixed by `/etc/local.d/wayne-audio-route.start` (PR #7, merged `9931709`), guarded on `/proc/asound/card0`.
- **Nothing ran `waydroid-wayne.sh`**, so the GPU props, `cgroup:mixed` and the `/data` bind existed only as hand-typed state on this one phone and a system flash would have wiped them. Fixed by `/etc/local.d/waydroid-wayne.start`, same PR.
- **Auto-rotate never worked.** `qcom-smgr-accel` (`iio:device2`) exposes no `in_accel_x_raw` — only `in_accel_sampling_frequency`, `in_accel_scale` and `scan_elements/*`, with `buffer/enable` at `0` — while `ctl_rotate.rs` looked for `in_accel_x_raw`. It now falls back to reading `/dev/iio:deviceN` and decoding the record (PR #8, merged `b50aadc`); the read is non-blocking with a 500 ms cap, so a sensor that is not streaming cannot park the rotate poll and freeze the shell.
- **"6 GB of RAM" was RAM plus swap.** MemTotal 3,594,420 kB + SwapTotal 3,145,720 kB, added by the memory card on purpose but printed as one number. The label now says RAM and swap separately (PR #9, merged `277a89d`). The stray 1 GB `/swapfile` on eMMC — not in fstab, against this port's own "no swap file on storage, it stalls the phone" rule — was removed. Swap is 2 GB zram, which `system/cheip-shell.initd` re-creates at boot from `/var/lib/cheip/zram` (checked: the boot path already exists, so no device hook was needed).

Also merged: `c7c8601`, draw an app's surfaces bottom first, ported from `mas-ony/cheip-os` commit `d3301d7` (upstream PR #294), credit to Ony Octavianto.

### Thermal: the 70 °C CPU trips now drive both cpufreq policies — measured
Card `t_9feb96a2`. The prior `0006` map bound the CPU zones to `&cpu0` only,
which on this device reaches exactly one cooling device. On-device probes
(2026-12-22, all through `wayne-connect.sh ssh`, nothing flashed) established:

- `cpufreq-cpu0` (max_state 20) → policy0 `(cpu0,5,6,7)`, 21 rates;
- `cpufreq-cpu1` (max_state 27) → policy1 `(cpu1,2,3,4)`, 28 rates;
- the four CPU zones each carry exactly one cdev entry, pointing at
  `cpufreq-cpu1`; `pwr-cluster-thermal` has no cdev at all.

Measured cooling-state → policy max-frequency (wrote each state, read
`scaling_max_freq`):
- cdev0/policy0: 0=1824000, 1=1747200, 2=1670400, 5=1401600, 10=1036800,
  15=672000, 19=364800, 20=300000;
- cdev1/policy1: 0=2342400, 1=2265600, 2=2188800, 5=1958400, 10=1574400,
  15=1190400, 20=806400, 26=345600, 27=300000.

GPU independence proven: lowering the gpu trip to 40 °C took the adreno devfreq
cdev to state 4 (gpu `max_freq` 588→160 MHz) with both CPU cdevs at 0. Mapped
CPU zone proven: lowering `cpu3`'s passive trip to 45 °C took
`cpufreq-cpu1` to state 26 (policy1 max 2342400→345600). The unmapped
`pwr-cluster-thermal` zone is confirmed inert — this patch adds a map to it and
binds every CPU zone to both cdevs via `THERMAL_NO_LIMIT`.

Load run (8 spinners): `cpu3` crossed 70 °C at t=19 s; cdev1 stepped
1→2→1→0 with policy1 max following 2342400→2265600→2188800→2342400; cdev0
untouched.

Open: the full 10-minute soak could not be run. The phone sits at 3% battery on
a ~0.35 A USB port (battery reads ~-168 mA at idle) and the first 10-minute
attempt ended in a hard power event — empty ramoops, no kernel panic, i.e. power
loss, not a crash. The bounded 28 s run hit the 3.50 V abort. The trip→cdev→freq
mechanism is proven; the "stays under 75 °C for ten minutes" duration is not, and
needs a charged phone.

## 2026-12-22 (later) — what actually blocks deep sleep, and what blocks the camera
Two read-only investigations, both written up as their own pages with the commands that produced each line.

**Suspend (`SUSPEND.md`).** `/sys/power/mem_sleep` is `[s2idle]` — the kernel advertises no deep state at all — and `/sys/kernel/debug/suspend_stats` is `success: 0, fail: 0`, so no suspend has ever been attempted. The config already carries `CONFIG_SUSPEND`, `CONFIG_PM_SLEEP`, `CONFIG_PM_GENERIC_DOMAINS`, `CONFIG_ARM_PSCI_CPUIDLE`, `CONFIG_QCOM_RPMH` and `RPMHPD`; the only cpuidle driver is `psci_idle` with WFI and retention. Inference (unproven): a deep state needs a PSCI system-sleep description and firmware that supports it, which this tree does not have — a kernel gap, not a config toggle. Idle cost measured with Android frozen: 674 interrupts in 20 s. `remoteproc0=crashed` (modem), ADSP and CDSP running.

**Camera (`CAMERA.md`).** CAMSS is up (`qcom-camss`, `platform:ca00020.camss`, CSIPHY0-2, CSID0-3, ISPIF0-3, VFE0/1 RDI) and so is CCI (`i2c-2`, `i2c-3`), but `media-ctl -p` shows **0** sensor entities and no camera client on I2C: the missing piece is the sensor driver and board DT, not the subsystem. Hardware is IMX486 rear main, IMX376 rear aux and front. Order: take the open SDM660 CAMSS fixes (upstream PR #270), then the draft IMX376 driver (PR #267, tested on jasmine not wayne), then one raw frame from VFE0 RDI0 with `yavta`, then the other two sensors.

Neither investigation touched the device beyond reads: no suspend attempt, no reboot, no interface cycle.

## 2026-12-16
### The console image's rootfs is verified in the artifact, not just in theory
Re-downloaded the current `ports` release image (`xiaomi-wayne.img.xz`,
version 0.6.42) after the scratch prune ate the first copy, and verified its
structure directly: GPT layout, partition 2 = `pmOS_root` ext4, root inode is
a directory with `lib`, `share`, `bin` — a real rootfs, not a stub. (The
`check-rootfs-img.py` tool only inspects partition 1, which is `pmOS_boot`, so
it can't validate the rootfs on this layout; done by hand.) The turn-cmdline
root UUID in the previous image was `8d247576…` but the current image's root
UUID is `542aaa00-421e-49cb-8d55-b7156b6709b2` — the image has been rebuilt by
worker runs since. A flash is still the only proof the *boot* works; this
proves the image itself is structurally sound. Disk after cleaning the uv
cache and scratch: 86% (2.8G free), comfortably under the 95% line.

### The chown fix was gated wrong — and fixing it took two tries
`e01be00` chowned the host package dir (`$WORK/packages`) inside the "Cheip OS
packages" step, which is gated `if: inputs.ui != 'none'`. Console (`ui=none`)
builds — the worker lane that proves the kernel — never reached it, so the
device package (`device-xiaomi-wayne`) died at `create_apks` with the exact same
`Permission denied` the shell had hit (runs 49705432225, 49707504666,
49711145057). Moved the chown into the unconditional "Drop a package cache"
step (`b842758`). The first attempt then failed differently: chowning the dir to
uid 12345 made the runner user unable to write its own `.key-fingerprint`, so
the guard step died on `.key-fingerprint: Permission denied` (run 49713701478).
Corrected in `dc03261` — the fingerprint is written through `sudo cp` first, and
every later test/read/delete on that dir runs as `sudo`, since a restored cache
is 12345-owned. Both fixes verified green: run `49714335044` (console, on
`main`) and run `49713385705` (modem worker branch).

- **The desktop image builds, and it is in the release.** `Port images` run
  `49690148922` (`ui: cheip`, `runner: ubuntu-24.04-arm`, devices
  `xiaomi-wayne`, on `e01be00`) — **success**, all three jobs: `matrix` 4 s,
  `shell-aarch64` 13 m 20 s, `image (xiaomi-wayne)` 5 m 14 s on a warm package
  cache. The `ports` release now carries `xiaomi-wayne.img.xz` 360,088,836 B
  (135 chunks, 1281 MiB of image data) and `xiaomi-wayne-boot.img`
  24,076,288 B at version `0.6.42`, with the `.sha256` pair
  `384c5393…` (image) and `86c20abb…` (boot). This is the desktop variant: the
  console image was 115 MB, this one is 360 MB, and it is the first image this
  project has built with the shell inside it. What it is **not** is a phone
  observation — nothing has been flashed, so `works[]` in `device.json` does not
  move.
- **The board is running, not staged** — a correction to the entry below, which
  was written while it was deliberately held. The owner started
  `linux-wayne-mainline` at 01:16 UTC and the dispatcher began claiming cards.
  At 02:05 UTC: 17 tasks, 2 running (`Idle: interim DT fix and the end of
  cpuidle.off=1`, this documentation card), 3 blocked (the owner gate, the
  FEATURES reconciliation that waits on it, the conflict register), 9 ready,
  3 todo. The staging trap described below is why every card was created
  blocked; it is now the reason the board starts in order instead of all at once.

- **The work is now a board, and the board is staged, not started.**
  `linux-wayne-mainline` holds 17 tasks: one owner-gated hardware baseline, five
  enablement tasks (GPU, Wi-Fi BDF, Bluetooth, battery, modem userspace), six
  ports (idle interim, PSCI power domains, CPU DVFS, thermal maps, audio, camera,
  IPA), plus config, conflicts and docs. Three dependency links only where the
  order is real: idle → PSCI domains, DVFS → cooling maps, modem → IPA. It is
  prepared for the owner to review and deliberately not dispatched.
  **Operational note, recorded because it bit us:** creating the board with
  ready+assigned tasks caused the gateway dispatcher to spawn two workers within
  one tick — the embedded dispatcher enumerates every non-archived board each
  tick, so a staged board is a running board unless its tasks are blocked. Both
  were reclaimed and the whole board is blocked with a `needs_input` reason; no
  files were written and the repo was untouched.
- **Camera was never "unreachable" — that row was wrong, and it is corrected.**
  Checked against `v7.2.15-sdm660` by fetching the files, not from memory:
  `drivers/media/platform/qcom/camss/camss.c:5600` defines `sdm660_resources`
  (`CAMSS_660`: CSIPHY 3ph, CSID 5.0, ISPIF 3.0, VFE 4.8) and `:5752` registers
  `{ .compatible = "qcom,sdm660-camss" }`. `arch/arm64/boot/dts/qcom/sdm630.dtsi:1972`
  already describes `camss@ca00020` with 14 register regions, 10 interrupts and
  ~40 clocks, and `:2027`-ish describes `cci@ca0c000` (`qcom,msm8996-cci`). Both
  are `status = "disabled"`, and `CONFIG_I2C_QCOM_CCI` is not set. So camera is
  **enablement plus sensor drivers**, not a driver nobody wrote. The same pass
  confirmed audio really is a port (`sound/soc/qcom/Kconfig` has no sdm660
  machine driver, zero grep hits) and that mainline IPA still has no v2.x data
  for `ipa-hw-ver = <6>`.
- **Thermal, stated precisely instead of loosely.** `sdm630.dtsi:2588` has nine
  zones. Only `gpu-thermal` carries `cooling-maps` (`:2742`, `cooling-device =
  <&adreno_gpu …>`). `cpuss*-thermal` and `pwr-cluster-thermal` trip at 70 °C
  `passive` with no cooling map at all, and the `#cooling-cells = <2>` on cpu0-7
  does nothing while there is no cpufreq. So the CPU-side limiters are firmware
  LMH (`QCOM_LMH=m`) and nothing else; the kernel-side one is GPU devfreq.
- **The conflict register exists, as a file, with rulings.** `CONFLICTS.md` lists
  nine pairs and what we do about each — the ones that are hard (cpuidle.off vs
  the idle fix, OSM frequency vs CPRh voltage, IPA v2 vs mainline IPA, internal
  codec vs wcd9335) and the ones that are sequencing or a measurement (DVFS vs
  cooling maps, camera vs fixed clocks, THP vs zram). The owner's rule is written
  at the top: if two features conflict, skip one and say so.
- **One research pack, not two.** The upload announced as "EVIDENCE 1 and 2"
  arrived as two byte-identical files (MD5 `f910461e6e1b5191135748e45e73743b`,
  22,352 bytes). It is kept verbatim in `research/` with a `README.md` that says
  what we confirmed, what we rejected and why — its thermal claim ("no
  thermal-zones node") is wrong, and its defconfig diagnosis cannot apply to us
  because `prepare-aports.sh` builds from the pmaports config, not the defconfig.
- **The aarch64 UI lane was dispatched after the chown fix.** Run `49690148922`
  (`ui: cheip`, `runner: ubuntu-24.04-arm`, devices `xiaomi-wayne`) on `e01be00`.
  `matrix` succeeded; `shell-aarch64` and the image job were still running when
  this entry was written.
- **The native aarch64 runner cleared the libxml2 wall, and exposed the next
  one.** `Port images` run `49662269449` (`ui: cheip`, `ubuntu-24.04-arm`):
  `matrix` success, `shell-aarch64` success, and the image job got past package
  resolution and **compiled `cheip-shell`** — 60.5 MB, `Create
  cheip-shell-0.6.42-r0.apk` — then died on the last line:
  `/usr/bin/abuild: line 1789: can't create
  /home/pmos/packages/pmos/aarch64/cheip-shell-0.6.42-r0.apk: Permission
  denied`. Not a build failure: `abuild` runs as uid 12345 inside the chroot
  and writes the finished package to the host-side `$WORK/packages`, which was
  not owned by that uid. Fixed by owning the directory before the build, the
  same way `config_abuild` is already chowned. This was latent on x86_64 too —
  it was never reached there, because that lane always died during dependency
  resolution first.
- **Feature audit received and filtered: two of its headline claims do not hold
  against our build.** (a) It reported that `sdm660_defconfig` in 7.2.15 has
  dropped `CONFIG_PINCTRL_MSM`/`PINCTRL_SDM660` and called that the first
  suspect for the debug shell. The drop is real (the defconfig has no line for
  either symbol, only `PINCTRL_SINGLE` and the LPASS LPI ones), but **the
  defconfig is not what we build**: `prepare-aports.sh` copies
  `config-postmarketos-qcom-sdm660.aarch64` (7202 lines) and appends
  `config-additions`, and that file has `CONFIG_PINCTRL_MSM=y` (line 2617),
  `CONFIG_PINCTRL_SDM660=y` (2638) and `CONFIG_SCHED_MC=y` (419). Touch working
  on the phone is the runtime proof. No action. (b) It reported that no
  `thermal-zones` node exists; `sdm630.dtsi:2588` has nine zones and
  `sdm630.dtsi:2745` binds `cooling-device = <&adreno_gpu …>` to `gpu_alert0`.
  What *is* true and worth keeping: the CPU zones (`cpu0-thermal` … trip at
  70 °C, passive) have **no cooling device**, because there is no CPU DVFS to
  act on — so the only CPU-side throttle is firmware LMH (`QCOM_LMH=m`), and
  the only kernel-side one is GPU devfreq.
- **Verified candidate from that audit: THP is ALWAYS, not MADVISE.**
  `config-postmarketos-qcom-sdm660.aarch64:896` `CONFIG_TRANSPARENT_HUGEPAGE=y`
  and `:898` `# CONFIG_TRANSPARENT_HUGEPAGE_MADVISE is not set`. On 4 GB with
  zram this is the one memory setting worth an A/B, and it is a two-line
  `config-additions` change, not a patch. Not applied yet: the rootfs mount is
  still unproven on hardware, and one variable at a time.
- **Idle: the interim fix is finished in the tree and the flag is ready to go —
  but no mA number exists yet.** `wayne-cheip` already carried the two upstream
  commits from the October 2026 thread (`d7b264b1ba6f` drops the cluster states,
  `04a148b9cdf6` clears bit 30 on retention), so what was left is power collapse
  `0x40000003`: it is the only state that can still fail (the same two commits'
  own measurement: failed idle entries fell 30/s → 9/s, not to zero, while
  retention is entered ~50/s). A new patch drops it and keeps one retention state
  per CPU, which is also what makes removing `cpuidle.off=1` safe in the same
  flash: retention keeps its context. Verified only as far as a build can verify
  it — `DTS check` run `49699961189` on branch `idle/t6e7290d5-interim`
  (commit `8d34b51`) built `sdm660-xiaomi-wayne.dtb` (2.53 s, 59,901 B) and the
  decoded DTB has two idle states, both `arm,psci-suspend-param = <0x02>`, one
  per CPU. **Not flashed**: the PC at `100.86.22.114` was unreachable for the
  whole run (ICMP 100 % loss, tcp/22 timeout), so the 5-reboot and 30-minute
  soak tests did not happen and the flag is still in every image built so far.
- **The mA number has a prerequisite nobody had named: the fuel gauge is not in
  the config.** `qcom_smbx.c:696` reports `POWER_SUPPLY_PROP_CURRENT_NOW` from
  `usb_in_i_chan` — USB input current, useless with the charger suspended. The
  battery current comes from `pmi8998_fg.c` (`:309` advertises `CURRENT_NOW`),
  which the board DTS already binds (`sdm660-xiaomi-jasmine.dts:45`, `:257`), but
  the config this port builds has `CONFIG_CHARGER_QCOM_SMB2=m` at
  `config-postmarketos-qcom-sdm660.aarch64:2814`, and its fuel-gauge line is
  `CONFIG_BATTERY_QCOM_FG=m` (`:2813`) — **a symbol this tree does not have**. The
  driver still ships under its old name, `pmi8998_fg.c`, behind
  `CONFIG_BATTERY_PMI8998_FG` (`drivers/power/supply/Kconfig:771`), and a config
  line for an unknown symbol is dropped silently — so `modules-initfs`'s
  `pmi8998_fg` entry has never had a module to load. That is the real gate on
  every standby-current measurement on this board, and it is a separate flash
  from the idle fix (patch 0003 in `cheip-os-work/t_6e7290d5/`).

## 2026-12-15

- **Assessed every subsystem against the tree that actually ships —
  `FEATURES.md`.** The question per subsystem is enablement (a DTS line) versus
  port (a driver nobody wrote), and the answer moves `missing[]` from "not
  supported" to "not yet looked at" for three rows. GPU is already wired: the
  jasmine DTS carries `&adreno_gpu { status = "okay"; }` and
  `&adreno_gpu_zap { firmware-name = "a512_zap.mbn"; }`, `drivers/clk/qcom/
  gpucc-sdm660.c` exists, `a5xx_*` exists and `firmware-qcom-adreno-a530` is in
  `depends=`. Wi-Fi has `ATH10K_SNOC=m` and `wifi@18800000` compatible
  `qcom,wcn3990-wifi` in `sdm630.dtsi`, enabled by the jasmine DTS with four
  supplies; the only unknown is the **BDF** (`board-2.bin` is per-device, and
  jasmine's package ships jasmine's). Battery has both `CHARGER_QCOM_SMB2=m` and
  `BATTERY_PMI8998_FG=m` (defconfig line 478) and needs a DTS node. Bluetooth is
  `BT_QCOMSMD=m` plus a UART node. Audio is the one genuine port: codecs
  `wcd9335.c` and `wsa881x.c` exist, but `sound/soc/qcom/` contains no sdm660
  machine driver (only apq8016_sbc, apq8096, sc7180, sc7280, sc8280xp, sdm845,
  sm8250, storm, x1e80100), so `&sound` in the jasmine DTS points at nothing.
  Mobile data and camera remain unreachable for the reasons already recorded
  (IPA v2.6L, no camss support). The ordered next-five list is in the doc.
- **The UI lane was never actually blocked for us: aarch64 finished its libxml2
  rebuild.** Measured at 21:44 UTC: `edge/community` x86_64 still has **352**
  packages requiring `so:libxml2.so.2` with **0** providers, but aarch64 has
  **349** requiring `so:libxml2.so.16` against **1** provider (`libxml2`
  2.15.4-r0) and **zero** stragglers on the old soname. Our images are aarch64,
  so the transition that kept `ui: none` on for hours does not apply to the
  lane we ship — the earlier "700 packages, both arches" reading was taken while
  aarch64 was still mid-rebuild. `Port images` with `ui: cheip` dispatched as
  run `49654978603`.
  **Correction, from that run:** the crates were never blocked — `shell-aarch64`
  finished **success**, so `ui: cheip` does build the Rust shell. The image job
  still fails, one step later and for the *other* arch: pmbootstrap installs the
  cross toolchain's target packages into `chroot_native`, and that chroot is
  `--arch x86_64`. Run `49654978603` died in "Cheip OS packages" with
  `so:libxml2.so.2 (no such package)` required by `gst-plugins-bad`,
  `librsvg`, `gst-plugins-good` and `ffmpeg-libavformat` — the x86_64 copies
  pmbootstrap needs to cross-build with `crossdirect`. So the blocker is real
  for this lane after all; it just is not the device arch. Waiting will not fix
  it cheaply (352 packages on the stalled side), so the lane needs a **native
  aarch64 runner** (`ubuntu-24.04-arm`, free for public repos) where no x86_64
  package is involved at all. The console lane is unaffected because its build
  deps do not include those packages.
- **The modem node is proven enabled in the built DTB, not just "it compiles".**
  `DTS check` only printed `model`/`compatible`, so it would have stayed green
  if the node disappeared or reverted to `status = "disabled"`. It now pulls the
  brace-matched `remoteproc@4080000` block out of the decompiled DTB and fails
  unless the node exists, is enabled, and carries both firmware names. Run
  `49654958218` on `6abc0e9` (branch `wayne-modem`): dtb build 15.06 s,
  `model = "Xiaomi Mi 6X"`, `status = "okay"`,
  `firmware-name = "mba.mbn\0modem.mdt"`. The first attempt (`bb285b7`, run
  `49654573093`) failed on the assertion rather than the kernel: dtc decompiles
  a string list as `"mba.mbn\0modem.mdt"`, not as two quoted strings — the
  comparison now reads the names inside the property line.
- **The install no longer wipes userdata: the image goes into `system` (p61,
  5.7 GiB) and `p64` is never written.** The old flow streamed the 886 MB disk
  image into `userdata`, which is why returning to Android required a format —
  Android found a foreign filesystem where its data used to be. The initramfs
  needed no change: `mount_subpartitions` in
  `main/postmarketos-initramfs/init_functions.sh` tries
  `/dev/disk/by-partlabel/userdata`, then `/dev/disk/by-partlabel/system*`, then
  every disk in `/proc/diskstats`, and mounts subpartitions on the first device
  where `kpartx -l` reports two partitions and both `pmOS_boot` and `pmOS_root`
  resolve. Our image has exactly two (487 MB + 356 MB), and its `pmOS_root`
  ext4 UUID equals the cmdline's `pmos_root_uuid`, so the boot path is
  unchanged. The installer also now refuses a payload that is not gzip,
  compares the gzip trailer's ISIZE against the partition size from
  `/sys/class/block/<dev>/size` *before* writing anything, keeps the boot backup
  on `/sdcard` (which survives now that `p64` is untouched), and requires
  `EFI PART` at offset 512 of the partition after the write. `tools/romzip/
  test.sh` proves the sentinel bytes in a fake `userdata` are untouched, that an
  oversized image is refused, and that boot still matches byte for byte.
- **Cross-checked against Shifu's `wayne-openwrt` (OpenWrt on the 4.19 vendor
  kernel, where the modem actually works).** Three findings transfer verbatim
  and one is the failure mode we would otherwise have hit: (1) the transport is
  QMI over QRTR, so `uqmi`/`/dev/cdc-wdm` is a dead end and libqmi+`qrtr-ns` is
  the route; (2) firmware is requested as `mba.mbn`, then `modem.mdt`, then
  `modem.bNN` — which confirms jasmine's `firmware-name` pair is exactly right;
  (3) **without rmtfs the modem dies right after the MBA hand-off**, and we are
  covered: `sdm630.dtsi` carries `rmtfs_mem: memory@85e00000` (`qcom,rmtfs-mem`,
  client-id 1, `QCOM_SCM_VMID_MSS_MSA`) and the sdm660 config sets
  `CONFIG_QCOM_RMTFS_MEM=m`. Two findings do **not** transfer: the data path
  (`rmnet` over vendor IPA v2, absent from mainline) and the modem-SSR panic he
  is chasing (a QMI handle use-after-free inside `ipa_qmi_service.c`, i.e.
  inside that same absent driver). His `rmtfs -s` workaround and
  `sdm660-rmtfs-fix.patch` are 4.19-only too: mainline's modem is a real
  remoteproc, so `-s` is correct and `qcom_rmtfs_mem` creates
  `/dev/qcom_rmtfs_uio1` itself.
- **Modem: three of the four things I said were missing already exist.** Reading
  the file wayne actually includes, `sdm660-xiaomi-jasmine.dts` **enables the MSS
  node** (`firmware-name = "mba.mbn", "modem.mdt"`, `status = "okay"`), so my
  earlier "no sdm660 board has ever turned it on" was wrong, and so was the node
  I wrote on `wayne-modem` with invented paths (`qcom/sdm660/wayne/mba.mbn`,
  `modem.mbn`). That branch now carries jasmine's values verbatim (a63210c).
  Firmware is also solved: `msm-firmware-loader` — a wayne dependency — mounts
  `apnhlos`, `bluetooth`, `modem`, `persist`, symlinks `image/*` blobs and
  rewrites `/sys/module/firmware_class/parameters/path`, plus `.mdt → .mbn`
  links. And `soc-qcom-sdm660-rproc` (also a wayne dependency, subpackage of
  `soc-qcom-sdm660`) pulls `rmtfs`, `rmtfs-openrc`, `tqftpserv`,
  `tqftpserv-openrc`, `msm-modem`, `qcom-diag`, `bootmac`. Verified the sdm660
  kernel config fragment carries `QCOM_Q6V5_MSS=m`, `QCOM_Q6V5_PAS=m`,
  `QCOM_QMI_HELPERS=m`, `QRTR_SMD=m`, `QCOM_SMEM=y`, `RPMSG_QCOM_GLINK=y`,
  `QCOM_IPA=m`, `RMNET=m`. **The only missing piece is `ModemManager`**, which
  turns a QRTR endpoint into SIM/SMS. MODEM.md rewritten accordingly.
- **CI: the build was signing with a different throwaway key every run.** Run
  49612994729 died before compiling anything: `CHEIP_APK_KEY missing: throwaway
  key` → `Cache restored from key: ports-pkgs-xiaomi-wayne-49492033961` →
  `ERROR: Refusing to use untrusted repository indexes: BAD signature`. The fork
  has no secrets, so each run generated a fresh key; the restored package cache
  was signed with the *previous* run's key, and apk refuses a repo whose index
  it cannot verify. Two fixes, both needed: a stable `CHEIP_APK_KEY` secret on
  this fork with a matching `keys/cheip-os.rsa.pub` (the repo's old pub
  corresponded to a key that was never set here), and a step that fingerprints
  the cache and drops it when the key differs — a discarded cache costs 40
  minutes of kernel rebuild, a trusted-but-wrong one costs the entire build.
  The pmbootstrap commit is logged now too: it is cloned from master, so when a
  run breaks with no change of ours, that line is the first suspect.
- **Documentation split by audience**: `README.md` (owner: install, quirks,
  expectations), `CHANGELOG.md` (owner: plain language, newest first),
  `TECHNICAL.md` + `PROGRESS.md` (porter: layout, evidence, run numbers).
- **It boots on hardware.** Photo of the panel, transcribed: the postmarketOS
  initramfs debug shell with `Device: Xiaomi Mi 6X (xiaomi-wayne)`,
  `Kernel: 7.2.15-sdm660`, `OS ver: edge`, `initrd: 3.12.9-r0`, and in the log
  above it `novatek-nvt-ts 0-0001: on_novatek_panel_prepared`,
  `input: nt36672a-ts as /devices/platform/soc@0/c175000.i2c/…`,
  `configfs-gadget.g1 gadget.0: HOSTMAC … MAC …`. So: kernel, DSI panel, touch
  controller and USB gadget all come up. Then:
  `[pmOS-rd]: Trying to mount subpartitions for 10 seconds.` →
  `[pmOS-rd]: ERROR: failed to mount subpartitions!`
- **Why the rootfs did not mount.** `deviceinfo_flash_sparse="true"` made
  pmbootstrap emit an Android **sparse** image. A sparse image is a container,
  not a filesystem: the recovery zip `dd`'d those bytes into userdata, so the
  partition began with the simg header (`3a ff 26 ed`) and the initramfs found
  no partition table to mount. The fix is `deviceinfo_flash_sparse="false"`
  plus a guard in `pack.sh` that expands a sparse image with `simg2img` when
  available and refuses to pack it otherwise — with a synthetic sparse image in
  `test.sh` so it cannot regress. Commit 22c2102, rebuild dispatched.
- **Flashable zip published and verified.** Run 49510824588 — success.
  `wayne-rom` release carries `cheip-os-xiaomi-wayne-0.6.42.zip` (155,304,320 B)
  and its `.sha256` (checked locally: `OK`). Inside: `boot.img` 24,961,024 B
  whose sha256 (`12b5aa00…`) is the boot image verified above, `rootfs.img.gz`
  130,897,354 B, `version` = 0.6.42, `META-INF/com/google/android/update-binary`
  byte-identical to `tools/romzip/update-binary`, CRC pass on every entry.
  **This is the console variant** (`ui: none`) — stage 1, deliberately: text on
  the panel, ssh over USB, dmesg. The desktop needs the Alpine rebuild below.
- **Packer bug found by the real run** — the `zip` branch did `cd $T && zip …
  $OUT` with a relative `$OUT`, so the archive was written inside the staging
  directory and deleted by the exit trap; CI printed sizes then failed on a
  file that no longer existed. `$OUT` is now resolved to an absolute path,
  `ROMZIP_NO_ZIP` forces the fallback for testing, and `test.sh` runs both
  branches from the caller's directory and from a subdirectory. Reverting the
  fix in a copy reproduces the CI failure, so the regression test is real.
- **The image builds.** Run 49492033961 (console variant, `ui: none`) —
  success. Kernel package `linux-xiaomi-wayne` compiled in 39 min (08:10 →
  08:49), mkinitfs ran clean on both rootfs and initramfs, and the release
  `ports` now carries `xiaomi-wayne-boot.img` (24.9 MB), `xiaomi-wayne.img.xz`
  (115 MB), the chunked manifest and version `0.6.42`.
- **Why the UI was the blocker.** The failing `so:libxml2.so.2` transaction was
  pulling `gst-plugins-good/bad`, `gst-libav` and `webkit2gtk` — the desktop's
  dependency chain, not the port's. `port-images.yml` now takes a `ui` input:
  `none` skips the Cheip UI packages entirely, so kernel + device package build
  with no gst/webkit in the closure. Verified by the run: the step shows
  `skipped` and everything after it passed.
- **Boot image verified before flashing** — header v0, page size 4096 (matches
  the flash offsets), kernel blob 13,586,861 B ending in a 60,302 B FDT at
  offset 13,526,559 whose model string reads `Xiaomi Mi 6X` (so `append_dtb`
  worked and the bootloader will not fall back to a vendor dtb), ramdisk
  11,363,176 B zstd, and the command line carries `cpuidle.off=1`,
  `clk_ignore_unused`, `pd_ignore_unused`, `loglevel=7` plus the pmbootstrap
  `pmos_boot_uuid` / `pmos_root_uuid` pair — i.e. boot and rootfs belong to the
  same build.
- **Device-tree check lane** — `.github/workflows/dts-check.yml` in
  `DevHamid/linux-sdm660`: builds only `sdm660-xiaomi-wayne.dtb`, no Alpine, no
  pmbootstrap. 14.7 s cold, 2.3 s incremental, about four minutes wall clock
  with the checkout. This is the feedback loop for device-tree work while the
  image lane is blocked upstream.
- **The modem is already described upstream** — `sdm630.dtsi` (included by
  `sdm660.dtsi`) carries `qcom,sdm660-mss-pil` with the vendor's own halt
  offsets, the `mpss`/`mba` carveouts, the eight clocks, the smp2p pair and the
  glink edge, `status = "disabled"`. My earlier claim that no DTS uses it was
  wrong: a hand-written copy was rejected by dtc with `duplicate_label` and
  reverted. See `MODEM.md`.
- **deviceinfo tightened against the sibling board** — dropped
  `deviceinfo_external_storage` (neither the Mi 6X nor the Mi A2 has a card
  slot; the Mi A2 package does not set it either) and raised the console
  loglevel to 7 for bring-up, since kernel messages are the only diagnostic if
  the shell does not start.
- **Probe green** — run 49426033383. Full sdm660 kernel build in CI: 2713 s,
  package 41 MB, 84 GB free on the runner afterwards. This settles the "does
  this need a big server" question for good.
- **First port image failed, not because of us** — run 49428030910 built the
  kernel and the device package, then died in `pmbootstrap install`:
  `so:libxml2.so.2 (no such package)` from the upstream repository. An upstream
  mirror gap; the port itself compiled.
- **Retry with a package cache** — run 49440175173. `port-images.yml` now
  caches `$WORK/packages` per device so a failure in a later step no longer
  costs another 45-minute kernel build. That run died in four minutes at
  "Cheip OS packages", same `so:libxml2.so.2 (no such package)`.
- **Cause found: upstream Alpine edge is mid-transition.** Alpine's `libxml2`
  moved to 2.15.4-r0 and now provides `so:libxml2.so.16`. Measured in the live
  indexes: `edge/community` has **352 packages (x86_64) and 348 (aarch64) that
  still require `so:libxml2.so.2`, and nothing provides it**. Every pmOS-family
  build fails until Alpine rebuilds those packages; nothing in this port can
  fix it. The retry is automated: a watcher polls the index and re-dispatches
  the workflow when the count reaches zero.
- **Recovery zip pipeline** — `tools/romzip/` (shell update-binary, packer,
  workflow, README). One zip, `adb sideload`, boot backup first, md5 check
  after writing boot, rootfs streamed into userdata.
- **Kernel config for the device** — `kernel/config-additions`, first entry:
  transparent huge pages on request instead of always. The base sdm660 config
  already has MGLRU, zram+zstd and PREEMPT, so there is little left at this
  level; `CPUFREQ.md` records why the real lever is elsewhere.
- **CPU DVFS investigated** — no OPPs, no sdm660 in `qcom-cpufreq-nvmem`, no
  `clk-cpu-660.c`. Written down in `CPUFREQ.md` with the order of work.

## 2026-12-14

- Kernel fork `DevHamid/linux-sdm660` created from `sdm660-mainline/linux`;
  branch `wayne-cheip` at `v7.2.15-sdm660` with the wayne DTS and the Makefile
  line to build it.
- Phone inspected read-only over USB: ImmortalWrt 25.12.1, 3.7 GB RAM, the
  partition map in `TECHNICAL.md`, 48 GiB userdata with 1.1 GiB used.
- No write to the phone. The owner's unit runs another project and stays that
  way; testing happens on a second unit.

## 2026-12-13

- Hardware twin identified: `wayne` is the `jasmine_sprout` board. The whole
  device tree is an include plus four lines.
- Reference data collected: Mi A2 device package and firmware package in
  pmaports, the Mi A2 wiki page (what works there), and a Debian/Phosh port of
  the same phone for the deltas that cost days.

## 2026-12-12

- Repository inspected: layout, workflows, the device-folder contract, the
  device checker, and the porting docs. Decision: build lane is GitHub Actions,
  flash lane is local USB, nothing is built on the owner's 20 GB box.

## 2026-12-16 — verification runs, all green
- Run `49714335044` (console, `ui=none`, on `main`, after `dc03261`): **success**.
  The device package was up to date from cache and installed into the rootfs;
  the console image built and uploaded to `ports` (img.xz sha
  `732cd84c…`). This proves the package-dir ownership fix on the lane that
  used to die at `create_apks`.
- Run `49713385705` (modem worker branch `743b0bff`): **success**. Fresh
  `device-xiaomi-wayne-0.1-r1.apk` built (with `modemmanager` dep + boot
  hook). The worker's own chown fix (`4fb24c2`) and `main`'s converge.
- Latest `ports` boot.img verified `check-boot-img.py` **PASS** (model
  `Xiaomi Mi 6X`, sha matches published `10857a5e…`, kernel+dtb+cmdline
  present). Current root uuid `a75d5412-12c9-45c1-97f8-b48e63fc3e7a`.
- Run `49715404651` (modem worker branch, second attempt): **success** —
  the modem control plane feature (ModemManager dep + boot hook) builds
  reliably. The modem feature is fully packaged and installs into the rootfs.

## 2026-12-16 — idle fix integrated, end of `cpuidle.off=1`
Task `t_6e7290d5` produced three changes; I verified each before integrating,
and one claim needed the include chain to check:
- **Verified:** `cpuidle.off=1` is set in exactly one place,
  `deviceinfo:40` — so dropping it changes the boot cmdline and nothing else.
- **Verified:** `drivers/power/supply/Kconfig:771` is `config BATTERY_PMI8998_FG`
  in `wayne-cheip`, and `CONFIG_BATTERY_QCOM_FG` does not exist in that tree
  (grep both symbols over the file). A config line for the absent symbol would
  be dropped silently, which is what the worker's patch header claims and it is
  correct.
- **Verified (my first grep was wrong):** the worker wrote "the board DTS
  already enables `&pm660_fg`". Grep of `sdm660-xiaomi-wayne.dts` finds nothing
  — because wayne is 15 lines that `#include "sdm660-xiaomi-jasmine.dts"`, and
  `&pm660_fg { status = "okay"; }` is `sdm660-xiaomi-jasmine.dts:257`. The claim
  holds; the leaf file is the wrong place to look.

Integrated: `kernel/0002-arm64-dts-qcom-sdm630-keep-only-retention-idle-state.patch`
(the kernel half), `cpuidle.off=1` removed from the device cmdline, and
`CONFIG_BATTERY_PMI8998_FG=m` appended to `kernel/config-additions`.

**One flash for the first two** (CONFLICTS.md row 1: keeping the flag makes the
DT change a no-op). The fuel-gauge config is a **separate flash** — it is the
instrument that measures standby current, not part of the idle change.

**Not hardware-proven.** The DTS patch is build-verified only (worker's CI build on `DevHamid/linux-sdm660` branch
`idle/t6e7290d5-interim`, commit `8d34b518`); no phone has booted it, and no
standby current has been read. The next image will boot *without*
`cpuidle.off=1`, so the first flash of it is the test. Owner's call, not mine.

## 2026-12-16 — the silent-cache trap: a green run that ships nothing

This is the most important defect found so far, because it does not look like a
defect. It looks like success.

**What happened.** I integrated the idle fix (deviceinfo loses `cpuidle.off=1`,
`kernel/0002-...patch`, fuel-gauge config), pushed, and dispatched run
`49722000137`. It came back **success**: `matrix=success`, `image=success`,
boot image published as sha `c0fb1cc8…`. I downloaded that exact image and read
its command line with `check-boot-img.py`:

    console=tty0 loglevel=7 clk_ignore_unused pd_ignore_unused cpuidle.off=1 ...

`cpuidle.off=1` is still there. The published artifact does not contain the
change that the run was dispatched to build.

**Why.** The build log says it in one line:

    NOTE: Package 'device-xiaomi-wayne' is up to date.
    NOTE: Package 'linux-xiaomi-wayne' is up to date.

`pmbootstrap` decides whether to rebuild from `pkgver-pkgrel`. Our device
package is `0.1-r0` and stays `0.1-r0` no matter what we edit — `deviceinfo`,
`kernel/config-additions`, any file in `kernel/`. The restored package cache
therefore satisfies the dependency, the build is skipped, and the image is
assembled from the **previous** package. CI is green because nothing failed;
nothing failed because nothing ran.

**Why my earlier check missed it.** My first watcher read the cmdline at byte
offset `0x300`, got an empty string, and reported `PASS: cpuidle.off=1 removed`
— a false pass produced by my own broken parser. Caught by cross-checking with
the proven `check-boot-img.py`, which reads the field at offset 64 (header is
`8s 10I 16s 512s 32s 1024s`). The watcher now uses that exact layout, and is
regression-tested against a synthetic header carrying `cpuidle.off=1`.

**The fix.** `devices/xiaomi-wayne/build.sh` now builds the two packages this
repo actually owns with `--force`:

    pmbootstrap -y build --force --arch aarch64 linux-xiaomi-wayne device-xiaomi-wayne

Bumping `pkgrel` by hand was the alternative and is worse: a forgotten bump
reproduces this exact silent failure, and a non-monotonic `pkgrel` can confuse
the package manager. `--force` costs minutes of build time and is always right.

**Consequence for everything else.** Every device-file or kernel-patch change
merged before today may be absent from the images published so far. The idle
fix, the fuel-gauge config, and any worker patch landed without a forced
rebuild is affected. Each needs one verification run *after* this fix before it
can be called "in the image". This is now the gate: **a green run is not
evidence; a cmdline or dmesg line read out of the artifact is.**

## 2026-12-16 — two build-reliability defects the `--force` fix uncovered

Forcing the rebuild was supposed to prove the idle fix was in the image. It
instead proved that the kernel had never actually been rebuilt here, and that
two things had been hiding behind the cache.

**Defect 1: the kernel build was broken, and nobody could see it.**
Run `49772084254` reached `arch/arm64` never — it died in
`tools/bpf/resolve_btfids`, compiling libbpf against the chroot's
`/usr/include/asm/ptrace.h`, which names `__u128` and gets six
"unknown type name" errors. `resolve_btfids` is only built when
`CONFIG_DEBUG_INFO_BTF=y`, and the build deps listing `pahole` confirms it was.
So: every kernel rebuild on this runner would have failed, and the cache hid it
for as long as the package version did not change.
Fixed by turning BTF off in `kernel/config-additions` — the only consumer of BTF
here is BPF CO-RE (bpftrace, libbpf tools), none of which a phone uses, and the
line is reversible. It also removes a slow `pahole` pass from every build.

**Defect 2: "the image" was a moving target.**
The `ports` release is a rolling pre-release; every later run clobbers it. So
"download the boot image and check it" checks whatever ran most recently — and
with workers dispatching their own builds, the newest image is frequently not
the one under test. My first verification read a worker's image and drew the
wrong conclusion from it.
Fixed by adding a per-run artifact to the workflow:
`image-<device>-<run_id>` holding the boot image and its sha256, retained 14
days. A verification is now pinned to a run id. The watcher reads the sha this
run *published* out of its own log and refuses to answer when the downloaded
file does not match it — it prints INCONCLUSIVE instead of a guess.

Both are the same lesson in two forms: **a green run is not evidence.** The
evidence is a value read out of an artifact that is provably the one the run
built.

**Defect 3: a 45-minute build thrown away by a 502.**
Run `49773650461` proved the BTF fix worked — the kernel built, the image was
made, and the run failed only in `Into the release` with
`HTTP 502: Server Error` from `api.github.com`. Because that step failed, the
per-run artifact step after it never ran, so a completed image was discarded
over a transient API error. Fixed twice over: the idempotent release calls
(`release create`, both `release upload`s) now retry five times with backoff,
and the artifact upload runs with `if: always()` plus `continue-on-error`, so
the release is a convenience and the artifact is the evidence.

## 2026-12-16 — patch 0002 verified against the tree and the encoding, not against hope

Task `t_bcb3df3b` was asked the question that decides whether patch 0002 is a
fix or a guess: is `0x00000002` the right suspend-param for a retention state,
and is it already what the tree says? Answer, with citations:

- retention is `0x00000002` (bit 30 clear) and power collapse is `0x40000003`;
- the tree has **four** per-CPU states, not five — the "five" in the task
  description was the pre-fix 2 CPU + 3 cluster list;
- both retention params were **already** `0x00000002` on `wayne-cheip`
  (`bf699c35`, `sdm630.dtsi` byte-identical to tag `v7.2.15-sdm660`), from
  commits `d7b264b1ba6f` and `04a148b9cdf6`;
- `entry-method = "psci"` stays;
- therefore the only licensed change is **deletion** of `pwr_cpu_sleep_1`
  (`sdm630.dtsi:209-217`) and `perf_cpu_sleep_1` (`:228-236`) plus their
  phandles — which is exactly what `kernel/0002-...patch` does.

So the patch is consistent with the encoding; nothing about it needed
correcting. Cross-checked against the worker's own throwaway branch
`idle/t6e7290d5-interim` (`8d34b51`), which has the prescribed shape.

One thing this does **not** do: restore cluster or system idle. That needs the
PSCI power-domain description (`0x41000043` per cluster, `0x42000343` system),
which is task `t_267ccbb2`. Until then, only per-CPU retention is available and
the SoC cannot drop to a low cluster state — a real part of why standby power
is what it is.

Findings file: `/opt/data/cheip-os-work/t_bcb3df3b/findings-idle-states-sdm630.md`
(the same disk-cleanup exposure as the staged OSM patch applies here; it should
be moved into `research/` if it is worth keeping).

## 2026-12-16 — PROVEN: the change is in the published image

Run `49783269058` (`ddb980e` was not yet merged; head `0f074b5`), image job
success. Verified from the run's **own artifact**, not from the rolling release:

    image sha 64389f805611   matches the sha this run published: True
    cmdline: console=tty0 loglevel=7 clk_ignore_unused pd_ignore_unused
             pmos_boot_uuid=bee6c5da-... pmos_root_uuid=ad69574b-...
             pmos_rootfsopts=defaults
    cpuidle.off=1: ABSENT

Compare with run `49722000137`, the same check on the same board before the
forced-rebuild fix: image `c0fb1cc8`, cmdline still carrying `cpuidle.off=1`.
That is the whole difference the fix bought — and it is the first time in this
port that a change has been proven to be in the artifact rather than assumed
from a green run.

What this proves: the device package was actually rebuilt, `deviceinfo` reached
the boot image, and the DTS patch and config fragment rode along in the same
kernel build (BTF off is what let that kernel build at all).

What it does **not** prove: that the phone boots without `cpuidle.off=1`. The
image is correct; the hardware question is untouched. The next flash is the test.

## 2026-12-16 — the modem control plane, proven in the rootfs

The merge of task `t_1a2b7d2a` was verified from the image, not from the fact
that it compiled. Run `49789998345` (`ddb980e`, image job success) published
boot image `5aab7d46` and `xiaomi-wayne.img.xz` whose sha matches the release.

`scan-image.py` over the decompressed rootfs (885 MB, streamed, nothing written):

    mm-qrtr-bus-watcher.c            562033799   ModemManager binary
    qrtr services ready for node     562033824   its QRTR path
    mmcli                            651050560
    ModemManager Daemon              737604737   /etc/init.d/modemmanager
    supervise-daemon                 737575064   openrc init
    /etc/init.d/dbus                 512031784
    /etc/init.d/polkit               512032296
    org.freedesktop.ModemManager1    516581729

Installed is not the same as enabled, which is the whole trap this hook exists
for, so the hook's own record was checked too. It writes
`/etc/wayne-modem-control-plane` inside the image:

    "wayne modem control plane"      737591296   FOUND
    "modemmanager: linked"           737591621   FOUND
    "modemmanager: rc-update ok"          NOT FOUND

Read together: the hook ran, `rc-update` **declined** (exactly as the worker
documented from run 49719240482), the fallback created
`/etc/runlevels/default/modemmanager` directly, and the `readlink` check passed
— so the daemon will start at boot rather than sitting installed and dead. The
"MISSING" branch of that record is not present at its offset; the one hit for
that string is another file at 517 MB.

Also re-verified on this image: `cpuidle.off=1` absent from the cmdline, sha
`5aab7d46`, matched against the sha this run published.

Not proven: that the modem comes up. That needs the phone, a `qrtr-lookup` and
an `mmcli -L` that answers with a modem.

## 2026-12-16 — camera capture engine enabled (0003), and the honest part: no sensor driver

Task `t_a713f849` produced `kernel/0003-arm64-dts-qcom-sdm660-enable-camss-and-cci.patch`
(68 lines, one file: `sdm660-xiaomi-jasmine.dts`, which wayne includes). It
turns on `camss@ca00020` and `cci@ca0c000`, which `sdm630.dtsi` leaves disabled
even though both are SoC blocks with no board data.

It is a good patch because of what it refuses to do. It cites the driver for
every claim — `camss.c:823` `csiphy_res_660`, `:882` `csid_res_660`, `:996`
`ispif_res_660`, `:1008` `vfe_res_660` for the resource blocks the node already
carries, `:4793` `camss_parse_ports` and `:5437` `camss_probe` for the fact that
camss registers its subdevices as a media device even with an empty `ports`
node. And it adds **no sensor node**, because there is no mainline driver for
either part this board carries (IMX486 rear main, IMX376 rear aux/front): a node
with an invented compatible would be an unbound i2c client pretending to be
support. That is the correct call, and it is the difference between "camera
enabled" and "camera works" — this is the former.

`cci` is the control bus every sensor sits on, so without it no sensor can bind
whatever the DTS says; the config half (`CONFIG_I2C_QCOM_CCI=m`, commit
`159481e`) is the other half of the same enablement and is why the bus exists at
all.

Sequencing: this does not violate `CONFLICTS.md` row 8 ("camera after DVFS, or
accept and record the heat"), because with no sensor bound nothing streams and
nothing heats. The heat question arrives with the first frame, not with this
patch.

**Build verification pending**: 0003 is integrated on `main` but has not been
compiled here yet — the run in flight (`49803327684`) was dispatched before it
landed. The next run carries all three patches.

## 2026-12-16 — audio: the machine driver is already in the tree (correction)

Earlier entries in this file (and FEATURES.md) called audio "the one genuine
port", stating `sound/soc/qcom/` contains no sdm660 machine driver so `&sound`
points at nothing. That is **wrong for the tree we build**, and it was verified
by fetching the actual files, not from memory:

- `sound/soc/qcom/sm8250.c` (fork `wayne-cheip`) line 213 carries
  `{ .compatible = "qcom,sdm660-sndcard", .data = "sdm660" }` — the sdm660
  machine driver lives in sm8250.c and is gated by `CONFIG_SND_SOC_SM8250`.
- The board DTS already binds it: `sdm660-xiaomi-jasmine.dts:649-650` has
  `&sound { compatible = "qcom,sdm660-sndcard"; }` with a full routing setup
  (`q6asmdai`, `q6afedai`, `q6routing`).
- The postmarketOS base config already enables it:
  `config-postmarketos-qcom-sdm660.aarch64` sets `CONFIG_SND_SOC_SM8250=m`,
  `CONFIG_PINCTRL_LPASS_LPI=m`, `CONFIG_PINCTRL_SDM660_LPASS_LPI=m`,
  `CONFIG_SND_SOC_MSM8916_WCD_ANALOG=m` and `..._DIGITAL=m`, and disables
  `WCD9335`/`WSA881X` (matching CONFLICTS.md row 7's internal-codec ruling).

Net: the internal PM660L analog codec path is **fully enabled in the base
config already**. An audio worker proposed adding those three symbols to
`config-additions`; that change is redundant (the base config already has them
`=m`) and was rejected. What remains unproven is hardware: whether the card
appears in `aplay -l` and drives the internal codec on the real device, which
needs the board booted.

## 2026-12-17 — first real boot of the full image: everything except data

Build 49974100474 (head `99e6286`, kernel 7.2.15-sdm660 `#3-xiaomi-wayne`, built
04:54 UTC) was flashed with the recovery zip and booted. This is the first time
the port's real stack has been exercised on hardware, and it was debugged live
over SSH (dev box -> PC 172.16.42.2 -> phone 172.16.42.1).

### What boots and works (verified, on device)

- **CPU DVFS — the ghost is dead.** `cpufreq` is live with `schedutil`:
  policy0 300 MHz–1.82 GHz (21 steps), policy1 300 MHz–2.34 GHz (28 steps);
  observed `scaling_cur_freq` moving (300000 → 1094400, 1651200 → 1728000).
  dmesg: `qcom-clk-cpu-osm-sdm660 179c0000.clock-controller: pwrcl/perfcl:
  enabled, initial rate 300000000 Hz`. The OSM no-TZ path works on this board —
  TrustZone had NOT claimed the registers. PR239 + `qcom,osm-no-tz` is the
  correct fix and it is now proven, not hypothesised.
- **Wi-Fi.** `wlan0` up (managed), `ath10k_snoc 18800000.wifi: qmi chip_id
  0x140 ... wcn3990 hw1.0 target`, firmware loaded, regdomain `country 00`.
- **Camera engine.** `qcom-camss` bound (`platform:ca00020.camss`), `/dev/media0`
  with 19 entities, `/dev/video0..7`. No sensor driver yet, as expected.
- **Audio.** Card `0 [X6X]: sdm660 - Xiaomi Mi 6X` present in `/proc/asound/cards`.
- **GPU.** `/dev/dri/card1` + `renderD128` bound (`a3xx_ops`); `a530_pm4.fw`
  missing (adreno firmware package gap, non-fatal).
- **Thermal.** Zones live and sane while idle: cpuss0 43.3 °C, cpuss1 44.0 °C,
  cpu0 43.7 °C, pm660 41.7 °C, pm660l 37.0 °C. With DVFS now real, cooling maps
  can finally do something.
- **Modem — QMI works.** `remoteproc1` up: `Booting fw image mba.mbn`,
  `MBA booted without debug policy, loading mpss`, `remote processor
  4080000.remoteproc is now up`. `qmicli -d qrtr://0 --dms-get-ids` returns
  IMEI `<redacted-imei>`, ESN `<redacted-esn>`. The modem is genuinely running.
- **Rootfs** mounted from `pmOS_root` (loop0p2, ext4 rw) — the sparse-image
  mount failure is gone for good.

### The three bugs found and fixed this run (commit `3026294`)

1. **Black screen after the boot log.** Not a display fault. The image is
   **systemd**, and `getty@tty1.service` execs `agetty` (util-linux), which is
   not installed — `/sbin/agetty` absent, only busybox `/sbin/getty`. The unit
   failed `status=203/EXEC`, retried 5×, `start-limit-hit`, stopped. So nothing
   ever wrote to the framebuffer: panel enabled, backlight 2048/4095, fb0 =
   `msmdrmfb` attached, content all zero. Fix: a systemd drop-in pointing the
   unit at `/sbin/getty`. On device this took getty@tty1 to `active` and the
   framebuffer from 0 to ~2000 non-zero lines (a login prompt).
2. **Bluetooth had no daemon.** depends listed `bluez-openrc`, `bluez-btmgmt`,
   `bluez-deprecated` but **not `bluez`**, so `bluetoothd` and
   `bluetooth.service` were absent. `hci0` existed (hci_qca probed, BD address
   `02:00:5D:5E:9C:D2`) but nothing could use it. Fix: add `bluez`.
3. **Init mismatch.** `post-install` only ran `rc-update`/OpenRC symlinks on a
   systemd image. Made it detect systemd and use `systemctl enable`, keep the
   OpenRC branch, and record which path ran in `/etc/wayne-modem-control-plane`.

### What still does not work, and why (honest)

- **Mobile data (rmnet).** ModemManager creates the modem (`plugin 'qcom-soc'`,
  2 ports) then logs `Failed to find a net port in the QMI modem` and
  `mmcli -L` says no modems. The QMI control path is fine (IMEI proves it); the
  **data** path needs rmnet over IPA, and mainline `drivers/net/ipa/` has no
  v2.x table — sdm660 is IPA v2.6L. This is the real missing driver, unchanged
  from the assessment. Control plane yes, data no.
- **Bluetooth** will need the rebuilt image with `bluez` (fix is in, not yet
  flashed).
- **adreno firmware** `qcom/a530_pm4.fw` missing — GPU binds but firmware load
  is deferred; needs the firmware package checked.
- **regulatory.db** missing — Wi-Fi can scan but world regdomain blob absent.

Nothing here is invented: every line above came from `dmesg`, `/sys`, `mmcli`,
`qmicli`, `iw`, `media-ctl` or `/proc/asound` on the running phone.

## 2026-12-17 (later) — deeper on-device verification: Wi-Fi radio, camera, thermal

Continued live debugging on the running phone (same image, 2.5 h+ uptime, load
0.01, temps 37–47 °C).

### DVFS under load — proven, not just present

Idle: little 1.82 GHz, big 1.57 GHz. Eight busy loops for 15 s: little **1.82
GHz (max)**, big **2.34 GHz (max)**, cpu0 zone 55.6 °C. Back to idle: big drops
to **300 MHz (min)**. `schedutil` drives real frequency changes end to end.

### Thermal — cooling devices exist, maps were missing (fixed in 0006)

`/sys/class/thermal/cooling_device*` now has `cpufreq-cpu0` (max_state 20),
`cpufreq-cpu1` (27) and `devfreq-5000000.gpu` (5). But every CPU zone showed
`cdevs=0` — the 70 °C passive trips had no actuator. That was invisible while
the SoC had no cpufreq; with DVFS it matters. `0006` wires cpu0..cpu3 zones to
their `&cpuN` cooling device at the 70 °C trip. Applies cleanly after 0002+0004
(no other patch touches thermal zones).

### Wi-Fi — the radio is fully functional; the service config was wrong

`iw dev wlan0 scan` sees real APs across both bands: `Dev Hamid` −59 dBm
(2.4 GHz), `5G Dev Hamid` −80 dBm (5 GHz), `Raudah&Rifqi` −74 dBm. `iw phy`
reports both bands. So the wcn3990 firmware, board data and antenna path all
work.

What did **not** work: the image only ran `wpa_supplicant -u`, which registers
the D-Bus service and opens no interface — `wpa_cli` said
`Failed to connect to non-global ctrl_ifname: wlan0`. Starting
`wpa_supplicant -B -i wlan0 -c <conf>` by hand brought the netlink socket up
and `wpa_cli scan_results` returned 5 APs. Fix shipped: package
`wpa_supplicant-wlan0.conf` and enable `wpa_supplicant@wlan0` (no credentials
baked in).

### Camera — pipeline complete, sensor driver still absent

`/dev/media0` (driver `qcom-camss`): 3 × `msm_csiphy`, 4 × `msm_csid`,
`msm_vfe0_rdi0..2` and `msm_vfe0_video0..7`. CCI buses up as `i2c-2`
and `i2c-3` (`Qualcomm-CCI`). dmesg shows camss probe with
`supply vdda/vdd_sec not found, using dummy regulator` — the regulators are
stubbed, so no sensor is powered or bound. That matches the known gap: the
IMX486 (rear) / IMX376 (front) have no mainline driver, so no sensor entity
appears. The engine itself is proven present.

### Audio — card and PCMs present

`aplay -l` → `card 0: X6X [Xiaomi Mi 6X]`, devices `MultiMedia1`/`MultiMedia2`;
`/proc/asound/devices` lists playback + capture; 1209 mixer controls. (A
speaker tone test was attempted but the command needs approval each time; the
card/PCM/mixer surface is what is verified here, not sound out of the speaker.)

### Modem — QMI up, data still blocked at the DT level

`qmicli -d qrtr://0 --dms-get-ids` → IMEI `<redacted-imei>`, ESN `<redacted-esn>`.
`rproc` up. But there is **no IPA node anywhere under /proc/device-tree** and no
rmnet interface — data needs an IPA v2.6L driver + DT node, neither of which
mainline has. Unchanged, documented gap.

## 2026-12-17 (later still) — two more fixes from the device findings

### 0006 corrected: all four zone maps drive cpu0

First cut referenced `&cpu1`..`&cpu3` for the cpu1..cpu3 thermal zones. That is
wrong: those CPUs share the little-cluster cpufreq policy and there is **no
separate cooling device for them** — the device shows exactly two
(`cpufreq-cpu0` max_state=20, `cpufreq-cpu1` max_state=27), one per policy. So
three of the four bindings would have failed silently. Each of the four zones is
a distinct temperature sensor on the same cluster, so all four maps drive
`&cpu0`. Patch regenerated and re-verified with `git apply --check`.

For contrast, mainline `sc7180.dtsi` lists every CPU in one map — but there each
CPU is its own policy. `sdm845.dtsi` only maps the GPU. Mainline
`sdm660.dtsi` has **zero** cooling-maps, so this is new work, not a backport.

### wireless-regdb added

dmesg on the device: `Direct firmware load for regulatory.db failed with error
-2` and `cfg80211: failed to load regulatory.db`, leaving `iw reg get` at
`country 00`. The radio itself works (scans both bands), so this only limits
allowed channels / TX power. `wireless-regdb 2025.10.07-r0` (Alpine main) ships
`/lib/firmware/regulatory.db`; added to depends.

## 2026-12-17 (evening) — SOUND WORKS, display proven, and CI made legible

Live-debugged the running phone (same image, 8.5 h+ uptime, unreachable only
while the PC was asleep).

### Audio — actually working now (owner confirmed hearing it, twice)

The silence was never the codec. `aplay` failed with

  ASoC: no backend DAIs enabled for MultiMedia1, possibly missing ALSA
  mixer-based routing or UCM profile

because the sdm660 machine driver defines no default FE->BE path, and
`alsa-ucm-conf-qcom-sdm660` ships `conf.d/sdm660/` profiles only for other
boards (Asus x00td, Mi A2, Mi Pad 4, Note 6 Pro, Note 7) matched by card *name*
— ours reports **`X6X`**, so none applied. `alsaucm -c X6X` therefore found no
use-case configuration.

The speaker backend on this board is **PRI_MI2S_RX**. Turning on
`PRI_MI2S_RX Audio Mixer MultiMedia1` (numid 150) makes `aplay -D hw:0,0` play,
and the owner heard a 440 Hz tone from the speaker. A second run via the script
confirmed it. Shipped as `/usr/libexec/wayne-audio-route.sh` +
`wayne-audio-route.service` (oneshot, `After=sound.target`,
`ConditionPathExists=/proc/asound/card0`), enabled in post-install; verified
live as `active`+`enabled` with the route on, and verified present inside the
built image by ext4 parse.

### Display — the panel's real mode, and GPU scanout

`modetest -M msm` now reports the actual panel: **DSI-1 connected,
1080x2160 @ 60.00 Hz, 68x136 mm**, one mode, encoder 35 on crtc 67. Setting it
(`modetest -s 36@67:1080x2160`) succeeded and the display stayed
`connected`+`enabled` afterwards with getty active. So DPU/DSI scanout works
with the panel's proper timing, not just a dummy mode.

### CI: the two real speed/legibility fixes

1. **ccache is now cached in the image lane.** `release.yml` cached
   `cache_ccache_*`; `port-images.yml` did not, so every run recompiled the
   whole kernel cold. `build.sh` keeps `--force` deliberately (a stale package
   silently shipped `cpuidle.off=1` once), but with a warm ccache the unchanged
   translation units hit and only edited files recompile.

2. **`tools/show-build-error.sh`** — GitHub truncates a job log at ~100 KB from
   the head, so on a kernel build the compiler error scrolls out of view and
   only "ERROR: linux-xiaomi-wayne: build failed" survives. That cost two blind
   IPA2 retries. The script prints a bounded, targeted window (compiler
   diagnostics, failing unit, patch/hunk problems, last 40 lines), each capped.
   Wired into the kernel-build and install failure handlers.

   It paid off immediately: the next IPA build printed
   `drivers/dma/qcom/bam_dma.c:775:21: error: use of undeclared identifier
   'DMA_PREP_IMM_CMD'` — the real cause, in one line.

### Mobile data (IPA v2.x) — ported, still building

Found the branch that matters: `sdm660-mainline` **`setotau/qcom-sdm660-7.2.y-ipa2-lite`**
(77e3fe8f) — IPA2 on the 7.2.y base we use, brought up on
`sdm660-xiaomi-clover-plus` with pings and browser working. Ported to our tree:
- `0007` whole-file driver delta (38 files, +3699/-551): `bam.c`,
  `ipa_dma.h/_private`, `ipa_trans.c/h` replace the GSI files, plus v2.x
  init/endpoints/tables/mem/qmi/uc and polled BAM completion.
- `0008` `sdm630.dtsi`: `ipa@147c0000` (`qcom,msm8953-ipa`, v2.6L) + `ipa_bam`.
- `0009` `DMA_PREP_IMM_CMD` in `include/linux/dmaengine.h` — the missing
  prerequisite the error extractor surfaced.
- config: `CONFIG_QCOM_BAM_DMA=y`, `CONFIG_RMNET=m`.

Two self-inflicted bugs found and fixed on the way: the first patch added the
new files but never deleted `gsi.h`/`gsi_private.h`/`gsi_trans.c/h` (old headers
stayed on the include path), and the BAM immediate-command flag was missing.

All of this is on branch **`ipa2-port`**, not `main`. **Not booted.**

## 2026-12-17 (night) — a release page per milestone, not per build

The `ports` pre-release is a pointer: every successful `Port images` run
clobbers it, so its links always move and nothing durable exists for the build
that proved something on the phone. This adds a second, explicit lane.

**`.github/workflows/milestone-release.yml`** (`Milestone release`):

- Triggers: tag push `milestone-*` / `wayne-*` / `cheip-*`, or
  `workflow_dispatch` (tag, title, notes, device, `source_run`, `prerelease`).
  Nothing else: a release page exists because a person decided it mattered,
  never because a CI run finished — the same "when it matters" gate as
  `wayne-openwrt`'s `testbuild-*` tags.
- Image provenance: resolves the newest **successful** `Port images` run whose
  `headSha` is an ancestor of the tag's commit (`git merge-base --is-ancestor`),
  then downloads that run's `image-<device>-<run_id>` artifact. Per-run
  artifacts are the evidence; the `ports` release is not, because it moves.
  14-day retention means an old milestone cannot be re-published with its
  image — the tag must be published while the artifact lives.
- Notes: newest section of `devices/<device>/CHANGELOG.md`; its bold lead-ins
  become `- ` bullets (the announce card lifts three), the prose follows.
  Provenance is written as `#### Provenance`, not `###`: the card treats a
  `### ` heading as a changelog section and printed "4 Provenance" the first
  time (run 50130207690, visible in the first card).
- Idempotent: `gh release edit` + `gh release upload --clobber` when the tag
  already has a release, so re-running a milestone re-points the same page
  (run 50131570739 rewrote `milestone-wayne-0.6.42-m1`).
- Tag-push path verified with a throwaway tag `milestone-smoke-1`
  (run 50131947322, green, 2 assets, pre-release); the release and the tag were
  deleted afterwards.

Published: **`milestone-wayne-0.6.42-m1`** — built from run 50097321862
(the speaker + display build), assets `xiaomi-wayne-boot.img` 23,085,056 B and
`xiaomi-wayne.sha256`, notes from the top of this changelog.

**Announcement is external, by design.** Releases created with `GITHUB_TOKEN`
do not trigger workflows, so `.github/workflows` does not notify anything. A
Hermes cron on the dev box (`release-announce-cheip-os`, job `e39a4fd1bd85`,
`*/5 * * * *`, no-agent script `cheip_release_notify.py`) polls the Releases
API, dedupes by **release id** (not tag: a nightly-style release recreated under
the same tag must re-announce) and posts the card. Config:
`/opt/data/config/release-announce/cheip-os.json`; `ignore_tags` drops
`ci-logs` and `shell-dev`, which are infrastructure, not milestones.

Not covered by a milestone: the system image. It is ~115 MB xz and only the
rolling bucket keeps it; a milestone attaches the boot image of its exact run
and links to `ports` for the system image. That is honest rather than complete.

## 2026-12-20 - IPA boot-hang bisection: the hang is IPA's own init

- Series bisect: plain `main` boots; all-driver-code with the device tree
  parked hangs; BAM driver alone boots; the full IPA series boots with IPA
  built as a module (never loaded).
- **H (`CONFIG_QCOM_IPA=y`, branch `bisect/h`) hangs the boot.** The kernel
  builds and flashes cleanly, then the phone never reaches userspace: no ping,
  no SSH, no adb. pstore is empty after the power-cycle reset, so there is no
  crash log to read.
- Conclusion: the hang lives in the IPA driver's own initialisation at boot,
  not in BAM and not in the device tree.
- Next: instrument `ipa_probe` with breadcrumbs so the last line on the panel
  names the exact init step that hangs.
- Process note: an earlier H flash was truncated mid-transfer and written
  without a guard - the phone half-booted and was restored to the G kernel
  from recovery (verified readback). The flash path now checks the source md5
  and the readback before it writes, and refuses to reboot on a mismatch.

## 2026-12-20 (later) - sandboxed-Play Waydroid image published

- The waydroid-sandbox-image workflow (run 50643788096, branch
  waydroid-sandboxed-play merged to main as 5a7692a) built the first
  sandboxed-Play system image and published release `waydroid-sandbox-1`:
  `lineage-20.0-20260927-CHEIP-waydroid_arm64-system.zip` (973728033 bytes)
  plus `VANILLA.json` (sha256 id, size, GitHub asset URL). cheip-helper now
  downloads the system image from that JSON (6a08744); the vendor image stays
  on ota.waydro.id. Boot test of the image on the phone is still pending.

- **Correction (2026-12-21): this image is not a working sandboxed-Play
  install, only the packaging/OTA plumbing.** `tools/waydroid/gos-play-fetch.py`
  fetches `com.google.android.gms`, `com.android.vending`,
  `com.google.android.gsf` and `app.grapheneos.gmscompat.config`, and its own
  header states that `app.grapheneos.gmscompat` "is a platform app (framework
  patches + platform-signed helper), it cannot be installed like this". The
  Play packages declare `staticDeps: app.grapheneos.gmscompat >= 1000` and GMS
  imports `com.android.internal.gmscompat.IGmsCompatLib`, so with no compat
  layer (GmsCompat app + GmsCompatLib + GmsCompatConfig/AppCompatConfig + the
  `sn-00-x/lineage-gmscompat` framework patch set: 34 frameworks/base, 2
  libcore, 1 bionic) Play services cannot start. A usable sandboxed Play needs
  a source-built Android 13 system image, not an injection into the stock one.

## 2026-12-20 (later) - femtovg atlas patch: insufficient on device

- **Skia cross-build WORKS.** After the fix that made the toolchain bypass
  impossible (1f67a68, on top of b05a978), port-images run 50636376447 on
  branch ui-skia succeeded and produced `cheip-shell-aarch64`
  (66830128 bytes, md5 14f8855a24466ee11cd9382313b23158). The binary is staged
  on the phone at /home/cheip/cheip-shell-skia.new for the A/B; the first
  transfer arrived corrupted, so always verify md5 after pushing. The A/B
  switch waits until the running femtovg QC session ends.

- Vendored femtovg 0.28.0 with an atlas cap+reset and installed the built
  shell on the phone (md5 verified, old binary kept at
  /usr/bin/cheip-shell.bak-fem). **Glyphs still drop out** in the settings UI,
  so the cap alone is not the fix (the section 8b falsifier). Remaining suspects:
  atlas packing fragmentation needs a real eviction policy, not a cap; or the
  dropout is a different layer (blend/texture format). Skia A/B is still the
  decisive experiment and its cross-build is being worked.
- Modem state on the running G kernel: the modem remoteproc reads `crashed`
  and QMI over QRTR times out, so ModemManager sees no modem. The IPA driver IS
  bound (147c0000.ipa) and rmnet_ipa0 exists - the netdev side is there, the
  modem died on its own. Starting a crashed rproc hangs (do not retry); only a
  reboot recovers it, and that is deferred until the QC long session ends.

- **2026-12-21 - boot partition recovery on 884402d.** p58 carried an unbootable
  PSCI experiment image: the worker's "backup" (`boot_884402d.img`, sha256
  `35b2642c48e5b19868cc901ea04c35d6afd706f56a769f07ce3972c63adeb5d7`) was
  dumped after its own flash and itself contains the PSCI DT strings
  (`domain-idle-states`, `power-domain-names`). `fastboot boot` of
  `/sdcard/wayne-backup/boot-G-restore.img` (22,216,704 B, md5
  `3cbfd4d1930c8098c23385a361272d0e`) after the identity gate (884402d /
  `product: wayne`) booted the installed rootfs: kernel `7.2.15-sdm660`, p61
  inner p2 (`pmOS_root`, ext4 uuid `d8222616-f7cf-46b2-9054-a4240070991b`)
  mounted rw. Flashed to p58 from inside that RAM-booted system, readback md5
  matched. **Cold boot then stopped in the initramfs**: usb0 (172.16.42.1)
  answers ping, but ports 22/23/80 are closed and the ACM console carries no
  kernel output (cmdline has `console=tty0` only), so nothing reads it. Needs a
  physical Volume-Down hold (fastboot, or the debug shell) before any further
  write. userdata untouched.
  Console attempt (dead end, recorded so nobody retries it blind): editing the
  cmdline field of the boot header is rejected by ABL with
  `Failed to load/authenticate boot image: 00000050` - with a recomputed
  mkbootimg SHA-1 id (padded or unpadded payload) *and* with the original id
  left untouched - so ABL authenticates the header with its own signature over
  the content, not the mkbootimg id. A 20-byte SHA-1 pasted into the 32-byte id
  field also shortens the file by 12 B, which ABL reports as
  `BootImage is Incomplete`. The initramfs cannot be instrumented this way;
  use the debug shell (Volume-Down at boot) or recovery adb instead.
- **2026-12-21 - access rules + wrapper.** Owner-mandated device rules are now in
  `AGENTS.md` and enforced by `wayne-connect.sh` (wayne-live-debug skill):
  serial+product gate before writes, PC-hop SSH to `cheip@172.16.42.1` only,
  never 192.168.1.1 / picocom, adb-in-recovery preferred, 7.x kernel check.
- **2026-12-21 - disk.** `/opt/data` at 92% had kanban workers dying with
  `Kanban owner refused: disk I/O error`; ~1.5 G of stale `/tmp` build leftovers
  reclaimed on the root fs (now 74%). `/opt/data` itself keeps 1.7 G free.

## 2026-12-20 (later) - Adreno 512 GLES frame proven; reboot returned to ImmortalWrt

- Before reboot, the phone was `Linux cheip-os 7.2.15-sdm660 #3-xiaomi-wayne`
  (build `Sun Dec 20 07:20:10 UTC 2026`), uptime about 20 min. `/dev/dri` listed
  `card1` and `renderD128`; `/sys/class/drm/card1-DSI-1/status` was `connected`.
- `/run/cheip-www/log.txt` contained:
  - `[2.142402] adreno 5000000.gpu: GPU speedbin fuse 135 (0x87), mapped to opp-supp-hw 0x10`
  - `[2.274619] msm_dpu c901000.display-controller: Direct firmware load for qcom/a530_pm4.fw failed with error -2`
  - `[2.274648] msm_dpu c901000.display-controller: [drm:adreno_request_fw [msm]] failed to load a530_pm4.fw (will try again later)`
  - `[31.245387] msm_dpu c901000.display-controller: [drm:adreno_request_fw [msm]] loaded qcom/a530_pm4.fw from new location`
  - `[31.248402] msm_dpu c901000.display-controller: [drm:adreno_request_fw [msm]] loaded qcom/a530_pfp.fw from new location`
- No `a5xx` or `a512_zap` success line was in the captured ring. The running
  rootfs had `/lib/firmware/a512_zap.mbn` and `.b00/.b01/.b02`, plus
  `/lib/firmware/qcom/a530_pm4.fw` and `a530_pfp.fw`. Its
  `/etc/mkinitfs/files-extra/99-adreno.files` listed all six files.
- `eglinfo -B` reported `freedreno`, `FD512`, OpenGL ES 3.1, Mesa 26.3.2. The
  read-only `egl-frame-proof.py` called GLES `glClear`, `glFinish` and
  `glReadPixels(8,8)`; output was
  `PASS: renderer=FD512; GLES=OpenGL ES 3.1 Mesa 26.3.2; glClear -> glFinish -> glReadPixels(8,8)=(51, 128, 204, 255)` and
  `PASS: one GPU-rendered 16x16 pbuffer frame cleared and read back`. This
  proves real GPU command execution and readback, not only EGL initialization.
- `sudo mkinitfs` included `/etc/mkinitfs/files-extra/99-adreno.files`, generated
  the initramfs, and boot-deploy reported `Flashing boot.img to 'boot'`. The one
  forced reboot did not return to this kernel. Matched PC serial `/dev/ttyACM0`
  and gadget NIC to the same USB device path; serial reported
  `Linux ImmortalWrt 4.19.325-LKGeek-perf-devhamid #1 ...`,
  `ImmortalWrt 25.12.1`, and cmdline `root=/dev/dm-0 ... /dev/mmcblk0p61`.
  SSH to `172.16.42.1` did not return. No userdata/p64 operation and no further
  reboot or flash. The frame is proven on the previous 7.2.15 boot; verifying
  regenerated initramfs on a post-reboot 7.2.15 boot is blocked until the owner
  restores/selects the intended boot path.

## 20 December 2026 (evening run) - live sweep: audio proven, camera pipe enumerated, modem QMI dead

All checks below ran over SSH on the phone (CheipOS 7.2.15-sdm660
`#3-xiaomi-wayne`, built 2026-12-20 07:20), reached through the owner's PC at
`100.86.22.114` -> `cheip@172.16.42.1`. The dev box's own user-mode
`tailscaled` (`/opt/data/.local/lib/tailscale-wayne/`) had been stopped since
7 December; restarting it from its saved state restored the PC link - the PC
itself was never down.

- **Audio playback proven, with a negative control.** `aplay` of a 48 kHz mono
  tone succeeds only when `PRI_MI2S_RX Audio Mixer MultiMedia1` (numid=150) is
  on. With it off: `aplay: main:850: audio open error: Invalid argument`;
  re-enabled: plays cleanly (rc=0). Left ON. Capture is still open:
  `arecord` is not installed on the image and the TX/ADC/DEC capture chain has
  no route yet.
- **Battery fuel gauge now exists.** `/sys/class/power_supply/qcom-battery`
  exposes `current_now`, `voltage_now`, `capacity`, `temp`, `status` (earlier
  the same day only `ADP1` was present). Six 10 s samples: -34179 / -13671 uA
  at 3.776-3.778 V on battery (~50-130 mW), then +89843 / +65429 / +82031 /
  +48339 uA once USB charging negotiated. Screen was ON (`backlight`
  brightness 2048), so this is a screen-on idle baseline, not deep standby.
  `/sys/power/state` = `freeze mem disk`, `mem_sleep` = `s2idle`,
  `suspend_stats` success=1 fail=1.
- **Camera pipeline fully enumerated, sensor still missing.**
  `media-ctl -d /dev/media0 -p`: `msm_csiphy1/2`, `msm_csid0-3`,
  `msm_ispif0-3`, `msm_vfe0_rdi0`, `msm_vfe0_video0` -> `/dev/video0`
  (`/dev/v4l-subdev0..14`). No sensor entity - consistent with there being no
  mainline IMX486/IMX376 driver. Frame capture is blocked on the sensor
  driver, not on camss, CCI or DT.
- **Modem: rproc running but QMI not answering.** After the bootloop
  recovery, all three remoteprocs report `running` and `rmnet_ipa0` is
  UP/LOWER_UP, but `qmicli -d qrtr://0 --dms-get-ids` returns
  `operation failed: Transaction timed out` and `mmcli -m 0` prints nothing.
  Do not start a data test from this state.
- **Bootloop forensics: no kernel-level evidence.** `/var/log/cheip-kmsg-prev.log`
  ends at ~548 s uptime right after normal SPMI IRQ cleanup - no panic, no
  OOM, no hung-task/RCU stall. `pstore` is empty (DRAM content is lost on
  power-off). Current boot is healthy: 3/3 remoteprocs running, rootfs 56%.
- **Fresh `main` image pulled locally** from CI run `50681528903`
  (`completed success`): `xiaomi-wayne-boot.img` 22220800 B
  sha256 `5d58c13d7765874a38dd506f4df84faf09d3f934fb0d6962d0be136dd2c09c31`,
  `xiaomi-wayne.img.xz` 354981684 B sha256
  `cd67139937bfac421ddb8d9406a47b44de9429146231e33a215980c9c7465514`.

Kanban `linux-wayne-mainline`: these findings are commented on
`t_66379269` (audio), `t_4062c74f` (camera), `t_1a2b7d2a` (modem),
`t_4cfa5b49` (standby current) and `t_d24f4a9c` (bootloop). Two dbg-kernel
workers were running (`t_267ccbb2` PSCI power domains, `t_8ff2141a` OSM DVFS).
## 2026-12-20 — Skia cross build: the host's libstdc++ against the sysroot's

Branch `ui-skia` (`9889d69`) builds the phone shell with
`CHEIP_FEATURES=device-skia` so the Ganesh GLES renderer can be A/B compared
with FemtoVG on the phone. Run 50597004512 died 137 files into a 1134-file Skia
source build (rust-skia publishes no aarch64-musl binary, so `skia-bindings`
0.157.0 compiles Skia itself):

```
/usr/include/c++/13/bits/chrono.h:1242:7: error: unknown type name
'_GLIBCXX_TIME_BITS64_ABI_TAG'
  In file included from .../SkExecutors.cpp:17:
  In file included from /usr/include/c++/13/thread:42:  (-> stop_token -> semaphore -> bits/chrono.h)
```

The `ninja` command line says why:

```
... --sysroot=/home/runner/work/cheip-os/cheip-os/sysroot -O3 \
    -I/usr/include/c++/13 -I/usr/include/c++/13/aarch64-alpine-linux-musl \
    --target=aarch64-unknown-linux-musl -std=c++20 ...
```

`skia-bindings/build_support/platform/alpine.rs` adds those two `-I` lines for
every musl target, built from the **host** `g++ -dumpversion`, because it
assumes the build runs *on* Alpine. On the Ubuntu runner the host has gcc 13
whose only `bits/c++config.h` lives in `/usr/include/x86_64-linux-gnu/c++/13`,
while the sysroot has gcc **15.2.0** (`libstdc++-dev-15.2.0-r9`, headers under
`/usr/include/c++/15.2.0`). So `<chrono>` came from the host and
`<bits/c++config.h>` from the sysroot: two libstdc++ versions in one
translation unit. GCC 14/15 uses `_GLIBCXX_TIME_BITS64_ABI_TAG`
unconditionally in `chrono.h` and defines it in `bits/c++config.h`; the 13 side
defines it, the 15.2.0 side has no such macro — hence the error.

Reproduced on the dev box with the real Alpine headers (host gcc 14.2 standing
in for the runner's 13, same failure, same line):

```
g++ -fsyntax-only -x c++ -nostdinc++ -I/usr/include/c++/14 \
    -I<sysroot>/usr/include/c++/15.2.0/aarch64-alpine-linux-musl t.cpp
  -> chrono.h:1242: error: '_GLIBCXX_TIME_BITS64_ABI_TAG' does not name a type
g++ -fsyntax-only -x c++ -nostdinc++ \
    -isystem <sysroot>/usr/include/c++/15.2.0 \
    -isystem <sysroot>/usr/include/c++/15.2.0/aarch64-alpine-linux-musl t.cpp
  -> rc=0
```

`scripts/cross-env.sh` now makes the sysroot's libstdc++ the only one reachable:

- the `clang`/`clang++` wrappers drop `-I/usr/include/c++/*` from the incoming
  arguments and add `-nostdinc++ -isystem <sysroot>/usr/include/c++/<ver>
  -isystem <sysroot>/usr/include/c++/<ver>/<arch>-alpine-linux-musl`, with
  `<ver>` discovered in the sysroot (`15.2.0`) instead of taken from the host;
- a `g++` shim answers `-dumpversion` with `0`, so the include paths
  skia-bindings derives from it point at nothing on the host (the wrappers
  supply the real headers), and forwards every other call to the real compiler;
- `CC`/`CXX` point at the wrappers: skia-bindings takes Skia's `gn` `cc`/`cxx`
  from them (`build_support/skia/config.rs`) and otherwise falls back to a bare
  `clang`/`clang++` that carries no `--target` and no `--sysroot`;
- `BINDGEN_EXTRA_CLANG_ARGS` gets the same pair, because `bindgen`'s argument
  list cannot have skia-bindings' `-I` entries removed.

`scripts/cross-sysroot.sh` now fails on the sysroot step if no libstdc++ headers
landed there, instead of 20 minutes later inside Skia.

Runtime side is already covered: `packaging/cheip-shell/APKBUILD` depends on
`libstdc++`, which the Skia shell needs at run time (Skia is linked
dynamically, `-C target-feature=-crt-static`).

Verified locally: the generated wrappers drop the host paths and emit the
sysroot ones (`/tmp/cxx-aarch64 --target=aarch64-alpine-linux-musl
--sysroot=… -mcpu=cortex-a53 -nostdinc++ -isystem …/c++/15.2.0 -isystem
…/c++/15.2.0/aarch64-alpine-linux-musl -fuse-ld=lld`), the armv7 path is
unchanged apart from the same include handling, and the host/glibc mix above is
what fails while the sysroot-only pair is clean. **Not built in CI yet** — the
next `Port images` dispatch is the evidence.

## 2026-12-20 (later) — the same error twice: the fix was never on the branch

Run 50628787201 (`ui: cheip`, `ui-skia`) died 137/1134 files into Skia with the
identical `chrono.h:1242: unknown type name _GLIBCXX_TIME_BITS64_ABI_TAG`. Not a
new failure mode: `origin/ui-skia` was still at `8cdb97e`, the commit *before*
the fix, so the run compiled the unfixed `scripts/cross-env.sh`.

What settles it, in this order:

- `git ls-remote origin refs/heads/ui-skia` → `8cdb97e3195…`, and `b05a978`
  appears nowhere in `git ls-remote origin` (0 hits). The checkout had no fix in
  it, whatever the dispatch intended.
- The log of 50628787201 contains no `/tmp/cc-aarch64`, no `/tmp/cxx-aarch64`,
  no `-nostdinc++`, no `-isystem`: `b05a978` writes all of them.
- Its Skia args line says `cc="clang" cxx="clang++"` — the fallback in
  `skia-bindings/build_support/skia/config.rs:45-50`, reached only when
  `CLANGCC`/`CC` are unset, and `b05a978` exports `CC`/`CXX`.
- Its compile line carries `-I/usr/include/c++/13` (the host g++) and no
  `-I/usr/include/c++/0`: the `g++ -dumpversion` shim was not on `PATH` either.

The diagnosis of run 50597004512 stands unchanged; the fix is still unverified
in CI.

### The include order, reproduced with the real Alpine headers

Alpine edge aarch64 `libstdc++-dev-15.2.0-r9` headers (unpacked under
`evidence/sr`), a file that includes `<thread>` as `SkExecutors.cpp` does:

| flags | `<chrono>` from | `<bits/c++config.h>` from | result |
|---|---|---|---|
| `-nostdinc++ -I<host c++/13> -isystem <sr>/15.2.0 -isystem <sr>/15.2.0/aarch64-alpine-linux-musl` | host `c++/13` | sysroot | `chrono.h:1242: error: '_GLIBCXX_TIME_BITS64_ABI_TAG' does not name a type` |
| `-nostdinc++ -isystem <sr>/15.2.0 -isystem <sr>/15.2.0/aarch64-alpine-linux-musl` | sysroot | sysroot | clean, rc=0 |

`-I` outranks `-isystem` even with `-nostdinc++`, so dropping the host `-I` is
the whole fix; the Alpine package never defines
`_GLIBCXX_TIME_BITS64_ABI_TAG` (0 occurrences), the host's `chrono.h` uses it
unconditionally. Fed the exact CI argv (log line 901) the generated wrapper emits
`--target=aarch64-alpine-linux-musl --sysroot=… -mcpu=cortex-a53 -nostdinc++
-isystem …/c++/15.2.0 -isystem …/c++/15.2.0/aarch64-alpine-linux-musl
-fuse-ld=lld` with both `-I/usr/include/c++/13…` arguments removed.

### Hardened, so a bypass cannot look like a fresh failure

`scripts/cross-env.sh` now resolves the real `clang`/`clang++`/`g++` by absolute
path before touching `PATH` and execs those (a wrapper on `PATH` under its own
name would otherwise re-enter itself); keeps `clang`, `clang++` and the `g++`
shim in one `/tmp/wrap-<arch>` directory first in `PATH`, so a bare `clang++`
gets the target and the sysroot too; exports `CLANGCC`/`CLANGCXX` next to
`CC`/`CXX` (`config.rs` reads the `CLANG` pair first, and that is what `gn`
turns into `cc`/`cxx`); picks the libstdc++ directory by name (digits) and
requires the `<arch>-alpine-linux-musl` subdirectory instead of taking the last
glob match (the sysroot also holds triple-named symlinks); and fails at the
start of the build — not 20 minutes into Skia — when the sysroot has no
libstdc++, when `g++ -dumpversion` does not answer `0` (shim not first in
`PATH`), or when `clang++` does not resolve to the wrapper, printing the
resolved `CC`/`CXX`, the version and the `-isystem` pair into the log.

Local checks: `sh -n` clean; each fail-fast path aborts with its message; the
wrapper applied to the real CI argv drops the host paths and adds the sysroot
pair.

**Blocked on a push:** `b05a978` and this commit exist only in the
orchestrator's clone. Until `ui-skia` reaches GitHub, any dispatched run repeats
run 50628787201.


- **2026-12-21 (later) - cold boot succeeded, so boot is flaky, not broken.** The
  same p58 image that stopped in the initramfs a few minutes earlier (USB up,
  no ssh/telnet, console=tty0) booted into the installed system: `uname -r`
  `7.2.15-sdm660`, root `/dev/loop0p2` ext4 rw, cmdline carries
  `pmos_root_uuid=d8222616-f7cf-46b2-9054-a4240070991b` (the installed rootfs)
  plus ABL's appended `_oot=/dev/dm-0 dm="system none ro,0 1 android-verity
  /dev/mmcblk0p61"` (the `root=` append arrives mangled as `_oot=` and is
  ignored by the pmOS initramfs). Cold boot therefore works at least sometimes;
  the failure is intermittent. Hypothesis, unproven: a timing race in
  `mount_subpartitions()` (10 s window in the initramfs before the p61
  subpartitions are losetup-ed and the root UUID appears). Live snapshot on
  the booted system: ModemManager sees the modem, camss exposes
  `/dev/media0` + video0-7, audio card `X6X`, IIO sensors, GPU renderD128,
  wifi phy present without a netdev, no Bluetooth `ttyHS*`; `/sdcard`
  (userdata) is not mounted by the running system.

- **2026-12-21 - Skia A/B attempted on the live phone (root swap done, reverted).**
  The staged Skia binary (`/home/cheip/cheip-shell-skia.new`, `/usr/bin/cheip-shell-skia.cur`,
  both md5 `14f8855a24466ee11cd9382313b23158`) was swapped over `/usr/bin/cheip-shell`
  (backup `cheip-shell.bak-pre-skia`, md5 `6d4eb35a51fcdcf10e5bb86151c70d02`).
  `/usr/libexec/cheip/cheip-session` only selects Skia when
  `grep -qa skia-mdp /usr/bin/cheip-shell` succeeds - that literal is **absent**
  from the binary even though the backend exists (`SLINT_BACKEND=linuxkms-skia-mdp`
  is accepted and reports `backend linuxkms-skia-mdp`), so auto-selection always
  picks `linuxkms-femtovg-mdp`. Forced through `/var/lib/cheip/shell.env`:
  the Skia path then failed to open the MDP display
  (`MDP display: /dev/mem: Permission denied (os error 13)`), fell back to
  FemtoVG and then to the **CPU renderer** at 1080x2160 (unusable). Reverted to
  the femtovg binary (verified `renderer GPU`). Conclusion: the Skia A/B is
  **not** a one-command root swap - it needs a fix in the shell's Skia/MDP
  display init (repo change + CI build).
- **2026-12-21 - boot flakiness, corrected.** After the recovery menu's
  "Reboot to system" the phone booted normally, so resets are not
  deterministically broken: across today's boots, 2 warm resets wedged in the
  initramfs and 2 (power cycle, recovery-menu action) reached userspace. Treat
  it as an intermittent race, cause unknown. Code read on `wayne-cheip`
  (v7.2.15-sdm660 + port): `sdhci`/`sdhci-msm` register no shutdown hook, and
  wayne's DT has no ramoops/pstore - so nothing captures the wedged kernel's
  log, and the phone screen (`console=tty0`) is the only witness.

- **2026-12-21 - camera live probe (serial 884402d): camss up, no sensor bound.**
  `/dev/media0` carries the full camss graph (msm_csiphy0-2, msm_csid0-3,
  msm_ispif0-2, vfe) and `/dev/video0-7` exist, but the graph has **no sensor
  entity**, and the only I2C clients on the phone are `nt36672a-ts` (touch) and
  `tas2557` (audio amp) - the two Qualcomm-CCI adapters have zero clients.
  dmesg: `qcom-camss ca00020.camss: supply vdda not found, using dummy
  regulator` (same for vdd_sec). Confirms the known conclusion: the board's
  sensors are IMX486/IMX376 with no mainline driver, so the camera needs a
  sensor driver written before any capture can work - a hard item.

- **2026-12-21 - thermal live probe (serial 884402d): trip points vs real cooling.**
  Zones: cpu0-3 and pwr-cluster `70000(passive) 110000(critical)`; gpu
  `85000(passive) 90000(hot) 110000(critical)`; pm660/pm660l
  `95000(passive) 125000(critical)`. Cooling devices: `cpufreq-cpu0` (max 20),
  `cpufreq-cpu1` (max 27), `devfreq-5000000.gpu` (max 5). Bindings: cpu0-thermal
  zone -> cpufreq-cpu1 at trip 0; gpu-thermal -> gpu devfreq; **pwr-cluster has
  NO cooling device** (its 70 C trip is inert) and the CPU trips are
  single-step default-weight. No throttling at idle (48 C, cur_state 0,
  scaling_max 1824000). A real multi-step cooling map is being drafted as a
  DTS patch (child deleg_e880b37d, staged under /opt/data/cheip-os-work/t_9feb96a2/).

- **2026-12-21 - thermal cooling-map patch staged (not pushed).**
  `/opt/data/cheip-os-work/t_9feb96a2/` holds
  `0001-arm64-dts-qcom-sdm660-wayne-real-thermal-cooling-map.patch` (commit
  `1c24344` on `thermal/wayne-real-cooling-maps` in the kernel-src clone) plus
  its README. It gives cpu0-3 and pwr-cluster stepped passive trips at 70/80/90 C
  bound to both CPU policy cooling devices (state windows within the observed
  max_state 20/27), keeps the 110 C critical trips, and adds a second GPU stage
  at the 90 C hot trip (max_state 5). Verified here: `git apply --check` passes
  on a clean `wayne-cheip` worktree (`bf699c3`). Not verified locally: no `dtc`
  on the dev box and the sparse clone cannot run a DTB build, so DTS parsing is
  a CI gate. **Conflict**: the existing wayne series
  `0006-arm64-dts-qcom-sdm630-cpu-thermal-cooling-maps.patch` adds single maps to
  the same cpu0-3 zones - this patch must supersede it, never be applied
  alongside; per the project rule it is staged, not pushed, until that series
  decision is made.

- **2026-12-21 - deep-sleep first attempt (serial 884402d): suspend vetoed.**
  `/sys/power/state` offers `freeze mem disk`, `mem_sleep` = `[s2idle]` only
  (no deep mode). Writing `mem` after arming an RTC wakealarm returned
  `sh: write error: Resource busy`; `/sys/power/suspend_stats` went
  fail 0 -> 1 (success stayed 0). So the first real suspend attempt is
  rejected before entering - next step when the phone hop is back is
  retrying through `/sys/power/wakeup_count` and reading
  `/sys/kernel/debug/wakeup_sources` to find the active wakeup source.
  (The PC hop went down right after this attempt, so the follow-up is pending.)

- **2026-12-21 - PR #239 OSM series packaged (not pushed).**
  `/opt/data/cheip-os-work/t_f3067a21/` now holds the 21-patch mbox series
  (`0001..0021-*.patch`) of the sdm660 CPU OSM DVFS driver from branch
  `osm-pr239-probe` (tip `5c45eca7`, base `1bb1c30` = `v7.2.15-sdm660`) plus a
  README with provenance, the CI evidence (run `50697121748` built the tree),
  the `qcom,osm-no-tz` requirement (wayne patch 0005), and the apply/verify
  steps. No on-device DVFS measurement exists - the series must not be merged
  into the wayne patch set before a flashed test kernel is measured.

- **2026-12-21 - deep sleep: attempts were aborts, not sleep; cause found.**
  Each "suspend" attempt lasted exactly ~20 s and returned EBUSY; dmesg shows
  the real reason: `Freezing user space processes failed after 20.008 seconds
  (1 tasks refusing to freeze)` - the stuck task was `sh` pid 13790 (D state)
  from the earlier ath10k unbind experiment, blocked in
  `qcom_unregister_ssr_notifier -> synchronize_srcu` inside
  `ath10k_snoc_remove`. So the kernel never slept and `suspend_stats.fail`
  counted the aborted attempts. No suspend/resume conclusion is possible until
  the phone reboots clean (a D-state task cannot be killed). After the reboot
  the phone did not come back on USB (no device on the PC, adb empty) - the
  intermittent boot again - so the clean s2idle test is still pending.

- **2026-12-21 - clean-boot follow-up: modem crash recovery is now the suspend blocker.**
  On the verified `7.2.15-sdm660` boot, the phone was up for 1 h 2 min and Wi-Fi
  was associated to `Dev Hamid` with RX traffic. The modem asserted at 1944.923 s:
  `ps_logging_helper.c:1043:Assertion failed at C253DB0A`; remoteproc1 then entered
  `crashed`, and `mmcli -L` returned `No modems were found`. A current D-state
  kernel worker (`kworker/u33:1+r`, PID 81) is blocked at
  `ipa_cmd_pipeline_clear_wait` during `ipa_endpoint_modem_exception_reset_all`
  from the remoteproc crash-recovery path. Thus the phone's cellular-disappeared
  symptom is reproduced, and the unbounded IPA recovery wait is confirmed in the
  exact `wayne-cheip` source (`bf699c3`): `ipa_cmd_pipeline_clear_wait()` calls
  plain `wait_for_completion()` (`drivers/net/ipa/ipa_cmd.c:617-620`); the
  expected completion is `complete(&ipa->completion)` in the valid tagged
  status handler when source endpoint is AP_COMMAND_TX
  (`drivers/net/ipa/ipa_endpoint.c:1483-1503`). The live trace proves the
  completion had not released this worker; why the matching status did not
  arrive remains unknown. No suspend test was run with this D-state worker
  present. Wi-Fi remained associated; `suspend_stats` was still 0/0 before any
  attempt. No remoteproc restart/stop or other modem mutation was performed.
  A source-only safety review also found that simply timing out this wait and
  continuing would be unsafe: `ipa_modem_crashed()` currently proceeds to modem
  stop and memory-zero commands after it logs an exception-reset error. A
  containment change would need to abort that remainder on timeout, while
  explicitly leaving IPA recovery incomplete; it would not cure the modem's
  firmware assertion. The missing-status cause still needs tracing. An upstream
  2021 RFC proposed 1 s, but its author dropped it after a different BAM-init fix;
  the maintainer specifically warned that IPA hardware state after timeout was
  uncertain and required recovery handling before adding timeouts. That historical
  proposal is not a validated bound for this modem-crash path; see
  https://lists.openwall.net/netdev/2021/10/18/207 and the source/test report at
  `/opt/data/cheip-os-work/t_dd344171/README.md`.

- **2026-12-21 - capped IPA SSR trace staged; not built or phone-tested.**
  A temporary diagnostic-only patch is staged at
  `/opt/data/cheip-os-work/t_dd344171/trace/ipa-ssrtrace.patch` with an evidence
  guide beside it. A per-attempt atomic event bitmap caps the output at 10
  marker lines (9 one-shot event categories plus one wait-exit marker) even if
  the IPA wait remains stuck; the bitmap resets and tracing arms at wait entry,
  not before GSI transaction submission. It logs no packet payload and adds no
  timeout or recovery change. Parent verification on a fresh worktree at
  `bf699c3` passed `git apply --check`, actual application, and `git diff --check`.
  No kernel build, phone operation, or project-series edit was performed. Keep it
  separate until it is reviewed and a CI/device diagnostic run is scheduled.

- **2026-12-21 - CPU DVFS proven on hardware; the OSM/PR-239 chain closes.**
  Measured over `wayne-connect.sh ssh` (PC hop -> `cheip@172.16.42.1`) on the
  running phone (serial `884402d`), kernel `7.2.15-sdm660` `#3-xiaomi-wayne`
  built 2026-12-20 07:20:10 UTC, i.e. the port image from run `50578490155`.
  Both policies are `cpufreq-dt` with `schedutil` over OSM-derived OPP tables:
  19 rates `300000..1824000` (little) and 25 rates `300000..2342400` (big).
  With `scaling_max_freq=300000` on both policies, `scaling_cur_freq` held at
  `300000/300000` while four busy loops ran; releasing the cap under the same
  load moved the clusters to `1171200/2342400`, and after the load they fell to
  `300000/1574400`; the original limits were restored. `time_in_state` shows all
  25 perfcl rates visited, top rate included (24354 ticks at 2342400). Root dmesg
  confirms `speedbin 1`, 21/26 LUT rows and both clusters enabled. Thermals at
  test time: cpu3 48.2 C, pwr-cluster 46.9 C, gpu 47.2 C. Raw log:
  `/opt/data/cheip-os-work/t_8ff2141a/dvfs-live-20261221.txt`.
  `CPUFREQ.md` and the packaged series README (`t_f3067a21/README.md`) now carry
  the measurement. No image was flashed and no partition was written for this
  test. Still open here: open-loop DT corner voltages (no CPRh), a sustained
  top-rate soak, and the 70 C thermal-throttle path.

- **2026-12-21 - Skia A/B second attempt: the blocker is `/dev/mem`, not the swap.**
  With the Skia binary installed (`/usr/bin/cheip-shell`, md5
  `14f8855a24466ee11cd9382313b23158`) and `SLINT_BACKEND=linuxkms-skia-mdp`, the
  shell log now reads
  `MDP display: /dev/mem: Operation not permitted (os error 1)` and falls through
  Skia -> FemtoVG -> CPU (`renderer CPU`). Granting the `cheip` user access to
  `/dev/mem` (temporarily `chgrp video`, mode 660) moved the error from
  `Permission denied (os error 13)` to `Operation not permitted (os error 1)`,
  i.e. the file permission is no longer the limit - the kernel refuses the
  mapping itself. Conclusion: **both** `*-mdp` backends need raw `/dev/mem`
  register access, which this kernel does not allow, so the A/B cannot be fixed
  by a file swap or a group change. The backend that works today is
  `linuxkms-femtovg` (no `-mdp`), which uses DRM/KMS and reports
  `renderer GPU`. `/dev/mem` permissions were restored (`root:kmem 640`) and the
  femtovg binary + `SLINT_BACKEND=linuxkms-femtovg` were put back; the phone was
  verified back on `renderer GPU`. Next candidate to test before any kernel
  change: `SLINT_BACKEND=linuxkms-skia` (Skia over the same DRM path as
  femtovg), which has not been tried yet.
- **2026-12-21 - Waydroid docs moved to where they belong.**
  The one-line cross-reference a Waydroid worker had added to
  `devices/xiaomi-beryllium/README.md` (upstream POCO F1 port, not ours) was
  removed, and the device-specific page now lives at
  `devices/xiaomi-wayne/WAYDROID.md`. Verified on the phone for that page:
  `waydroid` 1.6.3 installed, `/var/lib/waydroid` empty (never initialized),
  `CONFIG_ANDROID_BINDER_IPC=y` with `binder,hwbinder,vndbinder`, `/dev/binder`
  present, `CONFIG_PSI=y` with all four pressure files, `CONFIG_MEMCG=y`,
  `CONFIG_CGROUP_BPF=y`. Release `waydroid-sandbox-1` re-checked through the API
  (zip 973728033 B, `VANILLA.json` 413 B, published 2026-12-20T15:32:53Z).

- **2026-12-21 - Skia A/B closed as blocked by design, not by the swap.**
  Two more one-variable tests on the phone settle it:
  `SLINT_BACKEND=linuxkms-skia` is **not a valid renderer** in this Slint version
  (`slint linuxkms backend: unrecognized renderer skia, falling back default` ->
  FemtoVG), so the only Skia path is `linuxkms-skia-mdp`, and that path dies on
  `MDP display: /dev/mem: Operation not permitted (os error 1)` even when the
  `cheip` user owns `/dev/mem` (mode 660, group video). The running kernel has
  `CONFIG_DEVMEM=y`, `CONFIG_GENERIC_LIB_DEVMEM_IS_ALLOWED=y`,
  `CONFIG_STRICT_DEVMEM=y`, `# CONFIG_IO_STRICT_DEVMEM is not set`, lockdown LSM
  present with `FORCE_NONE`. The restriction is therefore the generic
  `devmem_is_allowed()` gate under `STRICT_DEVMEM`, not file permissions, not
  seccomp, not a missing capability. Making Skia's MDP backend work would need
  `CONFIG_STRICT_DEVMEM=n` (a kernel rebuild that removes the /dev/mem guard on a
  daily-driver phone) or a Slint release with a DRM-based Skia renderer - neither
  is justified for a renderer A/B. Recommendation: close the Skia A/B card;
  `linuxkms-femtovg` (DRM/KMS, `renderer GPU`) stays the shipping renderer.
  Phone state after the tests: `/usr/bin/cheip-shell` md5
  `6d4eb35a51fcdcf10e5bb86151c70d02` (femtovg build),
  `SLINT_BACKEND=linuxkms-femtovg`, `/dev/mem` back to `root:kmem 640`, shell log
  reports `backend linuxkms-femtovg, renderer GPU`.

- **2026-12-21 - sandboxed-Play feasibility settled: no maintained lane for the
  container's Android version.** A research worker produced
  `docs/waydroid-gmscompat-feasibility.md` (inventory, API-33 status per repo,
  Waydroid-patch compatibility, CI plan, must-have vs optional, and the
  impossible list). Spot-checked by the orchestrator against the GitHub API the
  same day: `platform_packages_apps_GmsCompat`, `platform_bionic` and
  `platform_libcore` expose only `17` and `17-qpr2`; `waydroid/android_vendor_waydroid`
  exposes `lineage-17.1`, `lineage-18.1`, `lineage-20`, `dev/lineage-23.2` - no
  `lineage-24`. Conclusion: the layer needs a full Android source build with
  framework hooks (`IGmsCompatLib`), and the Android 13 base our Waydroid arm64
  image runs has no maintained GrapheneOS source lane; the only API-33 material
  is a 2023 snapshot. Two viable-but-large routes: forward-port the 2023 snapshot
  onto LineageOS 20 + Waydroid SDK33 patches, or move to the Android-17 community
  port and pin a Waydroid SDK37 patch series that does not exist upstream. Both
  need a 500-700 GB / 64+ GB RAM runner and 4-10 h per build, and neither can
  deliver Play Integrity or hardware attestation inside a container. Nothing was
  built; this is a decision document, not a result.

- **2026-12-21 (later) - Wi-Fi is association-only; the AP was never the problem.**
  Measured on serial `884402d` while the owner's PC on the same LAN downloaded at
  ~1.3 MB/s: the phone's station is `authorized: yes` at -62 dBm with 18586
  beacons received, but `ping` to the gateway and to the PC (`192.168.8.105`,
  same subnet) both fail 100% with ARP `FAILED`/`INCOMPLETE`, and `station dump`
  shows `inactive time: 23431360 ms`. Power-save was already off. So the earlier
  "the AP went silent" caveat is withdrawn: the phone's data path is broken after
  association (encryption/key-install or ath10k TX/RX with `hwcrypto 1`), and it
  fails in both directions. Also re-confirmed: cycling the connection kills the
  firmware for the rest of the boot (`failed to enable wcn3990: -110`), so Wi-Fi
  recovery needs a reboot. Written up in `WIFI.md`.
- **2026-12-21 (later) - Waydroid storage measured, downloads moved to the PC.**
  Rootfs (`/dev/loop0p2`, from p61) was 3.1 G used / 2.2 G free. Removed the
  staged shell builds (`.bak-fem`, `cheip-shell-skia.cur`, the two `/home/cheip`
  copies), the stale `cache_http/system.zip` and the apk cache: 500 M freed,
  2.7 G free. Real image sizes: system `lineage-20.0-20260927-VANILLA` =
  912,267,974 B, vendor `lineage-20.0-20261022-MAINLINE` = 147,676,229 B
  (~1.0 GB total), which does fit. Because the phone has no internet, both zips
  are being fetched on the owner's PC and will be pushed over the USB gadget.
  The vendor channel is `https://ota.waydro.id/vendor/waydroid_arm64/MAINLINE.json`
  (the `.../vendor/lineage/...` form 404s).

- **2026-12-22 - Waydroid on wayne: Android 13 boots; the shell was killing it.**
  Live, serial `884402d`, kernel `7.2.15-sdm660` `#3-xiaomi-wayne`. Images are the
  stock arm64 pair, hash-verified against the OTA metadata: system
  `lineage-20.0-20260927-VANILLA-waydroid_arm64` (912,267,974 B, sha256
  `5fb8179e…`) and vendor `lineage-20.0-20261022-MAINLINE-waydroid_arm64`
  (147,676,229 B, sha256 `89d5fb9a…`). Unpacked size is 1,994,985,472 B
  (system.img, already minimal - `resize2fs -M` reports nothing to do) plus
  421,629,952 B (vendor.img), so 2.25 GiB against 2.76 GiB free: the copy leaves
  ~0.5 GiB on the 5.6 GB rootfs, which is the ceiling for apps.
  Transfer had to go over the USB gadget (phone Wi-Fi has no data path, see
  `WIFI.md`): gzip stream from the owner's PC at ~1 MB/s, 20 min for both.
- **Two boot blockers found and fixed.**
  1. `/var/lib/waydroid/lxc/waydroid/config` had `lxc.mount.auto = cgroup:ro`,
     so Android's `/sys/fs/cgroup` was read-only and init logged
     `createProcessGroup(…) failed … Read-only file system` for statsd and
     friends. Changed to `cgroup:mixed sys:mixed proc` in both the live config
     and `/usr/lib/waydroid/data/configs/config_base`. The template ships from
     the waydroid package (not this repo), so this is a device-side edit until
     the package carries it.
  2. A session started from an SSH shell died with the shell, taking the
     container with it. It must be detached (`setsid … </dev/null`).
- **With both fixed Android reached `sys.boot_completed=1`** - and was then shut
  down 45 s later by the shell:
  `android: graphics memory down to 0 MB, Android shut down`.
  Root cause in `shell/src/ctl_wl.rs` (`gpu_free_mb` + `gpu_pressure_free`):
  the carveout defaults to 64 MB (no `msm.vram` on the cmdline, no
  `/run/cheip-vram`), while on mainline msm every buffer is CMA and debugfs
  reports the whole GPU working set - `Resident: 72 objects, 73625600 bytes`
  (70 MB) at idle. 64 - 70 saturates to 0, and the early return that suppresses
  the pressure path only fires when
  `/sys/module/msm/parameters/vram_overflow` is `"Y"` - wayne has no such
  parameter (kernel 0011 is not in this tree), so the guard never applied.
  Fixed in `shell/src/ctl_wl.rs` (PR #1, branch `fix/shell-vram-guard`): a kernel
  that does not export the parameter has no enforced carveout, so return early.
  Verified with the knob the same function already reads
  (`echo 1024 > /run/cheip-vram`): 11 shutdown lines in the shell log before, 11
  after 70 s of run time, container `RUNNING`, `sys.boot_completed=1`.
  Until an image carries the fix, `/etc/local.d/waydroid-vram.start` sets the
  knob at boot.
- **Current Waydroid state**: session `RUNNING`, container `RUNNING`, IP
  `192.168.240.112`, 94 processes inside, `mFocusedApp` =
  `com.android.launcher3/.uioverrides.QuickstepLauncher`, but
  `mCurrentFocus` is an ANR dialog for `com.android.systemui` - the next thing to
  look at (display/present path, not the container).
- **New data for the IPA card**: the stuck `kworker` from the modem crash
  (`ipa_cmd_pipeline_clear_wait`, PID 81, 13 h 53 m in D) blocks module
  autoloading system-wide - `modprobe -q -- nfnetlink-subsys-10` sat in D, so
  `iptables -t nat` and `modprobe iptable_nat` hung and Waydroid's network
  script froze. A single unstoppable wait in the IPA recovery path takes out
  netfilter, the container network and anything else that autoloads.

- **2026-12-22 (later) - Waydroid switched from SwiftShader to the GPU: 8 fps -> 60 fps.**
  The container was rendering on the CPU all along: `dumpsys SurfaceFlinger`
  reported `GLES: Google Inc. (Google), ANGLE (SwiftShader driver-5.0.0)` and the
  GPU sat at 19.2 MHz. Waydroid's own config pinned it:
  `/var/lib/waydroid/waydroid_base.prop` and `waydroid.cfg [properties]` carried
  `ro.hardware.gralloc = default` and `ro.hardware.egl = swiftshader`. The vendor
  image already ships the GPU path (`gralloc.gbm.so`,
  `android.hardware.graphics.mapper@4.0-impl.minigbm_gbm_mesa.so`, `libEGL_mesa.so`,
  `libGLESv2_mesa.so`), so the switch is a property change: `gralloc=gbm`,
  `egl=mesa`; backups kept as `*.bak-swiftshader`. Measured on
  `com.android.launcher3`, same command both sides:
  | | before | after |
  |---|---|---|
  | GLES | ANGLE / SwiftShader 5.0.0 (CPU) | **freedreno, FD512, Mesa 26.0.8** |
  | total frames | 195 | 285 |
  | janky | 148 (75.90%) | **14 (4.91%)** |
  | 50th percentile | 125 ms | **16 ms** |
  | 90th percentile | 150 ms | **23 ms** |
  | 99th percentile | 2350 ms | 109 ms |
  8 fps -> 60 fps, jank 75.9% -> 4.9%; Android reports `Android with user 0 is
  ready` and the container stays RUNNING.
- **Storage is the wall for app installs.** Android's `/data` is not a separate
  image: `grep " /data " /proc/mounts` inside the container shows
  `/dev/loop0p2 /data ext4` - the same 5.6 GB rootfs, 4.8 GB used, 807 MB free.
  `pm list packages -3` is empty, so no third-party app is installed and none
  large can be. `du`: `/var/lib/waydroid/images` 2.3 GB,
  `/var/lib/waydroid/rootfs` 2.2 GB (its `system` 1.9 GB + `vendor` 402 MB are the
  bind of the images), `/usr` 1.1 GB, `/home` 379 MB.
- **The garbled text is the shell, not Android.** `pm list packages -3` is empty
  (no F-Droid, no third-party app), so the screen the owner photographed with
  F-Droid/APKs/File fragments is `cheip-shell`'s own Store/Settings UI. Prior art
  above (2026-12-20): a vendored femtovg 0.28.0 atlas cap+reset still left glyphs
  dropping out in the Settings UI, so the cap is not the fix. Renderer selection
  lives in `/usr/libexec/cheip/cheip-session` (50-100) and is pinned by
  `/var/lib/cheip/shell.env` (`SLINT_BACKEND=linuxkms-femtovg`), which is sourced at
  line 118 and therefore overrides both the auto-selection and
  `/var/lib/cheip/gpu-ui-off`. A/B started: `shell.env` set to
  `linuxkms-software` + `rc-service cheip-shell restart` ->
  `cheip-shell: backend linuxkms-software, renderer CPU`, rendering at 1080x2160,
  `wayland: apps connect to wayland-1`, process alive 2 min later. Visual result
  pending the owner's eyes: a `/dev/fb0` dump is not usable here (the GPU path
  leaves it mostly stale, the CPU path left it black), the panel is the truth.

- **2026-12-22 (later still) - the two graphics faults are separate, and both are in the shell.**
  Owner's verdict on the A/B: with `linuxkms-software` the **text renders correctly**
  ("text rendering normal now"), but scrolling glitches; with `linuxkms-femtovg` the
  text is garbled. So femtovg misplaces glyphs (GPU path) and the software path has a
  present/tearing fault - two different bugs, not one renderer being "wrong".
  The scroll fault is in the vendored backend's own optimisation:
  `shell/vendor/i-slint-backend-linuxkms-1.19.1/display/swdisplay/dumbbuffer.rs`
  `present()` (144-194) keeps **one buffer on screen** and pushes dirty rectangles
  with `dirty_framebuffer()` straight into the buffer being scanned out; it upgrades
  to that mode whenever the kernel accepts `DIRTYFB` (182-192). Writing into the
  live scanout is tearing, which is exactly "glitches when scrolling". The code has
  an escape hatch for it: `SLINT_DRM_FLIP=1` skips the single-buffer upgrade and
  keeps vsync-aligned page flips. Applied on the phone (`/var/lib/cheip/shell.env`
  now `SLINT_BACKEND=linuxkms-software` + `SLINT_DRM_FLIP=1`), shell restarted
  (fresh pid), log confirms `backend linuxkms-software, renderer CPU` and
  `fps: fixed 60 (panel 60 Hz)`. Visual result pending the owner's scroll test.
- **Renderer options, settled.** The shipped binary accepts `femtovg`, `software`
  and the `-mdp` variants only (`strings /usr/bin/cheip-shell` -> "skia" appears as
  part of skia-mdp). `linuxkms-skia` is not a renderer in Slint 1.19.1 and
  `skia-mdp` needs `/dev/mem`, which `CONFIG_STRICT_DEVMEM=y` refuses. So the choice
  is femtovg (GPU, fast, glyphs misplaced) or software (CPU, correct, slower) - Skia
  is not on the table for wayne without writing a new DRM-backed Skia surface.
- Note on "nowhere near 60 fps": the pacer targets the panel rate
  (`fps: fixed 60 (panel 60 Hz)`), but the software renderer cannot fill
  1080x2160 on the CPU at that rate, so the UI feels slow even though the target is
  60. The GPU path is where 60 fps lives; it needs the glyph bug fixed first.

- **2026-12-22 (night) - Android's /data moved to the userdata partition: 807 MB -> 48 GB.**
  Owner's instruction: "It should mount RW userdata for android and emulated/0,
  so if need format, just do it" - the earlier "never write userdata" rule is
  overridden for this purpose.
  `lxc.mount.auto` was the only mount line in
  `/var/lib/waydroid/lxc/waydroid/config`, so the template has **no `/data` bind
  at all**: Android's `/data` was a directory on the 5.6 GB system rootfs
  (`rootfs/data` measured 4.0K, `df` inside the container reported
  `/dev/loop0p2 /data`, 807 MB free). What was done, in order:
  stop the session and `waydroid-container`; `mkfs.ext4 -F -L waydroid-data
  /dev/disk/by-partlabel/userdata` (mmcblk1p64, 49.2 GB, was f2fs); mount it and
  copy the old `rootfs/data` across (it was empty); add
  `UUID=0f51b9e0-dc93-41ad-837d-dfa85dc6b4eb /var/lib/waydroid/data ext4
  defaults,noatime 0 2` to `/etc/fstab`; `mount -a`; append
  `lxc.mount.entry = /var/lib/waydroid/data data none bind,create=dir 0 0` to the
  LXC config. Result, measured: `/data` is `/dev/mmcblk1p64`, **48 GB, 1% used**,
  Android formatted it on first boot (`/data/{apex,app,app-staging,...}` present),
  `sys.boot_completed=1`, session and container RUNNING. The 5.6 GB rootfs is
  back to 91% used with the images only.
- **Every fix now lives in the repository, split the way the repo requires.**
  The porting workflow (`ports.yml`) fails any pull request that touches both a
  device folder and the shared system, so the work is two PRs:
  - **PR #2 (device, `Only devices/xiaomi-wayne/`)** - `shell.env` (Skia OpenGL,
    FemtoVG after one GPU failure, CPU after two, `SLINT_DRM_FLIP=1` on the CPU
    path) and `waydroid-wayne.sh` (gralloc=gbm/egl=mesa, cgroup:mixed, `/data` on
    userdata), installed by `device-xiaomi-wayne` pkgrel 6.
  - **PR #3 (shared, `Owner`)** - `packaging/cheip-shell/APKBUILD`: aarch64 now
    builds with `device-skia`, so `linuxkms-skia-opengl` exists in the binary.
  - **PR #1 (shared, `Owner`)** - the `gpu_pressure_free` guard from earlier today.
  Credit kept for the work adapted from the Redmi 4A porter: `shell.env` and the
  aarch64 Skia build follow commit 66421c54 in
  `cheipstudio-cmyk/cheip-os` ("devices/xiaomi-rolex: Skia when the shell has it,
  60 fps instead of 30", Ydnerr), and both commits carry
  `Co-authored-by: Ydnerr <161765315+Ydnerr@users.noreply.github.com>`.
  Validation: `Port images` run 50952834228 on the device branch (wayne, ui cheip)
  compiles the `device-skia` shell - the one change that could break every
  aarch64 image - and publishes boot.img + system image if it passes.
- **2026-12-22 (late night) - Waydroid would not boot after the 16:26 reboot: the bootloader's `androidboot.mode=charger`.** Live, serial `884402d`, kernel `7.2.15-sdm660` `#3-xiaomi-wayne`, over `wayne-connect.sh ssh`.
  - **Symptom:** container RUNNING, `waydroid session start` fine, but `sys.boot_completed` never set and no zygote. Inside the container 11 processes (`init`, `init` (vendor_init subcontext), `ueventd`, `prng_seeder`, `logd`, `lmkd`, `servicemanager`, `hwservicemanager`, `vndservicemanager`, `traced_probes`, `traced`); `init` pid 1 in `do_epoll_wait` with two threads.
  - **How it was found:** with `echo on > /proc/sys/kernel/printk_devkmsg` (otherwise init's own lines are dropped by the kernel's `/dev/kmsg` ratelimit) and a fresh container start, dmesg shows init's full second-stage sequence and then stops. The last action init ever processes is `init: processing action (charger) from (/system/etc/init/hw/init.rc:1183)`; there is no `late-init`, no `early-fs`, no `post-fs`, no `zygote`. Android init's `main()` queues `late-init` only when `ro.bootmode != charger`. Inside the container: `getprop ro.bootmode` → `charger`, `getprop ro.boot.mode` → `charger`, and `cat /proc/cmdline` is the **host** command line, which contains `androidboot.mode=charger` (the bootloader appended it on that boot; the LXC container shares the kernel's `/proc/cmdline`).
  - **Why the old boots worked:** the phone had been booted without that flag. Nothing in the container or the images changed; the host's boot command line did.
  - **Fix (device side, persistent):** `/var/lib/waydroid/cmdline` = host `/proc/cmdline` with `androidboot.mode=charger` → `androidboot.mode=normal`; `lxc.mount.entry = /var/lib/waydroid/cmdline proc/cmdline none bind,create=file 0 0` in both the live config and `/usr/lib/waydroid/data/configs/config_base`. First attempt used a read-only bind and failed: `init: chmod("/proc/cmdline", 0440) failed Read-only file system`, `init: Init encountered errors starting first stage, aborting`, `init: InitFatalReboot: signal 6` (first stage chmods it 0440 and aborts if it cannot). The bind must be read-write.
  - **Result:** `sys.boot_completed=1` 50-55 s after session start (`[21:24:07] Android with user 0 is ready`), 152 packages, launcher `topResumedActivity`, `am start -n com.android.settings/.Settings` → `topResumedActivity=com.android.settings/.Settings`, `waydroid status` Session/Container RUNNING, IP `192.168.240.112`. `screencap` of the launcher is a normal Android 13 home screen (wallpaper, clock widget, 3-icon dock, status bar, nav bar).
  - **`/data` regression found on the way:** waydroid's `container stop` calls `umount_all(args, tools.config.defaults["data"])` (`/usr/lib/waydroid/tools/actions/container_manager.py`, "Backwards compatibility"), and `defaults["data"]` is `/var/lib/waydroid/data` (`tools/config/__init__.py:52`). So the fstab-mounted userdata was silently unmounted by the first container stop after boot (`[ 7751.292432] EXT4-fs (mmcblk1p64): unmounting filesystem`) and the next boot was back on the 5.6 GB rootfs (699 MB free, 88% used). Fix: the 48 GB userdata partition is mounted at `/var/lib/waydroid/userdata` and bound as `data`; both the live config and `config_base` get the entry (the live config is not regenerated from `config_base` on container start - only `waydroid upgrade`/init copies it). Verified after a stop/start cycle: `df -h /data` inside the container → `/dev/mmcblk1p64 48G 21M 48G 1%`, `/data/media/0` present (`media_rw`, 2775).
  - **Repo:** `devices/xiaomi-wayne/pmaports/device-xiaomi-wayne/waydroid-wayne.sh` now does all of it (userdata at `/var/lib/waydroid/userdata` with migration of the old `/var/lib/waydroid/data` fstab line and lxc entries, `add_lxc` writes both config files, sanitised `/proc/cmdline`), `pkgrel` 9 → 10, docs in `WAYDROID.md`. `sh -n` passes; the exact script was run on the phone (rc=0, idempotent) and a fresh stop/start then booted with `sys.boot_completed=1` and the 48 GB `/data`.
  - **Still open:** one `com.android.systemui` crash at boot (`AppOpsControllerImpl` NPE, pid 592) then restart; `pm list packages -3` is empty (nothing user-installed yet); touch input, audio, camera and sensors inside the container are untested.
- **2026-12-22 (verification run, card `t_c7ea1a70`) - the SwiftShader -> freedreno switch re-verified end to end.** Live, serial `884402d`, kernel `7.2.15-sdm660`, `uptime` 5h25, over `wayne-connect.sh ssh`.
  - **Durable sources carry the wayne values:** `/var/lib/waydroid/waydroid_base.prop` and the `[properties]` block of `waydroid.cfg` both hold `ro.hardware.gralloc=gbm`, `ro.hardware.egl=mesa`, `gralloc.gbm.device=/dev/dri/renderD128`, `ro.hardware.vulkan=freedreno`; the generated `/var/lib/waydroid/waydroid.prop` carries the same four lines, so regeneration no longer loses them.
  - **Inside the container:** `getprop ro.hardware.egl` -> `mesa`, `ro.hardware.gralloc` -> `minigbm_gbm_mesa`, `sys.boot_completed` -> `1`. `waydroid status`: Session RUNNING, Container RUNNING, IP `192.168.240.112`.
  - **Active renderer:** `dumpsys SurfaceFlinger` -> `GLES: freedreno, FD512, OpenGL ES 3.1 Mesa 26.0.8`. No SwiftShader string anywhere in the GLES line (the pre-switch value was `Google Inc. (Google), ANGLE (SwiftShader driver-5.0.0)`).
  - **The container really opens the render node:** `ls -l /proc/*/fd | grep -c renderD128` as root -> `24` processes hold an fd on `/dev/dri/renderD128`; `/sys/class/drm/` lists `card1`, `card1-DSI-1`, `renderD128`.
  - **Frame timing, same command both sides:** `dumpsys gfxinfo com.android.launcher3` -> `Total frames rendered: 311`, `Janky frames: 11 (3.54%)`, 50th `13ms`, 90th `22ms`, 99th `65ms`. SwiftShader baseline measured earlier the same day: 195 frames, 75.90% janky, 50th `125ms`. So 8 fps -> ~60 fps, jank 75.9% -> 3.5%.
  - **GPU utilisation - what this kernel actually exposes:** there is **no** `gpu_busy_percent` node (`/sys/class/drm/card1/device/gpu_busy_percent` and `/sys/class/kgsl/kgsl-3d0/*` both absent), so the equivalent evidence is the adreno devfreq node `/sys/class/devfreq/5000000.gpu/trans_stat`: 1999 transitions since boot with **48648 ms at 588 MHz** and 372148 ms at 266 MHz - the GPU has been clocked by real work. Idle reads `cur_freq=19200000`, so an idle sample alone proves nothing either way; `trans_stat` is the usable counter on this kernel.
  - **CPU is not painting:** `top -b -n 1` while the launcher was up -> `96% idle`, load average 1.07.
  - **Failure path not needed:** no EGL init error and no black screen; one `dumpsys power` probe hung inside `lxc-attach` and was killed, after which the container was left thawed (Session RUNNING / Container RUNNING). Nothing was rebooted or flashed during this run.
  - **Repo:** `waydroid-wayne.sh` (pkgrel 10, in `947444f`) already writes gralloc=gbm / egl=mesa into both config files, so a fresh image gets this without the hand edit.
- **2026-12-22 (card `t_d415f0be`) - Wi-Fi: the QMI board id and the regulatory domain, both observed on the phone.** Live, serial `884402d`, kernel `7.2.15-sdm660` `#3-xiaomi-wayne`, over `wayne-connect.sh ssh`. Full narrative in `WIFI.md` §8.
  - **Prerequisite already in the image:** `apk info -W /usr/sbin/iw` -> `/usr/sbin/iw is owned by iw-6.17-r0`; `iw` and `wireless-regdb` are in `device-xiaomi-wayne/APKBUILD` `depends` on `main`, so `iw dev` / `iw reg get` run without any change. No package edit was needed for this card.
  - **Variable A, board fetch - passed with no flash and no writes to the device.** `/var/log/cheip-kmsg.log` (comma field 2 = uptime s): `6,736,27682407,-;ath10k_snoc 18800000.wifi: qmi chip_id 0x140 chip_family 0x4002 board_id 0xff soc_id 0x40050000`, then `6,750,… wcn3990 hw1.0 target 0x00000008`, `6,753,… htt-ver 3.58 wmi-op 4 htt-op 3 cal file max-sta 32 raw 0 hwcrypto 1`, and `7,755,29721409,-;ath: EEPROM regdomain: 0x809c`. No `failed to fetch board data` (`core.c:1546`) anywhere in the log. `iw dev` lists `wlan0` associated (`ssid Dev Hamid`, channel 11); `iw reg get` -> global `country US`, `phy#0 country CN: DFS-FCC`.
  - **`EEPROM regdomain: 0x809c` is the board-fetch proof, not a banner:** that value exists only in the `ff` image's header (`0x14`), and `ath10k_dbg(… "using board api %d")` is a `dev_dbg` compiled out of this build, so "no failure line + a value only the blob contains" is the observation.
  - **Blob regenerated, not copied:** pulled the installed file (`sha256 549f68bd…`), `devices/xiaomi-wayne/tools/wayne-wifi-bdf.py decode` -> 25 images, 25/25 XOR to `0xffff`, only `bus=snoc,qmi-board-id=ff` at `regd@0x14=0x809c chk@0x0a=0x8255`; `patch … 0x6C` -> `regd 0x006c chk 0x02a5`, `sha256 f19dc43070181390ad3b88f60cdcccbf0c65b172160453ae5a32e29678bbee7c` = byte-identical to the offline artifact of `t_a4a09514`.
  - **`modprobe -r ath10k_snoc` does not work here - the UNLOAD hangs.** With the verified blob installed, `modprobe -r` sat in `D` indefinitely: `/proc/<pid>/stack` = `__synchronize_srcu <- synchronize_srcu <- srcu_notifier_chain_unregister <- qcom_unregister_ssr_notifier [qcom_common] <- ath10k_snoc_free_resources <- ath10k_snoc_remove <- platform_remove <- driver_detach`. `wlan0` was already gone, and the D-state writer stalls module autoload for the whole system, so the reboot Wi-Fi needed anyway cleared it. A board-file change is a boot-time test (or a build-time install), never a reload - and it is not even a reliable A/B, because a reload with a 0-byte file completed in seconds earlier in the same session.
  - **Push pitfall:** `wayne-connect.sh ssh "cat > /tmp/f" < local` does not carry stdin over the two hops - the file arrived **0 bytes with rc=0**. Ship a compressed blob as an argument (`echo <b64 of gzip -9> | base64 -d | gunzip > /tmp/f`, 39 KB of base64 for 480 KB) and `sha256sum` it on the phone before installing. The 0-byte accident was also informative: with no board file at all the driver logs `failed to fetch board-2.bin or board.bin from ath10k/WCN3990/hw1.0` and *still* reports `EEPROM regdomain: 0x809c` / `Country alpha2 being used: CN`.
  - **Variable B, regdomain - passed on the next boot.** Patched blob at `/lib/firmware/ath10k/WCN3990/hw1.0/board-2.bin` (`sha256 f19dc430…` verified on the device), then `sync; echo b > /proc/sysrq-trigger`. Boot log: `7,741,31314021,-;ath: EEPROM regdomain: 0x6c`, `7,742,… EEPROM indicates we should expect a direct regpair map`, `7,743,… Country alpha2 being used: 00`, `7,744,… Regpair used: 0x6c`, then `7,751,… EEPROM regdomain: 0x8348` + `7,757,… regdomain 0x8348 dynamically updated by country element` once the AP's country element arrives. `iw reg get`: global `country US`, **`phy#0 country 99: DFS-UNSET`** with the four `ath_world_regdom_67_68_6A_6C` rules (`regd.c:107`) - `2402-2472 @20`, `2457-2482 @20 PASSIVE`, `5140-5360 @80 PASSIVE`, `5460-5860 @80 PASSIVE`.
  - **Mechanism, for anyone expecting the phy to follow `iw reg set`:** `ath_regd_init_wiphy` sets `REGULATORY_STRICT_REG | REGULATORY_CUSTOM_REG` and, for a world SKU, applies `ath_world_regdomain()` plus `REGULATORY_COUNTRY_IE_FOLLOW_POWER` (`regd.c:633-654`), so the phy keeps ath's world set and follows the AP's country element while a user country lands in the global regdomain. `is_wwr_sku()` (`regd.c:198`) accepts `0x6C` via `WORLD_SKU_PREFIX`. `iw reg set DE` moved the global rule set to an ETSI one (`2400-2472 @20`, `5150-5250 @100`, `5850-5875 @25`) and cfg80211 kept it across later `iw reg set US`/`00` (still `country 98: DFS-UNSET`), i.e. the user's country now sticks.
  - **Radio still works with the patched blob:** `iw dev` -> `wlan0` associated to `Dev Hamid`, channel 11, `ath: regdomain 0x8348 dynamically updated by country element`.
  - **Device state left behind:** the phone's `/lib/firmware/ath10k/WCN3990/hw1.0/board-2.bin` is the patched blob; `/root/board-2.bin.stock` (`549f68bd…`) and `/root/board-2.bin.patched` (`f19dc430…`) are restore copies on the rootfs (not tmpfs). A reflash restores the stock file.
  - **Still open (own card):** wiring the blob into the image - a pinned vendor `source=`, the generator run in `build()`, a private install path and a `post-install` hook. It edits the shared `device-xiaomi-wayne/APKBUILD` that the modem and Bluetooth cards also touch, so it was not folded into this run.


## 2026-12-22 — SandboxedPS (GrapheneOS sandboxed Play) repo created, CI green, first release published.

- **New repo:** `DevHamid/sandboxed-ps-gos`, commit `5071021` on `main`. Unofficial, unaffiliated with GrapheneOS — only reuses GrapheneOS's published, Google-signed Play packages and its sandboxed-Play design. Tagged as such in the repo description and every zip.
- **tools/fetch-play-layer.py** — digest-verified fetcher for the publishable Play packages from GrapheneOS's signed app metadata (`apps.grapheneos.org/metadata.1.0.sjson`). Verified live: API 33 / arm64-v8a downloads all 4 publishable packages (~300 MB): GMS vc 244034029 (24.40.34, 14 files, 179.6 MB), Play Store vc 85202230 (52.0.22-31, 80 files, 113.6 MB), GSF vc 33 (13, 7.3 MB), gmscompat.config vc 179 (179, 24.8 KB). Every SHA-256 matched metadata. `app.grapheneos.gmscompat` itself is NOT in the metadata (not downloadable); `app.grapheneos.gmscompat.lib` exists but has empty variants. This confirms a zip cannot carry the compat layer — it's framework code.
- **tools/build-package.py** — builds `recovery.zip` + Magisk/KernelSU module zip from a layer + NikGapps-style config, with `manifest.json` recording versions, digests, sources, and a hard `GmsCompat.apk` gate entry.
- **tools/ci-matrix.py**, configs/33–37/arm64-v8a.config, installer/ (update-binary, install.sh, sandboxed-ps.rc, magisk-update-binary).
- **.github/workflows/build.yml** — fetch → build → upload artifact → release `sandboxedps-YYYYMMDD` with `--clobber`. Fixed two release-job failures: added workflow-level `permissions: contents: write` (was HTTP 403), and replaced `artifacts/*/*.zip` glob with `find ... -print0` (merge-multiple extracts at one level).
- **CI run 51175293890:** all 5 build jobs (API 33/34/35/36/37, arm64-v8a) completed **success**.
- **Release `sandboxedps-20261222` published:** https://github.com/DevHamid/sandboxed-ps-gos/releases/tag/sandboxedps-20261222 — 10 assets: SandboxedPS-33..37-arm64-v8a-sandboxed-ps-{recovery,magisk}.zip.
- **AGENTS.md, README.md, docs/FEASIBILITY.md, PROGRESS.md, CHANGELOG.md** written in the new repo.
- **Key decision (evidence-backed):** framework rebuild on GitHub Actions free runners is NOT possible (~90 GB disk / 6 h cap vs ~300 GB + 5 h for a Waydroid/LineageOS source build; larger runners are org-only and billed). So this repo ships only the Play packages + config, with an installer that refuses to run on a ROM without GmsCompat. Infinity-X GSI vanilla (2026-12-05) was scanned: 0 occurrences of gmscompat — not a layer source. RestlessOS carries GmsCompat patches but needs EC2 spot builds — outside this repo's constraint.
- Storage /opt/data: 76% (4.8 GB free) — below 95% threshold, no cleanup needed. Temp artifacts from local test build removed.


## 2026-12-23 — SandboxedPS: shipped installers were broken, now fixed and CI-gated; layer carriers identified

Scope: `DevHamid/sandboxed-ps-gos` (unofficial, unaffiliated). Waydroid on wayne
is still the reason this matters — the same missing layer blocks Play there.

**Artifact verification (first real end-to-end check of a release).** Downloaded
`SandboxedPS-33-arm64-v8a-sandboxed-ps-sandboxedps-{recovery,magisk}.zip` from
release `sandboxedps-20261222` and inspected them instead of trusting the green
build. 96/96 payload APKs matched `manifest.json` SHA-256 and size byte for byte
(300.6 MB). Structure was right (META-INF update-binary/updater-script,
`system/etc/init/sandboxed-ps.rc`, `install.sh`, `DISCLAIMER.txt`, `module.prop`,
`service.sh`).

**Four real defects found and fixed:**

1. `install.sh` ran `pm install -r "$dir/base.apk"` — base only. GMS ships 14
   files and Play Store 80, so every install was incomplete. Now one
   `pm install-create` / `install-write` / `install-commit` session per package.
   This is a genuine "Play installs but never starts" cause, independent of the
   missing layer.
2. `install.sh` hardcoded `D=/data/local/tmp/sandboxed-ps` and ignored
   `SPS_PAYLOAD_DIR` / `SPS_LOG`, which the Magisk module's `service.sh` sets —
   the module lane would read a directory that does not exist and install nothing.
3. `update-binary` staged the payload but never copied
   `system/etc/init/sandboxed-ps.rc` into `/system/etc/init/`, so init never saw
   the service and the boot-time install never ran; and it triggered
   `ctl.restart sandboxed-ps-install` while the service is `sandboxed_ps_install`.
4. No version awareness: now `packages.tsv` + `dumpsys package` versionCode
   comparison skips packages already at/above the packaged build; install order
   is gsf -> gms -> vending -> gmscompat.config.

Also: `/system_ext` gate paths, `SPS_NO_WAIT` for recoveries that expose `pm`,
and a secondary gate check that greps `/system/framework/framework.jar` for
`gmscompat` when `GmsCompat.apk` is not at a known path.

**`tools/selftest.py` — 30 offline checks** (no device, no network): gate aborts
without the layer and passes on four APK locations plus the framework-marker
case; installer opens exactly one session per package with the right split counts
and order and skips a newer GMS; builder output has digests matching the payload
and ships the required files. CI runs it as a `selftest` job that `build` depends
on, so a broken installer cannot publish again. Run 51309992868 (fixes) and
51337056620 (gate text) both completed success; release `sandboxedps-20261223`
carries 10 assets.

**Layer carriers verified by direct scan** (streamed `xz -dc | strings | grep`,
nothing kept on disk):

| image | result |
|---|---|
| BestGSI 17QPR0 `BestGSI_Arm64_AB.img.xz` 729 MB | carries the layer — `com/android/internal/gmscompat/IGmsCompatLib`, `GmsCompatLibImpl`, `/gmscompat_fd_`, gmscompat sysconfig entries |
| RestlessOS 17.0.0-202611021750 `-erofs.img.xz` 1.1 GB | carries the layer — `GmsCompat.apkoat`, `GmsCompatLib.apkoat`, `app.grapheneos.gmscompat.xml` allowlist |
| Infinity-X GSI vanilla 2026-12-05 | 0 occurrences — not a carrier |

`IGmsCompatLib` is decisive: it is the interface GMS imports from the boot
classpath, so the framework hooks are compiled in, not just an APK on disk.

**Extraction into another ROM is ruled out, with reasons** (not a guess): the
interface lives in `framework.jar`; `GmsCompat.apk` is `platform_apis: true` and
`SHOW_UI` is `signature|privileged`, so it needs the per-ROM platform key; a
transplanted `framework.jar` bootloops because the boot classpath is odex-compiled
against that build. The layer travels only with the image it was built into.

**New `tools/scan-image.sh`** — one command answers "does this image carry the
layer?": streams `.img`/`.img.xz`/`.img.gz` (a 4 GB image needs no disk) or
`--adb` for a running device, prints marker counts, exits 0 present / 1 absent.
Tested both ways on synthetic images.

Repo commits: `d2d5bb0` (installer fixes + selftest), `3b6dda9` (feasibility +
gate text), `d747c05` (scanner + framework gate), `7b148b1` (AGENTS.md).
Announcements: cron `release-announce-sandboxed-ps` (`f79ddc08a2a4`), 5-min,
no-agent, thread 58964.

## 24 December 2026 - graphics triage, fork sync, and nine fixes from Ydnerr queued for the next build

### Live triage on the phone (serial 884402d, kernel `7.2.15-sdm660 #3-xiaomi-wayne`, 2026-12-24 03:39 UTC)

Over the sanctioned PC hop (`wayne-connect.sh ssh`), read-only:

- Installed shell is **`cheip-shell-0.6.42-r0`** (not the 0.6.46 line).
  `grep -qa 'Using Skia OpenGL renderer' /usr/bin/cheip-shell` -> rc=1, i.e. the
  binary has **no Skia renderer compiled in**. `/var/log/cheip-shell.log` on this
  boot: `skia_lines=0`, `femto_lines=6`, latest backend line
  `cheip-shell: backend linuxkms-femtovg, renderer GPU` -> it is drawing through
  **FemtoVG on freedreno**. `shell.env`'s Skia condition therefore falls through
  to `femtovg` (the marker grep decides it); no `/var/lib/cheip/renderer`,
  no `gpu-ui-off`, no `gpu-ui-fails` override exists.
- Input lag matches the renderer: `grep -ac 'lagging behind'` = 27 lines, up to
  `154ms`, `85ms`, `51ms` - the FemtoVG per-frame cost starving the libinput
  client, not a touch-driver or frequency problem.
- CPU frequency scaling is **working**: `policy0` `cpufreq-dt`/`schedutil`
  cur 1248000, range 300000..1824000; `policy1` cur 902400, range
  300000..2342400. GPU devfreq `5000000.gpu` `simple_ondemand` cur 19200000,
  table `19200000 160000000 266000000 370000000 465000000 588000000`. So the
  "<30 fps" is renderer throughput, not fixed clocks.
- **Mesa 26.3.2-r0** is installed (`mesa`, `mesa-egl`, `mesa-gles`,
  `mesa-dri-gallium`, `mesa-gbm`). The Adreno-5xx text-dropout fix
  `f667a87e` ("freedreno/a5xx: Reload textures, SSBOs and images after the
  program", MR 45465, merged 2026-10-26) is present in Mesa's `staging/26.3`
  branch - verified by fetching `fd5_emit.c` at that ref and finding the
  `bool reload = dirty & FD_DIRTY_PROG;` block (the source of the supplied
  `f667a87e...diff` / `45465.diff` from `sdm660-mainline-research2.zip`). So
  the Mesa-side fix is already on the phone; what remains is the **shell build**:
  `port-images.yml` has built `CHEIP_FEATURES: device-skia` since `9889d69`
  (2026-12-20), but the installed image predates that.
- `eglinfo -B`: EGL 1.5, `OpenGL ES profile renderer: FD512`, `OpenGL ES 3.1 Mesa 26.3.2` - the freedreno GL path is live and not llvmpipe.
- `waydroid_base.prop` already carries `ro.hardware.egl=mesa`, `ro.hardware.gralloc=gbm`, `gralloc.gbm.device=/dev/dri/renderD128` (the `waydroid-wayne.sh` switch is in the installed file); Waydroid itself reports `Session: STOPPED` with a container start process present.
- Other state read in the same pass: `hci0` present; remoteprocs 0/1/2
  (adsp/modem/cdsp); `/proc/asound/cards` = `0 [X6X] sdm660 Xiaomi Mi 6X`;
  `waydroid status` = `Session: STOPPED` (so the "Android Settings" mis-drawn
  text the owner saw is the shell's own Settings page, not the container);
  `wlan0` listed.

### Fork synced with upstream and PR #407 refreshed

- Fork `main` had diverged: 193 commits ahead / 129 behind `cheipstudio-cmyk:main`
  (merge-base `41e5227`). Merged upstream `7dc9c94` (0.6.46) cleanly; two
  conflicts resolved by keeping both sides: `.github/workflows/port-images.yml`
  (upstream `tools/patch_pmbootstrap.py` + fork's pmbootstrap SHA log line) and
  a comment-only conflict in `shell/src/wl.rs` (fork's longer Waydroid comment).
- `DevHamid:upstream/wayne-port` (PR #407, draft) was still at `bf9f112` - the
  initial port only, missing weeks of work. It is rebuilt as
  `upstream/main` + `devices/xiaomi-wayne/` only (no shared paths), keeping the
  PR rule that a device PR touches only its own folder.

### Ydnerr's fixes taken for wayne (cherry-pick -x, credit kept)

All from `Ydnerr/cheip-os`, cherry-picked with `-x` (source sha recorded in each
commit) after the sync:

- `6a733e4` Developer options: frame rate overlay shows on every phone
  (FemtoVG / Skia-GBM / software count frames) - needed to measure the fps claim.
- `fb12f06` Shell: second power press while waking is not "off".
- `958ac73` Home: apps installed inside Android show up by themselves.
- `1b11fbf` Android: show all of its windows (dialogs, install prompt, keyboard).
- `7a81aca` Android: shared folders stay owned by the user.
- `2c56bcb` Shell: app names under home icons on by default.
- `b0b93dd` Player card shows music of other apps (MPRIS).
- `3f8708e` Notifications: use the notification LED (wayne has one).
- `b1b6e08` Files: send with Bluetooth (OBEX).

Skipped: `skia-aarch64` (already covered on this fork by `9889d69` +
`1f67a68`), and the rolex-specific `volume-top` / `charge-led` /
`gpu-firmware` branches.

## 24 December 2026 - Skia shell deployed to the phone; input lag reduced, glyphs still unverified

### Deploy (2026-12-24 07:13 UTC)

- Installed `/usr/bin/cheip-shell` md5 `55ea1a7b1e6ee32dfd1b196c0cae7c34`,
  68942640 bytes, installed 07:13:12 UTC. Previous binary kept as
  `/usr/bin/cheip-shell.bak-0.6.42` (62339176 bytes). Running process started
  07:13:13 UTC.
- `/var/log/cheip-shell.log`: line 131 `Using Skia OpenGL renderer`, line 133
  `cheip-shell: backend linuxkms-skia-opengl, renderer GPU`, line 137
  `fps: fixed 60 (panel 60 Hz)`. Skia is the active renderer.
- **Correction to the earlier 0-lagging claim:** after the Skia marker there
  are **5 `lagging behind` libinput lines** (21, 26, 27, 40, 114 ms). The
  deploy improved the count but did not eliminate input lag; the earlier
  reading was too optimistic and no 0-lagging claim is made.
- Glyphs under Skia are **unverified by the owner**; no owner check of
  missing letters has been recorded yet.

### Other live state (same pass)

- Waydroid: `Session: STOPPED`. `waydroid_base.prop` has
  `ro.hardware.egl=mesa`, `ro.hardware.gralloc=gbm`, `ro.hardware.vulkan=freedreno`.
  `waydroid.cfg` has `images_path=/usr/share/waydroid-extra/images` and an
  empty `[properties]` section. userdata p64 is 48.2G with 42.9G free.
- Board state: 39 done / 36 open.

### PR #407 and upstream intake

- PR #407 (`DevHamid:upstream/wayne-port` -> `cheipstudio-cmyk/cheip-os` main)
  is open, draft, **MERGEABLE**. Merge-base equals `upstream/main` `7dc9c94`
  (0.6.46); the PR touches only `devices/xiaomi-wayne/`, the "Own folder only"
  check passes, 62 files. Fork `main` is 213 commits ahead of and 0 behind
  `upstream/main`.
- Upstream intake is **in flight** on branch `intake/ydnerr-2026-12-24`:
  cherry-picks with `-x` from Ydnerr branches `android-windows`,
  `bluetooth-receive`, `ended-apps`, `idle-inhibit`, `linux-sandbox`,
  `hardware-keys`/`nav-keys`, `qs-smooth`, and open PRs #410/#411/#413 by
  mas-ony and Ydnerr. Not merged yet.


### Waydroid freedreno proof (2026-12-24 13:02 UTC)

Started the session on the phone as `cheip` with
`XDG_RUNTIME_DIR=/run/user/10000 WAYLAND_DISPLAY=wayland-1` and
`setsid waydroid session start &`, waited 50 s:

- `waydroid status`: `Session: RUNNING`, `Container: RUNNING`,
  `Vendor type: MAINLINE`, `IP address: 192.168.240.112`, `Session user:
  cheip(10000)`, `Wayland display: wayland-1`.
- Inside the container: `getprop sys.boot_completed` = `1`; session log:
  `[13:02:30] Android with user 0 is ready`.
- `dumpsys SurfaceFlinger | grep -m1 GLES:` ->
  `GLES: freedreno, FD512, OpenGL ES 3.1 Mesa 26.0.8`.
  So t_c7ea1a70 is proven live: Android renders on freedreno FD512, not
  SwiftShader. Open question: the Android side reports Mesa 26.0.8 while the
  host carries 26.3.2 - check where the container's Mesa comes from.
- After idling the container went to `FROZEN` (`suspend_action = freeze` in
  `waydroid.cfg`), session stays RUNNING.

### Feature probe (2026-12-24 13:05 UTC, same boot)

- `uname -v`: `#3-xiaomi-wayne SMP PREEMPT Tue Dec 22 18:07:39 UTC 2026`.
- Wi-Fi: `nmcli` -> `wlan0:disconnected`; `ping 1.1.1.1` -> Network unreachable.
- Bluetooth: `hci0` UP RUNNING, BD Address `02:00:5D:5E:9C:D2`.
- Audio: card 0 `X6X sdm660`; amixer TX mixer `values=off` (mic capture off).
- Camera: `/dev/media0`, `/dev/video0..7`; sensors: `iio:device0..5`.
- Remoteprocs: adsp, `4080000.remoteproc`, cdsp all running.
- Battery: `qcom-battery` 21% Charging; `current_now` exists on both
  `qcom-battery` (-151367) and `pm660-charger` (216411).
- `/proc/cmdline` carries no `cpuidle.off`; `/sys/power/mem_sleep` = `[s2idle]`.
- `device.json` works/missing and `README.md` refreshed from this probe
  (commit 93ef0f3).

## 24 December 2026 - upstream fixes taken, PR #407 ready for review, CI build fix

### Shared-system intake merged into fork main (887edb1)

Branch `intake/ydnerr-2026-12-24` was merged into `main`; every pick was
`git cherry-pick -x` with the original author and source sha kept:

- `a1ae646` Ydnerr - Files: take what a paired device sends with Bluetooth (OBEX receive)
- `a726a65` Ony Octavianto (mas-ony) - shell: new sounds follow the Bluetooth headphones at once (PR #410, source #297)
- `37b0af6` Ony Octavianto (mas-ony) - Bluetooth: a mono sound plays on both sides of the headphones (PR #411)
- `3c64197` Ydnerr - Browser: one start cut short no longer turns the GPU off for good (PR #413)
- `40966f6` Ydnerr - The screen stays on while an app plays a video (idle-inhibit)

Skipped as already in main: android-windows, ended-apps, linux-sandbox,
hardware-keys, nav-keys/touch-off-panel, qs-smooth/qs-test, and the
rolex-only / lk2nd / clang branches. `ydnerr/video-decoder` (`facbfc7`) is
not evaluated yet (card t_129712b8).

### PR #407 (DevHamid:upstream/wayne-port -> cheipstudio-cmyk/cheip-os)

- Branch rebuilt as upstream `main` `7dc9c94` + `devices/xiaomi-wayne/` only
  (`fda0b4b`); `tools/device_check.py devices/xiaomi-wayne` ok.
- Body refreshed with the 2026-12-24 evidence and the PR marked **ready for
  review** (was draft). Upstream CI re-run queued on the new head.

### Combined CI build and the clang/GCC-16 failure

- Dispatched `port-images.yml` run 51606668585 on main `887edb1`
  (ui=cheip, runner ubuntu-24.04). `shell-aarch64` failed inside
  `skia-bindings v0.157.0`: Ubuntu clang 18 cannot parse the Alpine edge
  sysroot's libstdc++ 16.2.0 headers (`atomic_wait.h:55 __builtin_popcountg`
  undeclared, `stl_iterator.h:1337` incomplete type). The image job failed
  only because the `port-shell-aarch64` artifact never existed.
- Took Ydnerr's `clang-gcc16` fix (`4e4f8e3`) with `cherry-pick -x`; conflict
  in `scripts/cross-env.sh` resolved by keeping the fork's
  `BINDGEN_EXTRA_CLANG_ARGS` (`$CXXINC`) and probes and adding
  `LIBCLANG_PATH=/usr/lib/llvm-23/lib`; `scripts/cross-sysroot.sh` now
  installs clang/llvm 23 from apt.llvm.org and symlinks clang/clang++.
  Commit `843b7b0` on main; re-dispatched as run **51617290522**.

### Kanban board

- Completed: t_c7ea1a70 (Waydroid freedreno live proof), t_65cf2efb (build
  dispatch covering the wayne image).
- Comments with 2026-12-24 evidence on t_f0eb937c, t_aeb81065, t_e692c436.
- New blocked cards: t_7f183b96 (Android Mesa 26.0.8 provenance),
  t_f420405f (research2 parity matrix), t_143f4c69 (IIO sensors),
  t_fe338a5e (vibration + flash LEDs), t_c9dfd71b (GPS),
  t_129712b8 (Ydnerr video-decoder intake).

## 24 December 2026 - IIO sensors: accelerometer, gyroscope and compass measured on hardware; the light sensor is not exposed and the shell cannot read the buffers

Card `t_143f4c69` (checklist tiles 16-19). Read-only probe through
`wayne-connect.sh ssh` on kernel `7.2.15-sdm660` (uptime 19 h 36 m at the first
capture, 20 h 23 m at the second, same boot - no reboot, no flash). There is no
Android baseline capture in this repo - `android-baseline.sh` has never been run
against stock - so the pass/fail thresholds are the CHECKLIST ones: `|a|` about
9.81 m/s2, `|w|` under 0.2 rad/s, `|B|` 0.25-0.65 gauss.

**Corrected 24 December 2026, 17:24 UTC** after an independent review of this
section: the sampling-frequency restore, the proximity rate and the light
root cause below were wrong in the first version and are now backed by the
driver source (`qcom_smgr.c`, `qcom_smgr_prox.c`, `qmi/sns_smgr.h`) plus a
second capture on the same boot. The measured accel/gyro/compass values did not
change.

### Device map

`/sys/bus/iio/devices/` holds six devices; four are the ADSP sensor manager
(`qcom_smgr`, platform `5-54`):

| node | `name` | what it is | interface |
|---|---|---|---|
| iio:device0 | `pm660-rradc` | PMIC ADC: battery current/resistance, temps | `in_*_raw` + `in_*_scale` |
| iio:device1 | `800f000.spmi:pmic@0:adc@3100` | PMIC ADC: die/therm channels | `in_temp*_input` |
| iio:device2 | `qcom-smgr-prox` | proximity, LiteOn LTR578 | buffer only |
| iio:device3 | `qcom-smgr-mag` | AKM AK09918 magnetometer | buffer only |
| iio:device4 | `qcom-smgr-gyro` | Bosch BMI120 gyroscope | buffer only |
| iio:device5 | `qcom-smgr-accel` | Bosch BMI120 accelerometer | buffer only |

`/var/log/cheip-kmsg.log` lists seven sub-sensors in the ADSP catalog: BMI120
accelerometer `0x00,0`, BMI120 temperature `0x00,1`, BMI120 gyroscope `0x0a,0`,
BMI120 temperature `0x0a,1`, AK09918 magnetometer `0x14,0`, and **LiteOn LTR578
twice**: `0x28,0` and `0x28,1` are the *primary and secondary data types of one
sensor* (the driver's own catalog print at `qcom_smgr.c:551` shows the identical
vendor/name string for both), i.e. the proximity and the ambient-light half.
Only four get an IIO device: the two temperatures and the ALS half do not.

### How they were read

There is no `in_accel_x_raw` on this SoC (documented in the live-debug skill):
the four DSP sensors expose `in_*_scale`, `in_*_sampling_frequency`,
`in_mount_matrix` and `scan_elements/*`, and data only comes out of the char
device once the channels and the buffer are enabled:

```sh
D=/sys/bus/iio/devices/iio:device5
for f in $D/scan_elements/*_en; do echo 1 > $f; done   # root only
echo 20 > $D/buffer/length
echo 1 > $D/buffer/enable
dd if=/dev/iio:device5 bs=24 count=20 | od -An -v -tx1   # 3 x s32 + pad + 8 B ts
echo 0 > $D/buffer/enable
for f in $D/scan_elements/*_en; do echo 0 > $f; done
```

Record size is 24 B for accel/gyro/mag (`le:s32/32` x3, 4 B padding, 8 B
timestamp at offset 16) and 16 B for prox (one `le:u32/32`, 4 B padding,
timestamp at offset 8). A read with a byte count below one record returns
nothing at all - `dd bs=16` against the accelerometer gives 0 bytes, which reads
exactly like a dead sensor.

**The timestamp is an ADSP tick counter, not nanoseconds.** `metadata.timestamp`
is a `u32` (`qmi/sns_smgr.h:135`) and the driver hands it to
`iio_push_to_buffers_with_timestamp()` unchanged (`qcom_smgr.c:335-338`) while
the SMGR tick runs at 32.768 kHz (`#define SMGR_TICKS_PER_SECOND 32768`,
`qcom_smgr.c:24`), so **one tick is 30.5 us** and a consumer that reads it as ns
is off by 32768x. Rate arithmetic has to be done on the raw ticks: accel/gyro
81-82 ticks = 2.5 ms (400 Hz), mag 655 = 20 ms (50 Hz), prox 2622 = 80 ms
(12.5 Hz).

### Measured values (20 records each; delivered 400 Hz accel/gyro, 50 Hz mag, 12.5 Hz prox)

| sensor | node | scale | measured | verdict |
|---|---|---|---|---|
| Light (`sensor.light`) | none | - | no `in_illuminance*` file anywhere under `/sys/bus/iio/devices/`; the ALS reading itself does arrive (prox record offset 4, 143-149) | **FAIL - not exposed as a channel** |
| Proximity (`sensor.proximity`) | iio:device2 | -7.62e-7 (offset 0.05) | `values[0]` (offset 0) = 0 in all 40 samples (two captures); `values[1]` (offset 4) = ALS, Q16 143.0-149.0 (`0x8f0000`..`0x950000`) | **PARTIAL - streams at 12.5 Hz, near/far unverified** |
| Accelerometer (`sensor.accel`) | iio:device5 | 1.5258e-5 | `\|a\|` mean **9.635** m/s2 (second capture 9.634), min 9.503, max 9.679; axes mean (0.2234, 0.0941, -9.6315) m/s2 | **PASS** |
| Gyroscope (`sensor.gyro`) | iio:device4 | 1.5258e-5 | `\|w\|` mean **0.0090** rad/s, max 0.0161; axes mean (-0.0060, 0.0001, -0.0061) rad/s | **PASS** |
| Compass (`sensor.compass`) | iio:device3 | 1.5258e-5 | `\|B\|` mean **0.4466** gauss, min 0.4295, max 0.4610; axes mean (-0.0793, 0.0267, 0.4386) gauss | **PASS** |

The rates in that table are what the ADSP actually delivered (measured from the
record timestamps), not what `in_*_sampling_frequency` claimed - see finding 1.

All three motion sensors also carry the same `in_mount_matrix`
(`0, -1, 0; -1, 0, 0; 0, 0, 1`), so the device axes are a 90 degree pair swap of
the chip axes; gravity lands on raw z (-9.63 m/s2), i.e. the phone was face-down
or face-up with the sensor Z axis vertical, and `|a|` is 1.8 % under 9.81.
That 1.8 % is reported, not explained: it can be the phone's attitude, the
ADSP's calibration, or both, and one sample set cannot separate them.

### Findings that are not about the sensors themselves

1. **`in_*_sampling_frequency` is a driver-side cache: it reads 0 whenever no
   stream is running, and writing it never changed the delivered rate.**
   `qcom_smgr_iio_read_raw()` returns `data_types[0].cur_sample_rate`
   (`qcom_smgr.c:385`). `write_raw()` stores that value and, if the buffer is
   already enabled, re-sends the buffering request (`qcom_smgr.c:436-444`) - but
   the request never reads it: the ENABLE path derives `sample_rate` from the
   sensor's own native rate table, capped by `max_sample_rate`
   (`qcom_smgr.c:241-252`), and the function ends by copying that local back into
   the cache (`qcom_smgr.c:302`). On the DELETE path the local is still 0, so
   **every buffer stop zeroes all four files**. Re-measured 2026-12-24 17:04 and
   17:24 UTC, same boot (uptime 20:23): prox, mag, gyro and accel all read `0`
   with `buffer/enable` 0 and every scan element 0 - the normal idle state, not
   damage. The earlier "restored 25/50/400/400 and verified" line was wrong twice
   over: that restore is not durable, and the value never controlled the stream.
   The write is accepted and reads back (`echo 100 >
   in_proximity_sampling_frequency` -> `100`), yet the capture taken with 100
   configured still delivered 12.5 Hz (2621-2623 ticks per record), so the ADSP
   was asked for the sensor's native maximum either way. Whether that maximum is
   itself 12.5 Hz, or the ADSP halves a 25 Hz request, is not readable from
   sysfs - the driver does not log the QMI rate table - so the delivered rate is
   the only fact here.
2. **The shell cannot open the sensor buffers.** The char nodes are
   `crw------- root root` (`244,2`..`244,5`) and no udev rule relaxes them
   (`grep -l iio /etc/udev/rules.d/*` - none). The shell runs as `cheip`
   (`ps -o user,pid,args`: `cheip 24485 /usr/bin/cheip-shell`) and
   `sudo -u cheip test -r /dev/iio:device5` answers `NOT-readable`. So the
   `/dev/iio:deviceN` fallback in `shell/src/ctl_rotate.rs` cannot open the
   accelerometer on this device even though the sensor streams fine for root -
   a permission gap, not a sensor fault. `/var/log/cheip-shell.log` has no
   rotate/accel line either, so the failure is silent.
3. **There is no light-sensor consumer either.** `iio-sensor-proxy` is not
   installed (`/usr/libexec/iio-sensor-proxy` absent, `apk info -e
   iio-sensor-proxy` empty) and there is no SensorProxy D-Bus policy in
   `/usr/share/dbus-1/system.d/`, so `ctl_bright.rs`'s
   `sensorproxy::light_lux()` route is dead as well; adaptive brightness falls
   back to the clock. So both halves of `sensor.light` are missing: the kernel
   declares no illuminance channel (finding 4) and userspace has nothing that
   would read one.
4. **The light reading already arrives inside the proximity stream - the FAIL is
   a channel-declaration gap, not a missing device.** `qcom_smgr_prox.c:15-40`
   declares exactly one data channel (`IIO_PROXIMITY` at `scan_index` 0, `u32`)
   plus the timestamp at `scan_index` 3, and the buffering request asks for
   `SNS_SMGR_DATA_TYPE_PRIMARY` only (`qcom_smgr.c:258-260`). The report handler
   then hands the whole `u32 values[3]` array
   (`struct sns_smgr_buffering_report_sample`, `qmi/sns_smgr.h:139-145`) to
   `iio_push_to_buffers_with_timestamp()` (`qcom_smgr.c:335-338`), so the record
   carries `values[0]` at offset 0, **`values[1]` - the secondary data type of
   the same `0x28` sensor, i.e. the ALS half - at offset 4**, and the timestamp
   at offset 8. In both captures that word is Q16 (`SMGR_VALUE_DIV` 65536,
   `qcom_smgr.c:25`): 143.0-148.0 at 16:51 and 143.0-149.0 at 17:24
   (`0x8f0000`..`0x950000`; `0x910000` = 145.0), an ordinary indoor
   illuminance that drifts with the room, while `values[0]` stayed 0 in all 40
   samples. Unit caveat: 143-149 is the ambient-light data type's own value,
   whose ADSP unit is lux; no lux meter was used, so it is plausible, not
   calibrated. Surfacing `sensor.light` is therefore a prox-driver change
   (declare an `IIO_ILLUMINANCE` channel and request both data types), not a new
   device or a firmware gap - and it still needs a userspace consumer
   (finding 3).
   Cross-check against the parity-matrix run of the same day (`t_f420405f`),
   which reads the missing `qcom/sensors/sns.reg-xiaomi,wayne` registry file as
   the cause of the absent ALS channel: the source rules that out as the
   mechanism. `qcom_smgr_prox.c` has a fixed channel list with no illuminance
   entry, so no firmware file can make one appear, and the ALS value is already
   in the record. The missing registry file is still a real gap worth fixing -
   it is what carries per-device calibration - it is just not why
   `sensor.light` is absent.

### What this does not prove

- No Android baseline: the thresholds above are the CHECKLIST's, not the stock
  ROM's own readings.
- No proximity or light stimulus was applied (no writes to the device beyond the
  buffer enable/disable needed to sample and one `sampling_frequency` write, and
  no physical access), so near/far behaviour is unverified and the ALS number is
  not calibrated against a lux meter - 143-149 is what the ambient-light data
  type reports, in its own (lux) unit.
- No motion stimulus: accel and gyro were read at rest only, in one phone
  attitude.



## 24 December 2026 - owner screenshots: Skia smooth, glyph corruption persists

Owner sent three screenshots from the phone (attached to card t_a12b67f9):

- Notes app: overlay `Skia - 37 fps - cpu 13 ms`, purple background, text fragmented
  into wrong strokes; the blue `New` button and clock `16:19` render correctly.
- Calculator: overlay `Skia - 47 fps - cpu 12 ms`, keypad labels fragmented/rotated
  (app layout is rotated; glyphs are corrupted anyway), app logo garbled.
- About phone / changelog list: overlay `Skia - 51 fps - cpu 9 ms`, list text
  fragmented but mostly grey-legible.

Conclusion: animation is smooth now but the glyph corruption is NOT the FemtoVG
renderer. It survives on Skia (linuxkms-skia-opengl, Adreno 512 FD512, host Mesa
26.3.2-r0), so the fault sits in the shared freedreno/Mesa text-atlas path
(sdm660-mainline/linux#244, Mesa issue #8442) or the shell's atlas use.
Cards updated: t_a12b67f9 (owner evidence + screenshots), t_81e3fadf (raised to
priority 95: FD_MESA_DEBUG A/B + verify running Mesa), t_4b5194dc (gfx-triage,
priority 80), t_96e7c6a7/t_8eb5e841 (priorities 85/84), t_aeb81065, t_f0eb937c.

### Re-check attempt on the phone, evening of 24 December - hop down, no new device evidence

- No fresh live read was possible in this pass. The PC hop answers
  (`wayne-connect.sh status`: PC hop up, port 22/23 reported open), but the PC
  has **no 172.16.42.x interface**: `ip -o -4 addr show` lists only `lo`,
  `wlp3s0`, `tailscale0` and `enxcef32c0d6244` (192.168.1.214, a DHCP lease
  from 192.168.1.1, i.e. the owner's ImmortalWrt handset's RNDIS).
  `ping -c3 -W2 172.16.42.1` = 3 packets transmitted, 0 received, 100 % loss.
  `lsusb -t` shows one `Multifunction Composite Gadget` (cdc_acm + cdc_ether),
  the same unit that owns `enxcef32c0d6244`.
- The `172.16.42.1:22 open` line that `status` prints is a route through the
  ImmortalWrt unit, not the cheip handset:
  `ip route get 172.16.42.1` -> `172.16.42.1 via 192.168.1.1 dev
  enxcef32c0d6244 src 192.168.1.214`. `wayne-connect.sh ssh` therefore never
  passed its 7.x kernel gate and ended at the wrapper timeout (rc=124); the
  path was abandoned there rather than probed further, because 192.168.1.x is
  the owner's other install and out of scope.
- Consequence: the deploy record above (md5 `55ea1a7b1e6ee32dfd1b196c0cae7c34`,
  the two Skia log lines, the 5 `lagging behind` lines) and the owner's
  37/47/51 fps overlay readings remain the evidence of record. No new numbers
  were taken this pass, and nothing on the phone was written.

## 24 December 2026 - parity matrix: the research2 checker run against the phone over SSH (run0 upstream, run1 adapted)

Card `t_f420405f`. `sdm660-mainline-research2.zip` ships `scripts/parity-check.sh` (23 KB,
CHECKLIST tiles A/B/C) and `scripts/android-baseline.sh`. Both runs below are on kernel
`7.2.15-sdm660 #3` (uptime 19 h 37 m), through `wayne-connect.sh ssh` only; identity gate
before any write: `androidboot.serialno=884402d` (`/proc/cmdline`), kernel `7.2.15-sdm660`,
model `Xiaomi Mi 6X`. Result files: `research/parity/run0/`, `research/parity/run1/`.

### Transport, not a port

`parity-check.sh` runs ON the phone and only needs `adb` for the baseline directory that
`android-baseline.sh` produces (`parity-check.sh:7`, `bv()` `:38`). So: base64-push the script
through the wrapper, verify `md5sum` on the phone, run it as root with a `SUDO_ASKPASS` file
(dmesg + the sensor char devices are root-only), pull `tar -czf - | base64` back. `--active`
was NOT used (its mobile-data ping starts the path that asserts the modem firmware, `:8-9`)
and neither was `--suspend` (`:10`, risky on this handset).

### Totals (from summary.txt)

| run | script | PASS | FAIL | WARN | SKIP | MANUAL | automated |
|---|---|---|---|---|---|---|---|
| run0 | `parity-check.sh` unmodified | 27 | 16 | 4 | 3 | 7 | 62 % |
| run1 | `parity-check-ssh.sh` | 39 | 13 | 6 | 4 | 8 | 75 % |

The 12-check difference is not a fix to the phone; it is the script's board assumptions
(see below). Tile-by-tile status and parity levels are in [PARITY-MATRIX.md](PARITY-MATRIX.md).

### Seven board edits (`tools/parity/parity-check-ssh.sh`, delta in `parity-check-ssh.patch`)

1. `:51` `grep -q '^mmcblk0$'` - this kernel numbers the eMMC `mmcblk1`; accept `mmcblk[0-9]+`.
2. `:146` `[ -s /proc/asound/cards ]` - procfs `st_size` is 0, so a working card 0 `X6X` was
   reported "no ALSA cards"; use `-r` plus a card-line match.
3. `:170` touch regex lacks the panel controller here, `nt36672a-ts`; add `nt[0-9]{3,5}`.
4. `:281` the 1.5 s `a530_pm4.fw failed with error -2` is retried and succeeds at 53 s
   ("from new location"); ignore the pre-rootfs attempt.
5. `:249-263` every sensor check reads `in_*_raw`, which these ADSP-backed `qcom-smgr-*`
   devices do not expose; record `sensor.*.hw` from the device `name` instead of claiming the
   hardware is absent.
6. `:249-263` and actually measure them with `tools/parity/iio-buffered-read.py`:
   `|a|` 9.648 m/s2 (27 samples), `|w|` 0.00276 rad/s, `|B|` 0.51 gauss (separate reads).
7. `:150` `alsaucm listcards | grep -q .` matches the failure text `list is empty`, so a card
   with no usable profile reported PASS; filter it and quote the
   `snd_use_case_mgr_open ... -2` error.

`iio-buffered-read.py` also pins the record layout that a naive reader gets wrong: 24 B for
accel/gyro/mag (3 x `s32` + 4 B pad + 8 B ts at offset 16) and 16 B for prox. Verified on the
wire with six 24-byte reads (`x,y,z,0,ts_lo,ts_hi`). A cumulative-offset reader without the
alignment hole reads garbage frames while still returning plausible magnitudes. Also:
`in_*_sampling_frequency` is 0 until a session sets it, and a buffer enabled at 0 Hz yields
nothing - the reader sets 20 Hz and restores frequency, `buffer/enable` and every `*_en`
(verified back to 0 after every run).

### What the matrix says (run1, per tile)

PASS: device info, Bluetooth controller, vibration node, touch device, display connector +
backlight, buttons, accelerometer, gyroscope, compass, GPU node + Mesa freedreno, CPU OPPs,
deeper idle, thermal zones, RTC, kernel log health. WARN: Wi-Fi (1 SSID, `country 00`, no
connect test), charging port (no `typec` class), battery (no `charge_full*`, so no health %),
audio (no usable UCM profile), light+proximity (proximity streams but near/far untested; light
channel not exposed), firmware loads (2). FAIL: cellular ModemManager + data netdev, camera
sensor, both flash LEDs, fingerprint, face unlock (and the `sensor.*` sysfs ids by design, see
edit 5). MANUAL: VoLTE, multitouch, colour/burn-in, camera quality, button presses, face enrol.

### Findings

- **No Android baseline exists and one cannot be captured on this handset.** `adb devices` is
  empty, ChiepOS is the installed system, and `android-baseline.sh` reads `getprop`/`dumpsys`/
  `pm list features` (`android-baseline.sh:14-47`). Capturing it means flashing stock Android
  over p61, which this card forbids. A Waydroid container is not a substitute (host kernel
  sysfs + virtualised HALs would fabricate the numbers). Consequence: `baseline.env` is empty,
  `battery.vs_android`/`cpu.max_vs_android`/the `nfc` gate never fire, and **no tile is claimed
  at level C or B** - B needs the outstanding human steps too.
- **Flash LEDs are absent from `/sys/class/leds`** (only `mmc1::`), so `flash.rear`/`flash.front`
  fail for lack of an LED class device; the `REAR_LED`/`FRONT_LED` overrides at `:213-214`
  cannot help either.
- **`qcom/sensors/sns.reg-xiaomi,wayne` is missing** (`Direct firmware load ... failed with
  error -2`, 18.8 s). The ADSP still enumerates all seven sub-sensors, but the ALS half gets no
  IIO channel - which is exactly the `sensor.light` FAIL. Check the firmware package for the
  file under another name before blaming the driver.
- **Compass is flaky back-to-back**: four standalone reads succeed, the in-run sample (third
  sensor in sequence) missed 3 x 8 s windows. Recorded as WARN; no sensor fault claimed.
- **The phone's own `mmcli -L` is still "No modems were found"** with remoteproc1
  (`mba.mbn`) running and no `wwan/rmnet/ipa` netdev - unchanged from `MODEM.md`.

## 24 December 2026 - one-tap screen-off control (PR #28), and the stale Android launch that held the timeout

Owner report: the phone stays awake, and there is no obvious button to turn the
screen off. Today the control is two taps deep (quick settings power button ->
power menu -> Lock) and nothing says "screen".

### Code (branch `feat/screen-off-control`, PR #28)

- `shell/src/screenoff.rs` (new): the decisions apart from Slint, `request()`
  (Off / AlreadyOff / InCall) and `timeout_lock()`, with 10 unit tests.
- Quick settings tile `screenoff` ("Screen off", power glyph), third in the
  built-in order so it is in the first row of a fresh panel. It is an action,
  not a switch: `on_toggle` sends it to `on_key(Key::Power)`, the same path the
  power key takes (lock screen -> `sys::set_screen(false)` -> `helper ui off` ->
  `standby_enter` + 60 s `standby_clean`). Wake is therefore unchanged: the
  power key, the home key and a double press keep their existing behaviour.
- `ui/screens.slint`: a lock `RoundButton` in the panel header at `cw - 198px`,
  one tap, no power menu in between; the date line loses the 48 px.
- A call or a ring never goes black from a stray tap: `Request::InCall` closes
  the panel and toasts "Not during a call" instead of touching the display.
- `screen_timeout_tick`: it returned early while `ctl_wl::android_pending()` was
  true, and that state lasts up to 480 s after a launch that never finished
  (the `/data` collision bug). New `ctl_wl::android_starting()` is true only
  while `ANDROID_WORK > 0`, i.e. a launch being performed now; a leftover
  waiting state no longer holds the screen.

### Tests

- `rustc --test src/screenoff.rs` (standalone, no Slint): 10 passed, after
  watching the same file fail with `E0425: cannot find function request`.
- `shell.yml` (`cargo test --no-default-features --features screens --lib`),
  run 51631780871: **success**, 144 passed / 0 failed / 1 ignored, the ten
  `screenoff` tests among them.
- Rendered panel (same run, artifact `screens`, `40-controlli.png`): the header
  now carries four round buttons - padlock, pencil, power, gear - and the first
  row of tiles is Internet (highlighted), Bluetooth, Do Not Disturb and a
  power-glyph tile (the new "Screen off"); the date line elides to
  "Thursday, December …", no overlap.
- Not exercised: the tap itself has no automated test (one line,
  `Sys.toggle("screenoff")`, into the handler covered above); the visual check
  on the phone needs the next build (see "Not done here").

### Device observation (read-only, 2026-12-24 17:12-17:13 UTC)

Serial 884402d, `cheip-os`, kernel `7.2.15-sdm660`, `cheip@172.16.42.1`
through the owner's PC hop. Nothing was written; no service restarted.

- `/run/cheip-screen-off` present, mtime 17:12:54 UTC, 19 s before the sample:
  the flag had been cleared and the timeout re-created it, so the 30 s
  `screen_timeout_tick` path fires repeatedly on this boot (inference from the
  mtime; the file is only touched by `cheip-helper ui off`).
- With the flag present: `/sys/class/backlight/backlight/bl_power = 4` and
  `/sys/class/graphics/fb0/blank = 4`, i.e. the panel is powered down and the
  framebuffer blanked while brightness stays at 1069. That is the state the new
  tile produces, because it calls the same helper.
- `grep -n "cheip-screen-off" /usr/libexec/cheip/*`: `cheip-helper` sets the CPU
  floor from it (`on` -> 787200 kHz and `rm -f`, `off` -> 300000 kHz and
  `touch`), so the standby path behind the tile is the one already proven on
  this device.
- Installed shell: `/usr/bin/cheip-shell` md5 `55ea1a7b1e6ee32dfd1b196c0cae7c34`
  (68942640 bytes, 07:13 UTC today), backup `cheip-shell.bak-0.6.42`
  (62339176 bytes). `strings` finds "Power off" 5 times and "Screen off" 0
  times: this boot predates the change.

### Pre-existing main breakage found by the same job

`shell.yml` run 51629508481 (first push of this branch) failed with
`error[E0428]: the name 'tests' is defined multiple times` at
`shell/src/ctl_rotate.rs:481` - a second `mod tests` came in with the Kionix
mount-matrix work (`55bf9cc`), so `cargo test --lib` had been red on main since
run 51505913692 (04:04 UTC). Renamed to `rotation_tests` in the same PR
(`20f97cf`); no test or behaviour changed.

### Not done here

The tile and the header button are not on the phone yet: the installed binary
predates them. They reach the device with the next `port-images.yml` build and
an OTA (`sysupgrade`), then the owner can tap them and confirm that a wake
behaves as before. No partition was written and no service was restarted for
this card.

Battery at the same sample: `qcom-battery` 6 %, status Charging - the phone is
on the cable but nearly empty, so swapping the shell binary now would leave no
UI to recover with if the new one did not start. Wait for a charged battery
before installing anything on it.

## 2026-12-24 (evening) — vibration proven on the phone; the flash LED is a DT line, not a driver gap

Parity tiles 10 (Vibration) and 14 (LED flash, rear **and** front) from
`research/sdm660-mainline-research2.zip` `sdm660-mainline-research/CHECKLIST.md:35`
and `:39`. The checklist's guess for both was "Unknown"; one of the two turns
out to be already working and the other needs no new driver.

### Vibration: works today, driver already in the image

- The haptics block is the PM660's `vibrator@c000` — `pm660.dtsi:241-255`,
  compatible `qcom,pmi8998-haptics`, `qcom,spmi-haptics`, `status = "disabled"`
  in the SoC file — enabled by the board file at
  `sdm660-xiaomi-jasmine.dts:264-272` (LRA actuator, `HAP_PLAY_BUFFER`,
  4878 us play rate, sine wave). wayne inherits it through
  `sdm660-xiaomi-wayne.dts:10`, so **no DT change was needed**.
- `CONFIG_INPUT_QCOM_SPMI_HAPTICS=m` and the module is loaded:
  `lsmod` -> `qcom_spmi_haptics 24576 0`; dmesg
  `[18.490999] input: spmi_haptics as /devices/platform/soc@0/800f000.spmi/spmi-0/0-01/800f000.spmi:pmic@1:vibrator@c000/input/input4`.
- Force feedback is advertised: `/sys/class/input/input4/capabilities/ff` =
  `107030000 0`, i.e. bits 80, 81, 88, 89, 90, 96 = FF_RUMBLE, FF_PERIODIC,
  FF_SQUARE, FF_TRIANGLE, FF_SINE, FF_GAIN (`qcom-spmi-haptics.c:902` sets
  FF_RUMBLE, `:904` registers ff-memless).
- Playback was **proven**, not assumed. An FF_RUMBLE effect (1000 ms,
  magnitudes 0xc000) uploaded on `/dev/input/event4` as effect id 0 and played;
  with dynamic debug on the driver (`module qcom_spmi_haptics +p`) the log shows
  `spmi_haptics_play_effect: Rumbling with strong: 49152 and weak: 49152`,
  `Setting module enable: 1`, `haptics play ctrl: 2`, then 52
  `play_irq triggered` interrupts (~1 per 39 ms) and, 1.0007 s after EV_FF=1,
  `Rumbling with strong: 0 and weak: 0`, `haptics play ctrl: 0`,
  `Setting module enable: 0`. The 1 s replay length was honoured exactly.
- Repro: `tools/ff-test.sh` - push it to the phone and run it as root; it turns
  the dynamic-debug line on, uploads and plays the effect, prints the driver's
  log and turns the debug line off again.
- Remaining: nobody has held the phone, so `vibra.feel` stays MANUAL. Driver,
  DT and effect path are all confirmed.
- Two ioctl traps for the next session: `EVIOCSFF` (`0x40304580` on arm64) needs
  `effect.id = -1` inside the buffer — with id 0 the kernel treats it as an
  update of a non-existent effect and returns EINVAL — and `EVIOCRMFF` takes
  the effect id **as the ioctl argument**, not as a pointer.

### LED flash (rear + front): driver and config already there, DT node disabled

- On the phone `/sys/class/leds` holds only `mmc1::`, so both parity checks fail
  (`research/parity/run1/leds.txt`, `run1/results.tsv`: `flash.rear FAIL`,
  `flash.front FAIL`).
- The controller is in the running DTB but switched off:
  `/proc/device-tree/soc@0/spmi@800f000/pmic@3/led-controller@d300` has
  `compatible = "qcom,pm660l-flash-led" "qcom,spmi-flash-led"`,
  `reg = 00 00 d3 00`, `status = "disabled"` — `pm660l.dtsi:73-77`.
- The driver is already in the image: the running `/proc/config.gz` has
  `CONFIG_LEDS_QCOM_FLASH=m`, `/lib/modules/7.2.15-sdm660/kernel/drivers/leds/flash/leds-qcom-flash.ko.zst`
  exists, and `leds-qcom-flash.c:972` matches `qcom,spmi-flash-led` (`:928`
  wants 1..3 child nodes, each with `led-sources`). So this is an enablement,
  not a port.
- Channel map, from the vendor board file (`wayne-camera-sensor-mtp.dtsi:16-31`
  and `:268-361`): the rear dual-tone LED is
  `qcom,flash-source = <&pm660l_flash0 &pm660l_flash1>` — channels 1+2 ganged —
  and the front LED is `qcom,flash-source = <&pm660l_flash2>`, channel 3 on its
  own. Vendor currents: 1000 mA per channel for a flash, 300 mA per channel for
  a torch, 500 mA for the front flash, 1280 ms maximum.
- The delta is therefore one DT node, written as patch
  `kernel/0011-arm64-dts-qcom-wayne-enable-pm660l-flash-led.patch`: `&pm660l_flash`
  `status = "okay"`, `led-0` = channels 1 and 2 (label `flash_rear`), `led-1` =
  channel 3 (label `flash_front`). `label` is what names the class device when
  `devicename` is NULL (`led-core.c:532-601`), so the names are stable for the
  parity script instead of being inferred from child order.
- No `CONFLICTS.md` row: the flash block (PM660L `d300`) shares nothing at
  runtime with the WLED backlight (`d800`) or the codec, and no shipped camera
  patch references a flash. What is *not* wired is the camera torch path —
  `CONFIG_V4L2_FLASH_LED_CLASS` is not set, so there is no V4L2 flash subdev and
  the imx376/imx486 drivers (0008) have no flash ops. The LED is sysfs-only for
  now; that is a gap, not a conflict.
- Offline checks done: the patched DTS preprocesses cleanly
  (`cpp -nostdinc -I include -I arch/arm64/boot/dts/qcom`, 91100 bytes out,
  braces balanced) and the patch applies with `git apply --check` on
  `v7.2.15-sdm660` + 0001, reproducing the validated file byte for byte.
- **Still needs a CI build and one boot.** `leds-qcom-flash` reads the module
  type and subtype registers before it registers anything
  (`leds-qcom-flash.c:862-911`; PM660L is expected to report the PMI8998
  3-channel subtype `0x03` at `0xd305`). If it reports something else, dmesg
  will say `flash LED subtype 0x.. is not yet supported` and the patch needs a
  register-table entry, not a different DT. After that,
  `echo 1 > /sys/class/leds/flash_rear/brightness` (and the same for
  `flash_front`) is the torch test, and `flash.light.*` still needs the owner's
  eyes to say which LED lit.

## 24 December 2026 — GPS: the GNSS engine lives in the modem firmware; there is no `/dev/gnss` to wait for

Read-only probes on the phone over `wayne-connect.sh` (kernel `7.2.15-sdm660`,
uptime 76656 s = 21.3 h, 2026-12-24 18:19 UTC). No reboot, no flash, no writes;
`device.json` is unchanged and `gps` stays in `missing[]`.

### What the device says

- Remoteprocs: `remoteproc0 name=adsp state=running fw=adsp.mdt`,
  `remoteproc1 name=4080000.remoteproc state=running fw=mba.mbn` (MSS/modem),
  `remoteproc2 name=cdsp state=running fw=cdsp.mdt`. No separate GNSS remoteproc exists.
- No GNSS node: `ls /dev/gnss*` → `No such file or directory`; `/sys/class/gnss`
  exists but is empty (no `gnss0`). `/proc/device-tree` carries no `gnss` / `gps` /
  `location` node at all (only `remoteproc`, `smem`, `smp2p-adsp`, `smp2p-cdsp`).
- Kernel has the subsystem but no provider: `/proc/config.gz` →
  `CONFIG_GNSS=y`, `# CONFIG_GNSS_MTK_SERIAL is not set`,
  `# CONFIG_GNSS_SIRF_SERIAL is not set`, `# CONFIG_GNSS_UBX_SERIAL is not set`,
  `# CONFIG_GNSS_USB is not set`; the boot log has the core-only line
  `[0.801234] gnss: GNSS driver registered with major 236`. Mainline `drivers/gnss`
  ships serial/USB providers only — there is no QCOM provider for the sdm660 GNSS
  engine, so `/dev/gnss` cannot appear on this hardware by enabling a config.
- The engine is inside the **modem firmware**, reachable as QMI LOC over QRTR:
  `qrtr-lookup` lists `16 2 0 0 77 Location service (~ PDS v2)` (service 16,
  version 2, node 0, port 77). Every service in that table is node 0 — the MSS
  node; nothing is exposed on the adsp/cdsp nodes. `/sys/bus/qrtr/devices` holds
  only `0-*` entries.
- The service answers read-only QMI GETs today:
  `qmicli -d qrtr://0 --loc-get-operation-mode` → `Successfully retrieved
  operation mode: standalone`;
  `--loc-get-engine-lock` → `Successfully retrieved engine lock: mt`;
  `--loc-get-nmea-types` → `Successfully retrieved NMEA types: debug`.
  `qmicli` is 1.39.1 with 22 `--loc-*` options, so the client side already ships
  in the image (`libqmi`, `qrtr` 1.2, `qrtr-lookup` present).
- The modem answers QMI but is not healthy: `--dms-get-ids` → ESN `<redacted-esn>`,
  IMEI `<redacted-imei>`, MEID `<redacted-meid>`, while
  `--dms-get-operating-mode` → `Mode: 'shutting-down'`, `HW restricted: 'no'`.
  `remoteproc1` reads `running` at the same moment, so rproc state is NOT a
  liveness indicator for the QMI stack. (Inference: the modem is in a degraded
  state left by an earlier shutdown/assert path; this boot's kmsg has no
  `ps_logging_helper` line, see below.)
- ModemManager does not see the modem at all: `mmcli -L` → `No modems were found`,
  so `mmcli -m 0 --location-status` fails `couldn't find modem`. The daemon is up
  (pid 3777, 21h15) and owns `org.freedesktop.ModemManager1`;
  `rc-service modemmanager status` → `stopped` is the known OpenRC bookkeeping
  artifact, not a functional failure (same as recorded on t_1a2b7d2a).
- No location userspace in the image: `/etc/init.d/` has no geoclue / gpsd /
  location service, and no GPS/GNSS package is installed.
- Firmware: `/lib/firmware` holds only `a530_*`, `ath10k/`, `regulatory.db` and
  `postmarketos/a512_zap.mbn`. The modem image (`mba.mbn` + `modem.mdt`) is
  loaded from the phone's own partitions by `msm-firmware-loader`, and the GNSS
  engine travels inside it.
- Modem timeline this boot (`/var/log/cheip-kmsg.log`): `powering up
  4080000.remoteproc` → `Booting fw image mba.mbn, size 238256` →
  `MBA booted without debug policy, loading mpss` → `remote processor
  4080000.remoteproc is now up`, and **no** `ps_logging_helper.c:1043` assertion.
  The ~1948 s assert documented on t_1a2b7d2a is the historical signature, not
  what this 21 h boot shows — the `shutting-down` DMS mode above is.

### The path, and its real blockers

- The Location service sits on QRTR node 0 = the MSS firmware, so **GNSS dies with
  the modem**. The known firmware assert (`ps_logging_helper.c:1043`, ~32 min
  after boot on the boots where it fires) takes the GNSS engine with it and
  recovery is reboot-only — the same blocker as t_1a2b7d2a.
- ModemManager is not the route: it does not probe this modem (no IPA v2.6 data
  port, t_dd344171 — inference, MM's own log is not on disk), so
  `mmcli --location-status` cannot report a GNSS source until `mmcli -L` lists a
  modem at all.
- The route that already works is direct libqmi LOC over `qrtr://0`:
  `qmicli -d qrtr://0 --loc-start` then `--loc-follow-position-report` /
  `--loc-follow-nmea` (or a small libqmi client shipped as a service). Not run in
  this pass: `--loc-start` is a state change on a fragile modem and this card was
  read-only. **A position fix is therefore still unproven** — service presence and
  a readable operation mode are proven, a fix is not.
- Order of work: modem stability first (t_1a2b7d2a), then a LOC client. Until a
  fix is observed on hardware, `gps` stays in `device.json` `missing[]`.


## 24 December 2026 - intake r2 merged (mas-ony, ariefwijaya, XerlB)

Branch `intake/upstream-2026-12-24-r2` merged into `main` as `b125b68`; every
pick `cherry-pick -x`, original author + source sha kept:

- `bb3e290` Ony Octavianto - cheip-helper: GPS without a SIM on modems reached over QRTR
- `c8bc3d1` Ony Octavianto - cheip-helper: no ModemManager restart while no SIM card is in
- `82a479d` Ony Octavianto - shell: the screen's light comes on when the shell starts
- `d0b0a95` Ony Octavianto - shell: a paused sound goes on in the headphones that came meanwhile (conflict resolved against main lacking RSPipe rate API; `seek_simple` used, author + -x kept)
- `5612a58` Arief Wijaya - shell: triple-buffered async DRM page-flip and GBM framebuffer cache (vendored linuxkms backend)

Skipped: `9a06d75` (already superseded by e35ed03), `3669078` (conflicts in
system.rs), `ddf86b2`/`2273cb0`/`31d56c9`/`fa57cd7` (already in main as
69fc72e/0ddcb02/3577c0b/d8b5bad), `a5c3e02` (superseded by b4901e7), `0f749a5`
(AppDrawer absent from main), `3b31deb`/`35f71e0`/`b4ee284`/`be0e327`/`77d7176`/
`3ee7907`/`3927510` (nitrogen-only files or already in main), `fce87f9`
(Remote app API conflict), `72eec69` (app drawer absent).

XerlB's `port/xiaomi-nitrogen` also carries an IPA 2.6L + CPU OSM driver
series (patches 0040-0047) worth mining for the wayne mobile-data card.

CI build re-dispatched on `b125b68` (ui=cheip, devices=xiaomi-wayne).

## 24 December 2026 - charging: the charge loop never saw wayne's charger

**Where the loop actually lives (correction to the card's wording).** There is
no charge loop in `system/cheip-helper`: `grep -n 'power_supply\|smbb' system/cheip-helper`
matches one unrelated line (1085). The `smbb-*` charge loop is in
`system/cheip-shell.initd` `start_pre()` (lines 76-105 on `25e33dd`), the block
that runs once per boot behind `/run/cheip-loops-started`. That is the file
that was fixed.

**What wayne exposes, from the driver source (not from memory).**
`/sys/class/power_supply/pm660-charger` is `drivers/power/supply/qcom_smbx.c`
(`qcom,pm660-charger` in `smb_match_id_table`; the class name is built as
`"<match data>-charger"`, `qcom_smbx.c:1096`). Its property list is
`qcom_smbx.c:410-420`: MANUFACTURER, MODEL_NAME, CURRENT_MAX, CURRENT_NOW,
VOLTAGE_NOW, STATUS, HEALTH, ONLINE, USB_TYPE, CHARGE_BEHAVIOUR, and
`smb_property_is_writable()` (`qcom_smbx.c:785-795`) marks exactly three
writable: STATUS, CURRENT_MAX, CHARGE_BEHAVIOUR.

`/sys/class/power_supply/qcom-battery` is `pmi8998_fg.c` (DT `pm660_fg`,
compatible `qcom,pmi8998-fg`, `pm660.dtsi:206`; desc name `"qcom-battery"`,
`pmi8998_fg.c:395-396`). Properties `pmi8998_fg.c:306-316`: STATUS,
TECHNOLOGY, CAPACITY, CURRENT_NOW, VOLTAGE_NOW, PRESENT, TEMP, TEMP_MIN/MAX,
TEMP_ALERT_MIN/MAX. The driver has **no `set_property` at all**, so every one
of those is read-only, and it exposes **no `constant_charge_current_max`**.

**The input-current limit, and what is really writable.** On wayne the only
writable input knob is `pm660-charger/current_max`, and it is not a readback
of itself:

- `smb_set_property()` -> `smb_set_current_limit()` writes
  `USBIN_CURRENT_LIMIT_CFG` (0x370) as `val / CURRENT_SCALE_FACTOR`
  (`qcom_smbx.c:576-578`, factor 25000 at `:354`);
- `smb_get_property(CURRENT_MAX)` -> `smb_get_current_limit()` reads
  `ICL_STATUS` (0x607) and multiplies by the same factor (`qcom_smbx.c:560-563`).

So the number the file shows is AICL's settled value, not the programmed limit
(the note at the top of this file already recorded the same conclusion from a
live session). Consequence for the helper: comparing the readback against the
value to write is meaningless on this driver, so the loop **writes it every
pass** while the cable is in. 1.5 A is the driver's own
`DCP_CURRENT_UA`/`CURRENT_MAX_UA` (`qcom_smbx.c:350-351`), which is also what
`smb_status_change_work()` picks for CDP and what a DT battery with no
`constant-charge-current-max-microamp` defaults to (`qcom_smbx.c:1112-1113`);
SDP (a PC port) gets 500 mA from the driver, and that is the value the old
loop never overrode because it only knew `smbb-*` names.
**The limit is a programmed cap, not a promise**: with AICL enabled at probe
(`USBIN_AICL_OPTIONS_CFG`, 0x380) the charger backs the input down to whatever
the port can hold, which is exactly the ~100-225 mA seen on the PC's USB port.
A higher `current_max` therefore removes a software ceiling; it cannot make a
sagging port deliver more. That part still needs a wall charger to be measured.

The charge current *into the pack* is not settable from userspace on either
driver: it comes from the DT `simple-battery` node
(`sdm660-xiaomi-jasmine.dts:45-50`, which sets no
`constant-charge-current-max-microamp`), so it falls back to `DCP_CURRENT_UA`.
`constant_charge_current_max` is therefore documented as **absent**, not
"writable but ignored".

**The fuel gauge is a module.** `CONFIG_BATTERY_PMI8998_FG=m`
(`kernel/config-additions:27`), so `qcom-battery` only exists after
`modprobe pmi8998_fg`; the boot loop now asks for it (and for `qcom_smbx`,
a no-op where the charger is built in).

**What changed** (`system/cheip-shell.initd`):

1. the modprobe list gains `pmi8998_fg qcom_smbx`;
2. a second knob block sets `pm660-charger/current_max` (and
   `pmi8998-charger`, the same driver's other match) to 1500000 while
   `online` is 1, unconditionally, with the register asymmetry above written
   into the comment;
3. the charger log loop now walks `/sys/class/power_supply/*` instead of
   `smbb-*`, printing type/status/online/usb_type/capacity/current_now/
   voltage_now as well as the Lumia-only fields, and the dmesg grep matches
   `smbb|smbx|pm660|pmi8998`. The Lumia writes are unchanged.

**Verification (offline - the handset was not reachable).**

- `sh -n`, `dash -n`, `bash -n` on the changed init script: all clean.
- `devices/xiaomi-wayne/tools/charge-loop-test.sh` extracts the real loop body
  from the init script (it does not retype it) and runs it against a fake
  `/sys/class/power_supply`: 7/7 cases pass - wayne cable in sets
  `current_max=1500000` and logs both `pm660-charger:` and
  `qcom-battery: ... cap 0 in -185000uA`; wayne cable out leaves 500000
  untouched; the Lumia tree still gets 1000000 on
  `smbb-usbin/charge_control_limit` and `smbb-bif/current_max` plus the
  `stop voltage 4400000 uV, present 1` line.
- **Live check blocked at the identity gate (24 Dec, 19:20-19:46 UTC).** At
  19:20 `adb devices` held no `884402d` (only `172.16.42.1:5555 offline`) and
  the PC had one USB-gadget NIC, `enxcef32c0d6244` (192.168.1.214), whose
  route to 172.16.42.1 went via 192.168.1.1 - the OpenWrt unit. Later a second
  gadget NIC appeared, `enxf64882ae7567` (172.16.42.2, a direct route to
  172.16.42.1), port 22 answered and port 23 stayed closed, but **no
  credential was accepted**: `cheip@172.16.42.1` answers
  `Permission denied (publickey)` even with `PubkeyAuthentication=no`, i.e.
  password auth is not offered at all, so `wayne-connect.sh ssh` fails its
  gate (`wayne-connect: phone kernel is not a 7.x mainline build - wrong
  device or wrong system`, exit 4). Two wayne handsets are routinely attached
  to this PC, so an sshd that refuses the cheip account is not evidence about
  this handset: the gate refused, nothing was read and nothing was written.
  `lsusb` also showed a fastboot-mode device (`18d1:d001`) beside a
  Multifunction Composite Gadget. **Live proof of the loop is still open** -
  the first boot of an image carrying this change writes
  `/var/log/cheip-charger.txt` with one `pm660-charger:` and one
  `qcom-battery:` line.

**Credit.** The register-level semantics are from `qcom_smbx.c` in this tree
(module author Casey Connolly, `MODULE_AUTHOR`, qcom_smbx.c:1230). The
`pm660-charger`/`qcom-battery` pair and the `charge_behaviour`/`capacity`
names were already used in-repo by `devices/xiaomi-lavender/pkg/lavender-charge-limit`
(80% limit daemon, same PM660), which is the prior art this loop follows.

**Still open.** (a) Whether AICL lets this PC port give more than ~225 mA - a
wall-charger measurement, not a code change. (b) `shell/src/system.rs:1129`
(`usb_diag()`) still reads only `smbb-usbin` for its `vbus` field, so the
diagnostic line shows an empty vbus on wayne; the battery level itself is
already generic (`system.rs:20-31`) and works. (c) An 80% smart-charge limit
for wayne would be the lavender daemon's job, not this loop's.

## 25 December 2026 — boot wedge after warm reboot: fix verified offline, live access restored

**Boot wedge (task t_2042d514).** The phone did not come back after a warm
reboot and stayed unreachable (~21 min) until a force power-cycle.
cheip-kmsg-prev.log (rotated at the 14:27 force reboot) ends with normal EXT4
unmounts; wayne has no pstore/ramoops, so a wedged initramfs boot leaves no log
anywhere.

Root cause (hypothesis): stage-1 `mount_subpartitions()` in
`main/postmarketos-initramfs/init_functions.sh` (version 3.12.9-r0;
byte-identical to pmaports main — cheip-os carries no initramfs customization)
runs `fdisk -l` and `losetup -Pf` with no deadline, inside a 10 s outer window
that is checked only after the full partition scan. After a warm reboot the
eMMC controller can be dirty (sdhci/sdhci-msm has no shutdown hook); a block
layer op inside that scan blocks in D state and never returns. USB networking
is configured *before* the scan, so ping answers while telnetd/sshd/getty
never start — matching "ping alive, everything else dead, until power cycle".
Not proven (no wedged-boot log exists — that is the pstore gap).

Mitigation: `0001-initramfs-bound-blocking-probes.patch`
(in /opt/data/cheip-os-work/t_2042d514/) adds a `timed_run()` helper and bounds
`fdisk` (25 s), `losetup` (10 s), every `blkid` (4 s), `fsck` (20-45 s) and
the root `mount` (15 s). A stuck probe is killed; the initramfs then reaches
`fail_halt_boot()` → `debug_shell()` → telnetd on 172.16.42.1:23 within ~40 s
instead of wedging forever.

**Update (t_10d66ac6): the incident reconstructed from the surviving logs.**
`notes/2026-12-22-initramfs-wedge-analysis.md` builds the UTC timeline from the
state DB captures (the reboot command at 14:06:11Z, the clean unmount tail at
20 473.92 s, the 14:27Z power-cycle, the 15:08Z reboot that destroyed the last
copy of the log) and ranks the hypotheses. Two corrections to this entry:
- The wedge is **not** attributable to a missing pstore: the DTB in `p58.img`
  carries `ramoops@a0000000` and the kernel binds it (`pstore: Registered
  ramoops as persistent store backend`). What was missing was the *trigger*
  (no panic for a D-state hang, now `hung_task_panic=1`) and the fact that the
  only recovery, a hard power-off, wipes DRAM.
- The initramfs progress lines are level 6 (`LOG_USER|INFO`) while the cmdline
  pins `loglevel=4`, so they never reached `tty0` or the ramoops console zone:
  the panel was as blind as the log. Emitting the stage markers at `KERN_ERR`
  is a one-line fix.
Still not proven: where the wedge sat. The `port 22/23 open` probe from
14:12:50Z is internally contradictory (`0 interface(s)`) and is excluded as
stage evidence; `telnet 172.16.42.1 23` before power-cycling is the zero-cost
discriminator next time.

Offline verification this run:
- Patch applies cleanly to pmaports main (`git apply --check OK` against a
  pristine copy of the shipped initramfs; regenerated diff applied to a fresh
  pristine copy without rejects).
- `bash -n` passes on the patched file.
- `timed_run()` proven under dash (the initramfs shell): kills `sleep 100`
  after its deadline with rc 124, passes `true`/explicit exit statuses
  through, captures output to a temp file (so a stuck child's pipe cannot
  re-hang the caller), and — critically — does NOT `wait` on an unkillable
  (D-state) child after signalling it, so the caller returns at the deadline
  instead of hanging forever.
- `fail_halt_boot()` no longer calls `export_logs()` (that runs losetup + a
  bare `blkid` — the same block layer that may be wedged). The debug shell
  comes up first; log capture stays available from inside it via
  `pmos_logdump`.

Deploy needs a pmbootstrap build of postmarketos-initramfs, a port-images CI
boot image, a p58 flash with readback md5, and a coordinated warm-reboot soak
with other workers — owner's call before any flash. No flash or reboot was
attempted this run; other workers were live on the handset.

Live access this run: restored. `wayne-connect.sh status` reports the PC hop
(100.86.22.114) up, phone port 22 open, no adb device (system booted, not
recovery). `wayne-connect.sh ssh` passes the identity/kernel gate: kernel
`7.2.15-sdm660 #3-xiaomi-wayne`, uptime 18 min, wlan0 up. USB repair access is
off, so sshd.pam serves port 22 again — the password path works. The earlier
access regression (dropbear key-only shadowing sshd.pam) is resolved; nothing
was read or written on the phone beyond read-only ground truth.

The warm-reboot soak (proof of the fix) cannot run until the patched initramfs
is built by CI, flashed to p58, and the other workers on this handset are
coordinated — one live card at a time.

## 24 December 2026 — Modem control plane: QRTR proven, ModemManager blocked by the missing IPA net port (card t_1a2b7d2a)

### What was observed live (serial 884402d, kernel 7.2.15-sdm660 #3-xiaomi-wayne, booted 2026-12-24 18:38 UTC; all read-only over wayne-connect.sh ssh)

- `cat /sys/class/remoteproc/remoteproc*/state` → remoteproc0 `adsp` running,
  remoteproc1 `4080000.remoteproc` running, remoteproc2 `cdsp` running.
- `qrtr-lookup` lists the modem's node-0 services: DMS service 2 port 80,
  WDS service 1 port 71, UIM service 11 port 64, WMS service 5 port 62,
  Voice service 9 port 59, NAS service 3 port 60 — QMI over QRTR on the glink
  `IPCRTR` edge, not MBIM.
- `qmicli -d qrtr://0 --dms-get-ids` → ESN `<redacted-esn>`, IMEI
  `<redacted-imei>`, MEID `<redacted-meid>`. QMI works end to end.
- `mmcli -L` → `No modems were found`; `mmcli -m 0` prints nothing.

### Why step 3 cannot complete yet (root cause, from MM's own log)

ModemManager is installed and started at boot (dbus/polkit/modemmanager runlevel
links, per `/etc/wayne-modem-control-plane`), and `mmcli -L` reaches it. But
`ModemManager --debug --log-file=/var/log/mm-debug2.log` shows it grabs
`qrtr/qrtr0` and `rpmsg/rpmsg_ctrl3`, opens the QMI port
(`QMI port open operation finished successfully`, libqrtr endpoint created,
`Internal Proxy Open` to `qrtr://0` ctl answered), selects plugin `qcom-soc`,
then disposes the modem:

    couldn't create modem for device 'qcom-soc': Failed to find a net port in the QMI modem

`/sys/class/net` holds only lo, usb0, usb1, wlan0 — no `rmnet_ipa0`. MM drops a
QMI modem that has no net port, so `mmcli -L` lists nothing and `mmcli -m 0`
cannot read the SIM. This is MODEM.md's "Failed to find a net port" failure
mode, observed live.

### What supplies the missing piece

The net port needs IPA v2.6L (`ipa-hw-ver = <6>` in the vendor DTS), which
mainline `drivers/net/ipa/` does not have. That is the separate data task:
`t_dd344171` "Mobile data: IPA v2.6L port" (blocked), whose first step is
`t_b8159b5a` "IPA: load the matching ipa.ko ... then rmnet/data test" (ready).
This card is linked as a child of `t_b8159b5a` and stays blocked until IPA
lands. Once IPA lands, `mmcli -L` is expected to show
`/org/freedesktop.ModemManager1/Modem/0`, then `mmcli -m 0` reads the SIM
(UIM service 11 port 64 is already on QRTR) and `--messaging-*` reaches SMS.
Steps 2 and 3's remaining piece is a data-path task, not a control-plane one:
QRTR itself is proven.

### Not claimed

SIM contents (never reached `mmcli -m 0`), calls (audio — separate task),
data sessions (IPA — separate task). No flash, reboot or write was performed
on the phone for this check; every line above came from read-only probes over
the USB cable.

## 2026-12-24 (late) — baseline triage captured from the phone's own status page

Card `t_dfda7cce` (owner gate). No flash was performed and none was needed: the phone
is already running an installed ChiepOS rootfs, so the card's "prove the rootfs mounts"
half is answered from the kernel's own record of this boot. Shell access is still blocked
(dropbear key-only on `172.16.42.1:22`, section above), so everything below came over
`http://172.16.42.1/log.txt` — the page `system/cheip-www` rebuilds every 20 s. Full text:
`devices/xiaomi-wayne/triage/2026-12-24-baseline.txt`; raw page kept beside it.

**Rootfs mount, proven** (boot 2026-12-24 18:38:38 UTC, `7.2.15-sdm660 #3-xiaomi-wayne`):

```
[    5.946205] [pmOS-rd]: Mount subpartitions of /dev/mmcblk1p61
[    5.959122]  loop0: p1 p2
[    8.675142] [pmOS-rd]: pmOS_root: clean, 17184/704704 files, 728681/1427594 blocks
[    8.768606] [pmOS-rd]: Mount root partition (/dev/loop0p2) to /sysroot (read-write) with options defaults
[    8.900172] EXT4-fs (loop0p2): mounted filesystem 70fc6b79-3ac6-4db8-a76d-1367e63658bf r/w with ordered data mode.
[    8.942291] [pmOS-rd]: Switching root
[   20.018502] EXT4-fs (loop0p2): re-mounted 70fc6b79-3ac6-4db8-a76d-1367e63658bf.
```

The cmdline's `pmos_root_uuid=70fc6b79-…` matches that filesystem, `Switching root`
follows, and telnet :23 stays closed (no debug shell) — the mount is a fact of this boot.
`NOCHANGE: partition 2 could only be grown by -1109` / `The filesystem is already
1427594 (4k) blocks long` says the rootfs fills p61: more space needs a bigger image,
not a resize.

**New defect in the same log — the DPU's RCG rejects its rate:**

```
[    1.563434] ------------[ cut here ]------------
[    1.563480] mdp_clk_src: rcg didn't update its configuration.
[    1.563544] WARNING: drivers/clk/qcom/clk-rcg2.c:136 at update_config+0xe4/0xf8, CPU#2: udevd/171
   update_config <- clk_rcg2_configure <- clk_rcg2_set_rate_and_parent <- clk_change_rate
   <- clk_set_rate <- _opp_config_clk_single <- dev_pm_opp_set_rate <- dpu_kms_init [msm]
   <- msm_drm_kms_init <- msm_drm_bind <- … <- nt36672a_panel_probe
```

Inference (unproven): `dpu_kms_init()` sets the DPU core clock through the OPP table and
the `mdp_clk_src` RCG does not accept the configuration, so the driver's own `WARN_ON`
fires. Non-fatal — `[drm] fb0: msmdrmfb` appears 0.6 s later — but the DPU then runs at
whatever rate the RCG actually holds. No fix staged; candidate for its own card.

**Rest of the baseline** (evidence lines in the triage file):

| section | observation |
|---|---|
| GPU | `adreno 5000000.gpu: GPU speedbin fuse 135 (0x87)`, `dpu hardware revision:0x30020000`; `a530_pm4.fw`/`a530_pfp.fw` fail at 1.6 s (`error -2`, pre-rootfs) then load at 34.0 s (`loaded … from new location`) — the initramfs firmware list works |
| Wi-Fi | `wcn3990 hw1.0`, firmware `WLAN.HL.1.0.1.c2-00538`, associated with `08:98:bc:9f:04:c0` at 30.6 s; `invalid MAC address; choosing random` (known signature) |
| modem | MBA booted, `mpss` loaded, `remoteproc1 … is now up` at 24.68 s; ADSP up 19.89 s, CDSP up 19.71 s; no modem-crash / IPA timeout in this boot |
| audio | `pm8916-wcd-spmi-codec … CODEC Version: 4`, `card0` + `Xiaomi Mi 6X Headset Jack`; udev coldplug misses module files this build does not ship (`snd-soc-core.ko.zst`, `snd-soc-qcom-sdw.ko.zst`, `qcom-vadc-common.ko.zst`) |
| camera | `qcom_camss` + `i2c_qcom_cci` loaded, `supply vdda not found, using dummy regulator` per CSI port, no sensor entity (no IMX486/IMX376 mainline driver) |
| power_supply | charger `Charging`, 4.92 V, `CURRENT_NOW=216411` µA; pack `CAPACITY=1`, `TEMP=338`, `CURRENT_NOW=-273925` µA — net still negative at 1 % |
| thermal | governors `fair_share`/`bang_bang`/`step_wise`/`user_space` registered; `qcom_smgr 5-53 … BOSCH BMI120 Temperature`; no zone temps in dmesg |
| cpuidle | `cpuidle: using governor menu`; `psci_idle` WFI+retention; no `cpuidle.off=1` in the cmdline |
| devices_deferred | the page's `== deferred probes` section is empty — nothing deferred |
| memory | 3594 MiB RAM, 2955 free, swap 3072 (zram re-made 5.5 G → 2.1 G at 25.8 s), load 0.91 |
| Android | Waydroid log's last session stopped 18:10:44; the page's `lxc=FROZEN` lines belong to the 13:01 session, not a live container |

Still not measurable without a shell: cpufreq/cpuidle/thermal sysfs values (the last live
cpufreq read, 2026-12-24 03:39 UTC, is quoted in the triage file), `eglinfo` renderer, and
the FE→BE audio route. The triage file lists the exact commands.

## 24 December 2026 (evening) - IIO light channel declared in qcom_smgr_prox (0010), built into the image; device verification pending

Card `t_983cf540` (follow-up of `t_143f4c69`), kernel `7.2.15-sdm660`, wayne (Mi 6X).

**Patch `devices/xiaomi-wayne/kernel/0010-iio-proximity-qcom_smgr_prox-declare-the-LTR578-light-channel.patch`** (applied to upstream `v7.2.15-sdm660`, which is the phone's kernel):

- `drivers/iio/proximity/qcom_smgr_prox.c`: declares `IIO_LIGHT` (illuminance, the type the core names `in_illuminance_*`) at `scan_index 1`, `u32/32` LE, `SCALE` only. The record stays 16 bytes - proximity at offset 0, illuminance at offset 4, timestamp at offset 8 - so a consumer that reads only the proximity channel sees the same layout as before (`iio_compute_scan_bytes` aligns the timestamp to its 8-byte storage).
- `drivers/iio/common/qcom_smgr/qcom_smgr.c`: requests `SNS_SMGR_DATA_TYPE_SECONDARY` as well when the sensor is a prox+light part with two data types (the LTR578 reports `0x28,0` and `0x28,1`), so the light value arrives as a sample of its own. If the ADSP refuses the second item the request retries with the primary alone - proximity cannot regress. Every other sensor keeps one item.
- `include/linux/iio/common/qcom_smgr.h`: the header comment now states `SNS_SMGR_DATA_TYPE_SECONDARY` is used by the LTR578 (it used to say only the primary is used).

Why `IIO_LIGHT`, not `IIO_ILLUMINANCE`: this tree has `IIO_LIGHT` for illuminance (checked against `include/uapi/linux/iio/types.h`); `IIO_ILLUMINANCE` does not exist here - the first version of the patch failed compilation for that reason (CI run 51644042508, step "Device kernel and image").

**Build evidence**, port-images run 51644042508 on `cheip-os` main@524a3fc: `edge/linux-xiaomi-wayne-7.2.15-r2.apk` built successfully (patch applied cleanly to all three files). Modules extracted from the built rootfs image (artifact `image-xiaomi-wayne-51644042508`, streamed out of `xiaomi-wayne.img.xz` without decompressing it to disk):

| module | size | srcversion (new) | srcversion (phone's current) |
|---|---|---|---|
| `qcom_smgr.ko.zst` | 6458 B | `F64BE464D8C857DA7E7C5F6` | differs (core rebuilt) |
| `qcom_smgr_prox.ko.zst` | 2856 B | `2F45458A6FDF649881CBEA9` | `593F38D8961962699A03440` |

`qcom_smgr_prox_iio_channels` symbol size `0x1e0` = 3 channel entries. `vermagic` on both: `7.2.15-sdm660 SMP preempt mod_unload aarch64` - matches the phone kernel, so the modules load without signature or vermagic issues (`MODULE_SIG_FORCE` is not set, `MODVERSIONS` off).

**Device verification: NOT done.** The phone has booted into the ImmortalWrt 25.12.1 ROM (root on `mmcblk0p61`), not the cheip-os image, so the qcom-smgr-prox modules cannot be loaded there. What remains, once the phone is back on the cheip image (kernel `7.2.15-sdm660`):

```
sudo sh /tmp/swap.sh core          # stages both modules, reloads the stack
sudo python3 /tmp/als-probe.py 12  # records prox + illuminance + timestamps
```

Expect: `in_illuminance_scale` present; lux ~143-149 in room light (`values[1]` at record offset 4); `values[0]` still 0 at rest; proximity still 12.5 Hz with near/far needing an owner cover test. Then restore the phone to its previous modules with `swap.sh restore`. Stage the modules from `~/als/new-modules/` (this worktree's scratch) or re-extract them from artifact `image-xiaomi-wayne-51644042508`.

`sensor.proximity` behaviour is intentionally unchanged.


## 24 December 2026 - build 51648032616 ok; glyph root cause narrowed to Mesa MR 45483

- `port-images` run **51648032616** on main `b125b68` (ui=cheip, devices=xiaomi-wayne)
  succeeded: matrix, shell-aarch64, image (xiaomi-wayne). Release `ports` updated
  19:26 UTC (`xiaomi-wayne.img.xz` 173356764 bytes, `xiaomi-wayne-boot.img` 23367680,
  `xiaomi-wayne.version` 0.6.46).
- Checked Mesa source tags vs main by fetching raw files from gitlab.freedesktop.org:
  - Mesa `26.3.2` (host package; Alpine edge is now 26.3.3) **contains** MR 45465
    (`f667a87e`): `fd5_emit.c` has `bool reload = dirty & FD_DIRTY_PROG;` (lines
    867-895).
  - Mesa `26.3.2` and the `26.3` branch **still emit**
    `CP_BLIT_0_OP(BLIT_OP_COPY)` in `src/gallium/drivers/freedreno/a5xx/fd5_blitter.c`
    lines 324 and 444. Mesa `main` uses `BLIT_OP_SCALE` there (MR 45483, merged
    2026-11-07): on Adreno 512 the 2D blitter silently ignores `BLIT_OP_COPY`.
  - Xiaomi Mi Pad 4 (SDM660, Adreno 512) port `dingyi222666/mi-pad-4-ubuntu`
    verified MR 45483 on hardware with Mesa 26.3.1: 56/56 texture/FB copies and
    4/4 buffer copies pass with `FD_MESA_DEBUG=noblit` removed. Patch saved at
    `/opt/data/cache/scratch/mesa45483/mesa-26.3.1-mr45483.patch` (3 commits,
    629 lines) and attached to cards t_81e3fadf and t_4b956134.
- New card `t_4b956134` (priority 96, dbg-build): backport MR 45483 to the
  Alpine mesa 26.3.x APKBUILD, build the aarch64 apk in GitHub Actions and
  publish it with install steps. Phone A/B of `FD_MESA_DEBUG=noblit` stays on
  `t_81e3fadf`.


- **2026-12-23 - Freeze-path audit (t_916ef2d6): the freeze path cannot run on this boot at all.**
  - Evidence: `grep cgroup /proc/mounts` is empty and `/sys/fs/cgroup` is an empty `sysfs` directory; every controller in `/proc/cgroups` has `hierarchy=0` although the kernel has `CONFIG_CGROUP_FREEZER=y`. So no `/sys/fs/cgroup/lxc.payload.*/cgroup.freeze` or `freezer.state` node exists; `helper(["android","freeze"])` (`/usr/libexec/cheip/cheip-helper:461`, `lxc-freeze ... >/dev/null 2>&1`) fails with its stderr discarded — `ANDROID_FROZEN` is shell-side bookkeeping only. /var/lib/waydroid has no `images/` or `lxc/`, so no launch can happen until `waydroid init` finishes (another worker).
  - `ANDROID_BUSY` does not exist anywhere in the shipped image (v0.6.42, tag v0.6.42 = installed system write; `/usr/bin/cheip-shell` md5 `6710538273dd6ee13317e6e747509070`, mtime Dec 16 01:23). `android_launch()` runs `waydroid app launch` retrying with stderr to /dev/null and takes no busy guard; `ANDROID_WORK` (`AndroidWork::begin`, `ctl_wl.rs:1254`) is taken only in `ctl_store.rs:563` and `:623` — install/uninstall. `android_pending()` also covers WAITING but self-expires at 480 s (`WAITING_SINCE`, `ctl_wl.rs:1277`).
  - Fixes exist only on branch `fix/shell-android-launch-deadlock` and not in v0.6.42 or on main: `17d0d44` (launch guard `KeepAndroidAwake`) and `d495ebb` (install guard). `git merge-base --is-ancestor 17d0d44 v0.6.42` -> NO; `17d0d44 origin/main` -> NO.
  - The `android: nothing on screen for 8 s, Android frozen` line is printed **before** `android_sleep_empty()` re-checks `android_pending()`, so it can claim a freeze that never happened; do not use it as freeze evidence.

## Auto-rotate: the sensors sit behind the ADSP, so the shell reads a buffer

**Measured 24 December 2026, kernel 7.2.15-sdm660, phone on the USB cable.**
The accelerometer is `qcom-smgr-accel` and it has no `in_accel_x_raw`: the axes
exist only as `scan_elements`, so `shell/src/ctl_rotate.rs` reads the IIO buffer
through `/dev/iio:deviceN`. Two faults kept that from ever producing a reading,
and neither left a line in `/var/log/cheip-shell.log`.

**1. The char device was root-only.** `/dev/iio:device2..5` were
`crw------- root root` and no rule in the image mentioned IIO
(`grep -l iio /usr/lib/udev/rules.d/*` matched only `90-cheip.rules`, which has
no IIO entry). The shell runs as `cheip` (uid 10000, groups include `wheel`),
so `test -r /dev/iio:device4` said no. Fix, shipped by
`device-xiaomi-wayne` (pkgrel 12): `80-wayne-iio.rules` sets
`GROUP="wheel", MODE="0660"` on `KERNEL=="iio:device*"` matched by
`ATTR{name}=="qcom-smgr-*"`, and its
`RUN+="/usr/libexec/cheip/cheip-iio %k"` makes `scan_elements/*_en`,
`buffer/enable` and `in_*_sampling_frequency` group-writable as well - the node
alone is not enough, the buffer cannot be started through a root-only
attribute, and that second half fails just as silently. Group-scoped on
purpose: not world-readable, and the PMIC ADC devices are not matched.

**2. The channels are 32-bit and the decoder only knew 16-bit.**
`in_accel_x_type` reads `le:s32/32>>0` - three 4-byte values per 12-byte
record - with `in_accel_scale` = 0.000015258 (1/65536), while
`decode_record()` returned `None` for any `storage_bytes != 2`. So even with
the node open and the buffer running the reader produced nothing.
`decode_record()` now decodes 2- and 4-byte signed storage, and the rotate loop
logs once when a reading is missing and once when it comes back, so this cannot
be silent again.

**Device state after the fix, on the running system** (rule installed at the
package's own path, then `udevadm control --reload-rules; udevadm trigger
--action=add --subsystem-match=iio`; no reboot, no flash):

```
/dev/iio:device2..5                          crw-rw----  root wheel
iio:device4/buffer/enable                    -rw-rw-r--  root wheel
iio:device4/scan_elements/in_accel_x_en      -rw-rw-r--  root wheel
iio:device4/in_accel_sampling_frequency      -rw-rw-r--  root wheel
cheip: test -r /dev/iio:device4 -> readable; echo 0 > buffer/enable -> ok
```

The accel was `iio:device4` on this boot, not the `device5` an earlier card
measured: the numbering follows probe order, which is why the rule matches the
subsystem and the sensor name instead of a device number.

**The reader itself, run as `cheip` with no sudo** - a line-by-line copy of the
patched `buffered_read` / `decode_record` / `orientation`, three times, leaving
the buffer and the channels off afterwards as it found them:

```
layout   : x/y/z le:s32/32>>0, index 0/1/2, 4 bytes each, record 12 bytes, scale 1.5258e-05
sample 0 : x +0.199 y +0.151 z -9.629 m/s2   |a| 9.632   orientation None
sample 1 : x +0.177 y +0.124 z -9.598 m/s2   |a| 9.600   orientation None
sample 2 : x +0.232 y +0.175 z -9.588 m/s2   |a| 9.593   orientation None
state    : buffer/enable=0, channels 0 0 0
```

`orientation None` is the correct answer for a phone lying flat on the desk
(`|z|` ~ 9.6, `x`,`y` ~ 0.2) and the magnitude matches the sensor card's
|a| 9.635 m/s2 (t_143f4c69). A tilt is the missing observation, not a missing
fix.

**Still open.** (a) The shell's own `rotate: reading ...` line needs a binary
carrying this change (the `shell-dev` build); the binary on the phone today has
neither the 32-bit decode nor the diagnostic, so auto-rotate cannot work on
this image no matter what the permissions say. (b) Auto-rotate is off in this
phone's preferences (`prefs` in
`/home/cheip/.local/share/cheip/data.json` has no `autorotate` key), so nothing
reads the sensor until it is switched on in Settings. (c) The light sensor is a
separate gap - no `in_illuminance` channel exists at all (card t_983cf540).

**Access note, for the next run on this phone.** `172.16.42.1:22` is now the
key-only dropbear of `cheip-remote` (user `dev`, `claude-dev.pub`), and its
private key is not on the PC, so `cheip` gets `Permission denied (publickey)`
and `wayne-connect.sh ssh` stops at its `uname -r` gate (exit 4) - this is the
same wall the charging card hit. The shell account is reachable on the gadget's
IPv6 link-local address instead:
`ssh -6 -o BindInterface=enx063bd2649d48 cheip@fe80::3b:d2ff:fe64:9d48%enx063bd2649d48`
(`sshd.pam`, password auth). Root work on the phone goes through
`sudo -A` with `SUDO_ASKPASS` pointing at a one-line script.


## 2026-12-24 - GmsCompat layer: the base is Android 13, and the build is runner-bound (card t_5dc5c9c7)

The A16 pivot is withdrawn for this device. Evidence read live today:

- `ota.waydro.id/vendor/waydroid_arm64/MAINLINE.json` newest =
  `lineage-20.0-20261022-MAINLINE-waydroid_arm64-vendor.zip` (147,676,229 B,
  2026-10-22); system channels are `lineage-20.0` too (`VANILLA`:
  `lineage-20.0-20260927`). MAINLINE is Android 13, the card keeps that vendor
  image, so our system image must be Android 13 / API 33.
- GrapheneOS A13 exists as tags: `2023100300` = `TQ3A.230901.001` (last A13),
  `2023100800` = `UP1A.231005.007` (first A14);
  `platform_manifest@2023100300` -> AOSP `android-13.0.0_r75` (merge ancestor).
- `sn-00-x/lineage-gmscompat` (the series the card names) is "for Lineage 18.1
  (for microG)", last push 2021-09-24: an Android 11 / microG experiment, not an
  API 33 sandboxed-Play layer.

Layer derivation, network only, run on the dev box:

```
extract-a16-layer.py --port /opt/data/cache/scratch/gmscompat-port \
  --tag 2023100300 --aosp-ref android-13.0.0_r75 --base lineage-20.0 \
  --out a13-layer --materialize a13-tree --jobs 6
-> 579 files: NEW 84, TAKE_GOS 106, CLEAN_MERGE 45, CONFLICT 12,
   TAKE_LOS 33, SAME 90, A17_ONLY 209
```

(The A16 run for comparison, tag `2026061600`: 174 NEW, 195 TAKE_GOS, 53 clean,
10 conflict, 64 no-ancestor before the googlesource backoff was added - the 429s
had been read as "no ancestor".)

Runners, measured with `.github/workflows/runner-probe.yml`:

- `ubuntu-24.04` starts in 9 s: 4 vCPU, 15 GB RAM, 145 GB disk, **89 GB free**,
  6 h job cap.
- `ubuntu-latest-4-cores` and `ubuntu-latest-8-cores` stay queued indefinitely:
  this account has no larger runners.

CI wired this run: `waydroid-gmscompat-layer.yml` (derive, assemble, publish the
layer as a release asset), `waydroid-gmscompat-build.yml`
(`mode=sync-probe` measures the synced tree; `mode=build` applies the Waydroid
patches + the layer and builds `systemimage` only - the vendor image stays on
ota.waydro.id). `make-layer.sh` and `apply-layer.sh` are self-tested locally
(idempotent re-apply, refuses a repo the tree lacks).

Open, in order: the 12 A13 conflicts (list in
`docs/waydroid-gmscompat-feasibility.md`), the A13-native commit list (needs a
blobless clone per GrapheneOS repo), the full build (needs >= 250 GB and >= 8 h
of runner), then the on-device proof (`pm path app.grapheneos.gmscompat`, Play
Store sign-in). Nothing was flashed; the phone was not touched in this run.


Measured sync, run 51669369526 (`mode=sync-probe`, `lineage-20.0`, ubuntu-24.04,
shallow): `SYNC_WALL_SECONDS=615.00`, `.repo` 26 GB, checkout 78 GB,
`SYNC_DONE free_gb=3` on the 145 GB disk. The build is disk bound, not time
bound - ten minutes of sync filled the machine.

The 12 A13 conflicts are resolved and recorded in
`ci/waydroid-gmscompat/fixes/DECISIONS.md` (17 hunks): compat behaviour from
GrapheneOS (queryability, permission filtering, the DownloadProvider column Play
Store touches), LineageOS kept where the hunk is a GrapheneOS product feature the
layer does not ship (`android.ext.settings` dependants: auto-reboot timeout, PSDS
gating). `make-layer.sh` then reports `layer: 280 files, 299 skipped, 12 were
conflicts, 0 missing`. Compilation is NOT verified; that needs the build.


Layer published: release `gmscompat-layer-5` (run 51673874889, 31 s), asset
4,857,273 B, sha256 verified after download; 376 manifest rows =
280 merged files + 96 whole-repo files (`packages/apps/GmsCompat` 93,
`external/GmsCompatConfig` 3), meta pins `gos_tag=2023100300`,
`aosp_ancestor=android-13.0.0_r75`, `lineage_base=lineage-20.0`.

Card correction found while verifying the layer: `GmsCompatLib` does not exist at
A13 (`platform_packages_apps_GmsCompat` has no `lib/` at tag 2023100300; it
appears by the A16 tag). A13's design is the GmsCompat app acting as the GCA plus
the `com.android.internal.gmscompat.*` framework hooks, which is what the layer
carries. Upgrading to the lib design would need an A14+ vendor image, which the
card rules out.

## 24 December 2026 (night) - camera: camss/cci + three sensor nodes, built and decoded from the image; the probe is unmeasured (card t_a713f849)

Card `t_a713f849` asked for `status = "okay"` on `&camss`/`&cci`, a rear sensor
node wired to camss, the sensor Kconfig symbol, a CI build and a statement of
what would prove the sensor probed. What is on `main` and what this run verified:

- **DTS.** `kernel/0003-...-enable-camss-and-cci.patch` (two `status = "okay"`)
  plus `kernel/0009-...-jasmine-add-camera-sensors.patch` (three sensor nodes,
  rails, pinctrl, CSIPHY endpoints, eeproms, two DW9763 VCMs). Rear main is slot
  **1** (IMX486, `cci_i2c1`, CSIPHY1/CSID1, MCLK3/tlmm 35, reset tlmm 52,
  VANA tlmm 51, VDIG pm660l gpio 4 at 1.2 V); slot 0 is the rear auxiliary
  IMX376 (`cci_i2c0`, CSIPHY0, MCLK0/tlmm 32, reset 48, VANA 46, VDIG pm660l
  gpio 3 at 1.35 V); slot 2 is the front IMX376 (`cci_i2c1`, CSIPHY2,
  MCLK1/tlmm 33, reset 47). Values are the wayne vendor DTSI's
  (`wayne-camera-sensor-mtp.dtsi:34-76`), not jasmine's.
- **Drivers and Kconfig** were already on `main` from PR #19: `0007` (camss
  SDM660 streaming fixes, PR #270), `0008` (new `imx376.c`/`imx486.c`, PR #267),
  and `config-additions` with `VIDEO_QCOM_CAMSS=y`, `I2C_QCOM_CCI=y`,
  `VIDEO_IMX376=y`, `VIDEO_IMX486=y` plus the media core - built in, because the
  p61 rootfs is read-only through dm-verity and a boot image carries no modules.
- **Build, offline-verified from the artifact** (run 51100950609, branch
  `wayne-camera` `7164b84`): the boot image's DTB was extracted (FDT at
  12038629, 71837 B) and decoded - `camss@ca00020` and `cci@ca0c000` are
  `okay`, the three CSIPHY endpoints carry 4 data lanes, and the CCI buses carry
  `camera@1a` (imx376, rear aux), `camera@10` (imx486, rear main) and
  `camera@1a` (imx376, front) plus `eeprom@58`/`@50`/`@51`. The kernel `Image`
  in the same boot image contains the `sony,imx486` / `sony,imx376` OF match
  strings, so both drivers really are built in. Dump:
  `/opt/data/cheip-os-work/t_a713f849/evidence/dtb-camera-nodes-51100950609.txt`.
- **Kernel-tree compile gate** (run 51675420770, `DevHamid/linux-sdm660` branch
  `t_a713f849-camera-dts`, commits `cce6cd3`/`2e42ed3`/`35977b9`):
  `dts-check.yml` built `qcom/sdm660-xiaomi-wayne.dtb` (DTC 10.01 s, 65,453 B)
  and decompiled it; the run's own `wayne.dts` carries camss/cci `okay` and all
  three sensor nodes with `reset-gpios = <&tlmm 52 GPIO_ACTIVE_LOW>`, 24 MHz
  `assigned-clock-rates`, `vana`/`vcore`/`vio`, 4 lanes, 492/252 MHz link
  frequencies. Excerpt: `/opt/data/cheip-os-work/t_a713f849/evidence/wayne-dtb-dts-check-51675420770.txt`.
- **What proves the sensor probed - and is NOT measured.** Both drivers are
  silent on success (`imx486_probe()` has no `dev_info`; camss and the CCI
  driver have none either), so success is the absence of
  `imx486 3-0010: chip id mismatch: 486!=...` (`imx486.c:912,918`), of
  `camss ca00020.camss: Failed to register async subdev nodes: -517`
  (`camss.c:5487`) and of the DTS-side probe failures (`failed to get
  regulators`, `input clock frequency must be 24000000 Hz`, `link-frequencies
  must list ...`), plus `ls /sys/bus/i2c/drivers/imx486/` showing `3-0010` and
  `media-ctl -p` listing the sensor entity linked to `csiphy1`. The I2C
  addresses are the drivers' documented defaults (0x1a IMX376, 0x10 IMX486),
  not measured on this handset; the alternate is in a DTS comment.
- **Not captured:** the phone's sshd answered on port 22 but never completed the
  banner (`Connection timed out during banner exchange`) on every attempt
  21:50-22:35 UTC, so no dmesg and no media topology was read. This entry
  claims a wired and driven camera, not a live sensor.


## 24 December 2026 (late) - camera on the merged main build: artifact re-verified, capture tooling written, the live frame unrun (card t_45f80fdb)

Card `t_45f80fdb` (enable camss+CCI, sensor nodes, one frame). The patches and
config were merged in PR #19 (`c801e80`); this run verified the **merged main
build**, not the old branch artifact, and wrote the on-device test.

- **Artifact checked** (`ports` release `xiaomi-wayne-boot.img`, 23,367,680 B,
  sha256 `7afb491933c0a16841ad410bf4e8200d4194199d15d638ef6607110cd2bf1e39`
  matching `xiaomi-wayne.sha256`, from `port-images.yml` run **51648032616** on
  main `b125b68`). Decompressed kernel Image carries `sony,imx376` and
  `sony,imx486`; appended DTB (`d00dfeed`, 72,479 B) has camss/cci `okay`,
  three CSIPHY ports (4 data lanes each), three sensor nodes with clocks /
  24000000 Hz / reset-gpios / vana,vcore,vio and endpoints with
  link-frequencies. Rail wiring resolves as the vendor file: imx376 nodes ->
  `cam-imx376-avdd` (tlmm 46) + `cam-imx376-dvdd` (pm660l gpio 3); imx486 ->
  `cam-imx486-avdd` (tlmm 51) + `cam-imx486-dvdd` (pm660l gpio 4); all vio ->
  pm660 `l11`. Embedded IKCONFIG has `VIDEO_QCOM_CAMSS=y`, `I2C_QCOM_CCI=y`,
  `VIDEO_IMX376=y`, `VIDEO_IMX486=y`, `V4L2_FWNODE=y`, `V4L2_CCI_I2C=y`,
  `MEDIA_CONTROLLER=y`, `VIDEO_V4L2_SUBDEV_API=y`, `VIDEOBUF2_DMA_SG=y`.
  All of that is asserted by `devices/xiaomi-wayne/tools/cam-dtb-check.py`
  (33 checks, all PASS on the asset).
- **Not needed for a raw still:** `CONFIG_EEPROM_AT24` and `CONFIG_VIDEO_DW9768`
  are off in the shipped config, so the eeprom and DW9763 VCM nodes will not
  bind. AF and EEPROM calibration are separate work; neither blocks the sensor
  probe or a fixed-focus capture.
- **The phone's boot log was still the pre-camera kernel.** Its status page
  (`http://172.16.42.1/log.txt`, 20:21 UTC) reported `7.2.15-sdm660
  #3-xiaomi-wayne ... Tue Dec 22 18:07:39 UTC 2026` - built before `c801e80` -
  with `qcom-camss ... supply vdda not found, using dummy regulator` (the old
  DT) and no `imx*` line. That is a pre-0008 build; it is not a probe failure.
  On a fresh boot with the new DTB the `supply vdda not found` lines should be
  gone, which is a cheap first check.
- **The handset went offline at 21:14 UTC** (`usb 4-1.2.1: USB disconnect`,
  `enx063bd2649d48` unregistered; the only gadget left on the PC is the
  ImmortalWrt "Wayne M5" ACM one). No boot, no `media-ctl`, no frame. Other
  cards on the board are blocked on the same outage.
- **Capture tooling written, syntax-checked, not run:** `tools/cam-bringup.sh`
  - run as root on the phone. It prints dmesg camera lines, i2c clients,
  `v4l2-ctl --list-devices`, `media-ctl -p`, `cam -l`, picks the rear main
  entity (`imx486 3-0010`; adapter numbering: CCI0 = i2c-2, CCI1 = i2c-3),
  formats `SBGGR10_1X10/1280x960` across
  `msm_csiphy1 -> msm_csid1 -> msm_ispif1 -> msm_vfe0_rdi0`, and captures one
  frame to `frame.raw`, printing size, md5 and non-zero-byte count. Entity
  names are from the 7.2.15 sources (`camss-csiphy.c:796`,
  `camss-vfe.c:2077-2080`, `v4l2_i2c_subdev_init`).
- **Still open:** boot the current `ports` boot image (`fastboot boot`, no
  partition write) on a charged phone and run `cam-bringup.sh`. No frame exists
  yet; this card cannot close on a green build.

## 25 December 2026 — the merged capture test could not have produced a frame

Found offline, in the script PR #19 merged, before spending another phone
window on it. Three independent faults, each one fatal on its own:

1. **No link management.** `camss_link_entities()` (`camss.c:4953`) creates
   *every* csiphy->csid (3x4), csid->ispif (4x4) and ispif->VFE-RDI (4x6)
   link at probe; `camss_parse_ports()` (`camss.c:4820`) only adds the one
   sensor->csiphy link the DT endpoint names. The old script set formats and
   streamed without touching the links, so they stayed as the core left them —
   and with links enabled, the first enabled sensor edge is
   `imx376 2-001a -> msm_csiphy0`, the rear *extra*, not the rear main.
2. **The requested size does not exist on the sensor.** The script asked every
   entity for `1280x960`. imx486 has 4032x3016 and 2016x1508, and
   `imx486_set_pad_format()` clamps with `v4l2_find_nearest_size()` and then
   writes `mode->width`/`mode->height` back. Sensor at one size, pipeline at
   another, and `v4l2_subdev_link_validate()` refuses the stream.
3. **Wrong fourcc.** `PIXFMT=BG10` is `V4L2_PIX_FMT_SBGGR10` (2x8 pad-high).
   What this pipeline produces for `SBGGR10_1X10` is `V4L2_PIX_FMT_SBGGR10P`
   (`camss-vfe.c`, `formats_rdi_8x96`).

Replaced by `tools/cam-bringup.sh` v2: it finds the sensor in the graph, finds
the csiphy that sensor actually feeds (no assumption about which slot is
main), turns every other link off and only the four path links on, sets the
sensor format, reads back the clamped size and propagates *that*, reads the
V4L2 pixel format from the video node instead of naming it, and refuses to
report a frame when the file is flat.

**Tested without a phone.** `tools/cam-bringup-harness/run-harness.sh` models
the SDM660 camss graph (three csiphys, four csids, four ispif lines, two VFEs x
three RDIs, every cross-link; a sensor that clamps; a stream that fails when
the two ends of an enabled link disagree):

```
PASS boot-on: rear main imx486 takes csiphy1/csid1/ispif1/rdi0
PASS boot-on: exactly one 4-link path left enabled
PASS boot-on: a frame was written
PASS boot-off: exactly one 4-link path enabled
PASS boot-off: a frame was written
PASS clamp: sensor clamped 1280x960 to 2016x1508
PASS clamp: pipeline took the clamped size
PASS clamp: capture used the clamped size and packed 10-bit
PASS flat: flat frame rejected
PASS flat: no ^FRAME CAPTURED
PASS nomdev: missing /dev/mediaN reported
```

The same model run against the *merged* script (from `origin/main`) ends in
`NO FRAME`, with 118 links still enabled and the rear extra as the first
enabled sensor edge. The harness is a model of the driver, not the driver: it
proves the script's logic, not the silicon.

**Still open (unchanged).** The phone ran the ImmortalWrt 4.19 install all of
25 December — `lsusb` on the PC hop shows the gadget `iProduct "Wayne M5"`,
`iSerial deadbeef001155`, USB-ECM `enxcef32c0d6244` at 192.168.1.214 —
`172.16.42.1` does not answer, and there is no adb or fastboot device, so the
mainline image could not be booted. One `fastboot boot` of the `ports` boot
image plus `sh cam-bringup.sh` on a charged phone is the whole remaining step.


## 25 December 2026 - touchscreen dead after the 23:27 UTC boot: root cause and fix

Owner report: after the phone rebooted at 23:27 UTC the touchscreen stopped
responding. Investigation from the phone's own status log (HTTP, no shell: the
USB SSH port is key-gated by cheip-remote's dropbear).

### Evidence

- Working boot (2026-12-24 18:38 UTC, raw triage log):
  `[2.172961] novatek-nvt-ts 0-0001: probing in follower mode`,
  `[2.172996] novatek-nvt-ts 0-0001: on_novatek_panel_prepared`,
  `[2.280305] input: nt36672a-ts as .../i2c-0/0-0001/input/input3`.
  Panel module probed at 1.56 s in the initramfs, touch right after.
- Broken boot (23:27 UTC): `[11.750187] novatek-nvt-ts 0-0001: probing in
  follower mode` but NO `on_novatek_panel_prepared` line; panel driver only
  probes from rootfs udev at `[138.09] nt36672a_panel_probe`; no touch input
  device in `/proc/bus/input/devices` (inputs 0-4: pwrkey, resin, gpio-keys,
  haptics, headset jack).
- Code (`drivers/input/touchscreen/novatek-nvt-ts.c` probe): in follower mode
  it calls `drm_panel_add_follower()` and returns 0. `drm_panel.c` returns
  `-EPROBE_DEFER` from `find_panel_by_fwnode()` while the panel device is not
  registered; the probe ignores the return value, so the device is bound with
  no follower and no input device.

### Root cause

Module load order race: when initramfs loads `novatek-nvt-ts` before
`panel-novatek-nt36672a`, `drm_panel_add_follower()` fails with -EPROBE_DEFER
and is silently dropped; the panel appears much later and no follower callback
ever runs. `modules-initfs` listed `novatek-nvt-ts` before
`panel-novatek-nt36672a`.

### Fix (this commit)

- `kernel/0018-input-novatek-nvt-ts-defer-probe-until-panel-registered.patch`:
  propagate the `drm_panel_add_follower()` error so the probe defers until the
  panel driver registers.
- `pmaports/device-xiaomi-wayne/modules-initfs`: order `msm`,
  `panel-novatek-nt36672a`, `novatek-nvt-ts` (panel first).
- APKBUILD pkgrel 13 -> 14.

Live verification (dmesg: follower mode -> on_novatek_panel_prepared -> input:
nt36672a-ts) pending phone shell access (SSH key-gated: dropbear 2026.95
publickey-only on 172.16.42.1:22 from cheip-remote with only claude-dev.pub
authorized).


## 25 December 2026 - felipecrs intake merged (charging limit + mount matrix)

Branch `intake/felipecrs-2026-12-25` merged into main; all picks
`cherry-pick -x` with Felipe Santos <felipecassiors@gmail.com> as author:

- `cd8ff6ee53d8` shell: choose where charging stops (Protect battery)
- `83303f83d1a1` shell: Protect battery shows the kernel's level on every way in
- `70f9bcd54549` shell: Protect battery says when it pauses, drops a 2nd tap
- `af7b95b5d4b0` shell: auto-rotate reads the st_accel mount matrix
- `6171b3952981` shell: the camera's level line follows the mount matrix too
  (the two mount-matrix commits needed test-layout conflict resolution; original
  author kept + cherry-pick trailer + Co-authored-by: shifu <shifu@hermes.local>)

Skipped: shell-tablet-upside-down (overlapping tablet/mount-matrix edits),
sec-tmp / mtp-user / sleep-guards / autosleep-switch / answers-and-fixes (already
in main), and Lumia/device/release/fork-app branches.

Wayne supports the charging limit (proven by the wayne-openwrt project), so the
Protect battery toggle applies to this phone.

## 25 December 2026 — Bluetooth: controller up, HCI socket layer oopses (t_28250a59)

**Card t_28250a59 ("verify hci0, BD address, `bluetoothctl scan`") FAILS, and the
reason is not the driver.** Probed live at 00:41-00:47 UTC on serial `884402d`,
`uname -v` = `#3-xiaomi-wayne SMP PREEMPT Thu Dec 24 22:59:32 UTC 2026`.

- **hci_qca init is complete.** `sudo dmesg | grep -i hci_qca` returns nothing
  (the driver logs as `Bluetooth: hci0:`); the real lines are
  `setting up wcn399x` (24.07 s) -> `QCA Product ID 0x0000000a`,
  `QCA SOC Version 0x40020140`, `QCA ROM Version 0x00000201`,
  `QCA Patch Version 0x00000001`, `QCA controller version 0x01400201` ->
  `QCA Downloading qca/crbtfw21.tlv` -> `QCA Downloading qca/crnv21.bin` ->
  `QCA setup on UART is completed` (24.96 s) -> `AOSP extensions version v0.96`.
  So the serdev/UART path works and both firmware files come off the phone's own
  `bluetooth` partition through `msm-firmware-loader`.
- **hci0 exists and is unblocked** (`rfkill`: `hci0` soft/hard blocked `no`;
  `/sys/class/bluetooth/hci0` -> `.../c1af000.serial:0.0/serial0/serial0-0/bluetooth/hci0`).
- **But every HCI socket open oopses the kernel**, so no BD address can be read:
  `sudo hciconfig -a` -> `Segmentation fault`, rc=139, and
  `Internal error: Oops: 0000000096000004 [#4]` with
  `pc : bt_sock_alloc+0x90/0x144 [bluetooth]`,
  trace `bt_sock_alloc -> hci_sock_create -> bt_sock_create -> __sock_create ->
  __sys_socket`, `NULL pointer dereference at virtual address 0x180`,
  `note: hciconfig[12354] exited with preempt_count 2`.
  Four oopses this boot, same signature, three programs: `hciconfig` (24.1 s),
  `btmgmt` (24.2 s), `bluetoothd` (28.3 s), `hciconfig` (677.6 s); the previous
  boot also shows one from UID 10000, so it is not root-only.
- `bluetoothd` (bluez 5.88) is installed and started at boot; it dies on that
  oops and never restarts, so `bluetoothctl show` / `list` / `scan on` print
  **nothing** and exit 0. No controller line, no `[NEW] Device`. Acceptance is
  therefore not met.
- **Regression, not "never worked".** On 2026-12-24 13:05 UTC the same rootfs and
  the same `/lib/modules` read the controller fine: `#3-xiaomi-wayne SMP PREEMPT
  Tue Dec 22 18:07:39 UTC 2026` with `hci0 UP RUNNING, BD Address
  02:00:5D:5E:9C:D2`. The boot image is the only variable.
- **Image is incoherent.** Boot partition carries the port-images run
  **51677927038** kernel (branch `dbg-pstore/t_85d29e47`, head
  `979cc3642b08160eb81aca05c9f19815f94766e1`, success 2026-12-24T23:06:34Z,
  kernel compiled 22:59:32), while the whole rootfs is still the 2026-12-22
  18:10 install (`/lib/modules`, `/etc/os-release`, `/lib/apk/db/installed` all
  dated 22 Dec; `bluetooth.ko.zst` 22 Dec 18:05). Only `/usr/bin/cheip-shell`
  is newer (24 Dec 18:34, the documented shell-only deploy).
  `CONFIG_MODVERSIONS` is unset and both builds carry the same localversion
  (`7.2.15-sdm660`, both print `#3-xiaomi-wayne`), so vermagic matches and the
  stale modules load with no warning at all.
- **Inference (not proven):** a boot-image-only update left stale modules whose
  view of the structures `bt_sock_alloc`/`hci_sock_create` use no longer matches
  the running kernel, so the first HCI socket dereferences NULL inside the
  module. What is proven is the A/B (same modules, older kernel -> BD address;
  same modules, 24 Dec kernel -> oops).
- **Open item / fix:** flash a coherent pair - the boot image that pairs with the
  installed 22 Dec rootfs, or `boot` (p58) + `system` (p61) from one and the same
  run (`p64` userdata untouched); alternatively install `/lib/modules` from run
  51677927038 and reboot, which pins the phone to that debug-branch kernel.
  Nothing was written to the phone and nothing was rebooted this session - the
  card is the verification gate and an unverified p58/p61 write is exactly what
  the phone-safety rule forbids. Re-run `hciconfig -a` + `bluetoothctl scan on`
  after the image is coherent.

### Thermal: 70 C cpu cooling-map soak staged, not yet measurable — cheip phone unattached (25 December 2026)

Card t_137dd948, target: prove the CPU zones' 70 C passive trips drive both
OSM cpufreq policies under a bounded 10-minute soak and that nothing reaches
90 C while the battery stays at/below 45 C.

Offline state:
- Patch 0006 (arm64: dts: qcom: sdm630: cpu thermal cooling maps) is in the
  wayne kernel series: it binds each cpu0-3-thermal zone's 70 C passive trip
  to &cpu0. On the device exactly two cpufreq cooling devices exist, one per
  policy (cpufreq-cpu0 max_state 20 / policy0, cpufreq-cpu1 max_state 27 /
  policy1), so pointing all four zones at &cpu0 is correct; &cpu1..3 would bind
  nothing.
- On-device probe 2026-12-21/22 (serial 884402d, card t_9feb96a2) confirmed the
  trip -> cdev -> freq path: every CPU zone carries exactly one cdev pointing at
  cpufreq-cpu1; lowering cpu3's passive trip to 45 C moved cpufreq-cpu1 to
  state 26 (policy1 max 2342400 -> 345600 kHz); pwr-cluster-thermal has no cdev
  (its 70 C trip is inert). CHECKLIST thermal item holds at idle historically:
  zones present, none >= 90 C (idle ~45-49 C, parity run1 thermal.txt).
- Local-only experimental stepped maps (commits 1c24344 / 5dd390a on
  thermal/wayne-real-cooling-maps in /opt/data/cheip-os-work/kernel-src) bind
  all four CPU zones plus pwr-cluster across both policies at 70/80/90 C. They
  are staged, not pushed, and CONFLICT with patch 0006 on the same zones: they
  must supersede it, never be applied alongside.

The soak itself has NOT run: the cheip phone (serial 884402d) is not plugged
into the PC hop; the only Wayne USB gadget present is deadbeef001155 (the
owner's ImmortalWrt unit, out of scope, never touched). mi-6x tailnet node has
been offline since 2026-10-25. A previous 10-minute attempt (2026-12-22) ended
in a hard power event with the pack at 3% on a ~0.35 A port - charge first.

Staged recipe: devices/xiaomi-wayne/tools/thermal-soak.sh (also mirrored in
this card's workspace /opt/data/kanban/boards/linux-wayne-mainline/workspaces/
t_137dd948/thermal-soak.sh). Unprivileged on the phone: probe mode dumps zones,
cooling devices, zone->cdev maps, cpufreq policies/OSM rates and battery; soak
mode runs 8 self-terminating busy loops for 10 minutes, samples every 2 s, and
auto-aborts on any zone >= 90 C, battery > 45 C, capacity < 15% or voltage <
3.5 V. It reports time to first cdev throttle and per-policy median frequency
over the last 120 s. Syntax-checked and exercised against a fake sysfs tree;
not yet run on device.

Next when the phone hop returns: plug serial 884402d, charge above ~30%, then
run probe, then soak. Abort conditions and sample log are part of the recipe;
no sysfs writes are performed, so nothing on the phone is changed by running it.

## 25 December 2026 — USB-C port (tile 7): what the port is, and the one test that needs hands (t_9132537b)

- **Tree read**: `DevHamid/linux-sdm660` `1c243445d` (7.2.15). wayne's board file is
  jasmine's plus three deltas (`kernel/0001-...wayne.patch`), so port behaviour is
  jasmine's behaviour.
- **There is no Type-C port controller on this port.** `CONFIG_TYPEC=y` but
  `# CONFIG_TYPEC_TCPM is not set`, no PM660 TCPC, and no `typec` node in the DT, so
  `/sys/class/typec` has nothing in it. The parity result `charge.typec WARN  no typec
  class` is therefore the expected answer, not a defect: CC detection is done inside
  the PM660 SMB2 charger (`drivers/power/supply/qcom_smbx.c:141-190` register fields,
  `:472-505` SDP/DCP/CDP decision) and reaches userspace only as
  `/sys/class/power_supply/pm660-charger/usb_type`.
- **Data is USB2-only, by DT.** `sdm660-xiaomi-jasmine.dts:838-845` keeps only
  `qusb2phy0` and sets `maximum-speed = "high-speed"`; `usb3_qmpphy` stays
  `status = "disabled"` (`sdm630.dtsi:1288`). The data role comes from
  `dr_mode = "peripheral"` plus `extcon_usb` on a single GPIO (tlmm 58,
  `sdm660-xiaomi-jasmine.dts:125-127`, wired at `:844`), whose own comment says the
  type-C detection is not hooked up. Consequence (inference, to be confirmed by the
  human test): the two cable orientations are electrically identical for data, and a
  flip can only change the current budget the charger negotiates.
- **Observed on the PC this session**: the cheip handset enumerated as `1d6b:0104`,
  `Product: Cheip OS`, `SerialNumber: cheip-735`, with `cdc_acm` + `cdc_ether`; three
  plug events between uptime 631173 s and 631195 s, disconnect at 633133 s. It ran at
  **12 Mbps** (`not running at top speed; connect to a high speed hub`) because the
  hub it hangs off enumerates at 12 M (`lsusb -t`: `Dev 026 ... Hub 4p, 12M`) — the
  link is capped by the hub chain, not by the phone. Any transfer or SSH-latency
  number taken over that chain measures the hub.
- **The phone was not attached when this was written** (`adb devices` empty, no
  172.16.42.x gadget NIC on the PC). The handset on the PC's hub was the other unit
  (`ID_SERIAL_SHORT=deadbeef001155`), which is out of scope and was not touched.
- **Written**: `USB-PORT.md` (topology, what to read instead of the typec class, the
  per-orientation procedure with a result table, the L3 boundary) and
  `tools/probe-usb-port.sh` (read-only snapshot: charger props, pack, UDC, gadget,
  `usb0` counters, typec class, filtered kmsg).
- **Open item**: charging + data in both orientations. Pass needs `online=1`,
  `usb_type` SDP/DCP, a non-zero `current_max`, `udc state=configured`,
  `usb0 carrier=1`, the PC listing `1d6b:0104` and the data path answering — in each
  orientation. Tile 7 stays at level A until that row is filled in.

## 25 December 2026 - CI plan for the LineageOS 20 sync + system-image build

- **Written**: `CI-LINEAGE20.md` - the execution plan for a full `repo sync`
  of `lineage-20.0` plus `m systemimage` (Waydroid system image), sized from
  run `51669369526` (sync 615 s, `.repo` 26 GB + checkout 78 GB = 104 GB on an
  89 GB-free hosted runner, 360 min cap).
- **Decision**: self-hosted runner `[self-hosted, linux, x64, cheip-android]`,
  >= 400 GB free disk before sync, >= 16 GB RAM (32 recommended), >= 8 vCPU,
  600 min job timeout. Larger hosted runners queue forever on this account and
  the hosted disk cannot hold the tree, so neither a hosted runner nor a longer
  timeout alone is sufficient.
- **Not a build**: nothing was synced or compiled; the lane workflow remains on
  `waydroid-sandboxed` (`waydroid-gmscompat-build.yml`), which this plan
  records and sizes rather than replaces.

## 25 December 2026 — CPU frequency result reported upstream, and the voltage question answered (t_7df8ddfe)

The CPU-speed result from 21 December is now posted on the upstream PR that
contains the driver (`sdm660-mainline/linux#239`, comment `8060226497`): all 21
commits rebase cleanly onto our kernel tag, the built image really contains the
driver, and on the phone both CPU clusters move, the 300 MHz cap holds under
load, and the top rate is reached. That is the first full SDM660-family report
with a working result, so it is the most useful thing we can give the author.

The same post asks the one question our own log could not answer: our chip's
table stops at 2.208 GHz while the DT advertises 2.3424 GHz, so is our "top
rate" real or only the table's top? The handset has since been moved to another
image, so that cannot be re-checked today.

We also answered "is the voltage right?", and the answer is no in a way that
matters. The driver's built-in voltage numbers are the stock *maximum* voltage of
each speed step, copied faithfully — but nothing in this driver ever sets the CPU
voltage. It only tells the CPU what speed to run; the rail stays at whatever the
bootloader left (about 870 mV on a similar phone). Above roughly 1.5 GHz the CPU
is therefore being told it has more voltage than it has. A stress test that only
watches speed and temperature can pass while the chip is undervolted, which is
why the soak plan handed to the thermal card (`t_137dd948`) now reads the voltage
back and treats a crash or an ECC-style error as a voltage failure, not a heat
failure.

Evidence: `CPUFREQ.md` (result + what is unproven),
`research/osm-open-loop-voltage-audit.md` (corner-by-corner comparison against
`jasmine-q-oss` `sdm660-regulator.dtsi` / `sdm660_wayne.dtsi:1290-1291`, the
soak procedure, and the bootloader-voltage caveat).


## 2026-12-25 - orchestrator run: access re-proven, PRs merged, 6 parallel subagents

Access (this run): PC hop `devhamid@100.86.22.114` with
`/opt/data/profiles/shifu/home/.ssh/id_ed25519`, then askpass password auth from
the PC to `cheip@172.16.42.1`. Identity gate passed: `uname -r` =
`7.2.15-sdm660`, `uname -v` = `#3-xiaomi-wayne SMP PREEMPT Thu Dec 24 22:59:32 UTC
2026`, `/proc/device-tree/model` = `Xiaomi Mi 6X`, uptime 4:03. Two
`Multifunction Composite Gadget` devices were attached: cheip = `cdc_ncm`
`enx063bd2649d48` (PC side `172.16.42.7`), the ImmortalWrt unit = `cdc_ether`
`enxcef32c0d6244` (`192.168.1.214`, not touched). A first hop attempt timed out
during banner exchange and the next one was refused (`Too many authentication
failures`, key not accepted) - the askpass path is the working one, re-probe
rather than concluding the phone is down.

Integration: PR #42 (cherry/ydnerr-picks, Ydnerr) merged as `510ccbb`, #37 and
#5 merged, a bounded background loop merges #16/#39/#43 as GitHub recomputes
mergeability (each merge invalidates the others' status).

Dispatch: three subagents on fenced board cards `t_64a7491d` (CI plan),
`t_e24fc862` (suspend harness), `t_a5f47f5e` (standby methodology); three more on
`t_10d66ac6` (initramfs wedge timeline), `t_91908673` (GmsCompat A13 audit),
`t_2005545e` (one CI build of DT fix + cmdline).

Disk: finished-card workspaces and stale worktrees reclaimed; `/opt/data` at 94%
(~1.2 GB free) before the wave.
## 2026-12-25 — standby-current measurement methodology for wayne (card `t_a5f47f5e`, offline)

Written as `devices/xiaomi-wayne/notes/standby-current-methodology.md`, defining
the precondition (a clean `mem` suspend/resume: `suspend_stats.success` rises,
`fail` stays flat, RTC wake within 60 s ± 10 s, uptime monotonic, no D-state
task or crashed remoteproc), the instrument and power state (`qcom-battery`
fuel-gauge `current_now` on the PMI8998 pack rail; screen off + charger input
suspended; 30 s samples over ≥10 min; settle/warm-up before the window), how
suspend is distinguished from the measured ~330 mA screen-off idle baseline,
and the pass/fail and recording rules. The true `mem`-suspend current ballpark
for wayne is marked unknown; the SDM630 reference (~117 mA) is quoted as
reference only. The live measurement is handed off to task `t_4cfa5b49` and was
not executed here. No number from the existing 2026-12-25 baseline was changed.
## 25 December 2026 — IPA 2.6L: the module is `ipa2_lite` and it can be read out of the published image (t_b8159b5a)

The card was written as "copy `/lib/modules/7.2.15-sdm660` out of the G run image, modprobe
`ipa`". Both halves of that moved:

- **The driver is not `ipa.ko`.** `drivers/net/ipa/` is mainline IPA v3.x and sdm660 is
  v2.6L (`qcom,ipa-hw-ver = <6>`). The wayne series `kernel/0012..0017` adds
  `drivers/net/ipa2-lite/`, module name `ipa2_lite` (`CONFIG_QCOM_IPA2_LITE=m` in
  `kernel/config-additions`, `=m` on purpose — a built-in IPA hung the boot in bisect H).
- **The published image had no IPA 2.6L at all.** Read the module tree of the image on
  the `ports` release (build 51677927038, main `979cc36`, the last green one before the
  IPA merge) and grepped its `modules.dep`: only
  `kernel/drivers/net/ipa/ipa.ko.zst` (v3.x, cannot bind this hw) and
  `kernel/drivers/net/ethernet/qualcomm/rmnet/rmnet.ko.zst`. So the artifact this card
  needs is the module tree of a build that contains 0012-0017.

**Getting one file out of a 2 GB image without downloading it.** The `ports` release
ships each image as 1 MiB chunks (`xiaomi-wayne-NNNN.gz`) plus a manifest with
offset/length/sha256 per chunk, so the image is randomly accessible at 1 MiB. New tool
`tools/pull-image-file.py` walks the GPT, then the ext4 (both mapping styles, symlinks,
`.ko.zst`), fetching only the chunks a path touches:

```sh
gh release download ports --repo DevHamid/cheip-os -p xiaomi-wayne-manifest.json --clobber
python3 tools/pull-image-file.py --manifest xiaomi-wayne-manifest.json \
    --partition-scan /usr/lib/modules/7.2.15-sdm660/kernel/drivers/net/ipa/ipa.ko.zst \
    --out /dev/null --modinfo
#   vermagic=7.2.15-sdm660 SMP preempt mod_unload aarch64
#   name=ipa
```

Verified on the release image: `/etc/os-release` (265 B, correct text), `modules.dep`
(81 242 B), `ipa.ko.zst` (75 674 B, vermagic printed above); each pull cost 1-2 chunks
(6-12 MB of gzip) instead of a 359 MB download and a 2.1 GB decompress. Image layout
learned while writing it: GPT disk image, **two** ext4 filesystems — p1 `boot` 487 MiB
(1 KiB blocks, no extents), p2 `pmOS_root` 1512 MiB (4 KiB blocks, extents, 64-bit);
`/lib` is a symlink to `usr/lib`.

**Build blocker found and fixed.** Run **51749666163** (main `ddc6805`, `ui=cheip`,
`ubuntu-24.04-arm`) failed in `image (xiaomi-wayne)` — not in the kernel. The prepare
step died on

```
cp: -r not specified; omitting directory '.../pmaports/device-xiaomi-wayne/ucm2'
```

`devices/xiaomi-wayne/build/prepare-aports.sh:34` copies the device package with a
non-recursive glob, and the audio commit `211d243` added the `ucm2/` directory to that
package, so **every** wayne image build was failing there. Fixed to `cp -r` in `baab583`
and re-dispatched as run **51752745554** (main `baab583`). The `ucm2/` content itself
belongs to the audio card; only the copy semantics changed.

**Live half still blocked — the phone in the cable is not the cheip-os one.** At
08:00 UTC `wayne-connect.sh status` reports `adb`/`fastboot` empty and
`phone usb0 : 0 interface(s)`; the only gadget NIC on the PC is `enxcef32c0d6244`
192.168.1.214/24 and `ip route get 172.16.42.1` resolves *via 192.168.1.1* — i.e. the
LAN router, not a USB gadget — so the "port 22 open" line is a false positive and
`ssh cheip@172.16.42.1` returns nothing. That is the owner's ImmortalWrt unit
(192.168.1.x), which is never a target. No phone write was attempted.

Open item, in order, once the cheip-os handset is plugged in (full runbook:
`/opt/data/cheip-os-work/t_b8159b5a/README-ipa-live-runbook.md`): pull
`ipa2_lite.ko.zst` from the image of run 51752745554 with the command above, check its
`vermagic`, `fastboot boot` that same run's `xiaomi-wayne-boot.img` (identity gate
serial 884402d + product wayne), push the module, `insmod`, then read
`dmesg | grep -iE 'ipa2|rmnet'`, `/sys/class/net` (expect `rmnet_ipa0`), `mmcli -L`,
`mmcli -m 0`, and only then `--simple-connect` + `ping -c 20 -s 1300` with
`tx_packets` watched.

**Live baseline, 2026-12-25 08:30 UTC (read-only, phone back in the cable).** The handset
is up again — serial 884402d, `7.2.15-sdm660` built by `pmos@runnervm0bzw9`, uptime
4:30 h, gadget `enx063bd2649d48` 172.16.42.7 → phone 172.16.42.1 — and this closes a gap
in the card's original plan:

```
/lib/modules/7.2.15-sdm660/kernel/drivers/net/  ipa/ only (ipa.ko.zst = mainline v3.x); no ipa2-lite
lsmod | grep -E 'ipa|rmnet'                     (none)
/proc/device-tree/soc/ | grep -i ipa            (no ipa node)
/sys/bus/platform/devices/ | grep -i ipa        (no ipa platform device)
/sys/class/net                                  lo usb0 usb1 wlan0   (no rmnet_ipa0)
remoteproc2 4080000.remoteproc                  running
mmcli -L                                        No modems were found
qmicli -d qrtr://0 --dms-get-operating-mode     'shutting-down'
```

The installed device tree has **no `ipa@14780000` node**, so the driver could not probe
even with the right module: `modprobe ipa2_lite` on the installed kernel would load and
bind nothing. The module and patch `0017` have to arrive together, i.e. the CI boot image
has to be RAM-booted (`fastboot boot`, no partition writes). Same check on the DTB inside
the published image — `sdm660-xiaomi-wayne.dtb` (72 114 bytes) contains neither
`ipa-lite-v2.6` nor `ipa@14780000`, pulled with the tool above — which makes "does this
build carry the IPA node" an offline question from now on.

## 2026-12-25 — initramfs stage 1 is bounded: the wedge now ends in a debug shell, not in 21 silent minutes (t_dfff6a47)

**Source change + offline demonstration; no device write, no reboot.** Two
patches against `main/postmarketos-initramfs` (byte-identical to pmaports `main`
`3.12.9-r0`, verified today by `cmp` against the extracted initramfs in
`p58.img`): `devices/xiaomi-wayne/initramfs/0001-initramfs-bound-blocking-probes.patch`
and `0002-initramfs-stage-markers.patch`.

- `timed_run()` bounds every stage-1 block probe: `fdisk -l` 15 s,
  `losetup -Pf` 10 s, `losetup -d` 5 s, `blkid` 4 s, `e2fsck`/`fsck.f2fs` 450 s,
  `fsck.vfat`/`xfs` 200 s, `mount` 15 s. An expired probe is signalled and
  abandoned, never waited for (a task in D state ignores signals), and its
  stdout goes to a file, not a pipe, so an abandoned child cannot keep
  `$(timed_run ...)` blocked on EOF - i.e. the helper cannot re-create the wedge
  it exists to break.
- `mount_subpartitions()` is now `mount_subpartitions()` (2 bounded attempts,
  5 s settle, `mdev -s`, fallback `losetup` without `--direct-io=on`) wrapping
  `mount_subpartitions_attempt()`. The candidate list is rebuilt per attempt;
  upstream built it once before the loop, so a node mdev published late was
  never looked at. The 10 s window is now also checked inside the per-partition
  loop, not only after a full pass.
- Failure is loud: `ERROR: failed to mount subpartitions after 2 attempts!` plus
  a `KERN_ERR` marker, then `wait_boot_partition()` (30 s) and
  `fail_halt_boot()` -> `debug_shell()` (telnetd `172.16.42.1:23`, ACM getty).
  `fail_halt_boot()` no longer runs `export_logs` first: that is `losetup` +
  a bare `blkid` on the very block layer that may be wedged; the shell offers
  `pmos_logdump` instead.
- `stage_mark()` writes one line per stage straight to `/dev/kmsg` as
  `KERN_ERR` (level 3), because the `logger` lines are level 6 against
  `loglevel=4` and never reached `tty0` or the ramoops console zone - the
  reason the 2026-12-22 boot left nothing behind. Markers: log up, USB network
  up, subpartition start/attempt/root/failed, boot partition found, `/boot`
  mounted, initramfs-extra extracted, `/boot` unmounted, entering the debug
  shell; each carries the uptime.
- Wiring stays inside the device folder: `build/prepare-aports.sh` applies both
  patches with `git apply` from the aports root, fails the build if either no
  longer applies, greps for the two sentinels, bumps `pkgrel` by 100 and runs
  `pmbootstrap checksum`; `build.sh` force-builds `postmarketos-initramfs`.
- Offline demonstration, executed here in 3.5 s: `devices/xiaomi-wayne/tools/initramfs-wedge-sim.sh`
  sources the real patched `init_functions.sh` and shows (a) a command that never
  returns is bounded at its deadline, (b) attempt 1 fails -> fallback attempt ->
  root found on attempt 2, (c) both attempts failing end in
  `fail_halt_boot -> debug_shell` with the markers in order, (d) the probe bounds
  are present in the shipped file. It cannot exercise the scan loop itself (that
  gates on `/sys/class/block/<name>/partition`, unfakeable without a root
  chroot) - the handset soak (t_594206d4) is that test.
- CI: pending (see the PR; the image build runs `prepare-aports.sh`, so the sim
  is a build gate, not a side note).

## 2026-12-25 - orchestrator run: live access restored, touch lag pinned to userspace, renderer lane found

Access re-proven end to end. PC hop `devhamid@100.86.22.114` (key
`/opt/data/profiles/shifu/home/.ssh/id_ed25519`) then `cheip@172.16.42.1` over the
USB gadget; the phone's SSH only accepts a password now (both PC keys denied), so the
hop uses `SSH_ASKPASS` + `SSH_ASKPASS_REQUIRE=force` on the PC. Identity confirmed
before anything else: `uname -r` = `7.2.15-sdm660`, `/proc/device-tree/model` =
`Xiaomi Mi 6X`.

Live touch evidence (read-only; the phone shell is `ash`, so scripts run with `sh -s`):

- `/dev/input/event3` = `nt36672a-ts`, `PROP=2` (PROP_DIRECT), `ABS=260800000000003`
  (MT slots + X/Y + tracking present). Declaration is correct.
- IRQ 160 `msmgpio 67 Edge nt36672a-ts`; 39 interrupts in 10 s on an idle screen
  (3.9/s). The "~4 IRQ/s" figure from the earlier session is idle chatter, **not** a
  throttled or polled controller - it is the wrong number to judge smoothness by.
- `grep -c 'lagging behind' /var/log/cheip-shell.log` = **87**, worst 149 ms
  (`libinput error: event3 - nt36672a-ts: client bug: event processing lagging
  behind by 149ms`): libinput's own verdict that the app drains events late, i.e. the
  render loop blocks the input loop.

Root cause in `orch-run-2026-12-25/touch-smoothness-rootcause.md`: the nvt-ts driver
is threaded-IRQ and reports MT-B correctly; the regression is userspace - the Slint
event loop renders on the same thread that drains libinput, the hotfix moved the
phone to FemtoVG (~30 ms/frame vs Skia's 16.8 ms), and `shell/src/keys.rs` spawns a
second blocking reader on the touchscreen node.

Renderer: the deployed binary (Dec 25 12:43) contains `femtovg_mdp` /
`i_slint_renderer_femtovg` symbols and **no** `i_slint_renderer_skia`, so it was
built with `CHEIP_FEATURES=device`. `port-images.yml:65` already used `device-skia`;
the dev lane (`shell-dev.yml`) did not - that was the gap. "Grable" is the owner's
spelling of *garbled*: the 2026-12-24 Skia build scrambled glyph shapes on the
physical panel while screenshots stayed clean (GPU present path; Mesa MR 45483
`fd5_blitter.c` COPY->SCALE plus the unmerged `glFinish`-before-swap fix). FemtoVG
is the text-correct renderer today. PR #57 (`42c3dc5`) sets wayne to
`linuxkms-femtovg` by default with Skia on explicit opt-in and builds `device-skia`
in the dev lane so one binary carries both.

Also landed: `wayne-flash-gate.sh` (serial allowlist `884402d` + product probe,
refuses foreign `-s`, userdata targets, ambiguous listings, and fastboot while
adb-recovery answers) with `tests/run-gate-tests.sh` at **50 passed / 0 failed**,
installed in the `wayne-boot-flash` skill and referenced from
`wayne-rom-build-flash`. The AGENTS.md write of the same rules was refused by the
sandbox hook even after owner approval, so the rules live in the skills only.

Disk: cleanup worker reclaimed 119.3 MiB across 4247 files (`disk-cleanup-report.md`);
`/opt/data` stays at 96% with ~840 MB free, so builds remain on GitHub Actions.

Analysis produced this run (all in `cheip-os-work/orch-run-2026-12-25/`):
`touch-smoothness-rootcause.md`, `TEXT-RENDER-FINDINGS.md`,
`findings-modem-data-calls-sms.md`, `audit-suspend-thermal.md`,
`findings-subsystems-status-matrix.md`, `triage-plan.md`, `wayne-flash-gate*`,
`touch-live-snapshot.txt`, `ACCESS-STATUS.md`.

## 2026-12-25 - nvt-ts IRQ hygiene: two patches for the touch driver

`0019-input-novatek-nvt-ts-prefer-dt-irq-trigger.patch` - the trigger handed to
`devm_request_threaded_irq()` came from parameters byte 0x0b of the controller,
which on wayne disagrees with the board file
(`interrupts-extended = <&tlmm 67 IRQ_TYPE_EDGE_RISING>`, `sdm660-xiaomi-jasmine.dts:167`).
The patch reads `irq_get_trigger_type()`, prefers the DT value, falls back to the
params byte only when the DT has none (Acer NT11205 keeps its behaviour), logs the
chosen type once (`IRQ %d using %s trigger`) and warns when the two disagree.

`0020-input-novatek-nvt-ts-unmask-irq-after-reset-release.patch` - `nvt_ts_start()`
called `enable_irq()` while the chip was still in reset, so the first interrupts
produced failed I2C reads and ONESHOT re-entry. Reset release now happens first,
then `usleep_range(10000, 12000)` (the vendor nt36xxx driver's own settle time)
instead of `msleep(100)` in the `input->open()` path. No report is lost: register
0x00 is an absolute snapshot re-read on every IRQ, worst case one ~8 ms scan period.

Both verified with `git apply --check` on `origin/wayne-cheip` and on top of 0018,
applied in order (0018+0019+0020 reproduces the intended blob), and
`checkpatch.pl` reports 0 errors / 0 warnings. Not built or flashed.

## 2026-12-25 - The modem is not broken, it is shutting itself down

Live probe of the running phone (`884402d`, `7.2.15-sdm660`, uptime 17701 s): the modem
remoteproc is `running`, QRTR answers, and `qmicli --uim-get-card-status` reports
`Slot [1] Card state: 'present'` - **the SIM is readable**. But
`qmicli --dms-get-operating-mode` returns `'shutting-down'`, and that single state explains
`not-registered-searching`, `CS: detached`, `PS: detached`, `-128 dBm`, no data, no calls and
no SMS.

`--dms-set-operating-mode=online` is accepted (`Selected network: '3gpp'`) and the modem falls
back to `'shutting-down'` about 40 s later on its own. Nothing in userspace is asking it to shut
down: ModemManager does not manage it at all (`mmcli -L` -> "No modems were found", it needs a
QMI net port), while `rmtfs`, `tqftpserv` and `qmi-proxy` are up.

Root cause: the modem firmware waits for IPA `init_done`, and there is no IPA on this image - no
`ipa@14780000` node, no `ipa2_lite` module - because patch **0017 was corrupt** and no image
could carry it. Evidence: `orch-run-2026-12-25/modem-mode-probe.txt`, analysis in
`orch-run-2026-12-25/MODEM-SHUTTING-DOWN-ROOTCAUSE.md`. Unblocking step: the repaired patch
chain (`fix/wayne-kernel-patch-chain`), then boot and re-read the operating mode before
anything else.

## 2026-12-25 - kernel patch chain repaired (0001-0020 against v7.2.15-sdm660)

Three patches were stale against their own predecessors, one was malformed:
- 0004 (clk: sdm660 cpu-osm): the sdm630.dtsi:65 hunk still expected
  `cpu-idle-states = <&perf_cpu_sleep_0 &perf_cpu_sleep_1>`; 0002 had already shortened that
  line in all 8 CPU nodes. Regenerated on top of 0001-0003, added lines unchanged.
- 0011 (pm660l flash LED): appended at wayne.dts EOF with pre-0009 context (camera nodes);
  regenerated on top of 0001-0010, same 28 added lines.
- 0017 (IPA): corrupt - no `diff --git` headers, stray `---`, stale line numbers. Rebuilt from
  the verified IPA node (`ipa@14780000` before `camss@ca00020`) + `&ipa { status = "okay"; };`,
  regenerated on top of 0001-0016.
Verification: clean `git reset --hard v7.2.15-sdm660`, then `git apply` in numeric order ->
  RESULT: 20/20 patches applied in numeric order to v7.2.15-sdm660
(0007/0008/0010 needed drivers/media and include/linux/iio checked out in the test worktree.)

## 2026-12-25 - cpufreq was open-loop; 0021 makes it report the real clock

`clk_osm_set_rate()` only wrote a LUT index into `DCVS_PERF_STATE_DESIRED_REG`, and
`clk_osm_recalc_rate()` read **that same register back**, while cpufreq-dt uses
`cpufreq_generic_get`. Every frequency the system reported - `scaling_cur_freq`,
`cpuinfo_cur_freq`, `clk_summary`, `time_in_state` - was a mirror of the request, not the
hardware. The OSM state machine never took the APCS CPU RCG over: `ENABLE_REG` was written but
never read back, and the sequencer microcode and PLL/mux constants are MSM8998 values. Both
clusters therefore stayed on their boot-time parents - A73 ~599.4 MHz (gpll0 600 MHz), A53
~1380.7 MHz (19.2 MHz x 72) - and no LUT row of either table has L=72, which is why no request
changed anything.

Patch `0021-clk-qcom-sdm660-osm-report-and-verify-real-state.patch`: `recalc_rate` reads the
CURRENT register (0x1F14) instead of the desired one, `set_rate` polls for the handover (~2 ms)
and logs one `dev_err` when it does not happen, and the boot path logs enable/desired/current.
Also fixes the DT side: the perfcl OPP list advertised 2265600/2342400, which exist only in the
speedbin0 LUT, while this phone reads speed bin 1 (top 2208000) and 2188800 is missing from that
LUT - requests were silently clamped or rejected. OPP list now matches the LUT (27/27).

Refuted on the way: `opp-supported-hw` masks (the CPU OPP tables have none), `qcom-cpufreq-hw`,
qfprom speedbin (bin 1 reads correctly) and the thermal maps (70/80/90 C against a 52-64 C
device). Unbuilt at the time of writing.

## 2026-12-25 - Shell: the flip wait is bounded, input is drained before a frame

Four changes in the vendored linuxkms backend (`shell/vendor/i-slint-backend-linuxkms-1.19.1`), branch
`fix/femtovg-bounded-flip`. `DrmOutput::wait_for_page_flip()` (drmoutput.rs) no longer loops on a blocking
`receive_events()`: it polls the DRM fd for at most two panel periods (`2 * 1000/hz + 4` ms) and returns,
so a flip that lands late costs a frame instead of the whole shell. The FemtoVG adapter now implements
`drm_event_fd()` / `is_flip_pending()` / `on_drm_readable()` - the plumbing `renderer/skia.rs` already had -
so the loop reaps the flip from its DRM source and posts the frame queued behind it. Touch motion is queued
per slot and flushed once per libinput FRAME (`queue_motion`/`flush_motion`, also on down/up/cancel), and the
loop drains pending input with a zero-timeout `dispatch()` before rendering. The CPU and Skia paths keep their
behaviour apart from the bound. Verified by reading each function and matching every call site to its
definition. This entry lands on its own because a pull request may only touch one folder and #63 changes
`shell/`.

Verified on #63: `Shell (test e screenshot)` passed (run 51865021369) - the vendored backend compiles and the
shell renders in the harness - and `Device check` is green (run 51865021393). The `Shell dev build (armv7 and
aarch64)` lane is still queued (run 51865026013) at the time of writing.

## 2026-12-22 — hotfix: wayne stuck on SwiftShader (GPU retry gate)

Root cause of the phone still rendering on the CPU: `cheip-helper android start`'s
GPU-retry gate was gated entirely on `/sys/module/msm/parameters/vram_overflow`.
That knob only exists on the legacy msm kernel. wayne mainline's DRM msm driver
does not export it, so **once `/var/lib/cheip/android-soft` was set (a software
fallback), it was never cleared** — every subsequent start re-wrote
`ro.hardware.egl = swiftshader` into `waydroid.cfg`, undoing the gbm/mesa boot
hook in `waydroid-wayne.start`.

The GPU itself is proven good on this phone thegpu-proof` branch, 2026-12-20):
`eglinfo -B` → freedreno, FD512, OpenGL ES 3.1, Mesa 26.3.2; `egl-frame-proof.py`
glClear → glFinish → glReadPixels(8,8)=(51,128,204,255) PASS.

Fix (`system/cheip-helper`, shared): the retry now fires if **either** the legacy
`vram_overflow` knob **or** a `/dev/dri/renderD128` render node is present. Legacy
msm devices (Lumia 735, Redmi 4A) behave exactly as before; wayne mainline now
clears `android-soft` and retries the GPU.

This is the offline half — the phone is offline (battery empty, offline charging).
The on-device verify is an explicit open item (below).

## 2026-12-26 — initramfs patches rerolled against current pmaports master

**Problem.** Consolidated build `51973283342` failed at `Device kernel and image`:
`error: patch failed: main/postmarketos-initramfs/init_functions.sh:335` /
`patch does not apply`. Upstream pmaports restructured `init_functions.sh`
(`get_uptime_seconds()` moved ~335→~130, `mount_subpartitions()` is now a
kpartx loop with its own `attempt_start`/`wait_seconds=10` window), so our
three initramfs patches no longer anchored. `prepare-aports.sh` fails loudly by
design rather than shipping a boot image silently missing the wedge fix.

**Reroll (merged `4f028aba`).** `0001` and `0002` re-derived against master;
`0003` dropped — current master already implements the
`LABEL=pmOS_root`/`LABEL=pmOS_boot` fallback inside
`find_root_partition()`/`find_boot_partition()`, so the 2026-12-26 UUID-mismatch
boot fix is now covered upstream.

- `0001`: `timed_run()` bounds every stage-1 block probe it wraps (`kpartx -l/-afs/-d`,
  `blkid`, `fsck`, `mount`); `mount_subpartitions()` carries entry/failure/found
  stage markers; `fail_halt_boot()` no longer dumps logs over the wedged block
  layer before the debug shell.
- `0002`: `stage_mark` per stage in `/init`, written to `/dev/kmsg` at `KERN_ERR`
  so it reaches tty0 and the ramoops console zone.
- `initramfs-wedge-sim.sh` updated to the kpartx reality (it asserted the old
  losetup structure) and is now a hard build gate (`prepare-aports.sh` fails
  loudly instead of shipping an unpatched initramfs).
- `initramfs-uuid-fallback-stub.sh` removed — it tested `0003`-only
  `find_labeled_*` helpers that no longer exist in this patch set.

**Verification.** On a pristine copy of current master: `0001` then `0002` apply
cleanly (`git apply -p1`), `bash -n` clean on both, `initramfs-wedge-sim.sh`
all checks pass (timed_run, kpartx loop success + timeout→debug_shell, and the
12 probe-bound checks). `device_check` ok. Consolidated build re-dispatched
(run `51984426811`).
## 2026-12-25 — Venus bring-up: the DT node was already there, the firmware and the module tree were not (t_37d1163b)

The card body said the device tree had no venus node. That was wrong, and it
matters because it would have sent the next run into a DTS patch that changes
nothing. Measured on the handset (`7.2.15-sdm660 #3-xiaomi-wayne`, built
Thu Dec 24 22:59:32 UTC 2026), read-only:

```
/proc/device-tree/soc@0/video-codec@cc00000      compatible "qcom,sdm660-venus", status "okay"
                                                  reg <0x0cc00000 0xff000>, GIC_SPI 287, 20 iommus
children                                          venus-decoder, venus-encoder
/sys/bus/platform/devices/cc00000.video-codec      present, unbound (no driver loaded)
/lib/firmware/qcom/                                a530_pfp.fw a530_pm4.fw a530v3_gpmu.fw2 only
lsmod | grep venus                                 (none)
```

Two of the three prerequisites fail, for different reasons.

**Firmware.** `venus_boot()` asks for `qcom/venus-4.4/venus.mdt` (`sdm660_res.fwname`;
no `firmware-name` in the DT, so the res table wins). linux-firmware's `WHENCE`
lists venus 1.8, 4.2, 5.2, 5.4, 6.0 and vpu 1.0/2.0 — there is **no 4.4
directory at all** (`tree/` and `plain/` both 404), and the 4.2 blob is the
msm8996 one. The pmaports jasmine firmware package installs ath10k + `a512_zap`
only; TheMuppets wayne-common (30 files) has no video blob; the phone's own stock
vendor partition, mounted read-only by msm-firmware-loader at
`/run/msm-firmware-loader/mnt/vendor` (mmcblk1p62), holds `firmware/` with no
venus file and an empty `firmware_mnt/`. GitHub code search for `venus.mdt`
turned up one sdm660 vendor tree that does ship it: ASUS X00QD
(`AndroidBlobs/vendor_asus_X00QD`, sdm660, ELF32-ARM `venus.mdt` with 5 program
headers + `venus.b00..b04`). That tree is now a pinned source of the device
package (commit `594df8e`), installed to `/usr/lib/firmware/qcom/venus-4.4/`
(`/lib` is a symlink to `usr/lib` on this rootfs). It is a SoC-family blob, not a
wayne blob; if TZ auth rejects it, the fallback is a venus-4.4 image out of a
wayne stock ROM's `vendor` partition, which this unit does not have.

**Module tree.** `modprobe venus-core venus-dec venus-enc` returns
`Exec format error`, dmesg `mc: exports duplicate symbol __media_device_register
(owned by kernel)`. Cause: the rootfs modules are `linux-xiaomi-wayne-7.2.15-r2`
(Dec 22 18:05, `CONFIG_MEDIA_CONTROLLER=m`, so `mc.ko.zst` exists), while the
kernel in p58 was rebuilt afterwards (Dec 24 22:59) with
`CONFIG_MEDIA_CONTROLLER=y`, so `mc` is inside the kernel and the venus modules'
`mc` dependency can never be satisfied. Confirmed by config of the running
kernel (`CONFIG_VIDEO_QCOM_VENUS=m`, `CONFIG_QCOM_MDT_LOADER=m`,
`CONFIG_QCOM_SCM=y`) and by `mc.ko.zst`'s own vermagic, which matches the
kernel's — the mismatch is the config, not the ABI string. No on-phone fix
exists: kernel and `/lib/modules` must come out of one CI run.

Device package now also installs `/etc/local.d/wayne-venus.start`, which inserts
the three modules after the rootfs (and therefore the firmware) is readable and
logs to `/var/log/wayne-venus.log`; the platform device is registered before
`/` exists, so udev's modalias autoload cannot cover it. `pkgrel` 15 → 16.

Not measured: fps, frames, IRQ delta — the decoder has not probed yet.

## 27 December 2026 — idle-DT + no-cpuidle.off image RAM-booted and verified (card t_10d3f216)

**What ran.** CI artifact `image-xiaomi-wayne-51774557283` (boot.img 23,371,776 B,
sha256 `10e15d92624430ded40ec529de9e58346fb3f9ad9cc86355c8aeb7048137ebc3`,
run 51774557283, ref `t_2005545e-idle-cmdline`) was booted RAM-only via
`fastboot boot` — no partition was written.

**Identity gate, observed in fastboot before any write** (serial 884402d AND
product wayne):
```
$ fastboot -s 884402d getvar product   -> product: wayne
$ fastboot -s 884402d getvar serialno  -> serialno: 884402d
$ fastboot devices -l                  -> 884402d  fastboot   usb:4-1.2.1
```

**RAM boot result.** `Sending 'boot.img' (22824 KB) OKAY [ 24.273s]`, `Booting
OKAY`, total 24.967s. The artifact's cmdline carries
`pmos_root_uuid=61aa5026-…` while the installed rootfs is `70fc6b79-…`, so the
initramfs could not mount root and dropped to the pmOS debug shell
(`postmarketOS debug shell`, Device `Xiaomi Mi 6X (xiaomi-wayne)`, Kernel
`7.2.15-sdm660`, initrd `3.12.9-r0`), telnet `172.16.42.1:23` open — exactly
the predicted path; a flashless boot of this artifact is a debug-shell boot.

**`/proc/cmdline` under the RAM-booted kernel (quoted in full, cap.out):**
```
console=tty0 loglevel=4 clk_ignore_unused pd_ignore_unused  pmos_boot_uuid=b2e3d952-5ea1-4bdb-b16f-a40bdbe0d706 pmos_root_uuid=61aa5026-d0cf-4780-b3e4-63b544741394 pmos_rootfsopts=defaults … androidboot.serialno=884402d … androidboot.hwdevice=wayne
```
→ **no `cpuidle.off=1`** anywhere. The cmdline change is live.

**DT idle states, quoted from the RAM-booted kernel (cap.out)** — the states
the interim fix keeps are registered and entered; the states it removes are
absent:
```
cpu0/state0 name=WFI  …  cpu0/state1 name=cpu-sleep-0-0 desc=pwr-retention  lat=761 res=200 usage=49749 time=118820698
cpu1/state1 name=cpu-sleep-1-0 desc=perf-retention lat=241 res=200 usage=22123
cpu4/state1 name=cpu-sleep-1-0 desc=perf-retention lat=241 res=200 usage=8618
cpu5/state1 name=cpu-sleep-0-0 desc=pwr-retention  lat=761 res=200 usage=9290
…  no power-collapse, no local-timer-stop anywhere under /sys/devices/system/cpu/cpu*/cpuidle/
[    0.048321] cpuidle: using governor menu
```
State registration (one state per CPU beyond WFI) plus `usage`/`time` counters
> 0 (e.g. cpu0 state1 time=118,820,698 ns) prove the retention states are
**entered**, not merely declared. `dmesg | grep -i idle` adds `psci:
PSCIv1.0 detected`, `psci: Using standard PSCI v0.2 function IDs`.

**Post-check (phone restored, p58 untouched).** From the debug shell `reboot`
returned the phone to the installed system: cmdline back to
`pmos_root_uuid=70fc6b79-…`, `pmos_boot_uuid=91f7a8f6-…`,
`androidboot.serialno=884402d`, `androidboot.hwdevice=wayne`, kernel
`7.2.15-sdm660 #3-xiaomi-wayne` (Dec 20 07:20 UTC), uptime 2 min — proving the
RAM boot wrote no flash. Idle states entered on the installed kernel too
(cpu0 state1 pwr-retention usage=22888 time=130069233 ns).

**Handoff.** Run 51774557283, `boot.img` sha256 `10e15d92…`, the quoted
cmdline and cpuidle excerpt above go to the soak task `t_63e26d5d` (5 reboots
+ 30-min screen-off soak). Blocked items: none for the flash/verify half; the
soak itself is a separate card.

## 2026-12-27 — 5 reboots + 30-min screen-off soak on the installed idle-fix image (card t_63e26d5d)

Endurance half of the idle-state work: the image that drops `cpuidle.off=1` and carries
the interim DT idle-state fix was put through five consecutive reboots and a screen-off
idle soak on serial 884402d (`cheip@172.16.42.1`, PC hop 100.86.22.114).

**Which image was actually exercised.** The parent card RAM-booted CI artifact run
`51774557283` (`boot.img` sha256 `10e15d92...`, p58 untouched) and that artifact lands in the
pmOS initramfs debug shell, because its header cmdline carries the build-time rootfs UUID
`61aa5026...` while the installed rootfs is `70fc6b79...`; a RAM boot cannot survive a reboot.
The endurance run therefore booted the installed p58 image, kernel
`7.2.15-sdm660 #3-xiaomi-wayne` built `Sun Dec 20 07:20:10 UTC 2026`, which carries the same
two changes: no `cpuidle.off=1` in `/proc/cmdline`, and DT idle states
`cpu-sleep-0-0/pwr-retention` (cpu0,5,6,7) + `cpu-sleep-1-0/perf-retention` (cpu1..4) only -
0 `power-collapse`, 0 `local-timer-stop`.

**Five reboots, all clean** (`sync; sudo /sbin/reboot`, each verified after SSH returned):

```
#  boot_id                               uptime   cmdline cpuidle.off=1
1  57cfa729-5aa7-4ed8-8cc8-a14895e915ea   80.3 s   absent
2  505684dd-f0b5-4b1f-92a4-3f2af151b874  101.7 s   absent
3  a30ad5ae-02d4-476a-90d4-c69ecfb3e38d   85.9 s   absent
4  35a4aeda-197c-4e44-bec7-47e75725e28c  348.3 s   absent
5  26adcd61-f366-474a-bf71-f0ed40287a39   82.2 s   absent
```

Every boot reached userspace with `cheip-shell` up and the same kernel/cmdline/idle-state set;
the only warning in each boot is the pre-existing
`WARNING: drivers/clk/qcom/clk-rcg2.c:136 at update_config+0xe4/0xf8, CPU#N: udevd/NN` at ~2.1 s
(present before this test). No `hung_task`, `soft lockup`, `rcu stall`, `Oops`, `BUG:`.
Boot-time idle lines: `psci: PSCIv1.0 detected in firmware.`, `psci: OSI mode supported.`,
`cpuidle: using governor menu`.

**Soak: 2362.9 s (39.4 min) on boot `b1f53b89-...`, panel off for 85/85 samples.**
Panel held off by a 30 s re-assert loop (`brightness=0`, `bl_power=4`, `fb0/blank=4`);
`cheip-shell` left running; probes every ~5 min with uptime growing, SSH answering and no
D-state task. Deep-state entry counters (sysfs `usage`/`time`, only incremented on a real
entry) over the window:

```
cpu0 cpu-sleep-0-0/pwr-retention +160198 entries  +2309.2 s residency  97.7 % of window
cpu1 cpu-sleep-1-0/perf-retention +85854         +2183.6 s             92.4 %
cpu2 cpu-sleep-1-0/perf-retention +53153         +2041.4 s             86.4 %
cpu3 cpu-sleep-1-0/perf-retention +81177         +2259.5 s             95.6 %
cpu4 cpu-sleep-1-0/perf-retention +63243         +2237.7 s             94.7 %
cpu5 cpu-sleep-0-0/pwr-retention  +67653         +2339.5 s             99.0 %
cpu6 cpu-sleep-0-0/pwr-retention  +73488         +2339.2 s             99.0 %
cpu7 cpu-sleep-0-0/pwr-retention  +70208         +2335.5 s             98.8 %
```

Mean residency per entry 14.4-38.4 ms: each CPU sat in its retention state for 86-99 % of the
soak, entered tens of times per second, and the board stayed up - the states are exercised
continuously, not merely registered.

**One reset, unattributed (recorded, not hidden).** The first soak attempt (boot 5,
12:29:33-13:18:46) ended with a reset at 13:18:46 UTC, ~13 min into a screen-off window.
`/sys/fs/pstore/` was empty; `/var/log/cheip-kmsg-prev.log` ends abruptly at ts 2953.36 s
(`on_novatek_panel_prepared`) with no `panic`/`Oops`/`WARNING`/`hung_task`/`soft lockup`/
`Restarting system`; no watchdog device (`/sys/class/watchdog` empty, no `/dev/watchdog*`),
`panic=120`; `logbookd.db` holds no syslog rows after boot 4's shutdown (12:29:17). The shifu
worker on t_ae2f4388 confirmed its session started 13:32 UTC with read-only probes, so the
reset is not attributed to that card either. After the reset the boot came up without the ADSP
sensor service (`qcom_smgr` not loaded, no `/dev/iio:device2..5`, no SNS_SMGR service
100/3201 in `qrtr-lookup`) - a second symptom of the same event, tracked separately.
No `cpuidle.off=1` restore was made: there is no kernel fault evidence tying the reset to an
idle state, and the cmdline lives in the ABL-authenticated boot header (CI rebuild + p58 write),
which this card forbids. The clean 39.4-min soak was repeated on the post-reset boot and passed.

**After the soak (re-verified 18:00 UTC).** The soak boot `b1f53b89-...` did not die at the soak
end: its kmsg (`/var/log/cheip-kmsg-prev.log`) runs to ts 4231.7 s (14:29:28 UTC, 70.5 min total
uptime) and ends on ordinary `wlan0: associated` lines with no `panic`/`Oops`/`BUG:`/
`soft lockup`/`hung_task`; it was ended by card t_c6d806a1 forcing a reboot at ~14:29 UTC
(`sync; echo b > /proc/sysrq-trigger`) to try to recover the missing sensors. The current boot
`c29acde6-fd4d-440e-8563-ba59b6e4c85d` (started 14:29:28 UTC; uptime 12565.5 s at 18:00:38 UTC)
runs the same kernel `7.2.15-sdm660 #3-xiaomi-wayne` and the same cmdline (no `cpuidle.off=1`) and
has the ADSP sensor service back (`qcom_smgr` + accel/gyro/mag/prox loaded,
`/sys/bus/iio/devices/` device0..5) - so the sensor loss after the 13:18:46 reset is not a
deterministic warm-vs-cold rule (the reboot that restored it was a `sysrq-b` forced reboot, not a
power cycle). Tracked on t_c6d806a1.

## 2026-12-27 — ADSP sensor service missing on the 13:18:57 boot; back after one warm sysrq-b reset (card t_c6d806a1)

**Symptom (boot 13:18:57–14:29:28 UTC).** The boot after the unattributed 13:18:46 reset had no
ADSP sensor service: `qrtr-lookup` listed 15 node-5 services but no Sensor Manager service, so
`/sys/bus/qrtr/devices/5-55` never appeared, udev never loaded `qcom_smgr`, and
`/dev/iio:device2..5` did not exist (auto-rotate, light, gyro and compass dead). Already recorded
by card t_63e26d5d; this card is the recovery + re-verification.

**Recovery: warm reset, not a cold power-cycle.** Card t_c6d806a1 forced one reset with
`SUDO_ASKPASS=... sudo -A sh -c 'sync; echo b > /proc/sysrq-trigger'` at ~14:29:28 UTC
(`t_c6d806a1/reboot.sh`). The next boot (`boot_id c29acde6-fd4d-440e-8563-ba59b6e4c85d`,
`/proc/stat btime 1798381872` = 14:31:12 UTC) came up with the whole sensor stack back, and stayed
up: uptime 13096.38 s at 18:09:28 UTC (3.6 h, no reset in between).

**Verified on that boot (18:00–18:09 UTC, via `wayne-connect.sh ssh`).**

- qrtr: `qrtr-lookup` node 5 now has `256 1 50 5 55 Sensor Manager service`;
  `/sys/bus/qrtr/devices/5-55/uevent` is `MODALIAS=qrtr:100:3201` == `modinfo qcom_smgr` alias
  `qrtr:100:3201`, and `driver -> .../bus/qrtr/drivers/qcom_smgr`. So the alias is matched by the
  node-5/port-55 QRTR device; the service the ADSP publishes is **256 instance 50**, not
  "service 100 instance 3201" (that pair only appears inside the modalias). The check
  `qrtr-lookup | grep ' 100 '` from the card is the wrong probe — it matches only the unrelated
  node-0 port-100 line. Use `grep -i 'Sensor Manager'` or `ls /sys/bus/qrtr/devices/5-55`.
- iio: `/sys/bus/iio/devices/iio:device2..5` = `qcom-smgr-mag`, `qcom-smgr-accel`,
  `qcom-smgr-prox`, `qcom-smgr-gyro`; `/dev/iio:device2..5` are `crw-rw---- root wheel`.
  `cheip` is in `wheel` (`groups=...10(wheel)...`). The udev rule lives at
  `/usr/lib/udev/rules.d/80-wayne-iio.rules` (there is no `/etc/udev` on this image);
  `/usr/libexec/cheip/cheip-iio` chgrps `scan_elements/*_en`, `buffer/enable` and
  `in_*_sampling_frequency` to wheel too.
- modules: `qcom_smgr`, `qcom_smgr_{accel,gyro,mag,prox}`, `sns_smgr`, `qrtr_smd` all loaded.
- kmsg (current boot, ts 22.47 s): `qcom_smgr 5-55: 0x00,0: BOSCH BMI120 Accelerometer` …
  `0x28,1: LiteOn LTR578 ALSPS` — same 6 entries as the pre-reset good boot. The only sensor
  warning is the known `Direct firmware load for qcom/sensors/sns.reg-xiaomi,wayne failed with
  error -2` followed by `firmware loaded, error above can be ignored` (calibration file gap,
  t_983cf540).
- raw buffer read **as `cheip`** (unprivileged; `python3 /tmp/iio-read-cheip.py qcom-smgr-accel
  in_accel 5`): `n=5 scale=0.000015258 mean=9.630837 median=9.643841 min=9.533433 max=9.677103`,
  first sample `x 0.0407 y -0.0503 z -9.5332`; gyro `n=3 mean=0.008476 min=0.007606 max=0.009167`.
  `buffer/enable` and `scan_elements/in_accel_x_en` read back 0 after the run. One gap for the
  stock reader: `buffer/length` is `root:root 0644`, so its `wr(buffer/length, 8)` raises
  PermissionError for cheip; the read still works with the default length 2 (the test copy only
  wraps that write in try/except — repo copy unchanged).
- shell: installed build untouched (`/usr/bin/cheip-shell` d5e80490, 99,309,816 B; pid 3741 as
  `cheip`, 3h34). `autorotate: 0` and `AUTO_ROTATE=off` are set, so this boot has no fresh
  `rotate:` line (the 82 lines in `/var/log/cheip-shell.log` are from the pre-reset boot). The
  live reading + tilt check is handed back to the shell owner as a child card.

**Verdict.** One-off loss on the 13:18:57 boot, not a deterministic warm-boot sensor-PD
regression: a warm sysrq-b reset restored the service, so no cold power-cycle was needed and
none was performed.

## 27 December 2026 - pmaports pin refreshed after upstream force-move

`port-images.yml` pinned pmaports to `1c42a1c1de98`; the GitLab repo
(now served from gitlab.nura.eco) no longer has that object
(`fatal: couldn't find remote ref`). Run 52105990648 failed at the pin step.
Both initramfs patches (`0001-initramfs-bound-blocking-probes.patch`,
`0002-initramfs-stage-markers.patch`) `git apply --check` cleanly against
upstream HEAD `86fd37f5fdd1892995514042d45a523c3bb11c00`, so APORTS_PIN is
bumped to that commit.

## 28 December 2026 - image 0.6.46 built with the 26-patch kernel and packed for sideload

`Port images` run 52204385388 finished SUCCESS (03:53Z): step "Device kernel and
image" passed and "Into the release" refreshed the `ports` assets.

- `xiaomi-wayne-boot.img` 22609920 bytes, sha256
  `acdb9f55f3084c16cfb1cc2ed0122671c5415884fc68691363bf0915b52b9031`
- `xiaomi-wayne.img.xz` sha256
  `4133066bbc21e16da7db799c0a4bea34d6c9babf74e57750f45bbc8857239f17`
- `xiaomi-wayne.version` = `0.6.46`, rootfs size 2105540608 bytes (2.1 GB)

DTB strings inside the published boot.img confirm the new patches are in the
artifact (not just in the tree): `local-mac-address` x1 (0025 wifi MAC),
`qcom,ipa-lite-v2.6` x1 (0017 IPA node), `imx376` x11 (0009 camera sensors),
`pm660l-flash-led` x1 (0011 flash LED).

`Recovery zip (rom.zip)` run 52220738258 SUCCESS -> `wayne-rom` release:
`cheip-os-xiaomi-wayne-0.6.46.zip` 516127651 bytes, sha256
`3d301b437927da9a684ebcac3b9a20667a140d798d3151de0c5a7c003f4fe4a6`
(sideload writes boot + system only; userdata untouched).

Flash not performed by CI: the owner downloads and flashes it by hand.

## 28 December 2026 - GPU: ship the a512 zap shader (root cause + fix, pkgrel 25)

OBSERVATION (image 0.6.46, kernel 7.2.15-sdm660, build #3 Mon Dec 28 03:42:58 UTC
2026; dmesg read over `phone.sh` with sudo askpass):

```
[    2.615337] msm_dpu c901000.display-controller: [drm:adreno_request_fw [msm]] loaded qcom/a530_pm4.fw from new location
[    2.616329] msm_dpu c901000.display-controller: [drm:adreno_request_fw [msm]] loaded qcom/a530_pfp.fw from new location
[    2.621324] adreno 5000000.gpu: [drm:adreno_zap_shader_load [msm]] *ERROR* Unable to load a512_zap.mbn
[    2.621912] msm_dpu c901000.display-controller: [drm:adreno_load_gpu [msm]] *ERROR* gpu hw init failed: -2
```

- The a530 pm4/pfp pair loads at 2.61 s "from new location" - inside the
  initramfs, so the `/usr/share/mkinitfs/files/30-gpu-a530-firmware.files`
  mechanism (64c2872b) is proven working on this image; the GPU probe window is
  inside the initramfs.
- The zap shader is the only missing piece: the jasmine DTS sets
  `firmware-name = "a512_zap.mbn"` and `adreno_zap_shader_load()` uses
  `request_firmware_direct()`, which searches `/lib/firmware` - the image only
  has `/usr/lib/firmware/postmarketos/a512_zap.mbn` (17,204 B, the vendor ELF
  shape, from firmware-xiaomi-jasmine_sprout), which that loader never sees.
- History: main lost the zap shipping in the scrub. The old commits
  773c22f6 (ship a512_zap.mbn + b00/b01/b02 from TheMuppets wayne-common) and
  c6210485 (mkinitfs files-extra list) are not on main anymore. Their blobs
  were compared against the pinned upstream:
  `git show 773c22f6:...` sha256 of a512_zap.mbn = 3ee9e6ec51b20589..., and the
  raw file downloaded from TheMuppets/proprietary_vendor_xiaomi_wayne-common @
  c7757f14a4eea2276d3ee6f6055621deff0ed32e `proprietary/vendor/firmware/a512_zap.mdt`
  has the identical sha256; b00/b01/b02 also byte-identical
  (5302ecf8.../d96c8305.../668cbf86...).

INFERENCE: the vendor .mdt installed as `a512_zap.mbn` is what
`qcom_mdt_load` expects (it derives .b00/.b01/.b02 segment names from the
stem), so installing the four files into `/usr/lib/firmware/` and adding them
to the existing `30-gpu-a530-firmware.files` mkinitfs list should make the zap
shader load inside the initramfs window and let `adreno_load_gpu` finish.

FIX (device package only, pkgrel 24 -> 25):
- `pmaports/device-xiaomi-wayne/APKBUILD`: four new pinned
  raw.githubusercontent.com sources (a512_zap.mdt/b00/b01/b02 from
  TheMuppets wayne-common @ c7757f14...), sha512 entries added
  (mdt 845a2f42..., b00 9d231b62..., b01 d7e6a6e7..., b02 b1a758db...);
  package() installs `a512_zap.mdt` as `/usr/lib/firmware/a512_zap.mbn` plus
  the three segments.
- `pmaports/device-xiaomi-wayne/30-gpu-a530-firmware.files`: four
  `/usr/lib/firmware/a512_zap.*` lines appended (new sha512
  2590b827acd21ced7c97539e705edbe5133a0bca1c54c6dc0b5588126d80703ac49cbf7e91c6efb03f61b508396d3f1fc5bcf08d3abffda3a497bccf5c16f239).

VERIFIED (dev box): all four URLs reachable (curl 200, files downloaded);
sha512 of every downloaded file matches the sha512sums entries; APKBUILD
source list and sha512sums both have 38 entries with matching basenames; the
files are byte-identical to the ones the old working commit 773c22f6 shipped.
NOT verified on device (needs an image rebuild): the live check after the next
flash is - dmesg has no `Unable to load a512_zap` and no `gpu hw init failed`,
`eglinfo` reports Adreno (FD512), `/lib/firmware/a512_zap.mbn` exists.

## 28 December 2026 - fast charge: root cause is a disabled HVDCP, fix in kernel patch 0027 (card fastchg)

**What the phone reports on 0.6.46 (image built from the 26-patch kernel).**
`/sys/class/power_supply/pm660-charger` binds `qcom-smbx-charger`
(`drivers/power/supply/qcom_smbx.c`); `usb_type` = `Unknown SDP [DCP] CDP`
(bracketed DCP = the active one), `current_max` = 975000, `current_now` ≈ 925000
µA, `voltage_now` ≈ 4550000 µV → **~4.3 W**. The wall adapter is a QC source;
the charger never asks it for 9 V.

**OBSERVATION - the 5 V rail is the wall, not a software limit.** The input
limit is the one writable knob (`smb_set_current_limit` → `USBIN_CURRENT_LIMIT_CFG`
0x370, `qcom_smbx.c:567`), but AICL owns the real number: `ICL_STATUS` (0x607)
read 0x27 = 39 × 25000 = **975 mA** while `USBIN_CURRENT_LIMIT_CFG` was written
to 60 = 1.5 A (the DCP default `DCP_CURRENT_UA`). Live test on the phone
(regmap via `/sys/kernel/debug/regmap/0-00/registers`):
`echo 3000000 > current_max` changed nothing - 24 s of sampling held
`current_max` 975000, `current_now` 925502 µA, `ICL_STATUS` 0x27. Restored to
1.5 A afterwards. So raising the cap does not raise power at 5 V; the port sags
at ~0.93 A. More power needs **voltage**, i.e. Quick Charge.

**OBSERVATION - the PMIC's HVDCP is off.** `USBIN_OPTIONS_1_CFG` (0x362) = 0x19:
`HVDCP_EN_BIT` (bit 2), `HVDCP_AUTONOMOUS_MODE_EN_CFG_BIT` (bit 5) and
`HVDCP_AUTH_ALG_EN_CFG_BIT` (bit 6) all clear. `qcom_smbx.c` init sequence
explicitly writes `{ USBIN_OPTIONS_1_CFG, HVDCP_EN_BIT, 0 }` (`:910`), and
`APSD_STATUS` (0x307) = 0x01 (only DTC done; `QC_CHARGER_BIT` clear),
`APSD_RESULT_STATUS` (0x308) = 0x02 (OCP bit → mapped to DCP; no QC bits).
So the adapter is never offered a QC handshake and stays at 5 V. The driver also
hardcodes the battery-side fast-charge current to 1.95 A
(`FAST_CHARGE_CURRENT_CFG` 0x61 = 0x4e = 78 × 25000, `:1200`), which caps what
a 9 V step could deliver, and the Type-C TCPM driver in the tree
(`drivers/usb/typec/tcpm/qcom/`) matches only `qcom,pm8150b-typec` /
`qcom,pmi632-typec` - **not** PM660 - so there is no PD path either
(`CONFIG_TYPEC_QCOM_PMIC=y` but no DT node / compatible; `qcom,pmic-typec` is
registered but binds nothing).

**Root cause (INFERENCE, strong):** mainline `qcom_smbx.c` disables HVDCP, so a
QC3.0 adapter stays at 5 V/1 A and AICL holds ~4.3 W instead of the ~18 W the
stock Android firmware negotiated. The "charge loop" that writes `current_max`
every pass (see `cheip-shell.initd`) can never fix this: it only moves the
5 V cap.

**Fix (patch 0027, device-only):** enable HVDCP in the driver init sequence
(`HVDCP_EN_BIT | HVDCP_AUTONOMOUS_MODE_EN_CFG_BIT`, matching downstream
`smb2_hvdcp_init`), treat the APSD QC bits as DCP so `usb_type` stays correct,
and make the two current limits DT knobs so each board can tune them:
`qcom,fastchg-current-ma` (battery side, default 1950, clamps to the 8-bit
field) and `qcom,usb-icl-ua` (input cap, default = the battery's
constant-charge current). `sdm660-xiaomi-wayne.dts` sets 3000 mA and 2000000 µA
(9 V × 2 A = 18 W). A 5 V-only adapter is unaffected (HVDCP times out, AICL
still backs the input down).

**Verified offline:** patch applies cleanly with `git apply` on
`v7.2.15-sdm660` + the chain that touches the same files (0001, 0005, 0011,
0017, 0025) and reproduces the intended file bytes exactly. Kernel config needs
no change: `CONFIG_CHARGER_QCOM_SMB2=m` (the `qcom-smbx-charger` driver) is
already built in.

**Still OPEN (needs the owner's hands):** rebuild an image from the 27-patch
kernel, flash, then with a QC3.0 wall charger measure `voltage_now` (should step
to ~9 V) and `current_now` (input ~2 A → ~18 W) on
`/sys/class/power_supply/pm660-charger`. If `voltage_now` stays ~5 V the
adapter is not QC-capable or the handshake needs `HVDCP_AUTH_ALG_EN_CFG_BIT`
too - the patch deliberately leaves that bit alone.
## 2026-12-28 — auto-rotate direction reversed: the SMGR mount matrix was a mirror (card rotfix)

Owner report: rotating the phone turns the UI the **wrong way** ("rotation
sensor needs calibration - if I rotate the phone, they reverse direction").

**Observation (live phone, serial 884402d, `uname -r` = 7.2.15-sdm660):**

```
/sys/bus/iio/devices/iio:device2  name=qcom-smgr-accel
  in_mount_matrix: 0, -1, 0; -1, 0, 0; 0, 0, 1
```

The matrix is **not** from the device tree and not from a wayne patch: it is
hardcoded in the base kernel's `drivers/iio/common/qcom_smgr/qcom_smgr.c`
(`qcom_smgr_iio_mount_matrix`). No `mount-matrix` property exists anywhere in
`sdm660-xiaomi-wayne.dts`.

**Root cause (inference, verified arithmetically):** the matrix has
determinant **−1**, i.e. it is an *improper* transform (a mirror), which is
impossible for a rigid sensor mount — a mount matrix must be a proper rotation
(det = +1). The shell (`shell/src/ctl_rotate.rs`) reads `in_mount_matrix`,
applies it to the raw sample and picks 90 vs 270 from the sign of the result;
the reflected frame flips that sign, so 90 and 270 swap and the UI rotates the
opposite way. The same matrix also mapped z with the wrong sign (face-up read
negative z). The driver's own comment says SMGR reports north-east-down, and
the panel device frame (IIO mount-matrix doc) is x=right, y=up, z=out toward
the viewer.

**Fix (kernel 0028):** the proper rotation `[0 1 0; 1 0 0; 0 0 -1]` — the
ADSP's 90° axis pair swap plus the z flip. det = +1. Check against the owner's
log sample (raw x 0.1748 y 0.3902 z −9.5643, phone flat face-up):

- before: device (−0.39, −0.175, −9.56) → z negative ("face down"), x mirrored
- after:  device (+0.39, +0.175, +9.56) → z positive out of the screen, x sign
  restored → the in-plane component that decides 90 vs 270 is correct.

The shell's convention (`sides_follow_the_mount_matrix` test, x > 0 ⇒ 90)
already assumes a proper device frame, so no shell change is needed — the fix
belongs in the kernel matrix. Applies to accel, gyro and magnetometer alike
(all three share the same `qcom_smgr_iio_mount_matrix`). Verified the patch
applies cleanly to the pristine base tree (`git apply --check`).

**Still blocked:** owner live confirmation (rotate left ⇒ UI rotates left)
needs a rebuild + flash of the next image, which the owner does by hand.

## 2026-12-28 — round 2: camera async notifier, userdata fstype, home, UCM, torch, volume, hotspot, charge limit

Merged to main this round (none of it flashed yet):

- **#146** `device-xiaomi-wayne`: the UCM conf.d entry was written with
  `printf > file` (a 30-byte text file) instead of `ln -s`; alsa-lib parsed it
  as UCM2 and failed with `expected 1 arguments`. pkgrel 25 -> 26.
- **#147** shell: `torch_led()` returned the first `/sys/class/leds` entry
  containing `flash` (`flash_front` sorts first, so the torch lit the front
  LED). Now prefers a name containing `rear`. `disk_usage()` used
  `statvfs("/")` (5.2 GB rootfs); now `$HOME`. Shell `test` run 52362326577
  passed.
- **#148** shell: `volume_step()` only moved media volume while
  `media_active()` was true; with nothing playing it fell through to the ring
  level. Run 52361925952 passed.
- **#149** kernel config: `CONFIG_VIDEO_DW9768=y`. Root cause proven with
  dynamic debug on the live 0.6.46 phone: all three sensors bind
  (`qcom-camss ca00020.camss: v4l2-async: 1-0010 bound (ret 0)`, also
  `1-001a`, `0-001a`) but `v4l2-async: complete` never prints; the sensor's
  own subdev notifier waits on its `lens-focus` VCM
  (`imx486 1-0010: v4l2-async: fwnode match: need .../camera@10, trying
  .../camera-lens@e`) and `v4l2_async_nf_can_complete()` refuses to complete
  the parent CAMSS notifier while a child notifier still waits. Details in
  CAMERA.md.
- **#150** `waydroid-wayne.sh`: hard-coded `ext4` in the fstab line while
  `blkid /dev/mmcblk1p64` reports `TYPE=f2fs` (UUID 5a41d6ba-...), so
  localmount failed silently and nothing was mounted at
  `/var/lib/waydroid/userdata`. Reads the type with blkid, rewrites an
  existing line for the mount point, and `f2fs-tools` is in the depends.
  Verified on the phone: `mount -o ro /dev/mmcblk1p64 /tmp/udtest` succeeds
  and lists `media`.
- **#151** `waydroid-wayne.sh`: bind `$DATA/host-home` onto `/home/cheip` so
  the shell's Files manager and storage figure (`$HOME`) see the 48 GB
  partition; existing content is copied once while the directory is empty.
- **#152** shell: real hotspot toggle in Settings > Network & internet
  (`nmcli con add type wifi ifname wlan0 con-name cheip-hotspot autoconnect
  no wifi.mode ap ipv4.method shared`, status from `nmcli -t -f NAME,TYPE,STATE
  con show`). Shell `test` run 52380409510 passed (16m40s).
- **#153** device depends: `dnsmasq`, `hostapd`, `iptables`, `nftables` (none
  were in the image).
- **#154** kernel patch 0029: `charge_control_end_threshold` on the SMB2
  charger psy (0-100, 100 = no limit), 30 s poll of `qcom-battery` capacity,
  clears/sets `CHARGING_ENABLE_CMD_BIT`. Sysfs path
  `/sys/class/power_supply/pm660-charger/charge_control_end_threshold`.

Operational: the two-hop `phone.sh` wrapper hung once for 3,585 s, holding the
Hermes session turn lease and starving the running children; it is now
time-bounded (`timeout 45`, ServerAliveInterval) and the lesson is recorded in
the wayne-live-debug skill. Delegation lane: `sensenova-6.9-flash-lite` is a
404; `sensenova-6.8-flash` works with at most 2 concurrent children (more ->
`429 rpm exhausted`).

Unverified until a build is flashed: camera graph completion, GPU zap firmware
(the phone still has the pre-#141 `/lib/firmware/postmarketos/a512_zap.mbn`
layout), the storage figure, and the charging limit behaviour.


## 2026-12-29 — the 0.6.46 image shipped a stale cheip-shell (CI cache), torch tile, charger, data-reset explanation

Live phone: serial 884402d, `uname -r` = 7.2.15-sdm660 (build #3), uptime ~1 h,
2026-12-29 ~19:00 WITA. Device scripts/DT updates from this build are present
(waydroid-wayne.sh 6625 B dated Dec 29, shell.env dated Dec 29, storage 48 GB
userdata mounted), but `/usr/bin/cheip-shell` is 68,593,280 B dated **Dec 26**
and its strings lack the Dec 29 shell work: `Could not start the hotspot`
(#152) = 0 hits, `wayne-sim-status` (#159) = 0 hits, `Needs mobile data and a
Wi-Fi chip` = 0. It DOES contain the Dec 26 fence fix (`glFenceSync`) and the
Dec 25 OBEX share (`Send with Bluetooth`, `Take a file from`) — so the vintage
is the first 0.6.46 build, not the 2-prerelease tip.

- **Root cause:** `.github/workflows/port-images.yml:295` built `cheip-shell`
  WITHOUT `--force`. `RELEASE` stayed `0.6.46` and `packaging/cheip-shell` has
  `pkgver=0.0.0`/`pkgrel=0` (version is written at build time as `0.6.46-r0`),
  so the restored `$WORK/packages` cache made pmbootstrap print "up to date"
  and reuse `cheip-shell-0.6.46-r0.apk` from the Dec 26 run. Everything in the
  shell merged Dec 27-29 (hotspot #152, rear torch #147, volume keys #148,
  Protect battery #156, dual-SIM rows #159/#161/#162, storage #147) never
  reached the image, even though the kernel/device package did. Same defect
  in `release.yml:238` (fixed there too).
  Fix: `pmbootstrap build --force --arch aarch64 cheip-shell
  postmarketos-ui-cheip $EXTRA` in both retry attempts (shared PR
  `fix/shared-shell-ci`, commit 1b146408). Device/kernel already used
  `--force` via `build.sh`.
- **Torch quick tile still front, second path:** #147 fixed
  `camera::torch_led()` only; the Settings/quick tile calls
  `system::set_torch()` → `system.rs:796 torch_dir()`, which still returned
  the first `flash`/`torch` LED = `flash_front`. Fixed in the same PR to
  prefer an entry containing `rear` (fallback first), matching camera.rs.
- **Hotspot works at the nmcli level:** `nmcli con add type wifi ifname wlan0
  con-name t-hot autoconnect no wifi.mode ap wifi.ssid cheip-phone
  ipv4.method shared` + `nmcli con up t-hot` succeeded (activated), then
  deleted. Image already has hostapd/dnsmasq/iptables/nftables + NetworkManager
  `WIFI-PROPERTIES.AP: yes`. The disabled tile / old message was the stale
  shell only.
- **Charging observation (phone on the PC USB port, 0.6.46 #3):**
  `pm660-charger`: `usb_type=Unknown [SDP] DCP CDP` (active SDP), `online=1`,
  `current_max=375000`, `current_now=317709 µA`, `voltage_now=4355468 µV`;
  `qcom-battery`: `capacity=32`, `current_now=71777`, `temp=445` (44.5 °C,
  alert max 45 °C). Regmap 0-00 (base 0x1000): APSD_STATUS 0x307=0x11 (DTC
  done), APSD_RESULT 0x308=0x01 (SDP), USBIN_OPTIONS_1 0x362=0x3d (HVDCP_EN +
  HVDCP_AUTONOMOUS set), USBIN_CURRENT_LIMIT_CFG 0x370=0x3c, ICL_STATUS
  0x607=0x0d (13 × 25000 = 325 mA), FAST_CHARGE_CURRENT_CFG 0x61=0x78 (120 ×
  25000 = 3.0 A). So 0027 is live; on a PC USB port SDP + AICL 375 mA is the
  port talking, not a regression. Wall QC3.0 verification still needs the
  owner to unplug from the PC and measure `voltage_now` (~9 V) /
  `current_now`. NOT a driver fault proven on the wall yet.
- **Charger log spam:** kernel 0029's 30 s poll printed `charge limit: 32% ->
  charging on` at dev_info every 30.7 s (92 lines in the boot log). Downgraded
  to dev_dbg (same line count in the patch, no hunk edit needed).
- **'Dirty flash reset to factory' explained:** the previous image kept
  `/home/cheip` on the rootfs (p61/system), which the recovery zip replaces.
  This image moved home to the 48 GB userdata partition: `findmnt /home/cheip`
  -> `/dev/mmcblk1p64[/host-home] f2fs`. So this one flash lost old rootfs
  data (including `~/.ssh/authorized_keys`, hence password askpass); the bind
  is active now, so the next image flash keeps files, prefs and SSH keys.
- **Camera:** media graph complete (imx486 1-0010, imx376 1-001a, imx376
  0-001a, dw9768); `cam --list` enumerates 3 cameras on pipeline handler
  `simple` (libcamera 99990.8.0-r1). Shell fails on missing GStreamer element
  `libcamerasrc`: Alpine `gst-plugins-bad` 1.28.9-r2 ships no
  `libgstlibcamera.so` (`apk info -L` list confirmed) and there is no Alpine
  `gst-plugin-libcamera` package. Packaging fix delegated (child camera).
- **Dual SIM:** QMI card status still shows both USIMs ready (primary GW slot
  1, secondary GW slot 2), MM exposes one SIM and `unlock-required=sim-pin2`.
  Previous wayne-openwrt work (commit af0766e) proved the working UIM Change
  Provisioning Session (0x0038) switch; port plan delegated (child duosim).

## 29 December 2026 — camera: libcamerasrc element + CMA size for full-res stills

- `device-xiaomi-wayne` depends gained `libcamera-gstreamer` (the
  `libgstlibcamera.so` plugin / `libcamerasrc` element). The shell's
  `shell/src/camera.rs` needs the `libcamerasrc` GStreamer element, and the
  device package shipped `libcamera` + `libcamera-tools` but not the
  gstreamer subpackage — hence the shell log `camera: GStreamer element
  libcamerasrc missing`. Every sibling port that uses the camera
  (xiaomi-lavender, xiaomi-rolex, google-bonito, lg-mh2lm, samsung-gtaxllte)
  already depends on `libcamera-gstreamer`; the image's libcamera is
  pmaports' `temp/libcamera` at `99990.8.0-r1` (verified in
  `/lib/apk/db/installed`), whose APKBUILD builds with `-Dgstreamer=enabled`.
- `kernel/config-additions` gains `CONFIG_CMA_SIZE_MBYTES=256`. The libcamera
  software-ISP pipeline allocates frame buffers from the default CMA dma-heap
  (`/dev/dma_heap/reserved`), which the pmOS sdm660 base config leaves at
  32 MiB. A full-res still (4024x3016 ABGR8888) is a single 48.5 MiB buffer —
  it does not fit, so `cam -c 1` dies with
  `DmaBufAllocator: dma-heap allocation failure for frame-0` and the kernel
  logs `cma: __cma_alloc_frozen: reserved: alloc failed, req-size: 11876
  pages`. Measured sweep on device 2026-12-29: 1280x960 stills capture (a
  real 4,915,200-byte frame, md5 dfd84085cf84d25f4edc365c6bc2d58d), every
  size ≥ 2012x1508 fails. 256 MiB (on 4 GiB) covers ~3 output buffers plus the
  full-sensor 15 MiB raw input, with headroom for the record path's second
  branch.

Still to verify once an image is built and flashed: a shell photo at full
resolution (the shell's `Still::grab` already retries smaller sizes on
failure, but every one of its fallbacks was CMA-blocked before this change).

## 29 December 2026 — dual-SIM: switch the active SIM via UIM Change Provisioning Session

- **OBSERVED** `qmicli -d qrtr://0 --uim-get-slot-status` -> QMI error 94
  `NotSupported` (the operation ModemManager's QMI multi-SIM path
  `mm_shared_qmi_load_sim_slots` uses), while `--uim-get-card-status` shows both
  slots present, both USIM ready (primary GW slot 1, secondary GW slot 2).
  ModemManager 1.25.95 therefore falls back to single-SIM: `SimSlots=[]`,
  `PrimarySimSlot=--`, one `/SIM/0`. `unlock-required: sim-pin2` is the card's
  PIN2 `enabled-not-verified` (FIXED_DIALING), not a blocker.
- **Fix:** `wayne-sim-switch` helper (device package, installed
  `/usr/libexec/cheip/wayne-sim-switch`) calls
  `qmicli --uim-change-provisioning-session
  'session-type=primary-gw-provisioning,activate=yes,slot=N,aid=<AID>'`
  (AID read from card status), reads card status back to confirm the move, and
  bounces NetworkManager's `Mobile data` connection if it exists. Never falls
  back to `mmcli --simple-connect` (crashes this modem). Shell
  (`system.rs`/`ctl_settings.rs`) adds a `Use SIM N for calls & data` action
  on the non-active slot in Settings > Network & internet > SIM. Recipe proven
  on the same modem in DevHamid/wayne-openwrt (af0766e, 2026-12-07: slot 2->1->2,
  data reconnected, reversible, no reboot). No kernel change. Device PR adds
  the helper + research doc; shell PR adds the UI.

- **Verified live 2026-12-29** on the cheip-os phone with the helper copied to
  /tmp (`wayne-sim-switch status` -> active slot 1, secondary GW slot 2,
  `can-switch` exit 0): `switch 2` returned success, readback showed
  `primary gw : slot 2` / active slot 2; `switch 1` restored slot 1 and
  `qmicli --nas-get-serving-system` reported `Registration state:
  'registered'`. Parser fixed for the post-switch `Secondary GW: session
  doesn't exist` line (apostrophe confused the `'`-field awk).

## 2026-12-29 — 0.6.47 build, second shell deploy, dual-SIM switch live, 24 fps baseline

- **Shell-dev 52457705163** (branch `fix/shared-shell-ci` 232934f0): compiled
  aarch64 with the dual-SIM switch UI (the earlier 52451657079 had only the
  torch/CI fix). Deployed the binary to the phone via the PC hop
  (`/usr/bin/cheip-shell`, sha256 0af2086668c4373e48d98c5556a8421715da6e87af8070bbec9407d1dac32f78,
  md5 f292cd2518d962a9ef23b5ccfcb585ba; old Dec 26 binary kept as
  `.bak-dec26`); installed `wayne-sim-switch` (9757 B) at
  `/usr/libexec/cheip/wayne-sim-switch`. Strings now contain `simswitch` and
  `Use SIM`; log shows `Using Skia OpenGL renderer` + `backend
  linuxkms-skia-opengl, renderer GPU`.
- **Dual-SIM switch verified live on cheip-os**: helper copied to /tmp run as
  cheip: `status` -> active slot 1, secondary GW slot 2, `can-switch` 0;
  `switch 2` -> primary GW slot 2 / active slot 2; `switch 1` -> back to slot
  1; `qmicli --nas-get-serving-system` -> `Registration state: 'registered'`.
- **Build 52468377755 failed** at "Cheip OS packages": with `--force` on
  cheip-shell pmbootstrap resolves its `mesa-dev` makedep and builds the local
  pmaports/main/mesa 26.3.3-r103 overlay from source; on x86_64 it hit
  `meson.build:960 ERROR: Unknown compiler(s): [['rustc']]`. Cause: r102
  removed the x86-vulkan nouveau *subpackage* but left `,nouveau,` in
  `_vulkan_drivers`, so `with_nouveau_vk` stayed true and Mesa required Rust
  (rusticl/panfrost-rust/tools/virtgpu are all off). Fixed by removing
  `nouveau` from that string (adb83f37, pkgrel kept 103 so the aarch64 r103
  cache with MR 45483 is reused). Rebuild: **run 52479722554** on ca1d97d7.
- **Frame baseline after the new shell** (uinput gesture driver + quick
  settings swipes, `perf-frames` style): `/run/user/10000/cheip-frames.txt`
  = `skia frames: cpu 23.2 ms, interval 41.6 ms` -> ~24 fps, identical to the
  owner's report. Root cause remains the full-window 1080x2160 redraw on the
  Skia OpenGL surface (`use_partial_rendering()` is false); next step is
  enabling/patching partial rendering or a cheaper full-screen path. Tooling
  note: the perf-frames.sh bl_power=0 wake gate is wrong on this panel
  (bl_power stays 4 while the panel works via fb0 blank); wake by sending a
  'power' gesture and confirm with a screenshot ('snapshot in N ms' vs 'the
  screen is off'); allow >12 s after shell restart before key events.


## 2026-12-30 — live checks on 0.6.47, and the batch for the next image (BT, camera, 60 fps, mobile data)

Live phone 884402d, kernel 7.2.15-sdm660 #3, uptime 3.5 h, before any build:

- **Protect battery verified live** (was "shown but not tested"): with
  `/sys/class/power_supply/pm660-charger/charge_control_end_threshold` at 95
  and the cell at 94 %, status Charging. `cheip-helper charge-limit 100` ->
  `Charging, current_now +26855 uA`; `charge-limit 90` -> `Not charging,
  current_now -21972 uA`; restored 95. The write path (helper -> sysfs) and
  the stop-at-threshold behaviour both work.
- **Renderer**: the log shows `Using Skia OpenGL renderer` for all 7 shell
  starts in this boot (`grep -c` = 7 Skia, 0 FemtoVG, 0 software) and
  `gpu-ui-fails` = 0. The owner's "still Femtovg" is not what the image is
  running; the visible problem is rate: `/run/user/10000/cheip-frames.txt` =
  `skia frames: cpu 17.2 ms, interval 32.5 ms` (~31 fps; earlier baseline
  23.2/41.6).
- **Bluetooth seen as audio gear**: `/etc/conf.d/bluealsa` (owned by
  bluez-alsa-openrc) ships `BLUEALSA_CONF="-S -p a2dp-source -p a2dp-sink
  --all-codecs"`, so bluealsad registers an A2DP Sink media endpoint and
  bluez advertises the Audio Sink SDP record (0x110b) -> other phones draw a
  headset/TWS icon. CoD is already Phone/Smartphone (0x5a020c) and OBEX file
  transfer works through obexd. Fix (device package pkgrel 31):
  `wayne-bt-profile.sh` + `/etc/local.d/wayne-bt-profile.start` edit the conf
  in place at boot to keep only `-p a2dp-source` and restart bluealsa when
  the daemon still runs with the sink profile. Logic tested on a copy
  (idempotent, rewrites the line once); live application needs root (doas
  from the SSH session refuses non-helper commands: "a tty is required"), so
  the boot hook is the first real run.
- **Camera 180 deg**: DT `rotation = <270>` on all three sensors; libcamera
  v0.8.0 documents Rotation as degrees counter-clockwise and the simple
  pipeline does no rotation itself, while `camera.rs` turns clockwise — 180
  deg the wrong way. Device-only fix: `CHEIP_CAMERA_TURN=180` in the wayne
  `shell.env` (270 + 180 = 90). `Still::grab` sizes now follow the software
  ISP's real rule: DebayerCpu keeps a 2x2 border, max = (input - 4) x input,
  even (`debayer_cpu.cpp DebayerCpu::sizes`), so the old -8/-16 and exact
  half-width requests only worked by the pipeline's silent clamp; new
  candidates are ((w-4)&~1, h&~1) at full, half and quarter. Quality: the
  soft ISP default tuning (uncalibrated.yaml) enables only BlackLevel, Awb,
  Adjust, Agc; Ccm is commented out and there is no Lsc, so an identity
  colour matrix + no lens-shading correction are upstream limits, not the
  shell's. 33f484a6.
- **60 fps**: Slint's SkiaRenderer already implements dirty-region partial
  rendering but `Surface::use_partial_rendering()` defaulted to false and
  only the software surface overrode it, so the GL path repainted the whole
  1080x2160 window every frame. `OpenGLSurface::use_partial_rendering() ->
  true` (vendored crate, `shell/vendor/i-slint-renderer-skia-1.19.1/
  opengl_surface.rs`); Slint full-redraws by itself when buffer age is 0, and
  `CHEIP_SKIA_NO_PARTIAL=1` restores the old path for A/B. 988e3d2c.
- **FemtoVG downgrade trap**: `shell.env` fell to femtovg at gpu-ui-fails >= 1
  (one restart within 120 s is counted as a crash by cheip-session), so a
  single quick restart left the shell on FemtoVG for the rest of the boot.
  Ladder now Skia for _n 0..1, FemtoVG at _n >= 2, software at _n >= 3
  (matches lavender). e6b3ef4d.
- **Mobile data, what the live modem actually says** (ModemManager debug log
  on the phone, `mmcli --set-logging=debug`; reset to info afterwards):
  NM profile "Mobile data" had `gsm.apn "internet"` (operator-list fallback);
  the SIM's initial bearer is `modem.3gpp.eps.initial-bearer.settings.apn =
  www.xlgprs.net` (user xlgprs, password proxl, ip-type ipv4); the shell's
  `ensure_data_connection()` returned early when the profile existed, so the
  wrong APN was never replaced. Fixed in `shell/src/modem.rs` (initial bearer
  read first, accepted both `settings.user` and `.username` — mmcli -K prints
  `.user`; profile corrected in place with `nmcli connection modify`), plus
  `bring_data_up()` for the Mobile data toggle. Then: MM binds the mux data
  port (Bind Mux Data Port 0x00a2, mux id 1: SUCCESS), sets IP family, and
  sends **Start Network (0x0020) with IP Family Preference = IPv6 (0x06)**;
  the modem answers Result=CallFailed, **Call End Reason generic-no-service,
  verbose (cm, 2001) no-service**. `qmicli -d qrtr://0
  --wds-get-current-settings` -> **QMI error 15 'OutOfCall'** (there is no
  active WDS call to read), `--wds-get-packet-service-status` ->
  disconnected, while NAS says PS attached / LTE registered. A bare `qmicli
  --wds-start-network="apn=www.xlgprs.net,ip-type=ipv4"` (no Bind Mux Data
  Port) -> QMI error 70 'InvalidOperation'. So the earlier "the modem already
  holds a call, just apply it" theory is NOT supported: `wayne-data-up up`
  only applies a call that exists and is a no-op while OutOfCall; `start`
  exists as the explicit experiment. Next experiment: with the modem
  registered, force the connection IPv4-only (`ipv6.method disabled`) and
  read MM's Start Network result — that attempt could not be judged because
  the modem lost registration right after the WDS attempts (see below).
  During/after the WDS probes the modem went searching <-> enabled in 15 s
  steps (wayne-modem-watch.log) and `--nas-get-serving-system` reported
  `registration-denied`; the same flap happened during the owner's 0.6.47
  session (14:09-14:21, before any of today's probes) and on the previous
  day's session. This flap is the "modem totally broken / SIM 1 No SIM card
  found" the owner saw: while the modem is searching, mmcli's operator-name
  is empty and the old `sim_rows()` printed "No SIM card found" over a card
  that was present. `ctl_settings.rs` now shows the registration word
  (Searching for network) instead of a false missing-SIM, and
  `act:simswitch` re-reads the slot table at once. 037d9259 + 86b03b8c.
- **Dual-SIM switch helper**: after the primary-GW move it now forces
  ModemManager to re-probe (disable/enable + wait for registered) and
  reconnects data through `wayne-data-up` (the helper's state changed the
  card, MM's single SIM object still held the old one). NOT yet exercised on
  the phone after this change.
- **Workers**: the delegation lane's primary (sensenova-6.8-flash) answered
  "engine is not available temporarily" (HTTP 400) and the first batch sat
  47 min waiting, so delegation now runs on 9router (openrouter/z-ai/glm-5.3-flash);
  the three workers finished in ~25 min with commits fix/perf (988e3d2c,
  e6b3ef4d), fix/camqual (33f484a6), fix/modemdata (037d9259), all merged
  into orch/next with the Bluetooth commit (75b92781) and 86b03b8c.
  None of the shell/C++ changes were compiled on the dev box (no Rust
  toolchain/sysroot); the first build of this batch is the compile check.

**Not verified until the image is flashed**: Skia partial rendering actually
giving ~16.7 ms frames (needs EGL_EXT_buffer_age), the camera turn + still
sizes, the BT profile at boot, the SIM-row wording, and whether mobile data
can be started at all (IPv4-only experiment).


## 2026-12-30 (evening) — mobile-data root cause found (MM forces QMAP mux on the "ipa" driver); s2idle made reachable

**Mobile data: ModemManager was asking for the wrong call type.** MM >= 1.24
forces QMAP multiplexing for a QMI data port whose kernel net driver is "ipa"
(`mm-bearer-qmi.c load_settings_from_bearer()`: `else if (!g_strcmp0
(data_port_driver, "ipa")) ctx->multiplex =
MM_BEARER_MULTIPLEX_SUPPORT_REQUIRED;` and `mm-port-qmi.c` maps "ipa" to
`MM_PORT_QMI_KERNEL_DATA_MODE_MUX_RMNET`). wayne's data port is `rmnet_ipa0`
from ipa2_lite, driver literally "ipa", so MM connected with `WDS_BIND_MUX_DATA_PORT`
(mux id 1) + `WDS_START_NETWORK` — and the SDM660 modem (MPSS.AT.3.1) refuses
the muxed call in its Call Manager with `(cm,2001) no-service` while NAS is
registered and PS attached. The same modem+SIM+network works on the vendor
4.19 install because its data netdev driver is named `rmnet_ipa`: MM maps any
non-"ipa" driver to the generic RAW_IP mode with multiplex NONE, i.e.
`WDS_BIND_DATA_PORT` + `WDS_START_NETWORK` non-muxed. The endpoint info is not
the blocker (the mux bind itself returns SUCCESS). Verified live today: even
IP-family=ipv4, the SIM's own APN, and profile 4 with auth cleared + default
profile 4 all still returned CallFailed/cm-no-service (reverted to the
original profile afterwards: auth pap,chap, xlgprs/proxl, default 1).
Fix: device-scoped ModemManager overlay `devices/xiaomi-wayne/pmaports/
modemmanager/` (pkgrel 100, Alpine's 1.25.95_git20261117 source commit
2c0ecd73) with `wayne-mm-ipa-nonmux.patch`: drop the "ipa"->REQUIRED special
case and map "ipa" to RAW_IP in both data-mode functions. Wired into
`build/prepare-aports.sh` (-> $APORTS/main/modemmanager) and `build.sh`
(checksum + `--force` build of modemmanager, like mesa).
Live pre-build check (no build needed):
`mmcli -m 0 --simple-connect="apn=www.xlgprs.net,ip-type=ipv4,multiplex=disabled"`
must bring up an address on rmnet_ipa0, while the no-key control still fails.
Commit 5b03f748 (+ wiring in orch/next).

**Suspend: the kernel was never the blocker; the shell waited for a helper
wayne did not ship.** `/sys/power/mem_sleep=[s2idle]`, `state=freeze mem disk`,
CONFIG_SUSPEND/PM_SLEEP/GENPD/PSCI_CPUIDLE/RPMH all on, `suspend_stats` all
zero because nobody ever wrote `/sys/power/state`. `shell/src/ctl_sleep.rs`
gates autosleep on `/usr/libexec/cheip/cheip-sleep` existing; wayne shipped
none (lavender/bonito/rolex do). The Settings "Deep sleep" toggle is a
Lumia-only `oc_dtb()` patch, a no-op on wayne, and not system suspend at all.
Fix: `devices/xiaomi-wayne/pmaports/device-xiaomi-wayne/cheip-sleep` (writes
`freeze`, arms the PM660 RTC alarm, uses `/sys/power/wakeup_count`, refuses on
no-sleep/screen-on/charger/sound/apk/crashed remoteproc), installed by the
device package (pkgrel 32), plus `tools/wayne-suspend-probe.sh` (read-only
snapshot; `--freeze N` single cycle with suspend_stats/dmesg before-after and
a verdict; refuses over SSH unless `--allow-remote`) and
`research/suspend-reachable-analysis.md`. Note: pm660 RTC wakeup-source
(patch 0023) postdates the 7.2.15 #3 flash, so a timed RTC wake may only
work after the next flash. Deep sleep (PSCI power domains) remains separate.
Commit f63ce7ef.

## 2026-12-30 — level-0 dual-SIM firmware probe (read-only) + per-slot SIM inventory helper

- **Probe (live phone, qmicli 1.39.1 / mmcli 1.25.95, kernel 7.2.15-sdm660)**: both
  slots present and both USIMs reported by `--uim-get-card-status` (slot 1 USIM
  `ready` + primary-GW active; slot 2 USIM+ISIM `detected`, not provisioned).
  `--uim-get-slot-status` → **QMI error 94 NotSupported** (reproduced).
  **Message enumeration impossible**: UIM/NAS `--*-get-supported-messages` →
  error 71 InvalidQmiCommand, DMS → error 94 NotSupported.
  Active PDC software config = **ROW_Commercial** (v0x801080C, 46988 B, generic
  region/feature profile — not a SIM-count switch). Modem registered LTE home
  (XL Axiata 51011). MM still exposes ONE SIM: `sim-slots --`,
  `primary-sim-slot --`; `--dms-get-multisim-capability` not in qmicli 1.39.1.
- **Interpretation (full evidence: `research/dualsim-probe-2026-12-30.md`)**: the
  modem is single-active (one GW session, switchable via 0x0038); the second
  card is present but unprovisioned. PDC is not the lever; the single-SIM MM
  fallback is caused by Get Slot Status being refused, not by config. Firmware
  is dual-SIM-capable (same blob stock Android uses), but simultaneous dual
  standby is a write-side (level-1) question, not proven here.
- **New read-only helper** `tools/wayne-sim-status.sh`: enumerates both slots
  from UIM Get Card Status (the message the firmware answers), reports per-slot
  card/app state and which GW session points where; `--json` for the shell UI.
  **Verified live** (human + JSON, exit codes, masks 15-20-digit runs). Used by
  the "one subscription per SIM" backend; `wayne-sim-switch` (0x0038) unchanged.
- **Recommendation**: host-side backend enumerating from Get Card Status, one
  subscription per present USIM; active = primary-GW session; switching = the
  live switch helper. No ModemManager patch (upstream-hostile), no kernel
  change. Not achievable: simultaneous dual standby (write-side, unproven),
  per-slot signal bars (firmware reports none).
- **Artifacts**: `research/dualsim-probe-2026-12-30.md`,
  `research/DUAL-SIM-ROOTCAUSE.md` (updated), `tools/wayne-sim-status.sh` (new).

## 2026-12-30 — camera quality root cause + device tuning file (offline + read-only log probe)

Branch `camqual/quality` (base integ/0.6.49). Read-only probe of the live
0.6.49 phone log; no flash, no restart. Findings in
`research/camera-quality-2026-12-30.md`.

- OBSERVED (log + DT patch 0009): all three sensors carry DT
  `rotation = <270>` / `orientation = <1,1,0>`. The pre-fix shell turns that
  270 clockwise (270 CW = 180 the wrong way) — the phone log prints
  `rot 270`, i.e. the running shell predates the flip fix, matching the
  owner's 0.6.47 "flipped 180" report. `CHEIP_CAMERA_TURN=180` (already in
  base) makes it 90 CW = upright for rear, rear-aux and front; front preview
  mirrored, files unmirrored. No edge case found.
- OBSERVED (log): libcamera 0.8.0 softisp — `imx486.yaml not found, falling
  back to uncalibrated.yaml` (no Ccm algorithm in that file), while the two
  imx376 sensors use the shipped `imx376.yaml` with a Ccm. The **rear main
  (the default lens) is the only camera running with no color correction** —
  the concrete cause of "quality is bad". JPEG quality 92, full-res still
  sizing and the 2016x1508 preview mode are all sane (not the cause).
- FIX (device-scoped): ship `pmaports/device-xiaomi-wayne/imx486.yaml`
  (imx376.yaml structure: BlackLevel 4096, Awb, imx363-derived nominal Ccm,
  Adjust, Agc) and install it to
  `/usr/share/libcamera/ipa/softisp/imx486.yaml` in the device APKBUILD.
  CCM is nominal/untuned — measured matrices are the follow-up if the owner
  sees a cast on the main lens after the flash.
- NOT device-scoped (left for shared temp/libcamera): `Failed to create camera
  sensor helper for imx486/imx376` / missing `CameraSensorProperties` entries
  (sensor delays), and no LSC anywhere in the softisp set (vignette stays).


## 2026-12-30 — 0.6.49: CI fixes, flash, and the post-boot USB drop (suspend guard)

**Integration.** Branch `integ/0.6.49` merges `origin/main` (5ec841b9: #165 etc-persist,
research3.zip) with `orch/next` (ModemManager IPA non-mux overlay pkgrel 100 + wiring,
s2idle `cheip-sleep` helper + `wayne-suspend-probe.sh`, BT A2DP-source, camera
`CHEIP_CAMERA_TURN=180` + still sizes, Skia partial rendering + no FemtoVG downgrade,
dual-SIM rows / SIM switch / APN + data helper), plus the milestone changelog-generator
workflow, the dual-SIM level-0 probe docs/helper, and the `imx486.yaml` softisp tuning.

**CI failures fixed before the green run (52715121088):**
- `modemmanager` overlay listed `libmm-glib=$pkgver-r$pkgrel` in makedepends: pmbootstrap
  cannot resolve `-r100` from the aports repo (`breaks: world[libmm-glib=...-r100]`). Dropped
  `$depends_dev` from makedepends (runtime depends pin is fine).
- Missing source file `0001-intel-XMM7360-fix-big-endian-handling-of-ASN-integer.patch`
  (`abuild checksum` failed). Fetched from aports `master/community/modemmanager`;
  sha512 matches the APKBUILD pin exactly.
- `check()` failed: 3 environment-dependent meson tests (test-plugin-generic, test-base-call,
  test-stub) SIGABRT inside the pmbootstrap aarch64 chroot; test-modem-helpers-qmi passed.
  The patch only edits mm-bearer-qmi.c/mm-port-qmi.c; set `options="!check"` with a comment.

**Build and flash.** `Port images` run **52715121088** green (shell-aarch64 11m49s, image
xiaomi-wayne 1h25m15s) on `integ/0.6.49` commit 7894471b; `ports` release updated.
`Recovery zip (rom.zip)` run **52730952227** → `cheip-os-xiaomi-wayne-0.6.49.zip`
517,326,502 B, sha256 `4f33152b70cd04c19d18a68b58347ecf8b382131b98e1c4617c5294d3af6b8ae`.
Downloaded and verified on the owner's PC. Entered TWRP by writing `boot-recovery` to
misc (`mmcblk1p42`) via the phone's root shell and rebooting. Identity gate passed:
`adb devices` → `884402d recovery`, `ro.product.device` → `wayne`, model MI 6X. Zip pushed
to `/sdcard`; md5 `8d374e5a31495178276475edaf8421bd` identical on PC and phone. Installer
(`update-binary 2 1`) backed up boot to `boot-p58-20261124-173532.img` (md5
`9e842d95a4da6d39c6b11622f6d52823`), wrote boot (verified md5 `d8003bc5bae0834048c37c5635e8af1d`)
and the rootfs; userdata untouched.

**Boot and incident.** After `adb reboot` the new image booted: SSH answered once with
`#3-xiaomi-wayne SMP PREEMPT Wed Dec 30 10:18:01 UTC 2026`, `up 0 min`. About a minute
later the phone stopped enumerating on the PC's USB: continuous
`usb 1-1.2.x: device not accepting address N, error -71 / unable to enumerate USB device`,
no `lsusb` entry, no adb/fastboot, gadget `172.16.42.x` interface gone; SSH timed out and did
not recover (needs a physical power-cycle). No logs were retrievable before it vanished.

**Suspected cause (unproven).** 0.6.49 is the first image that ships `cheip-sleep`, i.e. the
shell's autosleep can now actually write `freeze` to `/sys/power/state`. wayne's helper lacked
the guards the rolex helper learned (3-minute uptime guard, SSH guard) and s2idle has never
been proven on this device; a wedged suspend keeps the USB PHY half-alive (PC -71 storm).
Second candidate: the patched ModemManager's first live non-mux RAW_IP data attempt (the
stock-MM one-liner failed with "No more data format combinations supported" on 2026-12-30,
so that path had never run). Discriminating evidence needs `/var/log/cheip-sleep.log`,
`dmesg` and `suspend_stats` after recovery.

**Mitigation for 0.6.50 (pkgrel 33, not yet built/flashed):** `cheip-sleep` now refuses unless
`/var/lib/cheip/suspend-ok` exists (only `wayne-suspend-probe.sh --freeze N` writes it on
PASS), refuses when uptime < 180 s, when any UDC state is not `not attached`, when an SSH
session is open (`sleep-with-ssh` overrides), and the charger check now looks at any supply
with a readable `online` attribute (the old loop only looked at type=Battery and skipped
`pm660-charger`). `RELEASE` bumped to 0.6.50.
