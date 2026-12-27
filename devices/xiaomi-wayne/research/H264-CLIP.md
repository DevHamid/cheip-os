# H.264 test clip for venus decode (t_ecf6e537)

Prepared 2026-12-27 by deleg_bcb2f841 worker.

## Primary clip — download on the PC, copy to the phone

URL: https://test-videos.co.uk/vids/bigbuckbunny/mp4/h264/720/Big_Buck_Bunny_720_10s_2MB.mp4
SHA-256: `6c92c730490901544a5564ed80f0f708fd582b2aacac580af2166578a5510611`
(720p, 10s, 2MB, H.264 — small enough to copy over USB/tailscale)

Download to the PC first (never pull from GitHub/vendor servers directly to the
device — the egress/bandwidth rule), then `scp` to the phone.

## Fallback — generate on-device with ffmpeg (no download)

    ffmpeg -f lavfi -i testsrc=duration=10:size=1280x720:rate=30 \
           -c:v libx264 -pix_fmt yuv420p -movflags +faststart \
           /tmp/venus-testsrc.mp4

SHA-256 of that output: `43087e6d57c23e157fb5d7c4ded4601d8e951c8761a8efec614983f6a17ebf9c`

## Decode command (once /dev/video6 exists and the venus driver is loaded)

    gst-play-1.0 /tmp/venus-testsrc.mp4   # record the measured fps in the log

Pass criterion: H.264 decodes on qcom-venus (`/dev/video6`) with a measurable
fps, no V4L2/venus error in dmesg.
