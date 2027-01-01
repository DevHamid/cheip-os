# Suspend/resume test harness (wayne)

`devices/xiaomi-wayne/tools/suspend_test.sh` arms an RTC wakealarm, enters `mem` suspend and dumps
`suspend_stats` plus the last 200 dmesg lines. `devices/xiaomi-wayne/tools/suspend_stats.py` parses
`/sys/kernel/debug/suspend_stats` into counts and per-step failure counters.

## On the phone (local console/serial, never over SSH)

    # read-only capabilities, no root needed
    sh devices/xiaomi-wayne/tools/suspend_test.sh

    # set wakealarm +60s, suspend, resume, dump to log
    sudo sh devices/xiaomi-wayne/tools/suspend_test.sh 60

    # optional: parse the stats section of the log
    python3 devices/xiaomi-wayne/tools/suspend_stats.py /sys/kernel/debug/suspend_stats
    python3 devices/xiaomi-wayne/tools/suspend_stats.py --json /sys/kernel/debug/suspend_stats

The root run writes `<outdir>/suspend-test-<timestamp>.log` (default outdir
`/var/log/suspend-test`). If the phone does not wake, hold the power button;
there is no remote recovery path.

## Local checks (dev box)

    sh -n devices/xiaomi-wayne/tools/suspend_test.sh
    python3 devices/xiaomi-wayne/tools/suspend_stats.py --self-test
    python3 devices/xiaomi-wayne/tools/suspend_stats.py devices/xiaomi-wayne/tools/suspend_stats.sample

`--self-test` verifies the bundled `devices/xiaomi-wayne/tools/suspend_stats.sample` fixture
(success/fail, last_failed_dev, last_failed_errno, last_failed_step and all
per-step counters) and a clean stats block without a failure detail section.
