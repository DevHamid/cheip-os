# Wayne parity audit

Audit of every existing document in `devices/xiaomi-wayne`, consolidated into one
matrix. Written 2026-12-18. No phone was reachable during this audit, so every
device-level row is marked "unproven on device" where the evidence is not already
a recorded on-device observation.

## Sources read

`README.md`, `TECHNICAL.md`, `PROGRESS.md`, `FEATURES.md`, `ASSESSMENT.md`,
`CONFLICTS.md`, `MODEM.md`, `WIFI.md`, `CPUFREQ.md`, `DEBUG-RUNBOOK.md`,
`CHANGELOG.md`, `device.json`, the board cards WAY-001..WAY-028, and
`research/{README,RESEARCH,EVIDENCE,PMAPORTS-ANALYSIS,CHECKLIST,WORKFLOW,AGENT-RUNBOOK,idle-states-sdm630,AGENT,HOWTO-AND-CAVEATS}.md`.

## Status vocabulary

- **works** - observed functioning on the phone (or, for storage, on the flashed image).
- **built-only** - the code/config/image exists and has been inspected, but the function has not been exercised.
- **port-needed** - the missing piece is a driver or driver integration, not a config line.
- **blocked** - depends on another area that is not done, or on a resource we do not have.
- **impossible** - no realistic path on this hardware or stack.
- **unknown** - nobody has looked yet; no evidence either way.

Rows are ordered by the fix order in `research/AGENT-RUNBOOK.md` section 3.

## Matrix

| Card id | Feature | Status | Evidence (file + section or run) | Already done (one line) | Next concrete step | Offline? | Phone? |
|---|---|---|---|---|---|---|---|
| WAY-001 | Display | works | PROGRESS.md 2026-12-17 "first real boot"; CHANGELOG.md 17 Dec evening; WAY-001 closed | DSI panel, backlight and DRM console render; the getty drop-in shows a login prompt | Compare colour and burn-in with the Android baseline | no | yes |
| WAY-002 | USB | works | PROGRESS.md 2026-12-15 (gadget created); 2026-12-17 (SSH debugging); 2026-12-18 boot-only test (gadget pings, SSH closed) | dwc3/UDC and the USB gadget enumerate at 172.16.42.1; SSH worked on the flashed image | Restore SSH or attach a serial console, then check typec role and charging | no | yes |
| WAY-028 | Device info and storage | works | WAY-028 closed; PROGRESS.md 2026-12-17 (rootfs mounted from pmOS_root) | Model, SoC, RAM and eMMC visible; rootfs mounts from the system partition | None; keep as a regression check | no | no |
| WAY-003 | Firmware loading | built-only | WAY-003 card (01-ready, L1); PROGRESS.md 2026-12-17 (a530_pm4.fw, regulatory.db); CHANGELOG.md 17 Dec evening | WCN3990 firmware and msm-firmware-loader work; regulatory.db and bluez were added | Collect every "Direct firmware load failed" line and map it to a package; fix a530_pm4.fw first | yes | yes |
| WAY-001 | Touch | works | PROGRESS.md 2026-12-15 (novatek-nvt-ts, nt36672a-ts); CHANGELOG.md 15 Dec; WAY-001 closed | Novatek NT36672A touch binds and registers an input device | Multitouch, edges and corners against the Android baseline | no | yes |
| WAY-004 | Buttons | unknown | WAY-004 card; CHECKLIST.md B tile 15 ("Likely"); no device report | Nothing beyond the expected gpio-keys/pwrkey/resin path | `evtest` POWER, VOL+ and VOL- on the device | yes | yes |
| WAY-005 | Wi-Fi | works | PROGRESS.md 2026-12-17 later (scan on both bands); CHANGELOG.md 17 Dec evening; WIFI.md section 5 | ath10k_snoc, WCN3990 firmware, `wlan0` and scanning on 2.4/5 GHz; wpa_supplicant service fixed | Verify association, DHCP and a download; recheck regulatory domain | yes | yes |
| WAY-006 | Bluetooth | built-only | PROGRESS.md 2026-12-17 (hci0 present, bluez missing); CHANGELOG.md 17 Dec evening | hci_qca probes and hci0 exists; the bluez daemon is now in the image | Boot 0.6.42, `bluetoothctl list`, pair a headset | yes | yes |
| WAY-007 | Modem control | works | PROGRESS.md 2026-12-17 (remoteproc up, IMEI read); MODEM.md "Control plane"; PROGRESS.md 2026-12-18 (DMS unit preset) | Remoteproc, QRTR/QMI DMS/UIM, ModemManager packaged, DMS-online recovery unit | Confirm the DMS unit ran and `mmcli -L` sees a modem object | no | yes |
| WAY-008 | Mobile data | port-needed | MODEM.md Verdict; FEATURES.md mobile-data row; PROGRESS.md 2026-12-18 IPA test; TECHNICAL.md IPA sections | IPA v2.6L driver binds, setup completes, BAM/SMMU fault fixed | Find why no rmnet/wwan netdev is created; load IPA from initramfs, no remoteproc stop/start | yes | yes |
| WAY-009, WAY-027 | Calls / SMS / VoLTE | blocked | MODEM.md "Order of work"; CONFLICTS.md row 6; CHECKLIST.md E; WAY-009 and WAY-027 cards | QMI DMS/UIM and SIM detection; modem services packaged | Get a modem object, test SMS; calls need audio; treat VoLTE as unlikely | no | yes |
| WAY-010 | Audio | built-only | PROGRESS.md 2026-12-17 (card X6X, `aplay -l`, 1209 controls); PROGRESS.md 2026-12-16 audio correction; CHANGELOG.md 17 Dec evening | sdm660-sndcard binds; playback, capture and mixer exist; internal codec path enabled | Speaker tone via UCM, then microphone capture | yes | yes |
| WAY-011 | Vibration | unknown | WAY-011 card; CHECKLIST.md B tile 10 ("Unknown") | Nothing measured | Find the vibrator in the downstream DTS (PMIC haptic or GPIO/FF) and wire it | yes | yes |
| WAY-022 | GPU | built-only | PROGRESS.md 2026-12-17 (card1 + renderD128, a530_pm4.fw missing); FEATURES.md GPU row; WAY-022 card | Adreno 512 probes, gpucc-sdm660 present, render node exists | Fix the a530_pm4.fw package gap, then run kmscube/GLES | yes | yes |
| WAY-012 | Sensors | unknown | WAY-012 card; CHECKLIST.md B tiles 16-19 ("Unknown"); RESEARCH.md feature table | Nothing measured | Read the vendor DTS and `/sys/bus/iio/devices`; decide I2C IIO vs ADSP | yes | yes |
| WAY-017 | Idle / suspend | built-only | PROGRESS.md 2026-12-16 idle integrated and 2026-12-17 boot without cpuidle.off=1; idle-states-sdm630.md section 4; CONFLICTS.md rows 1-2 | cpuidle.off=1 removed; retention-only states boot clean | Add PSCI power-domain DT, run a 15 s suspend cycle, measure current | yes | yes |
| WAY-016 | CPU frequency | works | PROGRESS.md 2026-12-17 (schedutil, ramps under load); CPUFREQ.md 2026-12-17; TECHNICAL.md Known hard parts | OSM driver 0004 + wayne no-TZ 0005, OPP tables, cpufreq-dt, schedutil | Tune the little-cluster idle OPP; keep thermal maps in step | yes | yes |
| WAY-018 | Thermal | built-only | PROGRESS.md 2026-12-17 later (zones sane, cdevs 0, patch 0006); CHANGELOG.md 17 Dec evening; FEATURES.md thermal row | Nine tsens zones read; 0006 maps cpu0..cpu3 zones to cpufreq cooling; GPU devfreq map exists | Confirm 0006 is in the flashed image and observe throttling at 70 C under load | yes | yes |
| WAY-013 | Camera | port-needed | PROGRESS.md 2026-12-16 (0003) and 2026-12-17 (media0, 19 entities, CCI); FEATURES.md camera row | CAMSS and CCI enabled and probing; no sensor driver for IMX486/IMX376 | Enable/config CCI, add sensor drivers and regulators, capture one frame | yes | yes |
| WAY-014 | LED flash | unknown | WAY-014 card; CHECKLIST.md B tile 14 ("Unknown") | Nothing measured; two channels per the owner statement | Find the PMIC flash nodes, name rear/front unambiguously, enable LED class | yes | yes |
| WAY-019 | Battery | built-only | ASSESSMENT.md "Built, not proven"; PROGRESS.md 2026-12-16 fuel-gauge config; README.md battery bullet; WAY-019 card (L3) | pmi8998_fg built, board node enabled, initfs entry present | Read `/sys/class/power_supply` capacity/voltage read-only; any limit change is L3 | no | yes |
| WAY-020 | Charging | unknown | WAY-020 card (L3); CHECKLIST.md B tile 7 ("Possible"); FEATURES.md charger row | SMB2 charger driver is in the config | Read-only supply/typec/UDC check; copy any limits from downstream DTS (L3) | yes | yes |
| WAY-021 | RTC | unknown | WAY-021 card; CHECKLIST.md C suspend and reboot items | Nothing measured | Confirm the PMIC RTC binds and an alarm wakes the phone from suspend | yes | yes |
| WAY-025 | Standby power | blocked | WAY-025 card (depends WAY-017, WAY-016); README.md battery bullet; CHECKLIST.md C standby; ASSESSMENT.md | Idle and DVFS work in progress; no mA number exists | After suspend and the fuel gauge, measure 10 minutes screen-off current beside Android | no | yes |
| WAY-015 | Fingerprint | unknown | WAY-015 card; CHECKLIST.md B tile 20a ("Unlikely") and E; owner statement in CHECKLIST.md A | Hardware exists; sensor model unknown | Identify the sensor from the Android baseline and check for a libfprint protocol | yes | yes |
| WAY-015 | Face unlock | blocked | WAY-015 card (depends WAY-013); CHECKLIST.md B tile 20b ("Hard") and E | Nothing; the front camera has no sensor driver | Front camera first, then howdy + PAM; note the different security class | no | yes |

## Counts

| Status | Count |
|---|---|
| works | 7 |
| built-only | 7 |
| port-needed | 2 |
| blocked | 3 |
| unknown | 7 |
| impossible | 0 |
| **total** | **26** |

Seven areas are observed working (display, touch, USB, Wi-Fi, modem control,
CPU frequency, storage), seven are built but untested, two need a real driver
(mobile data, camera), three are blocked (calls/SMS/VoLTE, standby power, face),
seven are unchecked, and none is ruled impossible.

## Cross-cutting cards (not a hardware area)

WAY-023 (kernel log health), WAY-024 (deferred probes) and WAY-026 (kernel tree
and upstream tracking) are process/QC cards with no measured result yet; they are
not in the matrix above. WAY-026 is in 01-ready; WAY-023 and WAY-024 are in
00-backlog.

## Discrepancies found between documents

These are recorded, not fixed, because other tasks own those files.

- `device.json` still lists gpu, wifi, camera, modem, audio and battery under
  `missing[]`, while the 17 Dec on-device boot showed the GPU bound, Wi-Fi up,
  the camera engine probing, audio card present and the modem answering QMI.
  `README.md` says `works[]` is empty on purpose, but it has three entries.
- `README.md` status line still says the rootfs mount failed and "the fix is
  building"; the rootfs mounted on 2026-12-17 (PROGRESS.md).
- `ASSESSMENT.md` (2026-12-16) says all hardware is blocked on a flash; the phone
  booted the full image on 2026-12-17 (PROGRESS.md).
- `CONFLICTS.md` row 3 says the OSM/DVFS patches stay staged, but `kernel/` now
  holds 0004 and 0005 and DVFS was proven on device (CPUFREQ.md 2026-12-17).
- Wi-Fi regulatory domain: WIFI.md section 5 predicts CN from the `ff` board
  image; the 17 Dec boot reported `country 00` with regulatory.db missing
  (PROGRESS.md). regulatory.db was then added, so this is still unverified.
- `MODEM.md` still says the IPA data path is "partially ported"; PROGRESS.md
  2026-12-18 records that the driver binds and sets up but creates no netdev.
