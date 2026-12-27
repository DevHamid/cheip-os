# Garbled-pages evidence plan (t_96e7c6a7) — 2026-12-27

Full on-device capture plan. Tools: `devices/xiaomi-wayne/tools/capture-garble-evidence.sh` + `fb0_to_png.py`, staged to the phone via `wayne-connect.sh` (base64 survives the two-hop quoting). Pattern: **kmsgrab = scanout ground truth** (the panel), **fb0 = stale, NOT the UI**, **shell screenshot = renderer-accurate**.

**Steps:** (0) hop + identity (`ssh uname -r` must be 7.x); (1) stage both tools via base64; (2) `init` — record renderer, live scale, panel, DRM mode + plane formats; (3) grab known-good / settings / store (navigate first; Settings gear = panel (984,156)); (4) `SLINT_SCALE_FACTOR` A/B (`scale 2`, grab, `scale off`, grab settings-scale3, restore shell.env from backup); (5) `stats` table + tar the small artifacts; (6) pull + review, offline ffmpeg scale + ffprobe geometry check.

**Pass criteria:**
- P1 init + at least one grab exit 0 on the current boot; kmsgrab succeeded (no photo, no fb0 substitute).
- P2 frames exist for known-good/settings/store; each `<label>-kmsgrab.png` is a valid PNG 1080x2160 rgb24 >=8 KB, 3 <= YAVG <= 250 (not black/blank).
- P3 README records, per frame: the exact ffmpeg command, PNG geometry, fb0 geometry, the renderer line `backend linuxkms-skia-opengl, renderer GPU`, and the live `SLINT_SCALE_FACTOR` from /proc/<pid>/environ.
- P4 every frame has its fb0 line, marked "not the UI"; fb0 DIFFERS from kmsgrab (mean diff >=10 grey levels, or fb0 nonzero_rows < 50%) — the proof fb0 is stale.
- P5 for at least one garbled page, a `<label>-shell.png` from the same minute exists (clean render + garbled scanout => present path; both garbled => renderer/atlas).
- P6 on 1:1 crops of settings+store kmsgrab frames, >=3 words corrupted vs the intended strings (shell/ui/settings.slint, shell/ui/store.slint); the same crop of known-good has none. Two independent reads (human or two VL models, intended text never from the model).
- P7 if the A/B ran: both scale frames exist, README rows show SLINT_SCALE_FACTOR=2 vs 3.000, and after `scale off` md5sum shell.env equals the backup.
- P8 the pulled tarball passes gzip -t, every PNG opens, no frame all-black, README/TSV match the frames.
- NOT evidence: an owner photo, /dev/fb0 dump, or shell take_snapshot() on its own.

(From completed worker deleg_4fcfb39f task-10.)
