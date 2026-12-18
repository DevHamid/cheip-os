#!/usr/bin/env python3
import os
import pathlib
import subprocess
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).parents[1] / "pmaports/device-xiaomi-wayne/wayne-dms-online"


class WayneDmsOnlineTest(unittest.TestCase):
    def run_case(self, mode, *, fail_read=False, fail_set=False, wait=2):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            state = root / "mode"
            calls = root / "calls"
            if mode is not None:
                state.write_text(mode)
            bin_dir = root / "bin"
            bin_dir.mkdir()
            timeout = bin_dir / "timeout"
            timeout.write_text('#!/bin/sh\nshift\nexec "$@"\n')
            qmicli = bin_dir / "qmicli"
            qmicli.write_text(
                '#!/bin/sh\n'
                'case "$*" in\n'
                '  *--dms-get-operating-mode*)\n'
                f'    {"exit 1" if fail_read else ""}\n'
                '    [ -f "$STATE" ] || exit 1\n'
                '    printf "Mode: \'%s\'\\n" "$(cat "$STATE")"\n'
                '    ;;\n'
                '  *--dms-set-operating-mode=online*)\n'
                '    printf "%s\\n" set >> "$CALLS"\n'
                f'    {"exit 1" if fail_set else ""}\n'
                '    printf online > "$STATE"\n'
                '    ;;\n'
                '  *) exit 2 ;;\n'
                'esac\n'
            )
            logger = bin_dir / "logger"
            logger.write_text("#!/bin/sh\nexit 0\n")
            for path in (timeout, qmicli, logger):
                path.chmod(0o755)
            env = os.environ | {
                "PATH": f"{bin_dir}:{os.environ['PATH']}",
                "QMICLI": str(qmicli),
                "STATE": str(state),
                "CALLS": str(calls),
                "WAIT_TRIES": str(wait),
                "VERIFY_TRIES": "2",
            }
            result = subprocess.run([str(SCRIPT)], env=env, text=True, capture_output=True)
            call_log = calls.read_text() if calls.exists() else ""
            current_mode = state.read_text() if state.exists() else None
            return result, call_log, current_mode

    def test_online_mode_is_left_unchanged(self):
        result, calls, mode = self.run_case("online")
        self.assertEqual(result.returncode, 0)
        self.assertEqual(calls, "")
        self.assertEqual(mode, "online")

    def test_shutting_down_is_set_online_once_and_verified(self):
        result, calls, mode = self.run_case("shutting-down")
        self.assertEqual(result.returncode, 0)
        self.assertEqual(calls.splitlines(), ["set"])
        self.assertEqual(mode, "online")

    def test_unreadable_mode_is_never_changed(self):
        result, calls, mode = self.run_case(None, fail_read=True, wait=1)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(calls, "")
        self.assertIsNone(mode)

    def test_failed_set_is_not_retried(self):
        result, calls, mode = self.run_case("shutting-down", fail_set=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(calls.splitlines(), ["set"])
        self.assertEqual(mode, "shutting-down")


if __name__ == "__main__":
    unittest.main()
